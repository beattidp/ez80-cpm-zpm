/*
 * Phase 1 Hardware Bring-Up: UART0 Console + 4-Bit SD Sector 0 Smoke Test
 */

	.file	"phase1_smoke.s"
	.gas
	.cpu	eZ80F91

	.section .text.z80,"ax",@progbits
	.assume	adl=0

	.globl	phase1_smoke_test
	.type	phase1_smoke_test, @function
phase1_smoke_test:
	call	uart0_init

	ld	hl, str_banner
	call	uart0_puts

.Linit_retry:
	ld	hl, str_sd_init
	call	uart0_puts

	call	sd_gpio_init
	call	sd_init_card
	jr	nc, .Linit_ok

	/* SD init failed */
	push	af
	ld	hl, str_failed
	call	uart0_puts
	pop	af
	call	uart0_put_hex8
	ld	hl, str_retry
	call	uart0_puts
	call	bios_conin
	call	uart0_crlf
	jr	.Linit_retry

.Linit_ok:
	ld	hl, str_ok
	call	uart0_puts

.Lread_lba0:
	ld	bc, 0
	ld	de, 0
	ld	hl, smoke_sector_buf
	call	sd_read_sector
	jr	nc, .Lread_ok

	push	af
	ld	hl, str_read_fail
	call	uart0_puts
	pop	af
	call	uart0_put_hex8
	ld	hl, str_close_paren
	call	uart0_puts
	jr	.Lecho_prompt

.Lread_ok:
	ld	hl, str_read_ok
	call	uart0_puts

	/* Dump first 64 bytes (0x000..0x03F) */
	ld	hl, smoke_sector_buf
	ld	de, 0x0000
	ld	b, 4
	call	dump_hex_lines

	/* Dump last 16 bytes (0x1F0..0x1FF, MBR 55 AA signature) */
	ld	hl, smoke_sector_buf + 0x01F0
	ld	de, 0x01F0
	ld	b, 1
	call	dump_hex_lines

.Lecho_prompt:
	ld	hl, str_echo
	call	uart0_puts

.Lecho_loop:
	call	bios_const
	or	a, a
	jr	z, .Lecho_loop
	call	bios_conin
	cp	'r'
	jr	z, .Lre_read
	cp	'R'
	jr	z, .Lre_read
	cp	0x0D
	jr	nz, .Lecho_char
	call	uart0_crlf
	jr	.Lecho_loop
.Lecho_char:
	ld	c, a
	call	bios_conout
	jr	.Lecho_loop

.Lre_read:
	call	uart0_crlf
	jr	.Lread_lba0
	.size	phase1_smoke_test, .-phase1_smoke_test

/* ============================================================================
 * dump_hex_lines: Dump B lines of 16 bytes starting at HL, offset DE
 * ============================================================================ */
dump_hex_lines:
.Lline_loop:
	push	bc
	push	hl
	push	de

	/* Print 16-bit offset DE */
	ld	a, d
	call	uart0_put_hex8
	ld	a, e
	call	uart0_put_hex8
	ld	a, ':'
	call	uart0_putc
	ld	a, ' '
	call	uart0_putc

	/* Print 16 hex bytes */
	ld	b, 16
.Lhex_byte:
	ld	a, (hl)
	call	uart0_put_hex8
	ld	a, ' '
	call	uart0_putc
	inc	hl
	djnz	.Lhex_byte

	/* Print ASCII representation */
	ld	a, '|'
	call	uart0_putc
	pop	de
	pop	hl
	push	de
	ld	b, 16
.Lascii_byte:
	ld	a, (hl)
	cp	0x20
	jr	c, .Ldot
	cp	0x7F
	jr	c, .Lemit_ascii
.Ldot:
	ld	a, '.'
.Lemit_ascii:
	call	uart0_putc
	inc	hl
	djnz	.Lascii_byte
	ld	a, '|'
	call	uart0_putc
	call	uart0_crlf

	pop	de
	/* Advance offset DE by 16 */
	push	hl
	ld	hl, 16
	add	hl, de
	ex	de, hl
	pop	hl

	pop	bc
	djnz	.Lline_loop
	ret

	.section .rodata,"a",@progbits
str_banner:
	.asciz	"\r\neZ80F91 CP/M 2.2 Bring-Up (Phase 1)\r\n"
str_sd_init:
	.asciz	"Initializing 4-bit SD card... "
str_ok:
	.asciz	"OK\r\n"
str_failed:
	.asciz	"FAILED (err=0x"
str_retry:
	.asciz	")\r\nPress any key to retry...\r\n"
str_read_fail:
	.asciz	"Read LBA 0 FAILED (err=0x"
str_close_paren:
	.asciz	")\r\n"
str_read_ok:
	.asciz	"Read LBA 0 OK:\r\n"
str_echo:
	.asciz	"Echo test (press 'r' to re-read LBA 0): \r\n"

	.bss
smoke_sector_buf:
	.space	512
