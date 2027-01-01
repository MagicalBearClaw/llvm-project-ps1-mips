# Integrated assembler: gas compatibility on psx

PS1 assembly is written for GNU as. On the psx triple the integrated assembler
follows gas where LLVM's behaviour would reject or change that code. Other
triples keep LLVM's behaviour. Hazard padding under `.set reorder` is covered
in [hazards.md](hazards.md), and section defaults in MIC-134's tests
(`llvm/test/MC/Mips/ps1/embedded-elf-sections.s`).

## GTE commands by name (MIC-43)

With the `gte` feature the assembler accepts `rtps`, `mvmva 1, 0, 0, 3, 0`
and the other GTE commands, as the SDK's `cop2` words. See [gte.md](gte.md).

## Macro arguments (MIC-149)

gas splits macro arguments at every comma. Parentheses only stop a space from
ending an argument, gas drops spaces inside them, and they need not balance
within one argument. LLVM keeps a comma inside parentheses in the argument,
keeps the spaces, and rejects unbalanced parentheses.

PSn00bSDK's GTE macros depend on gas's rule. `nMVMVA(1, 0, 3, 3, 0)` passes
the arguments `(1`, `0`, `3`, `3` and `0)`, and the stray parentheses balance
in the macro's expression:

```
cop2 0x0400012|((1<<19)|(0<<17)|(3<<15)|(3<<13)|(0)<<10)
```

| Invocation        | gas and psx       | Other triples          |
|-------------------|-------------------|------------------------|
| `A(1, 2, 3)`      | `(1`, `2`, `3)`   | `(1, 2, 3)`            |
| `A ( 1 + 2 ),3,4` | `(1+2)`, `3`, `4` | `( 1 + 2 )`, `3`, `4`  |

`MCAsmInfo::GasMacroArgParens` selects gas's rule; `MipsELFMCAsmInfo` sets it
for psx. With it, all 19 of PSn00bSDK v0.24's `.s` files assemble to the
same section contents as GNU as 2.47 (`mipsel-none-elf-as -march=r3000 -G0`;
`-G0` is the psx default, while gas defaults to `-G8` and would reach small
`.comm` symbols through `$gp`).

Test: [macro-args-gas-parity.s](../../llvm/test/MC/Mips/ps1/macro-args-gas-parity.s).
