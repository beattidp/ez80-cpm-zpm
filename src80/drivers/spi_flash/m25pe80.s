/*
 * M25PE80 1 MiB Serial SPI Flash Driver for Anz1 rev1.0 (Z80 Mode, ADL = 0)
 *
 * Hardware (Arch-new-Zilog_gen1.sch):
 *   - U11: M25PE80-VMN6TP (8 Mbit = 4,096 x 256-byte pages, 3-byte addr)
 *   - PB7 -> SPI-MOSI (Mode 7 Alt Function)
 *   - PB6 -> SPI-MISO (Mode 7 Alt Function)
 *   - PB3 -> SPI-SCK  (Mode 7 Alt Function)
 *   - PB4 -> /CS      (GPIO output via J6 jumper, active low)
 *
 * SPI_BRG_DIV = 3 yields:
 *   - 3.28 MHz @ 19.6608 MHz (eZ80F92/F93 bring-up)
 *   - 7.99 MHz @ 47.9232 MHz (eZ80L92 production target)
 *   Both well within the M25PE80's 25 MHz READ (0x03) / PW (0x0A) limits.
 *
 * Uses Page Write (0x0A), which auto-erases and programs a single 256-byte
 * page with no 4 KiB read-modify-write buffer needed.
 */

	.file	"m25pe80.s"
	.gas
	.cpu	eZ80F92

	/* Port B GPIO registers */
	.equ	PB_DR,			0x9A
	.equ	PB_DDR,			0x9B
	.equ	PB_ALT1,		0x9C
	.equ	PB_ALT2,		0x9D
	.equ	PB_SPI_ALT2,		0xC8	/* PB7, PB6, PB3 = Mode 7 */
	.equ	PB_CS_MASK,		0x10	/* PB4 = /CS */
	.equ	PB_DDR_CS_OUT,		0xEF	/* PB4 output, others input/alt */

	/* SPI Peripheral registers */
	.equ	SPI_BRG_L,		0xB8
	.equ	SPI_BRG_H,		0xB9
	.equ	SPI_CTL,		0xBA
	.equ	SPI_SR,			0xBB
	.equ	SPI_TSR,		0xBC
	.equ	SPI_RBR,		0xBC

	.equ	SPI_CTL_MASTER_M0,	0x30	/* SPI_EN | MASTER_EN, Mode 0 */
	.equ	SPI_SR_SPIF,		0x80	/* Transfer complete */

	/* M25PE80 commands & JEDEC ID */
	.equ	CMD_WREN,		0x06	/* Write Enable */
	.equ	CMD_RDSR,		0x05	/* Read Status Register */
	.equ	CMD_READ,		0x03	/* Read Data Bytes */
	.equ	CMD_PW,			0x0A	/* Page Write (auto-erase + prog) */
	.equ	CMD_RDID,		0x9F	/* JEDEC Read Identification */
	.equ	STATUS_WIP_MASK,	0x01	/* Write-In-Progress bit */

	.equ	M25PE80_MFR_ID,		0x20
	.equ	M25PE80_MEM_TYPE,	0x80
	.equ	M25PE80_CAPACITY,	0x14	/* 8 Mbit = 1 MiB */

	.equ	ERR_BAD_PAGE,		0xFE

	.ifndef	SPI_BRG_DIV
	.equ	SPI_BRG_DIV,		3
	.endif

	.section .text.z80,"ax",@progbits
	.assume	adl=0

/* ============================================================================
 * m25pe80_init: Configure Port B + SPI Master Mode 0 and verify JEDEC RDID
 *   Returns: CF = 0, A = 0 on OK
 *            CF = 1, A = observed manufacturer ID on mismatch
 *   Clobbers: A, F, C, D, E
 * ============================================================================ */
	.globl	m25pe80_init
	.type	m25pe80_init, @function
m25pe80_init:
	/* Ensure /CS (PB4) starts HIGH before enabling output driver */
	ld	a, PB_CS_MASK
	out0	(PB_DR), a
	ld	a, PB_DDR_CS_OUT
	out0	(PB_DDR), a

	/* Clear ALT1 and enable Mode 7 ALT2 on PB7(MOSI), PB6(MISO), PB3(SCK) */
	xor	a, a
	out0	(PB_ALT1), a
	ld	a, PB_SPI_ALT2
	out0	(PB_ALT2), a

	/* Program SPI clock divisor (BRG_H = 0, BRG_L = SPI_BRG_DIV) */
	xor	a, a
	out0	(SPI_BRG_H), a
	ld	a, SPI_BRG_DIV
	out0	(SPI_BRG_L), a

	/* Enable SPI Master, Mode 0 (CPOL=0, CPHA=0), clear status */
	ld	a, SPI_CTL_MASTER_M0
	out0	(SPI_CTL), a
	in0	a, (SPI_SR)

	/* Issue JEDEC RDID (0x9F) and read 3 bytes: mfr, type, capacity */
	xor	a, a
	out0	(PB_DR), a		/* /CS LOW */
	ld	a, CMD_RDID
	call	spi_xfer
	xor	a, a
	call	spi_xfer
	ld	c, a			/* Mfr ID */
	xor	a, a
	call	spi_xfer
	ld	d, a			/* Mem Type */
	xor	a, a
	call	spi_xfer
	ld	e, a			/* Capacity */
	ld	a, PB_CS_MASK
	out0	(PB_DR), a		/* /CS HIGH */

	/* Verify 0x20, 0x80, 0x14 */
	ld	a, c
	cp	M25PE80_MFR_ID
	jr	nz, .Linit_fail
	ld	a, d
	cp	M25PE80_MEM_TYPE
	jr	nz, .Linit_fail
	ld	a, e
	cp	M25PE80_CAPACITY
	jr	nz, .Linit_fail

	xor	a, a			/* CF = 0, A = 0 */
	ret

