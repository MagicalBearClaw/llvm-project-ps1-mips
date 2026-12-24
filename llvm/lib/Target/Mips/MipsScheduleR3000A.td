//=- MipsScheduleR3000A.td - R3000A Scheduling Definitions -*- tablegen -*-=//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// The PlayStation CPU: an R3000A with a five-stage, single-issue, in-order
// pipeline, a multiply/divide unit that runs beside it, and the GTE as
// coprocessor 2 (MIC-47). The figures come from psx-spx, "CPU Specifications"
// and "Geometry Transformation Engine (GTE)".
//
// It models what the pipeline does when code runs from the I-cache: one
// instruction a cycle. Stalls on main RAM (no data cache), a full write queue
// or an I-cache miss halt the whole CPU whatever the order of the code, so
// they are left out.
//
// A result that is ready N cycles after its instruction issues has latency
// N + 1: "one can insert up to six (cached) ALU opcodes" between a fast multu
// and mflo "without additional slowdown". The interlocks are:
//
//  * mfhi and mflo wait for the multiply or divide (6, 9 or 13 cycles by the
//    size of rs; 36 for a divide);
//  * mfc2, cfc2, swc2 and a GTE command wait for the running GTE command.
//    mtc2, ctc2 and lwc2 don't.
//
// A load, mfc0, mfc2 or cfc2 has no interlock: its result is one instruction
// late, which the hazard passes guarantee. Latency 2 makes the scheduler look
// for an instruction to put between it and its use.
//
//===----------------------------------------------------------------------===//

def MipsR3000AModel : SchedMachineModel {
  int IssueWidth = 1;
  int MicroOpBufferSize = 0; // In order.
  int LoadLatency = 2;
  // No branch prediction: every branch has a delay slot and no penalty.
  int MispredictPenalty = 0;
  int HighLatency = 37;

  let CompleteModel = 1;
  let PostRAScheduler = 1;

  // MIPS I without an FPU.
  list<Predicate> UnsupportedFeatures = [HasMips2, HasMips3, HasMips32,
                                         HasMips32r2, HasMips32r5, HasMips32r6,
                                         HasMips64, HasMips64r2, HasMips64r5,
                                         HasMips64r6, IsGP64bit, IsPTR64bit,
                                         InMicroMips, InMips16Mode,
                                         HasCnMips, HasCnMipsP, HasDSP,
                                         HasDSPR2, HasDSPR3, HasMips3D, HasMT,
                                         HasMSA, HasEVA, HasCRC, HasVirt,
                                         HasGINV, IsNotSoftFloat, IsFP64bit,
                                         NotFP64bit, IsSingleFloat,
                                         IsNotSingleFloat];
}

// Whether `cop2 Imm` runs for Cycles cycles.
class R3000AGTECyclesAre<int Cycles> : CheckImmOperand<0, Cycles> {
  let FunctionMapper = "MipsGTE::commandCycles";
}

