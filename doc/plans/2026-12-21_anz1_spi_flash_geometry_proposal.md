# Proposal: Anz1 1 MiB M25PE80 SPI Flash Geometry & Dual-OS Boot Architecture

**Date:** 2026-12-21  
**Target:** Anz1 rev1.0 (`XC9572XL-5-VQ44` CPLD + `M25PE80` 1 MiB SPI Flash + 128 KiB `CS0` SRAM)  
**CPUs:** `eZ80F92/F93` @ `19.6608 MHz` (bring-up) / `eZ80L92` @ `47.9232 MHz` (Flash-less production target)  
**Console / Debug:** `/dev/ttyUSB3` (`38400 8N1`), ZDI SmartCable connected  
**Related Repos:** `../xilinx-XC9572XL/`, `../eZ80-PlatformIO/platform-zilog_ez80/bsp/anz1_rev1/`

---

## 1. Overview

The on-board **M25PE80** serial SPI Flash provides `1,048,576 bytes` (`4,096 × 256 B` pages). Unlike standard 4 KiB-sector NOR Flash, its **Page Write (`0x0A`)** command auto-erases and programs a single **256-byte page** directly, eliminating the need for a 4 KiB read-modify-write buffer.

This proposal places the boot loader and **LS-DOS 6.2** in the lower `512 KiB` (`0x000000–0x07FFFF`) and **CP/M** in the upper `512 KiB` (`0x080000–0x0FFFFF`, Flash Sectors `8–15`, `A19 = 1`), preserving the existing verified CPLD bootstrap (`boot0.s`) and Stage-1 boot sector (`bootsector.s`) unchanged.

---

## 2. Proposed 1 MiB M25PE80 Flash Map (`4,096 × 256 B` Pages)

| Region | Byte Range | Page Range (`256 B`) | Size | Alignment | Purpose |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Stage-1 Boot** | `0x000000–0x0000FF` | `0` (`0x000`) | `256 B` | Page 0 | Existing `bootsector.s` loaded by CPLD `boot0.s` to `0xE000` |
| **Stage-2 Loader** | `0x000100–0x003EFF` | `1..62` (`0x001..0x03E`) | `15.5 KiB` | Subsector `0..3` | Multi-OS boot menu, timeout countdown, optional serial flasher/monitor |
| **Boot Config** | `0x003F00–0x003FFF` | `63` (`0x03F`) | `256 B` | Single page | Default OS, timeout, UART baud/clock select, partition table + CRC16 |
| **LS-DOS 6.2** | `0x004000–0x07FFFF` | `64..2047` (`0x040..0x7FF`) | `496 KiB` | `16 KiB` aligned | LS-DOS 6.2 system + files (`31 × 16 KiB` cylinders) |
| **CP/M System** | `0x080000–0x083FFF` | `2048..2111` (`0x800..0x83F`) | `16 KiB` | `64 KiB` Sector 8 | CP/M reserved tracks (`OFF = 2`): CP/M 2.2 image or CP/M 3 `CPMLDR` |
| **CP/M Filesystem** | `0x084000–0x0FFFFF` | `2112..4095` (`0x840..0xFFF`) | `496 KiB` | `16 KiB` aligned | CP/M `A:` directory + data blocks (`248 × 2 KiB` blocks) |

*Alternative:* Reserving `32 KiB` for Stage-2 (`0x000000–0x007FFF`) shifts the LS-DOS start to `0x008000` (`480 KiB` = `30 × 16 KiB` cylinders) for a richer monitor/XMODEM flasher while leaving CP/M unchanged at `0x080000`.

---

## 3. Boot Chain & Multi-OS Selector

No changes are required to `boot0.s` or the `XC9572XL` CPLD bitstream:

