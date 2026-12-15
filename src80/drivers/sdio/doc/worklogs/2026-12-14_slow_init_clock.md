# Worklog: Add `<= 400 kHz` SD Init Clock (`sd_send_cmd_slow`, `sd_send_init_clocks`)

- **Date:** 2026-12-14
- **Time:** 00:27 MST
- **Agent:** Antigravity
- **User:** Project owner

## Summary

- Added `SD_INIT_HALF_DELAY = 12`, `SD_SEND_CMD_BIT_SLOW`, `sd_slow_half_delay`, `sd_send_cmd_slow`, and `sd_send_init_clocks` (80 `SCLK` pulses with `CMD = 1`) to `src/sd4bit_lowlevel.s`.
- Switched `do_scope_test` `CMD0` call to `sd_send_cmd_slow`, built and uploaded live (`pio run -t upload`, 2.26 s).
- **Live MSO 6034A Verification (`1,000,000` pts @ `2 GSa/s`, `50 µs/div`):**
  - `CMD0` (`D4`/`D5`): **`40 00 00 00 00 95`** (`crc_ok: true`, `end_bit_ok: true`).
  - `SCLK` (`D5`): **185.87 kHz** (strictly `<= 400 kHz`), **52.8%** duty cycle, **2.54 µs** min setup, **2.84 µs** min hold.
  - `DAT3..DAT0` (`D3..D0`): **`557EAAE7333300FF`** (full-speed 4-bit write unchanged).
