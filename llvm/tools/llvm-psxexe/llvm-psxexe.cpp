//===- llvm-psxexe.cpp - Convert a linked ELF into a PS-X EXE -------------===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// Writes a PS-X EXE, the PlayStation's executable format: a 2048-byte header
// followed by one image that the BIOS copies to the destination address.
//
//   000h  "PS-X EXE"
//   010h  initial PC                  ELF entry point, or --pc
//   014h  initial GP                  0, or --gp
//   018h  destination address         lowest load address of the image
//   01Ch  image size                  a multiple of 800h
//   020h  data start, size            0 (unused by the BIOS)
//   028h  BSS start, size             0, or __bss_start/__bss_end with --bss
//   030h  initial SP base             _sp, else __sp, else 0, or --sp
//   034h  initial SP offset           0, or --sp-offset
//   04Ch  region marker               none, or --region
//
// The image is every loaded section with contents, placed at its load address
// (LMA), with gaps and the tail up to a multiple of 800h zero-filled. The
// defaults reproduce the header nugget's ps-exe.ld builds, so for an ELF linked
// with that script the output is byte-for-byte what `objcopy -O binary` gives;
// the script's own .PSX_EXE_Header section is not part of the image.
//
// Reference: https://psx-spx.consoledev.net/cdromfileformats/
//
//===----------------------------------------------------------------------===//

#include "llvm/ADT/STLExtras.h"
#include "llvm/ADT/StringRef.h"
#include "llvm/BinaryFormat/ELF.h"
#include "llvm/Object/ELFObjectFile.h"
#include "llvm/Object/ObjectFile.h"
#include "llvm/Support/CommandLine.h"
#include "llvm/Support/Endian.h"
#include "llvm/Support/Error.h"
#include "llvm/Support/FileOutputBuffer.h"
#include "llvm/Support/InitLLVM.h"
#include "llvm/Support/MathExtras.h"
#include "llvm/Support/WithColor.h"
#include <optional>

using namespace llvm;
using namespace llvm::object;

namespace {

cl::OptionCategory Category("llvm-psxexe options");

cl::opt<std::string> InputFile(cl::Positional, cl::Required,
                               cl::desc("<input ELF>"), cl::cat(Category));
cl::opt<std::string> OutputFile("o", cl::Required, cl::value_desc("file"),
                                cl::desc("Write the PS-X EXE to <file>"),
                                cl::cat(Category));
cl::opt<std::string> PCOpt("pc", cl::value_desc("address"),
                           cl::desc("Initial PC (default: the ELF entry point)"),
                           cl::cat(Category));
cl::opt<std::string> GPOpt("gp", cl::value_desc("value"),
                           cl::desc("Initial $gp (default: 0)"),
                           cl::cat(Category));
cl::opt<std::string>
    SPOpt("sp", cl::value_desc("address"),
          cl::desc("Initial $sp/$fp base (default: the value of _sp, else "
                   "__sp, else 0, which keeps the caller's stack)"),
          cl::cat(Category));
cl::opt<std::string> SPOffsetOpt("sp-offset", cl::value_desc("value"),
                                 cl::desc("Added to the $sp/$fp base by the "
                                          "BIOS (default: 0)"),
                                 cl::cat(Category));
cl::opt<bool>
    BSSOpt("bss",
           cl::desc("Fill the BSS fields from __bss_start and __bss_end. The "
                    "BIOS then zero-fills that range before it jumps to the "
                    "entry point (default: leave them 0, as nugget does)"),
           cl::cat(Category));

enum class Region { None, Japan, NorthAmerica, Europe };
cl::opt<Region> RegionOpt(
    "region", cl::desc("Region marker at 04Ch (the BIOS does not check it)"),
    cl::values(clEnumValN(Region::None, "none", "No marker (default)"),
               clEnumValN(Region::Japan, "jp", "Japan"),
               clEnumValN(Region::NorthAmerica, "na", "North America"),
               clEnumValN(Region::Europe, "eu", "Europe")),
    cl::init(Region::None), cl::cat(Category));

cl::list<std::string>
    RemoveSections("remove-section", cl::value_desc("section"),
                   cl::desc("Leave <section> out of the image, as nugget does "
                            "for overlays with objcopy -R"),
                   cl::cat(Category));
cl::alias RemoveSectionsShort("R", cl::aliasopt(RemoveSections),
                              cl::desc("Alias for --remove-section"),
                              cl::NotHidden, cl::Prefix);

constexpr uint32_t HeaderSize = 0x800;
// The linker-script header that nugget's ps-exe.ld emits. It sits right before
// the image and is replaced by the header written here.
constexpr StringLiteral ScriptHeaderSection = ".PSX_EXE_Header";

} // namespace

