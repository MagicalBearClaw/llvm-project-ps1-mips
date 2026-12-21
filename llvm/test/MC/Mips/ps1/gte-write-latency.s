# The GTE's register-write latency under `.set reorder` on r3000a (MIC-44).
# The GTE interlocks commands and reads while a command runs, but not register
# writes (psx-spx, GTE Load Delay Slots; MCTargetDesc/MipsGTEHazards.h):
#  * mtc2, ctc2 and lwc2 need two instructions before a command, or before an
#    access to the register written;
#  * IRGB needs three before IR1, IR2, ORGB or a command, and two before IR3;
#  * IR1..IR3 feed ORGB, and LZCS feeds LZCR.
# This is more than gas pads (cop2-gas-parity.s, on mips1). Reads of other
# registers, and anything after a command, need nothing. noreorder code is
# left alone. mfc2 and cfc2 keep their one-instruction read delay.
# See docs/ps1/hazards.md, H5.
#
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=r3000a -filetype=obj \
# RUN:   | llvm-objdump -d -z --no-show-raw-insn - | FileCheck %s
# The psx triple's default CPU is r3000a.
# RUN: llvm-mc %s -triple=mipsel-sony-psx -filetype=obj \
# RUN:   | llvm-objdump -d -z --no-show-raw-insn - | FileCheck %s

	.set reorder
read_mfc2: mfc2 $2, $9
	addiu $2, $2, 1
read_cfc2: cfc2 $3, $31
	addu $3, $3, $3
w_cmd:	mtc2 $2, $0
	cop2 0x180001
w_gap:	mtc2 $2, $0
	addu $4, $4, $4
	cop2 0x180001
w_gap2:	mtc2 $2, $0
	addu $4, $4, $4
	addu $4, $4, $4
	cop2 0x180001
c_cmd:	ctc2 $2, $26
	cop2 0x180001
l_cmd:	lwc2 $0, 0($4)
	cop2 0x180001
l_read:	lwc2 $9, 0($4)
	mfc2 $3, $9
l_other: lwc2 $9, 0($4)
	mfc2 $3, $10
w_read:	mtc2 $2, $9
	addu $4, $4, $4
	swc2 $9, 0($5)
irgb:	mtc2 $2, $28
	cop2 0x180001
irgb_ir1: mtc2 $2, $28
	mfc2 $3, $9
irgb_ir3: mtc2 $2, $28
	mfc2 $3, $11
ir_orgb: mtc2 $2, $9
	mfc2 $3, $29
lzc:	mtc2 $2, $30
	mfc2 $3, $31
ctl_data: ctc2 $2, $9
	mfc2 $3, $9
ctl_read: ctc2 $2, $9
	cfc2 $3, $9
cmd_read: cop2 0x180001
	mfc2 $3, $9
psyqo_safe: mtc2 $2, $0
	nop
	nop
	cop2 0x180001
br:	mtc2 $2, $0
	beq $4, $0, br
	cop2 0x180001
	.set noreorder
nr:	mtc2 $2, $0
	cop2 0x180001
	.set reorder
tail:	mtc2 $2, $28

