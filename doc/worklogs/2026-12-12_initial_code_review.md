# Worklog: Initial Conceptual Code Review

- **Date:** 2026-12-12
- **Time:** 15:25 MST
- **Agent:** Antigravity
- **User:** Project owner

## Summary

Reviewed the conceptual eZ80F91 4-bit SD card assembly in `_ref/example_d7_d4.md` for plausibility, protocol correctness, eZ80F91 GPIO/electrical behavior, and assembler syntax.

### Key Findings
- **Plausibility:** Bit-banged 4-bit SD on a 50 MHz eZ80F91 is viable and fast enough for CP/M or ZPM3 (~250–330 KB/s as written; ~1+ MB/s optimized).
- **Logic/Protocol Bugs:** Missing clock pulse for the low nibble in `write_sd_byte`, swapped nibbles in `read_sd_byte`, MSB/LSB comment mismatch in `send_cmd`, and missing SD 4-bit framing (start/end bits, 4-lane interleaved CRC-16, CRC status token, and busy polling).
- **Hardware/Electrical:** `SCLK` should be push-pull rather than open-drain; `IN0`/`OUT0` RMW on `Px_DR` risks latching pins low; `PC_DDR` should be switched for bus direction control.
- **Assembler Typos:** `OUT0` operand order (`OUT0 (port), A`), `OUTO` typo, and `F0h` needing a leading `0` (`0F0h`).

## Artifacts
- [2026-12-12_sd4bit_conceptual_review.md](../plans/2026-12-12_sd4bit_conceptual_review.md)
