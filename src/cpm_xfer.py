"""Host-side CP/M 2.2 serial console and XMODEM Checksum transfer utility.

Uses Python 3 stdlib only (termios, select, os) — no external pyserial dependency.
Supports:
  - `cmd`: run a CP/M console command and capture output until prompt
  - `type-file`: send an ASCII file via `PIP <remote>=CON:` (bootstrapping ASM)
  - `send`: XMODEM Checksum send to `XMODEM R <remote>`
  - `recv`: XMODEM Checksum receive from `XMODEM S <remote>`
"""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import re
import select
import sys
import termios
import time
from typing import Optional, Protocol


SOH = 0x01
EOT = 0x04
ACK = 0x06
NAK = 0x15
CAN = 0x18
CTRL_Z = 0x1A
BLOCK_SIZE = 128
PROMPT_RE = re.compile(rb"[A-Za-z]>$")


class XmodemError(RuntimeError):
    """Raised when an XMODEM transfer fails or is cancelled."""


class ByteTransport(Protocol):
    """Abstract byte-stream transport for serial or in-memory loopback testing."""

    def read_byte(self, timeout: float = 1.0) -> Optional[int]:
        """Read one byte within timeout seconds, or return None on timeout."""

    def read_exact(self, count: int, timeout: float = 1.0) -> Optional[bytes]:
        """Read exactly count bytes within timeout seconds, or None on timeout."""

    def write(self, data: bytes) -> None:
        """Write all bytes in data."""

    def flush_input(self) -> None:
        """Discard any pending unread input bytes."""


