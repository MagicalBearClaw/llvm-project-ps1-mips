; MIPS I has no LL/SC (MIPS II), so the R3000A raises a Reserved Instruction
; exception on them. Read-modify-write atomics and cmpxchg become libcalls,
; as GCC does for -march=r3000:
; * up to 32 bits: __sync_*_N, which the PS1 runtime implements by masking
;   interrupts (MIC-30);
; * 64 bits: __atomic_*_8, through AtomicExpand.
; Aligned atomic loads and stores up to 32 bits are a single lw/lh/lb or
; sw/sh/sb and stay inline. Fences emit no instruction (see fence-mips1.ll).
;
; RUN: llc < %s -mtriple=mipsel-unknown-none-elf -mcpu=mips1 -mattr=+soft-float \
; RUN:   -relocation-model=static -O2 | FileCheck %s \
; RUN:   --implicit-check-not='{{[[:space:]](ll|sc|sync)[[:space:]]}}'
; RUN: llc < %s -mtriple=mipsel-sony-psx -relocation-model=static -O2 \
; RUN:   | FileCheck %s \
; RUN:   --implicit-check-not='{{[[:space:]](ll|sc|sync)[[:space:]]}}'
; RUN: llc < %s -mtriple=mipsel-sony-psx -relocation-model=static -O0 \
; RUN:   | FileCheck %s --check-prefix=O0 \
; RUN:   --implicit-check-not='{{[[:space:]](ll|sc|sync)[[:space:]]}}'
;
; MIPS II and later keep the inline LL/SC loops.
; RUN: llc < %s -mtriple=mipsel-unknown-none-elf -mcpu=mips2 \
; RUN:   -relocation-model=static -O2 | FileCheck %s --check-prefix=MIPS2

define i32 @load_i32(ptr %p) {
; CHECK-LABEL: load_i32:
; CHECK:       lw $2, 0($4)
; CHECK-NOT:   jal
; CHECK:       .end load_i32
  %v = load atomic i32, ptr %p seq_cst, align 4
  ret i32 %v
}

define void @store_i32(ptr %p, i32 %v) {
; CHECK-LABEL: store_i32:
; CHECK:       sw $5, 0($4)
; CHECK-NOT:   jal
; CHECK:       .end store_i32
  store atomic i32 %v, ptr %p seq_cst, align 4
  ret void
}

define i8 @load_i8(ptr %p) {
; CHECK-LABEL: load_i8:
; CHECK:       lbu $2, 0($4)
; CHECK-NOT:   jal
; CHECK:       .end load_i8
  %v = load atomic i8, ptr %p acquire, align 1
  ret i8 %v
}

define void @store_i16(ptr %p, i16 %v) {
; CHECK-LABEL: store_i16:
; CHECK:       sh $5, 0($4)
; CHECK-NOT:   jal
; CHECK:       .end store_i16
  store atomic i16 %v, ptr %p release, align 2
  ret void
}

define i32 @xchg_i32(ptr %p, i32 %v) {
; CHECK-LABEL: xchg_i32:
; CHECK:       jal __sync_lock_test_and_set_4
; MIPS2-LABEL: xchg_i32:
; MIPS2:       ll
; MIPS2:       sc
  %r = atomicrmw xchg ptr %p, i32 %v seq_cst
  ret i32 %r
}

define i32 @add_i32(ptr %p, i32 %v) {
; CHECK-LABEL: add_i32:
; CHECK:       jal __sync_fetch_and_add_4
; O0-LABEL:    add_i32:
; O0:          jal __sync_fetch_and_add_4
  %r = atomicrmw add ptr %p, i32 %v seq_cst
  ret i32 %r
}

define i32 @sub_i32(ptr %p, i32 %v) {
; CHECK-LABEL: sub_i32:
; CHECK:       jal __sync_fetch_and_sub_4
  %r = atomicrmw sub ptr %p, i32 %v monotonic
  ret i32 %r
}

