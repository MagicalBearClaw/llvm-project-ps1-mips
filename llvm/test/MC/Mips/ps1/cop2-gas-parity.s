# cfc2, ctc2 and `cop2 imm25` under `.set reorder` (MIC-42): the integrated
# assembler pads them as gas does, byte for byte. cfc2 is a coprocessor read
# like mfc2, ctc2 a coprocessor write like mtc2, and cop2 waits for a write
# like the other COP2 instructions. ctc2 itself does not wait, nor does lwc2.
# See docs/ps1/hazards.md, H5.
#
# The CHECK lines are the gas output: this file assembled with GNU as 2.47
# (`mipsel-none-elf-as -march=r3000 -EL -O1`) and disassembled with
# llvm-objdump -d -z --no-show-raw-insn.
#
# Only mips1: r3000a also keeps the GTE's write latency, which needs more nops
# than gas gives after mtc2, ctc2 and lwc2 (gte-write-latency.s, MIC-44).
#
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=mips1 -filetype=obj \
# RUN:   | llvm-objdump -d -z --no-show-raw-insn - | FileCheck %s

	.set reorder

# cfc2 is a read: a use right after it waits.
read_use:	cfc2 $3, $31
	addu $3, $3, $3
read_other:	cfc2 $3, $31
	addu $4, $4, $4
# ctc2 and mtc2 are writes: the next coprocessor instruction waits.
write_cop2:	ctc2 $2, $31
	cop2 0x180001
mtc2_cop2:	mtc2 $2, $9
	cop2 0x180001
write_cfc2:	ctc2 $2, $31
	cfc2 $3, $30
write_mfc2:	ctc2 $2, $31
	mfc2 $3, $9
# ctc2 does not wait for a write.
mtc2_ctc2:	mtc2 $2, $9
	ctc2 $3, $31
write_gpr:	ctc2 $2, $31
	addu $4, $4, $4
# Nothing waits for a command.
cop2_mfc2:	cop2 0x180001
	mfc2 $3, $9
cop2_cfc2:	cop2 0x180001
	cfc2 $3, $31
write_swc2:	ctc2 $2, $31
	swc2 $1, 0($4)
write_lwc2:	ctc2 $2, $31
	lwc2 $1, 0($4)
write_mfc0:	ctc2 $2, $31
	mfc0 $3, $12
read_ctc2:	cfc2 $3, $31
	ctc2 $3, $30
lwc2_cop2:	lwc2 $1, 0($4)
	cop2 0x180001
write_jr:	ctc2 $2, $31
	jr $31

# CHECK:             0:      	cfc2	$3, $31
# CHECK-NEXT:        4:      	nop
# CHECK-NEXT:        8:      	addu	$3, $3, $3
# CHECK-EMPTY:
# CHECK-NEXT: 0000000c <read_other>:
# CHECK-NEXT:        c:      	cfc2	$3, $31
# CHECK-NEXT:       10:      	addu	$4, $4, $4
# CHECK-EMPTY:
# CHECK-NEXT: 00000014 <write_cop2>:
# CHECK-NEXT:       14:      	ctc2	$2, $31
# CHECK-NEXT:       18:      	nop
# CHECK-NEXT:       1c:      	cop2	0x180001
# CHECK-EMPTY:
# CHECK-NEXT: 00000020 <mtc2_cop2>:
# CHECK-NEXT:       20:      	mtc2	$2, $9, 0x0
# CHECK-NEXT:       24:      	nop
# CHECK-NEXT:       28:      	cop2	0x180001
# CHECK-EMPTY:
# CHECK-NEXT: 0000002c <write_cfc2>:
# CHECK-NEXT:       2c:      	ctc2	$2, $31
# CHECK-NEXT:       30:      	nop
# CHECK-NEXT:       34:      	cfc2	$3, $30
# CHECK-EMPTY:
# CHECK-NEXT: 00000038 <write_mfc2>:
# CHECK-NEXT:       38:      	ctc2	$2, $31
# CHECK-NEXT:       3c:      	nop
# CHECK-NEXT:       40:      	mfc2	$3, $9, 0x0
# CHECK-EMPTY:
# CHECK-NEXT: 00000044 <mtc2_ctc2>:
# CHECK-NEXT:       44:      	mtc2	$2, $9, 0x0
# CHECK-NEXT:       48:      	ctc2	$3, $31
# CHECK-EMPTY:
# CHECK-NEXT: 0000004c <write_gpr>:
# CHECK-NEXT:       4c:      	ctc2	$2, $31
# CHECK-NEXT:       50:      	addu	$4, $4, $4
# CHECK-EMPTY:
# CHECK-NEXT: 00000054 <cop2_mfc2>:
# CHECK-NEXT:       54:      	cop2	0x180001
# CHECK-NEXT:       58:      	mfc2	$3, $9, 0x0
# CHECK-EMPTY:
# CHECK-NEXT: 0000005c <cop2_cfc2>:
# CHECK-NEXT:       5c:      	cop2	0x180001
# CHECK-NEXT:       60:      	cfc2	$3, $31
# CHECK-EMPTY:
# CHECK-NEXT: 00000064 <write_swc2>:
# CHECK-NEXT:       64:      	ctc2	$2, $31
# CHECK-NEXT:       68:      	nop
# CHECK-NEXT:       6c:      	swc2	$1, 0x0($4)
# CHECK-EMPTY:
# CHECK-NEXT: 00000070 <write_lwc2>:
# CHECK-NEXT:       70:      	ctc2	$2, $31
# CHECK-NEXT:       74:      	lwc2	$1, 0x0($4)
# CHECK-EMPTY:
# CHECK-NEXT: 00000078 <write_mfc0>:
# CHECK-NEXT:       78:      	ctc2	$2, $31
# CHECK-NEXT:       7c:      	nop
# CHECK-NEXT:       80:      	mfc0	$3, $12, 0x0
# CHECK-EMPTY:
# CHECK-NEXT: 00000084 <read_ctc2>:
# CHECK-NEXT:       84:      	cfc2	$3, $31
# CHECK-NEXT:       88:      	nop
# CHECK-NEXT:       8c:      	ctc2	$3, $30
# CHECK-EMPTY:
# CHECK-NEXT: 00000090 <lwc2_cop2>:
# CHECK-NEXT:       90:      	lwc2	$1, 0x0($4)
# CHECK-NEXT:       94:      	cop2	0x180001
# CHECK-EMPTY:
# CHECK-NEXT: 00000098 <write_jr>:
# CHECK-NEXT:       98:      	ctc2	$2, $31
# CHECK-NEXT:       9c:      	jr	$ra
# CHECK-NEXT:       a0:      	nop
