/*
 * Anz1 rev1.0 Stage-2 Multi-OS Boot Manager (Z80 Mode, MBASE = 0x00)
 *
 * Reads the 256-byte Boot Config Page (M25PE80 Page 127 = 0x007F00), displays
 * an interactive UART0 menu with timeout countdown, and boots either:
 *   [1] CP/M 2.2   (EZ80CPM2 image at cfg.cpm_base_page, default 2048 / 0x080000)
 *   [2] LS-DOS 6.2 (IPL sector(s) at cfg.lsdos_base_page, default 128 / 0x008000 -> 0x4300)
 *
 * Config Page layout (256 bytes at Page 127 / 0x007F00):
 *   +0x00 (4 B): magic           = "AZ1B"
 *   +0x04 (1 B): version         = 1
 *   +0x05 (1 B): default_os      = 1 (CP/M) or 2 (LS-DOS)
 *   +0x06 (1 B): timeout_sec     = countdown seconds (0 = wait forever)
 *   +0x07 (1 B): uart_brg_l      = UART0 BRG low byte (32 = 38400 @ 19.6608 MHz)
 *   +0x08 (2 B): cpm_base_page   = 2048 (0x0800)
 *   +0x0A (2 B): lsdos_base_page = 128  (0x0080)
 *   +0x0C (1 B): lsdos_ipl_pages = 1
 *   +0x0D (1 B): flags           = 0 (reserved)
 *   +0x0E (2 B): checksum        = 16-bit additive sum of bytes 0x00..0x0D
 *   +0x10..FF:   zero padding
 */

	.file	"stage2_main.s"
	.gas
	.cpu	eZ80F92

	.equ	CFG_PAGE_NUM,		127
	.equ	CFG_VERSION,		1
	.equ	CFG_OS_CPM,		1
	.equ	CFG_OS_LSDOS,		2
	.equ	CFG_DEF_TIMEOUT,	3
	.equ	CFG_DEF_UART_BRG,	32
	.equ	CFG_DEF_CPM_PAGE,	2048
	.equ	CFG_DEF_LSDOS_PAGE,	128
	.equ	CFG_DEF_LSDOS_PGS,	1

	.equ	CFG_OFF_MAGIC,		0
	.equ	CFG_OFF_VERSION,	4
	.equ	CFG_OFF_DEFAULT_OS,	5
	.equ	CFG_OFF_TIMEOUT,	6
	.equ	CFG_OFF_UART_BRG,	7
	.equ	CFG_OFF_CPM_PAGE,	8
	.equ	CFG_OFF_LSDOS_PAGE,	10
	.equ	CFG_OFF_LSDOS_PGS,	12
	.equ	CFG_OFF_FLAGS,		13
	.equ	CFG_OFF_CHECKSUM,	14

	.equ	LSDOS_IPL_ADDR,		0x4300
	.equ	MOD4_OPREG,		0x04
	.equ	OPREG_ROM_DIS,		0x02

	.section .text.z80,"ax",@progbits
	.assume	adl=0

	.globl	stage2_main
	.type	stage2_main, @function
stage2_main:
	ld	a, CFG_DEF_UART_BRG
	call	uart0_init_brg

	ld	hl, str_banner
	call	uart0_puts

.Lspi_retry:
	call	m25pe80_init
	jr	nc, .Lspi_ok

	push	af
	ld	hl, str_spi_err
	call	uart0_puts
	pop	af
	call	uart0_put_hex8
	ld	hl, str_retry
	call	uart0_puts
	call	bios_conin
	call	uart0_crlf
	jr	.Lspi_retry

.Lspi_ok:
	/* Load Boot Config Page (Page 127 = 0x007F00) */
	ld	de, CFG_PAGE_NUM
	ld	hl, cfg_buf
	call	m25pe80_read_page
	call	validate_cfg
	jr	nc, .Lcfg_valid

	call	load_default_cfg
	ld	hl, str_cfg_default
	call	uart0_puts
	jr	.Lmenu_start

