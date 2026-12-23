//===- MipsDelaySlotFiller.cpp - Mips Delay Slot Filler -------------------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// Simple pass to fill delay slots with useful instructions.
//
//===----------------------------------------------------------------------===//

#include "Mips.h"
#include "MipsInstrInfo.h"
#include "MipsSubtarget.h"
#include "llvm/ADT/BitVector.h"
#include "llvm/ADT/DenseMap.h"
#include "llvm/ADT/PointerUnion.h"
#include "llvm/ADT/SmallPtrSet.h"
#include "llvm/ADT/SmallVector.h"
#include "llvm/ADT/Statistic.h"
#include "llvm/ADT/StringRef.h"
#include "llvm/Analysis/AliasAnalysis.h"
#include "llvm/Analysis/ValueTracking.h"
#include "llvm/CodeGen/MachineBasicBlock.h"
#include "llvm/CodeGen/MachineBranchProbabilityInfo.h"
#include "llvm/CodeGen/MachineFunction.h"
#include "llvm/CodeGen/MachineFunctionPass.h"
#include "llvm/CodeGen/MachineInstr.h"
#include "llvm/CodeGen/MachineInstrBuilder.h"
#include "llvm/CodeGen/MachineOperand.h"
#include "llvm/CodeGen/MachineRegisterInfo.h"
#include "llvm/CodeGen/PseudoSourceValue.h"
#include "llvm/CodeGen/TargetRegisterInfo.h"
#include "llvm/CodeGen/TargetSubtargetInfo.h"
#include "llvm/MC/MCInstrDesc.h"
#include "llvm/MC/MCRegisterInfo.h"
#include "llvm/Support/Casting.h"
#include "llvm/Support/CodeGen.h"
#include "llvm/Support/CommandLine.h"
#include "llvm/Support/ErrorHandling.h"
#include "llvm/Support/raw_ostream.h"
#include "llvm/Target/TargetMachine.h"
#include <cassert>
#include <iterator>
#include <memory>
#include <utility>

using namespace llvm;

#define DEBUG_TYPE "mips-delay-slot-filler"

STATISTIC(FilledSlots, "Number of delay slots filled");
STATISTIC(UsefulSlots, "Number of delay slots filled with instructions that"
                       " are not NOP.");

static cl::opt<bool> DisableDelaySlotFiller(
  "disable-mips-delay-filler",
  cl::init(false),
  cl::desc("Fill all delay slots with NOPs."),
  cl::Hidden);

static cl::opt<bool> DisableForwardSearch(
  "disable-mips-df-forward-search",
  cl::init(true),
  cl::desc("Disallow MIPS delay filler to search forward."),
  cl::Hidden);

static cl::opt<bool> DisableSuccBBSearch(
  "disable-mips-df-succbb-search",
  cl::init(true),
  cl::desc("Disallow MIPS delay filler to search successor basic blocks."),
  cl::Hidden);

static cl::opt<bool> DisableBackwardSearch(
  "disable-mips-df-backward-search",
  cl::init(false),
  cl::desc("Disallow MIPS delay filler to search backward."),
  cl::Hidden);

extern cl::opt<CompactBranchPolicy> MipsCompactBranchPolicy;

/// Forward search and successor block search are off by default. On the
/// R3000A they are on, since GCC's reorg also fills slots from after a call
/// and from a branch's successors (MIC-49). An explicit option wins.
static bool isSearchEnabled(const cl::opt<bool> &Disable,
                            const MipsSubtarget &STI) {
  return Disable.getNumOccurrences() ? !Disable : STI.isR3000A();
}

/// Return true if taking \p Candidate out of its block would leave the
/// instruction after it in the load delay of the one before it. Filling the
/// slot would then only move the NOP to after the load.
static bool removalExposesLoadDelay(const MachineInstr &Candidate,
                                    const MipsInstrInfo &TII) {
  const MachineBasicBlock &MBB = *Candidate.getParent();
  const MachineInstr *Prev = nullptr, *Next = nullptr;
  for (auto I = Candidate.getIterator(); I != MBB.instr_begin();)
    if (!(--I)->isMetaInstruction()) {
      Prev = &*I;
      break;
    }
  for (auto I = std::next(Candidate.getIterator()), E = MBB.instr_end();
       I != E; ++I)
    if (!I->isMetaInstruction()) {
      Next = &*I;
      break;
    }
  return Prev && Next && TII.HasLoadDelaySlot(*Prev) &&
         !TII.SafeInLoadDelaySlot(*Next, *Prev);
}

/// Return the first instruction that executes when control enters \p MBB, or
/// null if it is unknown. Instructions that emit no code, such as DBG_VALUE,
/// are looked past, and a block that emits nothing is followed into the block
/// it falls through to.
static const MachineInstr *getFirstExecutedInstr(const MachineBasicBlock *MBB) {
  while (MBB) {
    for (const MachineInstr &MI : *MBB)
      if (!MI.isMetaInstruction())
        return &MI;
    const MachineBasicBlock *Next = MBB->getNextNode();
    MBB = Next && MBB->isSuccessor(Next) ? Next : nullptr;
  }
  return nullptr;
}

/// Return the instruction that executes after \p MI in its block, following
/// the fall-through if MI is the last one, or null if it is unknown.
static const MachineInstr *getNextExecutedInstr(const MachineInstr &MI) {
  const MachineBasicBlock *MBB = MI.getParent();
  for (auto I = std::next(MI.getIterator()), E = MBB->instr_end(); I != E; ++I)
    if (!I->isMetaInstruction())
      return &*I;
  const MachineBasicBlock *Next = MBB->getNextNode();
  return Next && MBB->isSuccessor(Next) ? getFirstExecutedInstr(Next) : nullptr;
}

/// Return the first instruction that executes in \p MBB once \p Moved has
/// been taken out of it, or null if it is unknown.
static const MachineInstr *getFirstExecutedInstrWithout(
    const MachineBasicBlock *MBB, const MachineInstr &Moved) {
  const MachineInstr *First = getFirstExecutedInstr(MBB);
  return First == &Moved ? getNextExecutedInstr(Moved) : First;
}

