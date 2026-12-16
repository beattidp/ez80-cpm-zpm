"""Convert CP/M 2.2 Z80 source (CPM22.Z80) to GNU eZ80-elf-as GAS syntax
and verify binary equivalence against OEM CPM.SYS.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from pathlib import Path
import re
import subprocess
import tempfile
from typing import List, Optional, Tuple


BIOS_JUMP_SYMBOLS: Tuple[str, ...] = (
    "BOOT",
    "WBOOT",
    "CONST",
    "CONIN",
    "CONOUT",
    "LIST",
    "PUNCH",
    "READER",
    "HOME",
    "SELDSK",
    "SETTRK",
    "SETSEC",
    "SETDMA",
    "READ",
    "WRITE",
    "PRSTAT",
    "SECTRN",
)


@dataclass(frozen=True)
class DiffRange:
    """Contiguous byte range where assembled output differs from OEM binary."""

    offset: int
    oem_bytes: bytes
    gas_bytes: bytes

    @property
    def length(self) -> int:
        return len(self.oem_bytes)


@dataclass(frozen=True)
class BinaryDiffReport:
    """Summary of a byte-for-byte comparison between OEM CPM.SYS and GAS output."""

    total_bytes: int
    matching_bytes: int
    diff_ranges: Tuple[DiffRange, ...]

    @property
    def match_percent(self) -> float:
        if self.total_bytes == 0:
            return 0.0
        return (self.matching_bytes / self.total_bytes) * 100.0


class Z80ToGasConverter:
    """Translates Clark Calkins's CPM22.Z80 into GNU ez80-elf-as GAS syntax."""

    _HEX_RE = re.compile(r"\b([0-9][0-9A-Fa-f]*)[Hh]\b")
    _M_OPERAND_RE = re.compile(r"([\s,])M(\s*$)")

    def convert_text(self, source: str) -> str:
        """Convert full CPM22.Z80 text into GAS assembly source."""
        out_lines: List[str] = [
            "/* Auto-generated from doc/reference/cpm2-asm/CPM22.Z80 by src/cpm22_converter.py */",
            '\t.file\t"cpm22.s"',
            "\t.gas",
            "\t.cpu\teZ80F91",
            '\t.section .text.cpm22,"ax",@progbits',
            "\t.assume\tadl=0",
            "\t.globl\tCBASE, FBASE",
            "",
        ]

        in_bios_table = False
        for raw_line in source.splitlines():
            line = raw_line.rstrip("\r\n")
            code_part, comment_part = self._split_comment(line)
            stripped = code_part.strip()

            # Stop emitting code at the trailing placeholder BIOS jump table;
            # those 17 symbols are resolved against src80/bios/bios.s at link time.
            if not in_bios_table and re.match(r"^BOOT:\s*JP\s+0\b", stripped, re.I):
                in_bios_table = True
            if in_bios_table:
                if comment_part is not None:
                    out_lines.append(self._format_comment(comment_part))
                continue

            # Strip fixed-origin directives so the linker script controls placement.
            if re.match(r"^MEM\s+EQU\s+", stripped, re.I) or re.match(r"^ORG\s+", stripped, re.I):
                if comment_part is not None:
                    out_lines.append(self._format_comment(comment_part))
                continue

            converted_code = self.convert_code_line(code_part) if stripped else ""
            if converted_code and comment_part is not None:
                out_lines.append(f"{converted_code}\t{self._format_comment(comment_part)}")
            elif converted_code:
                out_lines.append(converted_code)
            elif comment_part is not None:
                out_lines.append(self._format_comment(comment_part))
            else:
                out_lines.append("")

        return "\n".join(out_lines) + "\n"

    def convert_file(self, src_path: Path, dst_path: Path) -> Path:
        """Read Z80 source file (latin-1) and write converted GAS assembly."""
        text = src_path.read_text(encoding="latin-1")
        dst_path.parent.mkdir(parents=True, exist_ok=True)
        dst_path.write_text(self.convert_text(text), encoding="utf-8")
        return dst_path

    def convert_code_line(self, code: str) -> str:
        """Convert a single non-comment code fragment to GAS syntax."""
        # Extract optional leading label (e.g. "LABEL: ...")
        label_prefix = ""
        rest = code.strip()
        m_label = re.match(r"^([A-Za-z_$.][A-Za-z0-9_$.]*:)\s*(.*)$", rest)
        if m_label:
            label_prefix = m_label.group(1)
            rest = m_label.group(2).strip()
            if not rest:
                return label_prefix

        # Handle EQU: "NAME EQU $" -> "NAME:" and "NAME EQU EXPR" -> ".equ NAME, EXPR"
        m_equ = re.match(r"^([A-Za-z_$.][A-Za-z0-9_$.]*)\s+EQU\s+(.+)$", rest, re.I)
        if m_equ:
            sym = m_equ.group(1)
            expr = m_equ.group(2).strip()
            if expr == "$":
                return f"{sym}:"
            return f"\t.equ\t{sym}, {self._convert_hex_outside_quotes(expr)}"

        # Handle DEFB (may contain single-quoted strings and/or numeric bytes)
        m_defb = re.match(r"^DEFB\s+(.+)$", rest, re.I)
        if m_defb:
            directives = self._convert_defb(m_defb.group(1))
            if label_prefix:
                return f"{label_prefix}\n" + "\n".join(f"\t{d}" for d in directives)
            return "\n".join(f"\t{d}" for d in directives)

        # Handle DEFW
        m_defw = re.match(r"^DEFW\s+(.+)$", rest, re.I)
        if m_defw:
            args = self._convert_hex_outside_quotes(m_defw.group(1).strip())
            body = f"\t.word\t{args}"
            return f"{label_prefix}{body}" if label_prefix else body

        # Fix leaked 8080 'M' memory operand (e.g., "ADD A,M" -> "ADD A,(HL)")
        rest = self._M_OPERAND_RE.sub(r"\1(HL)\2", rest)
        # Use uppercase drive letter at CCP prompt (matching OEM CPM.SYS)
        if rest == "ADD\tA,'a'":
            rest = "ADD\tA,'A'"
        rest = self._convert_hex_outside_quotes(rest)

        return f"{label_prefix}\t{rest}" if label_prefix else f"\t{rest}"

    @classmethod
    def _split_comment(cls, line: str) -> Tuple[str, Optional[str]]:
        """Split a line into (code, comment) respecting single-quoted strings."""
        in_quote = False
        for idx, ch in enumerate(line):
            if ch == "'":
                in_quote = not in_quote
            elif ch == ";" and not in_quote:
                return line[:idx], line[idx + 1 :]
        return line, None

    @staticmethod
    def _format_comment(comment: str) -> str:
        safe = comment.replace("*/", "* /").strip()
        return f"/* {safe} */" if safe else "/* */"

    @classmethod
    def _convert_hex_outside_quotes(cls, text: str) -> str:
        """Convert 8080/Z80 0FFH hex literals to 0x0FF outside single quotes."""
        parts: List[str] = []
        last = 0
        in_quote = False
        for idx, ch in enumerate(text):
            if ch == "'":
                segment = text[last:idx]
                parts.append(segment if in_quote else cls._HEX_RE.sub(r"0x\1", segment))
                parts.append("'")
                last = idx + 1
                in_quote = not in_quote
        tail = text[last:]
        parts.append(tail if in_quote else cls._HEX_RE.sub(r"0x\1", tail))
        return "".join(parts)

    @classmethod
    def _convert_defb(cls, arg_str: str) -> List[str]:
        """Split DEFB argument list into .ascii and .byte directives."""
        tokens: List[str] = []
        cur: List[str] = []
        in_quote = False
        for ch in arg_str:
            if ch == "'":
                in_quote = not in_quote
                cur.append(ch)
            elif ch == "," and not in_quote:
                tokens.append("".join(cur).strip())
                cur = []
            else:
                cur.append(ch)
        if cur:
            tokens.append("".join(cur).strip())

        directives: List[str] = []
        byte_accum: List[str] = []
        for tok in tokens:
            if tok.startswith("'") and tok.endswith("'") and len(tok) >= 2:
                if byte_accum:
                    directives.append(f".byte\t{', '.join(byte_accum)}")
                    byte_accum = []
                inner = tok[1:-1].replace("\\", "\\\\").replace('"', '\\"')
                directives.append(f'.ascii\t"{inner}"')
            else:
                byte_accum.append(cls._convert_hex_outside_quotes(tok))
        if byte_accum:
            directives.append(f".byte\t{', '.join(byte_accum)}")
        return directives