.Lcfg_valid:
	/* Apply configured UART BRG if non-zero and different from 32 */
	ld	a, (cfg_buf + CFG_OFF_UART_BRG)
	or	a, a
	jr	z, .Lcfg_uart_ok
	cp	CFG_DEF_UART_BRG
	jr	z, .Lcfg_uart_ok
	call	uart0_init_brg
.Lcfg_uart_ok:
	ld	hl, str_cfg_ok
	call	uart0_puts

.Lmenu_start:
	call	print_menu

	/* Run countdown if timeout_sec > 0 */
	ld	a, (cfg_buf + CFG_OFF_TIMEOUT)
	or	a, a
	jr	z, .Lwait_key

	ld	b, a
	ld	hl, str_autoboot
	call	uart0_puts
.Lcnt_loop:
	ld	a, b
	call	put_dec_small
	ld	hl, str_dots
	call	uart0_puts

	call	wait_one_sec_or_key
	jr	c, .Lhandle_key		/* Key pressed in A -> cancel countdown */
	djnz	.Lcnt_loop

	call	uart0_crlf
	ld	a, (cfg_buf + CFG_OFF_DEFAULT_OS)
	cp	CFG_OS_LSDOS
	jr	z, .Ldo_lsdos
	jr	.Ldo_cpm

.Lwait_key:
	call	bios_conin

.Lhandle_key:
	/* Fold lowercase 'a'..'z' to uppercase */
	cp	'a'
	jr	c, .Lkey_uc
	cp	'z' + 1
	jr	nc, .Lkey_uc
	sub	a, 0x20
.Lkey_uc:
	push	af
	call	uart0_putc
	call	uart0_crlf
	pop	af

	cp	'1'
	jr	z, .Ldo_cpm
	cp	'2'
	jr	z, .Ldo_lsdos
	cp	'D'
	jr	z, .Ldo_toggle_default
	cp	'T'
	jr	z, .Ldo_cycle_timeout
	cp	'S'
	jr	z, .Ldo_save_cfg
	cp	0x0D			/* Enter boots default OS */
	jr	nz, .Lmenu_start

	ld	a, (cfg_buf + CFG_OFF_DEFAULT_OS)
	cp	CFG_OS_LSDOS
	jr	z, .Ldo_lsdos

.Ldo_cpm:
	call	boot_cpm
	jr	.Lmenu_start

.Ldo_lsdos:
	call	boot_lsdos
	jr	.Lmenu_start

.Ldo_toggle_default:
	ld	a, (cfg_buf + CFG_OFF_DEFAULT_OS)
	cp	CFG_OS_LSDOS
	jr	z, .Lset_def_cpm
	ld	a, CFG_OS_LSDOS
	jr	.Lset_def_store
.Lset_def_cpm:
	ld	a, CFG_OS_CPM
.Lset_def_store:
	ld	(cfg_buf + CFG_OFF_DEFAULT_OS), a
	jr	.Lmenu_start

.Ldo_cycle_timeout:
	ld	a, (cfg_buf + CFG_OFF_TIMEOUT)
	cp	0
	jr	z, .Lto_3
	cp	3
	jr	z, .Lto_5
	cp	5
	jr	z, .Lto_9
	xor	a, a
	jr	.Lto_store
.Lto_3:
	ld	a, 3
	jr	.Lto_store
.Lto_5:
	ld	a, 5
	jr	.Lto_store
.Lto_9:
	ld	a, 9
.Lto_store:
	ld	(cfg_buf + CFG_OFF_TIMEOUT), a
	jp	.Lmenu_start

.Ldo_save_cfg:
	call	compute_cfg_checksum
	ld	(cfg_buf + CFG_OFF_CHECKSUM), hl
	ld	de, CFG_PAGE_NUM
	ld	hl, cfg_buf
	call	m25pe80_write_page
	jr	c, .Lsave_err
	ld	hl, str_saved
	call	uart0_puts
	jp	.Lmenu_start
.Lsave_err:
	ld	hl, str_save_err
	call	uart0_puts
	jp	.Lmenu_start
	.size	stage2_main, .-stage2_main

