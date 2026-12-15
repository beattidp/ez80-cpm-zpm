# Worklog: 2026-12-14 — Project Kickoff & CP/M 2.2 Porting Proposal

- **Date:** 2026-12-14
- **Time:** 22:01 MST
- **Agent:** Antigravity
- **User:** beattidp

## Summary of Activity
1. Reviewed `notes.md`, `doc/reference/` (`CPM22.Z80`, `DEBLOCK.ASM`, `DISKDEF.LIB`, `xerox-1800/` binaries), and the sibling `../ez80f91-sdio-mmc` 4-bit SD driver repository.
2. Verified local toolchain availability (`ez80-elf-as` GNU Binutils 2.46, `ez80-elf-ld`, `pio`, `python3`) and `ez80f91_zdots` board configuration (512 KB `CS1` SRAM at `0x800000..0x87FFFF`, 50 MHz, UART0 at 115200 baud).
3. Finalized the porting proposal in `doc/plans/2026-12-14_cpm22_port_proposal.md`:
   - Approved splitting `sd4bit_lowlevel.s` in `../ez80f91-sdio-mmc` and importing via `git subtree`.
   - Approved `MBASE = 0x80` 60K CP/M 2.2 memory map with ADL=1 trampoline and `WBOOT` CCP backup in `0x810000+` during RAM bring-up.
   - Analyzed `SPT = 32` tradeoffs and `BLS = 1024` directory/capacity constraints, and specified macro-based multi-DPB definitions (`A:`–`D:`) for testing and user customization.
   - Added Phase 5 for an on-chip eZ80F91 Flash bootstrap with console diagnostics for missing SD card or missing bootloader.
