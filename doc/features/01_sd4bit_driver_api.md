# Feature 01: eZ80F91 4-Bit SD/SDHC Low-Level Driver API & Benchmarks

**Target:** Zilog eZ80F91 (`ez80f91_zdots`, 50 MHz, Z80 mode `MBASE = 0x80`)  
**Pins:** `PB4 = SCLK`, `PB0 = CMD`, `PC7..PC4 = DAT3..DAT0` (10 kΩ pull-ups)  
**Source:** `src/sd4bit_lowlevel.s`

---

## 1. Public Assembly ABI (Z80 Mode, `ADL = 0`)

| Routine | Inputs | Outputs | Clobbers | Notes |
| :--- | :--- | :--- | :--- | :--- |
| `sd_gpio_init` | None | None | `A` | Configures `PB4` (`SCLK=0`), `PB0` (`CMD=1`), `PC7..PC4` (high-Z input), saves `pc_low_mask` |
| `sd_init_card` | None | `Carry=0, A=0` on OK; `Carry=1, A=err` | `A, BC, DE, HL` | Runs 80 clks → `CMD0` → `CMD8` → `ACMD41` → `CMD2` → `CMD3` → `CMD7` → `ACMD6` (4-bit) at ~185 kHz |
| `sd_read_sector` | `BC:DE` = 32-bit LBA, `HL` = 512B buffer | `Carry=0, A=0` on OK; `Carry=1, A=err` | `A, BC, DE, HL, IX` | Sends `CMD17`, polls `DAT0` start bit, reads 512B + 8B CRC-16 |
| `sd_write_sector` | `BC:DE` = 32-bit LBA, `HL` = 512B buffer | `Carry=0, A=0` on OK; `Carry=1, A=err` | `A, BC, DE, HL, IX` | Precomputes 4-lane CRC-16, sends `CMD24`, writes 512B + 8B CRC-16, checks `010` token, polls `DAT0` busy |
| `sd_crc7` | `HL` = 5-byte cmd buffer | `A = (crc7 << 1) \| 0x01` | `A, B, C, D, E` | Preserves `HL` |
| `sd_crc16_4lane` | `HL` = 512B buffer, `DE` = 8B out | Interleaved 4-lane CRC-16 at `(DE)` | `A, BC, DE, HL, IX` | Standard SD `0x1021` per-lane CRC-16 |

### BSS Footprint (`583` bytes total RAM)
- `sector_buf` (`512` B), `cid_buffer` (`17` B), `resp_buffer` (`17` B), `crc16_rx_buf` (`8` B), `crc16_tx_buf` (`8` B), `crc_l0..crc_l3` (`8` B), `cmd_buf` (`6` B), `PB_shadow` (`1` B), `pc_low_mask` (`1` B), `sd_rca_hi/lo` (`2` B), `sd_is_sdhc` (`1` B), `sd_init_status` (`1` B), `sd_last_crc_status` (`1` B).

---

## 2. Measured Live Performance (Agilent MSO6034A, 50 MHz eZ80F91)

Captured live against a **4 GB SDHC card (`TMSD04G`)** at `400–500 MSa/s`:
- **Init Clock (`CMD0..ACMD6`):** `185.87 kHz` (`<= 400 kHz` SD spec compliant)
- **4-Bit Sector Read (`CMD17`, 512 B):**
  - `SCLK` during data transfer: **`1.19 MHz`**
  - 512-byte transfer duration: **`0.995 ms`**
  - **Measured Read Rate:** **`4,115.85 kbps`** (**`502.42 KB/s`**), `crc16_ok: true` across all 4 lanes (`DAT0..DAT3`)
- **4-Bit Sector Write (`CMD24`, 512 B):**
  - `sd_write_bytes_nodir` burst rate: **`~1.35 MHz` `SCLK`** (~**`5,400 kbps`** / **`~660 KB/s`** wire burst), preceded by `sd_crc16_4lane` (~6 ms bit-by-bit CRC precomputation).

---

## 3. CP/M 2.2 / CP/M 3 / ZPM3 BIOS Integration Notes
1. **Z80 Mode (`MBASE = 0x80`):** All routines use `.assume adl=0` and 16-bit `HL`/`BC`/`DE` pointers within the active 64 KB Z80 bank.
2. **512-Byte ↔ 128-Byte Deblocking:** CP/M uses 128-byte logical records; use a 512-byte host sector buffer (`HSTBUF`) and deblock 4 records per physical SD sector (`LBA = track * sectors_per_track + (sector >> 2)`).
3. **SDHC vs. SDSC Addressing:** `sd_read_sector` and `sd_write_sector` automatically check `sd_is_sdhc` (populated by `sd_init_card` from `ACMD41` CCS bit 30) and pass `BC:DE` directly for SDHC/SDXC or byte-shift `<< 9` for SDSC.
