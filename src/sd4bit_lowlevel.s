/*
 *
 *
 *
 */

	.file	"sd4bit_lowlevel.s"
	.gas
	.cpu	eZ80F91

/* ============================================================================
 * eZ80F91 Hardware Register Definitions
 * ============================================================================ */

	/* Port B: PB0 = CMD, PB4 = SCLK */
	.equ	PB_DR,		0x9A
	.equ	PB_DDR,		0x9B
	.equ	PB_ALT1,	0x9C
	.equ	PB_ALT2,	0x9D

	/* Port C: PC7..PC4 = DAT3..DAT0 */
	.equ	PC_DR,		0x9E
	.equ	PC_DDR,		0x9F
	.equ	PC_ALT1,	0xA0
	.equ	PC_ALT2,	0xA1

	.equ	CMD_MASK,	0x01
	.equ	CMD_MASK_INV,	0xFE
	.equ	SCLK_MASK,	0x10
	.equ	SCLK_MASK_INV,	0xEF
	.equ	DAT_MASK,	0xF0
	.equ	DAT_MASK_INV,	0x0F
	.equ	SD_INIT_HALF_DELAY, 12

/* ============================================================================
 * Z80-Mode 4-Bit SD Low-Level Driver (ADL = 0, VMA 0x0100+)
 * ============================================================================ */
	.section .text.z80,"ax",@progbits
	.assume	adl=0

/* --- Assembler Macros --- */

/* Drive SCLK (PB4) LOW using shadow in register C (zero IN0 RMW hazard) */
.macro	SD_CLK_LOW
	res	4, c
	out0	(PB_DR), c
.endm

/* Drive SCLK (PB4) HIGH using shadow in register C */
.macro	SD_CLK_HIGH
	set	4, c
	out0	(PB_DR), c
.endm

/* Switch PC7..PC4 (DAT3..DAT0) to push-pull output (eZ80 DDR=0, ALT1=0, ALT2=0) */
.macro	SD_DAT_DIR_OUT
	in0	a, (PC_DDR)
	and	DAT_MASK_INV
	out0	(PC_DDR), a
.endm

/* Switch PC7..PC4 (DAT3..DAT0) to high-Z input (eZ80 DDR=1, external 10K pull-up) */
.macro	SD_DAT_DIR_IN
	in0	a, (PC_DDR)
	or	DAT_MASK
	out0	(PC_DDR), a
.endm

/* Switch PB0 (CMD) to push-pull output (DDR=0) */
.macro	SD_CMD_DIR_OUT
	in0	a, (PB_DDR)
	and	CMD_MASK_INV
	out0	(PB_DDR), a
.endm

/* Switch PB0 (CMD) to high-Z input (DDR=1) */
.macro	SD_CMD_DIR_IN
	in0	a, (PB_DDR)
	or	CMD_MASK
	out0	(PB_DDR), a
.endm

/*
 * Write 1 bit of E (MSB first) to CMD (PB0), using C as Port B shadow.
 * Destroys E (shifted left). Preserves A.
 */
.macro	SD_SEND_CMD_BIT
	res	4, c			/* SCLK LOW (flags unchanged) */
	res	0, c			/* CMD = 0 (flags unchanged) */
	rlc	e			/* bit 7 -> Carry and bit 0 */
	jr	nc, 1f
	set	0, c			/* CMD = 1 */
1:
	out0	(PB_DR), c
	SD_CLK_HIGH
.endm

/*
 * Slow-clock variant (<= 400 kHz) for SD card initialization (CMD0..ACMD6).
 */
.macro	SD_SEND_CMD_BIT_SLOW
	res	4, c			/* SCLK LOW (flags unchanged) */
	res	0, c			/* CMD = 0 (flags unchanged) */
	rlc	e			/* bit 7 -> Carry and bit 0 */
	jr	nc, 1f
	set	0, c			/* CMD = 1 */
1:
	out0	(PB_DR), c
	call	sd_slow_half_delay
	SD_CLK_HIGH
	call	sd_slow_half_delay
.endm

/*
 * Write 1 byte from (HL) to DAT3..DAT0 (PC7..PC4), advancing HL.
 * Expects:
 *   C = Port B shadow (SCLK bit 4)
 *   D = preserved PC3..PC0 mask (pc_low_mask)
 * Destroys A, E.
 */
.macro	SD_WRITE_BYTE_INLINE
	ld	e, (hl)
	inc	hl
	/* High nibble (b7..b4) */
	SD_CLK_LOW
	ld	a, e
	and	DAT_MASK
	or	d
	out0	(PC_DR), a
	SD_CLK_HIGH
	/* Low nibble (b3..b0 -> shifted to b7..b4) */
	SD_CLK_LOW
	ld	a, e
	rlca
	rlca
	rlca
	rlca
	and	DAT_MASK
	or	d
	out0	(PC_DR), a
	SD_CLK_HIGH
.endm

/*
 * Read 1 byte from DAT3..DAT0 (PC7..PC4) into (HL), advancing HL.
 * SD 4-bit mode sends high nibble first (b7..b4), then low nibble (b3..b0).
 * Expects:
 *   C = Port B shadow (SCLK bit 4)
 * Destroys A, E.
 */
