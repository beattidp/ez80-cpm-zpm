# Project State — `ez80-cpm-zpm`

## Current Goal
Test Phase 5 standalone on-chip Flash bootstrap (`[env:ez80f91_flash_boot]`) on `ez80f91_zdots` hardware, then add a target-side serial transfer utility (e.g. XMODEM/HEX receiver) and proceed to Phase 6 (CP/M 3 / ZPM3 / ZCPR).

## Completed Recently
- **Phase 4 (`v0.1-cpm22-ram`, `c694788`):** Verified full live 60K CP/M 2.2 on `ez80f91_zdots` (`A:`–`D:`, `DIR`, `STAT`, `TYPE`, `PIP`, `ERA`, `WBOOT`).
- **Phase 5 (`ca4a438`):** Fixed uppercase `A>` prompt, added `[env:ez80f91_flash_boot]` (`ldscripts/flash_boot.ld`, `flash_start.s`, `flash_boot.s`), and added `BootImagePacker` + `--put`/`--ls` to `src/cpm_disk.py` (`11/11` pytest passing; `disk/cpm22_sd.img` built with `"EZ80CPM2"` boot header).
- **Docs & Repo Prep (`3bed5e4`):** Updated `.gitignore` (`notes.md`, `doc/reference/cpm2-binary/`, `doc/reference/cpm2-asm/`), wrote `README.md` and preliminary `doc/user-guide.md`.
- **CP/M 3 / ZPM3 / ZCPR Proposal (`526ca3e`, `e3f92f7`):** Documented ADL-assisted banked memory architecture (`0x80`–`0x87`), `Ho-Ro/{CPM3,ZPM3}` documentation audit, and ZCPR / Z-System roadmap in `doc/plans/2026-12-15_cpm3_zpm3_port_proposal.md`.

## In Progress / Blockers
- None; ready to push to GitHub and test Phase 5 on hardware.

## Exact Next Step
Write updated `disk/cpm22_sd.img` to the SD card, run `pio run -e ez80f91_flash_boot -t upload`, and verify standalone boot to `A>` (plus missing-SD error prompt).

## Active Files
- `platformio.ini`
- `ldscripts/flash_boot.ld`
- `src80/flash_boot/flash_start.s`
- `src80/flash_boot/flash_boot.s`
- `src/cpm_disk.py`
- `README.md`
- `doc/user-guide.md`
- `doc/plans/2026-12-15_cpm3_zpm3_port_proposal.md`
- `STATE.md`
