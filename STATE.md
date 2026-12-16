# Project State — `ez80-cpm-zpm`

## Current Goal
Test Phase 5 standalone on-chip Flash bootstrap (`[env:ez80f91_flash_boot]`) on `ez80f91_zdots` hardware, then proceed to Phase 6 (CP/M 3 / ZPM3).

## Completed Recently
- **Phase 4 (`v0.1-cpm22-ram`):** Verified full live 60K CP/M 2.2 on `ez80f91_zdots` (`A:`–`D:`, `DIR`, `STAT`, `TYPE`, `PIP`, `ERA`, `WBOOT`).
- **Phase 5 (software complete):**
  - Fixed uppercase `A>` prompt in `src/cpm22_converter.py` / `src80/cpm22/cpm22.s`.
  - Added `[env:ez80f91_flash_boot]`, `ldscripts/flash_boot.ld`, `src80/flash_boot/flash_start.s`, `src80/flash_boot/flash_boot.s`.
  - Added `BootImagePacker` and `--put`/`--ls` file injection to `src/cpm_disk.py`; `11/11` pytest passing; regenerated `disk/cpm22_sd.img` with `"EZ80CPM2"` boot image at LBA 1.

## In Progress / Blockers
- Ready for hardware Flash upload (`pio run -e ez80f91_flash_boot -t upload`) and SD card update (`dd` of `disk/cpm22_sd.img`).

## Exact Next Step
Write updated `disk/cpm22_sd.img` to the SD card, flash `ez80f91_flash_boot` (`pio run -e ez80f91_flash_boot -t upload`), and verify standalone boot to `A>` (plus missing-SD error message).

## Active Files
- `platformio.ini`
- `ldscripts/flash_boot.ld`
- `src80/flash_boot/flash_start.s`
- `src80/flash_boot/flash_boot.s`
- `src/cpm_disk.py`
- `src/cpm22_converter.py`
- `STATE.md`
