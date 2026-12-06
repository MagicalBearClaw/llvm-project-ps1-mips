# llvm-psxexe

`llvm-psxexe` converts a linked PlayStation ELF into a PS-X EXE: a 2048-byte
header, then the program image the BIOS copies to RAM.

```
llvm-psxexe program.elf -o program.ps-exe
```

nugget builds the header inside its linker script (`ps-exe.ld`) and dumps the
result with `objcopy -O binary`. `llvm-psxexe` writes the same header from the
ELF itself, so it also works for ELFs linked with other scripts. For an ELF
linked with `ps-exe.ld`, its output is byte-for-byte the same as nugget's. The
script's own `.PSX_EXE_Header` section is skipped, not copied.

## Header

Layout from [psx-spx](https://psx-spx.consoledev.net/cdromfileformats/).
The defaults are what `ps-exe.ld` writes.

| Offset | Field | Default | Option |
|---|---|---|---|
| 000h | `"PS-X EXE"` | | |
| 010h | Initial PC | ELF entry point | `--pc` |
| 014h | Initial `$gp` | 0 | `--gp` |
| 018h | Destination address | Lowest load address of the image | |
| 01Ch | Image size | Image rounded up to a multiple of 800h | |
| 020h | Data start, size | 0 (the BIOS ignores them) | |
| 028h | BSS start, size | 0 | `--bss`: from `__bss_start`/`__bss_end` |
| 030h | Initial `$sp`/`$fp` base | `_sp`, else `__sp`, else 0 | `--sp` |
| 034h | Initial `$sp` offset | 0 | `--sp-offset` |
| 04Ch | Region marker | none | `--region=jp\|na\|eu` |

Notes:

- A `$sp` base of 0 tells the BIOS to keep the caller's stack.
- With `--bss`, the BIOS zero-fills the range a word at a time, so the start
  and size must be multiples of 4. nugget's crt0 clears BSS itself and leaves
  these fields 0.
- The BIOS does not check the region marker.

## Image

The image holds every loaded section that has contents, placed at its load
address (LMA), as `objcopy -O binary` places it:

- Gaps between sections are zero-filled, including NOBITS sections that fall
  between them.
- The end is zero-padded to a multiple of 800h.
- Trailing NOBITS sections such as `.bss`, the scratchpad and non-loaded
  sections are not part of the image.

`-R <section>` (`--remove-section`) leaves a section out, as nugget does for
overlay sections.

## Checked

- Byte-for-byte equal to GNU objcopy 2.47's output for `ps-exe.ld` links made
  by lld and by GNU ld. This includes the harness's `micro/hello`,
  `micro/smoke-asm` and `hazard/noreorder-old-value` at `-Os` and `-O2`.
  `lld/test/ELF/psx/nugget-ps-exe.test` compares it with `llvm-objcopy`.
- The converted `micro/hello` boots in PCSX-Redux and prints its expected
  output, both with the defaults and with `--bss --region=na`.
- The tests are in `llvm/test/tools/llvm-psxexe/`.

`.bin` files need no new tool: `llvm-objcopy -O binary` writes the same bytes
as GNU objcopy. `image.test` checks this against a file made by GNU objcopy.
