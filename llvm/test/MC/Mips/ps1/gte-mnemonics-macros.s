# A macro named like a GTE command still wins over the command (MIC-43): the
# assembler looks up macros before instructions, as gas does, so SDK macro
# files that define RTPS, MVMVA and the like keep working. Each macro here
# emits a different word from the command it shadows. PSn00bSDK's own
# nMVMVA(...) form is in macro-args-gas-parity.s. See docs/ps1/gte.md.
#
# RUN: llvm-mc %s -triple=mipsel-sony-psx -show-encoding | FileCheck %s

        .set    noreorder
        .macro  RTPS
        cop2    0x0280030
        .endm
        .macro  mvmva sf mx v cv lm
        cop2    0x0400012|(\sf<<19)|(3<<13)
        .endm

# CHECK: rtpt # encoding: [0x30,0x00,0x28,0x4a]
        RTPS
# CHECK-NEXT: mvmva 1, 0, 0, 3, 0 # encoding: [0x12,0x60,0x48,0x4a]
        mvmva   1, 0, 0, 0, 0
# The unshadowed command is unaffected.
# CHECK-NEXT: rtps # encoding: [0x01,0x00,0x18,0x4a]
        rtps