/// Return true if moving \p Candidate out of its block could expose a load in
/// a predecessor's delay slot (MIPS I). If Candidate is the first instruction
/// that executes in its block, the one after it becomes the first, and a load
/// already put in the slot of a branch into the block was only checked
/// against Candidate. Blocks that emit no code are looked through; a chain
/// longer than a few blocks is assumed to hide a hazard.
static bool exposesPredDelaySlotLoad(const MachineInstr &Candidate,
                                     const MipsInstrInfo &TII) {
  const MachineBasicBlock *MBB = Candidate.getParent();
  if (getFirstExecutedInstr(MBB) != &Candidate)
    return false;

  const MachineInstr *NewFirst = getNextExecutedInstr(Candidate);
  if (!NewFirst)
    return true;

  SmallVector<std::pair<const MachineBasicBlock *, unsigned>, 4> Work;
  Work.push_back({MBB, 0});
  while (!Work.empty()) {
    auto [B, Depth] = Work.pop_back_val();
    for (const MachineBasicBlock *Pred : B->predecessors()) {
      if (!getFirstExecutedInstr(Pred) ||
          getFirstExecutedInstr(Pred)->getParent() != Pred) {
        // Pred emits nothing: what enters it enters B.
        if (Depth >= 4)
          return true;
        Work.push_back({Pred, Depth + 1});
        continue;
      }
      // Every branch with a filled slot, and a call at the end that falls
      // through into B. Checking one that does not lead to B only costs a
      // filled slot.
      auto Check = [&](MachineBasicBlock::const_iterator T) {
        if (!T->isBundledWithSucc())
          return false;
        const MachineInstr &InSlot = *std::next(T.getInstrIterator());
        return TII.HasLoadDelaySlot(InSlot) &&
               !TII.SafeInLoadDelaySlot(*NewFirst, InSlot);
      };
      for (auto T = Pred->getFirstTerminator(), E = Pred->end(); T != E; ++T)
        if (Check(T))
          return true;
      auto Last = Pred->getLastNonDebugInstr();
      if (Last != Pred->end() && !Last->isTerminator() && Check(Last))
        return true;
    }
  }
  return false;
}

namespace {

  using Iter = MachineBasicBlock::iterator;
  using ReverseIter = MachineBasicBlock::reverse_iterator;
  using BB2BrMap = SmallDenseMap<MachineBasicBlock *, MachineInstr *, 2>;

  // Holds information about one branch instruction
  // This is used by the MIPS1 target to easily find all paths of a branch to
  // then check the first instruction for possible load delay hazards
  class BranchInformation {
  private:
    // The pointer to the actual branch instruction
    const MachineInstr *BranchInstr = nullptr;
    // The pointer to the instruction after the branch (= the `else` case)
    const MachineInstr *ElseBranchInstr = nullptr;

    // Check if `Adr` is a pseudo instruction and if so, then treat it as non
    // existing
    static const MachineInstr *filterPseudoInstr(const MachineInstr *Adr) {
      if (Adr && !Adr->isPseudo()) {
        return Adr;
      }
      return nullptr;
    }

  public:
    // Creates a new `BranchInformation` from the branch candidate `CurrentSlot`
    // together with the end (`MBBEnd`) of the current MBB and the first
    // instruction of the next MBB `NextMBBInstr`
    BranchInformation(MachineInstrBundleIterator<MachineInstr> CurrentSlot,
                      MachineInstrBundleIterator<MachineInstr> MBBEnd,
                      const MachineInstr *NextMBBInstr)
        : BranchInstr(
              CurrentSlot->isBranch()
                  ? BranchInformation::filterPseudoInstr(&(*CurrentSlot))
                  : nullptr),
          ElseBranchInstr(
              (++CurrentSlot) == MBBEnd
                  ? BranchInformation::filterPseudoInstr(NextMBBInstr)
                  : BranchInformation::filterPseudoInstr(&(*CurrentSlot))) {}

    // Checks if we have a branch
    constexpr bool hasBranchInstr() const { return this->BranchInstr; }

    // Checks if we have an else branch
    constexpr bool hasBranchElseInstr() const { return this->ElseBranchInstr; }

    // Checks if we have an indirect branch
    constexpr bool isIndirectBranch() const {
      if (this->BranchInstr) {
        return this->BranchInstr->isIndirectBranch();
      }
      return false;
    }

    // Checks if we have an unconditional branch
    constexpr bool isUnconditionalBranch() const {
      if (this->BranchInstr) {
        return this->BranchInstr->isUnconditionalBranch();
      }
      return false;
    }

    // Accesses the branch instruction
    const MachineInstr *getBranchInstr() const { return this->BranchInstr; }

    // Accesses the instruction after the branch
    const MachineInstr *getBranchElseInstr() const {
      return this->ElseBranchInstr;
    }

    // Gets the target of the branch
    const MachineBasicBlock *getBranchTarget() const {
      if (this->isIndirectBranch() || !this->hasBranchInstr()) {
        // Indirect branch has no known target
        return nullptr;
      }

      for (const MachineOperand &MO : this->BranchInstr->operands()) {
        if (MO.isMBB()) {
          return MO.getMBB();
        }
      }
      return nullptr;
    }
  };

  class RegDefsUses {
  public:
    RegDefsUses(const TargetRegisterInfo &TRI);

    void init(const MachineInstr &MI);

    /// This function sets all caller-saved registers in Defs.
    void setCallerSaved(const MachineInstr &MI);

    /// This function sets all unallocatable registers in Defs. With
    /// \p AllowSPReads, $sp goes in Uses instead: an instruction may still
    /// read it, but not write it.
    void setUnallocatableRegs(const MachineFunction &MF,
                              bool AllowSPReads = false);

    /// Set bits in Uses corresponding to MBB's live-out registers except for
    /// the registers that are live-in to SuccBB.
    void addLiveOut(const MachineBasicBlock &MBB,
                    const MachineBasicBlock &SuccBB);

    bool update(const MachineInstr &MI, unsigned Begin, unsigned End);

  private:
    bool checkRegDefsUses(BitVector &NewDefs, BitVector &NewUses, unsigned Reg,
                          bool IsDef) const;

    /// Returns true if Reg or its alias is in RegSet.
    bool isRegInSet(const BitVector &RegSet, unsigned Reg) const;

    const TargetRegisterInfo &TRI;
    BitVector Defs, Uses;
  };

  /// Base class for inspecting loads and stores.
  class InspectMemInstr {
  public:
    InspectMemInstr(bool ForbidMemInstr_) : ForbidMemInstr(ForbidMemInstr_) {}
    virtual ~InspectMemInstr() = default;

    /// Return true if MI cannot be moved to delay slot.
    bool hasHazard(const MachineInstr &MI);

  protected:
    /// Flags indicating whether loads or stores have been seen.
    bool OrigSeenLoad = false;
    bool OrigSeenStore = false;
    bool SeenLoad = false;
    bool SeenStore = false;

    /// Memory instructions are not allowed to move to delay slot if this flag
    /// is true.
    bool ForbidMemInstr;

  private:
    virtual bool hasHazard_(const MachineInstr &MI) = 0;
  };

  /// This subclass rejects any memory instructions.
  class NoMemInstr : public InspectMemInstr {
  public:
    NoMemInstr() : InspectMemInstr(true) {}

