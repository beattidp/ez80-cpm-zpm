/*
 * eZ80F91 CP/M 2.2 Phase 0 Startup Stub
 *
 * - _start runs in ADL=1 at 0x810000 (CS1 SRAM bank 0x81).
 * - Disables WDT, sets MBASE=0x80, sets 16-bit SPS, and enters Z80 mode
 *   at bios_boot_stub (0xEA00).
 */

	.file	"startup.s"
	.gas
	.cpu	eZ80F91

	.equ	WDT_CTL,	0x93

	.section .text.startup,"ax",@progbits
	.assume	adl=1
	.globl	_start
	.type	_start, @function
_start:
	di

	/* Disable Watchdog Timer */
	xor	a, a
	out0	(WDT_CTL), a

	/* Set Z80 64 KB bank (MBASE = 0x80 -> 0x800000..0x80FFFF) */
	ld	a, 0x80
	ld	mb, a

	/* Set 16-bit Z80 stack pointer (SPS) and enter Z80 mode */
	ld.sis	sp, __z80_stack_top
	jp.sis	bios_boot_stub
	.size	_start, .-_start

	.section .text.z80,"ax",@progbits
	.assume	adl=0
	.globl	bios_boot_stub
	.type	bios_boot_stub, @function
bios_boot_stub:
	call	sd_gpio_init
	call	sd_init_card
.Lhalt:
	halt
	jr	.Lhalt
	.size	bios_boot_stub, .-bios_boot_stub
