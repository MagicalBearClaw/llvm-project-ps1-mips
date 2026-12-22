// GCC accepts a register's ABI name with a `$` in inline asm, as in
// `"$t0"`; PSn00bSDK's GTE macros list their clobbers that way (MIC-150).
// The `$` spellings name the same register as the bare ABI names, for o32
// and for the new ABIs, where t0 is $12.
//
// RUN: %clang_cc1 -triple mipsel-sony-psx -emit-llvm -o - %s \
// RUN:   | FileCheck --check-prefixes=CHECK,O32 %s
// RUN: %clang_cc1 -triple mips64el-unknown-linux-gnuabi64 -target-abi n64 \
// RUN:   -emit-llvm -o - %s | FileCheck --check-prefixes=CHECK,N64 %s

// CHECK-LABEL: @clobbers(
// O32: ~{$1},~{$2},~{$8},~{$9},~{$16},~{$24},~{$26},~{$31}
// N64: ~{$1},~{$2},~{$12},~{$13},~{$16},~{$24},~{$26},~{$31}
void clobbers(void) {
  __asm__ volatile("" ::: "$at", "$v0", "$t0", "$t1", "$s0", "$t8", "$k0",
                   "$ra");
}

// Same as the bare names.
// CHECK-LABEL: @bare(
// O32: ~{$1},~{$2},~{$8},~{$9},~{$16},~{$24},~{$26},~{$31}
// N64: ~{$1},~{$2},~{$12},~{$13},~{$16},~{$24},~{$26},~{$31}
void bare(void) {
  __asm__ volatile("" ::: "at", "v0", "t0", "t1", "s0", "t8", "k0", "ra");
}

// CHECK-LABEL: @register_variable(
// O32: call void asm sideeffect "", "{$8},
// N64: call void asm sideeffect "", "{$12},
void register_variable(int v) {
  register int x __asm__("$t0") = v;
  __asm__ volatile("" : : "r"(x));
}