define i32 @and_i32(ptr %p, i32 %v) {
; CHECK-LABEL: and_i32:
; CHECK:       jal __sync_fetch_and_and_4
  %r = atomicrmw and ptr %p, i32 %v acquire
  ret i32 %r
}

define i32 @or_i32(ptr %p, i32 %v) {
; CHECK-LABEL: or_i32:
; CHECK:       jal __sync_fetch_and_or_4
  %r = atomicrmw or ptr %p, i32 %v release
  ret i32 %r
}

define i32 @xor_i32(ptr %p, i32 %v) {
; CHECK-LABEL: xor_i32:
; CHECK:       jal __sync_fetch_and_xor_4
  %r = atomicrmw xor ptr %p, i32 %v acq_rel
  ret i32 %r
}

define i32 @nand_i32(ptr %p, i32 %v) {
; CHECK-LABEL: nand_i32:
; CHECK:       jal __sync_fetch_and_nand_4
  %r = atomicrmw nand ptr %p, i32 %v seq_cst
  ret i32 %r
}

define i32 @min_i32(ptr %p, i32 %v) {
; CHECK-LABEL: min_i32:
; CHECK:       jal __sync_fetch_and_min_4
  %r = atomicrmw min ptr %p, i32 %v seq_cst
  ret i32 %r
}

define i32 @max_i32(ptr %p, i32 %v) {
; CHECK-LABEL: max_i32:
; CHECK:       jal __sync_fetch_and_max_4
  %r = atomicrmw max ptr %p, i32 %v seq_cst
  ret i32 %r
}

define i32 @umin_i32(ptr %p, i32 %v) {
; CHECK-LABEL: umin_i32:
; CHECK:       jal __sync_fetch_and_umin_4
  %r = atomicrmw umin ptr %p, i32 %v seq_cst
  ret i32 %r
}

define i32 @umax_i32(ptr %p, i32 %v) {
; CHECK-LABEL: umax_i32:
; CHECK:       jal __sync_fetch_and_umax_4
  %r = atomicrmw umax ptr %p, i32 %v seq_cst
  ret i32 %r
}

define i32 @cmpxchg_i32(ptr %p, i32 %e, i32 %v) {
; CHECK-LABEL: cmpxchg_i32:
; CHECK:       jal __sync_val_compare_and_swap_4
; O0-LABEL:    cmpxchg_i32:
; O0:          jal __sync_val_compare_and_swap_4
; MIPS2-LABEL: cmpxchg_i32:
; MIPS2:       ll
; MIPS2:       sc
  %r = cmpxchg ptr %p, i32 %e, i32 %v seq_cst seq_cst
  %v0 = extractvalue { i32, i1 } %r, 0
  ret i32 %v0
}

define i8 @add_i8(ptr %p, i8 %v) {
; CHECK-LABEL: add_i8:
; CHECK:       jal __sync_fetch_and_add_1
  %r = atomicrmw add ptr %p, i8 %v seq_cst
  ret i8 %r
}

define i8 @umax_i8(ptr %p, i8 %v) {
; CHECK-LABEL: umax_i8:
; CHECK:       jal __sync_fetch_and_umax_1
  %r = atomicrmw umax ptr %p, i8 %v seq_cst
  ret i8 %r
}

define i16 @xchg_i16(ptr %p, i16 %v) {
; CHECK-LABEL: xchg_i16:
; CHECK:       jal __sync_lock_test_and_set_2
  %r = atomicrmw xchg ptr %p, i16 %v seq_cst
  ret i16 %r
}

define i16 @cmpxchg_i16(ptr %p, i16 %e, i16 %v) {
; CHECK-LABEL: cmpxchg_i16:
; CHECK:       jal __sync_val_compare_and_swap_2
  %r = cmpxchg ptr %p, i16 %e, i16 %v seq_cst seq_cst
  %v0 = extractvalue { i16, i1 } %r, 0
  ret i16 %v0
}

