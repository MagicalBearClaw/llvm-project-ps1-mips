# MIC-43 Named GTE Command Mnemonics Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `rtps`, `mvmva 1, 0, 0, 3, 0` and the other 20 GTE commands assemble to the SDK words on r3000a and print back by name.

**Architecture:** One header-only table in `MCTargetDesc/MipsGTECommands.h`. `MipsAsmParser::parseInstruction` rewrites a GTE name and its operands into the operands of `cop2 <word>` (opcode `COP2_CO`), so matching, hazards, cop ordering and the cycle model are untouched. `MipsInstPrinter::printInst` prints a `COP2_CO` whose word is in the table by name when the subtarget has `FeatureGTE`.

**Tech Stack:** LLVM MC (C++17), lit + FileCheck.

**Spec:** `docs/superpowers/specs/2026-12-31-mic-43-gte-mnemonics-design.md`

## Global Constraints

- Words exactly as the spec tables: base words and `base | sf<<19 | mx<<17 | v<<15 | cv<<13 | lm<<10`.
- Field commands: mvmva (sf, mx, v, cv, lm), sqr (sf), op (sf, lm), gpf (sf), gpl (sf). sf, lm 0-1; mx, v, cv 0-3. All operands required, absolute constant expressions.
- `dcpl` is accepted as a spelling of `dpcl`; only `dpcl` is printed.
- Names exist only with `FeatureGTE` (r3000a / psx). Other CPUs: unchanged behaviour (`unknown instruction`, `cop2 N`).
- Printed output always reassembles to the same bytes: a word not exactly in the table prints `cop2 N`.
- Build: `pwsh -File ps1\scripts\build.ps1 llvm-mc llvm-objdump llc FileCheck not count` from the worktree.
- Lit: `python build\bin\llvm-lit.py -sv <paths>` from the worktree.
- Commits: `[Mips] ... (MIC-43)`, ending `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. A word that matches a command except for bits 20-24 or a fixed bit (e.g. `sqr` without lm, `rtps` with sf=0) must print `cop2 N`, not a name (Task 2 test `near-miss`).
2. Operand expressions: `.equ` names and `1+0` must work; a symbol that isn't absolute must be an error, not a relocation (Task 1 errors).
3. Other CPUs: `rtps` on mips1 / mips32r2 is `unknown instruction`; Octeon unchanged (Task 1 gating).
4. A user macro named like a command (`.macro mvmva`, PSn00bSDK's `MVMVA`) still wins (Task 3).
5. Hazard padding still applies to a named command: `mtc2` then `rtps` under `.set reorder` pads exactly as with `cop2 0x0180001` (Task 1 hazard test).

---

### Task 1: Table and assembler

**Files:**
- Create: `llvm/lib/Target/Mips/MCTargetDesc/MipsGTECommands.h`
- Modify: `llvm/lib/Target/Mips/AsmParser/MipsAsmParser.cpp` (`parseInstruction`, new `parseGTECommand`)
- Test: `llvm/test/MC/Mips/ps1/gte-mnemonics.s`, `llvm/test/MC/Mips/ps1/gte-mnemonics-errors.s`

**Interfaces:**
- Produces (namespace `llvm::Mips::GTE`):
  - `enum Field : unsigned { SF, MX, V, CV, LM };` and `struct Command { StringLiteral Name; uint32_t Base; ArrayRef<Field> Fields; };`
  - `ArrayRef<Command> commands();` — the 22 commands, `dpcl` spelled `dpcl`.
  - `const Command *find(StringRef Name);` — also maps `dcpl` to `dpcl`; nullptr otherwise.
  - `unsigned fieldShift(Field)` (19, 17, 15, 13, 10) and `unsigned fieldMax(Field)` (1, 3, 3, 3, 1).
  - `uint32_t encode(const Command &, ArrayRef<unsigned> Values);` — values in the command's field order, already range-checked.
  - `const Command *decode(uint32_t Word, SmallVectorImpl<unsigned> &Values);` — the command whose `Base` equals `Word` with its field bits cleared, filling Values; nullptr if none.

- [ ] **Step 1: Write the failing tests**

`gte-mnemonics.s`:
- RUN A: `llvm-mc -triple=mipsel-unknown-none-elf -mcpu=r3000a -filetype=obj --defsym NAMED=1` and the same with `--defsym RAW=1`; `llvm-objdump -s -j .text` of each to files; `diff` them. NAMED writes each of the 17 field-less names, `dcpl`, `sqr 0`/`sqr 1`, all 4 `op` pairs, `gpf 0/1`, `gpl 0/1`, and all 128 `mvmva` combinations via nested `.irp sf,0,1` / `.irp mx,0,1,2,3` / `.irp v,...` / `.irp cv,...` / `.irp lm,0,1`. RAW writes the same sequence as `cop2 <word>`, the field ones as `cop2 base|(\sf<<19)|...`, the field-less ones from the spec table (dcpl → 0x0680029).
- RUN B: `-show-encoding` FileCheck spot checks against nugget's literal words: `rtps` → `[0x01,0x00,0x18,0x4a]`, `ncct` → `0x118043f` bytes `[0x3f,0x04,0x18,0x4b]`, `mvmva 1, 0, 0, 0, 0` → `0x0480012` `[0x12,0x00,0x48,0x4a]`, `sqr 1` → `0x0a80428` `[0x28,0x04,0xa8,0x4a]`, `op 1, 0` → `0x178000c` `[0x0c,0x00,0x78,0x4b]`, `gpl 1` → `0x1a8003e` `[0x3e,0x00,0xa8,0x4b]`.
- RUN C: expression operands: `.equ SHIFT, 1` then `mvmva SHIFT, 0, 1+0, 3, 0` encodes as `mvmva 1, 0, 1, 3, 0`.
- RUN D (hazard): under `.set reorder`, `mtc2 $2, $0` then `rtps` produces the same `-show-encoding` sequence (same nops) as `mtc2 $2, $0` then `cop2 0x0180001`; check both with the same CHECK lines via two `--defsym` runs.

`gte-mnemonics-errors.s` (`not llvm-mc ... 2>&1 | FileCheck`):
- r3000a: `sqr 2` → `error: sf must be 0 or 1`; `mvmva 0, 4, 0, 0, 0` → `error: mx must be 0 to 3`; `mvmva 1, 0, 0` → `error: mvmva takes 5 operands`; `rtps 1` → `error: rtps takes no operands`; `sqr sym` (undefined symbol) → `error: expected an absolute expression`.
- `-mcpu=mips1` and `-mcpu=mips32r2`: `rtps`, `mvmva 1, 0, 0, 0, 0` → `error: unknown instruction`.
- `-triple=mips64-unknown-linux -mcpu=octeon`: `rtps` → `error: unknown instruction`.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `python build\bin\llvm-lit.py -sv llvm/test/MC/Mips/ps1/gte-mnemonics.s llvm/test/MC/Mips/ps1/gte-mnemonics-errors.s`
Expected: FAIL with `unknown instruction` on r3000a.

- [ ] **Step 3: Implement `MipsGTECommands.h`**

Header-only, `inline` functions, in the style of `MipsGTEHazards.h` (file header comment citing nugget `psyqo/gte-kernels.hh`, PSn00bSDK `inline_c.h`, psx-spx "GTE Opcode Summary"). Field-less commands have empty `Fields`.

- [ ] **Step 4: Implement `bool MipsAsmParser::parseGTECommand(const Mips::GTE::Command &C, StringRef Name, SMLoc NameLoc, OperandVector &Operands)`**

Called at the top of `parseInstruction`, before `mnemonicIsValid`, when `getSTI().hasFeature(Mips::FeatureGTE)` and `Mips::GTE::find(Name)` is non-null. Parse comma-separated operands with `getParser().parseAbsoluteExpression`, check the count and each `fieldMax`, then push `CreateToken("cop2", NameLoc)` and `CreateImm(MCConstantExpr::create(encode(...)), ...)`, and consume the end of statement. Errors as in Step 1.

- [ ] **Step 5: Build and run the tests**

Run: build, then the Step 2 command.
Expected: PASS.

- [ ] **Step 6: Run the ps1 MC suite**

Run: `python build\bin\llvm-lit.py -sv llvm/test/MC/Mips`
Expected: all pass (the printer is unchanged, so no existing output changes yet).

- [ ] **Step 7: Commit**

`[Mips] Assemble named GTE commands on r3000a (MIC-43)`

---

### Task 2: Printer and disassembler

**Files:**
- Modify: `llvm/lib/Target/Mips/MCTargetDesc/MipsInstPrinter.cpp` (`printInst`)
- Test: `llvm/test/MC/Disassembler/Mips/ps1/gte-mnemonics.txt`, `llvm/test/MC/Mips/ps1/gte-mnemonics.s` (new RUN), existing tests whose r3000a output changes

**Interfaces:**
- Consumes: `Mips::GTE::decode`, `Mips::GTE::Command`.

- [ ] **Step 1: Write the failing tests**

`gte-mnemonics.s` new RUNs:
- Round trip: `llvm-mc -mcpu=r3000a --defsym RAW=1` (text output) `> %t.s`; `FileCheck --implicit-check-not=cop2` with `CHECK-COUNT-128: mvmva` and one check per field-less name and per sqr/op/gpf/gpl form; then `llvm-mc -filetype=obj %t.s` and diff its `objdump -s` against the RAW object from Task 1.
- Print form: `mvmva 1, 0, 0, 3, 0` prints `mvmva	1, 0, 0, 3, 0`; `dcpl` prints `dpcl`.

`gte-mnemonics.txt` (disassembler):
- r3000a: `0x01 0x00 0x18 0x4a` → `rtps`; `0x12 0x60 0x48 0x4a` (0x0486012) → `mvmva 1, 0, 0, 3, 0`; `0x3f 0x04 0x18 0x4b` → `ncct`.
- near-miss on r3000a (print `cop2 N`): `rtps` with sf=0 (0x0100001); `sqr 1` without lm (0x0a80028); `rtps` with bits 20-24 = 0 (0x0080001); `cop2 0` .
- mips1: `0x01 0x00 0x18 0x4a` → `cop2 1572865`.
- `llvm-objdump -d --mcpu=r3000a` of an object prints `rtps`; without `--mcpu` it prints `cop2 0x180001`.

- [ ] **Step 2: Run them to verify they fail**

Run: `python build\bin\llvm-lit.py -sv llvm/test/MC/Mips/ps1/gte-mnemonics.s llvm/test/MC/Disassembler/Mips/ps1/gte-mnemonics.txt`
Expected: FAIL: `cop2 1572865` printed where `rtps` is expected.

- [ ] **Step 3: Implement printing**

In `printInst`'s first switch, `case Mips::COP2_CO:` when `STI.hasFeature(Mips::FeatureGTE)` and `decode` finds a command: print `\t<name>` and, for field commands, `\t` then the values joined by `, `; `printAnnotation`; return.

- [ ] **Step 4: Run the new tests**

Expected: PASS.

- [ ] **Step 5: Update existing tests whose r3000a output changes**

Run: `python build\bin\llvm-lit.py -sv llvm/test/MC/Mips llvm/test/MC/Disassembler/Mips llvm/test/CodeGen/Mips/ps1 llvm/test/tools/llvm-mca/Mips`
Expected: only r3000a RUNs that print a table word fail (e.g. `cop2-gte.s`, `cop2-gte.txt`, `gte-write-latency.s`, `cop2-gas-parity.s`). For each, change the r3000a CHECK to the name with a separate prefix when the same CHECK lines serve mips1 runs too; never change a mips1/mips32 expectation. Rerun: all pass.

- [ ] **Step 6: Commit**

`[Mips] Print GTE commands by name on r3000a (MIC-43)`

---

### Task 3: Macros, inline asm and docs

**Files:**
- Test: `llvm/test/MC/Mips/ps1/gte-mnemonics-macros.s`, `llvm/test/CodeGen/Mips/ps1/gte-inline-asm-names.ll`
- Create: `docs/ps1/gte.md`
- Modify: `docs/ps1/hazards.md` (H5: link to gte.md), `ps1/README.md` if it lists docs

- [ ] **Step 1: Write the tests**

`gte-mnemonics-macros.s` (r3000a, `-show-encoding`): `.macro RTPS` emitting `cop2 0x0280030` (deliberately rtpt's word) then `RTPS` → encodes rtpt's word; `.macro mvmva sf mx v cv lm` emitting `cop2 0x0400012|(\sf<<19)` then `mvmva 1,0,0,0,0` → the macro's word (0x0480012) — proves the macro won, not the instruction; PSn00bSDK's invocation form `nMVMVA(1, 0, 3, 3, 0)` with its `.macro nMVMVA sf mx v cv lm` still encodes two nops then `cop2 0x049e012` (`[0x12,0xe0,0x49,0x4a]`).

`gte-inline-asm-names.ll`: `llc -mtriple=mipsel-sony-psx -filetype=obj | llvm-objdump -d --mcpu=r3000a` of `call void asm sideeffect "rtps", ""()` and `"mvmva 1, 0, 0, 3, 0"` → prints `rtps` and `mvmva 1, 0, 0, 3, 0`.

- [ ] **Step 2: Run them**

Expected: PASS already (they pin behaviour of Tasks 1-2 and macro precedence). If one fails, that's a bug in Task 1/2: fix it there, with this test as the failing test.

- [ ] **Step 3: Write `docs/ps1/gte.md`**

Sections: what the names are and where they come from; the table of all 22 commands with word and cycles (from `commandCycles`); the field table with operand order and ranges; `dcpl`; what prints as `cop2 N` and why; macros win; use `llvm-objdump --mcpu=r3000a` (ELF flags can't tell an object is PS1 code); tests. Link from hazards.md H5 and from the docs list.

- [ ] **Step 4: Full check**

Run: `python build\bin\llvm-lit.py -sv llvm/test/MC/Mips llvm/test/MC/Disassembler/Mips llvm/test/CodeGen/Mips llvm/test/tools/llvm-mca/Mips`
Expected: all pass.

- [ ] **Step 5: Commit**

`[Mips] Document GTE mnemonics; pin macro precedence and inline asm (MIC-43)`