  private:
    bool hasHazard_(const MachineInstr &MI) override { return true; }
  };

  /// This subclass accepts loads from stacks and constant loads. With
  /// \p AllowFrameLoads, it also accepts any load at a constant offset from
  /// $sp, whatever its memory operand says.
  class LoadFromStackOrConst : public InspectMemInstr {
  public:
    explicit LoadFromStackOrConst(bool AllowFrameLoads = false)
        : InspectMemInstr(false), AllowFrameLoads(AllowFrameLoads) {}

  private:
    bool hasHazard_(const MachineInstr &MI) override;

    bool AllowFrameLoads;
  };

  /// This subclass uses memory dependence information to determine whether a
  /// memory instruction can be moved to a delay slot.
  class MemDefsUses : public InspectMemInstr {
  public:
    explicit MemDefsUses(const MachineFrameInfo *MFI);

  private:
    using ValueType = PointerUnion<const Value *, const PseudoSourceValue *>;

    bool hasHazard_(const MachineInstr &MI) override;

    /// Update Defs and Uses. Return true if there exist dependences that
    /// disqualify the delay slot candidate between V and values in Uses and
    /// Defs.
    bool updateDefsUses(ValueType V, bool MayStore);

    /// Get the list of underlying objects of MI's memory operand.
    bool getUnderlyingObjects(const MachineInstr &MI,
                              SmallVectorImpl<ValueType> &Objects) const;

    const MachineFrameInfo *MFI;
    SmallPtrSet<ValueType, 4> Uses, Defs;

    /// Flags indicating whether loads or stores with no underlying objects have
    /// been seen.
    bool SeenNoObjLoad = false;
    bool SeenNoObjStore = false;
  };

  class MipsDelaySlotFiller : public MachineFunctionPass {
  public:
    MipsDelaySlotFiller() : MachineFunctionPass(ID) {}

    StringRef getPassName() const override { return "Mips Delay Slot Filler"; }

    bool runOnMachineFunction(MachineFunction &F) override {
      TM = &F.getTarget();
      bool Changed = false;
      for (auto MBB = F.begin(); MBB != F.end();) {
        auto curMBB = MBB;
        MBB++;

        Changed |= runOnMachineBasicBlock(
            *curMBB, MBB != F.end() ? getFirstExecutedInstr(&*MBB) : nullptr);
      }

      // This pass invalidates liveness information when it reorders
      // instructions to fill delay slot. Without this, -verify-machineinstrs
      // will fail.
      if (Changed)
        F.getRegInfo().invalidateLiveness();

      return Changed;
    }

    MachineFunctionProperties getRequiredProperties() const override {
      return MachineFunctionProperties().setNoVRegs();
    }

    void getAnalysisUsage(AnalysisUsage &AU) const override {
      AU.addRequired<MachineBranchProbabilityInfoWrapperPass>();
      MachineFunctionPass::getAnalysisUsage(AU);
    }

    static char ID;

  private:
    bool runOnMachineBasicBlock(MachineBasicBlock &MBB,
                                const MachineInstr *FirstNextMBBInstr);

    Iter replaceWithCompactBranch(MachineBasicBlock &MBB, Iter Branch,
                                  const DebugLoc &DL);

    /// This function checks if it is valid to move Candidate to the delay slot
    /// and returns true if it isn't. It also updates memory and register
    /// dependence information.
    bool delayHasHazard(const MipsSubtarget &STI, const MachineInstr &Candidate,
                        const BranchInformation &BranchInfo, RegDefsUses &RegDU,
                        InspectMemInstr &IM) const;

    /// This function searches range [Begin, End) for an instruction that can be
    /// moved to the delay slot, skipping those \p Reject returns true for.
    /// Returns true on success.
    template <typename IterTy>
    bool searchRange(
        MachineBasicBlock &MBB, IterTy Begin, IterTy End,
        const BranchInformation &BranchInfo, RegDefsUses &RegDU,
        InspectMemInstr &IM, Iter Slot, IterTy &Filler,
        function_ref<bool(const MachineInstr &)> Reject = nullptr,
        SmallVectorImpl<MachineInstr *> *PassedCFI = nullptr) const;

    /// This function searches in the backward direction for an instruction that
    /// can be moved to the delay slot. Returns true on success.
    bool searchBackward(MachineBasicBlock &MBB, MachineInstr &Slot,
                        const BranchInformation &BranchInfo) const;

    /// This function searches MBB in the forward direction for an instruction
    /// that can be moved to the delay slot. Returns true on success.
    bool searchForward(MachineBasicBlock &MBB, Iter Slot,
                       const BranchInformation &BranchInfo) const;

    /// This function searches one of MBB's successor blocks for an instruction
    /// that can be moved to the delay slot and inserts clones of the
    /// instruction into the successor's predecessor blocks.
    bool searchSuccBBs(MachineBasicBlock &MBB, Iter Slot,
                       const BranchInformation &BranchInfo) const;

    /// This function searches SuccBB, one of MBB's successors, as
    /// searchSuccBBs does.
    bool searchSuccBB(MachineBasicBlock &MBB, MachineBasicBlock *SuccBB,
                      Iter Slot, const BranchInformation &BranchInfo) const;

    /// Return MBB's successors, likeliest first, up to the first landing pad.
    SmallVector<MachineBasicBlock *, 2> selectSuccBBs(MachineBasicBlock &B) const;

    /// This function analyzes MBB and returns an instruction with an unoccupied
    /// slot that branches to Dst.
    std::pair<MipsInstrInfo::BranchType, MachineInstr *>
    getBranch(MachineBasicBlock &MBB, const MachineBasicBlock &Dst) const;

    /// Examine Pred and see if it is possible to insert an instruction into
    /// one of its branches delay slot or its end.
    bool examinePred(MachineBasicBlock &Pred, const MachineBasicBlock &Succ,
                     RegDefsUses &RegDU, bool &HasMultipleSuccs,
                     BB2BrMap &BrMap) const;

    bool terminateSearch(const MachineInstr &Candidate) const;

    const TargetMachine *TM = nullptr;
  };

} // end anonymous namespace

char MipsDelaySlotFiller::ID = 0;

static bool hasUnoccupiedSlot(const MachineInstr *MI) {
  return MI->hasDelaySlot() && !MI->isBundledWithSucc();
}

INITIALIZE_PASS(MipsDelaySlotFiller, DEBUG_TYPE,
                "Fill delay slot for MIPS", false, false)

/// This function inserts clones of Filler into predecessor blocks.
static void insertDelayFiller(Iter Filler, const BB2BrMap &BrMap) {
  MachineFunction *MF = Filler->getParent()->getParent();

  for (const auto &I : BrMap) {
    if (I.second) {
      MIBundleBuilder(I.second).append(MF->CloneMachineInstr(&*Filler));
      ++UsefulSlots;
    } else {
      I.first->push_back(MF->CloneMachineInstr(&*Filler));
    }
  }
}