.macro	SD_READ_BYTE_INLINE
	/* High nibble (first clock) -> stays in b7..b4 */
	SD_CLK_LOW
	SD_CLK_HIGH
	in0	a, (PC_DR)
	and	DAT_MASK
	ld	e, a
	/* Low nibble (second clock) -> rotated right into b3..b0 */
	SD_CLK_LOW
	SD_CLK_HIGH
	in0	a, (PC_DR)
	and	DAT_MASK
	rrca
	rrca
	rrca
	rrca
	or	e
	ld	(hl), a
	inc	hl
.endm

/* ============================================================================
 * sd_gpio_init
 *   Initializes PB4 (SCLK) push-pull LOW, PB0 (CMD) push-pull HIGH,
 *   PC7..PC4 (DAT3..DAT0) high-Z input. Preserves PC3..PC0.
 * Destroys: A
 * ============================================================================ */
	.globl	sd_gpio_init
	.type	sd_gpio_init, @function
sd_gpio_init:
	/* Port B: PB4 (SCLK) = 0, PB0 (CMD) = 1, Mode 1 (push-pull output) */
	in0	a, (PB_ALT2)
	and	~(SCLK_MASK | CMD_MASK)
	out0	(PB_ALT2), a
	in0	a, (PB_ALT1)
	and	~(SCLK_MASK | CMD_MASK)
	out0	(PB_ALT1), a

	in0	a, (PB_DR)
	and	SCLK_MASK_INV		/* SCLK = 0 */
	or	CMD_MASK		/* CMD = 1 */
	ld	(PB_shadow), a
	out0	(PB_DR), a

	in0	a, (PB_DDR)
	and	~(SCLK_MASK | CMD_MASK)	/* DDR=0 -> push-pull output */
	out0	(PB_DDR), a

	/* Port C: PC7..PC4 (DAT3..DAT0) = Mode 2 (high-Z input) */
	in0	a, (PC_ALT2)
	and	DAT_MASK_INV
	out0	(PC_ALT2), a
	in0	a, (PC_ALT1)
	and	DAT_MASK_INV
	out0	(PC_ALT1), a
	SD_DAT_DIR_IN

	in0	a, (PC_DR)
	and	DAT_MASK_INV
	ld	(pc_low_mask), a
	ret
	.size	sd_gpio_init, .-sd_gpio_init

/* ============================================================================
 * sd_send_cmd
 *   Write command bytes to SD card, MSB-first, most-significant byte first.
 *   B  = number of bytes to write (typically 6 for 48-bit SD command)
 *   HL = address of command buffer
 * Destroys: A, B, C, E, HL
 * ============================================================================ */
	.globl	sd_send_cmd
	.type	sd_send_cmd, @function
sd_send_cmd:
	SD_CMD_DIR_OUT
	ld	a, (PB_shadow)
	ld	c, a
.Lcmd_byte_loop:
	ld	e, (hl)
	inc	hl
	SD_SEND_CMD_BIT
	SD_SEND_CMD_BIT
	SD_SEND_CMD_BIT
	SD_SEND_CMD_BIT
	SD_SEND_CMD_BIT
	SD_SEND_CMD_BIT
	SD_SEND_CMD_BIT
	SD_SEND_CMD_BIT
	dec	b
	jp	nz, .Lcmd_byte_loop

	SD_CLK_LOW
	ld	a, c
	ld	(PB_shadow), a
	ret
	.size	sd_send_cmd, .-sd_send_cmd

/* ============================================================================
 * sd_slow_half_delay
 *   Half-period delay for <= 400 kHz SD initialization clock.
 *   Preserves: A, BC, DE, HL
 * ============================================================================ */
	.globl	sd_slow_half_delay
	.type	sd_slow_half_delay, @function
sd_slow_half_delay:
	push	bc
	ld	b, SD_INIT_HALF_DELAY
.Lslow_dly:
	djnz	.Lslow_dly
	pop	bc
	ret
	.size	sd_slow_half_delay, .-sd_slow_half_delay

/* ============================================================================
 * sd_send_cmd_slow
 *   Write command bytes to SD card at <= 400 kHz (init mode).
 *   B  = number of bytes to write (typically 6)
 *   HL = address of command buffer
 * Destroys: A, B, C, E, HL
 * ============================================================================ */
	.globl	sd_send_cmd_slow
	.type	sd_send_cmd_slow, @function
sd_send_cmd_slow:
	SD_CMD_DIR_OUT
	ld	a, (PB_shadow)
	ld	c, a
.Lcmd_slow_loop:
	ld	e, (hl)
	inc	hl
	SD_SEND_CMD_BIT_SLOW
	SD_SEND_CMD_BIT_SLOW
	SD_SEND_CMD_BIT_SLOW
	SD_SEND_CMD_BIT_SLOW
	SD_SEND_CMD_BIT_SLOW
	SD_SEND_CMD_BIT_SLOW
	SD_SEND_CMD_BIT_SLOW
	SD_SEND_CMD_BIT_SLOW
	dec	b
	jp	nz, .Lcmd_slow_loop

	SD_CLK_LOW
	ld	a, c
	ld	(PB_shadow), a
	ret
	.size	sd_send_cmd_slow, .-sd_send_cmd_slow

/* ============================================================================
 * sd_send_init_clocks
 *   Send 80 SCLK pulses at <= 400 kHz with CMD=1 (SD power-up >= 74 clocks).
 * Destroys: A, B, C
 * ============================================================================ */
	.globl	sd_send_init_clocks
	.type	sd_send_init_clocks, @function
sd_send_init_clocks:
	SD_CMD_DIR_OUT
	ld	a, (PB_shadow)
	or	CMD_MASK
	and	SCLK_MASK_INV
	ld	c, a
	out0	(PB_DR), c
	ld	b, 80
