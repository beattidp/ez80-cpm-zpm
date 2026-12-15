# Worklog: Phase 1 & Phase 2 — `ez80f91_mini` Target and `sd4bit_lowlevel.s`

- **Date:** 2026-12-12
- **Time:** 18:23 MST
- **Agent:** Antigravity
- **User:** Project owner

## Summary

1. **Phase 1 (`../eZ80-PlatformIO/platform-zilog_ez80`, commit `c4b7cfe`):**
   - Added `boards/ez80f91_mini.json`, `ldscripts/ez80f91_mini_ram.ld`, `ldscripts/ez80f91_mini_rom.ld`, and `bsp/ez80f91_mini/` with 5 MHz → 50 MHz PLL ×10 initialization, 128 KB SRAM (`CS1`), `CS0` disabled, and `PD2` High for UART0 RS232.
2. **Phase 2 (`ez80f91-sdio-mmc`):**
   - Created `platformio.ini`, `ldscripts/z80_ram.ld`, and `src/sd4bit_lowlevel.s` (`ez80-elf-as`, Z80 mode `adl=0` with ADL=1 PLL/MBASE bootstrap).
   - Verified clean build (`pio run`) and section layout via `ez80-elf-objdump -h`:
     - `.text.startup` at `0x00800000` (size `0x38`)
     - `.text.z80` at VMA `0x00000100` / LMA `0x00800100` (size `0x26a`)
     - `.rodata` at `0x0000036a` (size `0x8`), `.bss` at `0x00000372` (size `0x2`)

## 23:44 MST — ZDI `RFB` Clock Divider Fix & Live Upload Verification

- **Root Cause Confirmed:** ZDS II packet captures (`02a_zds_connect_mini_enet.pcap` vs. `02_zds_connect.pcap`) showed that `RFB` is the Smart Cable ZDI clock divider (`RFB=1` at 50 MHz, `RFB=8` at 5 MHz, `RFB=11` alt-freq).
- **`zilog-smartcable` (`9a1e4d8`):** Added `zdi_clock_divider_for_f_xtal()`, `Ez80ZdiTarget(..., f_xtal=...)`, `--f-xtal` CLI flag, and unit tests (30/30 passing).
- **`platform-zilog_ez80` (`2761a3e`):** Added `"f_xtal": "5000000UL"` to `boards/ez80f91_mini.json` and wired `--f-xtal` through `builder/main.py` and `builder/upload.py`.
- **Live Upload:** `pio run -t upload` succeeded (`Uploaded .pio/build/ez80f91_mini_scope/program.hex (entry=0x800000)` in 2.21 s) on Smart Cable `050513-00CD`.
