# `ez80-cpm-zpm`

**CP/M 2.2 (with CP/M 3 / ZPM3 roadmap) for the Zilog eZ80F91**, built with GNU `ez80-elf-as` under PlatformIO and a bit-banged 4-bit SD/SDHC card driver.

## Features
- **60K CP/M 2.2 in Z80 Mode (`MBASE = 0x80`):** CCP (`0xD400`), BDOS (`0xDC00`), and 17-entry BIOS (`0xEA00`) running in a single 64 KB Z80 bank with ~52.75 KB TPA.
- **4-Bit SD/SDHC Storage (`PB4=SCLK`, `PB0=CMD`, `PC7..PC4=DAT3..DAT0`):** ~500 KB/s 4-bit SD read burst with 512 B ↔ 128 B sector deblocking (`src80/bios/deblock.s`).
- **Macro-Based Multi-DPB Geometry (`A:`–`D:`):** Four distinct drive geometries defined via GAS `.macro` builders in `src80/bios/diskdef.inc` and `src80/bios/diskdef.s` (8 MB/4K, 4 MB/2K, 256 KB/1K, 8 MB/8K).
- **On-Chip Flash Bootstrap (`[env:ez80f91_flash_boot]`):** Standalone bootloader in internal eZ80F91 Flash (`0x000000`) with console diagnostics for missing SD cards or missing boot images.
- **Python Host Tools (`src/cpm_disk.py`):** Build MBR-partitioned SD images, pack CP/M boot images (`"EZ80CPM2"`), and inject/list files (`--put`, `--ls`).

## Repository Layout
```text
├── platformio.ini          # RAM CP/M 2.2 & Flash Bootstrap environments
├── ldscripts/              # Linker scripts (cpm22_ram.ld, flash_boot.ld)
├── src80/
│   ├── boot/               # ADL=1 RAM startup & WBOOT CCP restore
│   ├── flash_boot/         # On-chip Flash standalone bootloader
│   ├── cpm22/              # CP/M 2.2 CCP + BDOS (GAS syntax)
│   ├── bios/               # 17-entry BIOS, deblocking, UART0, multi-DPB macros
│   └── drivers/sdio/       # 4-bit SD/SDHC low-level driver
├── src/                    # Python host utilities (cpm_disk.py, cpm22_converter.py)
├── tests/                  # pytest suite
└── doc/                    # User guide, plans, and worklogs
```

## Quick Start
```bash
# 1. Build 60K CP/M 2.2 (RAM) and Flash Bootstrap
pio run -e ez80f91_cpm22_ram
pio run -e ez80f91_flash_boot

# 2. Build an SD card image with boot header + CP/M utilities
python src/cpm_disk.py -o disk/cpm22_sd.img --boot-elf .pio/build/ez80f91_cpm22_ram/program.elf

# 3. Write image to SD card (replace /dev/sdX with your SD device)
sudo dd if=disk/cpm22_sd.img of=/dev/sdX bs=4M status=progress conv=fsync && sync

# 4. Flash standalone bootloader (or upload RAM build directly)
pio run -e ez80f91_flash_boot -t upload

# 5. Open serial console (115200 8N1)
pio device monitor -b 115200
```

See [doc/user-guide.md](doc/user-guide.md) for hardware wiring, memory map, DPB customization, and troubleshooting.

---

### Credit where Credit is Due:
The code for this application was developed with [Google Antigravity](https://antigravity.google/).  _Thank you!_
