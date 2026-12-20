; psyqo's GTE inline asm (gte-registers.hh, gte-kernels.hh) assembles with the
; integrated assembler (MIC-42): ctc2 and cfc2 with the register number as an
; "i" operand, and commands as `cop2 imm25`.
;
; RUN: llc < %s -mtriple=mipsel-sony-psx -filetype=obj \
; RUN:   | llvm-objdump -d --no-show-raw-insn - | FileCheck %s

; CHECK-LABEL: <write_control>:
; CHECK:         ctc2 $4, $26
; CHECK:         ctc2 $zero, $27
define void @write_control(i32 %v) {
  call void asm sideeffect "ctc2 $0, $$$1", "r,i"(i32 %v, i32 26)
  call void asm sideeffect "ctc2 $$0, $$$0", "i"(i32 27)
  ret void
}

; CHECK-LABEL: <read_control>:
; CHECK:         cfc2 $2, $31
; CHECK-NEXT:    nop
define i32 @read_control() {
  %v = call i32 asm sideeffect "cfc2 $0, $$$1; nop", "=r,i"(i32 31)
  ret i32 %v
}

; CHECK-LABEL: <rtps>:
; CHECK:         cop2 0x180001
define void @rtps() {
  call void asm sideeffect "cop2 0x0180001", ""()
  ret void
}
