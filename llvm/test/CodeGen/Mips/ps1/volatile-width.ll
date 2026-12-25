; A volatile access keeps the width and the count the IR gives it. MMIO
; registers can react to the access itself (read-to-clear, FIFO pops, ports that
; only decode one width), so a volatile i32 load must stay one lw even when only
; 8 or 16 bits of the result are used, and neighbouring volatile accesses are
; never merged or split. GCC 16 narrows such loads to lbu/lhu unless given
; -fno-fuse-ops-with-volatile-access; LLVM does not. Non-volatile loads may be
; narrowed, which is checked here too so the contrast stays visible.
; See docs/ps1/hazards.md, H14.
;
; RUN: llc < %s -mtriple=mipsel-sony-psx -relocation-model=static \
; RUN:   | FileCheck %s
; RUN: llc < %s -mtriple=mipsel-unknown-none-elf -mcpu=mips1 -mattr=+soft-float \
; RUN:   -relocation-model=static -frame-pointer=none | FileCheck %s

define i32 @vol_mask8(ptr %p) {
; CHECK-LABEL: vol_mask8:
; CHECK-NOT:   {{lbu|lhu|lb|lh}}
; CHECK:       lw ${{[0-9]+}}, 0($4)
; CHECK-NOT:   {{lbu|lhu|lb|lh}}
; CHECK:       andi ${{[0-9]+}}, ${{[0-9]+}}, 255
  %v = load volatile i32, ptr %p, align 4
  %m = and i32 %v, 255
  ret i32 %m
}

define i32 @vol_shr24(ptr %p) {
; CHECK-LABEL: vol_shr24:
; CHECK-NOT:   {{lbu|lhu|lb|lh}}
; CHECK:       lw ${{[0-9]+}}, 0($4)
; CHECK-NOT:   {{lbu|lhu|lb|lh}}
; CHECK:       srl ${{[0-9]+}}, ${{[0-9]+}}, 24
  %v = load volatile i32, ptr %p, align 4
  %m = lshr i32 %v, 24
  ret i32 %m
}

define i32 @vol_trunc16(ptr %p) {
; CHECK-LABEL: vol_trunc16:
; CHECK-NOT:   {{lbu|lhu|lb|lh}}
; CHECK:       lw ${{[0-9]+}}, 0($4)
; CHECK-NOT:   {{lbu|lhu|lb|lh}}
; CHECK:       andi ${{[0-9]+}}, ${{[0-9]+}}, 65535
  %v = load volatile i32, ptr %p, align 4
  %t = trunc i32 %v to i16
  %z = zext i16 %t to i32
  ret i32 %z
}

; The same IR without volatile is narrowed to one byte load.
define i32 @nonvol_mask8(ptr %p) {
; CHECK-LABEL: nonvol_mask8:
; CHECK:       lbu ${{[0-9]+}}, 0($4)
; CHECK-NOT:   {{[[:space:]]lw[[:space:]]}}
  %v = load i32, ptr %p, align 4
  %m = and i32 %v, 255
  ret i32 %m
}

; A volatile load whose result is unused is still performed.
define void @vol_unused(ptr %p) {
; CHECK-LABEL: vol_unused:
; CHECK:       lw ${{[0-9]+}}, 0($4)
  %v = load volatile i32, ptr %p, align 4
  ret void
}

; Two adjacent volatile i16 stores stay two sh, in order.
define void @vol_store_pair(ptr %p) {
; CHECK-LABEL: vol_store_pair:
; CHECK-NOT:   {{[[:space:]]sw[[:space:]]}}
; CHECK:       sh ${{[0-9]+}}, 0($4)
; CHECK-NOT:   {{[[:space:]]sw[[:space:]]}}
; CHECK:       sh ${{[0-9]+}}, 2($4)
  store volatile i16 1, ptr %p, align 4
  %q = getelementptr i8, ptr %p, i32 2
  store volatile i16 2, ptr %q, align 2
  ret void
}

; Without volatile the pair is merged into one sw.
define void @nonvol_store_pair(ptr %p) {
; CHECK-LABEL: nonvol_store_pair:
; CHECK-NOT:   sh
; CHECK:       sw ${{[0-9]+}}, 0($4)
  store i16 1, ptr %p, align 4
  %q = getelementptr i8, ptr %p, i32 2
  store i16 2, ptr %q, align 2
  ret void
}

; Two adjacent volatile i16 loads stay two lhu, in order.
define i32 @vol_load_pair(ptr %p) {
; CHECK-LABEL: vol_load_pair:
; CHECK-NOT:   {{[[:space:]]lw[[:space:]]}}
; CHECK:       lhu ${{[0-9]+}}, 0($4)
; CHECK-NEXT:  lhu ${{[0-9]+}}, 2($4)
  %a = load volatile i16, ptr %p, align 4
  %q = getelementptr i8, ptr %p, i32 2
  %b = load volatile i16, ptr %q, align 2
  %za = zext i16 %a to i32
  %zb = zext i16 %b to i32
  %s = add i32 %za, %zb
  ret i32 %s
}

; A volatile i32 read-modify-write that only changes bit 0 stays lw/sw, not
; lbu/sb.
define void @vol_rmw(ptr %p) {
; CHECK-LABEL: vol_rmw:
; CHECK-NOT:   {{lbu|sb}}
; CHECK:       lw ${{[0-9]+}}, 0($4)
; CHECK:       ori
; CHECK-NOT:   {{lbu|sb}}
; CHECK:       sw ${{[0-9]+}}, 0($4)
  %v = load volatile i32, ptr %p, align 4
  %o = or i32 %v, 1
  store volatile i32 %o, ptr %p, align 4
  ret void
}

; A volatile i32 store of a value with zero upper bytes stays one sw.
define void @vol_store_small(ptr %p) {
; CHECK-LABEL: vol_store_small:
; CHECK-NOT:   {{sb|sh}}
; CHECK:       sw ${{[0-9]+}}, 0($4)
  store volatile i32 1, ptr %p, align 4
  ret void
}

; Two reads of the same volatile address are both performed.
define i32 @vol_read_twice(ptr %p) {
; CHECK-LABEL: vol_read_twice:
; CHECK:       lw ${{[0-9]+}}, 0($4)
; CHECK:       lw ${{[0-9]+}}, 0($4)
  %a = load volatile i32, ptr %p, align 4
  %b = load volatile i32, ptr %p, align 4
  %s = add i32 %a, %b
  ret i32 %s
}
