//===- MipsGTECommands.h - PlayStation GTE command names ---------*- C++ -*-===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// The GTE's commands by name. A command is `cop2 imm25`; the words here are
// the ones nugget (psyqo/gte-kernels.hh) and PSn00bSDK (inline_c.h) write,
// including bits 20-24, which the hardware ignores (psx-spx, GTE Opcode
// Summary: Sony's own command numbers), and the lm bit some commands fix.
//
// Five commands take fields, in the SDK macro order:
//   mvmva sf, mx, v, cv, lm   sqr sf   op sf, lm   gpf sf   gpl sf
// and the word is base | sf<<19 | mx<<17 | v<<15 | cv<<13 | lm<<10.
//
// With the GTE feature, the assembler turns a name into `cop2 <word>` and the
// instruction printer turns such a word back into its name. See
// docs/ps1/gte.md.
//
//===----------------------------------------------------------------------===//

#ifndef LLVM_LIB_TARGET_MIPS_MCTARGETDESC_MIPSGTECOMMANDS_H
#define LLVM_LIB_TARGET_MIPS_MCTARGETDESC_MIPSGTECOMMANDS_H

#include "llvm/ADT/ArrayRef.h"
#include "llvm/ADT/STLExtras.h"
#include "llvm/ADT/SmallVector.h"
#include "llvm/ADT/StringRef.h"
#include <cassert>
#include <cstdint>

namespace llvm {
namespace MipsGTE {

enum Field : unsigned { SF, MX, V, CV, LM };

inline unsigned fieldShift(Field F) {
  static constexpr unsigned Shifts[] = {19, 17, 15, 13, 10};
  return Shifts[F];
}

inline unsigned fieldMax(Field F) { return F == SF || F == LM ? 1 : 3; }

inline StringRef fieldName(Field F) {
  static constexpr StringLiteral Names[] = {"sf", "mx", "v", "cv", "lm"};
  return Names[F];
}

struct Command {
  StringLiteral Name;
  uint32_t Base;
  ArrayRef<Field> Fields;
};

inline ArrayRef<Command> commands() {
  static constexpr Field MVMVA[] = {SF, MX, V, CV, LM};
  static constexpr Field SFOnly[] = {SF};
  static constexpr Field SFLM[] = {SF, LM};
  static const Command Commands[] = {
      {"rtps", 0x0180001, {}},      {"rtpt", 0x0280030, {}},
      {"nclip", 0x1400006, {}},     {"dpcs", 0x0780010, {}},
      {"intpl", 0x0980011, {}},     {"ncds", 0x0e80413, {}},
      {"cdp", 0x1280414, {}},       {"ncdt", 0x0f80416, {}},
      {"nccs", 0x108041b, {}},      {"cc", 0x138041c, {}},
      {"ncs", 0x0c8041e, {}},       {"nct", 0x0d80420, {}},
      {"dpcl", 0x0680029, {}},      {"dpct", 0x0f8002a, {}},
      {"avsz3", 0x158002d, {}},     {"avsz4", 0x168002e, {}},
      {"ncct", 0x118043f, {}},      {"sqr", 0x0a00428, SFOnly},
      {"op", 0x170000c, SFLM},      {"gpf", 0x190003d, SFOnly},
      {"gpl", 0x1a0003e, SFOnly},   {"mvmva", 0x0400012, MVMVA},
  };
  return Commands;
}

/// The command named \p Name, or null. psx-spx spells dpcl "dcpl"; both are
/// accepted.
inline const Command *find(StringRef Name) {
  if (Name == "dcpl")
    Name = "dpcl";
  for (const Command &C : commands())
    if (C.Name == Name)
      return &C;
  return nullptr;
}

inline uint32_t fieldMask(const Command &C) {
  uint32_t Mask = 0;
  for (Field F : C.Fields)
    Mask |= uint32_t(fieldMax(F)) << fieldShift(F);
  return Mask;
}

/// The word for \p C with field values \p Values, in C.Fields order and in
/// range.
inline uint32_t encode(const Command &C, ArrayRef<unsigned> Values) {
  assert(Values.size() == C.Fields.size() && "wrong number of fields");
  uint32_t Word = C.Base;
  for (auto [F, V] : zip_equal(C.Fields, Values)) {
    assert(V <= fieldMax(F) && "field out of range");
    Word |= uint32_t(V) << fieldShift(F);
  }
  return Word;
}

/// The command whose word is exactly \p Word, with its field values in
/// \p Values, or null. Any other bit pattern, even one the GTE runs the same
/// way, has no name, so a printed name always reassembles to \p Word.
inline const Command *decode(uint32_t Word, SmallVectorImpl<unsigned> &Values) {
  for (const Command &C : commands()) {
    if ((Word & ~fieldMask(C)) != C.Base)
      continue;
    Values.clear();
    for (Field F : C.Fields)
      Values.push_back((Word >> fieldShift(F)) & fieldMax(F));
    return &C;
  }
  return nullptr;
}

} // end namespace MipsGTE
} // end namespace llvm

#endif // LLVM_LIB_TARGET_MIPS_MCTARGETDESC_MIPSGTECOMMANDS_H
