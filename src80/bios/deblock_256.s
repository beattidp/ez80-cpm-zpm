/*
 * CP/M 2.2 256-Byte <-> 128-Byte Sector Deblocking Layer (Z80 Mode, ADL = 0)
 *
 * Bridges CP/M's 128-byte logical record I/O to 256-byte M25PE80 SPI Flash
 * pages via m25pe80_read_page / m25pe80_write_page.
 */

	.file	"deblock_256.s"
	.gas
	.cpu	eZ80F92

	.equ	WRALL,	0		/* Write to allocated */
	.equ	WRDIR,	1		/* Write to directory (flush immediately) */
	.equ	WRUAL,	2		/* Write to unallocated (first record) */

	.section .text.z80,"ax",@progbits
	.assume	adl=0

/* ============================================================================
 * deblock_init: Reset deblocking cache state
 * ============================================================================ */
	.globl	deblock_init
	.type	deblock_init, @function
deblock_init:
	xor	a, a
	ld	(hstact), a
	ld	(hstwrt), a
	ld	hl, 0x0080
	ld	(dmaadr), hl
	ret
	.size	deblock_init, .-deblock_init

/* ============================================================================
 * deblock_flush: Flush dirty host buffer to M25PE80 if hstwrt != 0
 *   Returns: A = 0 on OK, A = 1 on flash write error
 * ============================================================================ */
	.globl	deblock_flush
	.type	deblock_flush, @function
deblock_flush:
	ld	a, (hstwrt)
	or	a, a
	ret	z			/* Clean: return A = 0 */

	ld	de, (hstpage)
	ld	hl, hstbuf
	call	m25pe80_write_page
	jr	c, .Lflush_err
	xor	a, a
	ld	(hstwrt), a
	ret
.Lflush_err:
	ld	a, 1
	ret
	.size	deblock_flush, .-deblock_flush

/* ============================================================================
 * bios_seldsk: Select disk C (0..NUM_DRIVES-1). Returns HL = DPH or 0x0000.
 * ============================================================================ */
	.globl	bios_seldsk
	.type	bios_seldsk, @function
bios_seldsk:
	ld	hl, 0x0000
	ld	a, c
	cp	NUM_DRIVES
	ret	nc
	ld	(sekdsk), a
	/* HL = dph_table + (A * 16) */
	ld	l, a
	ld	h, 0
	add	hl, hl
	add	hl, hl
	add	hl, hl
	add	hl, hl
	ld	de, dph_table
	add	hl, de
	ret
	.size	bios_seldsk, .-bios_seldsk

/* ============================================================================
 * bios_home: Home selected disk (track 0)
 * ============================================================================ */
	.globl	bios_home
	.type	bios_home, @function
bios_home:
	ld	bc, 0
	/* fall through to bios_settrk */
	.size	bios_home, .-bios_home

/* ============================================================================
 * bios_settrk: Set track BC
 * ============================================================================ */
	.globl	bios_settrk
	.type	bios_settrk, @function
bios_settrk:
	ld	(sektrk), bc
	ret
	.size	bios_settrk, .-bios_settrk

/* ============================================================================
 * bios_setsec: Set sector BC (128-byte logical record index)
 * ============================================================================ */
	.globl	bios_setsec
	.type	bios_setsec, @function
bios_setsec:
	ld	(seksec), bc
	ret
	.size	bios_setsec, .-bios_setsec

/* ============================================================================
 * bios_setdma: Set DMA address BC
 * ============================================================================ */
	.globl	bios_setdma
	.type	bios_setdma, @function
bios_setdma:
	ld	(dmaadr), bc
	ret
	.size	bios_setdma, .-bios_setdma

/* ============================================================================
 * bios_sectrn: Translate sector BC (no skew -> HL = BC)
 * ============================================================================ */
	.globl	bios_sectrn
	.type	bios_sectrn, @function
bios_sectrn:
	ld	h, b
	ld	l, c
	ret
	.size	bios_sectrn, .-bios_sectrn

/* ============================================================================
 * calc_target_page: Compute 16-bit M25PE80 page into sekpage
 *   page = base_page + (sektrk << hstspt_shift) + (seksec >> 1)
 *   Clobbers: A, BC, DE, HL
 * ============================================================================ */
