"""Unit tests for XMODEM Checksum protocol in src/cpm_xfer.py."""

from __future__ import annotations

from collections import deque
import threading
from typing import Deque, Optional

import pytest

from cpm_xfer import ACK, BLOCK_SIZE, CAN, CTRL_Z, NAK, SOH, XmodemError, XmodemProtocol


class LoopbackTransport:
    """In-memory bidirectional byte pipe for testing XMODEM sender/receiver."""

    def __init__(
        self,
        rx_q: Deque[int],
        tx_q: Deque[int],
        cond: threading.Condition,
        corrupt_once_at_tx_byte: Optional[int] = None,
        drop_ack_once: bool = False,
    ) -> None:
        self.rx_q = rx_q
        self.tx_q = tx_q
        self.cond = cond
        self.corrupt_once_at_tx_byte = corrupt_once_at_tx_byte
        self.drop_ack_once = drop_ack_once
        self.tx_count = 0

    @classmethod
    def pair(
        cls,
        corrupt_sender_byte: Optional[int] = None,
        drop_ack_once: bool = False,
    ) -> tuple["LoopbackTransport", "LoopbackTransport"]:
        q_a_to_b: Deque[int] = deque()
        q_b_to_a: Deque[int] = deque()
        cond = threading.Condition()
        a = cls(q_b_to_a, q_a_to_b, cond, corrupt_once_at_tx_byte=corrupt_sender_byte)
        b = cls(q_a_to_b, q_b_to_a, cond, drop_ack_once=drop_ack_once)
        return a, b

    def read_byte(self, timeout: float = 1.0) -> Optional[int]:
        with self.cond:
            if not self.rx_q:
                self.cond.wait(timeout=timeout)
            if not self.rx_q:
                return None
            return self.rx_q.popleft()

    def read_exact(self, count: int, timeout: float = 1.0) -> Optional[bytes]:
        out = bytearray()
        for _ in range(count):
            b = self.read_byte(timeout=timeout)
            if b is None:
                return None
            out.append(b)
        return bytes(out)

    def write(self, data: bytes) -> None:
        with self.cond:
            for b in data:
                if self.drop_ack_once and b == ACK:
                    self.drop_ack_once = False
                    continue
                if self.corrupt_once_at_tx_byte is not None and self.tx_count == self.corrupt_once_at_tx_byte:
                    b ^= 0xFF
                    self.corrupt_once_at_tx_byte = None
                self.tx_q.append(b)
                self.tx_count += 1
            self.cond.notify_all()

    def flush_input(self) -> None:
        with self.cond:
            self.rx_q.clear()


def _run_pair(
    payload: bytes,
    corrupt_sender_byte: Optional[int] = None,
    drop_ack_once: bool = False,
) -> tuple[int, bytes]:
    tx_t, rx_t = LoopbackTransport.pair(
        corrupt_sender_byte=corrupt_sender_byte,
        drop_ack_once=drop_ack_once,
    )
    xm = XmodemProtocol(max_retries=5)
    result: dict[str, object] = {}

    def _recv() -> None:
        result["data"] = xm.recv(rx_t, handshake_timeout=2.0, pkt_timeout=0.5)

    t = threading.Thread(target=_recv)
    t.start()
    blocks = xm.send(tx_t, payload, handshake_timeout=2.0, ack_timeout=0.5)
    t.join(timeout=5.0)
    assert not t.is_alive()
    return blocks, result["data"]  # type: ignore[return-value]


def test_xmodem_exact_128_bytes() -> None:
    payload = bytes(range(128))
    blocks, received = _run_pair(payload)
    assert blocks == 1
    assert received == payload


def test_xmodem_unaligned_pads_with_ctrl_z() -> None:
    payload = b"HELLO CP/M"
    blocks, received = _run_pair(payload)
    assert blocks == 1
    assert received[: len(payload)] == payload
    assert received[len(payload) :] == bytes([CTRL_Z]) * (BLOCK_SIZE - len(payload))


def test_xmodem_empty_payload() -> None:
    blocks, received = _run_pair(b"")
    assert blocks == 1
    assert received == bytes([CTRL_Z]) * BLOCK_SIZE


def test_xmodem_multiblock_binary_special_bytes() -> None:
    payload = bytes([i & 0xFF for i in range(400)])  # includes 0x00, 0x01, 0x04, 0x15, 0x18, 0x7F, 0xFF
    blocks, received = _run_pair(payload)
    assert blocks == 4
    assert received[: len(payload)] == payload


def test_xmodem_checksum_error_recovery() -> None:
    payload = bytes(range(256))
    # Corrupt byte 10 of sender's first packet
    blocks, received = _run_pair(payload, corrupt_sender_byte=10)
    assert blocks == 2
    assert received == payload


def test_xmodem_duplicate_block_on_lost_ack() -> None:
    payload = bytes(range(256))
    blocks, received = _run_pair(payload, drop_ack_once=True)
    assert blocks == 2
    assert received == payload


def test_xmodem_cancel_abort() -> None:
    tx_t, rx_t = LoopbackTransport.pair()
    xm = XmodemProtocol(max_retries=3)
    rx_t.write(bytes([CAN]))
    with pytest.raises(XmodemError, match="cancelled"):
        xm.send(tx_t, b"ABC", handshake_timeout=1.0, ack_timeout=0.5)
