; GTE commands by name in inline asm (MIC-43), as C and Zig write them: the
; integrated assembler encodes them as the SDK's cop2 words.
;
; RUN: llc < %s -mtriple=mipsel-sony-psx -filetype=obj \
; RUN:   | llvm-objdump -d -z --mcpu=r3000a - | FileCheck %s

; CHECK-LABEL: <commands>:
; CHECK:         01 00 18 4a {{.*}}rtps
; CHECK:         12 60 48 4a {{.*}}mvmva 1, 0, 0, 3, 0
; CHECK:         29 00 68 4a {{.*}}dpcl
define void @commands() {
  call void asm sideeffect "rtps", ""()
  call void asm sideeffect "mvmva 1, 0, 0, 3, 0", ""()
  call void asm sideeffect "dcpl", ""()
  ret void
}

; The fields can come from "i" operands, as in psyqo's mvmva<> template.
; CHECK-LABEL: <fields>:
; CHECK:         12 e0 49 4a {{.*}}mvmva 1, 0, 3, 3, 0
define void @fields() {
  call void asm sideeffect "mvmva $0, $1, $2, $3, $4", "i,i,i,i,i"(i32 1, i32 0, i32 3, i32 3, i32 0)
  ret void
}
