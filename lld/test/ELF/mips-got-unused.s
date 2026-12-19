# REQUIRES: mips
## A static, non-PIC link that uses neither the GOT nor $gp has no .got, as with
## GNU ld. Anything that needs the GOT or a _gp value keeps it.

# RUN: rm -rf %t && split-file %s %t && cd %t
# RUN: llvm-mc -filetype=obj -triple=mipsel-unknown-elf plain.s -o plain.o
# RUN: llvm-mc -filetype=obj -triple=mips64el-unknown-elf plain.s -o plain64.o
# RUN: yaml2obj sdata.yaml -o sdata.o
# RUN: llvm-mc -filetype=obj -triple=mipsel-unknown-elf gprel16.s -o gprel16.o
# RUN: llvm-mc -filetype=obj -triple=mipsel-unknown-elf gprel32.s -o gprel32.o
# RUN: llvm-mc -filetype=obj -triple=mipsel-unknown-elf got16.s -o got16.o
# RUN: llvm-mc -filetype=obj -triple=mipsel-unknown-elf -defsym=GP=1 sym.s -o gp.o
# RUN: llvm-mc -filetype=obj -triple=mipsel-unknown-elf -defsym=DISP=1 sym.s -o disp.o
# RUN: llvm-mc -filetype=obj -triple=mipsel-unknown-elf -defsym=LOCAL=1 sym.s -o local.o
# RUN: llvm-mc -filetype=obj -triple=mipsel-unknown-elf -defsym=GOT=1 sym.s -o gotsym.o

## Not used: no .got.
# RUN: ld.lld plain.o -o plain
# RUN: llvm-readelf -S plain | FileCheck %s --check-prefix=NONE
# RUN: ld.lld plain64.o -o plain64
# RUN: llvm-readelf -S plain64 | FileCheck %s --check-prefix=NONE
# NONE:     .data
# NONE-NOT: .got

## Without a .got, the default _gp comes from the small data.
# RUN: ld.lld plain.o sdata.o -Tdata=0x20000 --section-start=.sdata=0x30000 -o sdata
# RUN: llvm-readelf -S -s sdata | FileCheck %s --check-prefix=SDATA
# RUN: llvm-readobj -A sdata | FileCheck %s --check-prefix=SDATA-GP
# SDATA-NOT: .got
# SDATA:     .sdata PROGBITS 00030000
# SDATA-NOT: .got
# SDATA:     00037ff0 {{.*}} _gp
# SDATA-GP:  GP: 0x37FF0

## A script that puts .got after other input: the dropped .got leaves neither
## its 16-byte alignment nor its SHF_MIPS_GPREL flag behind.
# RUN: ld.lld plain.o -T data.lds -o script
# RUN: llvm-readelf -S script | FileCheck %s --check-prefix=SCRIPT
# SCRIPT:      .small PROGBITS 00010004 {{[0-9a-f]+}} 000004 00 WA 0 0 1
# SCRIPT-NEXT: .after PROGBITS 00010008

## The flag stays if other input still has it.
# RUN: ld.lld plain.o sdata.o -T sdata.lds -o script-sdata
# RUN: llvm-readelf -S script-sdata | FileCheck %s --check-prefix=SCRIPT-SDATA
# SCRIPT-SDATA: .small PROGBITS 00010008 {{[0-9a-f]+}} 00000c 00 WAp 0 0 8

## An output section with no other input, kept by the script.
# RUN: ld.lld plain.o -T empty.lds -o empty
# RUN: llvm-readelf -S empty | FileCheck %s --check-prefix=EMPTY
# EMPTY: .empty PROGBITS 00010004 {{[0-9a-f]+}} 000004 00 WA 0 0 1

## A script reference to _gp needs the value, but a script definition does not.
# RUN: ld.lld plain.o -T ref.lds -o script-ref
# RUN: llvm-readelf -S script-ref | FileCheck %s --check-prefix=KEEP
# RUN: ld.lld plain.o -T def.lds -o script-def
# RUN: llvm-readelf -S -s script-def | FileCheck %s --check-prefix=DEF
# DEF-NOT: .got
# DEF:     00012340 {{.*}} _gp

