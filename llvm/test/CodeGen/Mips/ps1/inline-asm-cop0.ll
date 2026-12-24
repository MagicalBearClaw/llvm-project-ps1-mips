; Codegen writes no COP0 register on MIPS I (the "interrupt" attribute needs
; MIPS32r2), so COP0 writes come from inline asm, which the integrated
; assembler pads (MIC-18). Enabling COP2 through SR takes two instructions
; before any COP2 instruction (cop0-hazards.s), also across asm statements.
; rfe assembles, and gas pads nothing before it.
;
; RUN: llc < %s -mtriple=mipsel-sony-psx -filetype=obj \
; RUN:   | llvm-objdump -d -z --no-show-raw-insn --mcpu=mips1 - | FileCheck %s

; CHECK-LABEL: <enable_gte>:
; CHECK:         mtc0 $4, $12
; CHECK-NEXT:    nop
; CHECK-NEXT:    nop
; CHECK-NEXT:    cop2 0x180001
define void @enable_gte(i32 %sr) {
  call void asm sideeffect "mtc0 $0, $$12", "r"(i32 %sr)
  call void asm sideeffect "cop2 0x0180001", ""()
  ret void
}

; CHECK-LABEL: <enable_then_load>:
; CHECK:         mtc0 $4, $12
; CHECK-NEXT:    nop
; CHECK-NEXT:    nop
; CHECK-NEXT:    lwc2 $0, 0x0($5)
define void @enable_then_load(i32 %sr, ptr %p) {
  call void asm sideeffect "mtc0 $0, $$12", "r"(i32 %sr)
  call void asm sideeffect "lwc2 $$0, 0($0)", "r"(ptr %p)
  ret void
}

; CHECK-LABEL: <restore>:
; CHECK:         mtc0 $4, $12
; CHECK-NEXT:    rfe
define void @restore(i32 %sr) {
  call void asm sideeffect "mtc0 $0, $$12; rfe", "r"(i32 %sr)
  ret void
}
