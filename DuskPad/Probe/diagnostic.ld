/* Cemu's homebrew ELF loader places code in the HBL region. */
ENTRY(_start)
SECTIONS {
  . = 0x00802000;
  .text : { KEEP(*(.entry)) *(.text .text.*) }
  .rodata : { *(.rodata .rodata.* .sdata2 .sdata2.*) }
  .data : { *(.data .data.* .sdata .sdata.* .got .got.* .got2) }
  .bss (NOLOAD) : { *(.bss .bss.* .sbss .sbss.*) *(COMMON) }
  /DISCARD/ : { *(.eh_frame*) *(.comment) *(.note*) }
}
