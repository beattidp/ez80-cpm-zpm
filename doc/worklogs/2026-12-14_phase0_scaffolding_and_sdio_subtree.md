# Worklog: 2026-12-14 — Phase 0 Scaffolding & SDIO Subtree Import

- **Date:** 2026-12-14
- **Time:** 22:22 MST
- **Agent:** Antigravity
- **User:** beattidp

## Summary of Activity
1. **Decoupled `sd4bit_lowlevel.s` in `../ez80f91-sdio-mmc`:**
   - Extracted `_start`, `do_scope_test`, `test_buffer`, `sd_init_status`, and `sector_buf` into `src/main_scope_test.s`.
   - Verified `pio run` in `../ez80f91-sdio-mmc` produced identical ELF section sizes (`2354` text, `0` data, `583` bss) and committed (`3ec7c09`).
2. **Imported SDIO driver via `git subtree`:**
   - Added `../ez80f91-sdio-mmc` (`main`) at `src80/drivers/sdio/` using `git subtree add --prefix=src80/drivers/sdio ../ez80f91-sdio-mmc main --squash`.
3. **Created PlatformIO & Linker Scaffolding:**
   - Updated `.gitignore` for `.pio/`, `__pycache__/`, `*.pyc`, `.pytest_cache/`.
   - Created `platformio.ini` (`src_dir = src80`, `board = ez80f91_zdots`, `board_build.crt0 = false`, `build_src_filter` excluding `main_scope_test.s`).
   - Created `ldscripts/cpm22_ram.ld` (ADL=1 `.text.startup` at `0x810000`; Z80 `.text.z80`/`.rodata`/`.data`/`.bss` at VMA `0xEA00` / LMA `0x80EA00`).
   - Created `src80/boot/startup.s` (ADL=1 trampoline jumping via `jp.sis` to `bios_boot_stub`, calling `sd_gpio_init` and `sd_init_card`).
4. **Verified Build:**
   - `pio run` succeeded (`0.65 s`): `2291` text, `0` data, `70` bss (`2361` bytes total), entry point `0x810000`.
