# Proposal: Anz1 1 MiB M25PE80 SPI Flash Geometry & Dual-OS Boot Architecture

**Date:** 2026-12-21  
**Status:** Locked in (Milestone 1 in progress)  
**Target:** Anz1 rev1.0 (`XC9572XL-5-VQ44` CPLD + `M25PE80` 1 MiB SPI Flash + 128 KiB `CS0` SRAM)  
**CPUs:** `eZ80F92/F93` @ `19.6608 MHz` (bring-up) / `eZ80L92` @ `47.9232 MHz` (Flash-less production target)  
**Console / Debug:** `/dev/ttyUSB3` (`38400 8N1`), ZDI SmartCable connected  
**Related Repos:** `../xilinx-XC9572XL/`, `../eZ80-PlatformIO/platform-zilog_ez80/bsp/anz1_rev1/`, `../Anz1-LS-DOS/`

---

## 1. Overview

The on-board **M25PE80** serial SPI Flash provides `1,048,576 bytes` (`4,096 × 256 B` pages). Its **Page Write (`0x0A`)** command auto-erases and programs a single **256-byte page** directly, eliminating the need for a 4 KiB read-modify-write buffer.

**Locked-in decisions (2026-12-21):**
- **Bootloader size:** `32 KiB` (`0x000000–0x007FFF`), Boot Config Page at `0x007F00`.
- **LS-DOS 6.2:** `480 KiB` (`0x008000–0x07FFFF`), owned by `../Anz1-LS-DOS/`.
- **CP/M 2.2:** Upper `512 KiB` (`0x080000–0x0FFFFF`) split into **2 × 256 KiB drives (`A:`, `B:`)**.
- **Order:** Milestone 1 = M25PE80 SPI Flash driver + CP/M 2.2 BIOS + image builder; Milestone 2 = Stage-2 multi-OS boot selector.

---

## 2. Locked-In 1 MiB M25PE80 Flash Map (`4,096 × 256 B` Pages)

| Region | Byte Range | Page Range (`256 B`) | Size | Alignment | Purpose |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Stage-1 Boot** | `0x000000–0x0000FF` | `0` (`0x000`) | `256 B` | Page 0 | Existing `bootsector.s` loaded by CPLD `boot0.s` to `0xE000` |
| **Stage-2 Loader** | `0x000100–0x007EFF` | `1..126` (`0x001..0x07E`) | `31.5 KiB` | Subsector `0..7` | Multi-OS boot menu, timeout countdown, optional serial flasher/monitor |
| **Boot Config** | `0x007F00–0x007FFF` | `127` (`0x07F`) | `256 B` | Single page | Default OS, timeout, UART baud/clock select, partition table + CRC16 |
| **LS-DOS 6.2** | `0x008000–0x07FFFF` | `128..2047` (`0x080..0x7FF`) | `480 KiB` | `16 KiB` aligned | LS-DOS 6.2 system + files (`30 × 16 KiB` cylinders) |
| **CP/M `A:` System** | `0x080000–0x083FFF` | `2048..2111` (`0x800..0x83F`) | `16 KiB` | `64 KiB` Sector 8 | `OFF = 4`: CP/M 2.2 `"EZ80CPM2"` image (or CP/M 3 `CPMLDR`) |
| **CP/M `A:` Data** | `0x084000–0x0BFFFF` | `2112..3071` (`0x840..0xBFF`) | `240 KiB` | `16 KiB` aligned | `A:` directory + data (`240 × 1 KiB` blocks, `236 KiB` usable) |
| **CP/M `B:` Data** | `0x0C0000–0x0FFFFF` | `3072..4095` (`0xC00..0xFFF`) | `256 KiB` | `64 KiB` Sector 12 | `B:` directory + data (`256 × 1 KiB` blocks, `252 KiB` usable) |

---

## 3. Boot Chain & Multi-OS Selector (Milestone 2)

No changes are required to `boot0.s` or the `XC9572XL` CPLD bitstream:

1. **`boot0.s` (CPLD 128 B ROM):** Detects M25PE80 via `RDID (0x9F)`, reads Page `0` to `0xE000`, leaves `PB4` (`/CS`) low at offset `0x000100`, jumps to `0xE000`.
2. **`bootsector.s` (Page `0`):** Configures `CS0` (`0x000000–0x01FFFF`), disables CPLD Boot ROM (`MOD4_OPREG 0x04 <- 0x02`), streams Stage-2 (Pages `1..N`) into SRAM, deasserts `/CS`, and transfers control to Stage-2.
3. **Stage-2 Boot Manager:**
   - Reads the single-page **Boot Config (`0x007F00`)** — updating the default OS or timeout only rewrites one 256 B page via `PW (0x0A)`.
   - Presents a UART0 menu (`38400 8N1`) with a configurable countdown:
     - `[1] CP/M 2.2` — loads `"EZ80CPM2"` image from `0x080000` and jumps to entry (`0x010000`).
     - `[2] LS-DOS 6.2` — loads LS-DOS IPL boot sector(s) from `0x008000` (Page `128`) into `0x4300` with `MOD4_OPREG = 0x02` and transfers control.

---

