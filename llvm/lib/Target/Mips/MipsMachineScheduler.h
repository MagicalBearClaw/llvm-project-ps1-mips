//===- MipsMachineScheduler.h - Mips pre-RA scheduling mutations -*- C++ -*-=//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#ifndef LLVM_LIB_TARGET_MIPS_MIPSMACHINESCHEDULER_H
#define LLVM_LIB_TARGET_MIPS_MIPSMACHINESCHEDULER_H

#include "llvm/CodeGen/ScheduleDAGMutation.h"
#include <memory>

namespace llvm {

/// Without the DSP ASE a MIPS has one HI/LO pair, so a multiply or divide
/// overwrites the result of the one before it. This mutation puts every
/// read of an accumulator value ahead of the next accumulator def (in input
/// order of the defs), so two accumulator values are never live at once,
/// which the register allocator can only resolve by spilling HI/LO. Edges
/// that would close a cycle are dropped, leaving such values to the
/// allocator.
std::unique_ptr<ScheduleDAGMutation> createMipsAccumulatorOrderMutation();

/// On a CPU with load delay slots, when a load feeds a multiply or divide,
/// pin one independent one-cycle instruction between them so the delay is
/// not left to a nop.
std::unique_ptr<ScheduleDAGMutation> createMipsLoadDelayFillMutation();

} // end namespace llvm

#endif