/// This function adds registers Filler defines to MBB's live-in register list.
static void addLiveInRegs(Iter Filler, MachineBasicBlock &MBB) {
  for (const MachineOperand &MO : Filler->operands()) {
    unsigned R;

    if (!MO.isReg() || !MO.isDef() || !(R = MO.getReg()))
      continue;

#ifndef NDEBUG
    const MachineFunction &MF = *MBB.getParent();
    assert(MF.getSubtarget().getRegisterInfo()->getAllocatableSet(MF).test(R) &&
           "Shouldn't move an instruction with unallocatable registers across "
           "basic block boundaries.");
#endif

    if (!MBB.isLiveIn(R))
      MBB.addLiveIn(R);
  }
}

RegDefsUses::RegDefsUses(const TargetRegisterInfo &TRI)
    : TRI(TRI), Defs(TRI.getNumRegs(), false), Uses(TRI.getNumRegs(), false) {}

void RegDefsUses::init(const MachineInstr &MI) {
  // Add all register operands which are explicit and non-variadic.
  update(MI, 0, MI.getDesc().getNumOperands());

  // If MI is a call, add RA to Defs to prevent users of RA from going into
  // delay slot.
  if (MI.isCall())
    Defs.set(Mips::RA);

  // Add all implicit register operands of branch instructions except
  // register AT.
  if (MI.isBranch()) {
    update(MI, MI.getDesc().getNumOperands(), MI.getNumOperands());
    Defs.reset(Mips::AT);
  }
}

void RegDefsUses::setCallerSaved(const MachineInstr &MI) {
  assert(MI.isCall());

  // Add RA/RA_64 to Defs to prevent users of RA/RA_64 from going into
  // the delay slot. The reason is that RA/RA_64 must not be changed
  // in the delay slot so that the callee can return to the caller.
  if (MI.definesRegister(Mips::RA, /*TRI=*/nullptr) ||
      MI.definesRegister(Mips::RA_64, /*TRI=*/nullptr)) {
    Defs.set(Mips::RA);
    Defs.set(Mips::RA_64);
  }

  // If MI is a call, add all caller-saved registers to Defs.
  BitVector CallerSavedRegs(TRI.getNumRegs(), true);

  CallerSavedRegs.reset(Mips::ZERO);
  CallerSavedRegs.reset(Mips::ZERO_64);

  for (const MCPhysReg *R = TRI.getCalleeSavedRegs(MI.getParent()->getParent());
       *R; ++R)
    for (MCRegAliasIterator AI(*R, &TRI, true); AI.isValid(); ++AI)
      CallerSavedRegs.reset(*AI);

  Defs |= CallerSavedRegs;
}

void RegDefsUses::setUnallocatableRegs(const MachineFunction &MF,
                                       bool AllowSPReads) {
  BitVector AllocSet = TRI.getAllocatableSet(MF);

  for (unsigned R : AllocSet.set_bits())
    for (MCRegAliasIterator AI(R, &TRI, false); AI.isValid(); ++AI)
      AllocSet.set(*AI);

  AllocSet.set(Mips::ZERO);
  AllocSet.set(Mips::ZERO_64);

  Defs |= AllocSet.flip();

  // Every predecessor of a block enters it with the same $sp, so a read of
  // $sp may move to the end of one.
  if (AllowSPReads)
    for (MCRegister SP : {Mips::SP, Mips::SP_64}) {
      Defs.reset(SP.id());
      Uses.set(SP.id());
    }
}

void RegDefsUses::addLiveOut(const MachineBasicBlock &MBB,
                             const MachineBasicBlock &SuccBB) {
  for (const MachineBasicBlock *S : MBB.successors())
    if (S != &SuccBB)
      for (const auto &LI : S->liveins())
        Uses.set(LI.PhysReg.id());
}

bool RegDefsUses::update(const MachineInstr &MI, unsigned Begin, unsigned End) {
  BitVector NewDefs(TRI.getNumRegs()), NewUses(TRI.getNumRegs());
  bool HasHazard = false;

  for (unsigned I = Begin; I != End; ++I) {
    const MachineOperand &MO = MI.getOperand(I);

    if (MO.isReg() && MO.getReg()) {
      if (checkRegDefsUses(NewDefs, NewUses, MO.getReg(), MO.isDef())) {
        LLVM_DEBUG(dbgs() << DEBUG_TYPE ": found register hazard for operand "
                          << I << ": ";
                   MO.dump());
        HasHazard = true;
      }
    }
  }

  Defs |= NewDefs;
  Uses |= NewUses;

  return HasHazard;
}

bool RegDefsUses::checkRegDefsUses(BitVector &NewDefs, BitVector &NewUses,
                                   unsigned Reg, bool IsDef) const {
  if (IsDef) {
    NewDefs.set(Reg);
    // check whether Reg has already been defined or used.
    return (isRegInSet(Defs, Reg) || isRegInSet(Uses, Reg));
  }

  NewUses.set(Reg);
  // check whether Reg has already been defined.
  return isRegInSet(Defs, Reg);
}

bool RegDefsUses::isRegInSet(const BitVector &RegSet, unsigned Reg) const {
  // Check Reg and all aliased Registers.
  for (MCRegAliasIterator AI(Reg, &TRI, true); AI.isValid(); ++AI)
    if (RegSet.test(*AI))
      return true;
  return false;
}

bool InspectMemInstr::hasHazard(const MachineInstr &MI) {
  if (!MI.mayStore() && !MI.mayLoad())
    return false;

  if (ForbidMemInstr)
    return true;

  OrigSeenLoad = SeenLoad;
  OrigSeenStore = SeenStore;
  SeenLoad |= MI.mayLoad();
  SeenStore |= MI.mayStore();

  // If MI is an ordered or volatile memory reference, disallow moving
  // subsequent loads and stores to delay slot.
  if (MI.hasOrderedMemoryRef() && (OrigSeenLoad || OrigSeenStore)) {
    ForbidMemInstr = true;
    return true;
  }

  return hasHazard_(MI);
}

