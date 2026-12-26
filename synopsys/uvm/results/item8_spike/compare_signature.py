#!/usr/bin/env python3

import struct
from pathlib import Path

BASE = Path(__file__).resolve().parent

DUMP = BASE / "mem.0x0.bin"
REFERENCE = BASE / "add-01.reference.hex"

START = 0x4010
END = 0x4940
EXPECTED_WORDS = 588

memory = DUMP.read_bytes()
reference = [
    int(line.strip(), 16)
    for line in REFERENCE.read_text().splitlines()
    if line.strip()
]

assert len(reference) == EXPECTED_WORDS
assert len(memory) >= END

start_ptr = struct.unpack_from("<I", memory, 0x1FFC)[0]
end_ptr = struct.unpack_from("<I", memory, 0x1FF8)[0]
marker = struct.unpack_from("<I", memory, 0x1000)[0]

assert start_ptr == START
assert end_ptr == END
assert marker == 1

actual = struct.unpack(
    f"<{EXPECTED_WORDS}I",
    memory[START:END]
)

mismatches = [
    (i, START + 4*i, got, expected)
    for i, (got, expected) in enumerate(zip(actual, reference))
    if got != expected
]

print("========== SPIKE SIGNATURE COMPARISON ==========")
print(f"Start pointer: 0x{start_ptr:08x}")
print(f"End pointer:   0x{end_ptr:08x}")
print(f"Completion:    {marker}")
print(f"Compared:      {len(actual)}")
print(f"Matching:      {len(actual) - len(mismatches)}")
print(f"Mismatches:    {len(mismatches)}")

for index, address, got, expected in mismatches[:20]:
    print(
        f"Word {index}: address=0x{address:08x} "
        f"Spike=0x{got:08x} Reference=0x{expected:08x}"
    )

if mismatches:
    print("RESULT: FAIL")
    raise SystemExit(1)

print("RESULT: PASS")
