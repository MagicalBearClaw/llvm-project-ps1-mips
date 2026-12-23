; The __sync_*_N functions that MIPS I atomics become have unsigned argument
; and result types in C, so o32 passes and returns i8 and i16 zero-extended.
; The results were taken for sign-extended, as the LL/SC loops of later ISAs
; return them, and the arguments were not extended (MIC-141). Every compare
; below then went wrong for values with the top bit set.
;
; RUN: llc < %s -mtriple=mipsel-sony-psx | FileCheck %s
; RUN: llc < %s -mtriple=mipsel-unknown-none-elf -mcpu=mips2 \
; RUN:   -relocation-model=static | FileCheck %s --check-prefix=MIPS2

; The success flag compares the result with the zero-extended %e.
define i1 @cmpxchg_i8(ptr %p, i8 %e, i8 %v) {
; CHECK-LABEL: cmpxchg_i8:
; CHECK:       andi $[[E:[0-9]+]], $5, 255
; CHECK:       jal __sync_val_compare_and_swap_1
; CHECK-NOT:   {{sll|sra}}
; CHECK:       xor $[[X:[0-9]+]], $2, $[[E]]
; CHECK:       sltiu $2, $[[X]], 1
; CHECK:       .end cmpxchg_i8
;
; MIPS2-LABEL: cmpxchg_i8:
; MIPS2:       ll
; MIPS2:       sra
  %r = cmpxchg ptr %p, i8 %e, i8 %v seq_cst seq_cst
  %ok = extractvalue { i8, i1 } %r, 1
  ret i1 %ok
}

; The callee compares the operand: its upper bits must be clear.
define i16 @umin_i16(ptr %p, i32 %a, i32 %b) {
; CHECK-LABEL: umin_i16:
; CHECK:       addu $[[S:[0-9]+]], $5, $6
; CHECK:       andi $5, $[[S]], 65535
; CHECK:       jal __sync_fetch_and_umin_2
; CHECK:       .end umin_i16
  %s = add i32 %a, %b
  %v = trunc i32 %s to i16
  %r = atomicrmw umin ptr %p, i16 %v seq_cst
  ret i16 %r
}

; The result needs no extension to be used as unsigned, and one as signed.
define i32 @add_zext(ptr %p, i8 zeroext %v) {
; CHECK-LABEL: add_zext:
; CHECK:       jal __sync_fetch_and_add_1
; CHECK-NOT:   andi
; CHECK:       .end add_zext
  %r = atomicrmw add ptr %p, i8 %v seq_cst
  %z = zext i8 %r to i32
  ret i32 %z
}

define i32 @add_sext(ptr %p, i8 zeroext %v) {
; CHECK-LABEL: add_sext:
; CHECK:       jal __sync_fetch_and_add_1
; CHECK:       sll $[[R:[0-9]+]], $2, 24
; CHECK:       sra $2, $[[R]], 24
; CHECK:       .end add_sext
  %r = atomicrmw add ptr %p, i8 %v seq_cst
  %s = sext i8 %r to i32
  ret i32 %s
}

; Atomic loads stay single instructions, and may be zero-extending too.
define i32 @load_i16_sext(ptr %p) {
; CHECK-LABEL: load_i16_sext:
; CHECK:       lhu ${{[0-9]+}}, 0($4)
; CHECK:       .end load_i16_sext
  %v = load atomic i16, ptr %p acquire, align 2
  %s = sext i16 %v to i32
  ret i32 %s
}
