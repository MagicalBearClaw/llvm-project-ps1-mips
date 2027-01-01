# cfc2, ctc2 and `cop2 imm25` (MIC-42): the GTE's control registers and its
# commands. gas has them on every ISA but Octeon, with these encodings, and
# accepts `c2` for `cop2`. See docs/ps1/hazards.md, H5.
#
# On r3000a the GTE word prints by name (MIC-43, gte-mnemonics.s).
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=r3000a -show-encoding \
# RUN:   --defsym VALID=1 | FileCheck %s --check-prefixes=CHECK,GTE
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=mips1 -show-encoding \
# RUN:   --defsym VALID=1 | FileCheck %s --check-prefixes=CHECK,NOGTE
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=mips32r2 -show-encoding \
# RUN:   --defsym VALID=1 | FileCheck %s --check-prefixes=CHECK,NOGTE
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=mips32r6 -show-encoding \
# RUN:   --defsym VALID=1 | FileCheck %s --check-prefixes=CHECK,NOGTE
# Round trip: the object disassembles to the same instructions.
# RUN: llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=r3000a -filetype=obj \
# RUN:   --defsym VALID=1 | llvm-objdump -d --no-show-raw-insn - \
# RUN:   | FileCheck %s --check-prefix=DIS
# RUN: not llvm-mc %s -triple=mipsel-unknown-none-elf -mcpu=r3000a \
# RUN:   --defsym INVALID=1 2>&1 | FileCheck %s --check-prefix=ERR
# RUN: not llvm-mc %s -triple=mips64-unknown-linux -mcpu=octeon \
# RUN:   --defsym VALID=1 2>&1 | FileCheck %s --check-prefix=OCTEON

.ifdef VALID
# CHECK: cfc2 $3, $31      # encoding: [0x00,0xf8,0x43,0x48]
# CHECK: cfc2 $3, $0       # encoding: [0x00,0x00,0x43,0x48]
# CHECK: ctc2 $2, $31      # encoding: [0x00,0xf8,0xc2,0x48]
# CHECK: ctc2 $zero, $26   # encoding: [0x00,0xd0,0xc0,0x48]
# GTE:   rtps              # encoding: [0x01,0x00,0x18,0x4a]
# NOGTE: cop2 1572865      # encoding: [0x01,0x00,0x18,0x4a]
# CHECK: cop2 33554431     # encoding: [0xff,0xff,0xff,0x4b]
# CHECK: cop2 0            # encoding: [0x00,0x00,0x00,0x4a]
# CHECK: cop2 74           # encoding: [0x4a,0x00,0x00,0x4a]
# DIS:      cfc2 $3, $31
# DIS-NEXT: cfc2 $3, $0
# DIS-NEXT: ctc2 $2, $31
# DIS-NEXT: ctc2 $zero, $26
# DIS-NEXT: cop2 0x180001
# DIS-NEXT: cop2 0x1ffffff
# DIS-NEXT: cop2 0x0
# DIS-NEXT: cop2 0x4a
# OCTEON-COUNT-8: error: instruction requires a CPU feature not currently enabled
        .set noreorder
        cfc2    $3, $31
        cfc2    $3, $0
        ctc2    $2, $31
        # psyqo's form: an "i" operand after a literal $.
        ctc2    $0, $26
        cop2    0x0180001
        cop2    0x1ffffff
        cop2    0
        c2      0x4a
.endif

.ifdef INVALID
# ERR: :[[@LINE+1]]:17: error: expected 25-bit unsigned immediate
        cop2    0x2000000
# ERR: :[[@LINE+1]]:17: error: expected 25-bit unsigned immediate
        cop2    -1
# ERR: :[[@LINE+1]]:17: error: expected 25-bit unsigned immediate
        cop2    $3
# ERR: :[[@LINE+1]]:9: error: too few operands for instruction
        cop2
# ERR: :[[@LINE+1]]:21: error: invalid register number
        cfc2    $3, $32
# ERR: :[[@LINE+1]]:9: error: too few operands for instruction
        ctc2    $3
.endif
