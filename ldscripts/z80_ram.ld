/*
 * Hybrid Z80-mode RAM Linker Script for eZ80F91 Mini Enet Module
 *
 * Physical SRAM (CS1): 0x800000 - 0x81FFFF (128 KB).
 * Z80 64 KB bank (MBASE = 0x80): 0x800000 - 0x80FFFF.
 *
 * - .text.startup runs in ADL=1 at 0x800000 (SmartCable entry point),
 *   initializes WDT + PLL (50 MHz), sets MBASE=0x80 and SPS=0xFFFE,
 *   and transitions via jp.sis into Z80 mode at 0x0100.
 * - .text.z80, .rodata, .data, .bss have VMA in 0x0100..0xFFFF (16-bit Z80)
 *   and LMA at 0x800100..0x80FFFF so SmartCable loads them directly into RAM.
 */

OUTPUT_FORMAT("elf32-ez80")
OUTPUT_ARCH(ez80)
ENTRY(_start)

MEMORY
{
  LOAD_RAM (rwx) : ORIGIN = 0x800000, LENGTH = 0x010000
}

SECTIONS
{
  .text.startup 0x800000 :
  {
    *(.text.startup*)
    . = ALIGN(4);
    ASSERT(. <= 0x800100, ".text.startup exceeded 256 bytes");
  } > LOAD_RAM

  .text.z80 0x0100 : AT(0x800100)
  {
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
  }

  __z80_stack_top = 0xFFFE;
}
