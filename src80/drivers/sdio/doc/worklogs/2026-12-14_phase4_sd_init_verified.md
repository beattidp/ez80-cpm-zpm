# Worklog: Phase 4 Full 1-Bit → 4-Bit SD Card Initialization Verified on MSO 6034A

- **Date:** 2026-12-14
- **Time:** 00:38 MST
- **Agent:** Antigravity
- **User:** Project owner

## Summary

- Implemented `sd_send_cmd_crc_slow` and `sd_init_card` (`80 init clocks -> CMD0 -> CMD8 -> ACMD41 -> CMD2 -> CMD3 -> CMD7 -> ACMD6`) in `src/sd4bit_lowlevel.s`.
- Uploaded live (`pio run -t upload`, 2.34 s) and captured `4,000,000` pts @ `400 MSa/s` (`1 ms/div`) on the Agilent MSO 6034A:
  - `CMD55` (`77 00 00 00 00 65`) → `R1` (`37 00 00 01 20 83`, `crc_ok: true`)
  - `ACMD41` (`69 40 ff 80 00 17`) → `R3` (`3f c0 ff 80 00 ff`, `CCS=1` SDHC/SDXC)
  - `CMD2` (`42 00 00 00 00 4d`) → `R2` (`3f 02 54 4d 53 44 30 34 47 ... a3 49`, `crc_ok: true`, `"TMSD04G"` 4 GB SDHC)
  - `CMD3` (`43 00 00 00 00 21`) → `R6` (`03 eb 08 05 20 15`, `crc_ok: true`, RCA `0xEB08`)
  - `CMD7` (`47 eb 08 00 00 09`) → `R1b` (`07 00 00 07 00 75`, `crc_ok: true`)
