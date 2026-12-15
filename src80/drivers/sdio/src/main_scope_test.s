/*
 * Standalone Agilent MSO 6034A Scope Test Harness for sd4bit_lowlevel.s
 */

	.file	"main_scope_test.s"
	.gas
	.cpu	eZ80F91

	.equ	WDT_CTL,	0x93

/* ============================================================================
 * Startup Stub (ADL = 1 at 0x800000)
 * ============================================================================ */
	.section .text.startup,"ax",@progbits
	.assume	adl=1
	.globl	_start
	.type	_start, @function
_start:
	di

	/* Disable Watchdog Timer (Zdots module runs at 50 MHz directly) */
	xor	a, a
	out0	(WDT_CTL), a

	/* Set Z80 64 KB bank (MBASE = 0x80 -> 0x800000..0x80FFFF) */
	ld	a, 0x80
	ld	mb, a

	/* Set 16-bit Z80 stack pointer (SPS) and enter Z80 mode */
	ld.sis	sp, __z80_stack_top
	jp.sis	do_scope_test
	.size	_start, .-_start

/* ============================================================================
 * do_scope_test (ADL = 0, VMA 0x0100+)
 *   Continuous test pattern for Agilent MSO 6034A logic analyzer capture.
 *   Includes an inter-burst gap (SCLK LOW, DAT high-Z) for clean triggering.
 * ============================================================================ */
	.section .text.z80,"ax",@progbits
	.assume	adl=0
	.globl	do_scope_test
	.type	do_scope_test, @function
do_scope_test:
	call	sd_gpio_init
	call	sd_init_card
	ld	(sd_init_status), a

.Lscope_loop:
	/* 1. Read LBA 0 (MBR) into sector_buf */
	ld	bc, 0
	ld	de, 0
	ld	hl, sector_buf
	call	sd_read_sector

	/* ~200 us gap */
	ld	b, 200
.Lrw_gap1:
	djnz	.Lrw_gap1

	/* 2. Non-destructive read-then-write-same-data on LBA 0x00010000 */
	ld	bc, 1
	ld	de, 0
	ld	hl, sector_buf
	call	sd_read_sector

	ld	b, 200
.Lrw_gap2:
	djnz	.Lrw_gap2

	ld	bc, 1
	ld	de, 0
	ld	hl, sector_buf
	call	sd_write_sector

	/* ~10 ms inter-burst gap */
	ld	d, 70
.Lgap_outer:
	ld	b, 0
.Lgap_inner:
	djnz	.Lgap_inner
	dec	d
	jr	nz, .Lgap_outer
	jr	.Lscope_loop
	.size	do_scope_test, .-do_scope_test

	.section .rodata,"a",@progbits
test_buffer:
	.byte	0x55, 0x7E, 0xAA, 0xE7, 0x33, 0x33, 0x00, 0xFF

	.bss
sd_init_status:
	.space	1
sector_buf:
	.space	512
