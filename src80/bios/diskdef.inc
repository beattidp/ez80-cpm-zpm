/*
 * CP/M 2.2 Disk Parameter Header (DPH) & Disk Parameter Block (DPB) Macros
 *
 * Analogous to Digital Research's DISKDEF.LIB, adapted for GNU ez80-elf-as.
 */

/* 16-byte CP/M 2.2 Disk Parameter Header */
.macro	DISKDEF_DPH name, dpb_sym, dirbuf_sym, alv_sym
\name\():
	.word	0		/* XLT: no sector skew */
	.word	0, 0, 0		/* BDOS scratchpad */
	.word	\dirbuf_sym	/* DIRBUF: 128-byte directory buffer */
	.word	\dpb_sym	/* DPB: Disk Parameter Block */
	.word	0		/* CSV: 0 (fixed media) */
	.word	\alv_sym	/* ALV: Allocation Vector */
.endm

/* 15-byte CP/M 2.2 Disk Parameter Block */
.macro	DISKDEF_DPB name, spt, bsh, blm, exm, dsm, drm, al0, al1, cks, off
\name\():
	.word	\spt		/* SPT: 128-byte logical records per track */
	.byte	\bsh		/* BSH: block shift factor */
	.byte	\blm		/* BLM: block mask (BLS/128 - 1) */
	.byte	\exm		/* EXM: extent mask */
	.word	\dsm		/* DSM: max block number (total blocks - 1) */
	.word	\drm		/* DRM: max directory entry (entries - 1) */
	.byte	\al0		/* AL0: directory allocation bitmap high */
	.byte	\al1		/* AL1: directory allocation bitmap low */
	.word	\cks		/* CKS: directory check vector size (0=fixed) */
	.word	\off		/* OFF: reserved system tracks */
.endm

/* 6-byte eZ80 SD Geometry Entry: 32-bit LBA base + host sectors/track shift */
.macro	DISKDEF_GEOM lba_base, hstspt_shift
	.long	\lba_base
	.byte	\hstspt_shift
	.byte	0		/* reserved/padding */
.endm
