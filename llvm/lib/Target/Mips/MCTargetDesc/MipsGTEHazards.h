//===- MipsGTEHazards.h - PlayStation GTE register-write latency -*- C++ -*-===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// The GTE (COP2 on the PS1) interlocks a command, or a read of a register,
// while the previous command runs. It does not interlock register writes:
//
//  * "GTE (memory-?) load and store instructions have a delay of 2
//    instructions, for any GTE commands or operations accessing that
//    register." (psx-spx, GTE Load Delay Slots.) This holds for mtc2 and
//    ctc2 as well as lwc2.
//  * "After writing to IRGB, the result can be read from IR3 after TWO nop's,
//    and from IR1,IR2 after THREE nop's" (psx-spx, cop2r28 IRGB). ORGB
//    mirrors IR1..IR3, so it waits as long.
//  * LZCR is computed from LZCS, and IRGB/ORGB from IR1..IR3: "one must
//    insert dummy opcodes between writing and reading the registers"
//    (psx-spx, Additional Functions).
//
// Both the integrated assembler and codegen use these rules, on CPUs with the
// GTE feature. See docs/ps1/hazards.md, H5.
//
//===----------------------------------------------------------------------===//

#ifndef LLVM_LIB_TARGET_MIPS_MCTARGETDESC_MIPSGTEHAZARDS_H
#define LLVM_LIB_TARGET_MIPS_MCTARGETDESC_MIPSGTEHAZARDS_H

#include "MipsMCTargetDesc.h"

namespace llvm {
namespace MipsGTE {

// GTE data registers with rules of their own.
enum : unsigned { IR1 = 9, IR2 = 10, IR3 = 11, IRGB = 28, ORGB = 29,
                  LZCS = 30, LZCR = 31 };

/// What an instruction does to the GTE.
struct Access {
  enum KindTy { None, Write, Read, Command } Kind = None;
  /// A control register (ctc2, cfc2) rather than a data register.
  bool Control = false;
  /// The register number, 0..31.
  unsigned Reg = 0;
};

/// The operand that names the COP2 register, or -1.
inline int cop2OperandIndex(unsigned Opcode) {
  switch (Opcode) {
  case Mips::MTC2:
  case Mips::CTC2:
  case Mips::LWC2:
  case Mips::SWC2:
    return 0;
  case Mips::MFC2:
  case Mips::CFC2:
    return 1;
  default:
    return -1;
  }
}

/// \p Reg is the encoding of the instruction's COP2 register operand.
inline Access getAccess(unsigned Opcode, unsigned Reg) {
  switch (Opcode) {
  case Mips::MTC2:
  case Mips::LWC2:
    return {Access::Write, false, Reg};
  case Mips::CTC2:
    return {Access::Write, true, Reg};
  case Mips::MFC2:
  case Mips::SWC2:
    return {Access::Read, false, Reg};
  case Mips::CFC2:
    return {Access::Read, true, Reg};
  case Mips::COP2_CO:
    return {Access::Command};
  default:
    return {};
  }
}

/// The cycles the GTE command `cop2 Imm` runs for, from the table in psx-spx
/// (GTE Opcode Summary), or 0 if bits 0-5 are not a command. The other bits
/// (sf, mx, v, cv, lm and the "fake" command number) don't change it. The
/// R3000A scheduling model uses this (MipsScheduleR3000A.td).
inline unsigned commandCycles(int64_t Imm) {
  switch (Imm & 0x3f) {
  case 0x28: // SQR
  case 0x2d: // AVSZ3
  case 0x3d: // GPF
  case 0x3e: // GPL
    return 5;
  case 0x0c: // OP
  case 0x2e: // AVSZ4
    return 6;
  case 0x06: // NCLIP
  case 0x10: // DPCS
  case 0x11: // INTPL
  case 0x12: // MVMVA
  case 0x29: // DCPL
    return 8;
  case 0x1c: // CC
    return 11;
  case 0x14: // CDP
    return 13;
  case 0x1e: // NCS
    return 14;
  case 0x01: // RTPS
    return 15;
  case 0x1b: // NCCS
  case 0x2a: // DPCT
    return 17;
  case 0x13: // NCDS
    return 19;
  case 0x30: // RTPT
    return 23;
  case 0x20: // NCT
    return 30;
  case 0x3f: // NCCT
    return 39;
  case 0x16: // NCDT
    return 44;
  default:
    return 0;
  }
}

/// Whether \p Opcode is a COP2 instruction: a move, load, store or command.
inline bool isCOP2(unsigned Opcode) {
  return Opcode == Mips::COP2_CO || cop2OperandIndex(Opcode) >= 0;
}

/// How many instructions must separate the GTE write \p W from \p Next, or
/// from an instruction not known if \p Next is null.
inline unsigned requiredDistance(const Access &W, const Access *Next) {
  if (W.Kind != Access::Write)
    return 0;
  const bool FromIRGB = !W.Control && W.Reg == IRGB;
  const unsigned Full = FromIRGB ? 3 : 2;
  if (!Next || Next->Kind == Access::Command)
    return Full;
  if (Next->Kind != Access::Read || Next->Control != W.Control)
    return 0;
  if (Next->Reg == W.Reg)
    return Full;
  if (W.Control)
    return 0;
  switch (W.Reg) {
  case IRGB:
    // IR3 is ready a cycle before IR1 and IR2.
    if (Next->Reg == IR3)
      return 2;
    return Next->Reg == IR1 || Next->Reg == IR2 || Next->Reg == ORGB ? 3 : 0;
  case IR1:
  case IR2:
  case IR3:
    return Next->Reg == IRGB || Next->Reg == ORGB ? 2 : 0;
  case LZCS:
    return Next->Reg == LZCR ? 2 : 0;
  default:
    return 0;
  }
}

} // namespace MipsGTE
} // namespace llvm

#endif