let SchedModel = MipsR3000AModel in {

// The pipeline issues every instruction, the multiply/divide unit and the
// GTE run beside it.
def R3000APipe : ProcResource<1> { let BufferSize = 0; }
def R3000AGTE : ProcResource<1> { let BufferSize = 0; }

def R3000AWriteALU : SchedWriteRes<[R3000APipe]>;
// A load's result is a cycle late, but the pipeline doesn't wait for it: the
// next instruction runs and writes its own result. llvm-mca must not hold it
// back for in-order completion.
def R3000AWriteLoad : SchedWriteRes<[R3000APipe]> {
  let Latency = 2;
  let RetireOOO = 1;
}

// ALU
// ===

// add, addi, addiu, addu, and, andi, lui, nor, or, ori, sll, sllv, slt, slti,
// sltiu, sltu, sra, srav, srl, srlv, sub, subu, xor, xori
def : InstRW<[R3000AWriteALU], (instrs ADD, ADDi, ADDiu, ADDu, AND, ANDi,
                                LEA_ADDiu, LUi, NOP, NOR, OR, ORi, SLL, SLLV,
                                SLT, SLTi, SLTiu, SLTu, SRA, SRAV, SRL, SRLV,
                                SSNOP, SUB, SUBu, XOR, XORi)>;

def : InstRW<[R3000AWriteALU], (instrs COPY)>;

// Multiply and divide
// ===================

// The model can't know the size of rs, so it takes the slowest multiply: an
// instruction scheduled into its shadow is free, a stall is not. The unit
// runs beside the pipeline, so the instructions after a multiply or divide
// complete before it does.
def R3000AWriteMul : SchedWriteRes<[R3000APipe]> {
  let Latency = 14;
  let RetireOOO = 1;
}
def R3000AWriteDiv : SchedWriteRes<[R3000APipe]> {
  let Latency = 37;
  let RetireOOO = 1;
}

// mult, multu
def : InstRW<[R3000AWriteMul], (instrs MULT, MULTu, PseudoMULT, PseudoMULTu)>;

// div, divu
def : InstRW<[R3000AWriteDiv], (instrs SDIV, UDIV, PseudoSDIV, PseudoUDIV)>;

// mfhi, mflo, mthi, mtlo
def : InstRW<[R3000AWriteALU], (instrs MFHI, MFLO, PseudoMFHI, PseudoMFLO,
                                MTHI, MTLO, PseudoMTLOHI)>;

// Branches and jumps
// ==================

// b, bal, beq, bgez, bgezal, bgtz, blez, bltz, bltzal, bne, j, jal, jalr, jr
def : InstRW<[R3000AWriteALU], (instrs B, BAL, BAL_BR, BEQ, BNE, BGTZ, BGEZ,
                                BLEZ, BLTZ, BGEZAL, BLTZAL, J, JAL, JALR, JR,
                                JALRPseudo, JALRHBPseudo, TAILCALL, TAILCALLREG,
                                PseudoIndirectBranch, PseudoIndirectHazardBranch,
                                PseudoReturn, RetRA)>;

// break, syscall
def : InstRW<[R3000AWriteALU], (instrs BREAK, SYSCALL)>;

// Loads and stores
// ================

// lb, lbu, lh, lhu, lw, lwl, lwr
def : InstRW<[R3000AWriteLoad], (instrs LB, LBu, LH, LHu, LW, LWL, LWR)>;

// sb, sh, sw, swl, swr
def : InstRW<[R3000AWriteALU], (instrs SB, SH, SW, SWL, SWR)>;

// COP0
// ====

// mfc0 has a load delay.
def : InstRW<[R3000AWriteLoad], (instrs MFC0)>;
def : InstRW<[R3000AWriteALU], (instrs MTC0, RFE)>;

// GTE (COP2)
// ==========

// Writes don't wait for a running command.
// lwc2, mtc2, ctc2
def : InstRW<[R3000AWriteALU], (instrs LWC2, MTC2, CTC2)>;

// Reads wait for a running command, and mfc2 and cfc2 have a load delay.
def R3000AWriteGTERead : SchedWriteRes<[R3000APipe, R3000AGTE]> {
  let Latency = 2;
  let RetireOOO = 1;
}
def R3000AWriteGTEStore : SchedWriteRes<[R3000APipe, R3000AGTE]>;
// mfc2, cfc2
def : InstRW<[R3000AWriteGTERead], (instrs MFC2, CFC2)>;
// swc2
def : InstRW<[R3000AWriteGTEStore], (instrs SWC2)>;

// A command waits for the one before, then holds the GTE for its cycles
// (MipsGTE::commandCycles), plus one like a multiply.
class R3000AWriteGTECommand<int Cycles> :
  SchedWriteRes<[R3000APipe, R3000AGTE]> {
  let ReleaseAtCycles = [1, !add(Cycles, 1)];
}

class R3000AGTECycles<int Cycles> :
  MCSchedPredicate<R3000AGTECyclesAre<Cycles>>;

defvar R3000AGTECommandCycles = [5, 6, 8, 11, 13, 14, 15, 17, 19, 23, 30, 39,
                                 44];

def R3000AWriteGTECommandVar : SchedWriteVariant<
  !foreach(C, R3000AGTECommandCycles,
           SchedVar<R3000AGTECycles<C>, [R3000AWriteGTECommand<C>]>)
  # [SchedVar<NoSchedPred, [R3000AWriteGTEStore]>]>;

// cop2
def : InstRW<[R3000AWriteGTECommandVar], (instrs COP2_CO)>;

// Not on the R3000A
// =================

// These have no ISA predicate that rules them out, so a complete model must
// still describe them. The R3000A has no movn, movz, ll, sc, cache, pref,
// eret, TLB-probe-free ehb or wait; atomics are libcalls (MIC-23) and trap is
// lowered to break.
def : InstRW<[R3000AWriteALU], (instrs CACHE, EHB, ERET, ERet, LWC3, MOVN_I_I,
                                MOVZ_I_I, PREF, RDHWR, SWC3, TLBP, TLBR, TLBWI,
                                TLBWR, TRAP, WAIT)>;
def : InstRW<[R3000AWriteALU],
    (instregex "^ATOMIC_SWAP_I(8|16|32|64)_POSTRA$")>;
def : InstRW<[R3000AWriteALU],
    (instregex "^ATOMIC_CMP_SWAP_I(8|16|32|64)_POSTRA$")>;
def : InstRW<[R3000AWriteALU],
    (instregex "^ATOMIC_LOAD_(ADD|SUB|AND|OR|XOR|NAND|MIN|MAX|UMIN|UMAX)"
               "_I(8|16|32|64)_POSTRA$")>;

} // SchedModel = MipsR3000AModel
