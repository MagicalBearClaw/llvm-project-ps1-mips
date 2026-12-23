; On MIPS I the epilogue restores $ra first (MIC-48), like GCC. jr $ra reads it
; at the end, and a load needs one instruction before its use: with $ra
; restored last, a NOP had to go between `lw $ra` and `jr $ra`.
;
; RUN: llc < %s -mtriple=mipsel-sony-psx -relocation-model=static | FileCheck %s
; RUN: llc < %s -mtriple=mipsel-unknown-none-elf -mcpu=mips1 \
; RUN:   -relocation-model=static 2>&1 | FileCheck %s
; Other CPUs keep the default order.
; RUN: llc < %s -mtriple=mipsel-unknown-none-elf -mcpu=mips32 \
; RUN:   -relocation-model=static | FileCheck %s --check-prefix=MIPS32

declare i32 @g(i32)

define i32 @f(i32 %a, i32 %b) {
; CHECK-LABEL: f:
; CHECK:       jal g
; CHECK:       lw $ra, 20($sp)
; CHECK-NEXT:  lw $16, 16($sp)
; CHECK-NOT:   nop
; CHECK:       jr $ra
; MIPS32-LABEL: f:
; MIPS32:       lw $16, 16($sp)
; MIPS32-NEXT:  lw $ra, 20($sp)
  %x = call i32 @g(i32 %a)
  %r = add i32 %x, %b
  ret i32 %r
}
