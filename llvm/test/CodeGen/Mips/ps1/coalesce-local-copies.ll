; The R3000A runs the machine scheduler (MIC-50), which in LLVM would also make
; the register coalescer join copies across blocks. On MIPS I that leaves more
; copies, not fewer: this is compiler-rt's __truncsfhf2, whose five-way join
; block took four moves without it and eight with it (and __udivmoddi4 grew
; from 400 to 416 instructions). Mips keeps the coalescer's old behaviour.
;
; RUN: llc < %s -mtriple=mipsel-sony-psx -O2 | FileCheck %s
; RUN: llc < %s -mtriple=mipsel-sony-psx -O3 | FileCheck %s

; CHECK-LABEL: trunc_f32_f16:
; CHECK-COUNT-4: move
; CHECK-NOT:     move
; CHECK:         .end trunc_f32_f16

define zeroext i16 @trunc_f32_f16(float %a) {
entry:
  %0 = bitcast float %a to i32
  %shr.i.i = lshr i32 %0, 31
  %and.i.i = lshr i32 %0, 23
  %shr.i139.i = and i32 %and.i.i, 255
  %and.i140.i = and i32 %0, 8388607
  %conv.i = trunc nuw nsw i32 %shr.i.i to i16
  %1 = add nsw i32 %shr.i139.i, -113
  %or.cond.i = icmp ult i32 %1, 30
  br i1 %or.cond.i, label %if.then.i, label %if.else31.i

if.then.i:                                        ; preds = %entry
  %2 = trunc nuw nsw i32 %shr.i139.i to i16
  %shr.i = lshr i32 %and.i140.i, 13
  %conv8.i = trunc nuw nsw i32 %shr.i to i16
  %and.i = and i32 %0, 8191
  %cmp9.i = icmp samesign ugt i32 %and.i, 4096
  br i1 %cmp9.i, label %if.then11.i, label %if.else.i

if.then11.i:                                      ; preds = %if.then.i
  %inc.i = add nuw nsw i16 %conv8.i, 1
  br label %if.end20.i

if.else.i:                                        ; preds = %if.then.i
  %cmp12.i = icmp eq i32 %and.i, 4096
  br i1 %cmp12.i, label %if.then14.i, label %if.end20.i

if.then14.i:                                      ; preds = %if.else.i
  %and16.i = and i32 %shr.i, 1
  %add18.i = add nuw nsw i32 %and16.i, %shr.i
  %conv19.i = trunc nuw nsw i32 %add18.i to i16
  br label %if.end20.i

if.end20.i:                                       ; preds = %if.then14.i, %if.else.i, %if.then11.i
  %dstSigFrac.0.i = phi i16 [ %inc.i, %if.then11.i ], [ %conv19.i, %if.then14.i ], [ %conv8.i, %if.else.i ]
  %cmp22.i = icmp samesign ugt i16 %dstSigFrac.0.i, 1023
  %dstSigFrac.1.i = select i1 %cmp22.i, i16 0, i16 %dstSigFrac.0.i
  %dstExp.0.v.i = select i1 %cmp22.i, i16 -111, i16 -112
  %dstExp.0.i = add nsw i16 %dstExp.0.v.i, %2
  br label %__truncXfYf2__.exit

if.else31.i:                                      ; preds = %entry
  %cmp32.i = icmp eq i32 %shr.i139.i, 255
  %tobool.i = icmp ne i32 %and.i140.i, 0
  %or.cond99.i = and i1 %tobool.i, %cmp32.i
  br i1 %or.cond99.i, label %if.then35.i, label %if.else42.i

if.then35.i:                                      ; preds = %if.else31.i
  %shr36.i = lshr i32 %0, 13
  %3 = trunc i32 %shr36.i to i16
  %conv38.i = and i16 %3, 511
  %tobool39.not.i = icmp eq i16 %conv38.i, 0
  %spec.select.i = select i1 %tobool39.not.i, i16 511, i16 %conv38.i
  %spec.select134.i = select i1 %tobool39.not.i, i16 0, i16 %conv.i
  br label %__truncXfYf2__.exit

if.else42.i:                                      ; preds = %if.else31.i
  %cmp43.i = icmp samesign ugt i32 %shr.i139.i, 142
  br i1 %cmp43.i, label %__truncXfYf2__.exit, label %if.else46.i

if.else46.i:                                      ; preds = %if.else42.i
  %tobool48.not.i = icmp eq i32 %shr.i139.i, 0
  %spec.select136.i = select i1 %tobool48.not.i, i32 112, i32 113
  %shift.0.i = sub nsw i32 %spec.select136.i, %shr.i139.i
  %cmp52.i = icmp sgt i32 %shift.0.i, 23
  br i1 %cmp52.i, label %__truncXfYf2__.exit, label %if.else55.i

if.else55.i:                                      ; preds = %if.else46.i
  %or.i = or disjoint i32 %and.i140.i, 8388608
  %spec.select135.i = select i1 %tobool48.not.i, i32 %and.i140.i, i32 %or.i
  %tobool56.not.i = icmp ne i32 %spec.select136.i, %shr.i139.i
  %sub57.i = sub nsw i32 32, %shift.0.i
  %shl.i = shl i32 %spec.select135.i, %sub57.i
  %cmp58.i = icmp ne i32 %shl.i, 0
  %narrow.i = select i1 %tobool56.not.i, i1 %cmp58.i, i1 false
  %conv61.i = zext i1 %narrow.i to i32
  %shr60.i = lshr i32 %spec.select135.i, %shift.0.i
  %shr63.i = lshr i32 %shr60.i, 13
  %conv64.i = trunc nuw nsw i32 %shr63.i to i16
  %shr60.masked.i = and i32 %shr60.i, 8191
  %and66.i = or i32 %shr60.masked.i, %conv61.i
  %cmp67.i = icmp samesign ugt i32 %and66.i, 4096
  br i1 %cmp67.i, label %if.then69.i, label %if.else71.i

if.then69.i:                                      ; preds = %if.else55.i
  %inc70.i = add nuw nsw i16 %conv64.i, 1
  br label %if.end81.i

if.else71.i:                                      ; preds = %if.else55.i
  %cmp72.i = icmp eq i32 %and66.i, 4096
  br i1 %cmp72.i, label %if.then74.i, label %if.end81.i

if.then74.i:                                      ; preds = %if.else71.i
  %and76.i = and i32 %shr63.i, 1
  %add78.i = add nuw nsw i32 %and76.i, %shr63.i
  %conv79.i = trunc nuw nsw i32 %add78.i to i16
  br label %if.end81.i

if.end81.i:                                       ; preds = %if.then74.i, %if.else71.i, %if.then69.i
  %dstSigFrac.2.i = phi i16 [ %inc70.i, %if.then69.i ], [ %conv79.i, %if.then74.i ], [ %conv64.i, %if.else71.i ]
  %cmp83.i = icmp samesign ugt i16 %dstSigFrac.2.i, 1023
  %4 = xor i16 %dstSigFrac.2.i, 1024
  %spec.select137.i = select i1 %cmp83.i, i16 %4, i16 %dstSigFrac.2.i
  %spec.select138.i = zext i1 %cmp83.i to i16
  br label %__truncXfYf2__.exit

__truncXfYf2__.exit:                              ; preds = %if.end20.i, %if.then35.i, %if.else42.i, %if.else46.i, %if.end81.i
  %dstSigFrac.5.i = phi i16 [ %dstSigFrac.1.i, %if.end20.i ], [ 0, %if.else46.i ], [ 0, %if.else42.i ], [ %spec.select.i, %if.then35.i ], [ %spec.select137.i, %if.end81.i ]
  %dstExp.3.i = phi i16 [ %dstExp.0.i, %if.end20.i ], [ 0, %if.else46.i ], [ 31, %if.else42.i ], [ 31, %if.then35.i ], [ %spec.select138.i, %if.end81.i ]
  %dstSign.0.i = phi i16 [ %conv.i, %if.end20.i ], [ %conv.i, %if.else46.i ], [ %conv.i, %if.else42.i ], [ %spec.select134.i, %if.then35.i ], [ %conv.i, %if.end81.i ]
  %5 = shl nuw i16 %dstSign.0.i, 15
  %6 = shl nuw nsw i16 %dstExp.3.i, 10
  %or6.i.i = or disjoint i16 %5, %6
  %or47.i.i = or i16 %or6.i.i, %dstSigFrac.5.i
  ret i16 %or47.i.i
}
