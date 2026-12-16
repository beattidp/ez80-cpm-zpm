/*
 * eZ80F91 On-Chip Flash Bootstrap Startup (ADL = 1 at 0x000000)
 *
 * - Runs from internal Flash on hardware reset.
 * - Programs CS1 (0x800000..0x87FFFF SRAM) and CS0 (0x400000..0x4FFFFF NOR).
 * - Copies Z80-mode bootloader + SD driver from Flash to bank 0x82 (0x820100+).
 * - Enters Z80 mode (MBASE = 0x82) at flash_boot_main.
 */

	.file	"flash_start.s"
	.gas
	.cpu	eZ80F91

	.equ	WDT_CTL,	0x93

	.section .text.flash_startup,"ax",@progbits
	.assume	adl=1
	.globl	_start
	.type	_start, @function
_start:
	di
	/* jp.lil _start_adl: enters 24-bit ADL mode cleanly from Z80 reset */
	.byte	0x5B, 0xC3
	.dw24	_start_adl

_start_adl:
	/* Disable Watchdog Timer */
	xor	a, a
	out0	(WDT_CTL), a

	/* Program CS1: 0x800000-0x87FFFF SRAM, 1 WS, eZ80 bus mode */
	ld	a, 0x80
	out0	(0xAB), a		/* CS1_LBR */
	ld	a, 0x87
	out0	(0xAC), a		/* CS1_UBR */
	ld	a, 0x02
	out0	(0xF1), a		/* CS1_BMC */
	ld	a, 0x28
	out0	(0xAD), a		/* CS1_CTL */

	/* Program CS0: 0x400000-0x4FFFFF external NOR Flash, 5 WS */
	ld	a, 0x40
	out0	(0xA8), a		/* CS0_LBR */
	ld	a, 0x4F
	out0	(0xA9), a		/* CS0_UBR */
	ld	a, 0x02
	out0	(0xF0), a		/* CS0_BMC */
	ld	a, 0xA8
	out0	(0xAA), a		/* CS0_CTL */

	/* Set 24-bit ADL stack in bank 0x82 */
	ld	sp, 0x82FFFC

	/* Copy .text.z80 + .rodata + .data from Flash to 0x820100 */
	ld	hl, __z80_load_start
	ld	de, __z80_ram_start
	ld	bc, __z80_copy_len
	ldir

	/* Zero-initialize .bss in bank 0x82 */
	ld	bc, __bss_len
	ld	a, b
	or	a, c
	jr	z, .Lbss_done
	ld	hl, __bss_ram_start
	ld	(hl), 0
	dec	bc
	ld	a, b
	or	a, c
	jr	z, .Lbss_done
	ld	de, __bss_ram_start + 1
	ldir
.Lbss_done:

	/* Enter Z80 mode in bank 0x82 */
	ld	a, 0x82
	ld	mb, a
	ld.sis	sp, 0xFFFE
	jp.sis	flash_boot_main
	.size	_start, .-_start

/* ============================================================================
 * flash_copy_512_adl: Copy 512 bytes from 0x820000+boot_sector_buf to (boot_dst_ptr)
 *   Advances boot_dst_ptr by 512. Called via CALL.LIL from Z80 mode.
 * ============================================================================ */
	.globl	flash_copy_512_adl
	.type	flash_copy_512_adl, @function
flash_copy_512_adl:
	push	hl
	push	de
	push	bc
	ld	hl, 0x820000 + boot_sector_buf
	ld	de, (0x820000 + boot_dst_ptr)
	ld	bc, 512
	ldir
	ld	(0x820000 + boot_dst_ptr), de
	pop	bc
	pop	de
	pop	hl
	ret.l
	.size	flash_copy_512_adl, .-flash_copy_512_adl

/* ============================================================================
 * flash_jump_cpm_adl: Jump to CP/M 2.2 _start at 0x810000 in ADL mode
 * ============================================================================ */
	.globl	flash_jump_cpm_adl
	.type	flash_jump_cpm_adl, @function
flash_jump_cpm_adl:
	jp	0x810000
	.size	flash_jump_cpm_adl, .-flash_jump_cpm_adl
