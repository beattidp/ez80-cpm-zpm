/*
 * eZ80F91 UART0 Polled Console Driver (Z80 Mode, ADL = 0)
 *
 * Configures PD0 (TXD0) and PD1 (RXD0) at 115200 baud, 8N1 (50 MHz f_cpu).
 * Provides CP/M 2.2 BIOS-compatible CONST, CONIN, CONOUT plus helper routines.
 */

	.file	"uart0.s"
	.gas
	.cpu	eZ80F91

	/* Port D GPIO registers (PD0=TXD0, PD1=RXD0) */
	.equ	PD_DR,			0xA2
	.equ	PD_DDR,			0xA3
	.equ	PD_ALT1,		0xA4
	.equ	PD_ALT2,		0xA5

	/* UART0 registers */
	.equ	UART0_RBR,		0xC0
	.equ	UART0_THR,		0xC0
	.equ	UART0_BRG_L,		0xC0
	.equ	UART0_IER,		0xC1
	.equ	UART0_BRG_H,		0xC1
	.equ	UART0_FCTL,		0xC2
	.equ	UART0_LCTL,		0xC3
	.equ	UART0_MCTL,		0xC4
	.equ	UART0_LSR,		0xC5

	.equ	UART_LCTL_DLAB,		0x80
	.equ	UART_LCTL_8N1,		0x03
	.equ	UART_FCTL_INIT,		0x07	/* FIFOEN | CLRRX | CLRTX */
	.equ	UART_LSR_DR,		0x01
	.equ	UART_LSR_THRE,		0x20

	/* Default: 50,000,000 / (16 * 115200) = 27.13 -> 27 (0x1B) */
	.equ	UART0_BRG_115200,	27

	.section .text.z80,"ax",@progbits
	.assume	adl=0

/* ============================================================================
 * uart0_init: Initialize PD0/PD1 alternate function and UART0 115200 8N1
 *   Clobbers: A
 * ============================================================================ */
	.globl	uart0_init
	.type	uart0_init, @function
uart0_init:
	ld	a, UART0_BRG_115200
	/* fall through to uart0_init_brg */
	.size	uart0_init, .-uart0_init

/* ============================================================================
 * uart0_init_brg: Initialize PD0/PD1 alternate function and UART0 8N1
 *   Inputs:  A = BRG low divisor (BRG_H = 0), e.g. 27 (115200@50MHz), 32 (38400@19.6608MHz)
 *   Clobbers: A, B
 * ============================================================================ */
	.globl	uart0_init_brg
	.type	uart0_init_brg, @function
uart0_init_brg:
	ld	b, a
	/* Mode 7 alternate function: DR=0, DDR=1, ALT1=0, ALT2=1 on bits 0..1 */
	in0	a, (PD_DR)
	and	0xFC
	out0	(PD_DR), a

	in0	a, (PD_DDR)
	or	0x03
	out0	(PD_DDR), a

	in0	a, (PD_ALT1)
	and	0xFC
	out0	(PD_ALT1), a

	in0	a, (PD_ALT2)
	or	0x03
	out0	(PD_ALT2), a

	/* Program Baud Rate Generator (DLAB = 1) */
	ld	a, UART_LCTL_DLAB
	out0	(UART0_LCTL), a
	ld	a, b
	out0	(UART0_BRG_L), a
	xor	a, a
	out0	(UART0_BRG_H), a

	/* 8N1, clear DLAB, enable/flush FIFOs, disable interrupts */
	ld	a, UART_LCTL_8N1
	out0	(UART0_LCTL), a
	ld	a, UART_FCTL_INIT
	out0	(UART0_FCTL), a
	xor	a, a
	out0	(UART0_IER), a
	out0	(UART0_MCTL), a
	ret
	.size	uart0_init_brg, .-uart0_init_brg

/* ============================================================================
 * bios_const: CP/M BIOS CONST — Console status
 *   Returns: A = 0xFF if RX char ready, 0x00 if not
 * ============================================================================ */
	.globl	bios_const
	.type	bios_const, @function
bios_const:
	in0	a, (UART0_LSR)
	and	UART_LSR_DR
	ret	z
	ld	a, 0xFF
	ret
	.size	bios_const, .-bios_const

/* ============================================================================
 * bios_conin: CP/M BIOS CONIN — Wait for and read 7-bit ASCII char
 *   Returns: A = character (bit 7 masked)
 * ============================================================================ */
	.globl	bios_conin
	.type	bios_conin, @function
bios_conin:
	in0	a, (UART0_LSR)
	and	UART_LSR_DR
	jr	z, bios_conin
	in0	a, (UART0_RBR)
	and	0x7F
	cp	0x7F
	ret	nz
	ld	a, 0x08
	ret
	.size	bios_conin, .-bios_conin

/* ============================================================================
 * bios_conout: CP/M BIOS CONOUT — Transmit character in C
 *   Inputs: C = character
 *   Preserves: BC, DE, HL
 * ============================================================================ */
	.globl	bios_conout
	.type	bios_conout, @function
bios_conout:
	in0	a, (UART0_LSR)
	and	UART_LSR_THRE
	jr	z, bios_conout
	out0	(UART0_THR), c
	ret
	.size	bios_conout, .-bios_conout

/* ============================================================================
 * uart0_putc: Transmit character in A
 *   Inputs: A = character
 *   Preserves: BC, DE, HL
 * ============================================================================ */
	.globl	uart0_putc
	.type	uart0_putc, @function
uart0_putc:
	push	bc
	ld	c, a
	call	bios_conout
	pop	bc
	ret
	.size	uart0_putc, .-uart0_putc

/* ============================================================================
 * uart0_puts: Transmit null-terminated string at HL
 *   Inputs: HL = pointer to string
 *   Preserves: BC, DE
 * ============================================================================ */
	.globl	uart0_puts
	.type	uart0_puts, @function
uart0_puts:
	ld	a, (hl)
	or	a, a
	ret	z
	call	uart0_putc
	inc	hl
	jr	uart0_puts
	.size	uart0_puts, .-uart0_puts

/* ============================================================================
 * uart0_crlf: Transmit CR + LF
 *   Preserves: BC, DE, HL
 * ============================================================================ */
	.globl	uart0_crlf
	.type	uart0_crlf, @function
uart0_crlf:
	ld	a, 0x0D
	call	uart0_putc
	ld	a, 0x0A
	jp	uart0_putc
	.size	uart0_crlf, .-uart0_crlf

/* ============================================================================
 * uart0_put_hex8: Transmit byte in A as two uppercase ASCII hex digits
 *   Inputs: A = byte
 *   Preserves: BC, DE, HL
 * ============================================================================ */
	.globl	uart0_put_hex8
	.type	uart0_put_hex8, @function
uart0_put_hex8:
	push	af
	rrca
	rrca
	rrca
	rrca
	call	.Lput_nibble
	pop	af
.Lput_nibble:
	and	0x0F
	add	a, '0'
	cp	'9' + 1
	jr	c, .Lput_hex_emit
	add	a, 'A' - '9' - 1
.Lput_hex_emit:
	jp	uart0_putc
	.size	uart0_put_hex8, .-uart0_put_hex8
