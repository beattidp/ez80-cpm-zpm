# Project State — `ez80-cpm-zpm`

## Current Goal
Begin Phase 6 (CP/M 3 / ZPM3 / ZCPR port using ADL-assisted banked memory `0x80`–`0x87`, per `doc/plans/2026-12-15_cpm3_zpm3_port_proposal.md`).

## Completed Recently
- **Phase 5 Verified (`v0.2-cpm22-flash-xmodem`):** Confirmed standalone on-chip Flash bootstrap on `ez80f91_zdots` (missing-SD prompt + retry + boot to `A>`).
- **Backspace Fix:** Translated `0x7F` (DEL) -> `0x08` (BS) in `src80/bios/uart0.s` (`bios_conin`), rebuilt both PlatformIO environments and `disk/cpm22_sd.img`.
- **Host & Target XMODEM Serial Transfer:** Added strict 8080 `src80/cpm_tools/xmodem.asm` (`XMODEM.COM` assembled/linked natively via `ASM` + `LOAD` on CP/M) and stdlib-only `src/cpm_xfer.py` + `tests/test_cpm_xfer.py` (`18/18` pytest passing). Live-verified round-trip binary transfers, transferred 9 `MBASIC`/`Turbo Pascal` files to `C:`, and persisted `XMODEM.ASM`/`XMODEM.COM` + `C:` files in `disk/cpm22_sd.img`.
- **User Guide:** Added Section 5 (Serial File Transfer) to `doc/user-guide.md`.

## In Progress / Blockers
- None (ready to review commit log & push `v0.2-cpm22-flash-xmodem`, then start Phase 6 CP/M 3 / ZPM3).

## Exact Next Step
Review `git log` and push `main` + `v0.2-cpm22-flash-xmodem` if desired, then begin Phase 6A (non-banked CP/M 3 BIOS bring-up per `doc/plans/2026-12-15_cpm3_zpm3_port_proposal.md`).

## Active Files
- `src80/bios/uart0.s`
- `src80/cpm_tools/xmodem.asm`
- `src/cpm_xfer.py`
- `tests/test_cpm_xfer.py`
- `doc/user-guide.md`
- `doc/plans/2026-12-15_cpm3_zpm3_port_proposal.md`
- `STATE.md`
