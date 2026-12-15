# Worklog: 2026-12-14 — Phase 2 CP/M 2.2 GAS Port & Binary Diff

- **Date:** 2026-12-14
- **Time:** 23:04 MST
- **Agent:** Antigravity
- **User:** beattidp

## Summary of Activity
1. **Fixed Character-Literal Escapes in Phase 1:**
   - Replaced `'\r'` / `'\n'` with `0x0D` / `0x0A` in `src80/bios/uart0.s` and `src80/boot/phase1_smoke.s` (GNU `ez80-elf-as` treats `'\r'` literally as `0x5C`).
2. **Created `src/cpm22_converter.py` & Generated `src80/cpm22/cpm22.s`:**
   - Implemented `Z80ToGasConverter` and `BinaryDiffReport` to translate `doc/reference/cpm2-asm/CPM22.Z80` into GNU `ez80-elf-as` GAS syntax (stripping fixed `MEM`/`ORG` and the trailing placeholder BIOS jump table, fixing the 4 leaked 8080 `M` operands, and converting `DEFB`/`DEFW`/`EQU`/hex literals).
3. **Binary Diff at `MEM = 62` (`0xDC00..0xF1FF`) vs. OEM `CPM.SYS`:**
   - **Result:** `5512 / 5632` bytes match (**97.87%**), with **zero** instruction-encoding or alignment differences.
   - All 120 differing bytes are accounted for:
     - `0x0008..0x003D`: CCP copyright banner (case/padding).
     - `0x0328..0x032D` & `0x0800..0x0805`: DRI 6-byte serial number.
     - `0x038C..0x0781`: Uppercase vs. lowercase CCP error strings.
     - `0x07CE` & `0x07DE`: Default `FCB` spaces (`0x20`) vs. `0x00`.
     - `0x0B0B` (1 byte): `OEM=0x00` vs. `GAS=0x02` — the exact `WRUAL` sector-deblocking fix noted in `doc/reference/cpm2-asm/READ.ME`.
4. **Tests & Build Verification:**
   - Installed `pytest` in the `ez80-cpm-zpm` pyenv virtualenv and updated `requirements.txt`.
   - Added `tests/test_cpm22_converter.py` (`5 passed in 0.11s`).
   - Temporarily excluded `cpm22/cpm22.s` in `platformio.ini` until Phase 3 adds `bios.s`; `pio run` passed (`0.64 s`).
