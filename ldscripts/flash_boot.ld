/*
 * eZ80F91 On-Chip Flash Bootstrap Linker Script
 *
 * - FLASH:    256 KB internal Flash at 0x000000 - 0x03FFFF
 * - BOOT_RAM: 64 KB CS1 SRAM bank 0x82 (0x820000 - 0x82FFFF), keeping
 *             banks 0x80 and 0x81 completely free for CP/M 2.2.
 */

OUTPUT_FORMAT("elf32-ez80")
OUTPUT_ARCH(ez80)
ENTRY(_start)

MEMORY
{
  FLASH    (rx)  : ORIGIN = 0x000000, LENGTH = 0x040000
  BOOT_RAM (rwx) : ORIGIN = 0x820000, LENGTH = 0x010000
}

SECTIONS
{
  .text.flash_startup 0x000000 :
  {
    *(.text.flash_startup*)
    . = ALIGN(4);
  } > FLASH

  __z80_load_start = LOADADDR(.text.flash_startup) + SIZEOF(.text.flash_startup);

  .text.z80 0x0100 : AT(__z80_load_start)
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

  __z80_ram_start = 0x820100;
  __z80_copy_len  = (ADDR(.data) + SIZEOF(.data)) - 0x0100;

  .bss (ADDR(.data) + SIZEOF(.data)) (NOLOAD) :
  {
    __bss_start = .;
    *(.bss*)
    *(COMMON)
    __bss_end = .;
    ASSERT(. <= 0x10000, "Flash bootstrap exceeded 64 KB bank 0x82");
  }

  __bss_ram_start = 0x820000 + ADDR(.bss);
  __bss_len       = SIZEOF(.bss);
}
