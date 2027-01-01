; The pre-RA machine scheduler runs on the R3000A (MIC-50). It orders code
; before registers are chosen, with the MIC-47 latencies: here the load of
; q[2] goes up behind the first two loads, so the subu no longer waits on it.
; After register allocation the post-RA scheduler cannot make that move,
; because the allocator has reused $2, and a nop filled the load delay.
; Other CPUs keep the LLVM default (no pre-RA scheduler).
;
; RUN: llc < %s -mtriple=mipsel-sony-psx -O2 | FileCheck %s
; RUN: llc < %s -mtriple=mipsel-sony-psx -mcpu=r3000a -O2 | FileCheck %s
; RUN: llc < %s -mtriple=mipsel -mcpu=mips32 -O2 | FileCheck %s --check-prefix=MIPS32

define i32 @sum3(ptr %p, ptr %q) {
; CHECK-LABEL: sum3:
; CHECK:       lw $1, 0($4)
; CHECK-NEXT:  lw $2, 4($4)
; CHECK-NEXT:  addiu $1, $1, 1
; CHECK-NEXT:  lw $3, 8($5)
; CHECK-NEXT:  xor $1, $2, $1
; CHECK-NEXT:  subu $2, $3, $1
; CHECK-NEXT:  jr $ra
; CHECK-NEXT:  sw $2, 0($5)
; MIPS32-LABEL: sum3:
; MIPS32:       lw $1, 4($4)
; MIPS32-NEXT:  lw $2, 0($4)
; MIPS32-NEXT:  addiu $2, $2, 1
; MIPS32-NEXT:  xor $1, $1, $2
; MIPS32-NEXT:  lw $2, 8($5)
; MIPS32-NEXT:  subu $2, $2, $1
  %a = load i32, ptr %p
  %a1 = add i32 %a, 1
  %pq = getelementptr i32, ptr %p, i32 1
  %b = load i32, ptr %pq
  %b1 = xor i32 %b, %a1
  %qq = getelementptr i32, ptr %q, i32 2
  %c = load i32, ptr %qq
  %c1 = sub i32 %c, %b1
  store i32 %c1, ptr %q
  ret i32 %c1
}

; The same at -Os (optsize).
define i32 @sum3_os(ptr %p, ptr %q) optsize {
; CHECK-LABEL: sum3_os:
; CHECK:       lw $1, 0($4)
; CHECK-NEXT:  lw $2, 4($4)
; CHECK-NEXT:  addiu $1, $1, 1
; CHECK-NEXT:  lw $3, 8($5)
; CHECK-NEXT:  xor $1, $2, $1
; CHECK-NEXT:  subu $2, $3, $1
; CHECK-NEXT:  jr $ra
; CHECK-NEXT:  sw $2, 0($5)
  %a = load i32, ptr %p
  %a1 = add i32 %a, 1
  %pq = getelementptr i32, ptr %p, i32 1
  %b = load i32, ptr %pq
  %b1 = xor i32 %b, %a1
  %qq = getelementptr i32, ptr %q, i32 2
  %c = load i32, ptr %qq
  %c1 = sub i32 %c, %b1
  store i32 %c1, ptr %q
  ret i32 %c1
}
