; The R3000A, like every MIPS without the DSP ASE, has one HI/LO pair, so a
; multiply overwrites the one before it. The pre-RA scheduler used to issue the
; second widening multiply before reading the first (it weighs pressure only
; among ready nodes, and the multiply is pending for its latency), and the
; register allocator spilled HI/LO through the stack and gave the function a
; frame. MipsAccumulatorOrder now keeps the reads ahead of the next def
; (MIC-50). DSP CPUs have four accumulators and keep the old freedom.
;
; RUN: llc < %s -mtriple=mipsel-sony-psx -O2 -enable-misched | FileCheck %s
; RUN: llc < %s -mtriple=mipsel-sony-psx -O3 -enable-misched | FileCheck %s
; RUN: llc < %s -mtriple=mipsel -mcpu=mips32r2 -mattr=+dsp -O2 \
; RUN:   -enable-misched | FileCheck %s --check-prefix=DSP

define i32 @two_products(i32 %a, i32 %b, i32 %c, i32 %d) {
; CHECK-LABEL: two_products:
; CHECK-NOT:   addiu $sp
; CHECK-NOT:   mtlo
; CHECK-NOT:   mthi
; CHECK:       mult $4, $5
; CHECK-NOT:   mult
; CHECK:       mf{{hi|lo}}
; CHECK-NOT:   mult
; CHECK:       mf{{hi|lo}}
; CHECK-NOT:   mtlo
; CHECK-NOT:   mthi
; CHECK:       mult $6, $7
; CHECK-NOT:   mtlo
; CHECK-NOT:   mthi
; CHECK-NOT:   addiu $sp
; CHECK:       jr $ra
; DSP-LABEL:   two_products:
; DSP:         jr $ra
  %a64 = sext i32 %a to i64
  %b64 = sext i32 %b to i64
  %p = mul i64 %a64, %b64
  %ps = lshr i64 %p, 16
  %pt = trunc i64 %ps to i32
  %c64 = sext i32 %c to i64
  %d64 = sext i32 %d to i64
  %q = mul i64 %c64, %d64
  %qs = lshr i64 %q, 16
  %qt = trunc i64 %qs to i32
  %r = xor i32 %pt, %qt
  ret i32 %r
}