.Linit_fail:
	ld	a, c			/* Return observed mfr ID */
	scf				/* CF = 1 */
	ret
	.size	m25pe80_init, .-m25pe80_init

/* ============================================================================
 * m25pe80_read_page: Read one 256-byte page from M25PE80 into RAM
 *   Inputs:  DE = 12-bit page index (0..4095)
 *            HL = 256-byte RAM destination pointer
 *   Returns: CF = 0, A = 0 on OK
 *            CF = 1, A = 0xFE if page out of range
 *   Clobbers: A, F, B, HL
 * ============================================================================ */
	.globl	m25pe80_read_page
	.type	m25pe80_read_page, @function
m25pe80_read_page:
	ld	a, d
	cp	0x10
	jr	nc, .Lbad_page

	xor	a, a
	out0	(PB_DR), a		/* /CS LOW */
	ld	a, CMD_READ
	call	send_page_hdr

	ld	b, 0			/* 256 bytes */
.Lrd_loop:
	xor	a, a
	call	spi_xfer
	ld	(hl), a
	inc	hl
	djnz	.Lrd_loop

	ld	a, PB_CS_MASK
	out0	(PB_DR), a		/* /CS HIGH */
	xor	a, a			/* CF = 0, A = 0 */
	ret

.Lbad_page:
	ld	a, ERR_BAD_PAGE
	scf
	ret
	.size	m25pe80_read_page, .-m25pe80_read_page

/* ============================================================================
 * m25pe80_write_page: Write one 256-byte page with read-before-write compare
 *   Skips Page Write (0x0A) if flash already matches RAM buffer (saves wear).
 *   Inputs:  DE = 12-bit page index (0..4095)
 *            HL = 256-byte RAM source pointer
 *   Returns: CF = 0, A = 0 on OK
 *            CF = 1, A = 0xFE if page out of range
 *   Clobbers: A, F, B, HL
 * ============================================================================ */
	.globl	m25pe80_write_page
	.type	m25pe80_write_page, @function
m25pe80_write_page:
	ld	a, d
	cp	0x10
	jr	nc, .Lbad_page

	/* 1. Zero-buffer read-before-write compare */
	push	de
	push	hl

	xor	a, a
	out0	(PB_DR), a		/* /CS LOW */
	ld	a, CMD_READ
	call	send_page_hdr

	ld	b, 0			/* 256 bytes */
.Lcmp_loop:
	xor	a, a
	call	spi_xfer
	cp	(hl)
	jr	nz, .Lcmp_mismatch
	inc	hl
	djnz	.Lcmp_loop

	/* All 256 bytes match — skip erase/write cycle */
	ld	a, PB_CS_MASK
	out0	(PB_DR), a		/* /CS HIGH */
	pop	hl
	pop	de
	xor	a, a			/* CF = 0, A = 0 */
	ret

.Lcmp_mismatch:
	ld	a, PB_CS_MASK
	out0	(PB_DR), a		/* /CS HIGH */
	pop	hl
	pop	de

	/* 2. Pulse WREN (0x06) */
	xor	a, a
	out0	(PB_DR), a		/* /CS LOW */
	ld	a, CMD_WREN
	call	spi_xfer
	ld	a, PB_CS_MASK
	out0	(PB_DR), a		/* /CS HIGH */

	/* 3. Issue Page Write (0x0A) + 3-byte addr + 256 data bytes */
	xor	a, a
	out0	(PB_DR), a		/* /CS LOW */
	ld	a, CMD_PW
	call	send_page_hdr

	ld	b, 0			/* 256 bytes */
.Lwr_loop:
	ld	a, (hl)
	call	spi_xfer
	inc	hl
	djnz	.Lwr_loop

	ld	a, PB_CS_MASK
	out0	(PB_DR), a		/* /CS HIGH (starts internal erase+prog) */

	/* 4. Poll RDSR (0x05) until WIP (bit 0) clears (~11 ms typical) */
	xor	a, a
	out0	(PB_DR), a		/* /CS LOW */
	ld	a, CMD_RDSR
	call	spi_xfer
.Lwip_wait:
	xor	a, a
	call	spi_xfer
	and	STATUS_WIP_MASK
	jr	nz, .Lwip_wait

	ld	a, PB_CS_MASK
	out0	(PB_DR), a		/* /CS HIGH */
	xor	a, a			/* CF = 0, A = 0 */
	ret
	.size	m25pe80_write_page, .-m25pe80_write_page

/* ============================================================================
 * send_page_hdr: Send command byte in A followed by 24-bit addr (D, E, 0x00)
 *   Preserves: BC, DE, HL
 * ============================================================================ */
send_page_hdr:
	call	spi_xfer		/* Command */
	ld	a, d
	call	spi_xfer		/* Addr[23:16] */
	ld	a, e
	call	spi_xfer		/* Addr[15:8] */
	xor	a, a
	jp	spi_xfer		/* Addr[7:0] = 0x00 */

/* ============================================================================
 * spi_xfer: Full-duplex single-byte SPI transfer (blocking)
 *   Inputs:  A = byte to transmit
 *   Returns: A = byte received
 *   Preserves: BC, DE, HL
 * ============================================================================ */
spi_xfer:
	out0	(SPI_TSR), a
.Lspi_wait:
	in0	a, (SPI_SR)
	and	SPI_SR_SPIF
	jr	z, .Lspi_wait
	in0	a, (SPI_RBR)
	ret