1. **`boot0.s` (CPLD 128 B ROM):** Detects M25PE80 via `RDID (0x9F)`, reads Page `0` to `0xE000`, leaves `PB4` (`/CS`) low at offset `0x000100`, jumps to `0xE000`.
2. **`bootsector.s` (Page `0`):** Configures `CS0` (`0x000000–0x01FFFF`), disables CPLD Boot ROM (`MOD4_OPREG 0x04 <- 0x02`), streams Stage-2 (Pages `1..N`, e.g., `16–32` sectors = `4–8 KiB`) into SRAM, deasserts `/CS`, and transfers control to Stage-2.
3. **Stage-2 Boot Manager:**
   - Reads the single-page **Boot Config (`0x003F00`)** — updating the default OS or timeout only rewrites one 256 B page via `PW (0x0A)`.
   - Presents a UART0 menu (`38400 8N1`) with a configurable countdown:
     - `[1] CP/M 2.2` (or CP/M 3 / ZPM3) — loads from `0x080000` and jumps to BIOS cold boot.
     - `[2] LS-DOS 6.2` — loads LS-DOS boot sector(s) from `0x004000` into `0x4300` (Model 4 IPL address) with `MOD4_OPREG` configured and transfers control.
     - `[D] Set Default OS` / `[U] Update Partition via XMODEM` (optional, avoids re-jumpering for HS2 SPI flashing during development).

---

## 4. Proposed CP/M Geometry (`0x080000–0x0FFFFF`, 512 KiB)

### Recommended: Single `512 KiB` Drive `A:` (`2 KiB` Blocks, 8-Bit Block Pointers)

Using **32 physical 256-byte sectors per track (`8 KiB/track`, `SPT = 64` 128-byte logical records)** across 64 tracks:

| Parameter | Value | Notes |
| :--- | :--- | :--- |
| **Flash Base** | `0x080000` (Page `2048` / `0x0800`) | Exact upper-half start, Sector 8 boundary |
| **Physical Sector** | `256 B` (`2` CP/M records/page) | `PSH = 1`, `PHM = 1` (native CP/M 3 deblocking) |
| **`SPT`** | `64` (`128 B` records/track) | `32` Flash pages/track (`hstspt_shift = 5`) |
| **`OFF`** | `2` reserved tracks (`16 KiB`) | Fits CP/M 2.2 (~8 KiB) + header, or CP/M 3 `CPMLDR` |
| **Data Area** | `62` tracks = `496 KiB` | `1,984` pages (`0x084000–0x0FFFFF`) |
| **`BLS` / `BSH` / `BLM`** | `2048 B` / `4` / `15` | Balanced cluster efficiency & directory size |
| **`DSM`** | `247` (`248` total blocks) | **`DSM < 256` → 8-bit block pointers** (`ALV` = `31 B`) |
| **`EXM`** | `1` | Per DRI table for `BLS = 2048`, `DSM < 256` (`32 KiB`/extent) |
| **`DRM`** | `127` (`128` entries) or `255` (`256` entries) | `DRM=127`: 2 dir blocks (`AL0=0xC0, AL1=0x00`, `492 KiB` usable); `DRM=255`: 4 dir blocks (`AL0=0xF0, AL1=0x00`, `488 KiB` usable) |
| **`CKS`** | `0` | Fixed non-removable SPI Flash |

Macro definition matching `src80/bios/diskdef.inc`:

```gas
/* Anz1 A: SPI512K_2K (512 KiB, 256 B phys sectors, 2 KiB blocks, 128 dir entries, 16 KiB sys) */
DISKDEF_DPB  dpb_0, 64, 4, 15, 1, 247, 127, 0xC0, 0x00, 0, 2
DISKDEF_GEOM 2048, 5    /* Base Page = 0x0800, 32 pages/track (1 << 5) */
```

Shift-only page calculation (no multiply):

```text
page = 0x0800 + (sektrk << 5) + (seksec >> 1)
spi_addr_24bit = (page_hi, page_lo, 0x00)
```

### Alternative: Split `A:` + `B:` (`2 × 256 KiB`)

