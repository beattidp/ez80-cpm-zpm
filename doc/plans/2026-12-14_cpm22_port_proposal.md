# Proposal: Porting CP/M 2.2 (and CP/M 3 / ZPM3) to eZ80F91

**Date:** 2026-12-14  
**Target:** Zilog eZ80F91 (`ez80f91_zdots`, 50 MHz, 512 KB `CS1` SRAM, 256 KB internal Flash)  
**Toolchain:** PlatformIO + `ez80-elf-as` (GNU Binutils 2.46+) + Python 3 host tools  

---

## 1. Hardware & Memory Architecture (eZ80F91 Z80 Mode)

The `ez80f91_zdots` board provides **512 KB of external SRAM** on `CS1` (`0x800000..0x87FFFF`) at 50 MHz, UART0 (`PD0`/`PD1`, 115200 baud), and the 4-bit SD interface (`PB4=SCLK`, `PB0=CMD`, `PC7..PC4=DAT3..DAT0`).

- **Page Zero Protection:** CP/M 2.2 requires Page Zero (`0x0000..0x00FF` in the active Z80 bank) to be writable RAM (`JP WBOOT` at `0x0000`, `IOBYTE`/`TDRIVE` at `0x0003..0x0004`, `JP BDOS` at `0x0005`, default FCB at `0x005C`, default DMA at `0x0080`).
  - Keep CP/M's 64 KB Z80 bank at **`MBASE = 0x80`** (`0x800000..0x80FFFF`) and place the ADL=1 startup trampoline (`_start`) and clean CCP warm-boot (`WBOOT`) backup at **`0x810000+`** in the second 64 KB of `CS1` SRAM.
  - `_start` disables the WDT, initializes UART0, sets `MBASE = 0x80`, sets `SPS`, and jumps via `jp.sis` to BIOS `BOOT`.
- **60K CP/M 2.2 Memory Map (`MBASE = 0x80`):**
  - `0x0000–0x00FF`: CP/M Page Zero
  - `0x0100–0xD3FF`: TPA (~52.75 KB)
  - `0xD400–0xDBFF`: **CCP** (2 KB)
  - `0xDC00–0xE9FF`: **BDOS** (3.5 KB)
  - `0xEA00–0xFFFF`: **BIOS + Deblocking + 4-bit SD Driver + Buffers** (5.5 KB budget; can tighten to 61K/62K once measured)
- **Future CP/M 3 / ZPM3 Readiness:** `0x810000..0x87FFFF` provides 7 additional 64 KB banks on `CS1` for banked CP/M 3 / ZPM3.

---

## 2. Project & Repository Layout

PlatformIO's `[platformio] src_dir = src80` keeps `./src/` dedicated to Python host tools while PlatformIO builds eZ80 assembly from `./src80/`:

```text
ez80-cpm-zpm/
├── platformio.ini              # src_dir = src80, board = ez80f91_zdots, crt0 = false
├── ldscripts/
│   └── cpm22_ram.ld            # ADL trampoline @ 0x810000; CCP/BDOS/BIOS @ 0x80D400..0x80FFFF
├── src80/
│   ├── boot/
│   │   └── startup.s           # ADL=1 entry -> WDT off, UART0 init, MBASE=0x80, jp.sis BOOT
│   ├── cpm22/
│   │   └── cpm22.s             # CCP + BDOS ported from doc/reference/cpm2-asm/CPM22.Z80
│   ├── bios/
│   │   ├── bios.s              # 17-entry BIOS jump table, UART0 console, WBOOT/BOOT
│   │   ├── deblock.s           # DRI 512B <-> 128B sector deblocking
│   │   ├── diskdef.inc         # GAS .macro DPB/DPH builders (analogous to DISKDEF.LIB)
│   │   └── diskdef.s           # Instantiated DPH / DPB tables and RAM allocation vectors
│   └── drivers/
│       └── sdio/               # 4-bit SD driver imported from ../ez80f91-sdio-mmc
├── src/                        # OO Python host utilities (disk image builder, .Z80->GAS converter)
└── tests/                      # pytest unit tests for disk geometry, deblocking math, image builder
```

---

## 3. SD Card Driver Integration

The 4-bit SD driver (`sd4bit_lowlevel.s` from sibling repo `../ez80f91-sdio-mmc`) is already Z80-mode (`ADL=0`), uses `BC:DE` 32-bit LBA + `HL` 512-byte buffer, handles SDHC/SDSC automatically, and uses 583 bytes of BSS.

1. Split `_start` / `do_scope_test` out of `sd4bit_lowlevel.s` in `../ez80f91-sdio-mmc` into a standalone test file so `sd4bit_lowlevel.s` is a clean reusable library.
2. Import into `src80/drivers/sdio/` via `git subtree add`.
3. Alias `HSTBUF` to the driver's 512-byte `sector_buf` (or pass `HSTBUF` in `HL`) to save 512 bytes of Z80 RAM.

---

## 4. Macro-Based Multi-DPB Geometry & Deblocking

