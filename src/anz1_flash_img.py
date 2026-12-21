"""Object-oriented M25PE80 SPI Flash image builder for Anz1 rev1.0 CP/M 2.2.

Locked-in 1 MiB M25PE80 Flash layout (4,096 x 256-byte pages):
  0x000000 - 0x0000FF (Page    0):        Stage-1 boot sector
  0x000100 - 0x007EFF (Pages   1..126):   Stage-2 multi-OS boot selector (31.5 KiB)
  0x007F00 - 0x007FFF (Page  127):        Boot config page (256 B, "AZ1B")
  0x008000 - 0x07FFFF (Pages 128..2047):  LS-DOS 6.2 partition (480 KiB)
  0x080000 - 0x0BFFFF (Pages 2048..3071): CP/M A: (SPI256K_A, 16 KiB sys + 240 KiB data)
  0x0C0000 - 0x0FFFFF (Pages 3072..4095): CP/M B: (SPI256K_B, 256 KiB data)

Reuses DriveSpec, CpmFilesystem, and BOOT_MAGIC from cpm_disk.py.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from pathlib import Path
import struct
import subprocess
import tempfile
from typing import Iterable, List, Optional, Tuple
import zlib

from cpm_disk import BOOT_MAGIC, CpmFilesystem, DriveSpec

PAGE_SIZE = 256
FLASH_SIZE = 1_048_576          # 1 MiB M25PE80 (4,096 x 256 B pages)
STAGE2_BASE = 0x000100          # Page 1
STAGE2_MAX_BYTES = 0x007E00     # 31.5 KiB (Pages 1..126)
BOOT_CFG_BASE = 0x007F00        # Page 127 (256 B)
BOOT_CFG_MAGIC = b"AZ1B"
BOOT_CFG_VERSION = 1
LSDOS_BASE_PAGE = 128           # 0x008000
CPM_BASE_PAGE = 2048            # 0x080000
CPM_PARTITION_BASE = 0x080000   # Upper 512 KiB (Sector 8, Page 2048)
CPM_PARTITION_SIZE = 524_288    # 512 KiB (2 x 256 KiB drives)
CPM_SYS_MAX_BYTES = 16_384      # OFF=4 tracks x 32 recs x 128 B = 16 KiB

STUB_LOAD_ADDR = 0x010000
CPM_LOAD_ADDR = 0x00D400
ENTRY_ADDR = 0x010000

# DriveSpec.lba_base holds the 256-byte M25PE80 base page index for Anz1.
ANZ1_DRIVES: Tuple[DriveSpec, ...] = (
    DriveSpec("A", "SPI256K_A", 2048, 32, 3, 7, 0, 239, 127, 0xF0, 0x00, 0, 4),
    DriveSpec("B", "SPI256K_B", 3072, 32, 3, 7, 0, 255, 127, 0xF0, 0x00, 0, 0),
)


@dataclass(frozen=True)
class BootConfig:
    """256-byte Stage-2 Boot Config Page stored at M25PE80 Page 127 (0x007F00)."""

    default_os: int = 1                 # 1 = CP/M 2.2, 2 = LS-DOS 6.2
    timeout_sec: int = 3                # Countdown seconds (0 = wait forever)
    uart_brg_l: int = 32                # 32 = 38400 @ 19.6608 MHz
    cpm_base_page: int = CPM_BASE_PAGE  # 2048 (0x080000)
    lsdos_base_page: int = LSDOS_BASE_PAGE  # 128 (0x008000)
    lsdos_ipl_pages: int = 1
    flags: int = 0

    def pack(self) -> bytes:
        """Serialize to a 256-byte page with 16-bit additive checksum at +0x0E."""
        page = bytearray(PAGE_SIZE)
        page[0:4] = BOOT_CFG_MAGIC
        struct.pack_into(
            "<BBBBHHBB",
            page,
            4,
            BOOT_CFG_VERSION,
            self.default_os & 0xFF,
            self.timeout_sec & 0xFF,
            self.uart_brg_l & 0xFF,
            self.cpm_base_page & 0xFFFF,
            self.lsdos_base_page & 0xFFFF,
            self.lsdos_ipl_pages & 0xFF,
            self.flags & 0xFF,
        )
        checksum = sum(page[0:14]) & 0xFFFF
        struct.pack_into("<H", page, 14, checksum)
        return bytes(page)


class Anz1BootPacker:
    """Packs Anz1 CP/M 2.2 and Stage-2 ELFs for M25PE80 SPI Flash."""

    @staticmethod
    def _extract_sections(elf_path: Path, sections: Tuple[str, ...]) -> bytes:
        with tempfile.TemporaryDirectory() as tmpdir:
            out_bin = Path(tmpdir) / "sec.bin"
            cmd = ["ez80-elf-objcopy", "-O", "binary"]
            for sec in sections:
                cmd.extend(["-j", sec])
            cmd.extend([str(elf_path), str(out_bin)])
            subprocess.run(cmd, check=True)
            return out_bin.read_bytes()

    @staticmethod
    def extract_binary(elf_path: Path) -> bytes:
        """Extract all loadable sections from an ELF as a flat binary."""
        with tempfile.TemporaryDirectory() as tmpdir:
            out_bin = Path(tmpdir) / "full.bin"
            subprocess.run(
                ["ez80-elf-objcopy", "-O", "binary", str(elf_path), str(out_bin)],
                check=True,
            )
            return out_bin.read_bytes()

    @staticmethod
    def _pad_pages(data: bytes) -> Tuple[bytes, int]:
        rem = len(data) % PAGE_SIZE
        padded = data if rem == 0 else data + b"\x00" * (PAGE_SIZE - rem)
        return padded, len(padded) // PAGE_SIZE

    def pack_elf(self, elf_path: Path) -> bytes:
        """Return 256-byte EZ80CPM2 header + stub + CP/M payload padded to pages."""
        stub_raw = self._extract_sections(elf_path, (".text.startup",))
        cpm_raw = self._extract_sections(elf_path, (".text.cpm22", ".text.z80", ".rodata"))

        stub_padded, stub_pages = self._pad_pages(stub_raw)
        cpm_padded, cpm_pages = self._pad_pages(cpm_raw)
        crc32 = zlib.crc32(cpm_raw) & 0xFFFFFFFF

        header = bytearray(PAGE_SIZE)
        header[0:8] = BOOT_MAGIC
        header[8] = stub_pages
        header[9] = 0
        struct.pack_into(
            "<HI3I",
            header,
            10,
            cpm_pages,
            crc32,
            STUB_LOAD_ADDR,
            CPM_LOAD_ADDR,
            ENTRY_ADDR,
        )

        blob = bytes(header) + stub_padded + cpm_padded
        if len(blob) > CPM_SYS_MAX_BYTES:
            raise ValueError(
                f"Packed boot image ({len(blob)} B) exceeds {CPM_SYS_MAX_BYTES} B system area"
            )
        return blob

    def pack_stage2(self, elf_path: Path) -> Tuple[bytes, int]:
        """Extract Stage-2 flat binary, pad to 256 B pages, return (blob, page_count)."""
        raw = self.extract_binary(elf_path)
        padded, pages = self._pad_pages(raw)
        if len(padded) > STAGE2_MAX_BYTES:
            raise ValueError(
                f"Stage-2 image ({len(padded)} B) exceeds {STAGE2_MAX_BYTES} B slot"
            )
        return padded, pages

    @staticmethod
    def patch_stage1(stage1_bin: bytes, stage2_pages: int, load_addr: int = STAGE2_BASE) -> bytes:
        """Patch Stage-1 bootsector header: sector_count (+0x03) and load_addr (+0x05)."""
        if len(stage1_bin) != PAGE_SIZE:
            raise ValueError(f"Expected {PAGE_SIZE}-byte Stage-1 boot sector, got {len(stage1_bin)}")
        patched = bytearray(stage1_bin)
        struct.pack_into("<HH", patched, 3, stage2_pages & 0xFFFF, load_addr & 0xFFFF)
        return bytes(patched)


class Anz1FlashImageBuilder:
    """Builds 512 KiB CP/M-only or 1 MiB full M25PE80 Flash images for Anz1."""

    def __init__(self, drives: Tuple[DriveSpec, ...] = ANZ1_DRIVES) -> None:
        self.drives = drives

    @staticmethod
    def _drive_byte_range(spec: DriveSpec, cpm_only: bool) -> Tuple[int, int]:
        base = spec.lba_base * PAGE_SIZE
        if cpm_only:
            base -= CPM_PARTITION_BASE
        size = spec.data_offset_bytes + (spec.dsm + 1) * spec.bls
        return base, base + size

    def build(
        self,
        output_path: Path,
        a_drive_files: Iterable[Path] = (),
        boot_elf: Optional[Path] = None,
        cpm_only: bool = False,
        stage1_bin: Optional[Path] = None,
        stage2_elf: Optional[Path] = None,
        boot_config: Optional[BootConfig] = None,
    ) -> Path:
        """Write formatted A:/B: slices plus optional Stage-1/Stage-2/Config/CP/M."""
        img_size = CPM_PARTITION_SIZE if cpm_only else FLASH_SIZE
        image = bytearray([0xFF] * img_size)

        for spec in self.drives:
            fs = CpmFilesystem(spec)
            fs.format()
            if spec.letter == "A":
                for fpath in a_drive_files:
                    fs.write_file(fpath.name, fpath.read_bytes())
            else:
                msg = (
                    f"Anz1 CP/M 2.2 Drive {spec.letter}: ({spec.name})\r\n"
                    f"BLS={spec.bls}, SPT={spec.spt}, DSM={spec.dsm}, DRM={spec.drm}\r\n\x1A"
                ).encode("ascii")
                fs.write_file("README.TXT", msg)

            start, end = self._drive_byte_range(spec, cpm_only=cpm_only)
            image[start:end] = fs.data

        packer = Anz1BootPacker()

        # Overlay packed EZ80CPM2 boot image into A:'s reserved system area (OFF=4).
        if boot_elf is not None and boot_elf.exists():
            boot_blob = packer.pack_elf(boot_elf)
            sys_start = 0 if cpm_only else CPM_PARTITION_BASE
            image[sys_start : sys_start + len(boot_blob)] = boot_blob

        if not cpm_only:
            stage2_pages = 0
            if stage2_elf is not None and stage2_elf.exists():
                stage2_blob, stage2_pages = packer.pack_stage2(stage2_elf)
                image[STAGE2_BASE : STAGE2_BASE + len(stage2_blob)] = stage2_blob

            if stage1_bin is not None and stage1_bin.exists():
                s1_raw = stage1_bin.read_bytes()
                if stage2_pages > 0:
                    s1_raw = packer.patch_stage1(s1_raw, stage2_pages, load_addr=STAGE2_BASE)
                image[0:PAGE_SIZE] = s1_raw

            if boot_config is not None:
                image[BOOT_CFG_BASE : BOOT_CFG_BASE + PAGE_SIZE] = boot_config.pack()

        output_path.parent.mkdir(parents=True, exist_ok=True)
        output_path.write_bytes(image)
        return output_path

    def _detect_cpm_only(self, raw: bytearray) -> bool:
        if len(raw) == CPM_PARTITION_SIZE:
            return True
        if len(raw) == FLASH_SIZE:
            return False
        raise ValueError(
            f"Unexpected image size {len(raw)} B (expected {CPM_PARTITION_SIZE} or {FLASH_SIZE})"
        )

    def put_file(self, image_path: Path, drive_letter: str, host_file: Path) -> None:
        """Inject a host file into an existing Anz1 Flash image on drive A: or B:."""
        spec = next(d for d in self.drives if d.letter == drive_letter.upper())
        raw = bytearray(image_path.read_bytes())
        cpm_only = self._detect_cpm_only(raw)
        start, end = self._drive_byte_range(spec, cpm_only=cpm_only)
        fs = CpmFilesystem(spec, raw[start:end])
        fs.write_file(host_file.name, host_file.read_bytes())
        raw[start:end] = fs.data
        image_path.write_bytes(raw)

    def list_drive(self, image_path: Path, drive_letter: str) -> List[str]:
        """List files on drive A: or B: inside an existing Anz1 Flash image."""
        spec = next(d for d in self.drives if d.letter == drive_letter.upper())
        raw = bytearray(image_path.read_bytes())
        cpm_only = self._detect_cpm_only(raw)
        start, end = self._drive_byte_range(spec, cpm_only=cpm_only)
        return CpmFilesystem(spec, raw[start:end]).list_files()


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Build or update Anz1 rev1.0 M25PE80 SPI Flash CP/M 2.2 image"
    )
    parser.add_argument(
        "-o",
        "--output",
        type=Path,
        default=Path("disk/anz1_cpm22_512k.bin"),
        help="Output Flash image path",
    )
    parser.add_argument(
        "--cpm-only",
        action="store_true",
        help="Emit only the upper 512 KiB CP/M partition (0x080000..0x0FFFFF)",
    )
    parser.add_argument(
        "--oem-dir",
        type=Path,
        default=Path("doc/reference/cpm2-binary/xerox-1800"),
        help="Directory of CP/M .COM/.ASM files to populate A:",
    )
    parser.add_argument(
        "--boot-elf",
        type=Path,
        default=Path(".pio/build/anz1_rev1_cpm22_ram/program.elf"),
        help="Anz1 CP/M 2.2 ELF to pack into A:'s 16 KiB system area",
    )
    parser.add_argument(
        "--stage1-bin",
        type=Path,
        default=None,
        help="Stage-1 256-byte bootsector.bin to place at 0x000000 (patched for Stage-2)",
    )
    parser.add_argument(
        "--stage2-elf",
        type=Path,
        default=None,
        help="Stage-2 multi-OS boot selector ELF to place at 0x000100",
    )
    parser.add_argument(
        "--default-os",
        type=int,
        choices=(1, 2),
        default=1,
        help="Boot Config default OS: 1=CP/M 2.2, 2=LS-DOS 6.2",
    )
    parser.add_argument(
        "--timeout",
        type=int,
        default=3,
        help="Boot Config autoboot timeout in seconds (0=wait forever)",
    )
    parser.add_argument(
        "--uart-brg",
        type=int,
        default=32,
        help="Boot Config UART0 BRG low divisor (32 = 38400 @ 19.6608 MHz)",
    )
    parser.add_argument(
        "--put",
        nargs=2,
        metavar=("DRIVE", "FILE"),
        help="Inject FILE into existing image on DRIVE (e.g. --put B HELLO.COM)",
    )
    parser.add_argument(
        "--ls",
        metavar="DRIVE",
        help="List files on DRIVE inside existing image (e.g. --ls A)",
    )
    args = parser.parse_args()

    builder = Anz1FlashImageBuilder()
    if args.put:
        drv, fpath = args.put[0], Path(args.put[1])
        builder.put_file(args.output, drv, fpath)
        print(f"Injected {fpath.name} onto {drv.upper()}: in {args.output}")
        return
    if args.ls:
        files = builder.list_drive(args.output, args.ls)
        print(f"{args.ls.upper()}: ({len(files)} files): " + ", ".join(files))
        return

    a_files = sorted(
        p for p in args.oem_dir.iterdir() if p.is_file() and p.suffix.upper() in {".COM", ".ASM"}
    )
    cfg = None if args.cpm_only else BootConfig(
        default_os=args.default_os,
        timeout_sec=args.timeout,
        uart_brg_l=args.uart_brg,
    )
    out = builder.build(
        args.output,
        a_drive_files=a_files,
        boot_elf=args.boot_elf,
        cpm_only=args.cpm_only,
        stage1_bin=args.stage1_bin,
        stage2_elf=args.stage2_elf,
        boot_config=cfg,
    )
    print(f"Built {out} ({out.stat().st_size // 1024} KiB) with {len(a_files)} files on A:")


if __name__ == "__main__":
    main()
