# -mpsyq-div-check in the assembler: the signed div/rem macros get the
# INT_MIN / -1 check that Psy-Q's ASPSX emits, instruction for instruction
# as maspsx `--expand-div` writes it. Unsigned and 64-bit macros are
# unchanged. See test/CodeGen/Mips/ps1/div-psyq-check.ll for the compiler.
#
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=mips1 -mpsyq-div-check \
# RUN:   -filetype=obj | llvm-objdump -d -z --mcpu=mips1 --no-show-raw-insn - \
# RUN:   | FileCheck %s
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=mips1 -mpsyq-div-check \
# RUN:   -mno-check-zero-division -filetype=obj \
# RUN:   | llvm-objdump -d -z --mcpu=mips1 --no-show-raw-insn - \
# RUN:   | FileCheck %s --check-prefix=NOZERO
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=mips1 -filetype=obj \
# RUN:   | llvm-objdump -d -z --mcpu=mips1 --no-show-raw-insn - \
# RUN:   | FileCheck %s --check-prefix=OFF
# RUN: not llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=mips1 \
# RUN:   -mpsyq-div-check --defsym NOAT=1 -o /dev/null 2>&1 \
# RUN:   | FileCheck %s --check-prefix=ERR

        .set noreorder
# CHECK:       0: div $zero, $4, $5
# CHECK-NEXT:  4: bnez $5, 0x10
# CHECK-NEXT:  8: nop
# CHECK-NEXT:  c: break 0x7
# CHECK-NEXT: 10: addiu $1, $zero, -0x1
# CHECK-NEXT: 14: bne $5, $1, 0x28
# CHECK-NEXT: 18: lui $1, 0x8000
# CHECK-NEXT: 1c: bne $4, $1, 0x28
# CHECK-NEXT: 20: nop
# CHECK-NEXT: 24: break 0x6
# CHECK-NEXT: 28: mflo $2
# NOZERO:      0: div $zero, $4, $5
# NOZERO-NEXT: 4: addiu $1, $zero, -0x1
# NOZERO-NEXT: 8: bne $5, $1, 0x1c
# NOZERO-NEXT: c: lui $1, 0x8000
# NOZERO-NEXT: 10: bne $4, $1, 0x1c
# NOZERO-NEXT: 14: nop
# NOZERO-NEXT: 18: break 0x6
# NOZERO-NEXT: 1c: mflo $2
        div     $2, $4, $5

# CHECK:      div $zero, $4, $5
# CHECK:      break 0x7
# CHECK-NEXT: addiu $1, $zero, -0x1
# CHECK-NEXT: bne $5, $1,
# CHECK-NEXT: lui $1, 0x8000
# CHECK-NEXT: bne $4, $1,
# CHECK-NEXT: nop
# CHECK-NEXT: break 0x6
# CHECK-NEXT: mfhi $3
        rem     $3, $4, $5

# CHECK:      divu $zero, $4, $5
# CHECK-NEXT: bnez $5,
# CHECK-NEXT: nop
# CHECK-NEXT: break 0x7
# CHECK-NEXT: mflo $2
# CHECK-NEXT: divu $zero, $4, $5
# CHECK-NEXT: bnez $5,
# CHECK-NEXT: nop
# CHECK-NEXT: break 0x7
# CHECK-NEXT: mfhi $2
        divu    $2, $4, $5
        remu    $2, $4, $5

# A constant divisor cannot be INT_MIN / -1 at run time: -1 becomes a negate.
# CHECK-NEXT: neg $2, $4
# CHECK-NEXT: addiu $1, $zero, 0x7
# CHECK-NEXT: div $zero, $4, $1
# CHECK-NEXT: mflo $2
        div     $2, $4, -1
        div     $2, $4, 7

# OFF-NOT: break 0x6

.ifdef NOAT
        .set noat
# ERR: :[[@LINE+1]]:9: error: pseudo-instruction requires $at, which is not available
        div     $2, $4, $5
.endif
