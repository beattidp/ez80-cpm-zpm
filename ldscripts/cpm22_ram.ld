/*
 * CP/M 2.2 (60K) Z80-Mode RAM Linker Script for eZ80F91 (ez80f91_zdots)
 *
 * Physical CS1 SRAM: 0x800000 - 0x87FFFF (512 KB).
 * Z80 64 KB bank (MBASE = 0x80): 0x800000 - 0x80FFFF.
 *
 * - .text.startup runs in ADL=1 at 0x810000 (SmartCable entry point),
 *   backups CCP+BDOS to 0x811000, sets MBASE=0x80 and SPS, and jumps via
 *   jp.sis into Z80 mode at BOOT (0xEA00).
 * - .text.cpm22 (CCP + BDOS) has VMA 0xD400..0xE9FF, LMA 0x80D400..0x80E9FF.
 * - .text.bios.jump + .text.z80 + .rodata + .data + .bss have VMA 0xEA00..0xFFFF
 *   and LMA 0x80EA00..0x80FFFF.
 */

OUTPUT_FORMAT("elf32-ez80")
OUTPUT_ARCH(ez80)
ENTRY(_start)

MEMORY
{
  LOAD_RAM_LOW  (rwx) : ORIGIN = 0x800000, LENGTH = 0x010000
  LOAD_RAM_HIGH (rwx) : ORIGIN = 0x810000, LENGTH = 0x010000
}

SECTIONS
{
  .text.startup 0x810000 :
  {
    *(.text.startup*)
    . = ALIGN(4);
  } > LOAD_RAM_HIGH

  .text.cpm22 0xD400 : AT(0x80D400)
  {
    *(.text.cpm22*)
  }

  .text.z80 0xEA00 : AT(0x80EA00)
  {
    *(.text.bios.jump*)
    *(.text.z80*)
    *(.text*)
  }

  .rodata (ADDR(.text.z80) + SIZEOF(.text.z80)) : AT(LOADADDR(.text.z80) + SIZEOF(.text.z80))
  {
    *(.rodata*)
  }

  .data (ADDR(.rodata) + SIZEOF(.rodata)) : AT(LOADADDR(.rodata) + SIZEOF(.rodata))
  {
    __data_start = .;
    *(.data*)
    __data_end = .;
  }

  .bss (ADDR(.data) + SIZEOF(.data)) (NOLOAD) :
  {
    __bss_start = .;
    *(.bss*)
    *(COMMON)
    __bss_end = .;
    ASSERT(. <= 0x10000, "BIOS + SD driver exceeded 64 KB Z80 bank");
  }

  __z80_stack_top = 0x0100;
  __adl_stack_top = 0x81FFFC;
  __ccp_backup_addr = 0x811000;
}