[[noreturn]] static void fail(const Twine &Msg) {
  WithColor::error(errs(), "llvm-psxexe") << Msg << '\n';
  exit(1);
}

static void failIfError(Error E, const Twine &Context) {
  if (E)
    fail(Context + ": " + toString(std::move(E)));
}

template <typename T> static T unwrapOrFail(Expected<T> V, const Twine &Context) {
  if (!V)
    fail(Context + ": " + toString(V.takeError()));
  return std::move(*V);
}

static std::optional<uint32_t> parseWord(const cl::opt<std::string> &Opt) {
  if (Opt.getNumOccurrences() == 0)
    return std::nullopt;
  uint64_t V;
  if (StringRef(Opt).getAsInteger(0, V) || !isUInt<32>(V))
    fail("--" + Opt.ArgStr + ": '" + Opt + "' is not a 32-bit number");
  return static_cast<uint32_t>(V);
}

static StringRef regionMarker(Region R) {
  switch (R) {
  case Region::None:
    return "";
  case Region::Japan:
    return "Sony Computer Entertainment Inc. for Japan area";
  case Region::NorthAmerica:
    return "Sony Computer Entertainment Inc. for North America area";
  case Region::Europe:
    return "Sony Computer Entertainment Inc. for Europe area";
  }
  llvm_unreachable("unknown region");
}

namespace {
struct Chunk {
  uint64_t LMA;
  ArrayRef<uint8_t> Bytes;
};

using ELFT = ELF32LE;
} // namespace

static std::optional<uint32_t> findSymbol(const ELFObjectFile<ELFT> &Obj,
                                   StringRef Name) {
  for (const ELFSymbolRef Sym : Obj.symbols()) {
    Expected<StringRef> SymName = Sym.getName();
    if (!SymName) {
      consumeError(SymName.takeError());
      continue;
    }
    Expected<uint32_t> Flags = Sym.getFlags();
    if (*SymName != Name || !Flags || (*Flags & SymbolRef::SF_Undefined)) {
      if (!Flags)
        consumeError(Flags.takeError());
      continue;
    }
    return static_cast<uint32_t>(
        unwrapOrFail(Sym.getAddress(), "symbol " + Name));
  }
  return std::nullopt;
}

// The load address of a section: its address moved by the difference between
// the physical and virtual address of the PT_LOAD segment that holds it, as
// objcopy -O binary does.
static uint64_t loadAddress(const ELFFile<ELFT> &File, const ELFT::Shdr &Sec) {
  auto Phdrs = unwrapOrFail(File.program_headers(), "program headers");
  for (const ELFT::Phdr &P : Phdrs) {
    if (P.p_type != ELF::PT_LOAD)
      continue;
    if (Sec.sh_offset >= P.p_offset &&
        Sec.sh_offset + Sec.sh_size <= P.p_offset + P.p_filesz)
      return Sec.sh_addr - P.p_vaddr + P.p_paddr;
  }
  return Sec.sh_addr;
}

