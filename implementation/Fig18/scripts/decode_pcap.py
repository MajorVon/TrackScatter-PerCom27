"""PCAP payload extraction and tag decoding."""
from __future__ import annotations
import argparse, csv, json, math, subprocess, time, shutil
from pathlib import Path
from collections import Counter
from functools import lru_cache

FILTER = "(wlan.addr == aa:bb:cc:dd:ee:00 || wlan.addr == aa:bb:cc:dd:ee:01) && data.data"

PAYLOAD_HEX_LENGTH = 444

PAYLOAD_BYTES = 222

INPUT_BITS = 1820

ENCODED_BITS = INPUT_BITS * 2

def normalize_payload(text: str, target_len: int = 444) -> str:
    payload = "".join(ch for ch in text.strip() if ch in "0123456789abcdefABCDEF").lower()
    return payload[:target_len] if len(payload) >= target_len else ""

def tshark_payloads(path: Path, tshark: str, target_len: int = 444) -> list[str]:
    command = [
        tshark,
        "-r",
        str(path),
        "-Y",
        FILTER,
        "-T",
        "fields",
        "-e",
        "data.data",
    ]
    result = subprocess.run(command, capture_output=True, text=True, errors="replace")
    if result.returncode != 0:
        raise RuntimeError(f"tshark failed for {path.name}: {result.stderr[-500:]}")
    return [
        payload
        for line in result.stdout.splitlines()
        if (payload := normalize_payload(line, target_len))
    ]

@lru_cache(maxsize=512)
def encode_payload(payload_hex: str) -> list[int]:
    payload = bytes.fromhex(payload_hex[:PAYLOAD_HEX_LENGTH].ljust(PAYLOAD_HEX_LENGTH, "0"))
    bits = [0] * 16
    for value in payload:
        bits.extend((value >> bit) & 1 for bit in range(7, -1, -1))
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

def extract(config, output, modes):
    c = json.loads(Path(config).read_text(encoding="utf-8"))
    if c["method"]=="TwoferScatter":
        return decode_twofer(c,output,modes)
    truth = c["truth_bits"]
    if not truth or set(truth) - {"0", "1"}: raise ValueError("Invalid truth_bits")
    psdu_len = int(c.get("psdu_length", 250))
    expected_hex_len = PAYLOAD_HEX_LENGTH
    ref = normalize_payload(Path(c["reference_file"]).read_text(), expected_hex_len)
    if len(ref) != expected_hex_len: raise ValueError(f"Reference must contain {expected_hex_len//2} bytes")
    repetition = int(c["covered_symbols"])
    if repetition < 1 or repetition * len(truth) > 32: raise ValueError("Invalid tag coverage")
    method = c["method"]
    if method not in ("R2D", "FreeRider"): raise ValueError("PCAP supports R2D/FreeRider")
    reference = encode_payload(ref) if method == "R2D" else [int(x) for b in bytes.fromhex(ref) for x in f"{b:08b}"]
    width, offset = (52, 228) if method == "R2D" else (26, 114)
    threshold = float(c["threshold"])
    if not math.isfinite(threshold) or not 0 <= threshold <= width * repetition: raise ValueError("Invalid fixed threshold")
    payloads = tshark_payloads(Path(c["file"]), c["tshark"], expected_hex_len)
    if not payloads: raise ValueError("PCAP has no matching complete payloads")
    rows=[]
    for i, payload in enumerate(payloads, 1):
        repetitions=int(c["timing_repetitions"])
        if repetitions < 1: raise ValueError("Invalid timing_repetitions")
        start=time.perf_counter()
        for repeat in range(repetitions):
            candidate=encode_payload(payload) if method == "R2D" else [int(x) for b in bytes.fromhex(payload) for x in f"{b:08b}"]
            bits=[]
            for k in range(len(truth)):
                a=offset+k*width*repetition; b=a+width*repetition
                distance=sum(x != y for x,y in zip(reference[a:b], candidate[a:b]))
                bits.append(str(int(distance >= threshold)))
        elapsed=(time.perf_counter()-start)/repetitions
        decoded="".join(bits)
        rows.append(dict(packet_index=i,decoded_bits=decoded,error_bits=sum(x!=y for x,y in zip(truth,decoded)),total_bits=len(truth),decode_time_s=elapsed))
    with Path(output).open("w",newline="",encoding="utf-8") as f:
        w=csv.DictWriter(f,fieldnames=list(rows[0])); w.writeheader(); w.writerows(rows)
    vio=sum(int(bit)<<k for k,bit in enumerate(truth))
    with Path(modes).open("w",newline="",encoding="utf-8") as f:
        w=csv.DictWriter(f,fieldnames=["actual_vio","interface","payload_hex","count"]); w.writeheader()
        for payload,count in Counter(payloads).items(): w.writerow(dict(actual_vio=f"0x{vio:08X}",interface=c["interface"],payload_hex=payload,count=count))

def decode_twofer(c,output,modes):
    payloads=tshark_payloads(Path(c["file"]),c["tshark"])
    if not payloads: raise ValueError("No complete target payloads in Twofer PCAP")
    counts=Counter(payloads); main=counts.most_common(1)[0][0]; taglen=len(c["truth_bits"])
    rows=[]
    for index,payload in enumerate(payloads,1):
        accepted=payload==main
        rows.append(dict(packet_index=index,decoded_bits="",error_bits=0 if accepted else 0.5*taglen,total_bits=taglen,decode_time_s=0.0,main_pattern=int(accepted)))
    with Path(output).open("w",newline="",encoding="utf-8") as f:
        w=csv.DictWriter(f,fieldnames=list(rows[0]));w.writeheader();w.writerows(rows)
    vio=sum(int(bit)<<k for k,bit in enumerate(c["truth_bits"]))
    with Path(modes).open("w",newline="",encoding="utf-8") as f:
        w=csv.DictWriter(f,fieldnames=["actual_vio","interface","payload_hex","count"]);w.writeheader()
        for payload,count in counts.items():w.writerow(dict(actual_vio=f"0x{vio:08X}",interface=c["interface"],payload_hex=payload,count=count))

if __name__ == "__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("config",nargs="?");parser.add_argument("output",nargs="?");parser.add_argument("modes",nargs="?")
    args=parser.parse_args()
    if not all([args.config,args.output,args.modes]):parser.error("Provide config/output/modes")
    extract(args.config,args.output,args.modes)
