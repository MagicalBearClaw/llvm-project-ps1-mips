# GTE commands by name (MIC-43)

A GTE command is the instruction `cop2 imm25`. On CPUs with the `gte` feature
(`-mcpu=r3000a`, the psx default) the integrated assembler also accepts each
command by name, and the instruction printer (`llvm-mc`, `llvm-objdump
--mcpu=r3000a`) prints it by name:

```
rtps                    # cop2 0x0180001
mvmva   1, 0, 0, 3, 0   # cop2 0x0486012
```

This works in assembly files and in C and Zig inline asm. The name is only a
spelling: it becomes the same `cop2` instruction, with the same hazard
padding ([hazards.md](hazards.md), H5) and the same cycle count in the R3000A
scheduling model ([scheduling.md](scheduling.md)).

## Words

Each name assembles to the word nugget (`psyqo/gte-kernels.hh`) and
PSn00bSDK (`inline_c.h`) write as `cop2 0x...`. That word includes bits 20-24,
which the hardware ignores (Sony's own command numbers), and the lm bit that
some commands fix. Cycles are from psx-spx, GTE Opcode Summary.

| Name  | Word      | Cycles | Name  | Word      | Cycles |
|-------|-----------|--------|-------|-----------|--------|
| rtps  | 0x0180001 | 15     | nccs  | 0x108041b | 17     |
| rtpt  | 0x0280030 | 23     | ncct  | 0x118043f | 39     |
| nclip | 0x1400006 | 8      | cc    | 0x138041c | 11     |
| dpcs  | 0x0780010 | 8      | cdp   | 0x1280414 | 13     |
| dpct  | 0x0f8002a | 17     | ncs   | 0x0c8041e | 14     |
| dpcl  | 0x0680029 | 8      | nct   | 0x0d80420 | 30     |
| intpl | 0x0980011 | 8      | avsz3 | 0x158002d | 5      |
| ncds  | 0x0e80413 | 19     | avsz4 | 0x168002e | 6      |
| ncdt  | 0x0f80416 | 44     |       |           |        |

`dcpl` (psx-spx's spelling) is accepted for `dpcl` (Sony's, nugget's and
PSn00bSDK's); `dpcl` is what prints.

## Fields

Five commands take fields, as numbers, in the order of the SDK macros
(`MVMVA(sf, mx, v, cv, lm)`):

| Name  | Operands          | Base word | Cycles |
|-------|-------------------|-----------|--------|
| mvmva | sf, mx, v, cv, lm | 0x0400012 | 8      |
| sqr   | sf                | 0x0a00428 | 5      |
| op    | sf, lm            | 0x170000c | 6      |
| gpf   | sf                | 0x190003d | 5      |
| gpl   | sf                | 0x1a0003e | 5      |

The word is `base | sf<<19 | mx<<17 | v<<15 | cv<<13 | lm<<10`. sf and lm are
0 or 1; mx, v and cv are 0 to 3. Every operand is required, and each is an
absolute expression, so `.equ` names and inline asm `"i"` operands work:

```c
asm volatile("mvmva %0, %1, %2, %3, %4" : : "i"(1), "i"(0), "i"(3), "i"(3), "i"(0));
```

| Field | 0           | 1            | 2           | 3              |
|-------|-------------|--------------|-------------|----------------|
| sf    | no shift    | shift by 12  |             |                |
| mx    | rotation RT | light LLM    | colour LCM  | (buggy)        |
| v     | V0          | V1           | V2          | IR             |
| cv    | TR          | BK           | FC (buggy)  | none           |
| lm    | no limit    | limit IR ≥ 0 |             |                |

mx=3 and cv=2 are accepted: they are valid words with documented (if buggy)
hardware behaviour (psx-spx, GTE Coordinate Calculation Commands).

## What prints as `cop2`

A word prints by name only when it is exactly one of the words above. Any
other word prints as `cop2 N`, even one the GTE runs the same way (`rtps` with
sf=0, `sqr` without its lm bit, a different number in bits 20-24), so printed
output always reassembles to the same bytes.

`llvm-objdump` needs `--mcpu=r3000a` to print names: an object's ELF flags
say MIPS I, not which CPU or coprocessor.

## Other CPUs and macros

Without the `gte` feature (mips1, mips32, Octeon, ...), the names are unknown
instructions and `cop2` words print as numbers, as before.

A macro with the same name as a command wins, as in gas: SDK macro files that
define `RTPS`, `MVMVA` and so on keep assembling to what their macros say.

## Source and tests

* `llvm/lib/Target/Mips/MCTargetDesc/MipsGTECommands.h`: the table.
* `MipsAsmParser::parseGTECommand`, `MipsInstPrinter::printInst`.
* Tests: `llvm/test/MC/Mips/ps1/gte-mnemonics.s` (every name and all 256
  mvmva field combinations against the raw words, round trip),
  `gte-mnemonics-errors.s`, `gte-mnemonics-macros.s`,
  `llvm/test/MC/Disassembler/Mips/ps1/gte-mnemonics.txt`,
  `llvm/test/CodeGen/Mips/ps1/gte-inline-asm-names.ll`.
