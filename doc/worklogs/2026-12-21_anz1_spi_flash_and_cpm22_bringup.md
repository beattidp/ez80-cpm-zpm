# Worklog: Anz1 M25PE80 SPI Flash Driver & CP/M 2.2 Bring-Up

- **Date / Time:** 2026-12-21 00:32 MST
- **Agent:** Antigravity
- **User:** `beattidp`
- **Target:** Anz1 rev1.0 (`eZ80F93` @ `19.6608 MHz`, `XC9572XL-5-VQ44`, `M25PE80` 1 MiB SPI Flash, `/dev/ttyUSB3` `38400 8N1`)

## Summary

Completed Milestone 1 for Anz1 rev1.0 with the locked-in Flash layout (`32 KiB` bootloader, `480 KiB` LS-DOS 6.2 at `0x008000–0x07FFFF`, and `2 × 256 KiB` CP/M 2.2 drives `A:`/`B:` at `0x080000–0x0FFFFF`):

1. **M25PE80 SPI Flash Driver (`src80/drivers/spi_flash/m25pe80.s`):**
   - `m25pe80_init`: Configures Port B (`PB7=MOSI`, `PB6=MISO`, `PB3=SCK`, `PB4=/CS` high before output enable), `SPI_BRG_DIV = 3` (`3.28 MHz` @ `19.6608 MHz`, `7.99 MHz` @ `47.9232 MHz`), verifies JEDEC `RDID (0x9F)` == `20 80 14`.
   - `m25pe80_read_page` / `m25pe80_write_page`: 12-bit page bounds check (`D < 0x10`), zero-buffer read-before-write compare to skip unchanged pages, `WREN (0x06)` + `PW (0x0A)` + `RDSR (0x05)` `WIP` polling.
2. **Anz1 60K CP/M 2.2 Port (`CS0` External SRAM Only, `eZ80L92`-Portable):**
   - Added `ldscripts/anz1_cpm22_ram.ld`, `src80/boot/anz1_startup.s`, `src80/bios/bios_anz1.s`, `src80/bios/deblock_256.s` (256 B ↔ 128 B deblocking), and `src80/bios/diskdef_anz1.s` (`SPI256K_A` `OFF=4`, `SPI256K_B` `OFF=0`).
   - Added `uart0_init_brg` (divisor in `A`) to `src80/bios/uart0.s` after confirming `--defsym=UART0_BRG_VAL=32` did not override `.ifndef` inside `ez80-elf-as` (leaving `uart0_init` default `27` for `ez80f91_*` untouched).
   - Added `[env:anz1_rev1_cpm22_ram]` to `platformio.ini` and excluded Anz1 sources + pre-existing `cpm_tools/*` from `[env:ez80f91_cpm22_ram]`.
3. **Python Image Builder & Tests (`src/anz1_flash_img.py`, `tests/test_anz1_flash_img.py`):**
   - Reuses `DriveSpec`, `CpmFilesystem`, and `BOOT_MAGIC` from `src/cpm_disk.py`.
   - Emits `512 KiB` CP/M-only (`--cpm-only`) or `1 MiB` full Flash images with a 256 B `"EZ80CPM2"` header (`stub_pages=1`, `cpm_pages=26`, `packed_bytes=7168`, `crc32=0x9A235421`).
   - Built `disk/anz1_cpm22_512k.bin` (`512 KiB`) with 13 files on `A:` and `README.TXT` on `B:`.
4. **Docs Updated:**
   - Updated `doc/plans/2026-12-21_anz1_spi_flash_geometry_proposal.md` and `../Anz1-LS-DOS/STATE.md` with locked-in `32 KiB` bootloader and `480 KiB` LS-DOS boundary (`0x008000`, Page `128`).

## Verification

- **Builds:**
  - `pio run -e anz1_rev1_cpm22_ram`: SUCCESS (`RAM 459 B`, `Flash 163 B`)
  - `pio run -e ez80f91_cpm22_ram`: SUCCESS (`RAM 1399 B`, `Flash 235 B`)
  - `pio run -e ez80f91_flash_boot`: SUCCESS (`RAM 590 B`, `Flash 353 B`)
- **Tests:** `pytest -v` → **23 passed** in 1.12s.
- **Live Hardware (`pio run -e anz1_rev1_cpm22_ram -t upload`, `/dev/ttyUSB3` @ `38400 8N1`):**
  - First attempt printed 31 garbled bytes due to `UART0_BRG_L = 0x1B` (`27`); fixed with `uart0_init_brg(32)`.
  - Second attempt printed cleanly:
    ```text
    Anz1 60K CP/M 2.2 (M25PE80)

    A>
    ```
  - Confirms `MOD4_OPREG` ROM disable, `MBASE=0x00` Z80 mode entry, `UART0` `38400 8N1`, live `M25PE80` JEDEC `RDID` (`20 80 14`), and CP/M 2.2 CCP startup.

## Next Step

Milestone 2: Implement Stage-2 multi-OS boot selector (`0x000100–0x007EFF`) + Boot Config Page (`0x007F00`) + Stage-1 `bootsector.s` update in `../xilinx-XC9572XL/`, and flash `disk/anz1_cpm22_512k.bin` to `0x080000` once ready.