bool LoadFromStackOrConst::hasHazard_(const MachineInstr &MI) {
  if (MI.mayStore())
    return true;

  // A load at a constant offset from $sp reads the frame, so it cannot fault
  // on a path it was not meant for. A local array read through a variable
  // index is not one: its memory operand names the array, but the index may
  // be out of range on the other path.
  if (AllowFrameLoads && !MI.hasOrderedMemoryRef() && MI.getNumOperands() > 2 &&
      MI.getOperand(1).isReg() && MI.getOperand(1).getReg() == Mips::SP &&
      MI.getOperand(2).isImm())
    return false;

  if (!MI.hasOneMemOperand() || !(*MI.memoperands_begin())->getPseudoValue())
    return true;

  if (const PseudoSourceValue *PSV =
      (*MI.memoperands_begin())->getPseudoValue()) {
    if (isa<FixedStackPseudoSourceValue>(PSV))
      return false;
    return !PSV->isConstant(nullptr) && !PSV->isStack();
  }

  return true;
}

MemDefsUses::MemDefsUses(const MachineFrameInfo *MFI_)
    : InspectMemInstr(false), MFI(MFI_) {}

bool MemDefsUses::hasHazard_(const MachineInstr &MI) {
  bool HasHazard = false;

  // Check underlying object list.
  SmallVector<ValueType, 4> Objs;
  if (getUnderlyingObjects(MI, Objs)) {
    for (ValueType VT : Objs)
      HasHazard |= updateDefsUses(VT, MI.mayStore());
    return HasHazard;
  }

  // No underlying objects found.
  HasHazard = MI.mayStore() && (OrigSeenLoad || OrigSeenStore);
  HasHazard |= MI.mayLoad() || OrigSeenStore;

  SeenNoObjLoad |= MI.mayLoad();
  SeenNoObjStore |= MI.mayStore();

  return HasHazard;
}

bool MemDefsUses::updateDefsUses(ValueType V, bool MayStore) {
  if (MayStore)
    return !Defs.insert(V).second || Uses.count(V) || SeenNoObjStore ||
           SeenNoObjLoad;

  Uses.insert(V);
  return Defs.count(V) || SeenNoObjStore;
}

bool MemDefsUses::
getUnderlyingObjects(const MachineInstr &MI,
                     SmallVectorImpl<ValueType> &Objects) const {
  if (!MI.hasOneMemOperand())
    return false;

  auto & MMO = **MI.memoperands_begin();

  if (const PseudoSourceValue *PSV = MMO.getPseudoValue()) {
    if (!PSV->isAliased(MFI))
      return false;
    Objects.push_back(PSV);
    return true;
  }

  if (const Value *V = MMO.getValue()) {
    SmallVector<const Value *, 4> Objs;
    ::getUnderlyingObjects(V, Objs);

    for (const Value *UValue : Objs) {
      if (!isIdentifiedObject(V))
        return false;

      Objects.push_back(UValue);
    }
    return true;
  }

  return false;
}

// Replace Branch with the compact branch instruction.
Iter MipsDelaySlotFiller::replaceWithCompactBranch(MachineBasicBlock &MBB,
                                                   Iter Branch,
                                                   const DebugLoc &DL) {
  const MipsSubtarget &STI = MBB.getParent()->getSubtarget<MipsSubtarget>();
  const MipsInstrInfo *TII = STI.getInstrInfo();

  unsigned NewOpcode = TII->getEquivalentCompactForm(Branch);
  Branch = TII->genInstrWithNewOpc(NewOpcode, Branch);

  auto *ToErase = cast<MachineInstr>(&*std::next(Branch));
  // Update call info for the Branch.
  if (ToErase->shouldUpdateAdditionalCallInfo())
    ToErase->getMF()->moveAdditionalCallInfo(ToErase,
                                             cast<MachineInstr>(&*Branch));
  ToErase->eraseFromParent();
  return Branch;
}

// For given opcode returns opcode of corresponding instruction with short
// delay slot.
// For the pseudo TAILCALL*_MM instructions return the short delay slot
// form. Unfortunately, TAILCALL<->b16 is denied as b16 has a limited range
// that is too short to make use of for tail calls.
static int getEquivalentCallShort(int Opcode) {
  switch (Opcode) {
  case Mips::BGEZAL:
    return Mips::BGEZALS_MM;
  case Mips::BLTZAL:
    return Mips::BLTZALS_MM;
  case Mips::JAL:
  case Mips::JAL_MM:
    return Mips::JALS_MM;
  case Mips::JALR:
    return Mips::JALRS_MM;
  case Mips::JALR16_MM:
    return Mips::JALRS16_MM;
  case Mips::TAILCALL_MM:
    llvm_unreachable("Attempting to shorten the TAILCALL_MM pseudo!");
  case Mips::TAILCALLREG:
    return Mips::JR16_MM;
  default:
    llvm_unreachable("Unexpected call instruction for microMIPS.");
  }
}

/// runOnMachineBasicBlock - Fill in delay slots for the given basic block.
/// We assume there is only one delay slot per delayed instruction.
bool MipsDelaySlotFiller::runOnMachineBasicBlock(
    MachineBasicBlock &MBB, const MachineInstr *FirstNextMBBInstr) {
  bool Changed = false;
  const MipsSubtarget &STI = MBB.getParent()->getSubtarget<MipsSubtarget>();
  bool InMicroMipsMode = STI.inMicroMipsMode();
  const MipsInstrInfo *TII = STI.getInstrInfo();

  for (Iter I = MBB.begin(); I != MBB.end(); ++I) {
    if (!hasUnoccupiedSlot(&*I))
      continue;

    // Delay slot filling is disabled at -O0, or in microMIPS32R6.
    if (!DisableDelaySlotFiller &&
        (TM->getOptLevel() != CodeGenOptLevel::None) &&
        !(InMicroMipsMode && STI.hasMips32r6())) {

      bool Filled = false;
      const auto BranchInfo =
          BranchInformation(I, MBB.end(), FirstNextMBBInstr);

      if (MipsCompactBranchPolicy.getValue() != CB_Always ||
           !TII->getEquivalentCompactForm(I)) {
        if (searchBackward(MBB, *I, BranchInfo)) {
          LLVM_DEBUG(dbgs() << DEBUG_TYPE ": found instruction for delay slot"
                                          " in backwards search.\n");
          Filled = true;
        } else if (I->isTerminator()) {
          if (searchSuccBBs(MBB, I, BranchInfo)) {
            Filled = true;
            LLVM_DEBUG(dbgs() << DEBUG_TYPE ": found instruction for delay slot"
                                            " in successor BB search.\n");
          }
        } else if (searchForward(MBB, I, BranchInfo)) {
          LLVM_DEBUG(dbgs() << DEBUG_TYPE ": found instruction for delay slot"
                                          " in forwards search.\n");
          Filled = true;
        }
      }

      if (Filled) {
        // Get instruction with delay slot.
        MachineBasicBlock::instr_iterator DSI = I.getInstrIterator();

        if (InMicroMipsMode && TII->getInstSizeInBytes(*std::next(DSI)) == 2 &&
            DSI->isCall()) {
          // If instruction in delay slot is 16b change opcode to
          // corresponding instruction with short delay slot.

          // TODO: Implement an instruction mapping table of 16bit opcodes to
          // 32bit opcodes so that an instruction can be expanded. This would
          // save 16 bits as a TAILCALL_MM pseudo requires a fullsized nop.
          // TODO: Permit b16 when branching backwards to the same function
          // if it is in range.
          DSI->setDesc(TII->get(getEquivalentCallShort(DSI->getOpcode())));
        }
        ++FilledSlots;
        Changed = true;
        continue;
      }
    }

    // For microMIPS if instruction is BEQ or BNE with one ZERO register, then
    // instead of adding NOP replace this instruction with the corresponding
    // compact branch instruction, i.e. BEQZC or BNEZC. Additionally
    // PseudoReturn and PseudoIndirectBranch are expanded to JR_MM, so they can
    // be replaced with JRC16_MM.

    // For MIPSR6 attempt to produce the corresponding compact (no delay slot)
    // form of the CTI. For indirect jumps this will not require inserting a
    // NOP and for branches will hopefully avoid requiring a NOP.
    if ((InMicroMipsMode ||
         (STI.hasMips32r6() && MipsCompactBranchPolicy != CB_Never)) &&
        TII->getEquivalentCompactForm(I)) {
      I = replaceWithCompactBranch(MBB, I, I->getDebugLoc());
      Changed = true;
      continue;
    }

    // Bundle the NOP to the instruction with the delay slot.
    LLVM_DEBUG(dbgs() << DEBUG_TYPE << ": could not fill delay slot for ";
               I->dump());
    TII->insertNop(MBB, std::next(I), I->getDebugLoc());
    MIBundleBuilder(MBB, I, std::next(I, 2));
    ++FilledSlots;
    Changed = true;
  }
  return Changed;
}

