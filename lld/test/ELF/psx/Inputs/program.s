## A small program in the shape nugget builds: crt0's _start in .start,
## -ffunction-sections code, .rodata, .data and .bss.
  .section .start,"ax",@progbits
  .globl _start
_start:
  la    $t0, __bss_start
  la    $t1, __bss_end
  j     main
  nop

  .section .text.main,"ax",@progbits
  .globl main
main:
  lui   $v0, %hi(counter)
  lw    $v0, %lo(counter)($v0)
  jr    $ra
  nop

  .section .text.unused,"ax",@progbits
  .globl unused
unused:
  jr    $ra
  nop

  .section .rodata.banner,"a",@progbits
  .globl banner
banner:
  .asciz "nugget"

  .section .data.value,"aw",@progbits
  .globl value
value:
  .word 42

  .section .bss.counter,"aw",@nobits
  .globl counter
counter:
  .space 8
