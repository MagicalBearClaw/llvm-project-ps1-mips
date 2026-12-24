# rfe exists on MIPS I and II only: MIPS III and MIPS32 replaced it with eret
# (MIC-18). The assembler rejects it there, and the disassembler does not
# decode it.
#
# RUN: not llvm-mc %s -triple=mips-unknown-none-elf -mcpu=mips3 2>&1 \
# RUN:   | FileCheck %s --check-prefix=ERR
# RUN: not llvm-mc %s -triple=mips-unknown-none-elf -mcpu=mips32 2>&1 \
# RUN:   | FileCheck %s --check-prefix=ERR
# RUN: not llvm-mc %s -triple=mips-unknown-none-elf -mcpu=mips32r2 2>&1 \
# RUN:   | FileCheck %s --check-prefix=ERR
# RUN: not llvm-mc %s -triple=mips64-unknown-none-elf -mcpu=mips64 2>&1 \
# RUN:   | FileCheck %s --check-prefix=ERR
# RUN: echo "0x42 0x00 0x00 0x10" | llvm-mc --disassemble \
# RUN:   -triple=mips-unknown-none-elf -mcpu=mips32 2>&1 \
# RUN:   | FileCheck %s --check-prefix=DIS32
# RUN: echo "0x42 0x00 0x00 0x10" | llvm-mc --disassemble \
# RUN:   -triple=mips-unknown-none-elf -mcpu=mips1 2>&1 \
# RUN:   | FileCheck %s --check-prefix=DIS1

# ERR: error: instruction requires a CPU feature not currently enabled
        rfe

# DIS32: warning: invalid instruction encoding
# DIS1: rfe
