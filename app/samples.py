"""Write a small ProTracker module and a VGM chiptune for the self-test. Usage: samples.py <dir>"""
import struct, sys
from pathlib import Path
d = Path(sys.argv[1])
head = b"mana test".ljust(20, b"\0") + b"tone".ljust(22, b"\0") + struct.pack(">HBBHH", 32, 0, 64, 0, 32) + (b"\0" * 22 + struct.pack(">HBBHH", 0, 0, 0, 0, 1)) * 30
rows = b"".join((bytes([0x00 | 428 >> 8, 428 & 255, 0x10, 0]) if r % 8 == 0 else b"\0" * 4) + b"\0" * 12 for r in range(64))
(d / "tracker.mod").write_bytes(head + bytes([1, 127]) + b"\0" * 128 + b"M.K." + rows + bytes([64] * 32 + [192] * 32))
data = bytes([0x50, 0x8E, 0x50, 0x0F, 0x50, 0x90]) + struct.pack("<BH", 0x61, 44100) * 4 + b"\x66"
h = bytearray(64); h[:4] = b"Vgm "; struct.pack_into("<III", h, 4, 64 + len(data) - 4, 0x150, 3579545); struct.pack_into("<I", h, 24, 44100 * 4); struct.pack_into("<I", h, 0x34, 12)
(d / "chip.vgm").write_bytes(bytes(h) + data)
# DSF: two seconds of a 440 Hz tone as one-bit DSD64, from a first-order sigma-delta modulator
import math
rate, total, acc, y, bits = 2822400, 2822400 * 2 // 32768 * 32768, 0.0, 1, bytearray()
for n in range(0, total, 8):
    x, b = .4 * math.sin(2 * math.pi * 440 * n / rate), 0
    for i in range(8):
        acc += x - y; y = 1 if acc >= 0 else -1; b |= (y > 0) << i
    bits.append(b)
fmt = b"fmt " + struct.pack("<QIIIIIIQII", 52, 1, 0, 1, 1, rate, 1, total, 4096, 0)
(d / "dsd.dsf").write_bytes(b"DSD " + struct.pack("<QQQ", 28, 28 + 52 + 12 + len(bits), 0) + fmt + b"data" + struct.pack("<Q", 12 + len(bits)) + bits)
