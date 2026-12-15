# Worklog: Fix `SD_SEND_CMD_BIT` Carry Flag & Verify `CMD0` on MSO 6034A

- **Date:** 2026-12-14
- **Time:** 00:24 MST
- **Agent:** Antigravity
- **User:** Project owner

## Summary

- **Root Cause:** In `src/sd4bit_lowlevel.s`, `SD_SEND_CMD_BIT` executed `and CMD_MASK_INV` after `rlc e`, which unconditionally cleared the Carry flag (`C = 0`) on Z80/eZ80, causing `jr nc, 1f` to always be taken and `PB0` (`CMD`) to be driven LOW for all 48 bits.
- **Fix:** Reordered `SD_SEND_CMD_BIT` to use `res 4, c` / `res 0, c` (flags unchanged), `rlc e`, `jr nc, 1f`, `set 0, c`.
- **Live Verification (`pio run -t upload`, 2.21 s + Agilent MSO 6034A `200,000` pts @ `2 GSa/s`):**
  - `CMD0` (`PB0` / `D4` + `PB4` / `D5`): Decoded **`40 00 00 00 00 95`** (`cmd_index: 0`, `argument: 0`, `crc_ok: true`, `end_bit_ok: true`, `min_setup: 217.5 ns`, `min_hold: 522.5 ns`).
  - `DAT3..DAT0` (`D3..D0`): Decoded **`557EAAE7333300FF`** (`test_buffer`).
  - `SCLK` (`D5`): **1.35 MHz** median (unthrottled; will add ≤ 400 kHz delay loop for Phase 4 card initialization).