Two `256 KiB` drives (`0x080000–0x0BFFFF` and `0x0C0000–0x0FFFFF`) with `BLS = 1024`, `BSH = 3`, `BLM = 7`, `EXM = 0`, `DSM = 239` (`A:`, `OFF = 2`) and `DSM = 255` (`B:`, `OFF = 0`).

---

## 5. Proposed LS-DOS 6.2 Geometry (`0x004000–0x07FFFF`, 496 KiB)

> **Scope Note:** Aside from this shared Flash map planning, all LS-DOS 6.2 work (`ez80-elf-as` porting, DCT driver, and boot image tooling) is maintained in the sibling repository `../Anz1-LS-DOS/`. A handoff summary is recorded in `../Anz1-LS-DOS/STATE.md`.

LS-DOS 6.2 natively uses **256-byte sectors**, mapping **1:1** to M25PE80 pages with zero deblocking.

- **Option A — Single `496 KiB` Hard/Solid-State DCT Drive `:0` (Recommended):**
  - `31` cylinders × `64` sectors/cylinder (`16 KiB/cyl`), `8` granules/cylinder × `8` sectors/granule (`2 KiB` granules).
  - Uses all 8 bits of each GAT cylinder byte cleanly with zero wasted space.
  - Shift-only page address: `page = 64 + (cyl << 6) + sec`.
- **Option B — Two Floppy-Sized Drives (`:0` + `:1`):**
  - e.g., `2 × 240 KiB` (`480 KiB` total, leaving `32 KiB` for Stage-2) or `360 KiB` (`80 × 18` DS/DD) + `120 KiB` for easier `JV1`/`JV3` image import, at the cost of a small multiply (`cyl * 18`) in the DCT driver.

---

## 6. M25PE80 SPI Flash Driver & Portability Notes

- **`spi_read_page(page_12bit, ram_ptr)`:** Assert `PB4` low → send `0x03`, `page_hi`, `page_lo`, `0x00` → read 256 bytes → deassert `PB4`.
- **`spi_write_page(page_12bit, ram_ptr)`:** Pulse `WREN (0x06)` → assert `PB4` low → send `PW (0x0A)`, `page_hi`, `page_lo`, `0x00` + 256 bytes → deassert `PB4` → poll `RDSR (0x05)` until `WIP` (`bit 0`) clears (~11 ms typical).
- **Wear Reduction:** Skip `PW (0x0A)` when the new 256-byte page matches existing flash contents to preserve the 100k-cycle endurance.
- **2:1 Deblocking (CP/M 2.2):** Adapt `src80/bios/deblock.s` from 512 B (`>> 2`) to 256 B (`>> 1`), shrinking `hstbuf` to `256 B` and coalescing adjacent `128 B` writes into one `PW` cycle. CP/M 3 / ZPM3 uses `PSH = 1, PHM = 1` natively with no BIOS deblocking buffer.
- **`eZ80F92/F93` → `eZ80L92` Portability:**
  - Keep all runtime code and buffers strictly in external `CS0` SRAM (`0x000000–0x01FFFF`); do not rely on on-chip Flash or on-chip SRAM.
  - `SPI_BRG = 3` yields `3.28 MHz` at `19.6608 MHz` and `7.99 MHz` at `47.9232 MHz` — both well within the M25PE80's `25 MHz` `READ (0x03)` limit.

---

## 7. Open Decisions to Confirm

1. **Bootloader size:** `16 KiB` (`0x000000–0x003FFF`, `496 KiB` LS-DOS) or `32 KiB` (`0x000000–0x007FFF`, `480 KiB` LS-DOS)?
2. **CP/M partition:** Single `512 KiB` `A:` (`2 KiB` blocks, `128` or `256` dir entries) or split `A:` + `B:` (`2 × 256 KiB`, `1 KiB` blocks)?
3. **LS-DOS partition:** Option A (`31 × 64` single hard-disk DCT) or Option B (two floppy-compatible volumes `:0`/`:1`)?
4. **First implementation milestone:** Anz1 SPI Flash driver + CP/M 2.2 BIOS/image builder, or Stage-2 multi-OS boot selector first?
