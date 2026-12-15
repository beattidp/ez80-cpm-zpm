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
