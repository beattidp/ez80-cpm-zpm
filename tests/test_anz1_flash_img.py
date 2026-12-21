"""Tests for src/anz1_flash_img.py M25PE80 SPI Flash image builder."""

from pathlib import Path
import struct
import sys
import zlib

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "src"))

from anz1_flash_img import (  # noqa: E402
    ANZ1_DRIVES,
    CPM_LOAD_ADDR,
    CPM_PARTITION_BASE,
    CPM_PARTITION_SIZE,
    CPM_SYS_MAX_BYTES,
    ENTRY_ADDR,
    FLASH_SIZE,
    PAGE_SIZE,
    STUB_LOAD_ADDR,
    Anz1BootPacker,
    Anz1FlashImageBuilder,
)
from cpm_disk import BOOT_MAGIC, CpmFilesystem  # noqa: E402

REPO_ROOT = Path(__file__).resolve().parent.parent
XEROX_DIR = REPO_ROOT / "doc/reference/cpm2-binary/xerox-1800"
ANZ1_ELF = REPO_ROOT / ".pio/build/anz1_rev1_cpm22_ram/program.elf"


@pytest.mark.parametrize("spec", ANZ1_DRIVES, ids=lambda s: s.name)
def test_anz1_file_roundtrip_both_drives(spec):
    fs = CpmFilesystem(spec)
    fs.format()

    small = b"HELLO ANZ1 M25PE80!\r\n\x1A"
    # 36 KiB exercises multi-extent allocation (EXM=0 -> 16 KiB per extent)
    large = bytes((i * 13 + 5) & 0xFF for i in range(36 * 1024))

    fs.write_file("HELLO.TXT", small)
    fs.write_file("BIGFILE.BIN", large)

    assert fs.list_files() == ["BIGFILE.BIN", "HELLO.TXT"]
    assert fs.read_file("HELLO.TXT")[: len(small)] == small
    assert fs.read_file("BIGFILE.BIN")[: len(large)] == large


def test_anz1_boot_packer_header_and_crc():
    assert ANZ1_ELF.exists(), "Build anz1_rev1_cpm22_ram before running pytest"

    packer = Anz1BootPacker()
    blob = packer.pack_elf(ANZ1_ELF)
    assert len(blob) <= CPM_SYS_MAX_BYTES
    assert len(blob) % PAGE_SIZE == 0

    assert blob[0:8] == BOOT_MAGIC
    stub_pages = blob[8]
    cpm_pages, crc32, stub_load, cpm_load, entry = struct.unpack_from("<HI3I", blob, 10)
    assert stub_pages >= 1
    assert cpm_pages >= 1
    assert stub_load == STUB_LOAD_ADDR
    assert cpm_load == CPM_LOAD_ADDR
    assert entry == ENTRY_ADDR

    cpm_raw = packer._extract_sections(ANZ1_ELF, (".text.cpm22", ".text.z80", ".rodata"))
    assert crc32 == (zlib.crc32(cpm_raw) & 0xFFFFFFFF)


def test_anz1_flash_image_512k_and_put_file(tmp_path):
    img_path = tmp_path / "anz1_512k.bin"
    a_files = sorted(p for p in XEROX_DIR.iterdir() if p.is_file() and p.suffix.upper() == ".COM")
    assert len(a_files) > 0

    builder = Anz1FlashImageBuilder()
    builder.build(img_path, a_drive_files=a_files, boot_elf=ANZ1_ELF, cpm_only=True)
    raw = img_path.read_bytes()

    assert len(raw) == CPM_PARTITION_SIZE
    assert raw[0:8] == BOOT_MAGIC

    # Verify A: holds all Xerox .COM files byte-for-byte
    a_spec = ANZ1_DRIVES[0]
    a_fs = CpmFilesystem(a_spec, bytearray(raw[0 : 256 * 1024]))
    for fpath in a_files:
        expected = fpath.read_bytes()
        assert a_fs.read_file(fpath.name)[: len(expected)] == expected

    # Verify B: holds README.TXT and supports put_file
    assert "README.TXT" in builder.list_drive(img_path, "B")
    extra = tmp_path / "TEST.COM"
    extra.write_bytes(b"\xC3\x00\x00")
    builder.put_file(img_path, "B", extra)
    assert "TEST.COM" in builder.list_drive(img_path, "B")


def test_anz1_flash_image_1m_layout(tmp_path):
    img_path = tmp_path / "anz1_1m.bin"
    Anz1FlashImageBuilder().build(img_path, boot_elf=ANZ1_ELF, cpm_only=False)
    raw = img_path.read_bytes()

    assert len(raw) == FLASH_SIZE
    assert raw[0:CPM_PARTITION_BASE] == b"\xFF" * CPM_PARTITION_BASE
    assert raw[CPM_PARTITION_BASE : CPM_PARTITION_BASE + 8] == BOOT_MAGIC
