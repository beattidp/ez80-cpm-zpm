# Project State — `ez80-cpm-zpm`

**Last Updated:** 2026-12-21

## Current Goal

**Anz1 rev1.0 autonomous cold boot to CP/M 2.2 on M25PE80 SPI Flash is verified and running on silicon.** Ready to exercise CP/M 2.2 read/write/`XMODEM` persistence on Anz1, bring up the `eZ80L92 @ 47.9232 MHz` target board, or begin Phase 6 (CP/M 3 / ZPM3).

## Completed Recently

- **Locked-In Anz1 1 MiB M25PE80 Flash Layout (`4,096 × 256 B` pages):**
  - `0x000000–0x007FFF` (`32 KiB`): Stage-1 `bootsector.bin` (`0x000000`, `256 B`) + Stage-2 Multi-OS Boot Selector (`0x000100`, `8` pages / `2048 B`) + Boot Config Page `"AZ1B"` (`0x007F00`, `256 B`).
  - `0x008000–0x07FFFF` (`480 KiB`): LS-DOS 6.2 partition (scope handed off to sibling repo `../Anz1-LS-DOS/STATE.md`).
  - `0x080000–0x0FFFFF` (`512 KiB`): CP/M 2.2 split into `2 × 256 KiB` drives (`A:` `SPI256K_A` `OFF=4`, `B:` `SPI256K_B` `OFF=0`).
- **Milestone 1 (`v0.3-anz1-cpm22-ram`, `1fcf3aa`):**
  - Added M25PE80 SPI Flash driver (`src80/drivers/spi_flash/m25pe80.s`, `SPI_BRG_DIV=3`, zero-buffer read-before-write compare + `PW 0x0A`).
  - Added external-`CS0`-SRAM-only Anz1 60K CP/M 2.2 port (`anz1_cpm22_ram.ld`, `anz1_startup.s`, `bios_anz1.s`, `deblock_256.s`, `diskdef_anz1.s`), `uart0_init_brg` in `uart0.s`, `[env:anz1_rev1_cpm22_ram]`, and `src/anz1_flash_img.py` + `tests/test_anz1_flash_img.py` (`24/24` pytest passing across repo).
- **Milestone 2 (`v0.4-anz1-stage2-boot` `61aab96`, `v0.4.1-anz1-stage2-verified` `a55a49e`, `ae470ff`):**
  - Added Stage-2 Multi-OS Boot Selector (`anz1_stage2.ld`, `stage2_start.s`, `stage2_main.s`) and `[env:anz1_rev1_stage2]`.
  - Fixed `uart0_crlf` clobbering `A` before key dispatch (`push af`/`pop af`); verified interactive `D`/`2`/`1` menu on `/dev/ttyUSB3` (`38400 8N1`).
  - Extended `src/anz1_flash_img.py` with `BootConfig`, `pack_stage2()`, and `patch_stage1()`; built `disk/anz1_flash_1m.bin` (`1 MiB`).
  - Programmed & byte-for-byte verified all 3 populated regions into `M25PE80` via Digilent JTAG-HS2 (`2 MHz` DSPI, `JEDEC ID 20 80 14`): `0x000000` (`2,304 B`), `0x007F00` (`256 B`), `0x080000` (`524,288 B`).
  - **User confirmed autonomous cold boot is up and running on Anz1 rev1.0.**
- **Earlier (`v0.2-cpm22-flash-xmodem`):** `ez80f91_zdots` Flash bootstrap + `XMODEM.COM`/`src/cpm_xfer.py` verified.

## In Progress / Blockers

- None. Local commits and tags (`v0.3-anz1-cpm22-ram`, `v0.4-anz1-stage2-boot`, `v0.4.1-anz1-stage2-verified`) are ahead of `origin/main` pending review/push.
- Pre-existing unrelated files (`README.md`, `src80/drivers/sdio/platformio.ini`, `.agents/`, `.python-version`, `doc/reference/`) remain untouched.

## Exact Next Step

Review `git log` / tags and push when ready; then either exercise CP/M 2.2 read/write/`XMODEM` persistence on Anz1 `M25PE80`, bring up `eZ80L92 @ 47.9232 MHz`, or begin Phase 6A (CP/M 3 / ZPM3 per `doc/plans/2026-12-15_cpm3_zpm3_port_proposal.md`).

## Active Files

- `platformio.ini`
- `ldscripts/anz1_cpm22_ram.ld`, `ldscripts/anz1_stage2.ld`
- `src80/drivers/spi_flash/m25pe80.s`
- `src80/boot/anz1_startup.s`
- `src80/bios/bios_anz1.s`, `src80/bios/deblock_256.s`, `src80/bios/diskdef_anz1.s`, `src80/bios/uart0.s`
- `src80/anz1_stage2/stage2_start.s`, `src80/anz1_stage2/stage2_main.s`
- `src/anz1_flash_img.py`, `tests/test_anz1_flash_img.py`
- `doc/plans/2026-12-21_anz1_spi_flash_geometry_proposal.md`
- `doc/worklogs/2026-12-21_anz1_spi_flash_and_cpm22_bringup.md`
- `doc/worklogs/2026-12-21_anz1_stage2_boot_selector.md`
- `STATE.md`
