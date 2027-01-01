# MIC-43: named GTE command mnemonics (design)

## Intent

GTE commands are written today as magic numbers (`cop2 0x0180001`). Give every
command its SDK name, so C, Zig and assembly can write `rtps` or
`mvmva 1, 0, 0, 3, 0`, and so `llvm-objdump` shows names for r3000a code.

## Goals

- All 22 GTE commands by name: rtps, rtpt, nclip, op, dpcs, intpl, mvmva, ncds,
  cdp, ncdt, nccs, cc, ncs, nct, sqr, dpcl (also accepted as dcpl), dpct, avsz3,
  avsz4, gpf, gpl, ncct.
- Each name assembles to exactly the word nugget (`psyqo/gte-kernels.hh`) and
  PSn00bSDK (`inline_c.h`) use, including the bits the hardware ignores
  (bits 20-24, Sony's command numbers) and the fixed lm bit of some commands.
- Field operands, positional, in the SDK macro order (user's choice, option A):

  | Command | Operands            | Base word   |
  |---------|---------------------|-------------|
  | mvmva   | sf, mx, v, cv, lm   | 0x0400012   |
  | sqr     | sf                  | 0x0a00428   |
  | op      | sf, lm              | 0x170000c   |
  | gpf     | sf                  | 0x190003d   |
  | gpl     | sf                  | 0x1a0003e   |

  The word is `base | sf<<19 | mx<<17 | v<<15 | cv<<13 | lm<<10`. sf and lm
  are 0-1, mx, v and cv are 0-3. Every operand is required. Operands are
  absolute constant expressions (so `.equ` names work). mx=3 is accepted:
  psx-spx documents its (buggy) hardware behaviour, and the SDK macros allow it.
- The commands without fields take no operands. Their words:

  | rtps 0x0180001 | rtpt 0x0280030 | nclip 0x1400006 | dpcs 0x0780010 |
  | intpl 0x0980011 | ncds 0x0e80413 | cdp 0x1280414 | ncdt 0x0f80416 |
  | nccs 0x108041b | cc 0x138041c | ncs 0x0c8041e | nct 0x0d80420 |
  | dpcl 0x0680029 | dpct 0x0f8002a | avsz3 0x158002d | avsz4 0x168002e |
  | ncct 0x118043f | | | |

- The instruction printer (`llvm-mc` output, `llvm-objdump -d`) prints the
  name when the target has the GTE and the word is exactly one of
  the forms above. Any other word prints `cop2 0x...` as today, so printed
  output always reassembles to the same bytes. `dpcl` is printed, never `dcpl`.
- Spellings documented in `docs/ps1/gte.md`.

## Non-goals

- No intrinsics or codegen (MIC-59). No change to hazards or scheduling.
- No Sony composite names (`rtv0tr`, `llv0bk`, ...). No named field values.
- No names for other bit settings of the field-less commands (e.g. rtps with
  sf=0): they stay `cop2 0x...`.

## Anti-goals

- Any change on a target without the GTE: on mips1, mips32 or Octeon, `rtps`
  stays an unknown instruction and `cop2` words print as numbers.
- A name that encodes a different word from the SDKs'.
- Breaking existing SDK assembly: PSn00bSDK's `inline_s.inc` defines macros
  named `RTPS`, `MVMVA`, `nRTPS`... Macros take precedence over instructions
  in LLVM's assembler, so these keep working; a test pins it.

## Constraints

- Hardware-faithful and SDK-faithful words; GCC/gas have no GTE mnemonics, so
  the SDKs are the reference.
- Don't break other MIPS ISAs.

## Approaches

1. **One table, parsed into `cop2` (chosen).** A table of name, base word and
   fields in `MCTargetDesc`. The asm parser rewrites a GTE name and its
   operands into `cop2 <word>` before matching; the instruction printer turns
   a `COP2_CO` whose word is in the table back into the name when the
   subtarget has `FeatureGTE`. Every downstream user of `COP2_CO` (hazard
   padding, gas-style cop ordering, the R3000A cycle model from
   `commandCycles`) works unchanged.
2. **A TableGen instruction per command.** Free decoder and printer, but 22
   new opcodes that the hazard code, the ELF streamer's cop ordering and the
   scheduler would all need to learn, and no gain: the cycle model already
   reads the word. Rejected.
3. **TableGen InstAliases onto `COP2_CO`.** Works for the field-less commands
   (aliases can match a constant), but not for positional numeric fields
   without 256 aliases for mvmva alone, and a numeric literal in an alias
   string doesn't match as a token. Rejected.

## Decided by the user

- Option A, positional numeric operands, in the SDK macro order.

## Left to the builder

- Error wording. Where exactly in `MipsAsmParser` the rewrite happens, as long
  as the result goes through the normal match and emit path.
