/*
 * Anz1 rev1.0 CP/M 2.2 Startup & Warm-Boot CCP Restore (ADL = 1 at 0x010000)
 *
 * Strictly uses external CS0 SRAM (0x000000..0x01FFFF) so the exact same
 * binary runs on both eZ80F92/F93 bring-up boards and Flash-less eZ80L92.
 */

	.file	"anz1_startup.s"
	.gas
	.cpu	eZ80F92

	.equ	WDT_CTL,	0x93
	.equ	MOD4_OPREG,	0x04
	.equ	OPREG_ROM_DIS,	0x02
	.equ	CPM22_LMA,	0x00D400
	.equ	CPM22_SIZE,	0x1600

	.section .text.startup,"ax",@progbits
	.assume	adl=1
	.globl	_start
	.type	_start, @function
_start:
	di

	/* Disable Watchdog Timer */
	xor	a, a
	out0	(WDT_CTL), a

	/* Disable XC9572XL CPLD Boot ROM so 0x0000..0x007F maps to SRAM */
	ld	a, OPREG_ROM_DIS
	out0	(MOD4_OPREG), a

	/* Set 24-bit ADL stack pointer in upper CS0 SRAM bank */
	ld	sp, __adl_stack_top

	/* Save clean CCP+BDOS image (0x00D400 -> 0x011000) for WBOOT */
	ld	hl, CPM22_LMA
	ld	de, __ccp_backup_addr
	ld	bc, CPM22_SIZE
	ldir

	/* Set Z80 64 KB bank (MBASE = 0x00 -> 0x000000..0x00FFFF) */
	xor	a, a
	ld	mb, a

	/* Set 16-bit Z80 stack pointer (SPS) and enter Z80 mode at BOOT */
	ld.sis	sp, __z80_stack_top
	jp.sis	BOOT
	.size	_start, .-_start

/* ============================================================================
 * wboot_restore_ccp_adl: Restore clean CCP+BDOS from 0x011000 -> 0x00D400
 *   Called from Z80 mode via CALL.LIL; returns via RET.L
 * ============================================================================ */
	.globl	wboot_restore_ccp_adl
	.type	wboot_restore_ccp_adl, @function
wboot_restore_ccp_adl:
	push	hl
	push	de
	push	bc
	ld	hl, __ccp_backup_addr
	ld	de, CPM22_LMA
	ld	bc, CPM22_SIZE
	ldir
	pop	bc
	pop	de
	pop	hl
	ret.l
	.size	wboot_restore_ccp_adl, .-wboot_restore_ccp_adl
