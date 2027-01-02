//===- MipsMachineScheduler.cpp - Mips pre-RA scheduling mutations --------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#include "MipsMachineScheduler.h"
#include "MipsRegisterInfo.h"
#include "llvm/ADT/DenseMap.h"
#include "llvm/ADT/STLExtras.h"
#include "llvm/ADT/SmallVector.h"
#include "llvm/CodeGen/MachineRegisterInfo.h"
#include "llvm/CodeGen/ScheduleDAGInstrs.h"

using namespace llvm;

namespace {

class MipsAccumulatorOrder : public ScheduleDAGMutation {
public:
  void apply(ScheduleDAGInstrs *DAG) override;
};

class MipsLoadDelayFill : public ScheduleDAGMutation {
public:
  void apply(ScheduleDAGInstrs *DAG) override;
};

} // end anonymous namespace

static bool isAccumulator(const MachineRegisterInfo &MRI, Register Reg) {
  return Reg.isVirtual() &&
         Mips::ACC64RegClass.hasSubClassEq(MRI.getRegClass(Reg));
}

// The pre-RA scheduler sees accumulator values as virtual registers and
// weighs their pressure only among instructions that are ready. Working
// bottom up on an in-order pipe, a multiply stays pending for its whole
// latency after its mflo is placed, so the reads of the value before it are
// the only ready work and get placed below it: both values end up live and
// the one HI/LO pair has to be spilled. The dependence is real on the
// hardware, so state it as edges: every read of one accumulator value goes
// before the next accumulator def. Instruction selection may already have
// interleaved them (wide multiplies), so the reads are found by value, not
// by position; a value may also come in from an earlier block (a divide's
// zero check ends the block after the divide).
void MipsAccumulatorOrder::apply(ScheduleDAGInstrs *DAG) {
  const MachineRegisterInfo &MRI = DAG->MRI;
  // One group per accumulator value, in input order of the defs: the def and
  // its reads. Group 0 holds the reads of values defined outside the region.
  struct Group {
    SUnit *Def;
    SmallVector<SUnit *, 4> Members;
  };
  SmallVector<Group, 8> Groups(1, Group{nullptr, {}});
  DenseMap<Register, unsigned> GroupOf;

  for (SUnit &SU : DAG->SUnits) {
    const MachineInstr *MI = SU.getInstr();
    for (const MachineOperand &MO : MI->operands())
      if (MO.isReg() && MO.readsReg() && isAccumulator(MRI, MO.getReg())) {
        SmallVectorImpl<SUnit *> &Members =
            Groups[GroupOf.lookup(MO.getReg())].Members;
        if (Members.empty() || Members.back() != &SU)
          Members.push_back(&SU);
      }
    for (const MachineOperand &MO : MI->all_defs())
      if (isAccumulator(MRI, MO.getReg())) {
        GroupOf[MO.getReg()] = Groups.size();
        Groups.push_back(Group{&SU, {&SU}});
      }
  }

  // If an edge would close a cycle, addEdge refuses it and the allocator
  // copes as before.
  for (unsigned K = 1, E = Groups.size(); K != E; ++K)
    for (SUnit *Member : Groups[K - 1].Members)
      if (Member != Groups[K].Def)
        DAG->addEdge(Groups[K].Def, SDep(Member, SDep::Artificial));
}

// True if SU is a one-cycle ALU instruction that can sit in a load delay:
// no memory access, no accumulator, and not a copy (which the register
// allocator may delete, leaving the delay empty again).
static bool isDelayFiller(const MachineRegisterInfo &MRI, const SUnit &SU) {
  if (!SU.isInstr() || SU.Latency != 1)
    return false;
  const MachineInstr &MI = *SU.getInstr();
  if (MI.mayLoadOrStore() || MI.isCall() || MI.isTerminator() ||
      MI.isCopyLike() || MI.hasUnmodeledSideEffects())
    return false;
  for (const MachineOperand &MO : MI.operands())
    if (MO.isReg() &&
        (isAccumulator(MRI, MO.getReg()) ||
         (MO.getReg().isPhysical() && !MRI.isConstantPhysReg(MO.getReg()))))
      return false;
  return true;
}

// The R3000A does not interlock a load: the instruction after it must not
// read the loaded register. When that value feeds a multiply or divide,
// the scheduler sees the multiply's modeled latency (the slowest, 14 cycles)
// and, working bottom up, places every independent instruction in its
// shadow, so a nop fills the delay. The real latency depends on the size of
// rs (6, 9 or 13 cycles), so the shadow is free only up to that, while the
// nop always costs a cycle: moving one instruction from the shadow into the
// delay never loses. Pin one there. Prefer another operand of the multiply,
// which has to come first anyway, then an instruction with no operands to
// wait for, which cannot pull a chain up with it.
void MipsLoadDelayFill::apply(ScheduleDAGInstrs *DAG) {
  const MachineRegisterInfo &MRI = DAG->MRI;
  for (SUnit &M : DAG->SUnits) {
    bool DefinesAcc = false;
    for (const MachineOperand &MO : M.getInstr()->all_defs())
      DefinesAcc |= isAccumulator(MRI, MO.getReg());
    if (!DefinesAcc)
      continue;

    SmallVector<SUnit *, 2> Loads;
    for (const SDep &D : M.Preds)
      if (D.getKind() == SDep::Data && D.getSUnit()->isInstr() &&
          D.getSUnit()->getInstr()->mayLoad() && D.getLatency() > 1)
        Loads.push_back(D.getSUnit());
    if (Loads.empty())
      continue;

    // Fill must go after every load and before M without making a cycle.
    auto CanFill = [&](SUnit &Fill) {
      if (&Fill == &M || !isDelayFiller(MRI, Fill) ||
          !DAG->canAddEdge(&M, &Fill))
        return false;
      return llvm::all_of(Loads, [&](SUnit *L) {
        // Fill must neither feed L nor read what L loads.
        return &Fill != L && DAG->canAddEdge(&Fill, L) &&
               DAG->canAddEdge(L, &Fill);
      });
    };

    SUnit *Fill = nullptr;
    for (const SDep &D : M.Preds)
      if (D.getKind() == SDep::Data && CanFill(*D.getSUnit())) {
        Fill = D.getSUnit();
        break;
      }
    for (SUnit &SU : DAG->SUnits) {
      if (Fill)
        break;
      if (SU.Preds.empty() && CanFill(SU))
        Fill = &SU;
    }
    if (!Fill)
      continue;

    for (SUnit *L : Loads)
      DAG->addEdge(Fill, SDep(L, SDep::Artificial));
    DAG->addEdge(&M, SDep(Fill, SDep::Artificial));
  }
}

std::unique_ptr<ScheduleDAGMutation> llvm::createMipsLoadDelayFillMutation() {
  return std::make_unique<MipsLoadDelayFill>();
}

std::unique_ptr<ScheduleDAGMutation>
llvm::createMipsAccumulatorOrderMutation() {
  return std::make_unique<MipsAccumulatorOrder>();
}