template <typename IterTy>
bool MipsDelaySlotFiller::searchRange(
    MachineBasicBlock &MBB, IterTy Begin, IterTy End,
    const BranchInformation &BranchInfo, RegDefsUses &RegDU,
    InspectMemInstr &IM, Iter Slot, IterTy &Filler,
    function_ref<bool(const MachineInstr &)> Reject,
    SmallVectorImpl<MachineInstr *> *PassedCFI) const {
  for (IterTy I = Begin; I != End;) {
    IterTy CurrI = I;
    ++I;
    LLVM_DEBUG(dbgs() << DEBUG_TYPE ": checking instruction: "; CurrI->dump());
    // Skip debug value.
    // Instruction TargetOpcode::JUMP_TABLE_DEBUG_INFO is only used to note
    // jump table debug info.
    if (CurrI->isDebugInstr() || CurrI->isJumpTableDebugInfo()) {
      LLVM_DEBUG(dbgs() << DEBUG_TYPE ": ignoring debug instruction: ";
                 CurrI->dump());
      continue;
    }

    if (CurrI->isBundle()) {
      LLVM_DEBUG(dbgs() << DEBUG_TYPE ": ignoring BUNDLE instruction: ";
                 CurrI->dump());
      // However, we still need to update the register def-use information.
      RegDU.update(*CurrI, 0, CurrI->getNumOperands());
      continue;
    }

    if (PassedCFI && CurrI->isCFIInstruction()) {
      PassedCFI->push_back(&*CurrI);
      continue;
    }

    if (terminateSearch(*CurrI)) {
      LLVM_DEBUG(dbgs() << DEBUG_TYPE ": should terminate search: ";
                 CurrI->dump());
      break;
    }

    assert((!CurrI->isCall() && !CurrI->isReturn() && !CurrI->isBranch()) &&
           "Cannot put calls, returns or branches in delay slot.");

    if (CurrI->isKill()) {
      CurrI->eraseFromParent();
      continue;
    }

    const MipsSubtarget &STI = MBB.getParent()->getSubtarget<MipsSubtarget>();
    if (delayHasHazard(STI, *CurrI, BranchInfo, RegDU, IM))
      continue;

    bool InMicroMipsMode = STI.inMicroMipsMode();
    const MipsInstrInfo *TII = STI.getInstrInfo();

    if (STI.isR3000A() && removalExposesLoadDelay(*CurrI, *TII))
      continue;

    if (Reject && Reject(*CurrI))
      continue;
    unsigned Opcode = (*Slot).getOpcode();

    // In mips1-4, should not put mflo into the delay slot for the return.
    if ((IsMFLOMFHI(CurrI->getOpcode())) &&
        (!STI.hasMips32() && !STI.hasMips5()))
      continue;

    // This is complicated by the tail call optimization. For non-PIC code
    // there is only a 32bit sized unconditional branch which can be assumed
    // to be able to reach the target. b16 only has a range of +/- 1 KB.
    // It's entirely possible that the target function is reachable with b16
    // but we don't have enough information to make that decision.
     if (InMicroMipsMode && TII->getInstSizeInBytes(*CurrI) == 2 &&
        (Opcode == Mips::JR || Opcode == Mips::PseudoIndirectBranch ||
         Opcode == Mips::PseudoIndirectBranch_MM ||
         Opcode == Mips::PseudoReturn || Opcode == Mips::TAILCALL))
      continue;
     // Instructions LWP/SWP and MOVEP should not be in a delay slot as that
     // results in unpredictable behaviour
     if (InMicroMipsMode && (Opcode == Mips::LWP_MM || Opcode == Mips::SWP_MM ||
                             Opcode == Mips::MOVEP_MM))
       continue;

    Filler = CurrI;
    LLVM_DEBUG(dbgs() << DEBUG_TYPE ": found instruction for delay slot: ";
               CurrI->dump());

    return true;
  }

  return false;
}

