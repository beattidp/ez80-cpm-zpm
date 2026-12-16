# Proposal: Porting CP/M 3 & ZPM3 to eZ80F91 (ADL-Assisted Banked Memory)

**Date:** 2026-12-15  
**Target:** Zilog eZ80F91 (`ez80f91_zdots`, 50 MHz, 512 KB `CS1` SRAM, 256 KB internal Flash)  
**References:** `~/github/Ho-Ro/CPM3/`, `~/github/Ho-Ro/ZPM3/`  

---

## 1. Architecture: eZ80 ADL-Assisted Banked Memory (Zero External MMU)

### 1.1 The `MBASE` vs. `COMMONBASE` Challenge
CP/M 3 / ZPM3 expects a split 64 KB Z80 address space at `COMMONBASE` (e.g., `0xF000`):
- **`0x0000–0xEFFF` (Banked):** Switches between **Bank 0** (System: Banked BDOS + Banked BIOS + BCB/hash buffers) and **Bank 1** (TPA: ~60 KB user program space), plus optional Banks 2+ for extra buffers or RAM disk.
- **`0xF000–0xFFFF` (Common):** Must remain fixed and coherent across Bank 0 and Bank 1 so resident BDOS/BIOS code, the System Control Block (SCB), and the active stack do not disappear during a bank switch.

Unlike a Z180 (which has hardware `CBAR`/`CBR`/`BBR` MMU registers), the **eZ80 has no MMU**: writing `MBASE` (`ld mb, a`) remaps the entire 64 KB Z80 address space (`0x0000–0xFFFF`) at once.

### 1.2 Exploiting `ADL = 1` Mode
Because `ADL = 1` mode uses a **24-bit `PC` and 24-bit `SPL`** that are completely unaffected by `MBASE`, we can implement standard banked CP/M 3 / ZPM3 with **zero external hardware** and **unmodified `CPM3.SYS` / `ZPM3`**:

- **512 KB `CS1` SRAM Bank Map (`0x800000–0x87FFFF`):**
  - `0x80` (`0x800000–0x80FFFF`): **CP/M Bank 0** (System bank: `BNKBDOS` + `BNKBIOS` + BCB/hash buffers)
  - `0x81` (`0x810000–0x81FFFF`): **CP/M Bank 1** (TPA bank: ~60 KB TPA from `0x0100–0xEFFF`)
  - `0x82–0x86`: **CP/M Banks 2–6** (data-only banks for extra disk cache / RAM disk)
  - `0x87` (`0x870000–0x87FFFF`): **ADL-only supervisor space** (`SELMEM`, `MOVE`/`XMOVE`, 4-bit SD driver, `SPL` stack)

- **Common Memory Coherence Across Bank 0 & Bank 1:**
  - **Read-only Common code** (`RESBDOS` + Resident BIOS jump table/stubs) is loaded identically into both `0x80F000` and `0x81F000` at cold boot.
  - **Mutable Common RAM** (SCB, resident BDOS/BIOS state, shared stack — ~512 B–1 KB): `SELMEM` in the resident BIOS executes `CALL.LIL selmem_adl` (entering `0x87xxxx` in `ADL = 1`), copies only the mutable Common RAM window between the outgoing and incoming banks via a single 24-bit `LDIR` (~50–100 µs at 50 MHz), updates `MBASE` (`ld mb, a`), and returns via `RET.L` into the identical Common code address in the new bank.
  - Banks 2–6 never execute Z80 code, so they do not need Common mirrored.

- **Zero-Bounce `XMOVE` / `MOVE`:**
  - Per `zpm3s/bios.txt`, `XMOVE` takes `C` = source bank and `B` = destination bank, and `MOVE` must return with `HL` and `DE` pointing past the moved data.
  - In `ADL = 1` mode, `MOVE` performs a single 24-bit `LDIR` directly from `(src_bank << 16) | HL` to `(dst_bank << 16) | DE` with zero bounce buffer.

- **Native 512-Byte SD I/O (`PSH = 2, PHM = 3`):**
  - CP/M 3's BDOS handles 512-byte blocking/deblocking natively when the 17-byte DPB sets `PSH = 2, PHM = 3`.
  - An `ADL = 1` SD driver in `0x870000+` (or Flash) reads/writes 512-byte SD sectors directly into `(dma_bank << 16) | dma_addr` set by `SETBNK` + `SETDMA`, eliminating BIOS deblocking buffers.

---

## 2. Phased Implementation Plan (CP/M 3 → ZPM3)

1. **Phase A — Non-Banked CP/M 3 Bring-Up (`MBASE = 0x80`):**
   - Implement the 33-entry CP/M 3 BIOS jump table, `UART0` character I/O, and native 512-byte SD `READ`/`WRITE` (`PSH = 2, PHM = 3`).
   - Boot via `CPMLDR` (loaded by the Phase 5 Flash bootstrap) to verify CP/M 3 BDOS + `CPM3.SYS` in a single bank.
