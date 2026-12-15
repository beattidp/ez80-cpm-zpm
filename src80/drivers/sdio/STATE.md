# Project State — `ez80f91-sdio-mmc`

## Current Goal
Develop a reliable, performant bit-banged 4-bit SD Card interface on the full-sized eZ80F91 development board (`ez80f91_zdots`, 50 MHz, `PB0=CMD`, `PB4=SCLK`, `PC7..PC4=DAT3..DAT0`) in Z80 mode for CP/M or ZPM3.

## Completed Recently
- Added `ez80f91_mini` board target (`../eZ80-PlatformIO/platform-zilog_ez80/`, `c4b7cfe`, `2761a3e`) and `--f-xtal` / `RFB` ZDI clock divider (`../zilog-smartcable/`, `9a1e4d8`, 30/30 tests).
- Switched SD adapter to the full-sized eZ80F91 development board (`ez80f91_zdots`), moved `CMD`/`SCLK` to Port B (`PB0`/`PB4`), removed 5 MHz PLL ×10 init from `_start`, and updated `platformio.ini` (`c231996`).
- Confirmed `SCLK`, `DAT3..DAT0` (`557EAAE7333300FF`), and `CMD0` (`40 00 00 00 00 95`, `crc_ok: true`) on Agilent MSO 6034A after fixing the `SD_SEND_CMD_BIT` Carry-flag bug in `src/sd4bit_lowlevel.s`.

- Added `<= 400 kHz` SD init clock routines (`sd_slow_half_delay`, `sd_send_cmd_slow`, `sd_send_init_clocks`) and verified `CMD0` (`40 00 00 00 00 95`, `185.87 kHz`, `52.8%` duty, `crc_ok: true`) on Agilent MSO 6034A.

- Added `sd_crc7`, `sd_send_idle_clocks_slow`, and `sd_read_resp_slow` and verified live SD card `R7` response (`08 00 00 01 aa 13`, `crc_ok: true`) to `CMD8` (`48 00 00 01 aa 87`) on Agilent MSO 6034A.

- Implemented full Phase 4 `sd_init_card` (`CMD0` → `CMD8` → `ACMD41` → `CMD2` → `CMD3` → `CMD7` → `ACMD6`) and verified live `R1`/`R3`/`R2`/`R6`/`R1b` responses on Agilent MSO 6034A (`TMSD04G` 4 GB SDHC, RCA `0xEB08`).

- Implemented Phase 5 (`sd_read_sector`, `sd_write_sector`, `sd_crc16_4lane`) and verified live `CMD17` 512-byte 4-bit read (`4,115.85 kbps` / `502.42 KB/s`, `crc16_ok: true` on all 4 lanes) on Agilent MSO 6034A.
- Documented driver ABI, CP/M / ZPM3 BIOS integration notes, and benchmarks in `doc/features/01_sd4bit_driver_api.md`.

## In Progress / Blockers
- None blocking. Local commits across `ez80f91-sdio-mmc`, `../zilog-smartcable/`, and `../eZ80-PlatformIO/platform-zilog_ez80/` are not yet pushed upstream.

## Exact Next Step
Integrate `src/sd4bit_lowlevel.s` (`sd_gpio_init`, `sd_init_card`, `sd_read_sector`, `sd_write_sector`) into the CP/M / ZPM3 BIOS disk driver with 512-byte ↔ 128-byte deblocking.

## Active Files
- `platformio.ini`
- `ldscripts/z80_ram.ld`
- `src/sd4bit_lowlevel.s`
- `doc/plans/2026-12-12_phased_implementation_plan.md`
- `doc/worklogs/2026-12-13_switch_to_zdots_portb.md`
- `../eZ80-PlatformIO/platform-zilog_ez80/boards/ez80f91_zdots.json`
