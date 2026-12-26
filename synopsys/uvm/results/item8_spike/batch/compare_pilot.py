
#!/usr/bin/env python3

import re
import struct
from pathlib import Path

ROOT = Path("dut/rvx/hardware/tests/core/unit_tests")
REFERENCES = ROOT / "references"

BASE = Path(
    "synopsys/uvm/results/item8_spike/batch/pilot"
)


def read_reference(path):
    words = []

    for line in path.read_text().splitlines():
        line = line.split("//", 1)[0].strip()

        for token in line.split():
            if token.startswith("@"):
                continue

            if re.fullmatch(r"[0-9a-fA-F]{8}", token):
                words.append(int(token, 16))

    return words


def compare(test):
    dump_path = BASE / f"run_{test}" / "mem.0x0.bin"
    ref_path = REFERENCES / f"{test}-01.reference.hex"

    # Testes sem sufixo -01, como add-01 e jal-01.
    if test in ("add", "jal"):
        ref_path = REFERENCES / f"{test}-01.reference.hex"

    memory = dump_path.read_bytes()

    def read_word(address):
        return struct.unpack_from("<I", memory, address)[0]

    start = read_word(0x1FFC)
    end = read_word(0x1FF8)
    marker = read_word(0x1000)

    if marker != 1:
        raise ValueError("Completion marker not detected")

    if start % 4 or end % 4 or start >= end:
        raise ValueError("Invalid signature pointers")

    if end > len(memory):
        raise ValueError("Signature exceeds memory dump")

    actual = list(struct.unpack(
        "<" + "I" * ((end - start) // 4),
        memory[start:end]
    ))

    expected = read_reference(ref_path)

    print(f"\n=== {test}-01 ===")
    print(f"Start: 0x{start:08X}")
    print(f"End:   0x{end:08X}")
    print(f"Words actual:   {len(actual)}")
    print(f"Words expected: {len(expected)}")

    if len(actual) != len(expected):
        print("RESULT: SIZE_MISMATCH")
        return False

    mismatches = []

    for index, (a, e) in enumerate(zip(actual, expected)):
        if a != e:
            mismatches.append((index, a, e))

    for index, actual_word, expected_word in mismatches[:10]:
        print(
            f"Mismatch[{index}]: "
            f"actual=0x{actual_word:08X} "
            f"expected=0x{expected_word:08X}"
        )

    print(f"Equal: {len(actual) - len(mismatches)}")
    print(f"Divergent: {len(mismatches)}")

    if not mismatches:
        print("RESULT: PASS")
        return True

    print("RESULT: SIGNATURE_MISMATCH")
    return False


results = [
    compare("add"),
    compare("jal")
]

print("\n=== SUMMARY ===")
print(f"PASS: {sum(results)}/2")
print(f"FAIL: {2 - sum(results)}")

