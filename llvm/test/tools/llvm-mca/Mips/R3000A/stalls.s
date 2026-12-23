# The R3000A scheduling model (MIC-47) charges the stalls of the real CPU.
# The CPU issues one instruction a cycle, so two independent instructions take
# 3 cycles in llvm-mca, and every stall adds to that.
#
# Sources: psx-spx "CPU Specifications" and "Geometry Transformation Engine".
#
# RUN: llvm-mca -mtriple=mipsel-sony-psx -mcpu=r3000a -iterations=1 \
# RUN:   -all-views=false -summary-view < %s | FileCheck %s

# CHECK-LABEL: Code Region - alu
# CHECK:       Total Cycles: 3
# LLVM-MCA-BEGIN alu
addiu $2, $4, 1
addiu $3, $5, 1
# LLVM-MCA-END

# A load has one delay slot: the next instruction waits a cycle for it, the
# one after does not.
# CHECK-LABEL: Code Region - load-use
# CHECK:       Total Cycles: 4
# LLVM-MCA-BEGIN load-use
lw $2, 0($4)
addiu $2, $2, 1
# LLVM-MCA-END

# CHECK-LABEL: Code Region - load-nop-use
# CHECK:       Total Cycles: 4
# LLVM-MCA-BEGIN load-nop-use
lw $2, 0($4)
nop
addiu $2, $2, 1
# LLVM-MCA-END

# mfc0, mfc2 and cfc2 have the same one-instruction delay.
# CHECK-LABEL: Code Region - mfc0-use
# CHECK:       Total Cycles: 4
# LLVM-MCA-BEGIN mfc0-use
mfc0 $2, $12
addiu $2, $2, 1
# LLVM-MCA-END

# CHECK-LABEL: Code Region - mfc2-use
# CHECK:       Total Cycles: 4
# LLVM-MCA-BEGIN mfc2-use
mfc2 $2, $14
addiu $2, $2, 1
# LLVM-MCA-END

# A multiply takes 6, 9 or 13 cycles after it issues, by the size of rs. The
# model assumes 13, so mfhi or mflo right after it stalls for 13 cycles.
# CHECK-LABEL: Code Region - mult-mflo
# CHECK:       Total Cycles: 16
# LLVM-MCA-BEGIN mult-mflo
mult $4, $5
mflo $2
# LLVM-MCA-END

# CHECK-LABEL: Code Region - multu-mfhi
# CHECK:       Total Cycles: 16
# LLVM-MCA-BEGIN multu-mfhi
multu $4, $5
mfhi $2
# LLVM-MCA-END

# Thirteen independent instructions hide the multiply completely.
# CHECK-LABEL: Code Region - mult-hidden
# CHECK:       Total Cycles: 16
# LLVM-MCA-BEGIN mult-hidden
mult $4, $5
addiu $6, $6, 1
addiu $7, $7, 1
addiu $8, $8, 1
addiu $9, $9, 1
addiu $10, $10, 1
addiu $11, $11, 1
addiu $12, $12, 1
addiu $13, $13, 1
addiu $14, $14, 1
addiu $15, $15, 1
addiu $16, $16, 1
addiu $17, $17, 1
addiu $18, $18, 1
mflo $2
# LLVM-MCA-END

# A divide always takes 36 cycles.
# CHECK-LABEL: Code Region - div-mflo
# CHECK:       Total Cycles: 39
# LLVM-MCA-BEGIN div-mflo
div $zero, $4, $5
mflo $2
# LLVM-MCA-END

# CHECK-LABEL: Code Region - divu-mfhi
# CHECK:       Total Cycles: 39
# LLVM-MCA-BEGIN divu-mfhi
divu $zero, $4, $5
mfhi $2
# LLVM-MCA-END

# A GTE command runs for the cycles of the table in psx-spx, chosen by bits
# 0-5 of the command. mfc2, cfc2, swc2 and another command wait for it.
# Without a command, an instruction and then mfc2 or cfc2 take 4 cycles: the
# load delay of mfc2 ends the region a cycle later. A command adds its cycles.
# CHECK-LABEL: Code Region - alu-mfc2
# CHECK:       Total Cycles: 4
# LLVM-MCA-BEGIN alu-mfc2
addiu $2, $4, 1
mfc2 $3, $14
# LLVM-MCA-END

