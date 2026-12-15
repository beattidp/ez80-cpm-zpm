"""Tests for src/cpm22_converter.py and the generated src80/cpm22/cpm22.s."""

from pathlib import Path
import sys

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "src"))

from cpm22_converter import Z80ToGasConverter, verify_against_oem_sys  # noqa: E402


REPO_ROOT = Path(__file__).resolve().parent.parent
CPM22_Z80 = REPO_ROOT / "doc/reference/cpm2-asm/CPM22.Z80"
CPM22_GAS = REPO_ROOT / "src80/cpm22/cpm22.s"
OEM_SYS = REPO_ROOT / "doc/reference/cpm2-binary/xerox-1800/CPM.SYS"


def test_hex_conversion_outside_quotes():
    conv = Z80ToGasConverter()
    assert conv.convert_code_line("LD A,0FFH") == "\tLD A,0x0FF"
    assert conv.convert_code_line("DEFB '0FFH',0FFH") == "\t.ascii\t\"0FFH\"\n\t.byte\t0x0FF"


def test_equ_and_dollar_label():
    conv = Z80ToGasConverter()
    assert conv.convert_code_line("CCPSTACK EQU $") == "CCPSTACK:"
    assert conv.convert_code_line("TBUFF EQU 80H") == "\t.equ\tTBUFF, 0x80"


def test_m_operand_fix():
    conv = Z80ToGasConverter()
    assert conv.convert_code_line("CHKSUM1:ADD A,M") == "CHKSUM1:\tADD A,(HL)"
    assert conv.convert_code_line("SBC A,M") == "\tSBC A,(HL)"


def test_defb_mixed_string_and_bytes():
    conv = Z80ToGasConverter()
    out = conv.convert_code_line("RDERR: DEFB 'Read error',0")
    assert out == 'RDERR:\n\t.ascii\t"Read error"\n\t.byte\t0'


def test_cpm22_gas_matches_oem_sys():
    assert CPM22_Z80.exists()
    assert CPM22_GAS.exists()
    assert OEM_SYS.exists()

    report = verify_against_oem_sys(CPM22_GAS, OEM_SYS)
    assert report.total_bytes == 5632
    assert report.match_percent > 97.0
    # Verify the 1-byte deblocking fix at 0x0B0B (OEM=0x00, GAS=0x02)
    deblock_fix = [dr for dr in report.diff_ranges if dr.offset == 0x0B0B]
    assert len(deblock_fix) == 1
    assert deblock_fix[0].oem_bytes == b"\x00"
    assert deblock_fix[0].gas_bytes == b"\x02"