def verify_against_oem_sys(
    gas_path: Path,
    oem_sys_path: Path,
    cbase_addr: int = 0xDC00,
    bios_base: int = 0xF200,
) -> BinaryDiffReport:
    """Assemble gas_path at cbase_addr, link against BIOS stubs, and diff vs CPM.SYS."""
    oem_data = oem_sys_path.read_bytes()[:0x1600]

    with tempfile.TemporaryDirectory() as tmpdir:
        tmp = Path(tmpdir)
        obj_path = tmp / "cpm22.o"
        elf_path = tmp / "cpm22.elf"
        bin_path = tmp / "cpm22.bin"

        subprocess.run(
            ["ez80-elf-as", "-ez80", str(gas_path), "-o", str(obj_path)],
            check=True,
        )

        ld_cmd = [
            "ez80-elf-ld",
            "-Ttext",
            hex(cbase_addr),
            "-e",
            "CBASE",
        ]
        for idx, sym in enumerate(BIOS_JUMP_SYMBOLS):
            ld_cmd.extend(["--defsym", f"{sym}={hex(bios_base + idx * 3)}"])
        ld_cmd.extend([str(obj_path), "-o", str(elf_path)])
        subprocess.run(ld_cmd, check=True)

        subprocess.run(
            ["ez80-elf-objcopy", "-O", "binary", str(elf_path), str(bin_path)],
            check=True,
        )
        gas_data = bin_path.read_bytes()

    if len(gas_data) != len(oem_data):
        raise ValueError(
            f"Size mismatch: assembled {len(gas_data)} bytes vs OEM {len(oem_data)} bytes"
        )

    ranges: List[DiffRange] = []
    matching = 0
    idx = 0
    while idx < len(oem_data):
        if oem_data[idx] == gas_data[idx]:
            matching += 1
            idx += 1
        else:
            start = idx
            while idx < len(oem_data) and oem_data[idx] != gas_data[idx]:
                idx += 1
            ranges.append(
                DiffRange(
                    offset=start,
                    oem_bytes=oem_data[start:idx],
                    gas_bytes=gas_data[start:idx],
                )
            )

    return BinaryDiffReport(
        total_bytes=len(oem_data),
        matching_bytes=matching,
        diff_ranges=tuple(ranges),
    )