.Linit_clk_loop:
	call	sd_slow_half_delay
	SD_CLK_HIGH
	call	sd_slow_half_delay
	SD_CLK_LOW
	djnz	.Linit_clk_loop
	ld	a, c
	ld	(PB_shadow), a
	ret
	.size	sd_send_init_clocks, .-sd_send_init_clocks

/* ============================================================================
 * sd_crc7
 *   Compute 7-bit SD CRC-7 (x^7 + x^3 + 1, poly 0x09) over 5 bytes at (HL).
 *   Returns (crc7 << 1) | 0x01 in A (ready for 6th command byte).
 *   Preserves HL. Destroys: A, B, C, D, E
 * ============================================================================ */
	.globl	sd_crc7
	.type	sd_crc7, @function
sd_crc7:
	push	hl
	xor	a, a			/* A = running CRC */
	ld	d, 5
.Lcrc7_b2:
	ld	e, (hl)
	inc	hl
	ld	b, 8
.Lcrc7_bit2:
	add	a, a			/* A <<= 1 */
	rlc	e			/* E bit 7 -> Carry & bit 0 */
	jr	nc, .Lcrc7_no_in
	xor	0x80			/* XOR input bit into bit 7 */
.Lcrc7_no_in:
	bit	7, a
	jr	z, .Lcrc7_no_poly
	xor	0x09
.Lcrc7_no_poly:
	and	0x7F
	djnz	.Lcrc7_bit2
	dec	d
	jr	nz, .Lcrc7_b2

	add	a, a			/* crc7 << 1 */
	or	0x01			/* | end_bit */
	pop	hl
	ret
	.size	sd_crc7, .-sd_crc7

/* ============================================================================
 * sd_send_idle_clocks_slow
 *   Send B slow SCLK pulses with CMD high-Z (pulled HIGH by 10K pull-up).
 *   Destroys: A, B, C
 * ============================================================================ */
	.globl	sd_send_idle_clocks_slow
	.type	sd_send_idle_clocks_slow, @function
sd_send_idle_clocks_slow:
	SD_CMD_DIR_IN
	ld	a, (PB_shadow)
	and	SCLK_MASK_INV
	ld	c, a
	out0	(PB_DR), c
.Lidle_clk_loop:
	call	sd_slow_half_delay
	SD_CLK_HIGH
	call	sd_slow_half_delay
	SD_CLK_LOW
	djnz	.Lidle_clk_loop
	ld	a, c
	ld	(PB_shadow), a
	ret
	.size	sd_send_idle_clocks_slow, .-sd_send_idle_clocks_slow

/* ============================================================================
 * sd_read_resp_slow
 *   Read 48-bit (B=6) or 136-bit (B=17) SD response at <= 400 kHz.
 *   B  = response length in bytes
 *   HL = destination buffer
 *   Returns: Carry CLEAR, A=0 on success; Carry SET, A=0xFF on timeout (64 clks)
 *   Destroys: A, B, C, D, E, HL
 * ============================================================================ */
	.globl	sd_read_resp_slow
	.type	sd_read_resp_slow, @function
sd_read_resp_slow:
	SD_CMD_DIR_IN
	ld	a, (PB_shadow)
	and	SCLK_MASK_INV
	ld	c, a
	out0	(PB_DR), c

	/* Poll up to 64 slow SCLK pulses for start bit (CMD == 0) */
	ld	d, 64
.Lresp_wait_start:
	SD_CLK_LOW
	call	sd_slow_half_delay
	SD_CLK_HIGH
	call	sd_slow_half_delay
	in0	a, (PB_DR)
	bit	0, a
	jr	z, .Lresp_got_start
	dec	d
	jr	nz, .Lresp_wait_start

	/* Timeout */
	SD_CLK_LOW
	ld	a, c
	ld	(PB_shadow), a
	ld	a, 0xFF
	scf
	ret

.Lresp_got_start:
	/* Start bit (0) already sampled on rising edge -> bit 7 of byte 0 */
	ld	e, 0
	ld	d, 7			/* 7 remaining bits in byte 0 */
.Lresp_byte0_bits:
	SD_CLK_LOW
	call	sd_slow_half_delay
	SD_CLK_HIGH
	call	sd_slow_half_delay
	in0	a, (PB_DR)
	rrca				/* bit 0 -> Carry */
	rl	e			/* shift Carry into E */
	dec	d
	jr	nz, .Lresp_byte0_bits
	ld	(hl), e
	inc	hl
	dec	b
	jr	z, .Lresp_trailing

.Lresp_next_byte:
	ld	e, 0
	ld	d, 8
.Lresp_bit_loop:
	SD_CLK_LOW
	call	sd_slow_half_delay
	SD_CLK_HIGH
	call	sd_slow_half_delay
	in0	a, (PB_DR)
	rrca				/* bit 0 -> Carry */
	rl	e
	dec	d
	jr	nz, .Lresp_bit_loop
	ld	(hl), e
	inc	hl
	djnz	.Lresp_next_byte

.Lresp_trailing:
	/* 8 trailing SCLK pulses (N_RC / bus recovery) */
	ld	b, 8
.Lresp_trail_loop:
	SD_CLK_LOW
	call	sd_slow_half_delay
	SD_CLK_HIGH
	call	sd_slow_half_delay
	djnz	.Lresp_trail_loop

	SD_CLK_LOW
	ld	a, c
	ld	(PB_shadow), a
	xor	a, a			/* A = 0, Carry = 0 */
	ret
	.size	sd_read_resp_slow, .-sd_read_resp_slow

