; On the R3000A the post-RA scheduler asks alias analysis whether a load can
; move above a store (MIC-48). The store through a variable index into
; offsets[] cannot touch rate, so the load of rate fills the load-delay slot
; of the load before it instead of waiting behind the store for a NOP.
; RUN: llc -mtriple=mipsel-sony-psx -O2 < %s | FileCheck %s
; RUN: llc -mtriple=mipsel-sony-psx -O1 < %s | FileCheck %s
; Other MIPS CPUs keep the default (no AA in the scheduler).
; RUN: llc -mtriple=mipsel-unknown-elf -mcpu=mips32 -O2 < %s \
; RUN:   | FileCheck %s --check-prefix=MIPS32

%struct.config = type { i32, i32, i32, i16, i16, i8, i8, i8, i8, [4 x i32] }
@config = global %struct.config zeroinitializer

define i32 @tail(i32 %k, i32 %acc) {
; CHECK-LABEL: tail:
; CHECK:     lhu ${{[0-9]+}}, 14(
; CHECK-NOT: nop
; CHECK:     sw ${{[0-9]+}}, 20(
; CHECK-NOT: nop
; CHECK:     $func_end0:
;
; MIPS32-LABEL: tail:
; MIPS32:     sw ${{[0-9]+}}, 20(
; MIPS32:     lhu ${{[0-9]+}}, 14(
  %idx = and i32 %k, 3
  %p = getelementptr inbounds %struct.config, ptr @config, i32 0, i32 9, i32 %idx
  %o = load i32, ptr %p
  %n = add i32 %o, %acc
  store i32 %n, ptr %p
  %rate = load i16, ptr getelementptr inbounds (%struct.config, ptr @config, i32 0, i32 4)
  %r32 = zext i16 %rate to i32
  %x = xor i32 %n, %r32
  ret i32 %x
}
