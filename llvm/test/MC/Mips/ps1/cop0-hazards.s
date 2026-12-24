# COP0 on the R3000A (MIC-18):
# * mfc0 has a one-instruction load delay (psx-spx "CPU Coprocessor Opcodes").
# * RFE (cop0 command 0x10) pops the SR interrupt/mode stack and is normally
#   placed in the delay slot of `jr $k0` (psx-spx "COP0 - Exception Handling").
#   gas pads nothing before it, even after an mtc0.
# * mtc0 to SR is free of store delays, except that enabling COP2 (SR bit 30)
#   takes about two cycles. Store delays count cycles, not opcodes (psx-spx
#   "Caution - Store Delay"), and code runs from cached RAM, so that is two
#   instructions before any COP2 instruction, lwc2 and swc2 included. gas pads
#   only one, before the coprocessor instructions it knows (not lwc2); OpenBIOS
#   gets away with one because it runs from uncached ROM. On CPUs with the GTE
#   the integrated assembler pads two; plain mips1 keeps gas's rule.
# See docs/ps1/hazards.md, H6, H7 and H8.
#
# llvm-objdump needs --mcpu=mips1 to decode rfe: it reads EF_MIPS_ARCH_1 as
# the triple's default CPU, mips32.
#
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=r3000a -filetype=obj \
# RUN:   | llvm-objdump -d -z --mcpu=mips1 - | FileCheck %s --check-prefixes=CHECK,PSX
# RUN: llvm-mc %s -triple=mipsel-sony-psx -filetype=obj \
# RUN:   | llvm-objdump -d -z --mcpu=mips1 - | FileCheck %s --check-prefixes=CHECK,PSX
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=mips1 -filetype=obj \
# RUN:   | llvm-objdump -d -z --mcpu=mips1 - | FileCheck %s --check-prefix=CHECK
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=mips2 -show-encoding \
# RUN:   | FileCheck %s --check-prefix=MIPS2

        .set reorder
# CHECK:      <mfc0_use>:
# CHECK-NEXT: 00 60 02 40   mfc0 $2, $12
# CHECK-NEXT: 00 00 00 00   nop
# CHECK-NEXT: 01 00 42 24   addiu $2, $2, 0x1
mfc0_use: mfc0 $2, $12
        addiu   $2, $2, 1

# CHECK:      <sr_cmd>:
# CHECK-NEXT: 00 60 82 40   mtc0 $2, $12
# CHECK-NEXT: 00 00 00 00   nop
# PSX-NEXT:   00 00 00 00   nop
# CHECK-NEXT: 01 00 18 4a
sr_cmd: mtc0    $2, $12
        cop2    0x180001

# One instruction in between still leaves one to pad.
# CHECK:      <sr_gap>:
# CHECK-NEXT: 00 60 82 40   mtc0 $2, $12
# CHECK-NEXT: 21 20 84 00   addu $4, $4, $4
# PSX-NEXT:   00 00 00 00   nop
# CHECK-NEXT: 00 48 83 48   mtc2 $3, $9
sr_gap: mtc0    $2, $12
        addu    $4, $4, $4
        mtc2    $3, $9

# lwc2 also needs COP2 enabled, but gas does not hold it back.
# CHECK:      <sr_lwc2>:
# CHECK-NEXT: 00 60 82 40   mtc0 $2, $12
# PSX-NEXT:   00 00 00 00   nop
# PSX-NEXT:   00 00 00 00   nop
# CHECK-NEXT: 00 00 89 c8   lwc2 $9, 0x0($4)
sr_lwc2: mtc0   $2, $12
        lwc2    $9, 0($4)
        addu    $5, $5, $5

# Two instructions in between: nothing to pad.
# CHECK:      <sr_gap2>:
# CHECK-NEXT: 00 60 82 40   mtc0 $2, $12
# CHECK-NEXT: 21 20 84 00   addu $4, $4, $4
# CHECK-NEXT: 21 20 84 00   addu $4, $4, $4
# CHECK-NEXT: 00 00 89 e8   swc2 $9, 0x0($4)
sr_gap2: mtc0   $2, $12
        addu    $4, $4, $4
        addu    $4, $4, $4
        swc2    $9, 0($4)

# Other COP0 registers do not enable COP2: gas's one nop.
# CHECK:      <cause_cmd>:
# CHECK-NEXT: 00 68 82 40   mtc0 $2, $13
# CHECK-NEXT: 00 00 00 00   nop
# CHECK-NEXT: 01 00 18 4a
cause_cmd: mtc0 $2, $13
        cop2    0x180001

# Nor is a later COP0 instruction delayed by more than gas's one.
# CHECK:      <sr_mfc0>:
# CHECK-NEXT: 00 60 82 40   mtc0 $2, $12
# CHECK-NEXT: 00 00 00 00   nop
# CHECK-NEXT: 00 60 03 40   mfc0 $3, $12
sr_mfc0: mtc0   $2, $12
        mfc0    $3, $12
        addu    $5, $5, $5

# rfe after an mtc0: gas pads nothing.
# CHECK:      <sr_rfe>:
# CHECK-NEXT: 00 60 82 40   mtc0 $2, $12
# CHECK-NEXT: 10 00 00 42   rfe
sr_rfe: mtc0    $2, $12
        rfe

# The usual handler exit: rfe in the delay slot of jr $k0.
        .set noreorder
# CHECK:      <exit>:
# CHECK-NEXT: 08 00 40 03   jr $26
# CHECK-NEXT: 10 00 00 42   rfe
exit:   jr      $k0
        rfe

# MIPS II still has rfe.
# MIPS2: rfe # encoding: [0x10,0x00,0x00,0x42]