/* ============================================================================
 * sd_send_cmd_crc_slow
 *   Compute CRC-7 over 5 bytes at (HL), store at (HL+5), and send 6 bytes.
 *   HL = pointer to 6-byte cmd_buf (bytes 0..4 populated)
 * ============================================================================ */
	.globl	sd_send_cmd_crc_slow
	.type	sd_send_cmd_crc_slow, @function
sd_send_cmd_crc_slow:
	call	sd_crc7
	push	hl
	ld	de, 5
	add	hl, de
	ld	(hl), a
	pop	hl
	ld	b, 6
	jp	sd_send_cmd_slow
	.size	sd_send_cmd_crc_slow, .-sd_send_cmd_crc_slow

/* ============================================================================
 * sd_init_card
 *   Full 1-bit -> 4-bit SD card initialization at <= 400 kHz:
 *   80 clks -> CMD0 -> CMD8 -> ACMD41 -> CMD2 -> CMD3 -> CMD7 -> ACMD6(4-bit).
 *   Returns: Carry CLEAR, A=0 on success; Carry SET, A=step_code on error.
 * ============================================================================ */
	.globl	sd_init_card
	.type	sd_init_card, @function
sd_init_card:
	/* 0. 80 power-up clocks */
	call	sd_send_init_clocks

	/* 1. CMD0 (GO_IDLE_STATE) */
	ld	b, 6
	ld	hl, cmd0_buffer
	call	sd_send_cmd_slow
	ld	b, 8
	call	sd_send_idle_clocks_slow

	/* 2. CMD8 (SEND_IF_COND: 0x48, 0x00, 0x00, 0x01, 0xAA, 0x87) */
	ld	b, 6
	ld	hl, cmd8_buffer
	call	sd_send_cmd_slow
	ld	b, 6
	ld	hl, resp_buffer
	call	sd_read_resp_slow
	jr	nc, .Linit_chk_cmd8
	ld	a, 1
	scf
	ret
.Linit_chk_cmd8:
	ld	a, (resp_buffer + 4)
	cp	0xAA
	jr	z, .Linit_acmd41_start
	ld	a, 2
	scf
	ret

	/* 3. ACMD41 loop (up to 200 retries) */
.Linit_acmd41_start:
	ld	b, 200
.Linit_acmd41_loop:
	push	bc
	/* CMD55 (RCA=0) */
	ld	hl, cmd_buf
	ld	(hl), 0x77
	inc	hl
	xor	a, a
	ld	(hl), a
	inc	hl
	ld	(hl), a
	inc	hl
	ld	(hl), a
	inc	hl
	ld	(hl), a
	ld	hl, cmd_buf
	call	sd_send_cmd_crc_slow
	ld	b, 6
	ld	hl, resp_buffer
	call	sd_read_resp_slow
	jr	c, .Linit_acmd41_fail

	/* ACMD41 (HCS=1, 3.2-3.4V: 0x69, 0x40, 0xFF, 0x80, 0x00) */
	ld	hl, cmd_buf
	ld	(hl), 0x69
	inc	hl
	ld	(hl), 0x40
	inc	hl
	ld	(hl), 0xFF
	inc	hl
	ld	(hl), 0x80
	inc	hl
	ld	(hl), 0x00
	ld	hl, cmd_buf
	call	sd_send_cmd_crc_slow
	ld	b, 6
	ld	hl, resp_buffer
	call	sd_read_resp_slow
	jr	c, .Linit_acmd41_fail

	ld	a, (resp_buffer + 1)
	bit	7, a			/* OCR bit 31: card power-up complete? */
	jr	nz, .Linit_acmd41_done

	/* ~1 ms delay before next ACMD41 poll */
	ld	d, 5
.Lacmd41_dly_outer:
	ld	b, 0
.Lacmd41_dly_inner:
	djnz	.Lacmd41_dly_inner
	dec	d
	jr	nz, .Lacmd41_dly_outer

	pop	bc
	djnz	.Linit_acmd41_loop
	ld	a, 3
	scf
	ret

.Linit_acmd41_fail:
	pop	bc
	ld	a, 4
	scf
	ret

.Linit_acmd41_done:
	pop	bc
	and	0x40			/* CCS bit (SDHC/SDXC) */
	ld	(sd_is_sdhc), a

	/* 4. CMD2 (ALL_SEND_CID -> 136-bit R2) */
	ld	hl, cmd_buf
	ld	(hl), 0x42
	inc	hl
	xor	a, a
	ld	(hl), a
	inc	hl
	ld	(hl), a
	inc	hl
	ld	(hl), a
	inc	hl
	ld	(hl), a
	ld	hl, cmd_buf
	call	sd_send_cmd_crc_slow
	ld	b, 17
	ld	hl, cid_buffer
	call	sd_read_resp_slow
	jr	nc, .Linit_cmd3
	ld	a, 5
	scf
	ret

	/* 5. CMD3 (SEND_RELATIVE_ADDR -> R6) */
.Linit_cmd3:
	ld	hl, cmd_buf
	ld	(hl), 0x43
	inc	hl
	xor	a, a
	ld	(hl), a
	inc	hl
	ld	(hl), a
	inc	hl
	ld	(hl), a
	inc	hl
	ld	(hl), a
	ld	hl, cmd_buf
	call	sd_send_cmd_crc_slow
	ld	b, 6
	ld	hl, resp_buffer
	call	sd_read_resp_slow
	jr	nc, .Linit_cmd7
	ld	a, 6
	scf
	ret