# RTPS: 15 cycles.
# CHECK-LABEL: Code Region - rtps-mfc2
# CHECK:       Total Cycles: 19
# LLVM-MCA-BEGIN rtps-mfc2
cop2 0x0180001
mfc2 $2, $14
# LLVM-MCA-END

# NCDT: 44 cycles.
# CHECK-LABEL: Code Region - ncdt-cfc2
# CHECK:       Total Cycles: 48
# LLVM-MCA-BEGIN ncdt-cfc2
cop2 0x0f80416
cfc2 $2, $31
# LLVM-MCA-END

# RTPT: 23 cycles.
# CHECK-LABEL: Code Region - rtpt-swc2
# CHECK:       Total Cycles: 26
# LLVM-MCA-BEGIN rtpt-swc2
cop2 0x0280030
swc2 $14, 0($4)
# LLVM-MCA-END

# A second RTPS waits 15 cycles for the first.
# CHECK-LABEL: Code Region - rtps-rtps
# CHECK:       Total Cycles: 18
# LLVM-MCA-BEGIN rtps-rtps
cop2 0x0180001
cop2 0x0180001
# LLVM-MCA-END

# MVMVA with sf, mx, v and cv set: only bits 0-5 choose the cycles (8).
# CHECK-LABEL: Code Region - mvmva-fields
# CHECK:       Total Cycles: 12
# LLVM-MCA-BEGIN mvmva-fields
cop2 0x04de012
mfc2 $2, $9
# LLVM-MCA-END

# Every other command, by cycles: 5 SQR, 6 OP, 8 NCLIP, 11 CC, 13 CDP, 14 NCS,
# 17 NCCS, 19 NCDS, 30 NCT, 39 NCCT.
# CHECK-LABEL: Code Region - sqr
# CHECK:       Total Cycles: 9
# LLVM-MCA-BEGIN sqr
cop2 0x0a00428
mfc2 $2, $9
# LLVM-MCA-END
# CHECK-LABEL: Code Region - op
# CHECK:       Total Cycles: 10
# LLVM-MCA-BEGIN op
cop2 0x170000c
mfc2 $2, $9
# LLVM-MCA-END
# CHECK-LABEL: Code Region - nclip
# CHECK:       Total Cycles: 12
# LLVM-MCA-BEGIN nclip
cop2 0x1400006
mfc2 $2, $24
# LLVM-MCA-END
# CHECK-LABEL: Code Region - cc
# CHECK:       Total Cycles: 15
# LLVM-MCA-BEGIN cc
cop2 0x138041c
mfc2 $2, $22
# LLVM-MCA-END
# CHECK-LABEL: Code Region - cdp
# CHECK:       Total Cycles: 17
# LLVM-MCA-BEGIN cdp
cop2 0x1280414
mfc2 $2, $22
# LLVM-MCA-END
# CHECK-LABEL: Code Region - ncs
# CHECK:       Total Cycles: 18
# LLVM-MCA-BEGIN ncs
cop2 0x0c8041e
mfc2 $2, $22
# LLVM-MCA-END
# CHECK-LABEL: Code Region - nccs
# CHECK:       Total Cycles: 21
# LLVM-MCA-BEGIN nccs
cop2 0x108041b
mfc2 $2, $22
# LLVM-MCA-END
# CHECK-LABEL: Code Region - ncds
# CHECK:       Total Cycles: 23
# LLVM-MCA-BEGIN ncds
cop2 0x0e80413
mfc2 $2, $22
# LLVM-MCA-END
# CHECK-LABEL: Code Region - nct
# CHECK:       Total Cycles: 34
# LLVM-MCA-BEGIN nct
cop2 0x0d80420
mfc2 $2, $22
# LLVM-MCA-END
# CHECK-LABEL: Code Region - ncct
# CHECK:       Total Cycles: 43
# LLVM-MCA-BEGIN ncct
cop2 0x118043f
mfc2 $2, $22
# LLVM-MCA-END

