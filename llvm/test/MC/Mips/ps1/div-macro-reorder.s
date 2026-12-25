# The div/divu/rem/remu macros under `.set reorder` on MIPS I.
#
# Before llvm/llvm-project#172967 the expansion was
#     bnez $5, 1f ; div $zero, $4, $5 ; break 7 ; 1: mflo $4
# and `.set reorder` put a nop in the bnez delay slot, so the div only ran
# when the divisor was zero. Now the div comes first and the delay slot
# holds a nop. The signed overflow check (`break 6`) is gone too; MIC-22
# tracks whether to bring it back as an opt-in.
#
# gas fills the delay slot with the div instead. Both versions take the same
# number of cycles: mflo/mfhi interlock until the divide is done, which takes
# far longer than the extra nop.
#
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=mips1 -filetype=obj \
# RUN:   | llvm-objdump -d -z --mcpu=mips1 --no-show-raw-insn - | FileCheck %s
# RUN: llvm-mc %s -triple=mipsel-sony-psx -filetype=obj \
# RUN:   | llvm-objdump -d -z --mcpu=mips1 --no-show-raw-insn - | FileCheck %s

        .set reorder
# CHECK:       0: div $zero, $4, $5
# CHECK-NEXT:  4: bnez $5, 0x10
# CHECK-NEXT:  8: nop
# CHECK-NEXT:  c: break 0x7
# CHECK-NEXT: 10: mflo $4
        div     $a0, $a1

# The next divide is two instructions after the mflo (HI/LO hazard).
# CHECK-NEXT: 14: nop
# CHECK-NEXT: 18: nop
# CHECK-NEXT: 1c: divu $zero, $4, $5
# CHECK-NEXT: 20: bnez $5, 0x2c
# CHECK-NEXT: 24: nop
# CHECK-NEXT: 28: break 0x7
# CHECK-NEXT: 2c: mflo $2
        divu    $v0, $a0, $a1

# CHECK-NEXT: 30: nop
# CHECK-NEXT: 34: nop
# CHECK-NEXT: 38: div $zero, $4, $5
# CHECK-NEXT: 3c: bnez $5, 0x48
# CHECK-NEXT: 40: nop
# CHECK-NEXT: 44: break 0x7
# CHECK-NEXT: 48: mfhi $2
        rem     $v0, $a0, $a1

# CHECK-NEXT: 4c: nop
# CHECK-NEXT: 50: nop
# CHECK-NEXT: 54: divu $zero, $4, $5
# CHECK-NEXT: 58: bnez $5, 0x64
# CHECK-NEXT: 5c: nop
# CHECK-NEXT: 60: break 0x7
# CHECK-NEXT: 64: mfhi $2
        remu    $v0, $a0, $a1

# CHECK-NOT: break 0x6
