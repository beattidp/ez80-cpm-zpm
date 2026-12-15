# Worklog: Switch to `ez80f91_zdots` & Port B (`PB0=CMD`, `PB4=SCLK`)

- **Date:** 2026-12-13
- **Time:** 19:43 MST
- **Agent:** Antigravity
- **User:** Project owner

## Summary

- Switched target hardware from the Mini Enet Module (`ez80f91_mini`) to the full-sized eZ80F91 development board (`ez80f91_zdots`, 50 MHz direct oscillator).
- Reviewed user's Port B edits in `src/sd4bit_lowlevel.s` (`PB0=CMD`, `PB4=SCLK`, `0x9A..0x9D`, `PB_shadow`) — all register addresses and bitmasks verified accurate.
- Removed the 5 MHz → 50 MHz PLL ×10 initialization block from `_start` (which would otherwise attempt 500 MHz VCO / hang on the 50 MHz Zdots module) and updated Port A comments to Port B.
- Updated `platformio.ini` to `[env:ez80f91_zdots_scope]` (`board = ez80f91_zdots`) and verified clean build (`pio run`, `.text.startup` `0x14` B at `0x800000`, `.text.z80` `0x26a` B at VMA `0x0100` / LMA `0x800100`).
- Added 6-byte `CMD0` (`0x40, 0x00, 0x00, 0x00, 0x00, 0x95`) `call sd_send_cmd` to `do_scope_test` and uploaded live via `pio run -t upload` (2.23 s).
