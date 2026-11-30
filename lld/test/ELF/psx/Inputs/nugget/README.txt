ps-exe.ld, cpe.ld and nooverlay.ld are copied unchanged from nugget
(https://github.com/pcsx-redux/nugget) at commit 0407fbaf. nugget is
MIT-licensed, (c) 2019 PCSX-Redux authors; its licence is in LICENSE.

nugget links with GNU ld as:
  -T nooverlay.ld -T ps-exe.ld -static --gc-sections --oformat=elf32-littlemips
or with an overlay script in place of nooverlay.ld.
