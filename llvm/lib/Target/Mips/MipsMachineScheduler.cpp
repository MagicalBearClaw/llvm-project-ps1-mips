//===- MipsMachineScheduler.cpp - Mips pre-RA scheduling mutations --------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#include "MipsMachineScheduler.h"
#include "MipsRegisterInfo.h"
#include "llvm/ADT/SmallVector.h"
#include "llvm/CodeGen/MachineRegisterInfo.h"
#include "llvm/CodeGen/ScheduleDAGInstrs.h"

using namespace llvm;

namespace {

class MipsAccumulatorOrder : public ScheduleDAGMutation {
public:
  void apply(ScheduleDAGInstrs *DAG) override;
};

} // end anonymous namespace

// The pre-RA scheduler sees accumulator values as virtual registers and
// weighs their pressure only among instructions that are ready. Working
// bottom up on an in-order pipe, a multiply stays pending for its whole
// latency after its mflo is placed, so the reads of the value before it are
// the only ready work and get placed below it: both values end up live and
// the one HI/LO pair has to be spilled. The dependence is real on the
// hardware, so state it as an edge.
void MipsAccumulatorOrder::apply(ScheduleDAGInstrs *DAG) {
  const MachineRegisterInfo &MRI = DAG->MRI;
  Register Live;               // The accumulator value most recently defined.
  SmallVector<SUnit *, 4> Uses; // Its def and the reads of it so far.

  for (SUnit &SU : DAG->SUnits) {
    const MachineInstr *MI = SU.getInstr();
    Register Def;
    for (const MachineOperand &MO : MI->all_defs())
      if (MO.getReg().isVirtual() &&
          Mips::ACC64RegClass.hasSubClassEq(MRI.getRegClass(MO.getReg())))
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

std::unique_ptr<ScheduleDAGMutation> llvm::createMipsAccumulatorOrderMutation() {
  return std::make_unique<MipsAccumulatorOrder>();
}
