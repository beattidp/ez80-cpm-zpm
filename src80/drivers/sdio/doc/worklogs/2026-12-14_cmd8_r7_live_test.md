# Worklog: Live `CMD0 -> CMD8 -> R7` Card Response Verified on MSO 6034A

- **Date:** 2026-12-14
- **Time:** 00:36 MST
- **Agent:** Antigravity
- **User:** Project owner

## Summary

- Added `sd_crc7`, `sd_send_idle_clocks_slow`, and `sd_read_resp_slow` (48-bit/136-bit) to `src/sd4bit_lowlevel.s`, and updated `do_scope_test` to run `80 init clocks -> CMD0 -> CMD8 -> R7`.
- After power-cycling and re-inserting the SD card (clearing the prior SPI-mode latch), uploaded live (`pio run -t upload`, 2.29 s) and captured `4,000,000` pts @ `2 GSa/s` on the Agilent MSO 6034A:
  - `CMD0` (`host_cmd`): **`40 00 00 00 00 95`** (`crc_ok: true`, `185.87 kHz`).
  - `CMD8` (`host_cmd`): **`48 00 00 01 aa 87`** (`crc_ok: true`, `185.87 kHz`).
  - `R7` (`card_resp`): **`08 00 00 01 aa 13`** (`crc_ok: true`, `end_bit_ok: true`, `181.16 kHz`, `min_setup: 2.53 µs`, `min_hold: 2.99 µs`).
