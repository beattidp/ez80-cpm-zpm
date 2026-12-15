# Worklog: 2026-12-14 — Phase 4 CP/M 2.2 Hardware Verification

- **Date:** 2026-12-14
- **Time:** 23:28 MST
- **Agent:** Antigravity
- **User:** beattidp

## Summary of Activity
1. **Fixed `deblock.s` `calc_rec_ptr`:**
   - Removed stray `rrca` instruction in `calc_rec_ptr` (`src80/bios/deblock.s`) so 128-byte record offsets `0..3` within the 512-byte host sector buffer are computed accurately.
2. **Uploaded & Booted 60K CP/M 2.2 on `ez80f91_zdots`:**
   - `pio run -t upload` succeeded (`3.18 s`, entry `0x810000`).
   - CP/M 2.2 booted to the `a>` prompt over `/dev/ttyUSB0` (115200 8N1).
   - Verified drive switching (`A:`, `B:`, `C:`, `D:`), `DIR` on `B:`, `C:`, and `D:` (all showing `README   TXT`), and `TYPE README.TXT` on `B:`, `C:`, `D:` (printing the first ~37 bytes cleanly, with garbled tail bytes).
   - `DIR` on `A:` returned `No file` (so `STAT` and `PIP` were not found on `A:`).
3. **Root Cause Diagnosis (`SCLK` Crosstalk / Nibble Slip):**
   - Raw hex of `TYPE README.TXT` on `B:` showed bytes `0..34` intact, then a 1-nibble drop right at `0x0D` (`0000 -> 1101` rising transition on `DAT3..DAT0`).
   - Adding 4+2 `nop`s to `SD_READ_BYTE_INLINE` had zero effect (reverted), confirming `dV/dt` crosstalk/ringing on `SCLK` (`PB4`). Bench fix: short direct GND, separate `SCLK` from `DAT3..DAT0`, and add 33–100 Ω series resistor on `PB4` and/or 22–47 pF cap to GND at the SD socket.