### 4.1 `SPT = 32` Tradeoffs & `BLS = 1024` Constraints
- **`SPT = 32` (128-byte records per track):**
  - **Pro:** `32` CP/M 128-byte records = `8` physical 512-byte SD sectors = `4 KB` per track. Fits cleanly with `BLS = 4096` (1 track = 1 block), keeps `OFF = 2` (2 tracks = 8 KB = 16 SD sectors) for reserved system tracks, and uses pure bit-shifts (`track << 3` + `(sector >> 2)`).
  - **Con:** More tracks for the same capacity (`2048` tracks for 8 MB vs. `1024` at `SPT=64`). Still well within CP/M 2.2's 16-bit track number (`0..65535`). Note that CP/M 2.2 `SPT` is always measured in **128-byte logical records**; the 512-byte physical sector size is handled transparently by `deblock.s`.
- **`BLS = 1024` (1 KB allocation block) Constraints:**
  - **Directory entry cap:** `AL0`/`AL1` is a 16-bit bitmask reserving directory blocks (`16 × 1024 = 16 KB` max directory space). At 32 bytes/entry, `16384 / 32 = 512` max directory entries (`DRM = 511`), which is the same architectural limit as larger block sizes, though dedicating 16 KB of a small disk to directory entries is rarely practical.
  - **Drive capacity cap (256 KB):** Under CP/M 2.2, if `DSM > 255`, directory entries switch from 16 × 8-bit block pointers to 8 × 16-bit block pointers. With `BLS = 1024`, 8 blocks = 8 KB per extent, which is smaller than CP/M's 16 KB logical extent (`EXM = 0`). Therefore `BLS = 1024` is effectively capped at `DSM <= 255` (**256 KB max**).

### 4.2 Macro-Defined Example DPBs (`A:`–`D:`)
Using GAS `.macro` definitions in `src80/bios/diskdef.inc` (analogous to DRI's `DISKDEF.LIB`), we will instantiate four distinct DPBs across `A:`–`D:` for testing and user reference:

| Drive | Macro Preset | Capacity | `SPT` | `BLS` | `DSM` | `DRM` | `OFF` | `EXM` | `ALV` RAM |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `A:` | `HD8M_4K` | 8 MB | 32 | 4096 | 2045 | 511 | 2 (8 KB) | 1 | 256 B |
| `B:` | `HD4M_2K` | 4 MB | 32 | 2048 | 2047 | 255 | 0 | 0 | 256 B |
| `C:` | `FD256K_1K` | 256 KB | 32 | 1024 | 255 | 63 | 0 | 0 | 32 B |
| `D:` | `HD8M_8K` | 8 MB | 64 | 8192 | 1023 | 511 | 0 | 3 | 128 B |

- **SD Card Layout:** Start `A:` at MBR-safe **LBA `2048`** (1 MiB), with each drive occupying contiguous 512-byte SD sectors computed from its base LBA + `(track * (SPT >> 2)) + (sector >> 2)`.
- **Deblocking (`deblock.s`):** Port DRI's `DEBLOCK.ASM` (`SECSHF = 2`, `SECMSK = 3`), honoring `WRALL` (`0`), `WRDIR` (`1`, immediate write-through), and `WRUAL` (`2`, skip pre-read on unallocated block), flushing on sector/drive change and `WBOOT`.

---

## 5. Phased Implementation Roadmap

1. **Phase 0 — Scaffolding & Driver Import:** Split `sd4bit_lowlevel.s` in `../ez80f91-sdio-mmc`, `git subtree add` into `src80/drivers/sdio/`, create `platformio.ini` and `ldscripts/cpm22_ram.ld`.
2. **Phase 1 — Hardware Bring-Up:** Implement `startup.s` (ADL=1 → Z80 mode) and UART0 polling console (`CONST`, `CONIN`, `CONOUT`). Boot via SmartCable, verify 115200-baud banner, `sd_init_card`, and sector 0 read/hex dump.
3. **Phase 2 — CP/M 2.2 CCP + BDOS Port:** Translate `doc/reference/cpm2-asm/CPM22.Z80` to `ez80-elf-as` GAS syntax (`src80/cpm22/cpm22.s`) using a repeatable Python converter in `./src/`.
4. **Phase 3 — BIOS, Multi-DPB Macros & Python Image Builder:** Implement `diskdef.inc`/`diskdef.s`, `deblock.s`, full 17-entry `bios.s`, and an OO Python disk image builder (`./src/`) + `pytest` suite (`./tests/`) populating `A:` with `doc/reference/cpm2-binary/xerox-1800/*.COM`.
5. **Phase 4 — End-to-End Hardware Verification:** Verify `A>` prompt, `DIR`, `STAT`, `DUMP`, `PIP`, `ED`, `ASM` + `LOAD` of `DUMP.ASM`, `DDT`, `WBOOT` from upper SRAM backup, and cross-drive operations across `A:`–`D:`.
6. **Phase 5 — On-Chip eZ80 Flash Bootstrap:** Add `[env:ez80f91_flash_boot]` targeting internal Flash (`0x000000`) to initialize `CS1` SRAM and UART0 console, check SD card presence and boot-image signature, print clear console error messages (with retry) if the SD card or bootloader is missing, and load CP/M from SD into SRAM.
7. **Phase 6 — CP/M 3 / ZPM3 Expansion:** Reuse the 4-bit SD driver (direct 512-byte I/O in CP/M 3 BDOS) and `CS1` banks `0x81..0x87` for banked memory.
