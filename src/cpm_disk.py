"""Object-oriented CP/M 2.2 filesystem formatter and SD card image builder.

Matches the four macro-defined DPBs in src80/bios/diskdef.s:
  A: HD8M_4K   (8 MB,   SPT=32, BLS=4096, DRM=511, OFF=2, LBA 2048)
  B: HD4M_2K   (4 MB,   SPT=32, BLS=2048, DRM=255, OFF=0, LBA 18432)
  C: FD256K_1K (256 KB, SPT=32, BLS=1024, DRM=63,  OFF=0, LBA 26624)
  D: HD8M_8K   (8 MB,   SPT=64, BLS=8192, DRM=511, OFF=0, LBA 27136)
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from pathlib import Path
import struct
import subprocess
import tempfile
from typing import Dict, Iterable, List, Optional, Tuple
import zlib


SECTOR_SIZE = 512
RECORD_SIZE = 128
DIR_ENTRY_SIZE = 32
EMPTY_BYTE = 0xE5
MBR_SIGNATURE = b"\x55\xAA"
BOOT_MAGIC = b"EZ80CPM2"


@dataclass(frozen=True)
class DriveSpec:
    """CP/M 2.2 Disk Parameter Block (DPB) and SD LBA mapping for one drive."""

    letter: str
    name: str
    lba_base: int
    spt: int
    bsh: int
    blm: int
    exm: int
    dsm: int
    drm: int
    al0: int
    al1: int
    cks: int
    off: int

    @property
    def bls(self) -> int:
        """Allocation block size in bytes (1024, 2048, 4096, or 8192)."""
        return 128 << self.bsh

    @property
    def uses_16bit_blocks(self) -> bool:
        """CP/M 2.2 uses 16-bit block pointers when DSM > 255."""
        return self.dsm > 255

    @property
    def dir_blocks(self) -> int:
        """Number of allocation blocks reserved for the directory."""
        return ((self.drm + 1) * DIR_ENTRY_SIZE + self.bls - 1) // self.bls

    @property
    def data_offset_bytes(self) -> int:
        """Byte offset of block 0 (start of directory) within this drive slice."""
        return self.off * self.spt * RECORD_SIZE

    @property
    def total_sd_sectors(self) -> int:
        """Total 512-byte SD sectors spanned by reserved tracks + data blocks."""
        reserved_bytes = self.data_offset_bytes
        data_bytes = (self.dsm + 1) * self.bls
        return (reserved_bytes + data_bytes + SECTOR_SIZE - 1) // SECTOR_SIZE


DEFAULT_DRIVES: Tuple[DriveSpec, ...] = (
    DriveSpec("A", "HD8M_4K", 2048, 32, 5, 31, 1, 2045, 511, 0xF0, 0x00, 0, 2),
    DriveSpec("B", "HD4M_2K", 18432, 32, 4, 15, 0, 2047, 255, 0xF0, 0x00, 0, 0),
    DriveSpec("C", "FD256K_1K", 26624, 32, 3, 7, 0, 255, 63, 0xC0, 0x00, 0, 0),
    DriveSpec("D", "HD8M_8K", 27136, 64, 6, 63, 3, 1023, 511, 0xC0, 0x00, 0, 0),
)


def _split_cpm_filename(filename: str) -> Tuple[bytes, bytes]:
    """Convert 'NAME.EXT' into 8-byte name + 3-byte extension (space-padded, upper)."""
    upper = filename.strip().upper()
    if "." in upper:
        name, ext = upper.split(".", 1)
    else:
        name, ext = upper, ""
    if not name or len(name) > 8 or len(ext) > 3:
        raise ValueError(f"Invalid CP/M 8.3 filename: {filename!r}")
    return name.ljust(8).encode("ascii"), ext.ljust(3).encode("ascii")


class CpmFilesystem:
    """In-memory CP/M 2.2 filesystem formatter, writer, and reader for one DriveSpec."""

    def __init__(self, spec: DriveSpec, image: bytearray | None = None) -> None:
        self.spec = spec
        size = spec.total_sd_sectors * SECTOR_SIZE
        if image is None:
            self.data = bytearray([EMPTY_BYTE] * size)
        else:
            if len(image) != size:
                raise ValueError(f"Expected {size} bytes for {spec.name}, got {len(image)}")
            self.data = image

    def format(self) -> None:
        """Fill reserved tracks and directory/data area with 0xE5."""
        self.data[:] = bytes([EMPTY_BYTE]) * len(self.data)

    def _block_offset(self, block_num: int) -> int:
        return self.spec.data_offset_bytes + block_num * self.spec.bls

    def _dir_entry_offset(self, entry_idx: int) -> int:
        return self.spec.data_offset_bytes + entry_idx * DIR_ENTRY_SIZE

    def _allocated_blocks(self) -> set[int]:
        used = set(range(self.spec.dir_blocks))
        ptrs_per_ext = 8 if self.spec.uses_16bit_blocks else 16
        for idx in range(self.spec.drm + 1):
            off = self._dir_entry_offset(idx)
            if self.data[off] == EMPTY_BYTE:
                continue
            al = self.data[off + 16 : off + 32]
            for i in range(ptrs_per_ext):
                blk = (
                    struct.unpack_from("<H", al, i * 2)[0]
                    if self.spec.uses_16bit_blocks
                    else al[i]
                )
                if blk != 0:
                    used.add(blk)
        return used

    def _find_free_dir_entry(self) -> int:
        for idx in range(self.spec.drm + 1):
            if self.data[self._dir_entry_offset(idx)] == EMPTY_BYTE:
                return idx
        raise RuntimeError(f"Directory full on drive {self.spec.letter}:")

    def write_file(self, filename: str, payload: bytes, user: int = 0) -> None:
        """Write a file into the CP/M filesystem, allocating blocks and extents."""
        name8, ext3 = _split_cpm_filename(filename)
        used = self._allocated_blocks()
        free_blocks = iter(b for b in range(self.spec.dir_blocks, self.spec.dsm + 1) if b not in used)

        total_records = (len(payload) + RECORD_SIZE - 1) // RECORD_SIZE
        if total_records == 0:
            total_records = 1
            padded = b"\x1A" * RECORD_SIZE
        else:
            rem = len(payload) % RECORD_SIZE
            padded = payload if rem == 0 else payload + b"\x1A" * (RECORD_SIZE - rem)

        ptrs_per_ext = 8 if self.spec.uses_16bit_blocks else 16
        recs_per_block = self.spec.bls // RECORD_SIZE
        recs_per_ext = ptrs_per_ext * recs_per_block

        ext_num = 0
        rec_cursor = 0
        while rec_cursor < total_records:
            ext_recs = min(recs_per_ext, total_records - rec_cursor)
            blocks_needed = (ext_recs + recs_per_block - 1) // recs_per_block

            ext_blocks: List[int] = []
            for _ in range(blocks_needed):
                try:
                    blk = next(free_blocks)
                except StopIteration as exc:
                    raise RuntimeError(f"Disk full on drive {self.spec.letter}:") from exc
                ext_blocks.append(blk)

                # Copy records into this block
                blk_off = self._block_offset(blk)
                for r in range(recs_per_block):
                    if rec_cursor >= total_records:
                        break
                    src_off = rec_cursor * RECORD_SIZE
                    self.data[blk_off + r * RECORD_SIZE : blk_off + (r + 1) * RECORD_SIZE] = padded[
                        src_off : src_off + RECORD_SIZE
                    ]
                    rec_cursor += 1

            # Each CP/M logical extent is 128 records (16 KB); EX/S2 encode extent index
            sub_extents = (ext_recs + 127) // 128
            ex_val = (ext_num * (self.spec.exm + 1)) + (sub_extents - 1)
            ex_low = ex_val & 0x1F
            s2_val = (ex_val >> 5) & 0x3F
            rc_val = ext_recs - (sub_extents - 1) * 128

            entry = bytearray(DIR_ENTRY_SIZE)
            entry[0] = user & 0x0F
            entry[1:9] = name8
            entry[9:12] = ext3
            entry[12] = ex_low
            entry[13] = 0
            entry[14] = s2_val
            entry[15] = rc_val

            for i, blk in enumerate(ext_blocks):
                if self.spec.uses_16bit_blocks:
                    struct.pack_into("<H", entry, 16 + i * 2, blk)
                else:
                    entry[16 + i] = blk

            dir_idx = self._find_free_dir_entry()
            dir_off = self._dir_entry_offset(dir_idx)
            self.data[dir_off : dir_off + DIR_ENTRY_SIZE] = entry
            ext_num += 1

    def list_files(self) -> List[str]:
        """Return sorted list of unique 'NAME.EXT' filenames in directory."""
        names = set()
        for idx in range(self.spec.drm + 1):
            off = self._dir_entry_offset(idx)
            if self.data[off] == EMPTY_BYTE:
                continue
            name = bytes(self.data[off + 1 : off + 9]).decode("ascii").rstrip()
            ext = bytes(self.data[off + 9 : off + 12]).decode("ascii").rstrip()
            names.add(f"{name}.{ext}" if ext else name)
        return sorted(names)

    def read_file(self, filename: str) -> bytes:
        """Read all extents of filename and return its raw record-aligned bytes."""
        name8, ext3 = _split_cpm_filename(filename)
        extents: List[Tuple[int, int, List[int]]] = []
        ptrs_per_ext = 8 if self.spec.uses_16bit_blocks else 16
        recs_per_block = self.spec.bls // RECORD_SIZE

        for idx in range(self.spec.drm + 1):
            off = self._dir_entry_offset(idx)
            entry = self.data[off : off + DIR_ENTRY_SIZE]
            if entry[0] == EMPTY_BYTE:
                continue
            if bytes(entry[1:9]) == name8 and bytes(entry[9:12]) == ext3:
                ex_full = ((entry[14] & 0x3F) << 5) | (entry[12] & 0x1F)
                rc = entry[15]
                blocks: List[int] = []
                for i in range(ptrs_per_ext):
                    blk = (
                        struct.unpack_from("<H", entry, 16 + i * 2)[0]
                        if self.spec.uses_16bit_blocks
                        else entry[16 + i]
                    )
                    if blk != 0:
                        blocks.append(blk)
                extents.append((ex_full, rc, blocks))

        if not extents:
            raise FileNotFoundError(f"{filename} not found on drive {self.spec.letter}:")

        extents.sort(key=lambda x: x[0])
        out = bytearray()
        for ex_full, rc, blocks in extents:
            sub_ext = ex_full % (self.spec.exm + 1)
            total_recs = sub_ext * 128 + rc
            recs_emitted = 0
            for blk in blocks:
                blk_off = self._block_offset(blk)
                for r in range(recs_per_block):
                    if recs_emitted >= total_recs:
                        break
                    out.extend(self.data[blk_off + r * RECORD_SIZE : blk_off + (r + 1) * RECORD_SIZE])
                    recs_emitted += 1
        return bytes(out)


class BootImagePacker:
    """Packs an eZ80 CP/M 2.2 ELF into LBA 1..N sectors for Flash bootstrap."""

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
    def _pad_sectors(data: bytes) -> Tuple[bytes, int]:
        rem = len(data) % SECTOR_SIZE
        padded = data if rem == 0 else data + b"\x00" * (SECTOR_SIZE - rem)
        return padded, len(padded) // SECTOR_SIZE

    def pack_elf(self, elf_path: Path) -> bytes:
        """Return contiguous 512-byte sectors starting at LBA 1 (header + stub + CP/M)."""
        stub_raw = self._extract_sections(elf_path, (".text.startup",))
        cpm_raw = self._extract_sections(elf_path, (".text.cpm22", ".text.z80", ".rodata"))

        stub_padded, stub_secs = self._pad_sectors(stub_raw)
        cpm_padded, cpm_secs = self._pad_sectors(cpm_raw)
        crc32 = zlib.crc32(cpm_raw) & 0xFFFFFFFF

        header = bytearray(SECTOR_SIZE)
        header[0:8] = BOOT_MAGIC
        header[8] = stub_secs
        header[9] = 0
        struct.pack_into("<HI", header, 10, cpm_secs, crc32)
        return bytes(header) + stub_padded + cpm_padded


class SdImageBuilder:
    """Builds a complete MBR-partitioned SD card image for eZ80F91 CP/M 2.2."""

    def __init__(self, drives: Tuple[DriveSpec, ...] = DEFAULT_DRIVES) -> None:
        self.drives = drives

    def build(
        self,
        output_path: Path,
        a_drive_files: Iterable[Path] = (),
        boot_elf: Optional[Path] = None,
    ) -> Path:
        """Write MBR + optional boot image (LBA 1..N) + formatted A:-D: slices."""
        last_drv = max(self.drives, key=lambda d: d.lba_base + d.total_sd_sectors)
        total_sectors = last_drv.lba_base + last_drv.total_sd_sectors
        image = bytearray(total_sectors * SECTOR_SIZE)

        # Write minimal MBR at LBA 0 (partition 1 = type 0x52 CP/M, start LBA 2048)
        total_cpm_sectors = total_sectors - self.drives[0].lba_base
        struct.pack_into(
            "<BBBBBBBBII",
            image,
            0x1BE,
            0x00,
            0x00,
            0x00,
            0x00,
            0x52,
            0x00,
            0x00,
            0x00,
            self.drives[0].lba_base,
            total_cpm_sectors,
        )
        image[0x1FE:0x200] = MBR_SIGNATURE

        if boot_elf is not None and boot_elf.exists():
            boot_blob = BootImagePacker().pack_elf(boot_elf)
            max_boot_bytes = (self.drives[0].lba_base - 1) * SECTOR_SIZE
            if len(boot_blob) > max_boot_bytes:
                raise ValueError("Boot image exceeds reserved pre-partition space")
            image[SECTOR_SIZE : SECTOR_SIZE + len(boot_blob)] = boot_blob

        for spec in self.drives:
            fs = CpmFilesystem(spec)
            fs.format()
            if spec.letter == "A":
                for fpath in a_drive_files:
                    fs.write_file(fpath.name, fpath.read_bytes())
            else:
                msg = (
                    f"eZ80F91 CP/M 2.2 Drive {spec.letter}: ({spec.name})\r\n"
                    f"BLS={spec.bls}, SPT={spec.spt}, DSM={spec.dsm}, DRM={spec.drm}\r\n\x1A"
                ).encode("ascii")
                fs.write_file("README.TXT", msg)

            start = spec.lba_base * SECTOR_SIZE
            image[start : start + len(fs.data)] = fs.data

        output_path.parent.mkdir(parents=True, exist_ok=True)
        output_path.write_bytes(image)
        return output_path

    def put_file(self, image_path: Path, drive_letter: str, host_file: Path) -> None:
        """Inject a host file into an existing SD image on the specified drive."""
        spec = next(d for d in self.drives if d.letter == drive_letter.upper())
        raw = bytearray(image_path.read_bytes())
        start = spec.lba_base * SECTOR_SIZE
        end = start + spec.total_sd_sectors * SECTOR_SIZE
        fs = CpmFilesystem(spec, raw[start:end])
        fs.write_file(host_file.name, host_file.read_bytes())
        raw[start:end] = fs.data
        image_path.write_bytes(raw)

    def list_drive(self, image_path: Path, drive_letter: str) -> List[str]:
        """List files on the specified drive inside an existing SD image."""
        spec = next(d for d in self.drives if d.letter == drive_letter.upper())
        raw = bytearray(image_path.read_bytes())
        start = spec.lba_base * SECTOR_SIZE
        end = start + spec.total_sd_sectors * SECTOR_SIZE
        return CpmFilesystem(spec, raw[start:end]).list_files()


def main() -> None:
    parser = argparse.ArgumentParser(description="Build or update eZ80F91 CP/M 2.2 SD card image")
    parser.add_argument(
        "-o",
        "--output",
        type=Path,
        default=Path("disk/cpm22_sd.img"),
        help="SD card image path",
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
        default=Path(".pio/build/ez80f91_cpm22_ram/program.elf"),
        help="CP/M 2.2 ELF to pack at LBA 1..N for Flash bootstrap",
    )
    parser.add_argument(
        "--put",
        nargs=2,
        metavar=("DRIVE", "FILE"),
        help="Inject FILE into existing image on DRIVE (e.g. --put A MYPROG.COM)",
    )
    parser.add_argument(
        "--ls",
        metavar="DRIVE",
        help="List files on DRIVE inside existing image (e.g. --ls A)",
    )
    args = parser.parse_args()

    builder = SdImageBuilder()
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
    out = builder.build(args.output, a_drive_files=a_files, boot_elf=args.boot_elf)
    print(f"Built {out} ({out.stat().st_size // (1024 * 1024)} MiB) with {len(a_files)} files on A:")


if __name__ == "__main__":
    main()
