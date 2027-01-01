# MIC-50 pre-RA scheduling on the R3000A: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Run the pre-RA MachineScheduler on the R3000A so independent work fills mult/div and load latency, with no test slower, bigger or deeper in stack than on `ps1/main`.

**Architecture:** Tell the generic scheduler the truth about the R3000A (one HI/LO accumulator) by reserving the DSP-only accumulators on CPUs without DSP, then enable the scheduler for `IsR3000A`. Each regression the bench then shows is traced to one function, explained, and fixed in the compiler with its own lit test.

**Tech Stack:** LLVM Mips backend (C++, TableGen output), lit/FileCheck, ps1-toolchain-bench (PCSX-Redux cycles, nugget GCC 16.2 reference), Zig fork (for the .zig tests).

**Spec:** `docs/superpowers/specs/2027-01-01-mic-50-sched-mult-div-design.md`

## Global Constraints

- Merge only when, at -Os and -O2: every test passes; no test takes more cycles than on `ps1/main` (c0cdb7d); no test newly slower than GCC; no test's text or data/bss grows; no function in a test's own code gains a stack frame or a larger one.
- Other MIPS CPUs: behaviour unchanged (their lit RUN lines prove it). DSP CPUs keep four accumulators.
- No per-benchmark flags or heuristics keyed to one test.
- check-llvm-codegen-mips and check-llvm-mc-mips green.
- A regression that cannot be fixed cleanly: stop and bring it to the user.
- Worktree `G:\git\llvm-ps1-worktrees\MIC-50`, branch `MIC-50-sched-mult-div-latency`; build with `ps1\scripts\build.ps1 <target>`.
- Temp files only under the session scratchpad (`...\scratchpad\mic50\`).

## Review Focus

1. DSP CPUs (`-mattr=+dsp`, mips32r2/r6): AC1–AC3 still allocatable. Existing `test/CodeGen/Mips/dsp-*` and `llvm-ir/mul.ll`-style tests cover it; Task 1 runs them.
2. Inline asm naming `$ac1`…`$ac3` on a non-DSP CPU: reserving them must not turn a clobber into a crash. Task 1 adds a RUN line.
3. HI/LO hazards after scheduling: `mfhi`/`mflo` followed within two instructions by `mult`/`div`/`mthi`/`mtlo`. `hilo-hazard*.{ll,mir}` and `sched-hazards.mir` must stay green untouched (Task 2).
4. `-O0`: scheduler must stay off (no `enableMachineScheduler` effect at O0 — the pass isn't in the O0 pipeline). Task 2 checks `r3000a-cpu.ll`/O0 tests stay green.
5. Stack growth from register pressure: the scheduler lengthening live ranges so a leaf gains a frame. Task 3's gate table and every Task 4 fix check `addiu $sp` per function.

---

### Task 1: One accumulator on CPUs without DSP

**Files:**
- Create: `llvm/test/CodeGen/Mips/ps1/misched-one-accumulator.ll`
- Modify: `llvm/lib/Target/Mips/MipsRegisterInfo.cpp` (`getReservedRegs`)

**Interfaces:**
- Produces: on `!hasDSP()`, `AC1`–`AC3`, `HI1`–`HI3`, `LO1`–`LO3` (and their `_64`/`AC*_64` forms if they exist in `MipsRegisterInfo.td`) are reserved, so `RegisterClassInfo::computePSetLimit` drops the `ACC64DSP`/`HI32DSP`/`LO32DSP` pressure-set limits to one accumulator's worth.

- [ ] **Step 1: Write the failing test.** Model the `fixed` loop from the bench's `micro/mult-div/main.c`: two independent widening multiplies (`sext i32 → i64`, `mul i64`, `lshr 32`/`trunc`) whose results are combined. RUN lines:
  - `llc -mtriple=mipsel-sony-psx -O2 -enable-misched` → `CHECK-NOT: mthi`, `CHECK-NOT: mtlo`, `CHECK-NOT: addiu $sp`, and each `mult` followed by its `mfhi`/`mflo` before the next `mult` (`CHECK: mult` / `CHECK: mf{{hi|lo}}` / `CHECK: mult`).
  - same with `-O3`.
  - `llc -mtriple=mipsel -mcpu=mips32r2 -mattr=+dsp -O2` → accepts the file (`CHECK-LABEL` only): DSP path still compiles.
  - inline-asm function clobbering `~{$ac1}` on psx → compiles (`CHECK-LABEL`).
- [ ] **Step 2: Run it, expect RED.** `build\bin\llvm-lit -v llvm\test\CodeGen\Mips\ps1\misched-one-accumulator.ll`. Expected: FAIL on `CHECK-NOT: mtlo` (the spill seen in recon). If the inline-asm line fails instead, the clobber case needs handling before the reservation lands.
- [ ] **Step 3: Implement.** In `getReservedRegs`, when `!Subtarget.hasDSP()`, reserve the DSP-only accumulators and their halves. Comment: the R3000A (and every non-DSP MIPS) has one HI/LO; reserving the rest makes the pressure-set limits true.
- [ ] **Step 4: Run it, expect GREEN.** Build `llc` (`ps1\scripts\build.ps1 llc`), rerun lit. Expected: PASS.
- [ ] **Step 5: Regression suites.** `ps1\scripts\build.ps1 check-llvm-codegen-mips` and `check-llvm-mc-mips`. Expected: 0 unexpected failures (baseline 1064 pass/5 XFAIL/3 unsupported + the new test; 470/19).
- [ ] **Step 6: Commit** the test and `MipsRegisterInfo.cpp` by path.

### Task 2: Enable the pre-RA scheduler on the R3000A

**Files:**
- Create: `llvm/test/CodeGen/Mips/ps1/misched-r3000a.ll`
- Modify: `llvm/lib/Target/Mips/MipsSubtarget.h`, `MipsSubtarget.cpp`

**Interfaces:**
- Consumes: Task 1's reservation.
- Produces: `bool MipsSubtarget::enableMachineScheduler() const override` returning `IsR3000A`.

- [ ] **Step 1: Find the shape.** Pick a small function where `llc -O2` and `llc -O2 -enable-misched` differ today for the better on psx (fewer `nop`s after loads, or work placed before `mflo` that post-RA could not move because RA reused a register). Diff both outputs on candidates in scratch; keep the smallest.
- [ ] **Step 2: Write the test** with three RUN lines: psx -O2 and psx -Os (the improved order, `CHECK-NEXT` through the key sequence), and `-mcpu=mips32 -O2` with its own prefix locking today's mips32 output (shows other CPUs are untouched).
- [ ] **Step 3: Run it, expect RED** on the psx prefixes only.
- [ ] **Step 4: Implement** the override; comment cites MIC-50 and the MIC-47 model.
- [ ] **Step 5: GREEN**, then both check suites. Existing psx tests whose output changes: each diff is read; a change is accepted (regenerated with `utils/update_llc_test_checks.py` where the file uses it, hand-edited otherwise) only if it is equal-or-better in instruction count and nops, and HI/LO hazard tests (`hilo-hazard*`, `sched-hazards.mir`) must pass unmodified. Any worse diff is a Task 4 item.
- [ ] **Step 6: Commit** by path.

### Task 3: Measure against the gate

**Files:**
- Create (scratch): `...\scratchpad\mic50\tools.toml` — copy of the bench's `tools.toml` with `[clang] bin = "G:/git/llvm-ps1-worktrees/MIC-50/build/bin"`.
- Create (scratch): `...\scratchpad\mic50\gate.py` — reads two `report.json`s plus the clang `02-main.o`/ELF disassembly per test and prints per-test, per-opt: cycles Δ vs baseline, cycles vs GCC, text/data/bss Δ, and every function whose `addiu $sp, $sp, -N` is new or larger.

- [ ] **Step 1:** Build the bench tool set (`ps1\scripts\build.ps1` default target).
- [ ] **Step 2:** From `G:\git\ps1-toolchain-bench`: `python -I bench.py run --tools <scratch tools.toml> --report-dir <scratch>\run-N`. Expected: every clang test passes (Zig tests are unaffected until Task 5).
- [ ] **Step 3:** `python -I <scratch>\gate.py baseline\report.json <run-N>\report.json`. Expected: a table; record every row that breaks the gate in the ledger. Before-state for the function-frame check comes from a run of c0cdb7d's `build\bin` (the main checkout's) into `<scratch>\run-base`, done once.

### Task 4: Fix each regression at its root cause (repeat per item)

Known items: psmplayer -O2 (+81K), int-libcalls (+28K), float-ops (+3K), section-gc (+200), plus whatever Task 3 adds. mult-div should be gone after Task 1; if not, it is an item.

For each item:
- [ ] **Step 1: Localize.** Rebuild that test's clang object with and without `-mllvm -enable-misched=false` (via `CCC_OVERRIDE_OPTIONS`); compare per-function instruction counts, nops, frames; find the function(s) responsible (PCSX-Redux profiling if counts don't explain the cycles).
- [ ] **Step 2: Explain.** Reduce to `.ll`; state the cause in one sentence in the ledger (e.g. missing latency in the model, wrong pressure limit, policy choice). Under systematic-debugging: no fix without this sentence.
- [ ] **Step 3: RED lit test** under `llvm/test/CodeGen/Mips/ps1/` showing the bad code.
- [ ] **Step 4: Fix** through the generic hooks: the R3000A model (`MipsScheduleR3000A.td`), pressure limits, `overrideSchedPolicy`, or a DAG mutation. No test-specific logic.
- [ ] **Step 5: GREEN**, both check suites, commit by path, re-run Task 3's bench and gate.
- If no clean fix exists: stop and ask the user (spec rule). If the item only regresses at -Os and can't be fixed, the fallback the spec allows is enabling at -O2 only (via `overrideSchedPolicy`/opt-level check), recorded with the reason.

### Task 5: Close the gate and hand off

- [ ] **Step 1:** Final Task 3 run: gate table clean at -Os and -O2. Save it to scratch for the PR body.
- [ ] **Step 2:** Rebuild Zig's LLVM prefix from this branch (`build-zig-llvm` → `G:\git\ps1-tools\llvm-ps1-mt-20270101`, as for MIC-171) and Zig (`build-20270101`), clear `build\zig-cache`, re-run the full bench with the scratch tools.toml. Expected: 47/47 pass; Zig rows also meet the gate.
- [ ] **Step 3:** Both check suites one last time.
- [ ] **Step 4:** Final whole-branch review, then PR `MIC-50-sched-mult-div-latency` → `ps1/main` with the gate table; after merge, re-save the bench baseline in a harness PR, delete branches, Linear comment then Done.
