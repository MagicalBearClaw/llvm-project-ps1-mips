; An empty inline asm block between a hazard's source and its consumer. The
; asm emits no instructions, so on the R3000A the two still sit next to each
; other and still need their nops: two after mflo before a mult, one after a
; load before its use. Codegen does not pad on the asm's account (MIC-21), and
; the object streamer pads the pair as if the asm were not there.
;
; RUN: llc < %s -mtriple=mipsel-sony-psx -filetype=obj \
; RUN:   | llvm-objdump -d -z --no-show-raw-insn - | FileCheck %s

define i32 @mflo_empty_asm_mult(i32 %b) {
; CHECK-LABEL: <mflo_empty_asm_mult>:
; CHECK:       mflo $[[R:[0-9]+]]
; CHECK-NEXT:  nop
; CHECK-NEXT:  nop
; CHECK-NEXT:  mult $[[R]], $4
  %lo = call i32 asm sideeffect "mflo $0", "=r"()
  call void asm sideeffect "", ""()
  %m = mul i32 %lo, %b
  ret i32 %m
}

define i32 @load_empty_asm_use(ptr %p, i32 %b) {
; CHECK-LABEL: <load_empty_asm_use>:
; CHECK:       lw $[[V:[0-9]+]], 0x0($4)
; CHECK-NEXT:  nop
; CHECK-NEXT:  addu ${{[0-9]+}}, $[[V]], $5
  %v = load volatile i32, ptr %p
  call void asm sideeffect "", ""()
  %s = add i32 %v, %b
  ret i32 %s
}
