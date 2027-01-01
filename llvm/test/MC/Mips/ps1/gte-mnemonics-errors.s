# Named GTE commands (MIC-43): operand errors on r3000a, and no names on CPUs
# without the GTE. See docs/ps1/gte.md.
#
# RUN: not llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=r3000a \
# RUN:   --defsym OPERANDS=1 2>&1 | FileCheck %s --check-prefix=ERR
# RUN: not llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=mips1 \
# RUN:   --defsym NAMES=1 2>&1 | FileCheck %s --check-prefix=NOGTE
# RUN: not llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=mips32r2 \
# RUN:   --defsym NAMES=1 2>&1 | FileCheck %s --check-prefix=NOGTE
# RUN: not llvm-mc %s -triple=mips64-unknown-linux -mcpu=octeon \
# RUN:   --defsym NAMES=1 2>&1 | FileCheck %s --check-prefix=NOGTE

.ifdef OPERANDS
# ERR: :[[@LINE+1]]:{{[0-9]+}}: error: sf must be 0 or 1
        sqr     2
# ERR: :[[@LINE+1]]:{{[0-9]+}}: error: lm must be 0 or 1
        op      1, 2
# ERR: :[[@LINE+1]]:{{[0-9]+}}: error: mx must be 0 to 3
        mvmva   0, 4, 0, 0, 0
# ERR: :[[@LINE+1]]:{{[0-9]+}}: error: cv must be 0 to 3
        mvmva   0, 0, 0, -1, 0
# ERR: :[[@LINE+1]]:{{[0-9]+}}: error: mvmva takes 5 operands
        mvmva   1, 0, 0
# ERR: :[[@LINE+1]]:{{[0-9]+}}: error: mvmva takes 5 operands
        mvmva   1, 0, 0, 0, 0, 0
# ERR: :[[@LINE+1]]:{{[0-9]+}}: error: sqr takes 1 operand
        sqr
# ERR: :[[@LINE+1]]:{{[0-9]+}}: error: rtps takes no operands
        rtps    1
# ERR: :[[@LINE+1]]:{{[0-9]+}}: error: expected absolute expression
        sqr     undefined_symbol
.endif

.ifdef NAMES
# NOGTE: :[[@LINE+1]]:{{[0-9]+}}: error: unknown instruction
        rtps
# NOGTE: :[[@LINE+1]]:{{[0-9]+}}: error: unknown instruction
        mvmva   1, 0, 0, 0, 0
# NOGTE: :[[@LINE+1]]:{{[0-9]+}}: error: unknown instruction
        dcpl
.endif