# The same cycles for the commands that share them: AVSZ3 5, AVSZ4 6,
# GPF 5, GPL 5, DPCS 8, INTPL 8, DCPL 8, DPCT 17.
# CHECK-LABEL: Code Region - avsz3
# CHECK:       Total Cycles: 9
# LLVM-MCA-BEGIN avsz3
cop2 0x158002d
mfc2 $2, $7
# LLVM-MCA-END
# CHECK-LABEL: Code Region - avsz4
# CHECK:       Total Cycles: 10
# LLVM-MCA-BEGIN avsz4
cop2 0x168002e
mfc2 $2, $7
# LLVM-MCA-END
# CHECK-LABEL: Code Region - gpf
# CHECK:       Total Cycles: 9
# LLVM-MCA-BEGIN gpf
cop2 0x190003d
mfc2 $2, $9
# LLVM-MCA-END
# CHECK-LABEL: Code Region - gpl
# CHECK:       Total Cycles: 9
# LLVM-MCA-BEGIN gpl
cop2 0x1a0003e
mfc2 $2, $9
# LLVM-MCA-END
# CHECK-LABEL: Code Region - dpcs
# CHECK:       Total Cycles: 12
# LLVM-MCA-BEGIN dpcs
cop2 0x0780010
mfc2 $2, $22
# LLVM-MCA-END
# CHECK-LABEL: Code Region - intpl
# CHECK:       Total Cycles: 12
# LLVM-MCA-BEGIN intpl
cop2 0x0980011
mfc2 $2, $22
# LLVM-MCA-END
# CHECK-LABEL: Code Region - dcpl
# CHECK:       Total Cycles: 12
# LLVM-MCA-BEGIN dcpl
cop2 0x0680029
mfc2 $2, $22
# LLVM-MCA-END
# CHECK-LABEL: Code Region - dpct
# CHECK:       Total Cycles: 21
# LLVM-MCA-BEGIN dpct
cop2 0x0f8002a
mfc2 $2, $22
# LLVM-MCA-END

# mtc2, ctc2 and lwc2 do not wait for a running command, nor does the CPU.
# CHECK-LABEL: Code Region - rtps-mtc2
# CHECK:       Total Cycles: 3
# LLVM-MCA-BEGIN rtps-mtc2
cop2 0x0180001
mtc2 $2, $0
# LLVM-MCA-END

# CHECK-LABEL: Code Region - rtps-ctc2
# CHECK:       Total Cycles: 3
# LLVM-MCA-BEGIN rtps-ctc2
cop2 0x0180001
ctc2 $2, $0
# LLVM-MCA-END

# CHECK-LABEL: Code Region - rtps-lwc2
# CHECK:       Total Cycles: 3
# LLVM-MCA-BEGIN rtps-lwc2
cop2 0x0180001
lwc2 $0, 0($4)
# LLVM-MCA-END

# CHECK-LABEL: Code Region - rtps-alu
# CHECK:       Total Cycles: 3
# LLVM-MCA-BEGIN rtps-alu
cop2 0x0180001
addiu $2, $4, 1
# LLVM-MCA-END

# A function code that is not a command keeps the GTE for one cycle.
# CHECK-LABEL: Code Region - not-a-command
# CHECK:       Total Cycles: 4
# LLVM-MCA-BEGIN not-a-command
cop2 0x0000000
mfc2 $2, $9
# LLVM-MCA-END

# A load's result is late, but the CPU doesn't wait for it: the instructions
# after it run at once when they don't use it. The loop of sums() in the
# harness's micro/sched at -O2 has no stall. llvm-mca's in-order write-back
# rule used to put one in it.
# CHECK-LABEL: Code Region - sums-loop
# CHECK:       Total Cycles: 19
# LLVM-MCA-BEGIN sums-loop
.set noreorder
.set noat
addu $1, $4, $2
lbu $8, 2($1)
nop
sll $9, $8, 2
addu $8, $9, $8
lbu $9, 3($1)
sll $3, $3, 2
subu $3, $3, $9
lbu $9, 1($1)
lbu $1, 0($1)
addu $5, $8, $5
addu $7, $7, $1
sll $1, $9, 3
xor $6, $1, $6
addiu $1, $2, 4
sltiu $8, $2, 252
bnez $8, .Lsums
move $2, $1
.Lsums:
.set at
.set reorder
# LLVM-MCA-END