.Linit_cmd7:
	ld	a, (resp_buffer + 1)
	ld	(sd_rca_hi), a
	ld	a, (resp_buffer + 2)
	ld	(sd_rca_lo), a

	/* 6. CMD7 (SELECT_CARD -> R1b) */
	ld	hl, cmd_buf
	ld	(hl), 0x47
	inc	hl
	ld	a, (sd_rca_hi)
	ld	(hl), a
	inc	hl
	ld	a, (sd_rca_lo)
	ld	(hl), a
	inc	hl
	xor	a, a
	ld	(hl), a
	inc	hl
	ld	(hl), a
	ld	hl, cmd_buf
	call	sd_send_cmd_crc_slow
	ld	b, 6
	ld	hl, resp_buffer
	call	sd_read_resp_slow
	jr	nc, .Linit_acmd6
	ld	a, 7
	scf
	ret

	/* 7. CMD55(RCA) + ACMD6(bus_width=2 -> 4-bit) */
.Linit_acmd6:
	ld	hl, cmd_buf
	ld	(hl), 0x77
	inc	hl
	ld	a, (sd_rca_hi)
	ld	(hl), a
	inc	hl
	ld	a, (sd_rca_lo)
	ld	(hl), a
	inc	hl
	xor	a, a
	ld	(hl), a
	inc	hl
	ld	(hl), a
	ld	hl, cmd_buf
	call	sd_send_cmd_crc_slow
	ld	b, 6
	ld	hl, resp_buffer
	call	sd_read_resp_slow
	jr	nc, .Linit_acmd6_send
	ld	a, 8
	scf
	ret

.Linit_acmd6_send:
	ld	hl, cmd_buf
	ld	(hl), 0x46
	inc	hl
	xor	a, a
	ld	(hl), a
	inc	hl
	ld	(hl), a
	inc	hl
	ld	(hl), a
	inc	hl
	ld	(hl), 0x02		/* 4-bit bus width */
	ld	hl, cmd_buf
	call	sd_send_cmd_crc_slow
	ld	b, 6
	ld	hl, resp_buffer
	call	sd_read_resp_slow
	jr	nc, .Linit_ok
	ld	a, 9
	scf
	ret

.Linit_ok:
	xor	a, a			/* A = 0, Carry = 0 */
	ret
	.size	sd_init_card, .-sd_init_card

/* ============================================================================
 * Phase 5: Fast-Clock Command, 4-Lane CRC-16, and 512-Byte Sector R/W
 * ============================================================================ */

/*
 * sd_send_cmd_crc_fast
 *   Compute CRC-7 over 5 bytes at (HL), store at (HL+5), and send 6 bytes fast.
 */
	.globl	sd_send_cmd_crc_fast
	.type	sd_send_cmd_crc_fast, @function
sd_send_cmd_crc_fast:
	call	sd_crc7
	push	hl
	ld	de, 5
	add	hl, de
	ld	(hl), a
	pop	hl
	ld	b, 6
	jp	sd_send_cmd
	.size	sd_send_cmd_crc_fast, .-sd_send_cmd_crc_fast

/*
 * sd_send_idle_clocks_fast
 *   Send B fast SCLK pulses with CMD high-Z.
 */
	.globl	sd_send_idle_clocks_fast
	.type	sd_send_idle_clocks_fast, @function
sd_send_idle_clocks_fast:
	SD_CMD_DIR_IN
	ld	a, (PB_shadow)
	and	SCLK_MASK_INV
	ld	c, a
	out0	(PB_DR), c
.Lidle_fast_loop:
	SD_CLK_HIGH
	SD_CLK_LOW
	djnz	.Lidle_fast_loop
	ld	a, c
	ld	(PB_shadow), a
	ret
	.size	sd_send_idle_clocks_fast, .-sd_send_idle_clocks_fast

/*
 * sd_read_resp_fast
 *   Read 48-bit (B=6) SD response at full speed (no trailing clocks so CMD17
 *   can immediately poll DAT0 without missing the data start bit).
 *   Returns: Carry CLEAR, A=0 on success; Carry SET, A=0xFF on timeout.
 */
	.globl	sd_read_resp_fast
	.type	sd_read_resp_fast, @function
sd_read_resp_fast:
	SD_CMD_DIR_IN
	ld	a, (PB_shadow)
	and	SCLK_MASK_INV
	ld	c, a
	out0	(PB_DR), c

	ld	d, 64
.Lrf_wait:
	SD_CLK_LOW
	SD_CLK_HIGH
	in0	a, (PB_DR)
	bit	0, a
	jr	z, .Lrf_got_start
	dec	d
	jr	nz, .Lrf_wait

	SD_CLK_LOW
	ld	a, c
	ld	(PB_shadow), a
	ld	a, 0xFF
	scf
	ret

.Lrf_got_start:
	ld	e, 0
	ld	d, 7
.Lrf_b0:
	SD_CLK_LOW
	SD_CLK_HIGH
	in0	a, (PB_DR)
	rrca
	rl	e
	dec	d
	jr	nz, .Lrf_b0
	ld	(hl), e
	inc	hl
	dec	b
	jr	z, .Lrf_done

.Lrf_next_byte:
	ld	e, 0
	ld	d, 8
