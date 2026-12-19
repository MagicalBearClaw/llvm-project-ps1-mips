# compiler-rt builtins for the PlayStation

The psx driver links `lib/clang/<ver>/lib/mipsel-sony-psx/libclang_rt.builtins.a`
by default. Build it with the just-built clang:

```
ninja -C build builtins
```

`ps1/cmake/psx-builtins.cmake` configures it, and `ps1-dev.cmake` includes that
file. A build directory configured before MIC-30 needs
`ps1\scripts\configure.ps1 -Fresh` once: the host DLLs (LTO, LLVM-C, Remarks)
must be off, because CMake rejects their imported targets in a bare-metal build.

The library is recompiled whenever `clang.exe` is newer than its objects
(`ps1/cmake/psx-builtins-depend-on-clang.cmake`). Stock LLVM does not do this:
the archive would keep code from the old compiler, so a codegen fix would not
reach it. A build directory configured before MIC-142 gets this after running
`ps1\scripts\configure.ps1` once.

## What differs on psx

Everything below is guarded by `__psx__`, or by the triple in CMake. Other MIPS
targets get the same code as upstream.

| Part | psx behaviour |
|---|---|
| `mips/psx_atomic.c` | `__sync_*_N` and `__atomic_*_N` (1, 2, 4, 8 bytes) and the generic `__atomic_*`, done with interrupts masked |
| `__clear_cache` | calls BIOS `FlushCache`, A(44h); the generic MIPS version uses `rdhwr`, which the R3000A does not have |
| NaN results | follow the legacy MIPS encoding and libgcc's rules |

### Atomics

They are here rather than in the harness's `runtime/` because the compiler
itself emits the calls (MIC-23), so any program clang compiles may need them.

Each function saves SR, clears IEc, waits two instructions for the write to take
effect (H7), does plain loads and stores, and restores SR. Restoring the saved
value keeps interrupts off for a caller that had them off.

* Masking only protects against interrupt handlers on the CPU. It does not
  order anything against DMA.
* If a handler changes the interrupted program's SR between the `mfc0` and the
  `mtc0`, the change is overwritten.
* The generic functions copy byte by byte with interrupts off, so large atomic
  objects add interrupt latency. `__atomic_is_lock_free` is false for them.
* libgcc has no atomics for this target.

### NaNs

MIPS I uses the legacy encoding, where a set leading significand bit means
*signaling*. Upstream compiler-rt returns IEEE 754-2008 NaNs, which are signaling
under it. On psx:

* an invalid operation gives `0x7fbfffff` (`0x7ff7ffffffffffff` for double);
* a single NaN operand keeps its sign and payload; a signaling one is quieted by
  clearing the leading bit, and becomes the default NaN if nothing is left;
* of two NaN operands the first is returned, unless either is signaling, which
  gives the default NaN.

Clang's own constant folding still produces `0x7fc00000` for `0.0f / 0.0f`.

## Tests

They run in PCSX-Redux from the harness (ps1-toolchain-bench, `micro/`):

* `softfloat` and `int-libcalls` compare with libgcc's output, bit for bit;
* `atomics` checks every operation, that SR is preserved, and that a VBlank
  handler racing the main program loses no update;
* `clear-cache` rewrites code in RAM and runs it. It runs stale code if the
  flush is removed.

The interpreter appears to take interrupts only at taken branches (inferred from
running the test with the masking removed), so the race test can
catch missing masking in the generic functions but not in the sized ones, whose
windows have no taken branch. For those, the evidence is the disassembly until
MIC-40 runs on hardware.
