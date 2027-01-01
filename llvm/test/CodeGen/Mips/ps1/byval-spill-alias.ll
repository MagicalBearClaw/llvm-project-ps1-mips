; O32 passes the first 16 bytes of a byval argument in $a0-$a3, and the callee
; spills those registers to the argument's home slots a whole word at a time.
; For an 11-byte struct the last spilled word covers bytes 8-11, one byte more
; than the IR object has. The spill must still stay ahead of the loads of bytes
; 9 and 10: alias analysis must not be told it is a 4-byte access to an 11-byte
; object, or it answers "no alias" (MIC-171, found as Zig's c-abi S11 test).
; RUN: llc -mtriple=mipsel-sony-psx -O2 < %s | FileCheck %s
; RUN: llc -mtriple=mipsel-sony-psx -O3 < %s | FileCheck %s
; RUN: llc -mtriple=mipsel-unknown-elf -mcpu=mips32 -O2 < %s | FileCheck %s

define i32 @first(ptr readonly byval([11 x i8]) align 1 %s, i32 %b) {
; CHECK-LABEL: first:
; CHECK-NOT:   lbu
; CHECK:       sw $6, 8($sp)
; CHECK-DAG:   lbu ${{[0-9]+}}, 9($sp)
; CHECK-DAG:   lbu ${{[0-9]+}}, 10($sp)
; CHECK:       jr $ra
  %p8 = getelementptr inbounds i8, ptr %s, i32 8
  %p9 = getelementptr inbounds i8, ptr %s, i32 9
  %p10 = getelementptr inbounds i8, ptr %s, i32 10
  %v8 = load i8, ptr %p8
  %v9 = load i8, ptr %p9
  %v10 = load i8, ptr %p10
  %e8 = zext i8 %v8 to i32
  %e9 = zext i8 %v9 to i32
  %e10 = zext i8 %v10 to i32
  %s1 = shl i32 %e9, 8
  %s2 = shl i32 %e10, 16
  %o1 = or i32 %e8, %s1
  %o2 = or i32 %o1, %s2
  %r = add i32 %o2, %b
  ret i32 %r
}

define i32 @second(i32 %a, ptr readonly byval([11 x i8]) align 1 %s) {
; CHECK-LABEL: second:
; CHECK-NOT:   lbu
; CHECK:       sw $7, 12($sp)
; CHECK-DAG:   lbu ${{[0-9]+}}, 13($sp)
; CHECK-DAG:   lbu ${{[0-9]+}}, 14($sp)
; CHECK:       jr $ra
  %p8 = getelementptr inbounds i8, ptr %s, i32 8
  %p9 = getelementptr inbounds i8, ptr %s, i32 9
  %p10 = getelementptr inbounds i8, ptr %s, i32 10
  %v8 = load i8, ptr %p8
  %v9 = load i8, ptr %p9
  %v10 = load i8, ptr %p10
  %e8 = zext i8 %v8 to i32
  %e9 = zext i8 %v9 to i32
  %e10 = zext i8 %v10 to i32
  %s1 = shl i32 %e9, 8
  %s2 = shl i32 %e10, 16
  %o1 = or i32 %e8, %s1
  %o2 = or i32 %o1, %s2
  %r = add i32 %o2, %a
  ret i32 %r
}
