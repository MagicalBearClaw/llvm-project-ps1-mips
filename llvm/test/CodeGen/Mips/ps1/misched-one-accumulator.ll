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
; RUN: llc < %s -mtriple=mipsel-sony-psx -O2 | FileCheck %s --check-prefixes=CHECK,DEFAULT
; RUN: llc < %s -mtriple=mipsel-sony-psx -O3 | FileCheck %s --check-prefixes=CHECK,DEFAULT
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


; A signed-by-unsigned widening multiply is a multu plus a correcting mult.
; Instruction selection keeps its ILP list scheduler on the R3000A, which reads
; the multu's HI/LO before the correcting mult; the source-order selector that
; the machine scheduler would otherwise bring in issues the mult first and
; HI/LO is spilled (mult-div's fixed loop, MIC-50).
define i32 @mixed_sign(ptr %p, i32 %scale) {
; DEFAULT-LABEL: mixed_sign:
; DEFAULT-NOT:   addiu $sp
; DEFAULT-NOT:   mtlo
; DEFAULT-NOT:   mthi
; DEFAULT:       jr $ra
entry:
  %conv1 = zext nneg i32 %scale to i64
  br label %for.body

exit:
  ret i32 %xor

for.body:
  %i = phi i32 [ 0, %entry ], [ %inc, %for.body ]
  %acc = phi i32 [ 0, %entry ], [ %xor, %for.body ]
  %arrayidx = getelementptr inbounds nuw i32, ptr %p, i32 %i
  %0 = load i32, ptr %arrayidx, align 4
  %conv = sext i32 %0 to i64
  %mul = mul nsw i64 %conv, %conv1
  %shr = lshr i64 %mul, 16
  %conv2 = trunc i64 %shr to i32
  %add = add i32 %acc, %conv2
  %mul4 = mul i32 %0, 3
  %xor = xor i32 %add, %mul4
  %inc = add nuw nsw i32 %i, 1
  %done = icmp eq i32 %inc, 128
  br i1 %done, label %exit, label %for.body
}

; The divide-by-zero check ends a block after each divide, so the read of the
; first divide's HI/LO and the second divide are in the next scheduling
; region, where the first value comes in from outside. The reads of it must
; still go first, or HI/LO is spilled and the function gains a frame.
define i32 @quot_rem(i32 %a, i32 %b, i32 %c, i32 %d) {
; DEFAULT-LABEL: quot_rem:
; DEFAULT-NOT:   addiu $sp
; DEFAULT-NOT:   mtlo
; DEFAULT-NOT:   mthi
; DEFAULT:       jr $ra
  %q = sdiv i32 %a, %b
  %r = srem i32 %c, %d
  %s = add i32 %q, %r
  ret i32 %s
}

; The same at -Os (optsize).
define i32 @quot_rem_os(i32 %a, i32 %b, i32 %c, i32 %d) optsize {
; DEFAULT-LABEL: quot_rem_os:
; DEFAULT-NOT:   addiu $sp
; DEFAULT-NOT:   mtlo
; DEFAULT-NOT:   mthi
; DEFAULT:       jr $ra
  %q = sdiv i32 %a, %b
  %r = srem i32 %c, %d
  %s = add i32 %q, %r
  ret i32 %s
}

; A chain of 64-bit multiplies expands to several multu/mult each. The
; instruction selector interleaves them, issuing a multiply before the
; previous HI/LO value has been read; only ordering by value (not by input
; position) keeps the allocator from spilling HI/LO (zig/hello's float
; formatting, MIC-50).
define i64 @mul64_chain(i64 %a, i64 %b, i64 %c) {
; DEFAULT-LABEL: mul64_chain:
; DEFAULT-NOT:   addiu $sp
; DEFAULT-NOT:   mtlo
; DEFAULT-NOT:   mthi
; DEFAULT:       jr $ra
  %p = mul i64 %a, %b
  %q = mul i64 %p, %c
  %r = mul i64 %q, %a
  ret i64 %r
}
