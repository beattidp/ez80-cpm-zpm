# Worklog: 2026-12-14 — Phase 3 BIOS, Deblocking, Multi-DPB & Disk Image Builder

- **Date:** 2026-12-14
- **Time:** 23:12 MST
- **Agent:** Antigravity
- **User:** beattidp

## Summary of Activity
1. **Macro-Based Multi-DPB Definitions (`src80/bios/diskdef.inc`, `src80/bios/diskdef.s`):**
   - Added GAS `.macro` builders (`DISKDEF_DPH`, `DISKDEF_DPB`, `DISKDEF_GEOM`) and instantiated 4 distinct drives:
     - `A:` `HD8M_4K` (8 MB, `SPT=32`, `BLS=4096`, `DRM=511`, `OFF=2`, LBA `2048`)
     - `B:` `HD4M_2K` (4 MB, `SPT=32`, `BLS=2048`, `DRM=255`, `OFF=0`, LBA `18432`)
     - `C:` `FD256K_1K` (256 KB, `SPT=32`, `BLS=1024`, `DRM=63`, `OFF=0`, LBA `26624`)
     - `D:` `HD8M_8K` (8 MB, `SPT=64`, `BLS=8192`, `DRM=511`, `OFF=0`, LBA `27136`)
2. **512B ↔ 128B Deblocking & 17-Entry BIOS (`src80/bios/deblock.s`, `src80/bios/bios.s`):**
   - Implemented `deblock.s` wired to `sd_read_sector`/`sd_write_sector` with 32-bit LBA math and `WRDIR` write-through.
   - Implemented `bios.s` with the 17-entry CP/M 2.2 jump table at `0xEA00`, `BOOT`, and `WBOOT` (using `call.lil wboot_restore_ccp_adl` to restore clean CCP+BDOS from `0x811000` → `0x80D400`).
3. **60K CP/M 2.2 Linker & Build Verification:**
   - Updated `ldscripts/cpm22_ram.ld`, `src80/boot/startup.s`, and `platformio.ini`.
   - `pio run` succeeded (`0.63 s`): `8804` text, `0` data, `1399` bss (`10203` bytes total).
   - Verified symbols: `_start = 0x810000`, `CBASE = 0xD400`, `FBASE = 0xDC06`, `BOOT = 0xEA00`, `WBOOT = 0xEA03`, `__bss_end = 0xFB9F` (1,121 B headroom below `0x10000`).
4. **Python CP/M Disk Image Builder & Tests (`src/cpm_disk.py`, `tests/test_cpm_disk.py`):**
   - Implemented `DriveSpec`, `CpmFilesystem`, and `SdImageBuilder`.
   - `python -m pytest -v`: **10 passed in 0.69s** (including round-trips on all 4 geometries and full MBR + Xerox 1800 `.COM` image build).
