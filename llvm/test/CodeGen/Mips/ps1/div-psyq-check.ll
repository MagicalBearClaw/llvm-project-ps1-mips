; -mpsyq-div-check: the Psy-Q (ASPSX) signed divide check. As well as the
; divide-by-zero check (`break 7`), ASPSX traps INT_MIN / -1 with `break 6`:
;
;     div   $zero, $rs, $rt
;     bnez  $rt, 1f
;     nop
;     break 7
; 1:  addiu $at, $zero, -1
;     bne   $rt, $at, 2f
;     lui   $at, 0x8000
;     bne   $rs, $at, 2f
;     nop
;     break 6
; 2:  mflo  $rd
;
; (maspsx `--expand-div`; ASPSX 2.05-2.09 used `tge` instead, which the
; R3000A cannot execute.) The check is opt-in: GCC 16 emits only the zero check
; and the R3000A gives LO=0x80000000, HI=0 for INT_MIN / -1 without trapping
; (div-overflow-and-add.ll). Unsigned divides cannot overflow and are left
; alone. The check runs while the divide is still in progress, so mflo
; waits for the divide just as long either way.
;
; The divide must stay ahead of the check, in the bnez delay slot: if
; MachineSink moved it into the check, the divide would start up to three
; instructions later. On the R3000A the delay slot filler also moves the lui
; into the first bne slot, as ASPSX does.
;
; RUN: llc < %s -mtriple=mipsel-unknown-none-elf -mcpu=mips1 -mattr=+soft-float \
; RUN:   -relocation-model=static -frame-pointer=none -mpsyq-div-check \
; RUN:   -verify-machineinstrs | FileCheck %s --check-prefixes=CHECK,ZERO,MIPS1
; RUN: llc < %s -mtriple=mipsel-sony-psx -relocation-model=static \
; RUN:   -frame-pointer=none -mpsyq-div-check -verify-machineinstrs \
; RUN:   | FileCheck %s --check-prefixes=CHECK,ZERO,PSX
; RUN: llc < %s -mtriple=mipsel-unknown-none-elf -mcpu=mips1 -mattr=+soft-float \
; RUN:   -relocation-model=static -frame-pointer=none -mpsyq-div-check \
; RUN:   -mno-check-zero-division -verify-machineinstrs \
; RUN:   | FileCheck %s --check-prefixes=CHECK,NOZERO,MIPS1
; Without the option nothing changes.
; RUN: llc < %s -mtriple=mipsel-unknown-none-elf -mcpu=mips1 -mattr=+soft-float \
; RUN:   -relocation-model=static -frame-pointer=none \
; RUN:   | FileCheck %s --check-prefix=OFF
; At -O0 the check is still emitted.
; RUN: llc < %s -mtriple=mipsel-sony-psx -relocation-model=static -O0 \
; RUN:   -mpsyq-div-check -verify-machineinstrs | FileCheck %s --check-prefix=O0
; The check uses only MIPS I instructions, so it works on later ISAs too.
; RUN: llc < %s -mtriple=mipsel-unknown-linux-gnu -mcpu=mips32r2 \
; RUN:   -relocation-model=static -frame-pointer=none -mpsyq-div-check \
; RUN:   -verify-machineinstrs | FileCheck %s --check-prefix=MIPS32