## 4. Locked-In CP/M 2.2 Geometry (`0x080000–0x0FFFFF`, `2 × 256 KiB`)

Both drives use **16 physical 256-byte sectors per track (`4 KiB/track`, `SPT = 32` 128-byte logical records)** and **1 KiB allocation blocks (`BSH = 3, BLM = 7, EXM = 0`)** with 8-bit block pointers (`DSM < 256`):

| Parameter | Drive `A:` (`SPI256K_A`) | Drive `B:` (`SPI256K_B`) |
| :--- | :--- | :--- |
| **Flash Range** | `0x080000–0x0BFFFF` (`256 KiB`) | `0x0C0000–0x0FFFFF` (`256 KiB`) |
| **Base Page (`256 B`)** | `2048` (`0x0800`) | `3072` (`0x0C00`) |
| **Physical Sector** | `256 B` (`2` records/page) | `256 B` (`2` records/page) |
| **`SPT`** | `32` (`16` pages/trk, `shift = 4`) | `32` (`16` pages/trk, `shift = 4`) |
| **`OFF`** | `4` (`16 KiB` system area) | `0` (data only) |
| **`BLS` / `BSH` / `BLM`** | `1024 B` / `3` / `7` | `1024 B` / `3` / `7` |
| **`EXM`** | `0` (`16 KiB`/extent) | `0` (`16 KiB`/extent) |
| **`DSM`** | `239` (`240` blocks = `240 KiB`) | `255` (`256` blocks = `256 KiB`) |
| **`DRM`** | `127` (`128` entries, `4` blocks) | `127` (`128` entries, `4` blocks) |
| **`AL0` / `AL1`** | `0xF0` / `0x00` | `0xF0` / `0x00` |
| **`CKS`** | `0` (fixed media) | `0` (fixed media) |
| **`ALV` Size** | `30 B` | `32 B` |
| **Usable Data** | `236 KiB` | `252 KiB` |

Macro definitions matching `src80/bios/diskdef.inc`:

```gas
/* Anz1 A: SPI256K_A (256 KiB, 1 KiB blocks, 128 dir entries, 16 KiB system) */
DISKDEF_DPB  dpb_0, 32, 3, 7, 0, 239, 127, 0xF0, 0x00, 0, 4
/* Anz1 B: SPI256K_B (256 KiB, 1 KiB blocks, 128 dir entries, data only) */
DISKDEF_DPB  dpb_1, 32, 3, 7, 0, 255, 127, 0xF0, 0x00, 0, 0

DISKDEF_GEOM 2048, 4    /* A: Base Page = 0x0800, 16 pages/track (1 << 4) */
DISKDEF_GEOM 3072, 4    /* B: Base Page = 0x0C00, 16 pages/track (1 << 4) */
```

Shift-only page calculation (no multiply):

```text
page = base_page + (sektrk << 4) + (seksec >> 1)
spi_addr_24bit = (page_hi, page_lo, 0x00)
```

---

## 5. LS-DOS 6.2 Partition (`0x008000–0x07FFFF`, `480 KiB`)

> **Scope Note:** Aside from this shared Flash map planning, all LS-DOS 6.2 work (`ez80-elf-as` porting, DCT driver, and boot image tooling) is maintained in the sibling repository `../Anz1-LS-DOS/`. A handoff summary is recorded in `../Anz1-LS-DOS/STATE.md`.

LS-DOS 6.2 natively uses **256-byte sectors**, mapping **1:1** to M25PE80 pages (`128..2047`). Option A yields `30` cylinders × `64` sectors/cylinder (`16 KiB/cyl`, `8` granules/cyl × `8` sectors/granule), with shift-only page formula `page = 128 + (cyl << 6) + sec`.

---

## 6. M25PE80 SPI Flash Driver & Portability Notes

- **`m25pe80_init`:** Configures Port B (`PB7=MOSI, PB6=MISO, PB3=SCK, PB4=/CS`), runs `RDID (0x9F)`, verifies `0x20, 0x80, 0x14`.
- **`m25pe80_read_page(DE=page, HL=dst)`:** Bounds-checks `D < 0x10`, sends `READ (0x03), D, E, 0x00`, reads `256 B`, deasserts `PB4`.
- **`m25pe80_write_page(DE=page, HL=src)`:** Bounds-checks `D < 0x10`, performs zero-buffer read-before-write compare to skip unchanged pages (preserving 100k-cycle endurance), then pulses `WREN (0x06)`, sends `PW (0x0A), D, E, 0x00` + `256 B`, and polls `RDSR (0x05)` until `WIP` (`bit 0`) clears.
- **2:1 Deblocking (CP/M 2.2):** `src80/bios/deblock_256.s` bridges 256 B pages to 128 B CP/M records (`hstbuf = 256 B`).
- **`eZ80F92/F93` → `eZ80L92` Portability:** All runtime code and buffers reside strictly in external `CS0` SRAM (`0x000000–0x01FFFF`). `SPI_BRG = 3` yields `3.28 MHz` at `19.6608 MHz` and `7.99 MHz` at `47.9232 MHz` (both within M25PE80's `25 MHz` `READ` limit).
