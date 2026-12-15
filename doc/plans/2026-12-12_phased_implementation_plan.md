# Phased Implementation Plan: eZ80F91 4-Bit SD Card Interface

**Target Hardware:** Zilog eZ80F91 Mini Enet Module (`eZ80F916005MODG`, 5 MHz crystal + PLL ×10 = 50 MHz, 128 KB SRAM on `CS1`, 256 KB on-chip Flash, no external NOR Flash) on the eZ80F91 Modular Development Kit (`eZ80F910200KITG`).  
**Connection:** ~30 mm jumper wires to SD breakout with 10 kΩ pull-ups on `CMD`, `SCLK`, and `DAT0–DAT3`.  
**Execution Mode:** Z80 mode (16-bit, `MBASE = 0x80`) for CP/M / ZPM3 compatibility.

---

## Phases

1. **Phase 1 — `ez80f91_mini` PlatformIO Target (`../eZ80-PlatformIO/platform-zilog_ez80`):**
   - Board JSON (`boards/ez80f91_mini.json`), 128 KB RAM/ROM linker scripts (`ez80f91_mini_ram.ld`, `ez80f91_mini_rom.ld`), and BSP (`bsp/ez80f91_mini/`) with 5 MHz → 50 MHz PLL ×10 startup and UART0 (`PD0/PD1`, `PD2` IrDA disable).
   - **Status:** Complete (`c4b7cfe`).

2. **Phase 2 — Project Build & Optimized `ez80-elf-as` Scope-Test Source:**
   - Hybrid Z80-mode RAM linker script (`ldscripts/z80_ram.ld`), `platformio.ini`, and `src/sd4bit_lowlevel.s` with macros, unrolled 2× byte loops, Port A shadow register, `PC_DDR` bus direction switching, and `do_scope_test` for Agilent MSO 6034A capture.
   - **Status:** Complete (builds cleanly with `pio run`).

3. **Phase 3 — Logic Analyzer Verification (MSO 6034A):**
   - Upload to RAM via SmartCable (`pio run -t upload`) and capture `SCLK`, `CMD`, and `DAT3..DAT0` to verify edge quality, 2 clocks/byte, and nibble order.

4. **Phase 4 — SD Protocol Layer & Card Initialization (1-Bit → 4-Bit):**
   - Implement CRC-7, `sd_read_resp` (48-bit and 136-bit), and initialization (`CMD0` → `CMD8` → `ACMD41` → `CMD2` → `CMD3` → `CMD7` → `ACMD6`) at ≤ 400 kHz.

5. **Phase 5 — Reliable 512-Byte Sector Read/Write:**
   - Implement `CMD17` (single-block read with start-bit polling and 4-lane CRC-16 check) and `CMD24` (single-block write with bit-sliced 4-lane CRC-16, `DAT0` CRC status token `010`, and busy polling).
