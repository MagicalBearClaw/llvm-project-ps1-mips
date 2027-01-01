# MIC-50: schedule independent work across mult/div latency

## Intent

`mult` (6/9/13 cycles by the size of rs) and `div` (36 cycles) run beside the
R3000A pipeline; `mfhi`/`mflo` stall until the result is ready. A scheduler
that knows the R3000A's latencies (MIC-47's model) can put independent work in
that window. At -O2 and -Os the Mips backend runs no pre-RA machine scheduler,
so this work is left on the table, along with the load-delay NOPs it would also
fill (MIC-48 measured ~100 fewer load NOPs per level with it on).

The user's goal (2027-01-01): clang code **on par with or better than nugget's
GCC 16 in both speed and memory** on the PS1. Every slowdown the change causes
is investigated to its root cause; none is waved through.

## Goals

- Turn on the pre-RA MachineScheduler for the R3000A (`-mcpu=r3000a`, the psx
  default) at the levels where it pays.
- Keep the HI/LO hazard rules: the hazard padding after `mfhi`/`mflo` and the
  MIC-13/MIC-18 rules stay correct (existing lit tests).
- Fix every regression the scheduler causes, each at its root cause with its
  own lit test.

## Non-goals

- Multiply-by-constant expansion to shifts/adds (`fnv1a`): MIC-174.
- One `mult` for a mixed-sign widening multiply (`fixed`): MIC-163.
- Operand order for fast multiplies: MIC-153.
- Other MIPS CPUs: behaviour unchanged (their own lit RUN lines prove it).

## Anti-goals

- Faster but bigger: a test whose text, data or stack grows to buy cycles is a
  regression under the memory goal.
- Per-benchmark tuning flags or heuristics keyed to one test.

## Constraints

- One ticket, one branch/PR; TDD; no upstreaming; hardware-faithful timing.
- Measure with the harness (PCSX-Redux cycles, nugget GCC 16.2 as reference).

## What we know

- With `-mllvm -enable-misched` today (ticket comments, re-checked on c0cdb7d
  for mult-div): coremark -Os −317K, -O2 −83K; dhrystone −100K; modplayer −30K
  to −68K; gpdplayer −27K; small-data −14.5K; sched −13K. Worse: mult-div +33K
  (both levels), psmplayer -O2 +81K, int-libcalls +28K, float-ops +3K,
  section-gc +200.
- **mult-div, root cause found:** in `fixed` the scheduler issues the second
  multiply before reading the first. The R3000A has one HI/LO pair (`ACC64` =
  `AC0`), but LLVM's pressure set for accumulators also covers `ACC64DSP`'s
  four, so the scheduler believes it has four. The register allocator then
  spills HI/LO through the stack (`mflo`/`sw` … `lw`/`mtlo`): +18 instructions
  per iteration and a new stack frame.
- The other four regressions are not yet explained.

## Approaches

1. **Turn on the generic MachineScheduler for r3000a and fix what it breaks
   (chosen).** The generic scheduler already hoists long-latency ops and sinks
   their uses from the MIC-47 model; the work is telling it the truth (one
   accumulator, etc.) and fixing each regression. Smallest code, broadest win.
2. A custom Mips pre-RA pass that only moves mult/div early and mfhi/mflo late.
   Narrow, duplicates what the scheduler does, and leaves the load-NOP and
   coremark/dhrystone gains unclaimed.
3. A custom `MachineSchedStrategy` for the R3000A. Only if approach 1's fixes
   cannot be expressed through the generic scheduler's hooks (pressure sets,
   latencies, DAG mutations). Held in reserve.

## Design

1. `MipsSubtarget::enableMachineScheduler()` returns true on the R3000A.
2. Accumulator pressure: on CPUs without DSP, the accumulator pressure set's
   limit is 1 (`getRegPressureSetLimit`), so the scheduler never keeps two
   HI/LO results live. Lit test: two independent widening multiplies read in
   order, no `mthi`/`mtlo`, no stack frame.
3. Investigate psmplayer, int-libcalls, float-ops and section-gc with the
   scheduler on: find the function that regresses, compare before/after code,
   name the cause, fix it in the compiler with a lit test. If a cause is a
   missing cost/latency in the model, fix the model; if it is the generic
   scheduler's policy, use its hooks (e.g. `overrideSchedPolicy`).
4. Re-run the full bench after each fix; report per-test cycle, text and stack
   deltas against `ps1/main` and against GCC.

## Gate (merge only when all hold, at -Os and -O2)

- Every test passes (correctness).
- No test takes more cycles than on `ps1/main` (c0cdb7d).
- No test newly slower than GCC.
- No test's text or data/bss grows against `ps1/main`, and no function in a
  test's own code gains a stack frame or a larger one (the report's Frames
  column, plus each function's `addiu $sp` from the disassembly). Existing
  size gaps to GCC belong to MIC-52 and are reported, not gated.
- check-llvm-codegen-mips and check-llvm-mc-mips green.

If a regression cannot be fixed cleanly, stop and bring it to the user rather
than merge.

## Left to the builder

- Where exactly the accumulator limit is expressed (pressure-set override vs a
  register-class/pressure-set change in tablegen), as long as DSP CPUs keep 4.
- Whether the scheduler runs at -Os as well as -O2: decided by the gate — on at
  both if both pass, else only where it passes, with the reason recorded.
- Lit test shapes and names under `llvm/test/CodeGen/Mips/ps1/`.
