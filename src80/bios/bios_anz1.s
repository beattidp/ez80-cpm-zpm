/*
 * Anz1 rev1.0 CP/M 2.2 BIOS (60K, MBASE = 0x00)
 *
 * Exports the standard 17-entry CP/M 2.2 BIOS jump table at 0xEA00.
 * Uses the on-board M25PE80 1 MiB SPI Flash (2 x 256 KiB drives A:, B:).
 */

	.file	"bios_anz1.s"
	.gas
	.cpu	eZ80F92

	.equ	IOBYTE,		0x0003
	.equ	TDRIVE,		0x0004
	.equ	DEF_DMA,	0x0080

/* ============================================================================
 * 17-Entry CP/M 2.2 BIOS Jump Table (must be first in .text.z80 at 0xEA00)
 * ============================================================================ */
	.section .text.bios.jump,"ax",@progbits
	.assume	adl=0

	.globl	BOOT, WBOOT, CONST, CONIN, CONOUT, LIST, PUNCH, READER
	.globl	HOME, SELDSK, SETTRK, SETSEC, SETDMA, READ, WRITE
	.globl	PRSTAT, SECTRN

BOOT:	jp	bios_boot
WBOOT:	jp	bios_wboot
CONST:	jp	bios_const
CONIN:	jp	bios_conin
CONOUT:	jp	bios_conout
LIST:	jp	bios_list
PUNCH:	jp	bios_punch
READER:	jp	bios_reader
HOME:	jp	bios_home
SELDSK:	jp	bios_seldsk
SETTRK:	jp	bios_settrk
SETSEC:	jp	bios_setsec
SETDMA:	jp	bios_setdma
READ:	jp	bios_read
WRITE:	jp	bios_write
PRSTAT:	jp	bios_prstat
SECTRN:	jp	bios_sectrn

/* ============================================================================
 * BIOS Cold Boot & Warm Boot
 * ============================================================================ */
	.section .text.z80,"ax",@progbits
	.assume	adl=0

bios_boot:
	ld	a, 32			/* 19.6608 MHz / (16 * 38400) = 32 */
	call	uart0_init_brg
	ld	hl, str_signon
	call	uart0_puts

.Lspi_retry:
	call	m25pe80_init
	jr	nc, .Lspi_ok

	push	af
	ld	hl, str_spi_err
	call	uart0_puts
	pop	af
	call	uart0_put_hex8
	ld	hl, str_spi_retry
	call	uart0_puts
	call	bios_conin
	call	uart0_crlf
	jr	.Lspi_retry

.Lspi_ok:
	xor	a, a
	ld	(IOBYTE), a
	ld	(TDRIVE), a
	call	deblock_init
	jp	gocpm

bios_wboot:
	ld	sp, 0x0080
	call	deblock_flush
	call.lil wboot_restore_ccp_adl

gocpm:
	/* Set Page Zero jumps: 0x0000 = JP WBOOT, 0x0005 = JP FBASE */
	ld	a, 0xC3
	ld	(0x0000), a
	ld	hl, WBOOT
	ld	(0x0001), hl
	ld	(0x0005), a
	ld	hl, FBASE
	ld	(0x0006), hl

	ld	bc, DEF_DMA
	call	bios_setdma

	/* Validate TDRIVE (low nibble < NUM_DRIVES) */
	ld	a, (TDRIVE)
	ld	c, a
	and	0x0F
	cp	NUM_DRIVES
	jr	c, .Ldrv_ok
	xor	a, a
	ld	(TDRIVE), a
	ld	c, a
.Ldrv_ok:
	jp	CBASE

/* ============================================================================
 * Character Device Stubs
 * ============================================================================ */
bios_list:
bios_punch:
bios_prstat:
	xor	a, a
	ret

bios_reader:
	ld	a, 0x1A			/* ASCII EOF */
	ret

	.section .rodata,"a",@progbits
str_signon:
	.asciz	"\r\nAnz1 60K CP/M 2.2 (M25PE80)\r\n"
str_spi_err:
	.asciz	"M25PE80 RDID mismatch (0x"
str_spi_retry:
	.asciz	"), press any key to retry...\r\n"
