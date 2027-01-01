# gas splits macro arguments at every comma: parentheses only keep a space
# from ending an argument, and they need not balance within one. PSn00bSDK's
# GTE macros depend on it: `nMVMVA(1, 0, 3, 3, 0)` passes `(1`, `0`, `3`,
# `3` and `0)`, and the parentheses balance in the macro's expression. The
# psx triple follows gas; other triples keep LLVM's grouping (MIC-149).
# Reference: GNU as 2.47, mipsel-none-elf-as -march=r3000.

# RUN: llvm-mc -triple=mipsel-sony-psx -show-encoding %s \
# RUN:   | FileCheck --check-prefix=PSX %s
# RUN: not llvm-mc -triple=mipsel-unknown-linux -show-encoding %s 2>&1 \
# RUN:   | FileCheck --check-prefix=HOSTED %s

.macro A a b c
    .ascii "<\a|\b|\c>"
.endm

# From PSn00bSDK v0.24, libpsn00b/include/inline_s.inc.
.macro nMVMVA sf mx v cv lm
	nop
	nop
	cop2	0x0400012|(\sf<<19)|(\mx<<17)|(\v<<15)|(\cv<<13)|(\lm<<10)
.endm
.macro MVMVA sf mx v cv lm
	cop2	0x0400012|(\sf<<19)|(\mx<<17)|(\v<<15)|(\cv<<13)|(\lm<<10)
.endm

    .data
# PSX: .ascii "<(1|2|3)>"
    A(1, 2, 3)
# PSX: .ascii "<(x+y)|z|w>"
    A (x + y), z, w
# PSX: .ascii "<(1+2)|3|4>"
    A ( 1 + 2 ),3,4
# PSX: .ascii "<1|2|3>"
    A 1 2 3

    .text
    .set noreorder
# PSX:      nop
# PSX-NEXT: nop
# PSX-NEXT: mvmva 1, 0, 3, 3, 0 # encoding: [0x12,0xe0,0x49,0x4a]
    nMVMVA(1, 0, 3, 3, 0)
# PSX-NEXT: mvmva 1, 0, 0, 3, 0 # encoding: [0x12,0x60,0x48,0x4a]
    MVMVA(1, 0, 0, 3, 0)
# PSX-NEXT: mvmva 1, 0, 0, 3, 0 # encoding: [0x12,0x60,0x48,0x4a]
    MVMVA 1, 0, 0, 3, 0

# Elsewhere a parenthesised list stays one argument, spaces included, and
# PSn00bSDK's macros do not assemble.
# HOSTED-DAG: .ascii "<(1, 2, 3)||>"
# HOSTED-DAG: .ascii "<( 1 + 2 )|3|4>"
# HOSTED-DAG: error: expected ')'
