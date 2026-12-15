# Project State — `ez80-cpm-zpm`

## Current Goal
Complete Phase 4 live hardware verification of 60K CP/M 2.2 on `ez80f91_zdots` (`A:`–`D:` SD drives), then proceed to Phase 5 (on-chip eZ80F91 Flash bootstrap).

## Completed Recently
- **Phase 0 (`0f95d70`):** Split `sd4bit_lowlevel.s` from `main_scope_test.s` in `../ez80f91-sdio-mmc` (`3ec7c09`), imported via `git subtree` into `src80/drivers/sdio/`, created `platformio.ini` (`src_dir = src80`), `ldscripts/cpm22_ram.ld`, and `src80/boot/startup.s`.
- **Phase 1 (`e9d16f7`, `279dd7e`):** Implemented Z80-mode UART0 console (`src80/bios/uart0.s`, 115200 8N1) and verified live serial + SD LBA 0 read on `/dev/ttyUSB0`.
- **Phase 2 (`6ee434d`):** Created `src/cpm22_converter.py`, generated `src80/cpm22/cpm22.s`, verified `MEM=62` binary diff vs. OEM `CPM.SYS` (`5512/5632` = `97.87%`, isolating the 1-byte `0x0B0B` `WRUAL` fix), fixed `uart0_crlf` `0x0D`/`0x0A`, and added `tests/test_cpm22_converter.py`.
- **Phase 3 (`edcf294`):** Implemented macro-based multi-DPB (`src80/bios/diskdef.inc`, `src80/bios/diskdef.s` for `A:`–`D:`), 512B↔128B deblocking (`src80/bios/deblock.s`), 17-entry BIOS (`src80/bios/bios.s` at `0xEA00`, `WBOOT` via `call.lil wboot_restore_ccp_adl`), and Python SD image builder (`src/cpm_disk.py`, `tests/test_cpm_disk.py`; 10/10 pytest passing).
- **Phase 4 initial boot (`180a409`):** Fixed stray `rrca` in `deblock.s` (`calc_rec_ptr`), uploaded 60K CP/M 2.2 via SmartCable, and booted to `a>` prompt on `/dev/ttyUSB0`; verified drive switching and `DIR` on `B:`, `C:`, `D:`.

## In Progress / Blockers
- **Hardware signal integrity on 4-bit SD bus:** `SCLK` (`PB4`) double-clocks (drops 1 nibble) on simultaneous `DAT3..DAT0` rising transitions (`0000 -> 1101`, e.g. `0x0D` in `README.TXT`), causing `TYPE README.TXT` to shift by 4 bits after `\r` and `A:` `DIR` (10 dense entries) to report `No file`. Confirmed not software-timing related (adding 4+2 `nop`s in `SD_READ_BYTE_INLINE` had zero effect; reverted).
- **Bench fix needed:** Short direct GND wire, separate `SCLK` from `DAT3..DAT0`, 33–100 Ω series resistor on `PB4` and/or 22–47 pF cap on `SCLK` to GND at the SD socket.

## Exact Next Step
After applying `SCLK` damping/grounding on the bench, run `pio run -t upload` and re-run the `/dev/ttyUSB0` CP/M 2.2 verification (`DIR`, `STAT`, `B:`/`C:`/`D:` `TYPE README.TXT`, `PIP B:DUMP.ASM=A:DUMP.ASM`, `WBOOT`), then tag `v0.1-cpm22-ram`.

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
- `src/cpm22_converter.py`
- `doc/plans/2026-12-14_cpm22_port_proposal.md`
- `doc/worklogs/2026-12-14_phase4_cpm22_hardware_verification.md`
