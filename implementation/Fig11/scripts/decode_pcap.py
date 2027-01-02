"""Self-contained Radiotap PCAP payload extractor for Fig. 11 (MCS0, 32-symbol window)."""
from __future__ import annotations

import argparse
import csv
import json
import math
import struct
import time
import zlib
from collections import Counter
from functools import lru_cache
from pathlib import Path

MAC_HEADER_BYTES = 24
PAYLOAD_BYTES = 222
PAYLOAD_HEX_LENGTH = PAYLOAD_BYTES * 2
SERVICE_BITS = 16
NDBPS = 26
NCBPS = 52
INPUT_BITS = 1820
ENCODED_BITS = INPUT_BITS * 2
SYMBOLS = 32

def window_offsets(start_symbol: int = 13, mcs: int = 0) -> tuple[int, int]:
    """Zero-based offsets in MAC body bits and SERVICE+body BCC coded bits."""
    if int(mcs) != 0 or int(start_symbol) != start_symbol or start_symbol < 0:
        raise ValueError("PCAP layout requires MCS0 and a nonnegative integer start symbol")
    direct = int(start_symbol) * NDBPS - SERVICE_BITS - MAC_HEADER_BYTES * 8
    if direct < 0:
        raise ValueError("Tag window begins before the MAC body")
    return direct, 2 * (SERVICE_BITS + direct)

def read_target_packets(path: Path):
    """Read raw Radiotap 802.11 data frames (preserving FCS-failed frames)."""
    with Path(path).open("rb") as stream:
        header = stream.read(24)
        formats = {
            b"\xd4\xc3\xb2\xa1": ("<", 1e6),
            b"\xa1\xb2\xc3\xd4": (">", 1e6),
            b"\x4d\x3c\xb2\xa1": ("<", 1e9),
            b"\xa1\xb2\x3c\x4d": (">", 1e9),
        }
        if len(header) != 24 or header[:4] not in formats:
            raise ValueError("Expected classic PCAP (convert PCAPNG first)")
        endian, scale = formats[header[:4]]
        if struct.unpack(endian + "I", header[20:24])[0] != 127:
            raise ValueError("Expected Radiotap link type 127")
        index = 0
        while record := stream.read(16):
            if len(record) != 16:
                raise ValueError("Truncated PCAP record header")
            sec, fraction, size, original = struct.unpack(endian + "IIII", record)
            data = stream.read(size)
            index += 1
            if len(data) != size:
                raise ValueError("Truncated PCAP packet")
            if size != original or len(data) < 8:
                continue
            radio_len = int.from_bytes(data[2:4], "little")
            frame = data[radio_len:]
            if (
                len(frame) < 24
                or frame[4:10] != bytes.fromhex("aabbccddee01")
                or frame[10:16] != bytes.fromhex("aabbccddee00")
            ):
                continue
            if frame[:2] != b"\x08\x00":
                continue
            present = int.from_bytes(data[4:8], "little")
            offset = 8
            word = present
            while word & (1 << 31):
                if offset + 4 > radio_len:
                    raise ValueError("Truncated Radiotap presence bitmap")
                word = int.from_bytes(data[offset : offset + 4], "little")
                offset += 4
            if present & 1:
                offset = (offset + 7) // 8 * 8 + 8
            if not present & 2 or offset >= radio_len or not (data[offset] & 0x10):
                raise ValueError("Experimental capture must explicitly include FCS")
            if len(frame) < 28:
                continue
            yield dict(
                packet_index=index,
                timestamp=sec + fraction / scale,
                psdu_length=len(frame),
                payload_hex=frame[24:-4].hex(),
                fcs_valid=zlib.crc32(frame[:-4]) == int.from_bytes(frame[-4:], "little"),
            )

def extract_payloads(path: Path, psdu_length: int | None = None, payload_bytes: int = PAYLOAD_BYTES) -> list[str]:
    if psdu_length is not None and int(psdu_length) not in (250, 254):
        raise ValueError("Supported experimental PSDU lengths are 250 and 254")
    return [
        p["payload_hex"][: payload_bytes * 2]
        for p in read_target_packets(path)
        if p["psdu_length"] in (250, 254)
        and (psdu_length is None or p["psdu_length"] == int(psdu_length))
        and len(p["payload_hex"]) >= payload_bytes * 2
    ]

