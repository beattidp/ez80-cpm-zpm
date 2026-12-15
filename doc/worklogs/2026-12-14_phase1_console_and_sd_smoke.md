# Worklog: 2026-12-14 — Phase 1 UART0 Console & SD Sector 0 Smoke Test

- **Date:** 2026-12-14
- **Time:** 22:38 MST
- **Agent:** Antigravity
- **User:** beattidp

## Summary of Activity
1. **Added Z80-Mode UART0 Console Driver (`src80/bios/uart0.s`):**
   - Implemented `uart0_init` (PD0/PD1 Mode 7, 115200 baud 8N1 at 50 MHz, `BRG = 27`), CP/M BIOS `bios_const`, `bios_conin`, `bios_conout`, plus `uart0_putc`, `uart0_puts`, `uart0_crlf`, and `uart0_put_hex8`.
2. **Added Phase 1 Smoke Test (`src80/boot/phase1_smoke.s`):**
   - Initializes UART0, prints banner, initializes 4-bit SD card (`sd_gpio_init` + `sd_init_card`) with retry-on-keypress on failure, reads LBA 0 into `smoke_sector_buf`, hex-dumps bytes `0x000..0x03F` and `0x1F0..0x1FF`, and enters an interactive echo loop (`'r'`/`'R'` re-reads LBA 0).
3. **Updated Startup & Linker Script:**
   - Set `__z80_stack_top = 0xEA00` in `ldscripts/cpm22_ram.ld` and updated `src80/boot/startup.s` to jump via `jp.sis phase1_smoke_test`.
4. **Verified Build:**
   - `pio run` succeeded (`0.66 s`): `2879` text, `0` data, `582` bss (`3461` bytes total), entry point `0x810000`, `.bss` ending at `0xF771`.
5. **Live Hardware Test (`ez80f91_zdots` via SmartCable + `/dev/ttyUSB0` at 115200 8N1):**
   - `pio run -t upload` succeeded (`2.49 s`, entry `0x810000`).
   - UART0 console on `/dev/ttyUSB0` (`FT232R USB UART`) responded to `'r'` with `Read LBA 0 OK:` and hex dump of bytes `0x000..0x03F` and `0x1F0..0x1FF`, and echoed `OK\r` cleanly.
