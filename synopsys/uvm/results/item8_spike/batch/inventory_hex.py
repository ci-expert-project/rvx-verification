
from pathlib import Path
import re

root = Path("dut/rvx/hardware/tests/core/unit_tests")
programs = root / "programs"
references = root / "references"

hex_files = sorted(programs.glob("*.hex"))
ref_files = sorted(references.glob("*.reference.hex"))

refs = {p.name.replace(".reference.hex", ""): p for p in ref_files}

print("=== INVENTARIO HEX / SPIKE ===")
print(f"Programas encontrados: {len(hex_files)}")
print(f"Referencias encontradas: {len(ref_files)}")

matched = 0
missing = []

for p in hex_files:
    name = p.stem
    ref = refs.get(name)

    text = p.read_text(errors="replace")
    directives = re.findall(r"(?m)^@([0-9a-fA-F]+)", text)
    tokens = re.findall(r"(?<!\S)[0-9a-fA-F]{8}(?!\S)", text)

    if ref:
        matched += 1
        ref_words = len(re.findall(
            r"(?<!\S)[0-9a-fA-F]{8}(?!\S)",
            ref.read_text(errors="replace")
        ))
        ref_status = f"OK ({ref_words} words)"
    else:
        missing.append(name)
        ref_status = "MISSING"

    print(
        f"{name:30} "
        f"words={len(tokens):5} "
        f"directives={','.join(directives) or '-':20} "
        f"reference={ref_status}"
    )

print("\n=== RESUMO ===")
print(f"Com referencia: {matched}")
print(f"Sem referencia: {len(missing)}")

if missing:
    print("Sem par:", ", ".join(missing))