def main() -> None:
    parser = argparse.ArgumentParser(description="Convert CPM22.Z80 to GAS and diff vs CPM.SYS")
    parser.add_argument(
        "--src",
        type=Path,
        default=Path("doc/reference/cpm2-asm/CPM22.Z80"),
        help="Input Z80 source file",
    )
    parser.add_argument(
        "--dst",
        type=Path,
        default=Path("src80/cpm22/cpm22.s"),
        help="Output GAS assembly file",
    )
    parser.add_argument(
        "--oem",
        type=Path,
        default=Path("doc/reference/cpm2-binary/xerox-1800/CPM.SYS"),
        help="OEM CPM.SYS binary for MEM=62 verification",
    )
    args = parser.parse_args()

    converter = Z80ToGasConverter()
    converter.convert_file(args.src, args.dst)
    report = verify_against_oem_sys(args.dst, args.oem)

    print(
        f"Binary diff (MEM=62, 0xDC00..0xF1FF): "
        f"{report.matching_bytes}/{report.total_bytes} bytes match "
        f"({report.match_percent:.2f}%)"
    )
    for dr in report.diff_ranges:
        oem_hex = " ".join(f"{b:02X}" for b in dr.oem_bytes)
        gas_hex = " ".join(f"{b:02X}" for b in dr.gas_bytes)
        print(f"  0x{dr.offset:04X} ({dr.length:2d} B): OEM=[{oem_hex}] GAS=[{gas_hex}]")


if __name__ == "__main__":
    main()
