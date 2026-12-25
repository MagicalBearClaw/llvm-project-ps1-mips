; Volatile MMIO accesses keep their width. Some IO ports only react to one store
; width, for example the PCSX-Redux exit port 0x1f802082 needs a 16-bit store.
; Also, 8- and 16-bit stores drive all 32 GPR bits onto the bus, so some
; 32-bit IO registers see the whole register (psx-spx "CPU Load/Store
; Opcodes", Caution - 8/16-bit writes). See docs/ps1/hazards.md, H14.
;
; Upper bits: a narrow store puts the whole source register on the bus. Like
; GCC 16, LLVM stores the C value's register as is and adds no mask (C only
; defines the low bits), and drops a redundant `& 0xffff`. Code that needs the
; upper bits clear for a 32-bit IO register must store a 32-bit value.
;
; Status: correct in LLVM 22.1.8; upper bits audited against GCC 16 in MIC-24.
; RUN: llc < %s -mtriple=mipsel-sony-psx -relocation-model=static \
; RUN:   | FileCheck %s
; RUN: llc < %s -mtriple=mipsel-unknown-none-elf -mcpu=mips1 -mattr=+soft-float \
; RUN:   -relocation-model=static -frame-pointer=none | FileCheck %s

define void @exit16() {
; CHECK-LABEL: exit16:
; CHECK:       sh ${{[0-9]+}},
; CHECK-NOT:   sb
; CHECK-NOT:   sw
  store volatile i16 42, ptr inttoptr (i32 528490626 to ptr), align 2
  ret void
}

define i32 @read32() {
; CHECK-LABEL: read32:
; CHECK:       lw ${{[0-9]+}},
; CHECK-NOT:   lhu
  %v = load volatile i32, ptr inttoptr (i32 528486512 to ptr), align 4
  ret i32 %v
}

; The argument register is stored directly: no andi, no extra instruction.
define void @store16_arg(i32 %x) {
; CHECK-LABEL: store16_arg:
; CHECK-NOT:   andi
; CHECK:       sh $4,
; CHECK-NOT:   andi
; CHECK:       .end store16_arg
  %t = trunc i32 %x to i16
  store volatile i16 %t, ptr inttoptr (i32 528489472 to ptr), align 2
  ret void
}

define void @store16_masked(i32 %x) {
; CHECK-LABEL: store16_masked:
; CHECK-NOT:   andi
; CHECK:       sh $4,
; CHECK-NOT:   andi
; CHECK:       .end store16_masked
  %m = and i32 %x, 65535
  %t = trunc i32 %m to i16
  store volatile i16 %t, ptr inttoptr (i32 528489472 to ptr), align 2
  ret void
}

define void @store8_arg(i32 %x) {
; CHECK-LABEL: store8_arg:
; CHECK-NOT:   {{andi|sh|sw}}
; CHECK:       sb $4,
; CHECK-NOT:   {{andi|sh|sw}}
; CHECK:       .end store8_arg
  %t = trunc i32 %x to i8
  store volatile i8 %t, ptr inttoptr (i32 528486464 to ptr), align 1
  ret void
}
