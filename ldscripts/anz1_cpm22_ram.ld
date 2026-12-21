/*
 * CP/M 2.2 (60K) Z80-Mode RAM Linker Script for Anz1 rev1.0
 *
 * External CS0 SRAM: 0x000000 - 0x01FFFF (128 KiB, portable to eZ80L92).
 * Z80 64 KB bank (MBASE = 0x00): 0x000000 - 0x00FFFF.
 *
 * - .text.startup runs in ADL=1 at 0x010000 (SmartCable / Stage-2 entry),
 *   disables CPLD Boot ROM (MOD4_OPREG <- 0x02), backs up CCP+BDOS to
 *   0x011000, sets MBASE=0x00 and SPS, and jumps via jp.sis to BOOT (0xEA00).
 * - .text.cpm22 (CCP + BDOS) has VMA 0xD400..0xE9FF, LMA 0x00D400..0x00E9FF.
 * - .text.bios.jump + .text.z80 + .rodata + .data + .bss have VMA 0xEA00..0xFFFF
 *   and LMA 0x00EA00..0x00FFFF.
 */

OUTPUT_FORMAT("elf32-ez80")
OUTPUT_ARCH(ez80)
ENTRY(_start)

MEMORY
{
  LOAD_RAM_LOW  (rwx) : ORIGIN = 0x000000, LENGTH = 0x010000
  LOAD_RAM_HIGH (rwx) : ORIGIN = 0x010000, LENGTH = 0x010000
}

SECTIONS
{
  .text.startup 0x010000 :
  {
    *(.text.startup*)
    . = ALIGN(4);
  } > LOAD_RAM_HIGH

  .text.cpm22 0xD400 : AT(0x00D400)
  {
    *(.text.cpm22*)
  }

  .text.z80 0xEA00 : AT(0x00EA00)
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
    ASSERT(. <= 0x10000, "BIOS + M25PE80 driver exceeded 64 KB Z80 bank");
  }

  __z80_stack_top = 0x0100;
  __adl_stack_top = 0x01FFFC;
  __ccp_backup_addr = 0x011000;
}