bool MipsDelaySlotFiller::searchBackward(
    MachineBasicBlock &MBB, MachineInstr &Slot,
    const BranchInformation &BranchInfo) const {
  if (DisableBackwardSearch)
    return false;

  auto *Fn = MBB.getParent();
  RegDefsUses RegDU(*Fn->getSubtarget().getRegisterInfo());
  MemDefsUses MemDU(&Fn->getFrameInfo());
  ReverseIter Filler;

  RegDU.init(Slot);

  MachineBasicBlock::iterator SlotI = Slot;

  // A CFI instruction ends the search upstream. On the R3000A the search goes
  // past it, as GCC's does, and the CFI instructions passed move to right
  // after the slot, where the instruction they describe now runs: after a
  // call, or at the start of the next block for a branch that ends its block.
  // The CFI rules are taken in address order, so each address keeps its rule.
  MachineBasicBlock *NextMBB = MBB.getNextNode();
  bool LookPastCFI = Fn->getSubtarget<MipsSubtarget>().isR3000A() &&
                     (!Slot.isTerminator() ||
                      (std::next(SlotI) == MBB.end() && NextMBB &&
                       !NextMBB->isBeginSection()));
  SmallVector<MachineInstr *, 4> PassedCFI;

  if (!searchRange(MBB, ++SlotI.getReverse(), MBB.rend(), BranchInfo, RegDU,
                   MemDU, Slot, Filler, nullptr,
                   LookPastCFI ? &PassedCFI : nullptr)) {
    LLVM_DEBUG(dbgs() << DEBUG_TYPE ": could not find instruction for delay "
                                    "slot using backwards search.\n");
    return false;
  }

  MBB.splice(std::next(SlotI), &MBB, Filler.getReverse());
  MIBundleBuilder(MBB, SlotI, std::next(SlotI, 2));

  // PassedCFI is in reverse order; each one goes before the previous.
  if (!PassedCFI.empty()) {
    MachineBasicBlock *Dest = Slot.isTerminator() ? NextMBB : &MBB;
    MachineBasicBlock::iterator Pos =
        Slot.isTerminator() ? NextMBB->begin() : std::next(SlotI);
    for (MachineInstr *CFI : PassedCFI) {
      Dest->splice(Pos, &MBB, CFI->getIterator());
      Pos = CFI->getIterator();
    }
  }
  ++UsefulSlots;
  return true;
}

bool MipsDelaySlotFiller::searchForward(
    MachineBasicBlock &MBB, Iter Slot,
    const BranchInformation &BranchInfo) const {
  // Can handle only calls.
  if (!isSearchEnabled(DisableForwardSearch,
                       MBB.getParent()->getSubtarget<MipsSubtarget>()) ||
      !Slot->isCall())
    return false;

  RegDefsUses RegDU(*MBB.getParent()->getSubtarget().getRegisterInfo());
  NoMemInstr NM;
  Iter Filler;

  RegDU.setCallerSaved(*Slot);

  if (!searchRange(MBB, std::next(Slot), MBB.end(), BranchInfo, RegDU, NM, Slot,
                   Filler)) {
    LLVM_DEBUG(dbgs() << DEBUG_TYPE ": could not find instruction for delay "
                                    "slot using forwards search.\n");
    return false;
  }

  MBB.splice(std::next(Slot), &MBB, Filler);
  MIBundleBuilder(MBB, Slot, std::next(Slot, 2));
  ++UsefulSlots;
  return true;
}

bool MipsDelaySlotFiller::searchSuccBBs(
    MachineBasicBlock &MBB, Iter Slot,
    const BranchInformation &BranchInfo) const {
  // What is live into the other successors is only known with liveness.
  if (!isSearchEnabled(DisableSuccBBSearch,
                       MBB.getParent()->getSubtarget<MipsSubtarget>()) ||
      !MBB.getParent()->getProperties().hasTracksLiveness())
    return false;

  // Upstream tries the most likely successor only. On the R3000A, the other
  // one is tried too when that fails, as GCC fills from the branch target or
  // from the fall-through path.
  SmallVector<MachineBasicBlock *, 2> SuccBBs = selectSuccBBs(MBB);
  if (!MBB.getParent()->getSubtarget<MipsSubtarget>().isR3000A() &&
      SuccBBs.size() > 1)
    SuccBBs.resize(1);
  for (MachineBasicBlock *SuccBB : SuccBBs)
    if (searchSuccBB(MBB, SuccBB, Slot, BranchInfo))
      return true;
  return false;
}

bool MipsDelaySlotFiller::searchSuccBB(
    MachineBasicBlock &MBB, MachineBasicBlock *SuccBB, Iter Slot,
    const BranchInformation &BranchInfo) const {
  RegDefsUses RegDU(*MBB.getParent()->getSubtarget().getRegisterInfo());
  bool HasMultipleSuccs = false;
  BB2BrMap BrMap;
  std::unique_ptr<InspectMemInstr> IM;
  Iter Filler;
  auto *Fn = MBB.getParent();

  // Iterate over SuccBB's predecessor list.
  for (MachineBasicBlock *Pred : SuccBB->predecessors())
    if (!examinePred(*Pred, *SuccBB, RegDU, HasMultipleSuccs, BrMap))
      return false;

  // Do not allow moving instructions which have unallocatable register operands
  // across basic block boundaries.
  RegDU.setUnallocatableRegs(*Fn,
                             Fn->getSubtarget<MipsSubtarget>().isR3000A());

  // Only allow moving loads from stack or constants if any of the SuccBB's
  // predecessors have multiple successors.
  if (HasMultipleSuccs) {
    IM.reset(new LoadFromStackOrConst(
        Fn->getSubtarget<MipsSubtarget>().isR3000A()));
  } else {
    const MachineFrameInfo &MFI = Fn->getFrameInfo();
    IM.reset(new MemDefsUses(&MFI));
  }

  // On MIPS I, a load moved into the slots is followed by what stays first in
  // SuccBB, or, after a conditional branch, by the first instruction of its
  // other successor. A load after a call that falls into SuccBB is followed
  // by the copy appended there. Branch expansion does not look into delay
  // slots, so these must be checked here.
  const MipsSubtarget &STI = Fn->getSubtarget<MipsSubtarget>();
  const MipsInstrInfo &TII = *STI.getInstrInfo();
  auto LoadDelayHazard = [&](const MachineInstr &Candidate) {
    if (!STI.hasLoadDelaySlots())
      return false;
    auto Unsafe = [&](const MachineInstr *Next, const MachineInstr &Load) {
      return TII.HasLoadDelaySlot(Load) &&
             (!Next || !TII.SafeInLoadDelaySlot(*Next, Load));
    };
    if (Unsafe(getFirstExecutedInstrWithout(SuccBB, Candidate), Candidate))
      return true;
    for (const auto &[Pred, Br] : BrMap) {
      if (!Br) {
        auto Last = Pred->getLastNonDebugInstr();
        if (Last != Pred->end() && Last->isBundledWithSucc() &&
            Unsafe(&Candidate, *std::next(Last.getInstrIterator())))
          return true;
        continue;
      }
      if (Br->isUnconditionalBranch())
        continue;
      for (const MachineBasicBlock *S : Pred->successors())
        if (S != SuccBB && Unsafe(getFirstExecutedInstr(S), Candidate))
          return true;
    }
    return false;
  };

  if (!searchRange(MBB, SuccBB->begin(), SuccBB->end(), BranchInfo, RegDU, *IM,
                   Slot, Filler, LoadDelayHazard))
    return false;

  insertDelayFiller(Filler, BrMap);
  addLiveInRegs(Filler, *SuccBB);
  Filler->eraseFromParent();

  return true;
}