@lru_cache(maxsize=512)
def encode_payload(payload_hex: str) -> list[int]:
    payload = bytes.fromhex(payload_hex[:PAYLOAD_HEX_LENGTH].ljust(PAYLOAD_HEX_LENGTH, "0"))
    bits = [0] * 16
    for value in payload:
        bits.extend((value >> bit) & 1 for bit in range(8))
    bits.extend([0] * 6)
    bits.extend([0] * (INPUT_BITS - len(bits)))
    encoded = [0] * ENCODED_BITS
    state = 0
    for index, value in enumerate(bits):
        d1 = state & 1
        d2 = (state >> 1) & 1
        d4 = (state >> 3) & 1
        d5 = (state >> 4) & 1
        d6 = (state >> 5) & 1
        encoded[2 * index] = (value + d1 + d2 + d4 + d5) & 1
        encoded[2 * index + 1] = (value + d1 + d4 + d5 + d6) & 1
        state = ((value << 5) | (state >> 1)) & 63
    return encoded

def physical_distances(reference: list[int], candidate: list[int], coded_offset: int) -> list[int]:
    distances = []
    for symbol in range(SYMBOLS):
        start = coded_offset + symbol * NCBPS
        distances.append(sum(reference[start + bit] != candidate[start + bit] for bit in range(NCBPS)))
    return distances

def extract(config: str, output: str, modes: str) -> None:
    c = json.loads(Path(config).read_text(encoding="utf-8"))
    truth = c["truth_bits"]
    if not truth or set(truth) - {"0", "1"}:
        raise ValueError("Invalid truth_bits")
    psdu_len = int(c.get("psdu_length", 250))
    if psdu_len not in (250, 254):
        raise ValueError("Fig11 supports PSDU250/254 only")
    if int(c["mcs"]) != 0 or int(c["start_symbol"]) != 13:
        raise ValueError("Fig11 windows require MCS0 and start_symbol=13")
    ref = "".join(Path(c["reference_file"]).read_text(encoding="utf-8").split()).replace(":", "").lower()
    if len(ref) != PAYLOAD_HEX_LENGTH or set(ref) - set("0123456789abcdef"):
        raise ValueError("Reference must contain exactly 222 bytes")
    repetition = int(c["covered_symbols"])
    if repetition < 1 or repetition * len(truth) > 32:
        raise ValueError("Invalid tag coverage")
    method = c["method"]
    if method not in ("R2D",):
        raise ValueError("This figure supports R2D PCAP captures only")
    reference = encode_payload(ref)
    _, offset = window_offsets(int(c["start_symbol"]), int(c["mcs"]))
    width = NCBPS
    threshold_text = str(c.get("threshold") or "").strip()
    threshold = float(threshold_text) if threshold_text else None
    if threshold is not None and (not math.isfinite(threshold) or not 0 <= threshold <= width * repetition):
        raise ValueError("Invalid fixed threshold")
    payloads = extract_payloads(Path(c["file"]), psdu_length=psdu_len)
    if not payloads:
        raise ValueError("PCAP has no matching complete payloads")
    rows = []
    for i, payload in enumerate(payloads, 1):
        repetitions = int(c["timing_repetitions"])
        if repetitions < 1:
            raise ValueError("Invalid timing_repetitions")
        start = time.perf_counter()
        for _ in range(repetitions):
            candidate = encode_payload(payload)
            physical = physical_distances(reference, candidate, coded_offset=offset)
            distances = [sum(physical[k * repetition : (k + 1) * repetition]) for k in range(len(truth))]
            bits = [str(int(distance >= threshold)) for distance in distances] if threshold is not None else []
        elapsed = (time.perf_counter() - start) / repetitions
        decoded = "".join(bits)
        rows.append(
            dict(
                packet_index=i,
                decoded_bits=decoded,
                error_bits=sum(x != y for x, y in zip(truth, decoded)) if threshold is not None else "",
                total_bits=len(truth),
                decode_time_s=elapsed,
                reencoded_distances=" ".join(map(str, distances)),
            )
        )
    with Path(output).open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0]))
        w.writeheader()
        w.writerows(rows)
    vio = sum(int(bit) << k for k, bit in enumerate(truth))
    with Path(modes).open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=["actual_vio", "interface", "payload_hex", "count"])
        w.writeheader()
        for payload, count in Counter(payloads).items():
            w.writerow(dict(actual_vio=f"0x{vio:08X}", interface=c["interface"], payload_hex=payload, count=count))

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("config", nargs="?")
    parser.add_argument("output", nargs="?")
    parser.add_argument("modes", nargs="?")
    args = parser.parse_args()
    if not all([args.config, args.output, args.modes]):
        parser.error("Provide config/output/modes")
    extract(args.config, args.output, args.modes)
