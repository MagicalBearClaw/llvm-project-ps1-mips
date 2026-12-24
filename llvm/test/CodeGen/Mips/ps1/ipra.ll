; IPRA is on by default for mipsel-sony-psx (GCC -fipa-ra parity): a caller
; keeps values in caller-saved registers across a call to a local function
; that does not clobber them, so it needs no callee-saved spills.
; RUN: llc -mtriple=mipsel-sony-psx -O2 < %s | FileCheck %s --check-prefix=PSX
; RUN: llc -mtriple=mipsel-sony-psx -O1 < %s | FileCheck %s --check-prefix=PSX
; Other MIPS targets keep the LLVM default (IPRA off).
; RUN: llc -mtriple=mipsel-unknown-elf -mcpu=mips32 -O2 < %s \
; RUN:   | FileCheck %s --check-prefix=MIPS
; An explicit -enable-ipra=false still wins.
; RUN: llc -mtriple=mipsel-sony-psx -O2 -enable-ipra=false < %s \
; RUN:   | FileCheck %s --check-prefix=MIPS

@g = global i32 0

define internal fastcc i32 @leaf(i32 %x) noinline {
  %v = load volatile i32, ptr @g
  %r = add i32 %v, %x
  store volatile i32 %r, ptr @g
  ret i32 %r
}

; %a and %b are live across both calls. With IPRA they stay in registers
; @leaf does not touch; without it they need $16/$17.
define i32 @caller(i32 %a, i32 %b) {
; PSX-LABEL: caller:
; PSX-NOT: $16
; PSX-NOT: $17
; PSX: jal leaf
; PSX-NOT: $16
; PSX-NOT: $17
; PSX: jal leaf
; PSX-NOT: $16
; PSX-NOT: $17
; PSX: .end caller
;
; MIPS-LABEL: caller:
; MIPS: sw $16
; MIPS: .end caller
  %x = call fastcc i32 @leaf(i32 %a)
  %y = call fastcc i32 @leaf(i32 %b)
  %s = add i32 %x, %a
  %t = add i32 %y, %b
  %u = mul i32 %s, %t
  ret i32 %u
}
