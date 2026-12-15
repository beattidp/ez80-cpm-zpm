# Conceptual Review: eZ80F91 4-Bit SD Card Interface

**Source reviewed:** `_ref/example_d7_d4.md`  
**Target:** eZ80F91 (50 MHz, 3.3V native I/O) for CP/M or ZPM3 storage

---

## 1. Overall Plausibility

- **Feasibility & Performance:** A bit-banged 4-bit SD interface on a 50 MHz eZ80F91 is **plausible and fast enough** for CP/M or ZPM3.
  - As written (with `CALL` overhead per clock/nibble), throughput is roughly **250–330 KB/s**.
  - When optimized (inlining clock toggling, caching port values in registers, and unrolling), throughput can exceed **1+ MB/s**, which is well above typical CP/M / ZPM3 disk I/O requirements.
- **Pin Mapping (`PC7=DAT3..PC4=DAT0`):** Well-chosen. MSB-to-LSB alignment requires no bit-swizzling, and `PC4–PC7` avoid UART0 TX/RX (`PC0`/`PC1`).
- **Trade-off vs. eZ80F91 Hardware SPI (Port B):**
  - **Hardware SPI** is much simpler (no mandatory CRC-16 on writes, hardware shifting up to 12.5 MHz).
  - **4-bit SD mode** is viable and modern-card-friendly, but requires full SD protocol framing: CRC-7 on commands, 4-lane interleaved CRC-16 on writes, bus direction control, and 1-bit initialization followed by `ACMD6` to switch to 4-bit mode.

---

## 2. Critical Logic & Protocol Bugs

### 2.1 `write_sd_byte` (lines 100–118) — Missing clock pulse for the low nibble
- `sd_clock_low` and `sd_clock_high` wrap **only** the high nibble.
- The low nibble is written while `SCLK` is still HIGH, and `read_mask_write` returns without clocking `SCLK` low and high.
- **Impact:** The SD card only sees 1 clock per byte instead of 2 and never latches the low nibble.

### 2.2 `read_sd_byte` (lines 142–158) — Nibbles are swapped
- SD 4-bit mode transmits the **high nibble first** (`b7..b4`) and the **low nibble second** (`b3..b0`).
- The code shifts the *first* nibble right 4 bits into `b3..b0` and keeps the *second* nibble in `b7..b4`, inverting every byte (`0x12` → `0x21`).
- **Fix:** Keep the first nibble in `b7..b4` and shift the second nibble right 4 bits into `b3..b0`.

### 2.3 `send_cmd` (lines 38–61) — Comment/endianness mismatch
- The comment states the buffer is `"LSB first (least-significant byte)"`, but the code walks forward (`INC HL`) shifting bit 7 first (`RL E`).
- SD commands are MSB-first (most-significant byte first), so **the code is right and the comment is wrong**.

### 2.4 Missing SD 4-bit Framing & 4-Lane CRC-16
- **Reads:** Must poll for the start bit (`0` on `DAT0..DAT3`) before reading 512 bytes, then clock out 16 clocks of CRC-16 + 1 end bit (`1111b`).
- **Writes:** Must send:
  1. Start bit (`0000b`)
  2. 512 data bytes
  3. **4 independent 16-bit CRC-CCITTs** (one per `DAT0–DAT3` line, interleaved over 16 clocks / 8 bytes — mandatory, otherwise the card rejects every write with CRC error `101`)
  4. End bit (`1111b`)
  5. Switch `DAT` lines to input, read the `DAT0` CRC status token (`010` = accepted), and poll `DAT0` until high (not busy).
- *Optimization note:* The 4-lane CRC-16 can be computed efficiently on the eZ80 using **bit-sliced parallel CRC-16** (updating all 4 lanes simultaneously).

---

## 3. eZ80F91 Hardware & Electrical Issues

- **Open-drain on `SCLK`:** `SCLK` must be **push-pull**, not open-drain. Open-drain creates slow RC rising edges that risk double-clocking and severely cap clock speed.
- **Open-drain RMW hazard (`IN0`/`OUT0`) & bus release:**
  - On the eZ80F91, reading `Px_DR` reads the **external pin state**, not the output latch. Doing read-modify-write (`IN0` → `AND`/`OR` → `OUT0`) on open-drain ports can accidentally latch other pins low if they are externally pulled low or rising slowly.
  - `read_sd_byte` never releases `PC7..PC4` (by writing `1` in open-drain or switching `PC_DDR` to input), so any `0` bits from a prior write will fight the SD card.
  - **Recommendation:** Drive `SCLK` push-pull, switch `PC_DDR` (direction register) between push-pull output and high-Z input for write vs. read blocks (keeping external 10–50 kΩ pull-ups for idle high), and maintain a shadow byte for Port A to avoid `IN0` RMW hazards.
- **eZ80 ADL vs. Z80 mode `BC` loop check:**
  - `XOR A / OR B / OR C` only tests the lower 16 bits of `BC` (safe in Z80 mode or if `BCU == 0` in ADL mode, and can be shortened to `LD A, B / OR C`).
  - Uncomment the zero-length guard if `BC == 0` is possible.

---

## 4. Assembler Syntax & Typo Fixes

- **Lines 56, 68, 76:** `OUT0 A,(port)` has reversed operands — eZ80 syntax is `OUT0 (port), A`.
- **Line 117:** `OUTO` uses letter `O` instead of digit `0` (`OUT0`).
- **Lines 102, 145, 154:** `F0h` should be `0F0h` (or `0xF0` consistently) so assemblers do not parse it as a label.

---

## 5. Recommended Next Steps

1. Fix the syntax/logic bugs and run the MSO scope test (`do_scope_test`) with push-pull `SCLK` and `DAT`.
2. Decide between continuing **4-bit SD mode** (implementing 1-bit init, CRC-7, `ACMD6`, and bit-sliced 4-lane CRC-16) vs. prototyping first with **eZ80F91 hardware SPI**.