# CHECK:             0:      	mfc2	$2, $9, 0x0
# CHECK-NEXT:        4:      	nop
# CHECK-NEXT:        8:      	addiu	$2, $2, 0x1
# CHECK-EMPTY:
# CHECK-NEXT: 0000000c <read_cfc2>:
# CHECK-NEXT:        c:      	cfc2	$3, $31
# CHECK-NEXT:       10:      	nop
# CHECK-NEXT:       14:      	addu	$3, $3, $3
# CHECK-EMPTY:
# CHECK-NEXT: 00000018 <w_cmd>:
# CHECK-NEXT:       18:      	mtc2	$2, $0, 0x0
# CHECK-NEXT:       1c:      	nop
# CHECK-NEXT:       20:      	nop
# CHECK-NEXT:       24:      	cop2	0x180001
# CHECK-EMPTY:
# CHECK-NEXT: 00000028 <w_gap>:
# CHECK-NEXT:       28:      	mtc2	$2, $0, 0x0
# CHECK-NEXT:       2c:      	addu	$4, $4, $4
# CHECK-NEXT:       30:      	nop
# CHECK-NEXT:       34:      	cop2	0x180001
# CHECK-EMPTY:
# CHECK-NEXT: 00000038 <w_gap2>:
# CHECK-NEXT:       38:      	mtc2	$2, $0, 0x0
# CHECK-NEXT:       3c:      	addu	$4, $4, $4
# CHECK-NEXT:       40:      	addu	$4, $4, $4
# CHECK-NEXT:       44:      	cop2	0x180001
# CHECK-EMPTY:
# CHECK-NEXT: 00000048 <c_cmd>:
# CHECK-NEXT:       48:      	ctc2	$2, $26
# CHECK-NEXT:       4c:      	nop
# CHECK-NEXT:       50:      	nop
# CHECK-NEXT:       54:      	cop2	0x180001
# CHECK-EMPTY:
# CHECK-NEXT: 00000058 <l_cmd>:
# CHECK-NEXT:       58:      	lwc2	$0, 0x0($4)
# CHECK-NEXT:       5c:      	nop
# CHECK-NEXT:       60:      	nop
# CHECK-NEXT:       64:      	cop2	0x180001
# CHECK-EMPTY:
# CHECK-NEXT: 00000068 <l_read>:
# CHECK-NEXT:       68:      	lwc2	$9, 0x0($4)
# CHECK-NEXT:       6c:      	nop
# CHECK-NEXT:       70:      	nop
# CHECK-NEXT:       74:      	mfc2	$3, $9, 0x0
# CHECK-EMPTY:
# CHECK-NEXT: 00000078 <l_other>:
# CHECK-NEXT:       78:      	lwc2	$9, 0x0($4)
# CHECK-NEXT:       7c:      	mfc2	$3, $10, 0x0
# CHECK-EMPTY:
# CHECK-NEXT: 00000080 <w_read>:
# CHECK-NEXT:       80:      	mtc2	$2, $9, 0x0
# CHECK-NEXT:       84:      	addu	$4, $4, $4
# CHECK-NEXT:       88:      	nop
# CHECK-NEXT:       8c:      	swc2	$9, 0x0($5)
# CHECK-EMPTY:
# CHECK-NEXT: 00000090 <irgb>:
# CHECK-NEXT:       90:      	mtc2	$2, $28, 0x0
# CHECK-NEXT:       94:      	nop
# CHECK-NEXT:       98:      	nop
# CHECK-NEXT:       9c:      	nop
# CHECK-NEXT:       a0:      	cop2	0x180001
# CHECK-EMPTY:
# CHECK-NEXT: 000000a4 <irgb_ir1>:
# CHECK-NEXT:       a4:      	mtc2	$2, $28, 0x0
# CHECK-NEXT:       a8:      	nop
# CHECK-NEXT:       ac:      	nop
# CHECK-NEXT:       b0:      	nop
# CHECK-NEXT:       b4:      	mfc2	$3, $9, 0x0
# CHECK-EMPTY:
# CHECK-NEXT: 000000b8 <irgb_ir3>:
# CHECK-NEXT:       b8:      	mtc2	$2, $28, 0x0
# CHECK-NEXT:       bc:      	nop
# CHECK-NEXT:       c0:      	nop
# CHECK-NEXT:       c4:      	mfc2	$3, $11, 0x0
# CHECK-EMPTY:
# CHECK-NEXT: 000000c8 <ir_orgb>:
# CHECK-NEXT:       c8:      	mtc2	$2, $9, 0x0
# CHECK-NEXT:       cc:      	nop
# CHECK-NEXT:       d0:      	nop
# CHECK-NEXT:       d4:      	mfc2	$3, $29, 0x0
# CHECK-EMPTY:
# CHECK-NEXT: 000000d8 <lzc>:
# CHECK-NEXT:       d8:      	mtc2	$2, $30, 0x0
# CHECK-NEXT:       dc:      	nop
# CHECK-NEXT:       e0:      	nop
# CHECK-NEXT:       e4:      	mfc2	$3, $31, 0x0
# CHECK-EMPTY:
# CHECK-NEXT: 000000e8 <ctl_data>:
# CHECK-NEXT:       e8:      	ctc2	$2, $9
# CHECK-NEXT:       ec:      	nop
# CHECK-NEXT:       f0:      	mfc2	$3, $9, 0x0
# CHECK-EMPTY:
# CHECK-NEXT: 000000f4 <ctl_read>:
# CHECK-NEXT:       f4:      	ctc2	$2, $9
# CHECK-NEXT:       f8:      	nop
# CHECK-NEXT:       fc:      	nop
# CHECK-NEXT:      100:      	cfc2	$3, $9
# CHECK-EMPTY:
# CHECK-NEXT: 00000104 <cmd_read>:
# CHECK-NEXT:      104:      	cop2	0x180001
# CHECK-NEXT:      108:      	mfc2	$3, $9, 0x0
# CHECK-EMPTY:
# CHECK-NEXT: 0000010c <psyqo_safe>:
# CHECK-NEXT:      10c:      	mtc2	$2, $0, 0x0
# CHECK-NEXT:      110:      	nop
# CHECK-NEXT:      114:      	nop
# CHECK-NEXT:      118:      	cop2	0x180001
# CHECK-EMPTY:
# CHECK-NEXT: 0000011c <br>:
# CHECK-NEXT:      11c:      	mtc2	$2, $0, 0x0
# CHECK-NEXT:      120:      	beqz	$4, 0x11c
# CHECK-NEXT:      124:      	nop
# CHECK-NEXT:      128:      	cop2	0x180001
# CHECK-EMPTY:
# CHECK-NEXT: 0000012c <nr>:
# CHECK-NEXT:      12c:      	mtc2	$2, $0, 0x0
# CHECK-NEXT:      130:      	cop2	0x180001
# CHECK-EMPTY:
# CHECK-NEXT: 00000134 <tail>:
# CHECK-NEXT:      134:      	mtc2	$2, $28, 0x0
# CHECK-NEXT:      138:      	nop
# CHECK-NEXT:      13c:      	nop
# CHECK-NEXT:      140:      	nop