int main(int argc, char **argv) {
  InitLLVM X(argc, argv);
  cl::HideUnrelatedOptions(Category);
  cl::ParseCommandLineOptions(argc, argv,
                              "Convert a linked PlayStation ELF to a PS-X EXE\n");

  OwningBinary<Binary> Bin =
      unwrapOrFail(createBinary(InputFile), "'" + InputFile + "'");
  auto *Obj = dyn_cast<ELFObjectFile<ELFT>>(Bin.getBinary());
  if (!Obj)
    fail("'" + InputFile + "': not a 32-bit little-endian ELF file");
  const ELFFile<ELFT> &File = Obj->getELFFile();
  if (File.getHeader().e_machine != ELF::EM_MIPS)
    fail("'" + InputFile + "': not a MIPS ELF file");
  if (File.getHeader().e_type != ELF::ET_EXEC)
    fail("'" + InputFile + "': not an executable; link it first");

  // Collect the image.
  std::vector<Chunk> Chunks;
  auto Sections = unwrapOrFail(File.sections(), "section headers");
  for (const ELFT::Shdr &Sec : Sections) {
    if (!(Sec.sh_flags & ELF::SHF_ALLOC) || Sec.sh_type == ELF::SHT_NOBITS ||
        Sec.sh_size == 0)
      continue;
    StringRef Name = unwrapOrFail(File.getSectionName(Sec), "section name");
    if (Name == ScriptHeaderSection || is_contained(RemoveSections, Name))
      continue;
    ArrayRef<uint8_t> Bytes =
        unwrapOrFail(File.getSectionContents(Sec), "section " + Name);
    Chunks.push_back({loadAddress(File, Sec), Bytes});
  }
  if (Chunks.empty())
    fail("'" + InputFile + "': no loaded sections with contents");

  uint64_t Start = Chunks.front().LMA, End = 0;
  for (const Chunk &C : Chunks) {
    Start = std::min(Start, C.LMA);
    End = std::max(End, C.LMA + C.Bytes.size());
  }
  uint64_t ImageSize = alignTo(End - Start, HeaderSize);
  if (!isUInt<32>(Start) || !isUInt<32>(ImageSize))
    fail("'" + InputFile + "': the image does not fit in 32-bit addresses");

  // Header fields.
  uint32_t PC = parseWord(PCOpt).value_or(File.getHeader().e_entry);
  uint32_t GP = parseWord(GPOpt).value_or(0);
  std::optional<uint32_t> SP = parseWord(SPOpt);
  if (!SP)
    SP = findSymbol(*Obj, "_sp");
  if (!SP)
    SP = findSymbol(*Obj, "__sp");
  uint32_t SPOffset = parseWord(SPOffsetOpt).value_or(0);

  uint32_t BSSStart = 0, BSSSize = 0;
  if (BSSOpt) {
    std::optional<uint32_t> B = findSymbol(*Obj, "__bss_start");
    std::optional<uint32_t> E = findSymbol(*Obj, "__bss_end");
    if (!B || !E)
      fail("--bss: '" + InputFile + "' does not define __bss_start and "
           "__bss_end");
    if (*E < *B)
      fail("--bss: __bss_end is below __bss_start");
    // The BIOS clears the range a word at a time.
    if (*B % 4 || (*E - *B) % 4)
      fail("--bss: __bss_start and the BSS size must be multiples of 4");
    BSSStart = *B;
    BSSSize = *E - *B;
  }

  // Write the file.
  std::unique_ptr<FileOutputBuffer> Out = unwrapOrFail(
      FileOutputBuffer::create(OutputFile, HeaderSize + ImageSize),
      "'" + OutputFile + "'");
  uint8_t *Buf = Out->getBufferStart();
  std::fill_n(Buf, HeaderSize + ImageSize, 0);

  auto Put = [&](uint32_t Offset, uint32_t V) {
    support::endian::write32le(Buf + Offset, V);
  };
  memcpy(Buf, "PS-X EXE", 8);
  Put(0x10, PC);
  Put(0x14, GP);
  Put(0x18, static_cast<uint32_t>(Start));
  Put(0x1c, static_cast<uint32_t>(ImageSize));
  Put(0x28, BSSStart);
  Put(0x2c, BSSSize);
  Put(0x30, SP.value_or(0));
  Put(0x34, SPOffset);
  StringRef Marker = regionMarker(RegionOpt);
  memcpy(Buf + 0x4c, Marker.data(), Marker.size());

  for (const Chunk &C : Chunks)
    memcpy(Buf + HeaderSize + (C.LMA - Start), C.Bytes.data(), C.Bytes.size());

  failIfError(Out->commit(), "'" + OutputFile + "'");
  return 0;
}