.Lrf_bit:
	SD_CLK_LOW
	SD_CLK_HIGH
	in0	a, (PB_DR)
	rrca
	rl	e
	dec	d
	jr	nz, .Lrf_bit
	ld	(hl), e
	inc	hl
	djnz	.Lrf_next_byte

.Lrf_done:
	SD_CLK_LOW
	ld	a, c
	ld	(PB_shadow), a
	xor	a, a
	ret
	.size	sd_read_resp_fast, .-sd_read_resp_fast

/*
 * sd_crc16_4lane
 *   Compute 4 independent 16-bit CRC-CCITT (0x1021) values over 512 bytes at
 *   (HL) for DAT0..DAT3, and interleave them MSB-first into 8 bytes at (DE).
 *   Destroys: A, BC, DE, HL, IX, IY
 */
	.globl	sd_crc16_4lane
	.type	sd_crc16_4lane, @function
sd_crc16_4lane:
	push	de			/* save output ptr */
	xor	a, a
	ld	(crc_l0), a
	ld	(crc_l0 + 1), a
	ld	(crc_l1), a
	ld	(crc_l1 + 1), a
	ld	(crc_l2), a
	ld	(crc_l2 + 1), a
	ld	(crc_l3), a
	ld	(crc_l3 + 1), a

	ld	bc, 512
.Lc16_byte_loop:
	push	bc
	ld	a, (hl)
	inc	hl
	push	hl

	/* Process high nibble (bits 7..4 -> lanes 3..0), then low nibble (bits 3..0) */
	ld	e, a			/* E = byte */
	ld	b, 2
.Lc16_nib_loop:
	push	bc
	/* Lane 0 (bit 4 of E if b==2, bit 0 if b==1 -> we shift E left 4 after) */
	/* Easier: test bit 4,5,6,7 of E */
	ld	hl, (crc_l0)
	ld	a, e
	rlca
	rlca
	rlca
	rlca				/* bit 4 -> bit 0 */
	call	.Lc16_step_lane
	ld	(crc_l0), hl

	ld	hl, (crc_l1)
	ld	a, e
	rlca
	rlca
	rlca				/* bit 5 -> bit 0 */
	call	.Lc16_step_lane
	ld	(crc_l1), hl

	ld	hl, (crc_l2)
	ld	a, e
	rlca
	rlca				/* bit 6 -> bit 0 */
	call	.Lc16_step_lane
	ld	(crc_l2), hl

	ld	hl, (crc_l3)
	ld	a, e
	rlca				/* bit 7 -> bit 0 */
	call	.Lc16_step_lane
	ld	(crc_l3), hl

	/* Shift low nibble into high nibble for second pass */
	ld	a, e
	rlca
	rlca
	rlca
	rlca
	ld	e, a
	pop	bc
	djnz	.Lc16_nib_loop

	pop	hl
	pop	bc
	dec	bc
	ld	a, b
	or	c
	jr	nz, .Lc16_byte_loop

	/* Interleave 16 bits of (crc_l3..crc_l0) into 8 bytes at (DE) */
	pop	hl			/* HL = output ptr (was DE) */
	ld	b, 8
.Lc16_pack_loop:
	xor	a, a
	call	.Lc16_shift_nibble	/* high nibble -> A[3:0] */
	rlca
	rlca
	rlca
	rlca
	ld	d, a
	xor	a, a
	call	.Lc16_shift_nibble	/* low nibble -> A[3:0] */
	or	d
	ld	(hl), a
	inc	hl
	djnz	.Lc16_pack_loop
	ret

.Lc16_step_lane:
	/* HL = 16-bit CRC, A[0] = input bit. Returns updated HL. */
	and	0x01
	bit	7, h
	jr	z, .Lc16_msb0
	xor	0x01
.Lc16_msb0:
	add	hl, hl
	or	a
	ret	z
	ld	a, l
	xor	0x21
	ld	l, a
	ld	a, h
	xor	0x10
	ld	h, a
	ret

.Lc16_shift_nibble:
	/* Shift MSB of crc_l3..crc_l0 into A[3:0] */
	push	hl
	ld	hl, (crc_l3)
	add	hl, hl
	ld	(crc_l3), hl
	rla
	ld	hl, (crc_l2)
	add	hl, hl
	ld	(crc_l2), hl
	rla
	ld	hl, (crc_l1)
	add	hl, hl
	ld	(crc_l1), hl
	rla
	ld	hl, (crc_l0)
	add	hl, hl
	ld	(crc_l0), hl
	rla
	and	0x0F
	pop	hl
	ret
	.size	sd_crc16_4lane, .-sd_crc16_4lane

/*
 * Helper: populate cmd_buf[1..4] from BC:DE (32-bit LBA), scaling << 9 if SDSC.
 */
.Lfill_lba_cmd:
	ld	(cmd_buf), a
	ld	a, (sd_is_sdhc)
	or	a
	jr	nz, .Llba_ready
	/* SDSC byte addressing: LBA << 9 (D->C, E->D, 0->E; B=0) */
	ld	b, d
	ld	c, e
	sla	c
	rl	b
	ld	d, c
	ld	e, 0
	ld	c, b
	ld	b, 0
	/* Wait: simpler: (BC:DE) << 9: high=D, mid_hi=E, mid_lo=0, lo=0 -> shifted by 1 */
