# `ez80-cpm-zpm` User Guide (Preliminary)

## 1. Hardware & Wiring (`ez80f91_zdots`, 50 MHz)

| Signal | eZ80F91 Pin | Notes |
| :--- | :--- | :--- |
| `SCLK` | `PB4` | 33–100 Ω series damping resistor recommended |
| `CMD` | `PB0` | 10 kΩ pull-up to 3.3 V |
| `DAT3..DAT0` | `PC7..PC4` | 10 kΩ pull-ups to 3.3 V |
| `TXD0` / `RXD0` | `PD0` / `PD1` | UART0 console, **115200 baud, 8N1**, no flow control |
| `VDD` / `GND` | 3.3 V / GND | **0.1 µF decoupling capacitor** directly at SD socket |

---

## 2. Memory Map (`MBASE = 0x80` for CP/M 2.2)

- **`0x800000–0x8000FF`:** CP/M Page Zero (`JP WBOOT`, `IOBYTE`, `TDRIVE`, `JP BDOS`, `TFCB`, `TBUFF`)
- **`0x800100–0x80D3FF`:** TPA (~52.75 KB)
- **`0x80D400–0x80DBFF`:** CCP (2 KB)
- **`0x80DC00–0x80E9FF`:** BDOS (3.5 KB)
- **`0x80EA00–0x80FFFF`:** BIOS + 512 B↔128 B Deblocking + 4-bit SD Driver + Buffers
- **`0x810000–0x81FFFF`:** ADL=1 startup trampoline & clean CCP+BDOS warm-boot (`WBOOT`) backup
- **`0x820000–0x82FFFF`:** On-chip Flash bootstrapper runtime RAM (isolated from CP/M banks)

---

## 3. Building & Uploading

- **RAM-loaded CP/M 2.2 (via SmartCable):**
  ```bash
  pio run -e ez80f91_cpm22_ram -t upload
  ```
- **Standalone On-Chip Flash Bootstrap (boots from SD on power-up/reset):**
  ```bash
  pio run -e ez80f91_flash_boot -t upload
  ```

---

## 4. SD Card Image Management (`src/cpm_disk.py`)

- **Create a full SD image** (MBR at LBA 0, `"EZ80CPM2"` boot image at LBA 1..N, formatted `A:`–`D:`):
  ```bash
  python src/cpm_disk.py -o disk/cpm22_sd.img --boot-elf .pio/build/ez80f91_cpm22_ram/program.elf
  ```
- **Write to SD card on Linux:**
  ```bash
  sudo umount /dev/sdX* 2>/dev/null || true
  sudo dd if=disk/cpm22_sd.img of=/dev/sdX bs=4M status=progress conv=fsync && sync
  ```
- **Inject or list files in an existing image:**
  ```bash
  python src/cpm_disk.py -o disk/cpm22_sd.img --put A MYPROG.COM
  python src/cpm_disk.py -o disk/cpm22_sd.img --ls A
  ```

---

## 5. Serial File Transfer (Host `cpm_xfer.py` & Target `XMODEM.COM`)

`src/cpm_xfer.py` (Python 3 stdlib only, no `pyserial` required) and `src80/cpm_tools/xmodem.asm` (`XMODEM.COM`) provide 8-bit clean XMODEM Checksum (128-byte) file transfer over UART0 (`/dev/ttyUSB0`, 115200 8N1).

- **Prerequisites:** Close any interactive serial monitor (`pio device monitor`, `minicom`, `picocom`) before running `cpm_xfer.py` so `/dev/ttyUSB0` is free.
- **Bootstrap `XMODEM.COM` on a fresh CP/M disk:**
  ```bash
  python src/cpm_xfer.py type-file src80/cpm_tools/xmodem.asm XMODEM.ASM
  python src/cpm_xfer.py cmd "ASM XMODEM"
  python src/cpm_xfer.py cmd "LOAD XMODEM"
  ```
- **Host-side automated commands** (`-p /dev/ttyUSB0 -b 115200` by default):
  ```bash
  python src/cpm_xfer.py cmd "DIR C:"
  python src/cpm_xfer.py send local_prog.com --remote C:PROG.COM
  python src/cpm_xfer.py recv local_copy.com --remote C:PROG.COM
  ```
- **Target-side standalone commands** (for use with `minicom`, `picocom`, or `lrzsz` `sx`/`rx`):
  ```text
  A>XMODEM R C:PROG.COM
  A>XMODEM S C:PROG.COM
  ```

---

## 6. Multi-DPB Drive Layout (`A:`–`D:`)

Drives are defined with `DISKDEF_DPH`, `DISKDEF_DPB`, and `DISKDEF_GEOM` macros in `src80/bios/diskdef.inc` and `src80/bios/diskdef.s`:

| Drive | Preset | Capacity | `SPT` | `BLS` | `DRM` | `OFF` | Base LBA |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `A:` | `HD8M_4K` | 8 MB | 32 | 4096 | 511 | 2 | 2048 |
| `B:` | `HD4M_2K` | 4 MB | 32 | 2048 | 255 | 0 | 18432 |
| `C:` | `FD256K_1K` | 256 KB | 32 | 1024 | 63 | 0 | 26624 |
| `D:` | `HD8M_8K` | 8 MB | 64 | 8192 | 511 | 0 | 27136 |

---

## 7. Troubleshooting

- **`SD init failed (0x03)`:** Check 3.3 V `VDD`, `GND`, and `CMD`/`SCLK` wiring.
- **Nibble slips / `No file` on dense directories:** Ensure a 0.1 µF decoupling capacitor is installed across `VDD`/`GND` at the SD socket and a 33–100 Ω series resistor is on `SCLK` (`PB4`).
- **`ERROR: No valid CP/M boot image on SD card`:** Rebuild `disk/cpm22_sd.img` with `--boot-elf` and re-write the SD card.
