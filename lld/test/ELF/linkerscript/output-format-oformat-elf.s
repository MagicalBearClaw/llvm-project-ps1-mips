# REQUIRES: mips
## When a script's OUTPUT_FORMAT and --oformat are both given, --oformat wins,
## as in GNU ld. nugget's ps-exe.ld says OUTPUT_FORMAT("binary"), and nugget
## links with --oformat=elf32-littlemips to get an ELF it can debug.

# RUN: llvm-mc -filetype=obj -triple=mipsel %s -o %t.o
# RUN: echo 'OUTPUT_FORMAT("binary") SECTIONS { .text 0x80010000 : { *(.text) } /DISCARD/ : { *(.MIPS.abiflags) *(.reginfo) } }' > %t.lds

# RUN: ld.lld -T %t.lds %t.o --oformat=elf32-littlemips -o %t.elf
# RUN: llvm-readelf -h -S %t.elf | FileCheck %s --check-prefix=ELF
# ELF: Class:   ELF32
# ELF: Machine: MIPS R3000
# ELF: .text PROGBITS 80010000

# RUN: ld.lld -T %t.lds %t.o --oformat elf -o %t2.elf
# RUN: llvm-readelf -h %t2.elf | FileCheck %s --check-prefix=ELF-HDR
# ELF-HDR: Machine: MIPS R3000

## Without --oformat, the script's format applies.
# RUN: ld.lld -T %t.lds %t.o -o %t.bin
# RUN: od -t x1 -v %t.bin | FileCheck %s --check-prefix=BIN
# BIN:      0000000 01 00 00 24

.text
  li $zero, 1