.Llba_ready:
	ld	a, b
	ld	(cmd_buf + 1), a
	ld	a, c
	ld	(cmd_buf + 2), a
	ld	a, d
	ld	(cmd_buf + 3), a
	ld	a, e
	ld	(cmd_buf + 4), a
	ret

/* ============================================================================
 * sd_read_sector
 *   Read 512-byte sector at LBA BC:DE into (HL).
 *   Returns: Carry CLEAR, A=0 on success; Carry SET, A=err_code on error.
 * ============================================================================ */
	.globl	sd_read_sector
	.type	sd_read_sector, @function
sd_read_sector:
	push	hl			/* save dest buffer */
	ld	a, 0x51			/* CMD17 */
	call	.Lfill_lba_cmd
	ld	hl, cmd_buf
	call	sd_send_cmd_crc_fast
	ld	b, 6
	ld	hl, resp_buffer
	call	sd_read_resp_fast
	jr	nc, .Lrd_wait_start
	pop	hl
	ld	a, 1
	scf
	ret

.Lrd_wait_start:
	SD_DAT_DIR_IN
	ld	a, (PB_shadow)
	and	SCLK_MASK_INV
	ld	c, a
	ld	de, 0xFFFF		/* timeout */
.Lrd_poll_dat0:
	SD_CLK_LOW
	SD_CLK_HIGH
	in0	a, (PC_DR)
	bit	4, a			/* PC4 = DAT0 */
	jr	z, .Lrd_got_start
	dec	de
	ld	a, d
	or	e
	jr	nz, .Lrd_poll_dat0
	SD_CLK_LOW
	ld	a, c
	ld	(PB_shadow), a
	pop	hl
	ld	a, 2
	scf
	ret

.Lrd_got_start:
	SD_CLK_LOW
	ld	a, c
	ld	(PB_shadow), a

	pop	hl			/* HL = 512-byte dest */
	ld	bc, 512
	call	sd_read_bytes

	ld	hl, crc16_rx_buf
	ld	bc, 8
	call	sd_read_bytes

	/* 1 end-bit clock + 8 trailing clocks */
	ld	b, 9
	call	sd_send_idle_clocks_fast
	xor	a, a
	ret
	.size	sd_read_sector, .-sd_read_sector

/* ============================================================================
 * sd_write_sector
 *   Write 512-byte sector from (HL) to LBA BC:DE.
 *   Returns: Carry CLEAR, A=0 on success; Carry SET, A=err_code on error.
 * ============================================================================ */
	.globl	sd_write_sector
	.type	sd_write_sector, @function
sd_write_sector:
	push	hl			/* save src buffer */
	push	bc
	push	de
	ld	de, crc16_tx_buf
	call	sd_crc16_4lane
	pop	de
	pop	bc

	ld	a, 0x58			/* CMD24 */
	call	.Lfill_lba_cmd
	ld	hl, cmd_buf
	call	sd_send_cmd_crc_fast
	ld	b, 6
	ld	hl, resp_buffer
	call	sd_read_resp_fast
	jr	nc, .Lwr_send_data
	pop	hl
	ld	a, 1
	scf
	ret

.Lwr_send_data:
	ld	b, 8
	call	sd_send_idle_clocks_fast

	SD_DAT_DIR_OUT
	ld	a, (pc_low_mask)
	ld	d, a
	ld	a, (PB_shadow)
	and	SCLK_MASK_INV
	ld	c, a

	/* Start bit nibble (0x0) */
	SD_CLK_LOW
	ld	a, d
	out0	(PC_DR), a
	SD_CLK_HIGH
	SD_CLK_LOW
	ld	a, c
	ld	(PB_shadow), a

	/* 512 data bytes (DAT remains driven) */
	pop	hl
	ld	bc, 512
	call	sd_write_bytes_nodir

	/* 8 CRC-16 bytes (DAT remains driven) */
	ld	hl, crc16_tx_buf
	ld	bc, 8
	call	sd_write_bytes_nodir

	/* End bit nibble (0xF) */
	ld	a, (pc_low_mask)
	or	DAT_MASK
	ld	d, a
	ld	a, (PB_shadow)
	and	SCLK_MASK_INV
	ld	c, a
	SD_CLK_LOW
	ld	a, d
	out0	(PC_DR), a
	SD_CLK_HIGH
	SD_CLK_LOW
	ld	a, c
	ld	(PB_shadow), a
	SD_DAT_DIR_IN

	/* Poll up to 8 clocks for CRC status start bit (DAT0 == 0) */
	ld	b, 8
.Lwr_wait_stat:
	SD_CLK_LOW
	SD_CLK_HIGH
	in0	a, (PC_DR)
	bit	4, a
	jr	z, .Lwr_got_stat_start
	djnz	.Lwr_wait_stat
	ld	a, 0xFF
	ld	(sd_last_crc_status), a
	jr	.Lwr_busy_wait_entry

.Lwr_got_stat_start:
	/* Read 3-bit CRC status token (010 = accepted) */
	ld	e, 0
	ld	b, 3
.Lwr_stat_loop:
	SD_CLK_LOW
	SD_CLK_HIGH
	in0	a, (PC_DR)
	and	0x10			/* PC4 = DAT0 */
	jr	z, .Lwr_stat0
	scf
	jr	.Lwr_stat_sh
.Lwr_stat0:
	or	a
.Lwr_stat_sh:
	rl	e
	djnz	.Lwr_stat_loop
	ld	a, e
	and	0x07
	ld	(sd_last_crc_status), a

	/* 1 clock for CRC status end bit + 1 clock for busy start */
	SD_CLK_LOW
	SD_CLK_HIGH
	SD_CLK_LOW
	SD_CLK_HIGH

