; With IPRA, a local norecurse function saves only $ra (ipra-ra-save.ll). An
; interrupt handler keeps saving every register it uses: the code it
; interrupted does not expect any of them to change.
; RUN: llc -mtriple=mipsel-unknown-elf -mcpu=mips32r2 -O2 -enable-ipra < %s \
; RUN:   | FileCheck %s

@g = global i32 0

define internal void @isr() norecurse noinline "interrupt"="sw0" {
; CHECK-LABEL: isr:
; CHECK-DAG:   sw $1, [[AT:[0-9]+]]($sp)
; CHECK-DAG:   sw $2, [[V0:[0-9]+]]($sp)
; CHECK:       lui $1, %hi(g)
; CHECK-DAG:   lw $1, [[AT]]($sp)
; CHECK-DAG:   lw $2, [[V0]]($sp)
; CHECK:       eret
  %v = load volatile i32, ptr @g
  %r = mul i32 %v, %v
  store volatile i32 %r, ptr @g
  ret void
}

define void @entry() {
  call void @isr()
  ret void
}
