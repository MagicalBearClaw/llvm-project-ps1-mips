//===- MipsHazardRecognizer.cpp - MIPS I pipeline hazards -------*- C++ -*-===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#include "MipsHazardRecognizer.h"
#include "MipsInstrInfo.h"
#include "llvm/CodeGen/MachineBasicBlock.h"
#include "llvm/CodeGen/ScheduleDAGInstrs.h"

using namespace llvm;

// The furthest back a rule looks: an IRGB write needs three instructions
// before a command (MipsGTE::requiredDistance).
static constexpr unsigned Window = 3;

MipsHazardRecognizer::MipsHazardRecognizer(const MipsInstrInfo &TII,
                                           const ScheduleDAG *DAG)
    : TII(TII), DAG(DAG) {
  MaxLookAhead = Window;
}

void MipsHazardRecognizer::push(const MachineInstr *MI) {
  Issued.insert(Issued.begin(), MI);
  if (Issued.size() > Window)
    Issued.pop_back();
}

// The post-RA scheduler visits a block's regions bottom-up, so the region
// above may still change. The instruction just before this region is a
// scheduling boundary, which stays, or the start of the block.
void MipsHazardRecognizer::seed() {
  NeedSeed = false;
  const auto *Instrs = static_cast<const ScheduleDAGInstrs *>(DAG);
  if (!Instrs)
    return;
  MachineBasicBlock::iterator I = Instrs->begin();
  const MachineBasicBlock *MBB = Instrs->begin()->getParent();
  SmallVector<const MachineInstr *, Window> Before;
  while (I != MBB->begin() && Before.size() < Window) {
    --I;
    if (!I->isTransient() && !I->isMetaInstruction())
      Before.push_back(&*I);
  }
  // Before is newest first; push oldest first.
  for (const MachineInstr *MI : llvm::reverse(Before))
    push(MI);
}

bool MipsHazardRecognizer::isHazard(const MachineInstr &MI) {
  if (NeedSeed)
    seed();

  if (!Issued.empty() && Issued[0] && TII.HasLoadDelaySlot(*Issued[0]) &&
      !TII.SafeInLoadDelaySlot(MI, *Issued[0]))
    return true;

  for (unsigned K = 0; K < Issued.size() && K < 2; ++K)
    if (Issued[K] && TII.IsMfloOrMfhi(*Issued[K]) &&
        !TII.SafeAfterMflo(MI, *Issued[K]))
      return true;

  const MipsGTE::Access Next = TII.getGteAccess(MI);
  if (Next.Kind != MipsGTE::Access::None)
    for (unsigned K = 0; K < Issued.size(); ++K)
      if (Issued[K] &&
          MipsGTE::requiredDistance(TII.getGteAccess(*Issued[K]), &Next) > K)
        return true;

  return false;
}

ScheduleHazardRecognizer::HazardType
MipsHazardRecognizer::getHazardType(SUnit *SU, int Stalls) {
  const MachineInstr *MI = SU->getInstr();
  if (!MI)
    return NoHazard;
  // Not NoopHazard: a NOP put in now can be wasted once the delay slot filler
  // moves an instruction. MipsBranchExpansion pads what is left, afterwards.
  return isHazard(*MI) ? Hazard : NoHazard;
}

void MipsHazardRecognizer::EmitInstruction(SUnit *SU) {
  if (NeedSeed)
    seed();
  if (const MachineInstr *MI = SU->getInstr())
    push(MI);
  IssuedThisCycle = true;
}

void MipsHazardRecognizer::EmitNoop() {
  if (NeedSeed)
    seed();
  push(nullptr);
}

// A cycle in which nothing issued stands for the NOP that MipsBranchExpansion
// will put there, so the hazard is over once enough cycles have passed.
void MipsHazardRecognizer::AdvanceCycle() {
  if (NeedSeed)
    seed();
  if (!IssuedThisCycle)
    push(nullptr);
  IssuedThisCycle = false;
}

// One instruction a cycle.
bool MipsHazardRecognizer::atIssueLimit() const { return IssuedThisCycle; }

void MipsHazardRecognizer::Reset() {
  Issued.clear();
  IssuedThisCycle = false;
  NeedSeed = true;
}
