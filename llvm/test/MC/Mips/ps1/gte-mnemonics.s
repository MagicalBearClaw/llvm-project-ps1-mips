# Named GTE commands on r3000a (MIC-43). Each name assembles to the word
# nugget (psyqo/gte-kernels.hh) and PSn00bSDK (inline_c.h) write as
# `cop2 0x...`, including bits 20-24, which the hardware ignores. The commands
# with fields take them in the SDK macro order:
#   mvmva sf, mx, v, cv, lm   sqr sf   op sf, lm   gpf sf   gpl sf
# and the word is base | sf<<19 | mx<<17 | v<<15 | cv<<13 | lm<<10.
# See docs/ps1/gte.md.
#
# Every name and every field combination gives the same bytes as the raw word.
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=r3000a -filetype=obj \
# RUN:   --defsym NAMED=1 -o %t.named.o
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=r3000a -filetype=obj \
# RUN:   --defsym RAW=1 -o %t.raw.o
# RUN: llvm-objcopy -O binary --only-section=.text %t.named.o %t.named.bin
# RUN: llvm-objcopy -O binary --only-section=.text %t.raw.o %t.raw.bin
# RUN: diff %t.named.bin %t.raw.bin
# The hazard padding at the end is really there (not trivially equal).
# RUN: llvm-objdump -d -z --no-show-raw-insn %t.named.o \
# RUN:   | FileCheck %s --check-prefix=HAZARD
# llvm-objdump names the commands given the CPU: the ELF flags only say MIPS I.
# RUN: llvm-objdump -d -z --no-show-raw-insn --mcpu=r3000a %t.named.o \
# RUN:   | FileCheck %s --check-prefix=OBJDUMP
# OBJDUMP-LABEL: <hazard>:
# OBJDUMP:         rtps
# The psx triple's default CPU is r3000a.
# RUN: llvm-mc %s -triple=mipsel-sony-psx -filetype=obj --defsym NAMED=1 \
# RUN:   -o %t.psx.o
# RUN: llvm-objcopy -O binary --only-section=.text %t.psx.o %t.psx.bin
# RUN: diff %t.psx.bin %t.raw.bin
#
# The printer names every one of these words, and what it prints reassembles
# to the same bytes.
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=r3000a --defsym RAW=1 \
# RUN:   -o %t.printed.s
# RUN: FileCheck %s --check-prefix=NAMES --implicit-check-not=cop2 \
# RUN:   --input-file=%t.printed.s
# RUN: llvm-mc %t.printed.s -triple=mipsel-unknown-none-elf -mcpu=r3000a \
# RUN:   -filetype=obj -o %t.printed.o
# RUN: llvm-objcopy -O binary --only-section=.text %t.printed.o %t.printed.bin
# RUN: diff %t.printed.bin %t.raw.bin
# NAMES:      rtps
# NAMES-NEXT: rtpt
# NAMES-NEXT: nclip
# NAMES-NEXT: dpcs
# NAMES-NEXT: intpl
# NAMES-NEXT: ncds
# NAMES-NEXT: cdp
# NAMES-NEXT: ncdt
# NAMES-NEXT: nccs
# NAMES-NEXT: cc
# NAMES-NEXT: ncs
# NAMES-NEXT: nct
# NAMES-NEXT: dpcl
# NAMES-NEXT: dpcl
# NAMES-NEXT: dpct
# NAMES-NEXT: avsz3
# NAMES-NEXT: avsz4
# NAMES-NEXT: ncct
# NAMES-NEXT: sqr 0
# NAMES-NEXT: sqr 1
# NAMES-NEXT: op 0, 0
# NAMES-NEXT: op 0, 1
# NAMES-NEXT: op 1, 0
# NAMES-NEXT: op 1, 1
# NAMES-NEXT: gpf 0
# NAMES-NEXT: gpf 1
# NAMES-NEXT: gpl 0
# NAMES-NEXT: gpl 1
# NAMES-NEXT: mvmva 0, 0, 0, 0, 0
# NAMES-NEXT: mvmva 0, 0, 0, 0, 1
# NAMES-NEXT: mvmva 0, 0, 0, 1, 0
# NAMES-COUNT-252: mvmva
# NAMES-NEXT: mvmva 1, 3, 3, 3, 1
# NAMES:      mtc2
# NAMES-NEXT: rtps
#
# Spot checks against nugget's literal words.
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=r3000a -show-encoding \
# RUN:   --defsym SPOT=1 | FileCheck %s --check-prefix=SPOT

