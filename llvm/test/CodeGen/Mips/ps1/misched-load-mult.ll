; A load that feeds a multiply leaves a load delay in front of it. Working
; bottom up, the pre-RA scheduler fills the multiply's modeled 14-cycle
; latency with every independent instruction (here the lui of @counter) and
; has none left for the delay, so a nop goes there. The multiply's real
; latency depends on rs (6 cycles for a small one, like this table entry), so
; the instructions after it are free only up to that latency, while the nop
; always costs a cycle. One independent instruction belongs in the delay
; (MIC-50, micro/section-gc).
;
; RUN: llc < %s -mtriple=mipsel-sony-psx -O2 \
; RUN:   | FileCheck %s --check-prefixes=CHECK,FILL
; RUN: llc < %s -mtriple=mipsel-sony-psx -O2 -enable-misched=false \
; RUN:   | FileCheck %s

@table = global [16 x i32] zeroinitializer
@counter = global i32 0

define i32 @load_then_mult(i32 %x) {
; CHECK-LABEL: load_then_mult:
; CHECK:       lw [[V:\$[0-9]+]], 0(
; CHECK-NEXT:  lui ${{[0-9]+}}, %hi(counter)
; CHECK-NEXT:  mult [[V]], $4
  %i = and i32 %x, 15
  %p = getelementptr [16 x i32], ptr @table, i32 0, i32 %i
  %v = load i32, ptr %p
  %m = mul i32 %v, %x
  %c = load i32, ptr @counter
  %c1 = add i32 %c, 1
  store i32 %c1, ptr @counter
  %r = add i32 %m, %c1
  ret i32 %r
}

; The same at -Os (optsize).
define i32 @load_then_mult_os(i32 %x) optsize {
; CHECK-LABEL: load_then_mult_os:
; CHECK:       lw [[V:\$[0-9]+]], 0(
; CHECK-NEXT:  lui ${{[0-9]+}}, %hi(counter)
; CHECK-NEXT:  mult [[V]], $4
  %i = and i32 %x, 15
  %p = getelementptr [16 x i32], ptr @table, i32 0, i32 %i
  %v = load i32, ptr %p
  %m = mul i32 %v, %x
  %c = load i32, ptr @counter
  %c1 = add i32 %c, 1
  store i32 %c1, ptr @counter
  %r = add i32 %m, %c1
  ret i32 %r
}

; The other operand of the multiply is computed from the loaded value, so it
; cannot fill the delay; an independent instruction must be chosen instead.
define i32 @operand_from_load(ptr %p) {
; FILL-LABEL: operand_from_load:
; FILL:       lw [[V:\$[0-9]+]], 0($4)
; FILL-NEXT:  lui ${{[0-9]+}}, %hi(counter)
; FILL-NEXT:  addiu [[W:\$[0-9]+]], [[V]], 3
; FILL-NEXT:  mult [[V]], [[W]]
  %v = load i32, ptr %p
  %v1 = add i32 %v, 3
  %m = mul i32 %v, %v1
  %c = load i32, ptr @counter
  %c1 = add i32 %c, 1
  store i32 %c1, ptr @counter
  %r = add i32 %m, %c1
  ret i32 %r
}