/* ============================================================================
 * boot_cpm: Validate "EZ80CPM2" at cfg.cpm_base_page, load stub+CP/M, jump
 * ============================================================================ */
boot_cpm:
	ld	de, (cfg_buf + CFG_OFF_CPM_PAGE)
	ld	(cur_page), de
	ld	hl, stage2_page_buf
	call	m25pe80_read_page
	jr	c, .Lcpm_read_err

	/* Verify 8-byte magic "EZ80CPM2" */
	ld	hl, stage2_page_buf
	ld	de, str_cpm_magic
	ld	b, 8
.Lchk_cpm_magic:
	ld	a, (de)
	cp	(hl)
	jr	nz, .Lcpm_bad_magic
	inc	hl
	inc	de
	djnz	.Lchk_cpm_magic

	ld	hl, str_load_cpm
	call	uart0_puts

	/* Extract header fields: stub_pages(+8), cpm_pages(+10), stub_load(+16), cpm_load(+20), entry(+24) */
	ld	a, (stage2_page_buf + 8)
	ld	(stub_pages_cnt), a
	ld	hl, (stage2_page_buf + 10)
	ld	(cpm_pages_cnt), hl

	ld	hl, (stage2_page_buf + 16)
	ld	(stage2_dst_ptr), hl
	ld	a, (stage2_page_buf + 18)
	ld	(stage2_dst_ptr + 2), a

	ld	hl, (stage2_page_buf + 24)
	ld	(stage2_entry_ptr), hl
	ld	a, (stage2_page_buf + 26)
	ld	(stage2_entry_ptr + 2), a

	/* Save cpm_load before stage2_page_buf is overwritten during stub load */
	ld	hl, (stage2_page_buf + 20)
	ld	(saved_cpm_load), hl
	ld	a, (stage2_page_buf + 22)
	ld	(saved_cpm_load + 2), a

	/* Advance to first stub page */
	ld	hl, (cur_page)
	inc	hl
	ld	(cur_page), hl

	/* Load stub_pages -> stub_load */
	ld	a, (stub_pages_cnt)
	ld	b, a
	call	load_pages_loop
	jr	c, .Lcpm_read_err

	/* Load cpm_pages -> saved_cpm_load */
	ld	hl, (saved_cpm_load)
	ld	(stage2_dst_ptr), hl
	ld	a, (saved_cpm_load + 2)
	ld	(stage2_dst_ptr + 2), a

	ld	a, (cpm_pages_cnt)
	ld	b, a
	call	load_pages_loop
	jr	c, .Lcpm_read_err

	ld	hl, str_boot_ok
	call	uart0_puts
	jp.lil	stage2_jump_adl

.Lcpm_bad_magic:
	ld	hl, str_no_cpm
	jp	uart0_puts

.Lcpm_read_err:
	ld	hl, str_read_err
	jp	uart0_puts

/* ============================================================================
 * load_pages_loop: Read B 256-byte pages from cur_page -> stage2_dst_ptr
 * ============================================================================ */
load_pages_loop:
	ld	a, b
	or	a, a
	ret	z
.Lpg_loop:
	push	bc
	ld	de, (cur_page)
	ld	hl, stage2_page_buf
	call	m25pe80_read_page
	pop	bc
	ret	c

	call.lil stage2_copy_256_adl
	ld	a, '.'
	call	uart0_putc

	ld	hl, (cur_page)
	inc	hl
	ld	(cur_page), hl
	djnz	.Lpg_loop
	or	a, a
	ret

/* ============================================================================
 * boot_lsdos: Load lsdos_ipl_pages from cfg.lsdos_base_page -> 0x4300, jump
 * ============================================================================ */
boot_lsdos:
	ld	de, (cfg_buf + CFG_OFF_LSDOS_PAGE)
	ld	(cur_page), de
	ld	hl, LSDOS_IPL_ADDR
	ld	(lsdos_dst), hl

	ld	a, (cfg_buf + CFG_OFF_LSDOS_PGS)
	or	a, a
	jr	nz, .Llsdos_cnt_ok
	ld	a, 1
