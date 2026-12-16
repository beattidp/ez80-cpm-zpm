# Project State — `ez80-cpm-zpm`

## Current Goal
Implement Phase 5: On-chip eZ80F91 Flash Bootstrap (`[env:ez80f91_flash_boot]`, internal Flash `0x000000`) to initialize `CS1` SRAM + UART0, check SD card and boot-image signature, and load CP/M 2.2 from SD into SRAM.

## Completed Recently
- **Phase 0 (`0f95d70`):** Split `sd4bit_lowlevel.s` from `main_scope_test.s` in `../ez80f91-sdio-mmc` (`3ec7c09`), imported via `git subtree` into `src80/drivers/sdio/`, created `platformio.ini`, `ldscripts/cpm22_ram.ld`, and `src80/boot/startup.s`.
- **Phase 1 (`e9d16f7`, `279dd7e`):** Implemented Z80-mode UART0 console (`src80/bios/uart0.s`, 115200 8N1) and verified live serial + SD LBA 0 read on `/dev/ttyUSB0`.
- **Phase 2 (`6ee434d`):** Created `src/cpm22_converter.py`, generated `src80/cpm22/cpm22.s`, verified `MEM=62` binary diff vs. OEM `CPM.SYS` (`5512/5632` = `97.87%`), and added `tests/test_cpm22_converter.py`.
- **Phase 3 (`edcf294`):** Implemented macro-based multi-DPB (`src80/bios/diskdef.inc`, `src80/bios/diskdef.s` for `A:`–`D:`), 512B↔128B deblocking (`src80/bios/deblock.s`), 17-entry BIOS (`src80/bios/bios.s` at `0xEA00`), and Python SD image builder (`src/cpm_disk.py`, `tests/test_cpm_disk.py`; 10/10 pytest passing).
- **Phase 4 (`v0.1-cpm22-ram`):** Fixed `deblock.s` `rrca` (`180a409`); user added 0.1 µF decoupling cap + `SCLK` series resistor. Verified full live 60K CP/M 2.2 on `ez80f91_zdots`: `A:` `DIR` (13 files), `STAT` (`8076k` free), `B:`/`C:`/`D:` `TYPE README.TXT`, `PIP B:DUMP.ASM=A:DUMP.ASM`, `ERA`, and `WBOOT`.

## In Progress / Blockers
- None.

## Exact Next Step
Begin **Phase 5**: Add `[env:ez80f91_flash_boot]` in `platformio.ini` and `ldscripts/flash_boot.ld` for on-chip Flash (`0x000000`) bootstrap with SD-card/bootloader presence diagnostics.

## Active Files
- `platformio.ini`
- `ldscripts/cpm22_ram.ld`
- `src80/boot/startup.s`
- `src80/bios/bios.s`
- `src80/bios/deblock.s`
- `src80/bios/diskdef.inc`
- `src80/bios/diskdef.s`
- `src80/bios/uart0.s`
- `src80/cpm22/cpm22.s`
- `src80/drivers/sdio/src/sd4bit_lowlevel.s`
- `src/cpm_disk.py`
- `doc/plans/2026-12-14_cpm22_port_proposal.md`
- `doc/worklogs/2026-12-15_phase4_cpm22_verified.md`