.macro all_named
        rtps
        rtpt
        nclip
        dpcs
        intpl
        ncds
        cdp
        ncdt
        nccs
        cc
        ncs
        nct
        dpcl
        dcpl
        dpct
        avsz3
        avsz4
        ncct
        sqr     0
        sqr     1
        op      0, 0
        op      0, 1
        op      1, 0
        op      1, 1
        gpf     0
        gpf     1
        gpl     0
        gpl     1
.irp sf,0,1
.irp mx,0,1,2,3
.irp v,0,1,2,3
.irp cv,0,1,2,3
.irp lm,0,1
        mvmva   \sf, \mx, \v, \cv, \lm
.endr
.endr
.endr
.endr
.endr
.endm

.macro all_raw
        cop2    0x0180001       # rtps
        cop2    0x0280030       # rtpt
        cop2    0x1400006       # nclip
        cop2    0x0780010       # dpcs
        cop2    0x0980011       # intpl
        cop2    0x0e80413       # ncds
        cop2    0x1280414       # cdp
        cop2    0x0f80416       # ncdt
        cop2    0x108041b       # nccs
        cop2    0x138041c       # cc
        cop2    0x0c8041e       # ncs
        cop2    0x0d80420       # nct
        cop2    0x0680029       # dpcl
        cop2    0x0680029       # dcpl
        cop2    0x0f8002a       # dpct
        cop2    0x158002d       # avsz3
        cop2    0x168002e       # avsz4
        cop2    0x118043f       # ncct
        cop2    0x0a00428       # sqr 0
        cop2    0x0a80428       # sqr 1
        cop2    0x170000c       # op 0, 0
        cop2    0x170040c       # op 0, 1
        cop2    0x178000c       # op 1, 0
        cop2    0x178040c       # op 1, 1
        cop2    0x190003d       # gpf 0
        cop2    0x198003d       # gpf 1
        cop2    0x1a0003e       # gpl 0
        cop2    0x1a8003e       # gpl 1
.irp sf,0,1
.irp mx,0,1,2,3
.irp v,0,1,2,3
.irp cv,0,1,2,3
.irp lm,0,1
        cop2    0x0400012|(\sf<<19)|(\mx<<17)|(\v<<15)|(\cv<<13)|(\lm<<10)
.endr
.endr
.endr
.endr
.endr
.endm

.ifdef NAMED
        .set    noreorder
        all_named
# A named command is padded after a GTE write like the raw word (H5).
        .set    reorder
hazard: mtc2    $2, $0
        rtps
.endif

.ifdef RAW
        .set    noreorder
        all_raw
        .set    reorder
hazard: mtc2    $2, $0
        cop2    0x0180001
.endif

# HAZARD-LABEL: <hazard>:
# HAZARD-NEXT:    mtc2 $2, $0, 0
# HAZARD-NEXT:    nop
# HAZARD-NEXT:    nop
# HAZARD-NEXT:    cop2 0x180001

.ifdef SPOT
        .set    noreorder
# SPOT: rtps # encoding: [0x01,0x00,0x18,0x4a]
        rtps
# SPOT: ncct # encoding: [0x3f,0x04,0x18,0x4b]
        ncct
# SPOT: dpcl # encoding: [0x29,0x00,0x68,0x4a]
        dcpl
# SPOT: mvmva 1, 0, 0, 0, 0 # encoding: [0x12,0x00,0x48,0x4a]
        mvmva   1, 0, 0, 0, 0
# SPOT: sqr 1 # encoding: [0x28,0x04,0xa8,0x4a]
        sqr     1
# SPOT: op 1, 0 # encoding: [0x0c,0x00,0x78,0x4b]
        op      1, 0
# SPOT: gpl 1 # encoding: [0x3e,0x00,0xa8,0x4b]
        gpl     1
# Operands are absolute expressions: this is mvmva 1, 0, 1, 3, 0.
        .equ    SHIFT, 1
# SPOT: mvmva 1, 0, 1, 3, 0 # encoding: [0x12,0xe0,0x48,0x4a]
        mvmva   SHIFT, 0, 1+0, (3), 0
.endif
