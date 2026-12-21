/*
 * Anz1 rev1.0 Stage-2 Multi-OS Boot Selector Linker Script
 *
 * Resides at 0x000100..0x003EFF in external CS0 SRAM (safely below LS-DOS
 * IPL at 0x4300, CP/M 2.2 at 0xD400, Stage-1 at 0xE000, and high-bank
 * startup stub at 0x010000).
 *
 * Entry point _start handles both Z80 mode (from Stage-1 bootsector.s) and
 * ADL=1 mode (from ZDI SmartCable) via jp.lil _start_adl.
 */

OUTPUT_FORMAT("elf32-ez80")
OUTPUT_ARCH(ez80)
ENTRY(_start)

MEMORY
{
  RAM (rwx) : ORIGIN = 0x000100, LENGTH = 0x3E00
}

SECTIONS
{
  .text.stage2_start 0x000100 :
  {
    *(.text.stage2_start*)
    . = ALIGN(4);
  } > RAM

  .text.z80 :
  {
    *(.text.z80*)
    *(.text*)
  } > RAM

  .rodata :
  {
    *(.rodata*)
  } > RAM

  .data :
  {
    __data_start = .;
    *(.data*)
    __data_end = .;
  } > RAM

  .bss (NOLOAD) :
  {
    __bss_start = .;
    *(.bss*)
    *(COMMON)
    __bss_end = .;
    __bss_len = __bss_end - __bss_start;
    ASSERT(. <= 0x3F00, "Stage-2 exceeded 0x0100..0x3EFF SRAM window");
  } > RAM
}
