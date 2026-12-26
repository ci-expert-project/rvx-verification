from pathlib import Path
import re

ROOT = Path("dut/rvx/hardware/tests/core/unit_tests")
PROGRAMS = ROOT / "programs"
REFERENCES = ROOT / "references"
MEMORY_SIZE = 0x200000


def analyze_hex(path):
    current_index = 0
    max_end_index = 0
    total_words = 0
    directives = []

    for line in path.read_text(errors="replace").splitlines():
        line = line.split("//", 1)[0].strip()

        if not line:
            continue

        for token in line.split():
            if token.startswith("@"):
                current_index = int(token[1:], 16)
                directives.append(current_index)

            elif re.fullmatch(r"[0-9a-fA-F]{8}", token):
                current_index += 1
                total_words += 1
                max_end_index = max(max_end_index, current_index)

    return total_words, directives, max_end_index


print("=== PREFLIGHT HEX / SPIKE - CORRIGIDO ===")

within = 0
outside = 0

for hex_file in sorted(PROGRAMS.glob("*.hex")):
    words, directives, end_index = analyze_hex(hex_file)
    end_address = end_index * 4

    status = (
        "WITHIN_MEMORY"
        if end_address <= MEMORY_SIZE
        else "CHECK_MEMORY"
    )

    if status == "WITHIN_MEMORY":
        within += 1
    else:
        outside += 1

    ref = REFERENCES / f"{hex_file.stem}.reference.hex"

    print(
        f"{hex_file.stem:25} "
        f"words={words:7} "
        f"end=0x{end_address:08X} "
        f"{status} "
        f"reference={'YES' if ref.exists() else 'NO'}"
    )

print("\n=== RESUMO ===")
print(f"Dentro da memória: {within}")
print(f"Requerem investigação: {outside}")
print(f"Memória Spike: 0x{MEMORY_SIZE:X} bytes")
