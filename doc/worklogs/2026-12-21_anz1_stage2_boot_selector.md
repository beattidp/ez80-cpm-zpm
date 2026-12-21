# Worklog: Anz1 Stage-2 Multi-OS Boot Selector & Full 1 MiB Image Builder

- **Date / Time:** 2026-12-21 08:03 MST
- **Agent:** Antigravity
- **User:** `beattidp`
- **Target:** Anz1 rev1.0 (`eZ80F93` @ `19.6608 MHz`, `XC9572XL-5-VQ44`, `M25PE80` 1 MiB SPI Flash, `/dev/ttyUSB3` `38400 8N1`)

## Summary

Tagged Milestone 1 (`v0.3-anz1-cpm22-ram` on `1fcf3aa`) and implemented Milestone 2 — the Anz1 Stage-2 Multi-OS Boot Selector, Boot Config Page (`0x007F00`), and full `1 MiB` M25PE80 Flash image packer:

1. **Stage-2 Linker Script & Startup (`ldscripts/anz1_stage2.ld`, `src80/anz1_stage2/stage2_start.s`):**
   - Linked at `0x000100..0x003EFF` (safely below LS-DOS `0x4300`, CP/M `0xD400`, Stage-1 `0xE000`, and high-bank `0x010000`).
   - Entry `_start` executes `DI` + `JP.LIL _start_adl` (works identically from `bootsector.s` `ADL=0` or ZDI SmartCable `ADL=1`), disables WDT/CPLD Boot ROM, zeroes `.bss`, sets `MBASE=0x00`, and enters `stage2_main`.
   - Exports `stage2_copy_256_adl` and `stage2_jump_adl`.
2. **Stage-2 Multi-OS Boot Manager (`src80/anz1_stage2/stage2_main.s`):**
   - Initializes UART0 (`38400 8N1` via `uart0_init_brg(32)`) and verifies `M25PE80` JEDEC `RDID`.
   - Reads and validates Boot Config Page (`Page 127` / `0x007F00`, magic `"AZ1B"`, 16-bit additive checksum), falling back to defaults if erased/invalid.
   - Displays interactive menu with configurable autoboot countdown (`[1] CP/M 2.2`, `[2] LS-DOS 6.2`, `[D] Toggle default OS`, `[T] Cycle timeout`, `[S] Save config`).
   - Boots `"EZ80CPM2"` from `0x080000` (loads stub + CP/M pages via `stage2_copy_256_adl` and jumps in `ADL=1`) or LS-DOS 6.2 IPL from `0x008000` to `0x4300` (rejects erased `0xFF`).
3. **PlatformIO (`platformio.ini`):**
   - Added `[env:anz1_rev1_stage2]` (`board = anz1_rev1_0_f92`) and excluded `-<anz1_stage2/*>` from `[env:ez80f91_cpm22_ram]`.
4. **Full 1 MiB Image Builder & Tests (`src/anz1_flash_img.py`, `tests/test_anz1_flash_img.py`):**
   - Added `BootConfig` (`"AZ1B"` 256 B page + checksum), `Anz1BootPacker.pack_stage2()`, `Anz1BootPacker.patch_stage1()`, and CLI flags `--stage1-bin`, `--stage2-elf`, `--default-os`, `--timeout`, `--uart-brg`.
   - Built `disk/anz1_flash_1m.bin` (`1,048,576 B`, `s1_secs=8`, `s1_load=0x0100`, `cfg_magic='AZ1B'`, `cpm_magic='EZ80CPM2'`, 13 files on `A:`, `README.TXT` on `B:`).

## Verification

- **Builds:**
  - `ez80f91_cpm22_ram`: SUCCESS (`RAM 1399 B`, `Flash 235 B`)
  - `ez80f91_flash_boot`: SUCCESS (`RAM 590 B`, `Flash 353 B`)
  - `anz1_rev1_cpm22_ram`: SUCCESS (`RAM 459 B`, `Flash 163 B`)
  - `anz1_rev1_stage2`: SUCCESS (`RAM 528 B`, `Flash 690 B`, `2048 B` = `8` pages padded)
- **Tests:** `pytest -v` → **24 passed** in 1.60s.
- **Live Hardware Verification (`/dev/ttyUSB3` @ `38400 8N1` via ZDI):**
  - First interactive capture caught a real bug in `stage2_main.s`: `uart0_crlf` clobbered `A` (`0x0A`) right before key dispatch (`cp '1'`/`'2'`/`'D'`/`'T'`/`'S'`). Fixed with `push af` / `pop af` around echo + CRLF.
  - Second interactive capture verified on silicon:
    - Banner & default config fallback: `Anz1 Multi-OS Boot Manager v0.1` / `No valid boot config at 0x007F00 (using defaults).`
    - `d` toggled `Default: CP/M 2.2` → `Default: LS-DOS 6.2`
    - `2` reported `No LS-DOS image at 0x008000.` and returned to menu
    - `1` reported `No valid EZ80CPM2 image at 0x080000.` and returned to menu
  - Regenerated `disk/anz1_flash_1m.bin` with the fixed Stage-2 ELF.

## M25PE80 Flash Programming (Digilent JTAG-HS2, 2 MHz DSPI)

- **Probe:** `JEDEC ID (0x9F): 20 80 14`, `Status (0x05): 0x00` (`Detected: M25PE80`)
- **Regions written and verified byte-for-byte from `disk/anz1_flash_1m.bin`:**
  - `0x000000–0x0008FF` (`2,304 B`): Stage-1 `bootsector.bin` (patched: `8` pages → `0x0100`) + Stage-2 (`8` pages)
  - `0x007F00–0x007FFF` (`256 B`): Boot Config Page (`"AZ1B"`, default CP/M 2.2, 3s timeout, `UART0_BRG_L=32`)
  - `0x080000–0x0FFFFF` (`524,288 B`): CP/M 2.2 `A:` (`EZ80CPM2` + 13 OEM files) + `B:` (`README.TXT`)

## Next Step

Power off, remove `J11`, restore `J6` (`1–3` and `2–4` for Serial Flash `U11`), park `P11` (`1–2`), and power on to verify autonomous cold boot: `eZ80F93` trampoline → CPLD `boot0.s` → Stage-1 → Stage-2 menu → CP/M 2.2 `A>`.