## Used: each of these keeps the .got.
# RUN: ld.lld plain.o gprel16.o -o gprel16
# RUN: llvm-readelf -S gprel16 | FileCheck %s --check-prefix=KEEP
# RUN: ld.lld plain.o gprel32.o -o gprel32
# RUN: llvm-readelf -S gprel32 | FileCheck %s --check-prefix=KEEP
# RUN: ld.lld plain.o gp.o -o gp
# RUN: llvm-readelf -S gp | FileCheck %s --check-prefix=KEEP
# RUN: ld.lld plain.o disp.o -o disp
# RUN: llvm-readelf -S disp | FileCheck %s --check-prefix=KEEP
# RUN: ld.lld plain.o local.o -o local
# RUN: llvm-readelf -S local | FileCheck %s --check-prefix=KEEP
# RUN: ld.lld plain.o gotsym.o -o gotsym
# RUN: llvm-readelf -S gotsym | FileCheck %s --check-prefix=KEEP
# RUN: ld.lld plain.o got16.o -o got16
# RUN: llvm-readelf -S got16 | FileCheck %s --check-prefix=KEEP16
# KEEP:   .got PROGBITS {{[0-9a-f]+}} {{[0-9a-f]+}} 000008 00 WAp 0 0 16
# KEEP16: .got PROGBITS {{[0-9a-f]+}} {{[0-9a-f]+}} 000010 00 WAp 0 0 16

## Dynamic links keep it: DT_PLTGOT and DT_MIPS_LOCAL_GOTNO describe it.
# RUN: ld.lld -shared plain.o -o plain.so
# RUN: llvm-readelf -S plain.so | FileCheck %s --check-prefix=KEEP
# RUN: ld.lld -pie plain.o -o pie
# RUN: llvm-readelf -S pie | FileCheck %s --check-prefix=KEEP
# RUN: ld.lld plain.o plain.so -o dyn
# RUN: llvm-readelf -S dyn | FileCheck %s --check-prefix=KEEP

#--- plain.s
  .globl __start
__start:
  nop
  .data
  .byte 1, 2, 3, 4
  .section .small,"aw",@progbits
  .byte 1, 2, 3, 4

#--- sdata.yaml
--- !ELF
FileHeader:
  Class:   ELFCLASS32
  Data:    ELFDATA2LSB
  Type:    ET_REL
  Machine: EM_MIPS
  Flags:   [ EF_MIPS_ABI_O32, EF_MIPS_ARCH_32 ]
Sections:
  - Name:         .sdata
    Type:         SHT_PROGBITS
    Flags:        [ SHF_ALLOC, SHF_WRITE, SHF_MIPS_GPREL ]
    AddressAlign: 8
    Content:      "01000000"

#--- gprel16.s
  lw $2, %gp_rel(v)($gp)
  .data
v:
  .word 1

#--- gprel32.s
  .data
v:
  .gpword v

#--- got16.s
  lw $2, %got(v)($gp)
  addiu $2, $2, %lo(v)
  .data
v:
  .word 1

#--- sym.s
.macro ref sym
  lui $2, %hi(\sym)
  addiu $2, $2, %lo(\sym)
.endm
.ifdef GP
  ref _gp
.endif
.ifdef DISP
  ref _gp_disp
.endif
.ifdef LOCAL
  ref __gnu_local_gp
.endif
.ifdef GOT
  ref _GLOBAL_OFFSET_TABLE_
.endif

#--- data.lds
SECTIONS {
  .text 0x10000 : SUBALIGN(4) { *(.text) }
  .small : { *(.small) *(.got) }
  .after : { BYTE(1) }
}

#--- sdata.lds
SECTIONS {
  .text 0x10000 : SUBALIGN(4) { *(.text) }
  .small : { *(.small) *(.sdata) *(.got) }
  /DISCARD/ : { *(.data) }
}

#--- empty.lds
SECTIONS {
  .text 0x10000 : SUBALIGN(4) { *(.text) }
  .empty : { *(.got) . += 4; }
}

#--- ref.lds
SECTIONS {
  my_gp = _gp;
}

#--- def.lds
SECTIONS {
  _gp = 0x12340;
}
