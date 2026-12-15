/*
 * eZ80F91 CP/M 2.2 Multi-DPB Drive Definitions (A: - D:)
 *
 * Four distinct geometries for testing and user reference:
 *   A: (0) HD8M_4K   - 8 MB,   SPT=32, BLS=4096, DRM=511, OFF=2 (8 KB)
 *   B: (1) HD4M_2K   - 4 MB,   SPT=32, BLS=2048, DRM=255, OFF=0
 *   C: (2) FD256K_1K - 256 KB, SPT=32, BLS=1024, DRM=63,  OFF=0
 *   D: (3) HD8M_8K   - 8 MB,   SPT=64, BLS=8192, DRM=511, OFF=0
 */

	.file	"diskdef.s"
	.gas
	.cpu	eZ80F91

	.include "src80/bios/diskdef.inc"

	.globl	NUM_DRIVES
	.equ	NUM_DRIVES, 4

	.section .rodata,"a",@progbits

	.globl	dph_table
dph_table:
	DISKDEF_DPH	dph_0, dpb_0, dirbuf, alv_0
	DISKDEF_DPH	dph_1, dpb_1, dirbuf, alv_1
	DISKDEF_DPH	dph_2, dpb_2, dirbuf, alv_2
	DISKDEF_DPH	dph_3, dpb_3, dirbuf, alv_3

	/* Drive A: HD8M_4K (8 MB, 4 KB blocks, 512 dir entries, 2 reserved tracks) */
	DISKDEF_DPB	dpb_0, 32, 5, 31, 1, 2045, 511, 0xF0, 0x00, 0, 2
	/* Drive B: HD4M_2K (4 MB, 2 KB blocks, 256 dir entries) */
	DISKDEF_DPB	dpb_1, 32, 4, 15, 0, 2047, 255, 0xF0, 0x00, 0, 0
	/* Drive C: FD256K_1K (256 KB, 1 KB blocks, 64 dir entries, 8-bit blocks) */
	DISKDEF_DPB	dpb_2, 32, 3, 7, 0, 255, 63, 0xC0, 0x00, 0, 0
	/* Drive D: HD8M_8K (8 MB, 8 KB blocks, 512 dir entries) */
	DISKDEF_DPB	dpb_3, 64, 6, 63, 3, 1023, 511, 0xC0, 0x00, 0, 0

	.globl	drv_geom_table
drv_geom_table:
	DISKDEF_GEOM	2048,  3	/* A: LBA 2048..18431  (16384 sectors, 8/trk) */
	DISKDEF_GEOM	18432, 3	/* B: LBA 18432..26623 (8192 sectors, 8/trk) */
	DISKDEF_GEOM	26624, 3	/* C: LBA 26624..27135 (512 sectors, 8/trk) */
	DISKDEF_GEOM	27136, 4	/* D: LBA 27136..43519 (16384 sectors, 16/trk) */

	.bss
	.globl	dirbuf
dirbuf:
	.space	128
alv_0:
	.space	256			/* (2045 / 8) + 1 = 256 */
alv_1:
	.space	256			/* (2047 / 8) + 1 = 256 */
alv_2:
	.space	32			/* (255 / 8) + 1 = 32 */
alv_3:
	.space	128			/* (1023 / 8) + 1 = 128 */
