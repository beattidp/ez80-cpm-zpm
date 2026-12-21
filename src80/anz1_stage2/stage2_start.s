/*
 * Anz1 rev1.0 Stage-2 Multi-OS Boot Selector Startup (0x000100)
 *
 * - _start starts with DI + JP.LIL _start_adl so entry works identically
 *   from Stage-1 bootsector.s (ADL=0) or ZDI SmartCable (ADL=1).
 * - Uses only external CS0 SRAM (0x000000..0x01FFFF) for eZ80L92 portability.
 */

	.file	"stage2_start.s"
	.gas
	.cpu	eZ80F92

	.equ	WDT_CTL,	0x93
	.equ	MOD4_OPREG,	0x04
	.equ	OPREG_ROM_DIS,	0x02

	.section .text.stage2_start,"ax",@progbits
	.assume	adl=1
	.globl	_start
	.type	_start, @function
_start:
	di
	/* jp.lil _start_adl: enters 24-bit ADL mode cleanly from ADL=0 or ADL=1 */
	.byte	0x5B, 0xC3
	.dw24	_start_adl

_start_adl:
	/* Disable Watchdog Timer */
	xor	a, a
	out0	(WDT_CTL), a

	/* Disable XC9572XL CPLD Boot ROM so 0x0000..0x007F maps to SRAM */
	ld	a, OPREG_ROM_DIS
	out0	(MOD4_OPREG), a

	/* Set 24-bit ADL stack pointer at top of external CS0 SRAM */
	ld	sp, 0x01FFFC

	/* Zero-initialize .bss */
	ld	hl, __bss_start
	ld	bc, __bss_len
	ld	a, b
	or	a, c
	jr	z, .Lbss_done
	ld	(hl), 0
	dec	bc
	ld	a, b
	or	a, c
	jr	z, .Lbss_done
	ld	de, __bss_start + 1
	ldir
.Lbss_done:

	/* Enter Z80 mode with MBASE = 0x00 */
	xor	a, a
	ld	mb, a
	ld.sis	sp, 0x4000
	jp.sis	stage2_main
	.size	_start, .-_start

/* ============================================================================
 * stage2_copy_256_adl: Copy 256 B from stage2_page_buf to 24-bit (stage2_dst_ptr)
 *   Advances stage2_dst_ptr by 256. Called via CALL.LIL from Z80 mode.
 * ============================================================================ */
	.globl	stage2_copy_256_adl
	.type	stage2_copy_256_adl, @function
stage2_copy_256_adl:
	push	hl
	push	de
	push	bc
	ld	hl, stage2_page_buf
	ld	de, (stage2_dst_ptr)
	ld	bc, 256
	ldir
	ld	(stage2_dst_ptr), de
	pop	bc
	pop	de
	pop	hl
	ret.l
	.size	stage2_copy_256_adl, .-stage2_copy_256_adl

/* ============================================================================
 * stage2_jump_adl: Transfer control in ADL=1 to 24-bit (stage2_entry_ptr)
 * ============================================================================ */
	.globl	stage2_jump_adl
	.type	stage2_jump_adl, @function
stage2_jump_adl:
	ld	hl, (stage2_entry_ptr)
	jp	(hl)
	.size	stage2_jump_adl, .-stage2_jump_adl
