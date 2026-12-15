# Worklog: Phase 5 4-Bit Sector R/W (`CMD17`/`CMD24`) & Live Benchmarks

- **Date:** 2026-12-14
- **Time:** 00:48 MST
- **Agent:** Antigravity
- **User:** Project owner

## Summary

- Implemented `sd_send_cmd_crc_fast`, `sd_send_idle_clocks_fast`, `sd_read_resp_fast`, `sd_crc16_4lane`, `sd_read_sector` (`CMD17`), `sd_write_sector` (`CMD24`), and `sd_write_bytes_nodir` in `src/sd4bit_lowlevel.s`.
- Uploaded live (`pio run -t upload`, 2.47 s) and verified on Agilent MSO 6034A (`192.168.0.172`):
  - `CMD17` (`51 00 01 00 00 0b`, `crc_ok: true`) → `R1` (`11 00 00 09 00 67`, `crc_ok: true`).
  - 512-byte 4-bit read block: `crc16_ok: true` across all 4 lanes (`[true, true, true, true]`), `end_bit_ok: true`, `0.995 ms` @ `1.19 MHz` `SCLK` = **`4,115.85 kbps` (`502.42 KB/s`)**.
- Documented the full driver ABI, CP/M / ZPM3 BIOS integration notes, and benchmarks in `doc/features/01_sd4bit_driver_api.md`.
