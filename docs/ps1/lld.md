# lld and nugget's linker scripts

How this fork's lld links PS1 programs with nugget's linker scripts, compared
with GNU ld 2.47 (nugget's `mipsel-none-elf` binutils). nugget links with:

```
-T nooverlay.ld -T ps-exe.ld -static --gc-sections --oformat=elf32-littlemips
```

or with `cpe.ld` in place of `ps-exe.ld`, and an overlay script in place of
`nooverlay.ld`. The tests in `lld/test/ELF/psx/` use unchanged copies of the
scripts, from nugget `0407fbaf`.

## Result

Linked from the same objects, lld and GNU ld agree on every section address,
load address and symbol value, and on what `--gc-sections` removes, for
`ps-exe.ld`, `cpe.ld` and a Psy-Q style overlay script. The PS-X EXE header is
identical. The remaining differences are listed below.

The tests assemble their inputs with clang's integrated assembler. For psx it
follows gas's embedded-ELF section rules (MIC-134): `.reginfo` is not loaded,
and `.text`, `.data` and `.bss` get only the alignment their contents need
(`.text` at least 4), not 16. clang objects therefore lay out like gas objects.
`llvm/test/MC/Mips/ps1/embedded-elf-sections.s` covers this.

## Fixed in lld (MIC-27)

These are generic lld changes, each with a test under `lld/test/ELF/`.

| GNU ld behaviour | lld before | Test |
|---|---|---|
| `--oformat` wins over a script's `OUTPUT_FORMAT`. nugget's scripts say `OUTPUT_FORMAT("binary")`, and nugget passes `--oformat=elf32-littlemips` to get an ELF. | The script won: lld wrote a raw binary. | `linkerscript/output-format-oformat-elf.s` |
| `OVERLAY start : NOCROSSREFS AT(lma) SUBALIGN(n)`. PS1 overlay scripts use `SUBALIGN(4)`. | Parse error. | `linkerscript/overlay-subalign.test` |
| A section in an `OVERLAY` takes any output section command (`sym = .;`, `. = ALIGN(4);`, `BYTE`, ...) and `=fill`. PS1 overlay scripts end each overlay with `__ovlN_end = .;`. | Only input section descriptions. | `linkerscript/overlay-commands.test` |
| Each section in an `OVERLAY` gets `__load_start_<name>` and `__load_stop_<name>` (its load address and end), provided when referenced. `<name>` drops characters that cannot appear in a C identifier. Overlay loaders copy each overlay in with them. | Undefined symbols. | `linkerscript/overlay-load-symbols.test` |
| A section with an explicit address moves its memory region's current position to that address, even backwards. PS1 overlay scripts come first and put `OVERLAY` at `__bss_end`; `ps-exe.ld`'s `.text` then has an explicit address in the same region. | The position only moved forward: `.rodata` went after the overlays, and the link did not converge. | `linkerscript/memory-region-rewind.test` |
| The merged `.reginfo` is loaded only if an input `.reginfo` is. gas for embedded targets does not load it. Without `SHF_ALLOC` there is no `PT_MIPS_REGINFO`. | Always loaded: 24 bytes in RAM, `.data` moved. | `mips-reginfo-flags.test` |
| A static, non-PIC link that uses neither the GOT nor `$gp` has no `.got`, and `ri_gp_value` is 0. nugget's scripts keep `.got` in `.data`. | An 8-byte header, aligned to 16: `.data` grew and a CPE's size field changed. | `mips-got-unused.s` |
| Objects from mips*-elf GCC toolchains (nugget's GCC 16.2, PSn00bSDK) list `STT_FILE` and static symbols after `.symtab`'s `sh_info`, mixed with the globals: BFD's IRIX-compatible vectors (`elf32-littlemips`) count only section symbols as local when sorting. Their bindings are read one by one, so they stay local (MIC-166). | `symbol (N) has invalid binding: 0` for every GCC-built object, and two files' `static` functions of the same name clashed as duplicates. lld now copies such an EM_MIPS symbol table with the locals first and remaps the file's symbol indices; other machines keep the error. | `mips-irix-local-after-sh-info.test` |

`--print-memory-usage` reports the highest position a region reached. GNU ld
reports the position after the last section, which under-reports when a
region moves backwards.

## Remaining differences

| Difference | Effect | Ticket |
|---|---|---|
| A `.got` header (8 bytes) stays in a static link that uses `$gp` without GOT entries: gp-relative relocations, or references to `_gp`, `_gp_disp` or `__gnu_local_gp`. lld places `_gp` relative to it. GNU ld has no `.got` then. | None without `$gp`. Matters for `-G8`. | MIC-51 |
| `_gp` is always in the symbol table, with the value 0 when nothing uses `$gp`. | No bytes in the image. | — |
| With no `AT`, GNU ld uses an explicit address as the LMA. lld keeps the previous section's LMA offset within a region. | Not hit by nugget's scripts. | MIC-136 |
| lld fills gaps between code sections with `sigrie 1` (`0x04170001`); GNU ld writes zeros. | Never executed. On the R3000A it raises a Reserved Instruction exception. Kept. | — |
| GNU ld reads a fill such as `=0x11` as the byte string `11`; lld reads it as the 32-bit value `0x00000011`. | nugget's fill, `0x50414444` ("PADD"), is 4 bytes and comes out the same. | — |
| lld keeps empty output sections that only assign symbols (`.scratchpad`) and the non-loaded `.pdr`. | No bytes in the image. | — |
| Some script symbols are absolute in one linker and section-relative in the other (`nm` shows `A` against `R`/`D`/`T`). | Same values. | — |
| lld aligns segments in the file to 64 KiB, GNU ld to 4 KiB. | ELF file offsets only; images are built from load addresses. | — |
| The `.reginfo` register masks differ: clang counts `$zero`, gas does not, and gas counts `$gp` for address loads it could have made `$gp`-relative under its default `-G 8`. gas writes entry size 1, clang 24. | `.reginfo` is not loaded and nothing on the PS1 reads it. | — |

## Testing lld

Most upstream lld linker-script tests need the X86 backend. To run the whole
lld suite, configure the worktree with `-DLLVM_TARGETS_TO_BUILD="Mips;X86"`,
then:

```
python build\bin\llvm-lit.py build\tools\lld\test
```

Build `llvm-cvtres` and `dsymutil` too: one COFF test and four MachO tests
call them.
