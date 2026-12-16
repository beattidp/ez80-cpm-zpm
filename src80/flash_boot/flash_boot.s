/*
 * eZ80F91 On-Chip Flash Bootstrapper (Z80 Mode, MBASE = 0x82)
 *
 * Initializes UART0 and 4-bit SD card, validates the "EZ80CPM2" boot header
 * at LBA 1, loads CP/M 2.2 into CS1 SRAM (0x810000 + 0x80D400), and boots.
 */

	.file	"flash_boot.s"
	.gas
	.cpu	eZ80F91

	.section .text.z80,"ax",@progbits
	.assume	adl=0

	.globl	flash_boot_main
	.type	flash_boot_main, @function
flash_boot_main:
	call	uart0_init

	ld	hl, str_boot_banner
	call	uart0_puts

.Lretry_boot:
	call	sd_gpio_init
	call	sd_init_card
	jr	nc, .Lsd_ok

	push	af
	ld	hl, str_no_sd
	call	uart0_puts
	pop	af
	call	uart0_put_hex8
	ld	hl, str_press_key
	call	uart0_puts
	call	bios_conin
	call	uart0_crlf
	jr	.Lretry_boot

.Lsd_ok:
	/* Read boot header at LBA 1 */
	ld	bc, 0
	ld	de, 1
	ld	hl, boot_sector_buf
	call	sd_read_sector
	jr	nc, .Lhdr_read_ok

	push	af
	ld	hl, str_hdr_err
	call	uart0_puts
	pop	af
	call	uart0_put_hex8
	ld	hl, str_press_key
	call	uart0_puts
	call	bios_conin
	call	uart0_crlf
	jr	.Lretry_boot

.Lhdr_read_ok:
	/* Verify 8-byte magic "EZ80CPM2" */
	ld	hl, boot_sector_buf
	ld	de, str_magic
	ld	b, 8
.Lchk_magic:
	ld	a, (de)
	cp	(hl)
	jr	nz, .Lbad_magic
	inc	hl
	inc	de
	djnz	.Lchk_magic
	jr	.Lmagic_ok

.Lbad_magic:
	ld	hl, str_no_bootimg
	call	uart0_puts
	call	bios_conin
	call	uart0_crlf
	jr	.Lretry_boot

.Lmagic_ok:
	ld	hl, str_loading
	call	uart0_puts

	/* Save stub_sectors (+8) and cpm_sectors (+10) */
	ld	a, (boot_sector_buf + 8)
	ld	(boot_stub_secs), a
	ld	hl, (boot_sector_buf + 10)
	ld	(boot_cpm_secs), hl

	/* Load startup stub from LBA 2 -> 0x810000 */
	ld	hl, 0x0000
	ld	(boot_dst_ptr), hl
	ld	a, 0x81
	ld	(boot_dst_ptr + 2), a

	ld	bc, 2
	ld	(boot_cur_lba), bc
	ld	a, (boot_stub_secs)
	ld	b, a
	call	load_sectors_loop
	jr	c, .Lload_fail

	/* Load CP/M 2.2 + BIOS from next LBA -> 0x80D400 */
	ld	hl, 0xD400
	ld	(boot_dst_ptr), hl
	ld	a, 0x80
	ld	(boot_dst_ptr + 2), a

	ld	a, (boot_cpm_secs)	/* < 256 sectors */
	ld	b, a
	call	load_sectors_loop
	jr	c, .Lload_fail

	ld	hl, str_booting
	call	uart0_puts
	jp.lil	flash_jump_cpm_adl

.Lload_fail:
	push	af
	ld	hl, str_load_err
	call	uart0_puts
	pop	af
	call	uart0_put_hex8
	ld	hl, str_press_key
	call	uart0_puts
	call	bios_conin
	call	uart0_crlf
	jp	.Lretry_boot
	.size	flash_boot_main, .-flash_boot_main

/* ============================================================================
 * load_sectors_loop: Read B sectors starting at boot_cur_lba -> boot_dst_ptr
 *   Returns: Carry=0 on OK; Carry=1, A=err on failure
 * ============================================================================ */
load_sectors_loop:
	ld	a, b
	or	a, a
	ret	z
.Lsec_loop:
	push	bc
	ld	bc, 0
	ld	de, (boot_cur_lba)
	ld	hl, boot_sector_buf
	call	sd_read_sector
	pop	bc
	ret	c

	call.lil flash_copy_512_adl
	ld	a, '.'
	call	uart0_putc

	ld	hl, (boot_cur_lba)
	inc	hl
	ld	(boot_cur_lba), hl
	djnz	.Lsec_loop
	or	a, a
	ret

	.section .rodata,"a",@progbits
str_magic:
	.ascii	"EZ80CPM2"
str_boot_banner:
	.asciz	"\r\neZ80F91 Flash Bootstrap v0.1\r\n"
str_no_sd:
	.asciz	"ERROR: SD card not present or init failed (0x"
str_hdr_err:
	.asciz	"ERROR: Failed to read boot header (0x"
str_press_key:
	.asciz	").\r\nInsert SD card and press any key to retry...\r\n"
str_no_bootimg:
	.asciz	"ERROR: No valid CP/M boot image on SD card.\r\nPress any key to retry...\r\n"
str_loading:
	.asciz	"Loading CP/M 2.2 from SD"
str_load_err:
	.asciz	"\r\nERROR: SD read failed during load (0x"
str_booting:
	.asciz	" OK\r\nBooting CP/M 2.2...\r\n"

	.bss
	.globl	boot_sector_buf, boot_dst_ptr
boot_sector_buf:
	.space	512
boot_dst_ptr:
	.space	3
boot_cur_lba:
	.space	2
boot_stub_secs:
	.space	1
boot_cpm_secs:
	.space	2