define i8 @cmpxchg_i8(ptr %p, i8 %e, i8 %v) {
; CHECK-LABEL: cmpxchg_i8:
; CHECK:       jal __sync_val_compare_and_swap_1
  %r = cmpxchg ptr %p, i8 %e, i8 %v seq_cst seq_cst
  %v0 = extractvalue { i8, i1 } %r, 0
  ret i8 %v0
}

; Operations with no __sync libcall become a compare-and-swap loop around
; __sync_val_compare_and_swap_N.
define float @fadd_f32(ptr %p, float %v) {
; CHECK-LABEL: fadd_f32:
; CHECK:       jal __addsf3
; CHECK:       jal __sync_val_compare_and_swap_4
  %r = atomicrmw fadd ptr %p, float %v seq_cst
  ret float %r
}

define i32 @uinc_wrap_i32(ptr %p, i32 %v) {
; CHECK-LABEL: uinc_wrap_i32:
; CHECK:       jal __sync_val_compare_and_swap_4
; MIPS II used to fail instruction selection here.
; MIPS2-LABEL: uinc_wrap_i32:
; MIPS2:       ll
; MIPS2:       sc
  %r = atomicrmw uinc_wrap ptr %p, i32 %v seq_cst
  ret i32 %r
}

define i32 @udec_wrap_i32(ptr %p, i32 %v) {
; CHECK-LABEL: udec_wrap_i32:
; CHECK:       jal __sync_val_compare_and_swap_4
; MIPS2-LABEL: udec_wrap_i32:
; MIPS2:       ll
; MIPS2:       sc
  %r = atomicrmw udec_wrap ptr %p, i32 %v seq_cst
  ret i32 %r
}

define i32 @usub_cond_i32(ptr %p, i32 %v) {
; CHECK-LABEL: usub_cond_i32:
; CHECK:       jal __sync_val_compare_and_swap_4
; MIPS2-LABEL: usub_cond_i32:
; MIPS2:       ll
; MIPS2:       sc
  %r = atomicrmw usub_cond ptr %p, i32 %v seq_cst
  ret i32 %r
}

define i32 @usub_sat_i32(ptr %p, i32 %v) {
; CHECK-LABEL: usub_sat_i32:
; CHECK:       jal __sync_val_compare_and_swap_4
; MIPS2-LABEL: usub_sat_i32:
; MIPS2:       ll
; MIPS2:       sc
  %r = atomicrmw usub_sat ptr %p, i32 %v seq_cst
  ret i32 %r
}

; 64-bit atomics are wider than a register: __atomic_*_8, as on MIPS II.
define i64 @load_i64(ptr %p) {
; CHECK-LABEL: load_i64:
; CHECK:       jal __atomic_load_8
  %v = load atomic i64, ptr %p seq_cst, align 8
  ret i64 %v
}

define void @store_i64(ptr %p, i64 %v) {
; CHECK-LABEL: store_i64:
; CHECK:       jal __atomic_store_8
  store atomic i64 %v, ptr %p seq_cst, align 8
  ret void
}

define i64 @add_i64(ptr %p, i64 %v) {
; CHECK-LABEL: add_i64:
; CHECK:       jal __atomic_fetch_add_8
  %r = atomicrmw add ptr %p, i64 %v seq_cst
  ret i64 %r
}

define i64 @cmpxchg_i64(ptr %p, i64 %e, i64 %v) {
; CHECK-LABEL: cmpxchg_i64:
; CHECK:       jal __atomic_compare_exchange_8
  %r = cmpxchg ptr %p, i64 %e, i64 %v seq_cst seq_cst
  %v0 = extractvalue { i64, i1 } %r, 0
  ret i64 %v0
}

; The R3000A has no trap instructions; both traps are `break`, as with GCC.
define void @trap() {
; CHECK-LABEL: trap:
; CHECK:       break
  call void @llvm.trap()
  unreachable
}

define void @debugtrap() {
; CHECK-LABEL: debugtrap:
; CHECK:       break
  call void @llvm.debugtrap()
  ret void
}