calc_target_page:
	/* Point HL to drv_geom_table[sekdsk] (6 bytes per entry) */
	ld	a, (sekdsk)
	ld	l, a
	ld	h, 0
	ld	d, h
	ld	e, l
	add	hl, hl			/* * 2 */
	add	hl, de			/* * 3 */
	add	hl, hl			/* * 6 */
	ld	de, drv_geom_table
	add	hl, de

	/* Load low 16 bits of base_page into BC; skip high 16 bits */
	ld	c, (hl)
	inc	hl
	ld	b, (hl)
	inc	hl
	inc	hl
	inc	hl

	/* A = hstspt_shift (4 -> 16 pages/track) */
	ld	a, (hl)

	/* DE = sektrk << shift */
	ld	hl, (sektrk)
	push	bc
	ld	b, a
.Lshift_trk:
	add	hl, hl
	djnz	.Lshift_trk
	pop	bc

	/* Add base_page */
	add	hl, bc

	/* Add (seksec >> 1) */
	ld	a, (seksec)
	srl	a
	ld	c, a
	ld	b, 0
	add	hl, bc

	ld	(sekpage), hl
	ret

/* ============================================================================
 * ensure_host_page: Ensure hstbuf holds sekpage; flush dirty buffer if needed
 *   Returns: A = 0 on OK, A = 1 on flash I/O error
 * ============================================================================ */
ensure_host_page:
	call	calc_target_page

	ld	a, (hstact)
	or	a, a
	jr	z, .Lload_page		/* Buffer empty -> load */

	/* Compare sekpage with hstpage */
	ld	hl, (sekpage)
	ld	de, (hstpage)
	or	a, a
	sbc	hl, de
	jr	nz, .Lflush_and_load

	xor	a, a			/* Cache hit! */
	ret

.Lflush_and_load:
	call	deblock_flush
	or	a, a
	ret	nz			/* Propagate write error */

.Lload_page:
	ld	de, (sekpage)
	ld	(hstpage), de
	ld	hl, hstbuf
	call	m25pe80_read_page
	jr	c, .Lload_err
	ld	a, 1
	ld	(hstact), a
	xor	a, a
	ret
.Lload_err:
	xor	a, a
	ld	(hstact), a
	ld	a, 1
	ret

/* ============================================================================
 * calc_rec_ptr: Compute HL = hstbuf + ((seksec & 1) << 7)
 *   Clobbers: A, DE, HL
 * ============================================================================ */
calc_rec_ptr:
	ld	hl, hstbuf
	ld	a, (seksec)
	and	0x01
	ret	z
	ld	de, 128
	add	hl, de
	ret

/* ============================================================================
 * bios_read: Read 128-byte CP/M record to (dmaadr)
 *   Returns: A = 0 on OK, A = 1 on error
 * ============================================================================ */
	.globl	bios_read
	.type	bios_read, @function
bios_read:
	call	ensure_host_page
	or	a, a
	ret	nz

	call	calc_rec_ptr		/* HL = src in hstbuf */
	ld	de, (dmaadr)		/* DE = dst */
	ld	bc, 128
	ldir
	xor	a, a
	ret
	.size	bios_read, .-bios_read

/* ============================================================================
 * bios_write: Write 128-byte CP/M record from (dmaadr), C = write type
 *   Returns: A = 0 on OK, A = 1 on error
 * ============================================================================ */
	.globl	bios_write
	.type	bios_write, @function
bios_write:
	push	bc			/* Save write type in C */
	call	ensure_host_page
	pop	bc
	or	a, a
	ret	nz

	push	bc
	call	calc_rec_ptr		/* HL = dst in hstbuf */
	ex	de, hl			/* DE = dst */
	ld	hl, (dmaadr)		/* HL = src */
	ld	bc, 128
	ldir
	ld	a, 1
	ld	(hstwrt), a
	pop	bc

	ld	a, c
	cp	WRDIR
	jr	z, .Lwrite_dir_flush
	xor	a, a
	ret
.Lwrite_dir_flush:
	jp	deblock_flush
	.size	bios_write, .-bios_write

	.bss
sekdsk:		.space	1
sektrk:		.space	2
seksec:		.space	2
dmaadr:		.space	2
sekpage:	.space	2
hstact:		.space	1
hstwrt:		.space	1
hstpage:	.space	2
hstbuf:		.space	256
