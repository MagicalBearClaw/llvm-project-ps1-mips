# R3000A scheduling model

`-mcpu=r3000a`, the default CPU for `mipsel-sony-psx`, has its own scheduling
model: `llvm/lib/Target/Mips/MipsScheduleR3000A.td`. Before it, r3000a used
the generic interAptiv model. That model knew nothing of the GTE and gave a
multiply 4 cycles.

The figures come from psx-spx,
[CPU Specifications](https://psx-spx.consoledev.net/cpuspecifications/) and
[GTE](https://psx-spx.consoledev.net/geometrytransformationenginegte/).

## What it models

The CPU issues one instruction a cycle, in order. The multiply/divide unit and
the GTE run beside it. A result that is ready N cycles after its instruction
has latency N + 1. psx-spx: between a fast `multu` and `mflo`, "one can insert
up to six (cached) ALU opcodes ... without additional slowdown".

| Instructions | Latency | Waits for |
|---|---|---|
| ALU, stores, branches, `mtc0`, `mthi`, `mtlo` | 1 | |
| Loads, `mfc0` | 2 | |
| `mult`, `multu` | 14 (13 cycles) | |
| `div`, `divu` | 37 (36 cycles) | |
| `mfhi`, `mflo` | 1 | the multiply or divide |
| `mtc2`, `ctc2`, `lwc2` | 1 | |
| `mfc2`, `cfc2` | 2 | the running GTE command |
| `swc2` | 1 | the running GTE command |
| `cop2` | 1 | the running GTE command, then holds the GTE for its cycles + 1 |

* **Multiply.** It takes 6, 9 or 13 cycles, depending on the value of rs.
  The model can't know that value, so it uses 13 like GCC, whose R3000
  description has 12. An instruction scheduled into the shadow of a fast
  multiply costs nothing. A stall after a slow one costs up to 7 cycles.
* **GTE commands.** The cycles come from the command's bits 0-5, by the table
  in psx-spx (`MipsGTE::commandCycles` in `MipsGTEHazards.h`). The sf, mx, v,
  cv and lm fields don't change them. A function code that isn't a command
  holds the GTE for one cycle.
* **Load delay.** No interlock: the next instruction runs and reads the old
  value. The hazard passes guarantee that it doesn't use the result
  ([hazards.md](hazards.md)). Latency 2 makes the scheduler look for an
  instruction to put between them.
* **Write-back.** Instructions after a load, multiply or divide complete
  before it (`RetireOOO`). Otherwise llvm-mca's in-order pipeline holds them
  back, which the CPU doesn't do.

Left out on purpose: stalls that halt the whole CPU whatever the order of the
code. These are reads from main RAM (no data cache), a full write queue, and
I-cache misses.

## Where it is used

* **llvm-mca**: `llvm-mca -mtriple=mipsel-sony-psx -mcpu=r3000a`. Pass
  `-call-latency=1` for a trace that includes the called code. Otherwise
  llvm-mca charges every `jal` 100 cycles.
* **Post-RA scheduler** from `-O1`, `-Os` included (MIC-48), with the
  hazard recognizer of [hazards.md](hazards.md), H1. Mips doesn't run the
  pre-RA MachineScheduler. It would save more load delay `nop`s, but it
  made micro/mult-div 10% slower. Scheduling around mult/div is MIC-50.

## Branch delay slots

`MipsDelaySlotFiller` fills each branch, jump and call slot after scheduling.
Upstream it only searches backward, in the slot's own block. On the R3000A
it also searches where GCC's reorg does (MIC-49):

* **After a call.** An instruction after a `jal` that doesn't touch memory,
  a caller-saved register or `$ra` runs in the slot, before the callee.
* **In a successor block.** If nothing before a branch can move, the first
  movable instruction of a successor goes in the slot, with a copy in the
  slot of every other branch into that block. The likelier successor is
  tried first, then the other. After a conditional branch the instruction
  also runs on the other path, so it must not write a register live there.
  It can't be a store, and a load must be from the stack or the constant
  pool, or at a constant offset from `$sp`. Volatile loads never move.
  `$sp` may be read but not written.
* **Past CFI instructions.** A prologue store can fill the slot. Its CFI
  instruction moves to just after the slot, where the store now runs: after
  a call, or at the start of the next block for a branch. CFI rules apply in
  address order, so `.debug_frame` stays exact.

On MIPS I a load put in a slot is checked against what runs next on every
path. That is the first instruction left in the successor, and the other
target of a conditional branch. `MipsBranchExpansion` doesn't look inside
delay slots, so the filler must get this right. The filler also leaves an
instruction alone if taking it would put a load's user right after the load:
that would only move the `nop`. Other CPUs keep the backward search, and the
`-disable-mips-df-forward-search` and `-disable-mips-df-succbb-search`
options still apply.

Filled slots on the benchmark corpus (C code, linked ELFs):

| | clang before | clang after | GCC 16 |
|---|---|---|---|
| -O2 | 62.3% | 82.6% | 76.8% |
| -Os | 59.6% | 81.1% | 75.0% |

## Validation

`llvm/test/tools/llvm-mca/Mips/R3000A/stalls.s` checks every latency and
interlock above, and every GTE command.

Against PCSX-Redux 31613 (MIC-47), on the executed instruction stream of each
function's first call (callees included):

1. Redux charges 2 cycles an instruction (BIAS), +1 a data access (+2 for
   `swl`/`swr`). A mult/div or GTE result is ready N + 2 cycles after its
   instruction. A simulation of these rules reproduces every cycle of Redux's
   count on all 40 traces.
2. The same simulation at one cycle an instruction, with ready at N + 1, is
   the hardware. Each multiply's N comes from its rs value at run time.
3. llvm-mca on the same stream equals that hardware simulation with every
   multiply at 13 cycles, on all 40 traces (micro/sched, micro/mult-div,
   micro/load-delay, examples/psn00b-gte and CoreMark functions, built by
   GCC and clang at -Os and -O2).

So llvm-mca differs from the hardware only where a multiply is faster than 13:

| Code | Multiplies | llvm-mca stall vs hardware |
|---|---|---|
| No multiplies (fir and sums at -O2, crc32, walk, ...) | | equal |
| Divides (`divide`, `sdivide`) | | equal |
| `fnv1a`: by the FNV prime | slow | +0.1% |
| psn00b-gte `run` | mostly slow | +3.9% |
| `blend`, `fixed`, FIR at -Os, CoreMark matrix | fast or medium | +46% to +149% |

Across the harness corpus, 69% of executed multiplies are fast, 17% medium
and 14% slow.
