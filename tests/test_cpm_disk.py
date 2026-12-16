"""Tests for src/cpm_disk.py CP/M 2.2 filesystem and SD image builder."""

from pathlib import Path
import sys

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "src"))

from cpm_disk import (  # noqa: E402
    BOOT_MAGIC,
    DEFAULT_DRIVES,
    MBR_SIGNATURE,
    SECTOR_SIZE,
    CpmFilesystem,
    SdImageBuilder,
)


REPO_ROOT = Path(__file__).resolve().parent.parent
XEROX_DIR = REPO_ROOT / "doc/reference/cpm2-binary/xerox-1800"


@pytest.mark.parametrize("spec", DEFAULT_DRIVES, ids=lambda s: s.name)
def test_file_roundtrip_all_geometries(spec):
    fs = CpmFilesystem(spec)
    fs.format()

    small = b"HELLO EZ80 CP/M!\r\n\x1A"
    # 36 KB payload exercises multi-block and multi-extent allocation on all drives
    large = bytes((i * 7 + 3) & 0xFF for i in range(36 * 1024))

    fs.write_file("HELLO.TXT", small)
    fs.write_file("BIGFILE.BIN", large)

    assert fs.list_files() == ["BIGFILE.BIN", "HELLO.TXT"]
    assert fs.read_file("HELLO.TXT")[: len(small)] == small
    assert fs.read_file("BIGFILE.BIN")[: len(large)] == large


def test_sd_image_builder_populates_mbr_and_drives(tmp_path):
    img_path = tmp_path / "test_sd.img"
    a_files = sorted(p for p in XEROX_DIR.iterdir() if p.is_file() and p.suffix.upper() == ".COM")
    assert len(a_files) > 0

    SdImageBuilder().build(img_path, a_drive_files=a_files)
    raw = img_path.read_bytes()

    # Verify MBR signature at LBA 0
    assert raw[0x1FE:0x200] == MBR_SIGNATURE

    # Verify A: contains all Xerox 1800 .COM files byte-for-byte
    a_spec = DEFAULT_DRIVES[0]
    a_slice = bytearray(raw[a_spec.lba_base * SECTOR_SIZE : (a_spec.lba_base + a_spec.total_sd_sectors) * SECTOR_SIZE])
    a_fs = CpmFilesystem(a_spec, a_slice)
    for fpath in a_files:
        expected = fpath.read_bytes()
        assert a_fs.read_file(fpath.name)[: len(expected)] == expected

    # Verify B:, C:, D: have README.TXT
    for spec in DEFAULT_DRIVES[1:]:
        sl = bytearray(raw[spec.lba_base * SECTOR_SIZE : (spec.lba_base + spec.total_sd_sectors) * SECTOR_SIZE])
        fs = CpmFilesystem(spec, sl)
        assert "README.TXT" in fs.list_files()


def test_boot_image_packer_and_put_file(tmp_path):
    elf_path = REPO_ROOT / ".pio/build/ez80f91_cpm22_ram/program.elf"
    assert elf_path.exists()

    img_path = tmp_path / "boot_sd.img"
    builder = SdImageBuilder()
    builder.build(img_path, boot_elf=elf_path)

    raw = img_path.read_bytes()
    assert raw[SECTOR_SIZE : SECTOR_SIZE + 8] == BOOT_MAGIC

    extra = tmp_path / "HELLO.COM"
    extra.write_bytes(b"\xC3\x00\x00")
    builder.put_file(img_path, "B", extra)
    assert "HELLO.COM" in builder.list_drive(img_path, "B")