class LinuxSerialPort:
    """Raw 8N1 Linux serial port using termios and select."""

    BAUD_MAP = {
        9600: termios.B9600,
        19200: termios.B19200,
        38400: termios.B38400,
        57600: termios.B57600,
        115200: termios.B115200,
    }

    def __init__(self, device: str = "/dev/ttyUSB0", baud: int = 115200) -> None:
        if baud not in self.BAUD_MAP:
            raise ValueError(f"Unsupported baud rate: {baud}")
        self.device = device
        self.baud = baud
        self.fd = os.open(device, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
        try:
            attrs = termios.tcgetattr(self.fd)
            attrs[0] = 0  # iflag
            attrs[1] = 0  # oflag
            attrs[2] = termios.CS8 | termios.CREAD | termios.CLOCAL
            attrs[3] = 0  # lflag
            attrs[4] = self.BAUD_MAP[baud]
            attrs[5] = self.BAUD_MAP[baud]
            attrs[6][termios.VMIN] = 0
            attrs[6][termios.VTIME] = 0
            termios.tcsetattr(self.fd, termios.TCSANOW, attrs)
            termios.tcflush(self.fd, termios.TCIOFLUSH)
        except Exception:
            os.close(self.fd)
            raise

    def close(self) -> None:
        if self.fd >= 0:
            os.close(self.fd)
            self.fd = -1

    def __enter__(self) -> "LinuxSerialPort":
        return self

    def __exit__(self, *_: object) -> None:
        self.close()

    def read_byte(self, timeout: float = 1.0) -> Optional[int]:
        data = self.read_exact(1, timeout=timeout)
        return data[0] if data else None

    def read_exact(self, count: int, timeout: float = 1.0) -> Optional[bytes]:
        buf = bytearray()
        deadline = time.monotonic() + timeout
        while len(buf) < count:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                return None
            rlist, _, _ = select.select([self.fd], [], [], remaining)
            if not rlist:
                return None
            chunk = os.read(self.fd, count - len(buf))
            if not chunk:
                return None
            buf.extend(chunk)
        return bytes(buf)

    def write(self, data: bytes) -> None:
        view = memoryview(data)
        sent = 0
        while sent < len(data):
            _, wlist, _ = select.select([], [self.fd], [], 5.0)
            if not wlist:
                raise TimeoutError("Serial write timeout")
            n = os.write(self.fd, view[sent:])
            sent += n

    def flush_input(self) -> None:
        termios.tcflush(self.fd, termios.TCIFLUSH)


class XmodemProtocol:
    """Standard 128-byte XMODEM Checksum sender and receiver."""

    def __init__(self, max_retries: int = 10) -> None:
        self.max_retries = max_retries

    @staticmethod
    def _checksum(block: bytes) -> int:
        return sum(block) & 0xFF

    def send(
        self,
        transport: ByteTransport,
        data: bytes,
        handshake_timeout: float = 30.0,
        ack_timeout: float = 10.0,
    ) -> int:
        """Send data using XMODEM Checksum. Returns number of 128-byte blocks sent."""
        if len(data) == 0:
            padded = bytes([CTRL_Z]) * BLOCK_SIZE
        else:
            rem = len(data) % BLOCK_SIZE
            padded = data if rem == 0 else data + bytes([CTRL_Z]) * (BLOCK_SIZE - rem)

        # Wait for initial NAK from receiver
        deadline = time.monotonic() + handshake_timeout
        while True:
            rem_t = deadline - time.monotonic()
            if rem_t <= 0:
                raise XmodemError("Timeout waiting for initial NAK")
            b = transport.read_byte(timeout=min(1.0, rem_t))
            if b == NAK:
                break
            if b == CAN:
                raise XmodemError("Transfer cancelled by receiver")

        total_blocks = len(padded) // BLOCK_SIZE
        for idx in range(total_blocks):
            blkno = (idx + 1) & 0xFF
            block = padded[idx * BLOCK_SIZE : (idx + 1) * BLOCK_SIZE]
            pkt = bytes([SOH, blkno, blkno ^ 0xFF]) + block + bytes([self._checksum(block)])

            for attempt in range(self.max_retries):
                transport.write(pkt)
                resp = transport.read_byte(timeout=ack_timeout)
                if resp == ACK:
                    break
                if resp == CAN:
                    raise XmodemError(f"Cancelled by receiver at block {blkno}")
                if attempt == self.max_retries - 1:
                    transport.write(bytes([CAN]))
                    raise XmodemError(f"Too many retries sending block {blkno}")

        for attempt in range(self.max_retries):
            transport.write(bytes([EOT]))
            resp = transport.read_byte(timeout=ack_timeout)
            if resp == ACK:
                return total_blocks
            if resp == CAN:
                raise XmodemError("Cancelled by receiver at EOT")
        raise XmodemError("Timeout waiting for EOT ACK")

    def recv(
        self,
        transport: ByteTransport,
        handshake_timeout: float = 30.0,
        pkt_timeout: float = 5.0,
    ) -> bytes:
        """Receive data using XMODEM Checksum."""
        out = bytearray()
        expected_blk = 1
        errors = 0

        # Send initial NAKs until SOH/EOT/CAN arrives (ignore echoed/banner bytes)
        deadline = time.monotonic() + handshake_timeout
        first_byte: Optional[int] = None
        while time.monotonic() < deadline:
            transport.write(bytes([NAK]))
            step_end = min(deadline, time.monotonic() + 1.5)
            while time.monotonic() < step_end:
                b = transport.read_byte(timeout=max(0.05, step_end - time.monotonic()))
                if b is None:
                    break
                if b in (SOH, EOT, CAN):
                    first_byte = b
                    break
            if first_byte is not None:
                break
        if first_byte is None:
            raise XmodemError("Timeout waiting for sender SOH")

        while True:
            b = first_byte if first_byte is not None else transport.read_byte(timeout=pkt_timeout)
            first_byte = None

            if b is None:
                errors += 1
                if errors >= self.max_retries:
                    transport.write(bytes([CAN]))
                    raise XmodemError("Too many timeouts receiving packet")
                transport.write(bytes([NAK]))
                continue

            if b == EOT:
                transport.write(bytes([ACK]))
                return bytes(out)

            if b == CAN:
                raise XmodemError("Transfer cancelled by sender")

            if b != SOH:
                transport.flush_input()
                errors += 1
                if errors >= self.max_retries:
                    transport.write(bytes([CAN]))
                    raise XmodemError(f"Unexpected header byte 0x{b:02X}")
                transport.write(bytes([NAK]))
                continue

            rest = transport.read_exact(2 + BLOCK_SIZE + 1, timeout=pkt_timeout)
            if rest is None:
                transport.flush_input()
                errors += 1
                if errors >= self.max_retries:
                    transport.write(bytes([CAN]))
                    raise XmodemError("Truncated XMODEM packet")
                transport.write(bytes([NAK]))
                continue

            blkno = rest[0]
            blkcomp = rest[1]
            payload = rest[2 : 2 + BLOCK_SIZE]
            csum = rest[2 + BLOCK_SIZE]

            if (blkno ^ blkcomp) != 0xFF or self._checksum(payload) != csum:
                transport.flush_input()
                errors += 1
                if errors >= self.max_retries:
                    transport.write(bytes([CAN]))
                    raise XmodemError("Too many checksum/header errors")
                transport.write(bytes([NAK]))
                continue

            if blkno == expected_blk:
                out.extend(payload)
                expected_blk = (expected_blk + 1) & 0xFF
                errors = 0
                transport.write(bytes([ACK]))
            elif blkno == ((expected_blk - 1) & 0xFF):
                # Duplicate of previous block (lost ACK)
                transport.write(bytes([ACK]))
            else:
                transport.write(bytes([CAN]))
                raise XmodemError(f"Out-of-sequence block {blkno}, expected {expected_blk}")


class CpmConsole:
    """Interactive CP/M 2.2 console driver over ByteTransport."""

    def __init__(self, transport: ByteTransport) -> None:
        self.transport = transport

    def wait_prompt(self, timeout: float = 10.0) -> str:
        """Read until a CP/M drive prompt (e.g. A>) is observed."""
        buf = bytearray()
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            b = self.transport.read_byte(timeout=0.2)
            if b is None:
                if PROMPT_RE.search(buf):
                    return buf.decode("ascii", errors="replace")
                continue
            buf.append(b)
            if PROMPT_RE.search(buf):
                return buf.decode("ascii", errors="replace")
        raise TimeoutError(f"Timed out waiting for CP/M prompt; got: {buf!r}")

    def ensure_prompt(self, timeout: float = 5.0) -> None:
        self.transport.flush_input()
        self.transport.write(b"\r")
        self.wait_prompt(timeout=timeout)

    def run_command(self, cmd: str, timeout: float = 30.0) -> str:
        self.ensure_prompt()
        self.transport.write((cmd + "\r").encode("ascii"))
        return self.wait_prompt(timeout=timeout)

    def type_ascii_file(self, local_path: Path, remote_name: str, line_delay: float = 0.02) -> None:
        """Send an ASCII file to CP/M using `PIP <remote_name>=CON:`."""
        lines = local_path.read_text(encoding="ascii").splitlines()
        self.ensure_prompt()
        self.transport.write(f"PIP {remote_name}=CON:\r".encode("ascii"))
        time.sleep(0.3)
        self.transport.flush_input()

        for line in lines:
            self.transport.write((line + "\r\n").encode("ascii"))
            time.sleep(line_delay)
            self.transport.flush_input()

        self.transport.write(bytes([CTRL_Z]))
        self.wait_prompt(timeout=15.0)


def main() -> None:
    parser = argparse.ArgumentParser(description="eZ80F91 CP/M 2.2 serial transfer utility")
    parser.add_argument("-p", "--port", default="/dev/ttyUSB0", help="Serial device")
    parser.add_argument("-b", "--baud", type=int, default=115200, help="Baud rate")

    sub = parser.add_subparsers(dest="subcmd", required=True)

    p_cmd = sub.add_parser("cmd", help="Run a CP/M command and print output")
    p_cmd.add_argument("command", help="CP/M command string")

    p_type = sub.add_parser("type-file", help="Send ASCII file via PIP <remote>=CON:")
    p_type.add_argument("local_file", type=Path)
    p_type.add_argument("remote_file")

    p_send = sub.add_parser("send", help="Send file via XMODEM Checksum")
    p_send.add_argument("local_file", type=Path)
    p_send.add_argument("--remote", help="Target CP/M filename (default: local filename)")

    p_recv = sub.add_parser("recv", help="Receive file via XMODEM Checksum")
    p_recv.add_argument("local_file", type=Path)
    p_recv.add_argument("--remote", help="Source CP/M filename (default: local filename)")

    args = parser.parse_args()

    with LinuxSerialPort(args.port, args.baud) as port:
        console = CpmConsole(port)
        xm = XmodemProtocol()

        if args.subcmd == "cmd":
            print(console.run_command(args.command), end="")
        elif args.subcmd == "type-file":
            console.type_ascii_file(args.local_file, args.remote_file)
            print(f"Sent {args.local_file} -> {args.remote_file}")
        elif args.subcmd == "send":
            remote = (args.remote or args.local_file.name).upper()
            payload = args.local_file.read_bytes()
            console.ensure_prompt()
            port.write(f"XMODEM R {remote}\r".encode("ascii"))
            blocks = xm.send(port, payload)
            console.wait_prompt(timeout=10.0)
            print(f"Sent {args.local_file} -> {remote} ({blocks} blocks, {len(payload)} bytes)")
        elif args.subcmd == "recv":
            remote = (args.remote or args.local_file.name).upper()
            console.ensure_prompt()
            port.write(f"XMODEM S {remote}\r".encode("ascii"))
            time.sleep(0.35)
            port.flush_input()
            data = xm.recv(port)
            console.wait_prompt(timeout=10.0)
            args.local_file.write_bytes(data)
            print(f"Received {remote} -> {args.local_file} ({len(data)} bytes)")


if __name__ == "__main__":
    try:
        main()
    except (OSError, TimeoutError, XmodemError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        sys.exit(1)