2. **Phase B — Banked CP/M 3 (`MBASE = 0x80..0x87`):**
   - Enable `SELMEM` (`CALL.LIL` + Common RAM sync), `XMOVE`/`MOVE` (24-bit `LDIR`), `SETBNK` + 24-bit DMA SD I/O, and banked `CPM3.SYS` (~60 KB TPA).
3. **Phase C — ZPM3 Drop-In Upgrade:**
   - Swap `RESBDOS3.SPR` / `BNKBDOS3.SPR` and `ZPM3LDR` from `Ho-Ro/ZPM3` (which uses the exact same CP/M 3 BIOS ABI) and verify command history, ZCPR3 features, and `test152.com`.
4. **Phase D — Optional Enhancements:**
   - eZ80F91 on-chip RTC integration for CP/M 3 `TIME` (file timestamps), RAM disk in Banks 2–6, and optional `sd_read_sector` CRC-16 toggle utility.

---

## 3. Build & Packaging Strategy

- **Option 1 (Standard DRI Flow via `zxcc`):** Install `zxcc` (`Ho-Ro/ZXCC`) to run DRI `RMAC`/`LINK`/`GENCPM` to produce `CPM3.SYS` from `.SPR` modules (works identically for both CP/M 3 and ZPM3).
- **Option 2 (Native `ez80-elf-as` + Python Packer):** Assemble `BNKBIOS3` with `ez80-elf-as`, convert to a page-relocatable `.SPR` via a Python ELF-to-SPR packer in `src/`, and assemble `CPM3.SYS` via `GENCPM` under `zxcc` (or a Python `CPM3.SYS` builder).

---

## 4. Documentation Audit (`Ho-Ro/{CPM3,ZPM3}` vs. Additional Docs Needed)

### Already Present in `~/github/Ho-Ro/{CPM3,ZPM3}/`
- **CP/M 3.1 sources & DRI reference BIOS:** `bioskrnl.asm`, `boot.asm`, `move.asm`, `scb.asm`, `cpmldr.asm`, `loader3.asm`, `drvtbl.asm`, `resbdos.asm`, `bnkbdos` sources, `gencpm.plm`.
- **ZPM3 sources, prebuilt `.SPR`s & docs:** `resbdos3.spr`, `bnkbdos3.spr`, `zpm3ldr.rel`, `bios.txt` (clarifies `XMOVE` `C`=src/`B`=dst and `MOVE` `HL`/`DE` return contract), `scb.txt`, `zpm3.txt`, `zpm3ldr.txt`, `makedos.txt`.

### Recommended Additional References
1. **Digital Research *CP/M Plus (CP/M 3) System Guide*** (Chapters 2–5 & Appendix A):
   - Exact register contracts for all **33 BIOS entry points** (including `DEVTBL`, `DEVINI`, `DRVTBL`, `MULTIO`, `FLUSH`, `SETBNK`, `XMOVE`, `TIME`), **17-byte DPB** (`PSH`/`PHM`), **25-byte DPH**, and `CPM3.SYS` header format.
2. **Zilog *eZ80 CPU User Manual* (`UM0077`)**:
   - Mixed-mode `CALL.LIL` / `RET.L` / `SPL` / `SPS` stack-frame and interrupt behavior.
3. **Zilog *eZ80F91 Product Specification* (`PS0270`)**:
   - On-chip RTC register definitions (only needed if implementing CP/M 3 `TIME` in Phase D).

---

## 5. ZCPR / Z-System Roadmap

**ZCPR** (*Z80 Command Processor Replacement*) replaces the **CCP** (command shell) without modifying BDOS or BIOS, adding `DU:`/`DIR:` navigation (e.g., `A1:`), `.COM` search paths, multi-command lines (`;`), flow control (`IF`/`ELSE`/`FI`), and (in ZCPR3) full Z-System buffers.

- **CP/M 2.2 Track:**
  - **ZCPR1 / ZCPR2:** Drop-in 2 KB (`0x0800`) replacement at `0xD400–0xDBFF` with zero changes to BDOS, BIOS, or `WBOOT` restore.
  - **ZCPR3 / ZCPR3.3 / ZCPR3.4:** Uses the 2 KB CPR slot plus ~1–2 KB of external Z3 buffers (`ENV`, `NDR`, Path, Message, Wheel Byte), fitting at 58K (or 60K+ once `sd4bit_lowlevel.s` moves to `ADL = 1`).
- **CP/M 3 / ZPM3 Track (Recommended):**
  - `Ho-Ro/ZPM3` includes built-in ZCPR3 hooks (`setz3.com`, `autotog.com`, `clrhist.com`).
  - **Z3PLUS** (ZCPR3 for CP/M Plus / ZPM3) layers cleanly on top of banked ZPM3 while preserving a ~56–60 KB TPA.
