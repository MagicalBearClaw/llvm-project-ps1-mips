; With IPRA, a local, norecurse function that no call tail-calls saves no
; callee-saved registers: its callers know what it clobbers. $ra is the
; exception. A function that makes a call overwrites $ra with jal, so it must
; still save it, or its own return jumps back into itself. A libcall such as
; a soft-float compare does not show in the IR, so the function is still
; norecurse.
;
; IPRA is the default for psx (MIC-158).
; RUN: llc -mtriple=mipsel-sony-psx -O2 < %s | FileCheck %s --check-prefixes=CHECK,O32
; RUN: llc -mtriple=mipsel-unknown-elf -mcpu=mips32 -mattr=+soft-float -O2 \
; RUN:   -enable-ipra < %s | FileCheck %s --check-prefixes=CHECK,O32
; RUN: llc -mtriple=mips64el-unknown-elf -mcpu=mips64 -mattr=+soft-float -O2 \
; RUN:   -enable-ipra < %s | FileCheck %s --check-prefixes=CHECK,N64

; A soft-float compare is a call to __eqdf2.
define internal fastcc i32 @libcall(double %x) norecurse noinline {
; CHECK-LABEL: libcall:
; O32:         sw $ra, [[OFF:[0-9]+]]($sp)
; N64:         sd $ra, [[OFF:[0-9]+]]($sp)
; CHECK:       jal __eqdf2
; O32:         lw $ra, [[OFF]]($sp)
; N64:         ld $ra, [[OFF]]($sp)
; CHECK:       jr $ra
  %c = fcmp oeq double %x, 0.0
  %r = zext i1 %c to i32
  ret i32 %r
}

; A local leaf that IPRA leaves without spills: it calls nothing.
define internal fastcc i32 @leaf(i32 %x) norecurse noinline {
; CHECK-LABEL: leaf:
; CHECK-NOT:   $ra,
; CHECK:       jr $ra
  %r = mul i32 %x, %x
  ret i32 %r
}

; A direct call to another norecurse local function.
define internal fastcc i32 @calls_leaf(i32 %x) norecurse noinline {
; CHECK-LABEL: calls_leaf:
; O32:         sw $ra, [[OFF:[0-9]+]]($sp)
; N64:         sd $ra, [[OFF:[0-9]+]]($sp)
; CHECK:       jal leaf
; O32:         lw $ra, [[OFF]]($sp)
; N64:         ld $ra, [[OFF]]($sp)
; CHECK:       jr $ra
  %a = call fastcc i32 @leaf(i32 %x)
  %b = add i32 %a, 1
  ret i32 %b
}

define i32 @entry(double %x, i32 %y) {
  %a = call fastcc i32 @libcall(double %x)
  %b = call fastcc i32 @calls_leaf(i32 %y)
  %s = add i32 %a, %b
  ret i32 %s
}
