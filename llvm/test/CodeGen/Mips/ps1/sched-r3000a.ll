; r3000a has its own scheduling model (MIC-47, MipsScheduleR3000A.td). The
; post-RA scheduler uses it at -O2 and -Os too (MIC-48): a multiply's result is
; up to 13 cycles late, so mflo goes after every independent instruction. The
; generic model gave a multiply 4 cycles, and mflo came after only two.
; With the pre-RA scheduler on (MIC-50) the load of %p comes after the subu and
; its delay slot is a nop: the post-RA list scheduler, top down, takes the
; longer addiu..subu chain first and has only the late mflo left to fill the
; slot. Tracked as a follow-up; the bench shows no cycle or size cost from it.
;
; RUN: llc < %s -mtriple=mipsel-sony-psx -O3 | FileCheck %s
; RUN: llc < %s -mtriple=mipsel-sony-psx -mcpu=r3000a -O3 | FileCheck %s
; RUN: llc < %s -mtriple=mipsel-sony-psx -O2 | FileCheck %s

define i32 @mflo_after_independent_work(i32 %a, i32 %b, i32 %c, i32 %d, ptr %p) {
; CHECK-LABEL: mflo_after_independent_work:
; CHECK:       mult $4, $5
; CHECK-NEXT:  addiu $2, $6, 7
; CHECK-NEXT:  xor $2, $2, $7
; CHECK-NEXT:  sll $2, $2, 3
; CHECK-NEXT:  subu $3, $2, $6
; CHECK-NEXT:  lw $4, 16($sp)
; CHECK-NEXT:  nop
; CHECK-NEXT:  sw $3, 0($4)
; CHECK-NEXT:  mflo $1
; CHECK-NEXT:  jr $ra
; CHECK-NEXT:  addu $2, $1, $3
  %m = mul i32 %a, %b
  %x = add i32 %c, 7
  %y = xor i32 %x, %d
  %z = shl i32 %y, 3
  %w = sub i32 %z, %c
  store i32 %w, ptr %p
  %r = add i32 %m, %w
  ret i32 %r
}