.Lwr_busy_wait_entry:
	/* Poll DAT0 busy (LOW) until HIGH (~250 ms timeout) */
	ld	b, 8
.Lwr_busy_outer:
	ld	de, 0xFFFF
.Lwr_busy_poll:
	SD_CLK_LOW
	SD_CLK_HIGH
	in0	a, (PC_DR)
	bit	4, a
	jr	nz, .Lwr_busy_done
	dec	de
	ld	a, d
	or	e
	jr	nz, .Lwr_busy_poll
	djnz	.Lwr_busy_outer
	SD_CLK_LOW
	ld	a, c
	ld	(PB_shadow), a
	ld	a, 2
	scf
	ret

.Lwr_busy_done:
	SD_CLK_LOW
	ld	a, c
	ld	(PB_shadow), a
	ld	b, 8
	call	sd_send_idle_clocks_fast

	ld	a, (sd_last_crc_status)
	cp	0x02			/* 010 = Data accepted */
	jr	z, .Lwr_ok
	ld	a, 3
	scf
	ret
.Lwr_ok:
	xor	a, a
	ret
	.size	sd_write_sector, .-sd_write_sector

/* ============================================================================
 * sd_write_bytes
 *   Write BC bytes to SD card over DAT3..DAT0 (PC7..PC4), 2x unrolled.
 *   BC = number of bytes to write (0 -> returns immediately)
 *   HL = source buffer address
 * Destroys: A, BC, DE, HL, IX
 * ============================================================================ */
	.globl	sd_write_bytes
	.type	sd_write_bytes, @function
sd_write_bytes:
	ld	a, b
	or	c
	ret	z

	SD_DAT_DIR_OUT
	call	sd_write_bytes_nodir
	SD_DAT_DIR_IN
	ret
	.size	sd_write_bytes, .-sd_write_bytes

/*
 * sd_write_bytes_nodir
 *   Same as sd_write_bytes, but assumes DAT3..DAT0 are already outputs and
 *   leaves them as outputs on return (used for seamless data+CRC writes).
 */
sd_write_bytes_nodir:
	push	bc
	pop	ix			/* IX = byte count */

	ld	a, (pc_low_mask)
	ld	d, a			/* D = preserved PC3..PC0 */
	ld	a, (PB_shadow)
	ld	c, a			/* C = Port B shadow */

	/* If odd byte count, write 1 byte first */
	ld	a, ixl
	bit	0, a
	jr	z, .Lwr_even
	SD_WRITE_BYTE_INLINE
	dec	ix
	ld	a, ixl
	or	ixh
	jr	z, .Lwr_done

.Lwr_even:
	/* 2x unrolled loop */
.Lwr_loop:
	SD_WRITE_BYTE_INLINE
	SD_WRITE_BYTE_INLINE
	dec	ix
	dec	ix
	ld	a, ixl
	or	ixh
	jr	nz, .Lwr_loop

.Lwr_done:
	SD_CLK_LOW
	ld	a, c
	ld	(PB_shadow), a
	ret

/* ============================================================================
 * sd_read_bytes
 *   Read BC bytes from SD card over DAT3..DAT0 (PC7..PC4), 2x unrolled.
 *   BC = number of bytes to read (0 -> returns immediately)
 *   HL = destination buffer address
 * Destroys: A, BC, DE, HL, IX
 * ============================================================================ */
	.globl	sd_read_bytes
	.type	sd_read_bytes, @function
sd_read_bytes:
	ld	a, b
	or	c
	ret	z

	push	bc
	pop	ix			/* IX = byte count */

	SD_DAT_DIR_IN
	ld	a, (PB_shadow)
	ld	c, a			/* C = Port B shadow */

	/* If odd byte count, read 1 byte first */
	ld	a, ixl
	bit	0, a
	jr	z, .Lrd_even
	SD_READ_BYTE_INLINE
	dec	ix
	ld	a, ixl
	or	ixh
	jr	z, .Lrd_done

.Lrd_even:
	/* 2x unrolled loop */
.Lrd_loop:
	SD_READ_BYTE_INLINE
	SD_READ_BYTE_INLINE
	dec	ix
	dec	ix
	ld	a, ixl
	or	ixh
	jr	nz, .Lrd_loop

.Lrd_done:
	SD_CLK_LOW
	ld	a, c
	ld	(PB_shadow), a
	ret
	.size	sd_read_bytes, .-sd_read_bytes

/* ============================================================================
 * Read-Only Data & BSS
 * ============================================================================ */
	.section .rodata,"a",@progbits
cmd0_buffer:
	.byte	0x40, 0x00, 0x00, 0x00, 0x00, 0x95
cmd8_buffer:
	.byte	0x48, 0x00, 0x00, 0x01, 0xAA, 0x87

	.bss
PB_shadow:
	.space	1
pc_low_mask:
	.space	1
resp_buffer:
	.space	17
cmd_buf:
	.space	6
cid_buffer:
	.space	17
sd_rca_hi:
	.space	1
sd_rca_lo:
	.space	1
sd_is_sdhc:
	.space	1
crc_l0:
	.space	2
crc_l1:
	.space	2
crc_l2:
	.space	2
crc_l3:
	.space	2
crc16_rx_buf:
	.space	8
crc16_tx_buf:
	.space	8
sd_last_crc_status:
	.space	1
