; r3000a has its own scheduling model (MIC-47, MipsScheduleR3000A.td). At -O3
; the post-RA scheduler uses it: a multiply's result is up to 13 cycles late,
; so mflo goes after every independent instruction. The generic model gave it
; 4 cycles, and mflo came after only two.
;
; RUN: llc < %s -mtriple=mipsel-sony-psx -O3 | FileCheck %s
; RUN: llc < %s -mtriple=mipsel-sony-psx -mcpu=r3000a -O3 | FileCheck %s

define i32 @mflo_after_independent_work(i32 %a, i32 %b, i32 %c, i32 %d, ptr %p) {
; CHECK-LABEL: mflo_after_independent_work:
; CHECK:       mult $4, $5
; CHECK-NEXT:  addiu $2, $6, 7
; CHECK-NEXT:  lw $3, 16($sp)
; CHECK-NEXT:  xor $2, $2, $7
; CHECK-NEXT:  sll $2, $2, 3
; CHECK-NEXT:  subu $2, $2, $6
; CHECK-NEXT:  sw $2, 0($3)
; CHECK-NEXT:  mflo $1
; CHECK-NEXT:  jr $ra
; CHECK-NEXT:  addu $2, $1, $2
  %m = mul i32 %a, %b
  %x = add i32 %c, 7
  %y = xor i32 %x, %d
  %z = shl i32 %y, 3
  %w = sub i32 %z, %c
  store i32 %w, ptr %p
  %r = add i32 %m, %w
  ret i32 %r
}
