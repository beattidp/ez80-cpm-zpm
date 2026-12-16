# Worklog: 2026-12-15 — Phase 5 On-Chip Flash Bootstrap & Uppercase Prompt

- **Date:** 2026-12-15
- **Time:** 19:25 MST
- **Agent:** Antigravity
- **User:** beattidp

## Summary of Activity
1. **Uppercase CCP Prompt (`A>`):**
   - Updated `src/cpm22_converter.py` to emit `ADD A,'A'` instead of `ADD A,'a'`, regenerating `src80/cpm22/cpm22.s` (`5513/5632` = `97.89%` match vs. OEM `CPM.SYS`).
2. **On-Chip Flash Bootstrap (`[env:ez80f91_flash_boot]`):**
   - Added `ldscripts/flash_boot.ld` (Flash `0x000000`, bootstrap RAM in bank `0x82`, keeping `0x80`/`0x81` free for CP/M 2.2).
   - Added `src80/flash_boot/flash_start.s` (ADL=1 reset entry, programs `CS1`/`CS0`, copies Z80 bootloader to `0x820100`, provides `flash_copy_512_adl` and `flash_jump_cpm_adl`).
   - Added `src80/flash_boot/flash_boot.s` (initializes UART0 + SD card, checks `"EZ80CPM2"` magic at LBA 1, prints clear console error + retry prompt if SD card or boot image is missing, loads CP/M 2.2 from LBA `2..N` into SRAM, and boots).
   - Verified both `pio run -e ez80f91_cpm22_ram` (`0.68 s`) and `pio run -e ez80f91_flash_boot` (`0.63 s`).
3. **Enhanced `src/cpm_disk.py` & Tests:**
   - Added `BootImagePacker` (packs `.text.startup` + `.text.cpm22`/`.text.z80`/`.rodata` into LBA `1..N` with `"EZ80CPM2"` header + CRC-32).
   - Added `--put DRIVE FILE` and `--ls DRIVE` CLI options for injecting/listing files on existing SD images.
   - `python -m pytest -v`: **11 passed in 1.08s**; regenerated `disk/cpm22_sd.img` with embedded boot image.
