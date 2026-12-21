/*
 * Anz1 rev1.0 CP/M 2.2 Multi-DPB Drive Definitions (A: - B:)
 *
 * Upper 512 KiB of M25PE80 SPI Flash (0x080000..0x0FFFFF, Pages 2048..4095):
 *   A: (0) SPI256K_A - 256 KiB, SPT=32, BLS=1024, DRM=127, OFF=4 (16 KiB sys)
 *   B: (1) SPI256K_B - 256 KiB, SPT=32, BLS=1024, DRM=127, OFF=0 (data only)
 *
 * Geometry table base values are 256-byte M25PE80 page indices (not 512 B LBAs).
 * Each track holds 32 x 128 B records = 16 x 256 B pages (hstspt_shift = 4).
 */

	.file	"diskdef_anz1.s"
	.gas
	.cpu	eZ80F92

	.include "src80/bios/diskdef.inc"

	.globl	NUM_DRIVES
	.equ	NUM_DRIVES, 2

	.section .rodata,"a",@progbits

	.globl	dph_table
dph_table:
	DISKDEF_DPH	dph_0, dpb_0, dirbuf, alv_0
	DISKDEF_DPH	dph_1, dpb_1, dirbuf, alv_1

	/* Drive A: SPI256K_A (256 KiB, 1 KiB blocks, 128 dir entries, 16 KiB system) */
	DISKDEF_DPB	dpb_0, 32, 3, 7, 0, 239, 127, 0xF0, 0x00, 0, 4
	/* Drive B: SPI256K_B (256 KiB, 1 KiB blocks, 128 dir entries, data only) */
	DISKDEF_DPB	dpb_1, 32, 3, 7, 0, 255, 127, 0xF0, 0x00, 0, 0

	.globl	drv_geom_table
drv_geom_table:
	DISKDEF_GEOM	2048, 4		/* A: Pages 2048..3071 (0x080000..0x0BFFFF) */
	DISKDEF_GEOM	3072, 4		/* B: Pages 3072..4095 (0x0C0000..0x0FFFFF) */

	.bss
	.globl	dirbuf
dirbuf:
	.space	128
alv_0:
	.space	30			/* (239 / 8) + 1 = 30 */
alv_1:
	.space	32			/* (255 / 8) + 1 = 32 */
