/*
 * eZ80F91 CP/M 2.2 Startup & Warm-Boot CCP Restore (ADL = 1 at 0x810000)
 */

	.file	"startup.s"
	.gas
	.cpu	eZ80F91

	.equ	WDT_CTL,	0x93
	.equ	CPM22_LMA,	0x80D400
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

	/* Set 24-bit ADL stack pointer in bank 0x81 */
	ld	sp, __adl_stack_top

	/* Save clean CCP+BDOS image (0x80D400 -> 0x811000) for WBOOT */
	ld	hl, CPM22_LMA
	ld	de, __ccp_backup_addr
	ld	bc, CPM22_SIZE
	ldir

	/* Set Z80 64 KB bank (MBASE = 0x80 -> 0x800000..0x80FFFF) */
	ld	a, 0x80
	ld	mb, a

	/* Set 16-bit Z80 stack pointer (SPS) and enter Z80 mode at BOOT */
	ld.sis	sp, __z80_stack_top
	jp.sis	BOOT
	.size	_start, .-_start

/* ============================================================================
 * wboot_restore_ccp_adl: Restore clean CCP+BDOS from 0x811000 -> 0x80D400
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