.Llsdos_cnt_ok:
	ld	b, a

.Llsdos_loop:
	push	bc
	ld	de, (cur_page)
	ld	hl, (lsdos_dst)
	call	m25pe80_read_page
	pop	bc
	jr	c, .Llsdos_err

	ld	hl, (lsdos_dst)
	ld	de, 256
	add	hl, de
	ld	(lsdos_dst), hl
	ld	hl, (cur_page)
	inc	hl
	ld	(cur_page), hl
	djnz	.Llsdos_loop

	/* Reject erased flash (0xFF at 0x4300) */
	ld	a, (LSDOS_IPL_ADDR)
	cp	0xFF
	jr	z, .Llsdos_empty

	ld	hl, str_boot_lsdos
	call	uart0_puts
	ld	a, OPREG_ROM_DIS
	out0	(MOD4_OPREG), a
	jp	LSDOS_IPL_ADDR

.Llsdos_empty:
	ld	hl, str_no_lsdos
	jp	uart0_puts

.Llsdos_err:
	ld	hl, str_read_err
	jp	uart0_puts

/* ============================================================================
 * Config helpers: validate_cfg, load_default_cfg, compute_cfg_checksum
 * ============================================================================ */
validate_cfg:
	ld	hl, cfg_buf
	ld	de, str_cfg_magic
	ld	b, 4
.Lchk_cfg_m:
	ld	a, (de)
	cp	(hl)
	jr	nz, .Lcfg_bad
	inc	hl
	inc	de
	djnz	.Lchk_cfg_m

	call	compute_cfg_checksum
	ld	de, (cfg_buf + CFG_OFF_CHECKSUM)
	or	a, a
	sbc	hl, de
	jr	nz, .Lcfg_bad
	or	a, a			/* CF = 0: valid */
	ret
.Lcfg_bad:
	scf				/* CF = 1: invalid */
	ret

compute_cfg_checksum:
	ld	hl, 0
	ld	de, cfg_buf
	ld	b, CFG_OFF_CHECKSUM
.Lcsum_loop:
	ld	a, (de)
	add	a, l
	ld	l, a
	jr	nc, .Lcsum_nc
	inc	h
.Lcsum_nc:
	inc	de
	djnz	.Lcsum_loop
	ret

load_default_cfg:
	/* Zero cfg_buf (256 bytes) */
	ld	hl, cfg_buf
	ld	b, 0
	xor	a, a
.Lclr_cfg:
	ld	(hl), a
	inc	hl
	djnz	.Lclr_cfg

	ld	hl, str_cfg_magic
	ld	de, cfg_buf
	ld	bc, 4
	ldir

	ld	a, CFG_VERSION
	ld	(cfg_buf + CFG_OFF_VERSION), a
	ld	a, CFG_OS_CPM
	ld	(cfg_buf + CFG_OFF_DEFAULT_OS), a
	ld	a, CFG_DEF_TIMEOUT
	ld	(cfg_buf + CFG_OFF_TIMEOUT), a
	ld	a, CFG_DEF_UART_BRG
	ld	(cfg_buf + CFG_OFF_UART_BRG), a
	ld	hl, CFG_DEF_CPM_PAGE
	ld	(cfg_buf + CFG_OFF_CPM_PAGE), hl
	ld	hl, CFG_DEF_LSDOS_PAGE
	ld	(cfg_buf + CFG_OFF_LSDOS_PAGE), hl
	ld	a, CFG_DEF_LSDOS_PGS
	ld	(cfg_buf + CFG_OFF_LSDOS_PGS), a
	call	compute_cfg_checksum
	ld	(cfg_buf + CFG_OFF_CHECKSUM), hl
	ret

/* ============================================================================
 * UI helpers: print_menu, put_dec_small, wait_one_sec_or_key
 * ============================================================================ */
print_menu:
	ld	hl, str_menu_hdr
	call	uart0_puts
	ld	hl, str_menu_items
	call	uart0_puts
	ld	hl, str_cur_def
	call	uart0_puts
	ld	a, (cfg_buf + CFG_OFF_DEFAULT_OS)
	cp	CFG_OS_LSDOS
	jr	z, .Lpr_lsdos
	ld	hl, str_name_cpm
	jr	.Lpr_os
