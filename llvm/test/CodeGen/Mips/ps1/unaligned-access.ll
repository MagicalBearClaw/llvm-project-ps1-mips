; The R3000A raises an address error (AdEL/AdES) on a misaligned lh/lhu/lw or
; sh/sw (psx-spx "COP0 - Exception Handling", BadVaddr). Loads and stores with
; less than natural alignment must be split or use lwl/lwr/swl/swr.
; See docs/ps1/hazards.md, H11.
;
; The reverse also holds: a naturally aligned access is never "fixed" into
; lwl/lwr or byte accesses, so a bad pointer still traps as on hardware.
;
; Status: correct in LLVM 22.1.8 (locked by MIC-24).
; RUN: llc < %s -mtriple=mipsel-sony-psx -relocation-model=static \
; RUN:   | FileCheck %s
; RUN: llc < %s -mtriple=mipsel-unknown-none-elf -mcpu=mips1 -mattr=+soft-float \
; RUN:   -relocation-model=static -frame-pointer=none | FileCheck %s

define i32 @load_align1(ptr %p) {
; CHECK-LABEL: load_align1:
; CHECK-NOT:   {{[[:space:]]lw[[:space:]]}}
; CHECK:       lwl
; CHECK:       lwr
  %v = load i32, ptr %p, align 1
  ret i32 %v
}

define void @store_align1(ptr %p, i32 %v) {
; CHECK-LABEL: store_align1:
; CHECK-NOT:   {{[[:space:]]sw[[:space:]]}}
; CHECK:       swl
; CHECK:       swr
  store i32 %v, ptr %p, align 1
  ret void
}

define i32 @load_align2(ptr %p) {
; CHECK-LABEL: load_align2:
; CHECK-NOT:   {{[[:space:]]lw[[:space:]]}}
; CHECK:       {{lwl|lhu}}
; CHECK:       {{lwr|lhu}}
  %v = load i32, ptr %p, align 2
  ret i32 %v
}

define i32 @load_i16_align1(ptr %p) {
; CHECK-LABEL: load_i16_align1:
; CHECK-NOT:   {{[[:space:]]lhu?[[:space:]]}}
; CHECK:       lbu
; CHECK:       lbu
  %v = load i16, ptr %p, align 1
  %z = zext i16 %v to i32
  ret i32 %z
}

define i32 @load_i16_sext_align1(ptr %p) {
; CHECK-LABEL: load_i16_sext_align1:
; CHECK-NOT:   {{[[:space:]]lhu?[[:space:]]}}
; CHECK-DAG:   lb ${{[0-9]+}}, 1($4)
; CHECK-DAG:   lbu ${{[0-9]+}}, 0($4)
  %v = load i16, ptr %p, align 1
  %s = sext i16 %v to i32
  ret i32 %s
}

define void @store_i16_align1(ptr %p, i16 %v) {
; CHECK-LABEL: store_i16_align1:
; CHECK-NOT:   {{[[:space:]]sh[[:space:]]}}
; CHECK-DAG:   sb $5, 0($4)
; CHECK-DAG:   sb ${{[0-9]+}}, 1($4)
  store i16 %v, ptr %p, align 1
  ret void
}

; A volatile unaligned word has no single-instruction form on MIPS I; it uses
; the same lwl/lwr pair as GCC.
define i32 @load_volatile_align1(ptr %p) {
; CHECK-LABEL: load_volatile_align1:
; CHECK:       lwl
; CHECK:       lwr
  %v = load volatile i32, ptr %p, align 1
  ret i32 %v
}

; Naturally aligned accesses use the plain instruction, never lwl/lwr/swl/swr
; or a byte sequence.
define i32 @load_align4(ptr %p) {
; CHECK-LABEL: load_align4:
; CHECK-NOT:   {{lwl|lwr|lbu|lhu}}
; CHECK:       lw $2, 0($4)
; CHECK-NOT:   {{lwl|lwr|lbu|lhu}}
; CHECK:       .end load_align4
  %v = load i32, ptr %p, align 4
  ret i32 %v
}

define void @store_align4(ptr %p, i32 %v) {
; CHECK-LABEL: store_align4:
; CHECK-NOT:   {{swl|swr|sb|sh}}
; CHECK:       sw $5, 0($4)
; CHECK-NOT:   {{swl|swr|sb|sh}}
; CHECK:       .end store_align4
  store i32 %v, ptr %p, align 4
  ret void
}

define i32 @load_i16_align2(ptr %p) {
; CHECK-LABEL: load_i16_align2:
; CHECK-NOT:   {{lwl|lwr|lbu|lb }}
; CHECK:       lh $2, 0($4)
; CHECK-NOT:   {{lwl|lwr|lbu|lb }}
; CHECK:       .end load_i16_align2
  %v = load i16, ptr %p, align 2
  %s = sext i16 %v to i32
  ret i32 %s
}

define void @store_i16_align2(ptr %p, i16 %v) {
; CHECK-LABEL: store_i16_align2:
; CHECK-NOT:   {{swl|swr|sb}}
; CHECK:       sh $5, 0($4)
; CHECK-NOT:   {{swl|swr|sb}}
; CHECK:       .end store_i16_align2
  store i16 %v, ptr %p, align 2
  ret void
}

; An aligned word at a constant offset of a packed-looking struct pointer stays
; one lw when the IR says align 4.
define i32 @load_align4_offset(ptr %p) {
; CHECK-LABEL: load_align4_offset:
; CHECK-NOT:   {{lwl|lwr}}
; CHECK:       lw $2, 8($4)
; CHECK-NOT:   {{lwl|lwr}}
; CHECK:       .end load_align4_offset
  %q = getelementptr i8, ptr %p, i32 8
  %v = load i32, ptr %q, align 4
  ret i32 %v
}