SmallVector<MachineBasicBlock *, 2>
MipsDelaySlotFiller::selectSuccBBs(MachineBasicBlock &B) const {
  // The successors with the largest edge weight first. A landing pad ends the
  // list: upstream gives up if the likeliest successor is one.
  auto &Prob = getAnalysis<MachineBranchProbabilityInfoWrapperPass>().getMBPI();
  SmallVector<MachineBasicBlock *, 2> Succs(B.successors());
  llvm::stable_sort(Succs, [&](const MachineBasicBlock *Dst0,
                               const MachineBasicBlock *Dst1) {
    return Prob.getEdgeProbability(&B, Dst0) >
           Prob.getEdgeProbability(&B, Dst1);
  });
  auto *EHPad = llvm::find_if(
      Succs, [](const MachineBasicBlock *S) { return S->isEHPad(); });
  Succs.erase(EHPad, Succs.end());
  return Succs;
}

std::pair<MipsInstrInfo::BranchType, MachineInstr *>
MipsDelaySlotFiller::getBranch(MachineBasicBlock &MBB,
                               const MachineBasicBlock &Dst) const {
  const MipsInstrInfo *TII =
      MBB.getParent()->getSubtarget<MipsSubtarget>().getInstrInfo();
  MachineBasicBlock *TrueBB = nullptr, *FalseBB = nullptr;
  SmallVector<MachineInstr*, 2> BranchInstrs;
  SmallVector<MachineOperand, 2> Cond;

  MipsInstrInfo::BranchType R =
      TII->analyzeBranch(MBB, TrueBB, FalseBB, Cond, false, BranchInstrs);

  if ((R == MipsInstrInfo::BT_None) || (R == MipsInstrInfo::BT_NoBranch))
    return std::make_pair(R, nullptr);

  if (R != MipsInstrInfo::BT_CondUncond) {
    if (!hasUnoccupiedSlot(BranchInstrs[0]))
      return std::make_pair(MipsInstrInfo::BT_None, nullptr);

    assert(((R != MipsInstrInfo::BT_Uncond) || (TrueBB == &Dst)));

    return std::make_pair(R, BranchInstrs[0]);
  }

  assert((TrueBB == &Dst) || (FalseBB == &Dst));

  // Examine the conditional branch. See if its slot is occupied.
  if (hasUnoccupiedSlot(BranchInstrs[0]))
    return std::make_pair(MipsInstrInfo::BT_Cond, BranchInstrs[0]);

  // If that fails, try the unconditional branch.
  if (hasUnoccupiedSlot(BranchInstrs[1]) && (FalseBB == &Dst))
    return std::make_pair(MipsInstrInfo::BT_Uncond, BranchInstrs[1]);

  return std::make_pair(MipsInstrInfo::BT_None, nullptr);
}

bool MipsDelaySlotFiller::examinePred(MachineBasicBlock &Pred,
                                      const MachineBasicBlock &Succ,
                                      RegDefsUses &RegDU,
                                      bool &HasMultipleSuccs,
                                      BB2BrMap &BrMap) const {
  std::pair<MipsInstrInfo::BranchType, MachineInstr *> P =
      getBranch(Pred, Succ);

  // Return if either getBranch wasn't able to analyze the branches or there
  // were no branches with unoccupied slots.
  if (P.first == MipsInstrInfo::BT_None)
    return false;

  if ((P.first != MipsInstrInfo::BT_Uncond) &&
      (P.first != MipsInstrInfo::BT_NoBranch)) {
    HasMultipleSuccs = true;
    RegDU.addLiveOut(Pred, Succ);
  }

  BrMap[&Pred] = P.second;
  return true;
}

bool MipsDelaySlotFiller::delayHasHazard(const MipsSubtarget &STI,
                                         const MachineInstr &Candidate,
                                         const BranchInformation &BranchInfo,
                                         RegDefsUses &RegDU,
                                         InspectMemInstr &IM) const {
  assert(!Candidate.isKill() &&
         "KILL instructions should have been eliminated at this point.");

  bool HasHazard = Candidate.isImplicitDef();

  // "GTE instructions and functions should not be used in delay slots of
  // jumps and branches" (psx-spx, GTE Load Delay Slots).
  if (STI.hasGTE() && MipsGTE::isCOP2(Candidate.getOpcode()))
    return true;

  HasHazard |= IM.hasHazard(Candidate);
  HasHazard |= RegDU.update(Candidate, 0, Candidate.getNumOperands());

  // This only matters for MIPS1 and only if we do not have a hazard already
  if (STI.hasLoadDelaySlots() && !HasHazard) {
    const MipsInstrInfo *TII = STI.getInstrInfo();

    if (exposesPredDelaySlotLoad(Candidate, *TII))
      return true;
    const bool HasLoadDelaySlot = TII->HasLoadDelaySlot(Candidate);

    // We only need to act if the candidate is having a load delay slot
    if (HasLoadDelaySlot) {
      // We have no branch so we can not determine a hazard
      // Assume the worst
      if (!BranchInfo.hasBranchInstr()) {
        return true;
      }

      // Being an indirect branch means we can not tell if we are a hazard
      // Assume the worst
      if (BranchInfo.isIndirectBranch()) {
        return true;
      }

      // If this is a direct branch we should find a MBB operand for the jump
      // target
      const MachineBasicBlock *TargetMBB = BranchInfo.getBranchTarget();
      const MachineInstr *BranchTargetInstr =
          TargetMBB ? getFirstExecutedInstr(TargetMBB) : nullptr;
      if (!BranchTargetInstr) {
        return true;
      }

      bool HasNewHazard =
          !TII->SafeInLoadDelaySlot(*BranchTargetInstr, Candidate);
      // If the branch is unconditional then we do not need to bother to check
      // the next instruction after the branch
      if (!BranchInfo.isUnconditionalBranch()) {
        // We are a conditional branch so we should have an `else` branch
        if (BranchInfo.hasBranchElseInstr()) {
          HasNewHazard |= !TII->SafeInLoadDelaySlot(
              *BranchInfo.getBranchElseInstr(), Candidate);
        } else {
          // Without the `else` branch we need to assume the worst
          HasNewHazard = true;
        }
      }
      return HasNewHazard;
    }
  }

  return HasHazard;
}

bool MipsDelaySlotFiller::terminateSearch(const MachineInstr &Candidate) const {
  return (Candidate.isTerminator() || Candidate.isCall() ||
          Candidate.isPosition() || Candidate.isInlineAsm() ||
          Candidate.hasUnmodeledSideEffects());
}

/// createMipsDelaySlotFillerPass - Returns a pass that fills in delay
/// slots in Mips MachineFunctions
FunctionPass *llvm::createMipsDelaySlotFillerPass() {
  return new MipsDelaySlotFiller();
}