.Lpr_lsdos:
	ld	hl, str_name_lsdos
.Lpr_os:
	call	uart0_puts
	ld	hl, str_cur_to
	call	uart0_puts
	ld	a, (cfg_buf + CFG_OFF_TIMEOUT)
	call	put_dec_small
	ld	hl, str_menu_end
	jp	uart0_puts

put_dec_small:
	/* Print 0..9 as ASCII digit (clamps >9 to '9') */
	cp	10
	jr	c, .Ldig_ok
	ld	a, 9
.Ldig_ok:
	add	a, '0'
	jp	uart0_putc

wait_one_sec_or_key:
	/* Roughly 1 s delay at 19.6608 MHz while polling UART0 RX */
	push	bc
	ld	c, 16
.Louter:
	ld	de, 0xFFFF
.Linner:
	call	bios_const
	or	a, a
	jr	nz, .Lgot_key
	dec	de
	ld	a, d
	or	a, e
	jr	nz, .Linner
	dec	c
	jr	nz, .Louter
	pop	bc
	or	a, a			/* CF = 0: timeout */
	ret
.Lgot_key:
	pop	bc
	call	bios_conin
	scf				/* CF = 1: key in A */
	ret

	.section .rodata,"a",@progbits
str_cfg_magic:
	.ascii	"AZ1B"
str_cpm_magic:
	.ascii	"EZ80CPM2"
str_banner:
	.asciz	"\r\nAnz1 Multi-OS Boot Manager v0.1\r\n"
str_spi_err:
	.asciz	"M25PE80 RDID mismatch (0x"
str_retry:
	.asciz	"), press any key to retry...\r\n"
str_cfg_ok:
	.asciz	"Boot config loaded from page 127 (0x007F00).\r\n"
str_cfg_default:
	.asciz	"No valid boot config at 0x007F00 (using defaults).\r\n"
str_menu_hdr:
	.asciz	"\r\n--- Anz1 Boot Menu ---\r\n"
str_menu_items:
	.asciz	"  [1] CP/M 2.2   (0x080000)\r\n  [2] LS-DOS 6.2 (0x008000)\r\n  [D] Toggle default OS\r\n  [T] Cycle timeout (0/3/5/9s)\r\n  [S] Save config to 0x007F00\r\n"
str_cur_def:
	.asciz	"Default: "
str_name_cpm:
	.asciz	"CP/M 2.2"
str_name_lsdos:
	.asciz	"LS-DOS 6.2"
str_cur_to:
	.asciz	" | Timeout: "
str_menu_end:
	.asciz	"s\r\nSelect> "
str_autoboot:
	.asciz	"Autoboot in "
str_dots:
	.asciz	"... "
str_load_cpm:
	.asciz	"Loading CP/M 2.2 from 0x080000"
str_boot_ok:
	.asciz	" OK\r\n"
str_no_cpm:
	.asciz	"No valid EZ80CPM2 image at 0x080000.\r\n"
str_boot_lsdos:
	.asciz	"Booting LS-DOS 6.2 at 0x4300...\r\n"
str_no_lsdos:
	.asciz	"No LS-DOS image at 0x008000.\r\n"
str_read_err:
	.asciz	"\r\nSPI Flash read error.\r\n"
str_saved:
	.asciz	"Config saved to page 127 (0x007F00).\r\n"
str_save_err:
	.asciz	"ERROR: Failed to save config.\r\n"

	.bss
	.globl	stage2_page_buf, stage2_dst_ptr, stage2_entry_ptr
cfg_buf:
	.space	256
stage2_page_buf:
	.space	256
stage2_dst_ptr:
	.space	3
stage2_entry_ptr:
	.space	3
saved_cpm_load:
	.space	3
cur_page:
	.space	2
lsdos_dst:
	.space	2
stub_pages_cnt:
	.space	1
cpm_pages_cnt:
	.space	2