define i32 @sdiv(i32 %a, i32 %b) {
; CHECK-LABEL: sdiv:
; ZERO:        bnez $5, [[NZ:\$[A-Za-z0-9_]+]]
; ZERO-NEXT:   div $zero, $4, $5
; ZERO-NEXT:   # %bb.1:
; ZERO-NEXT:   break 7
; ZERO-NEXT:   [[NZ]]:
; ZERO-NEXT:   addiu [[M1:\$[0-9]+]], $zero, -1
; NOZERO-NOT:  break 7
; NOZERO:      div $zero, $4, $5
; NOZERO-NEXT: addiu [[M1:\$[0-9]+]], $zero, -1
; CHECK-NEXT:  bne $5, [[M1]], [[OK:\$[A-Za-z0-9_]+]]
; PSX-NEXT:    lui [[MIN:\$[0-9]+]], 32768
; MIPS1-NEXT:  nop
; CHECK-NEXT:  # %bb.
; MIPS1-NEXT:  lui [[MIN:\$[0-9]+]], 32768
; CHECK-NEXT:  bne $4, [[MIN]], [[OK]]
; CHECK-NEXT:  nop
; CHECK-NEXT:  # %bb.
; CHECK-NEXT:  break 6
; CHECK-NEXT:  [[OK]]:
; CHECK-NEXT:  mflo $2
; OFF-LABEL:   sdiv:
; OFF-NOT:     break 6
; OFF:         mflo $2
; O0-LABEL:    sdiv:
; O0:          div $zero, $4, $5
; O0:          break 7
; O0:          addiu [[M1:\$[0-9]+]], $zero, -1
; O0-NEXT:     bne {{\$[0-9]+}}, [[M1]],
; O0:          lui [[MIN:\$[0-9]+]], 32768
; O0-NEXT:     bne {{\$[0-9]+}}, [[MIN]],
; O0:          break 6
; O0:          mflo $2
; MIPS32-LABEL: sdiv:
; MIPS32:      div $zero, $4, $5
; MIPS32-NEXT: teq $5, $zero, 7
; MIPS32-NEXT: addiu [[M1:\$[0-9]+]], $zero, -1
; MIPS32-NEXT: bne $5, [[M1]], [[OK:\$[A-Za-z0-9_]+]]
; MIPS32:      lui [[MIN:\$[0-9]+]], 32768
; MIPS32-NEXT: bne $4, [[MIN]], [[OK]]
; MIPS32:      break 6
; MIPS32-NEXT: [[OK]]:
; MIPS32:      mflo $2
  %r = sdiv i32 %a, %b
  ret i32 %r
}

define i32 @srem(i32 %a, i32 %b) {
; CHECK-LABEL: srem:
; CHECK:       div $zero, $4, $5
; CHECK:       addiu [[M1:\$[0-9]+]], $zero, -1
; CHECK-NEXT:  bne $5, [[M1]], [[OK:\$[A-Za-z0-9_]+]]
; PSX-NEXT:    lui [[MIN:\$[0-9]+]], 32768
; MIPS1-NEXT:  nop
; CHECK-NEXT:  # %bb.
; MIPS1-NEXT:  lui [[MIN:\$[0-9]+]], 32768
; CHECK-NEXT:  bne $4, [[MIN]], [[OK]]
; CHECK-NEXT:  nop
; CHECK-NEXT:  # %bb.
; CHECK-NEXT:  break 6
; CHECK-NEXT:  [[OK]]:
; CHECK-NEXT:  mfhi $2
; OFF-LABEL:   srem:
; OFF-NOT:     break 6
; OFF:         mfhi $2
  %r = srem i32 %a, %b
  ret i32 %r
}

; Unsigned divides cannot overflow.
define i32 @udiv(i32 %a, i32 %b) {
; CHECK-LABEL: udiv:
; CHECK-NOT:   break 6
; CHECK:       mflo $2
  %r = udiv i32 %a, %b
  ret i32 %r
}

define i32 @urem(i32 %a, i32 %b) {
; CHECK-LABEL: urem:
; CHECK-NOT:   break 6
; CHECK:       mfhi $2
  %r = urem i32 %a, %b
  ret i32 %r
}

; 64-bit divides are libcalls on MIPS I and get no check.
define i64 @sdiv64(i64 %a, i64 %b) {
; CHECK-LABEL: sdiv64:
; CHECK-NOT:   break 6
; CHECK:       jal __divdi3
  %r = sdiv i64 %a, %b
  ret i64 %r
}
