//===- MipsMachineScheduler.cpp - Mips pre-RA scheduling mutations --------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#include "MipsMachineScheduler.h"
#include "MipsRegisterInfo.h"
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
// hardware, so state it as an edge.
void MipsAccumulatorOrder::apply(ScheduleDAGInstrs *DAG) {
  const MachineRegisterInfo &MRI = DAG->MRI;
  Register Live;                // The accumulator value most recently defined.
  SmallVector<SUnit *, 4> Uses; // Its def and the reads of it so far.

  for (SUnit &SU : DAG->SUnits) {
    const MachineInstr *MI = SU.getInstr();
    Register Def;
    for (const MachineOperand &MO : MI->all_defs())
      if (isAccumulator(MRI, MO.getReg()))
        Def = MO.getReg();

    if (Live && MI->readsVirtualRegister(Live))
      Uses.push_back(&SU);

    if (!Def)
      continue;
    // The input order already reads the old value before this def; keep it.
    for (SUnit *Use : Uses)
      if (Use != &SU)
        DAG->addEdge(&SU, SDep(Use, SDep::Artificial));
    Live = Def;
    Uses.assign(1, &SU);
  }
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
        return &Fill != L && DAG->canAddEdge(&Fill, L);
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
