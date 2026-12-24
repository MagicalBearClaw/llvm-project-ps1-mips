; Inline asm "r", "d" and "y" operands are never allocated $at, as with GCC:
; $at is the assembler's scratch register, and a macro in the asm text that
; expands through it would overwrite the operand (MIC-132). An explicit {$1}
; constraint still gets $at.
;
; RUN: llc < %s -mtriple=mipsel-sony-psx -filetype=obj \
; RUN:   | llvm-objdump -d --no-show-raw-insn - | FileCheck %s
; RUN: llc < %s -mtriple=mipsel-unknown-linux-gnu -mcpu=mips32r2 \
; RUN:   -relocation-model=static -filetype=obj \
; RUN:   | llvm-objdump -d --no-show-raw-insn - | FileCheck %s
; RUN: llc < %s -mtriple=mips64el-unknown-linux-gnuabi64 -mcpu=mips64r2 \
; RUN:   -filetype=obj | llvm-objdump -d --no-show-raw-insn - \
; RUN:   | FileCheck %s --check-prefix=N64
; RUN: llc < %s -mtriple=mipsel-sony-psx -filetype=obj -o /dev/null 2>&1 \
; RUN:   | FileCheck %s --check-prefix=ASM --allow-empty

; The assembler warns when asm text uses $at without .set noat.
; ASM-NOT: warning

@sym = external global i32

; The output of a single asm statement.
; CHECK-LABEL: <read_sr>:
; CHECK-NOT:     $1
; CHECK:         mfc0 ${{([2-9]|[12][0-9]|3[01])}}, $12
define i32 @read_sr() {
  %v = call i32 asm sideeffect "mfc0 $0, $$12", "=r"()
  ret i32 %v
}

; A store to a symbol expands through $at; the stored value stays intact.
; CHECK-LABEL: <store_sym>:
; CHECK:         lui $1, 0x0
; CHECK-NEXT:    sw ${{([2-9]|[12][0-9]|3[01])}}, 0x0($1)
define void @store_sym(i32 %x) {
  %v = add i32 %x, 1
  call void asm sideeffect "sw $0, sym", "r"(i32 %v)
  ret void
}

; "d" and "y" are "r".
; CHECK-LABEL: <constraints_d_y>:
; CHECK:         addu ${{([2-9]|[12][0-9]|3[01])}}, ${{([2-9]|[12][0-9]|3[01])}}, ${{([2-9]|[12][0-9]|3[01])}}
define i32 @constraints_d_y(i32 %x) {
  %a = add i32 %x, 1
  %b = call i32 asm sideeffect "addu $0, $1, $1", "=d,y"(i32 %a)
  ret i32 %b
}

; 64-bit operands on a 32-bit GPR target are register pairs.
; CHECK-LABEL: <pair>:
; CHECK:         move ${{([2-9]|[12][0-9]|3[01])}}, ${{([2-9]|[12][0-9]|3[01])}}
define i64 @pair(i64 %x) {
  %a = add i64 %x, 1
  %b = call i64 asm sideeffect "move $0, $1", "=r,r"(i64 %a)
  ret i64 %b
}

; An explicit $1 is still honoured.
; CHECK-LABEL: <explicit_at>:
; CHECK:         move ${{[0-9]+}}, $1
define i32 @explicit_at(i32 %x) {
  %a = add i32 %x, 1
  %b = call i32 asm sideeffect ".set noat; move $0, $1; .set at", "=r,{$1}"(i32 %a)
  ret i32 %b
}

; N64-LABEL: <read_sr>:
; N64-NOT:     $1
; N64:         mfc0 ${{([2-9]|[12][0-9]|3[01])}}, $12