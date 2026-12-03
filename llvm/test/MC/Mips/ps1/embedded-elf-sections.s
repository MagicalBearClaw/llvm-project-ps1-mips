# gas configured for an embedded ELF target (nugget's mipsel-none-elf)
# changes two section defaults in md_begin, and the psx triple follows it:
#
#   * .reginfo is not SHF_ALLOC, so it is never loaded into RAM;
#   * .text, .data and .bss take only the alignment their contents need,
#     instead of a 16-byte minimum. An empty .text is still 4-aligned.
#
# Hosted MIPS triples keep the System V defaults.
# Reference: GNU as 2.47, mipsel-none-elf-as -march=r3000.

# RUN: rm -rf %t && split-file %s %t

# RUN: llvm-mc -filetype=obj -triple=mipsel-sony-psx %t/empty.s -o - \
# RUN:   | llvm-readelf -S - | FileCheck --check-prefix=PSX-EMPTY %s
# RUN: llvm-mc -filetype=obj -triple=mipsel-unknown-psx %t/empty.s -o - \
# RUN:   | llvm-readelf -S - | FileCheck --check-prefix=PSX-EMPTY %s
# RUN: llvm-mc -filetype=obj -triple=mipsel-sony-psx %t/content.s -o - \
# RUN:   | llvm-readelf -S - | FileCheck --check-prefix=PSX-CONTENT %s

# RUN: llvm-mc -filetype=obj -triple=mipsel-unknown-linux %t/empty.s -o - \
# RUN:   | llvm-readelf -S - | FileCheck --check-prefix=HOSTED %s
# RUN: llvm-mc -filetype=obj -triple=mipsel %t/empty.s -o - \
# RUN:   | llvm-readelf -S - | FileCheck --check-prefix=HOSTED %s
# RUN: llvm-mc -filetype=obj -triple=mipsel-unknown-linux %t/content.s -o - \
# RUN:   | llvm-readelf -S - | FileCheck --check-prefix=HOSTED %s

# Columns: Name Type Address Off Size ES Flg Lk Inf Al

# PSX-EMPTY:      .text          PROGBITS      {{[0-9a-f]+ [0-9a-f]+}} 000000 00 AX 0 0 4{{$}}
# PSX-EMPTY:      .data          PROGBITS      {{[0-9a-f]+ [0-9a-f]+}} 000000 00 WA 0 0 1{{$}}
# PSX-EMPTY:      .bss           NOBITS        {{[0-9a-f]+ [0-9a-f]+}} 000000 00 WA 0 0 1{{$}}
# PSX-EMPTY:      .reginfo       MIPS_REGINFO  {{[0-9a-f]+ [0-9a-f]+}} 000018 18    0 0 4{{$}}
# PSX-EMPTY:      .MIPS.abiflags MIPS_ABIFLAGS {{[0-9a-f]+ [0-9a-f]+}} 000018 18  A 0 0 8{{$}}

# PSX-CONTENT:    .text          PROGBITS      {{[0-9a-f]+ [0-9a-f]+}} 000004 00 AX 0 0 16{{$}}
# PSX-CONTENT:    .data          PROGBITS      {{[0-9a-f]+ [0-9a-f]+}} 000004 00 WA 0 0 8{{$}}
# PSX-CONTENT:    .bss           NOBITS        {{[0-9a-f]+ [0-9a-f]+}} 000003 00 WA 0 0 1{{$}}
# PSX-CONTENT:    .reginfo       MIPS_REGINFO  {{[0-9a-f]+ [0-9a-f]+}} 000018 18    0 0 4{{$}}

# HOSTED:         .text          PROGBITS      {{.*}} AX 0 0 16{{$}}
# HOSTED:         .data          PROGBITS      {{.*}} WA 0 0 16{{$}}
# HOSTED:         .bss           NOBITS        {{.*}} WA 0 0 16{{$}}
# HOSTED:         .reginfo       MIPS_REGINFO  {{.*}}  A 0 0 4{{$}}

#--- empty.s

#--- content.s
	.text
	.p2align 4
	nop
	.data
	.p2align 3
	.word 1
	.bss
	.space 3
