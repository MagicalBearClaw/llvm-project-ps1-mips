//===- MipsHazardRecognizer.h - MIPS I pipeline hazards ----------*- C++ -*-===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// The hazard recognizer of the post-RA scheduler for CPUs with load delay
// slots (MIPS I), MIC-48. MIPS I has no interlocks for them, so the
// scheduler must put an independent instruction, or a NOP, between:
//
//  * a load, mfc0, mfc2 or cfc2 and an instruction that reads its result;
//  * mflo and a LO writer within two instructions, mfhi and a HI writer;
//  * a GTE register write and a command or read that needs it
//    (MipsGTE::requiredDistance).
//
// When nothing independent is ready, the scheduler stalls instead of putting
// in a NOP: the delay slot filler can still move instructions, so
// MipsBranchExpansion pads afterwards. The rules are MipsInstrInfo's, which
// MipsBranchExpansion also uses (docs/ps1/hazards.md).
//
//===----------------------------------------------------------------------===//

#ifndef LLVM_LIB_TARGET_MIPS_MIPSHAZARDRECOGNIZER_H
#define LLVM_LIB_TARGET_MIPS_MIPSHAZARDRECOGNIZER_H

#include "llvm/ADT/SmallVector.h"
#include "llvm/CodeGen/ScheduleHazardRecognizer.h"

namespace llvm {

class MachineInstr;
class MipsInstrInfo;
class ScheduleDAG;

class MipsHazardRecognizer : public ScheduleHazardRecognizer {
  const MipsInstrInfo &TII;
  /// The scheduler's DAG, for the instructions before its region, or null.
  const ScheduleDAG *DAG;
  /// The instructions issued last, newest first. Null is a NOP.
  SmallVector<const MachineInstr *, 4> Issued;
  bool IssuedThisCycle = false;
  /// Whether Issued must still be seeded from the instructions before the
  /// region.
  bool NeedSeed = true;

  void seed();
  void push(const MachineInstr *MI);

public:
  MipsHazardRecognizer(const MipsInstrInfo &TII, const ScheduleDAG *DAG);

  /// Whether \p MI would be a hazard right after the instructions issued.
  bool isHazard(const MachineInstr &MI);

  HazardType getHazardType(SUnit *SU, int Stalls) override;
  void EmitInstruction(SUnit *SU) override;
  void EmitNoop() override;
  void AdvanceCycle() override;
  bool atIssueLimit() const override;
  void Reset() override;
};

} // namespace llvm

#endif
