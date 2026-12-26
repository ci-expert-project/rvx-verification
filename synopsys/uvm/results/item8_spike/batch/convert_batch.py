
#!/usr/bin/env python3

import argparse
import struct
import csv
from pathlib import Path

MEMORY_SIZE = 0x200000
ELF_HEADER_SIZE = 52
PHDR_SIZE = 32


def align(value, boundary):
    return (value + boundary - 1) & ~(boundary - 1)


def parse_hex(source):
    memory = {}
    word_address = 0

    for line in source.read_text().splitlines():
        line = line.split("//", 1)[0].strip()

        if not line:
            continue

        for token in line.split():
            if token.startswith("@"):
                word_address = int(token[1:], 16)
            else:
                if len(token) != 8:
                    raise ValueError("Invalid word: " + token)

                if word_address in memory:
                    raise ValueError(
                        "Overlapping address: 0x%08X" % word_address
                    )

                memory[word_address] = int(token, 16)
                word_address += 1

    if not memory:
        raise ValueError("Empty HEX file")

    return memory


def build_segments(memory):
    addresses = sorted(memory)
    segments = []

    start = addresses[0]
    previous = start
    words = [memory[start]]

    for address in addresses[1:]:
        if address != previous + 1:
            data = b"".join(
                struct.pack("<I", value) for value in words
            )
            segments.append((start * 4, data))
            start = address
            words = []

        words.append(memory[address])
        previous = address

    data = b"".join(
        struct.pack("<I", value) for value in words
    )
    segments.append((start * 4, data))

    return segments


def build_elf(segments):
    phdr_count = len(segments)

    cursor = align(
        ELF_HEADER_SIZE + PHDR_SIZE * phdr_count,
        0x1000
    )

    program_headers = []
    payloads = []

    for address, data in segments:
        cursor = align(cursor, 0x1000)

        if address % 0x1000 != cursor % 0x1000:
            raise ValueError(
                "ELF alignment incompatibility at 0x%08X" % address
            )

        flags = 5 if address == 0 else 6

        program_headers.append(struct.pack(
            "<IIIIIIII",
            1,
            cursor,
            address,
            address,
            len(data),
            len(data),
            flags,
            0x1000
        ))

        payloads.append((cursor, data))
        cursor += len(data)

    ident = b"\x7fELF" + bytes([
        1, 1, 1, 0, 0
    ]) + bytes(7)

    header = struct.pack(
        "<16sHHIIIIIHHHHHH",
        ident,
        2,
        243,
        1,
        0,
        ELF_HEADER_SIZE,
        0,
        0,
        ELF_HEADER_SIZE,
        PHDR_SIZE,
        phdr_count,
        40,
        0,
        0
    )

    image = bytearray(cursor)
    image[:ELF_HEADER_SIZE] = header

    offset = ELF_HEADER_SIZE

    for phdr in program_headers:
        image[offset:offset + PHDR_SIZE] = phdr
        offset += PHDR_SIZE

    for file_offset, data in payloads:
        image[file_offset:file_offset + len(data)] = data

    return image


def convert(source, output):
    memory = parse_hex(source)

    max_address = (max(memory) + 1) * 4

    if max_address > MEMORY_SIZE:
        raise ValueError(
            "Memory limit exceeded: 0x%08X" % max_address
        )

    segments = build_segments(memory)
    image = build_elf(segments)

    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(image)

    return {
        "test": source.stem,
        "status": "PASS",
        "words": len(memory),
        "segments": len(segments),
        "end_address": "0x%08X" % max_address,
        "elf": str(output)
    }


def main():
    parser = argparse.ArgumentParser(
        description="Batch HEX to ELF32 RISC-V converter"
    )

    parser.add_argument("--programs", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--report", required=True)

    args = parser.parse_args()

    programs = Path(args.programs)
    output_dir = Path(args.output)
    report = Path(args.report)

    results = []

    for source in sorted(programs.glob("*.hex")):
        destination = output_dir / (source.stem + ".elf")

        try:
            result = convert(source, destination)
            print(
                "[PASS] %-25s words=%7d segments=%d end=%s"
                % (
                    result["test"],
                    result["words"],
                    result["segments"],
                    result["end_address"]
                )
            )

        except Exception as error:
            result = {
                "test": source.stem,
                "status": "ERROR",
                "words": 0,
                "segments": 0,
                "end_address": "",
                "elf": str(destination),
                "error": str(error)
            }

            print("[ERROR] %s: %s" % (source.stem, error))

        results.append(result)

    report.parent.mkdir(parents=True, exist_ok=True)

    fields = [
        "test", "status", "words", "segments",
        "end_address", "elf", "error"
    ]

    with report.open("w", newline="") as file:
        writer = csv.DictWriter(
            file, fieldnames=fields, delimiter="\t"
        )
        writer.writeheader()

        for result in results:
            writer.writerow(result)

    passed = sum(
        1 for result in results
        if result["status"] == "PASS"
    )

    print("\n=== CONVERSION SUMMARY ===")
    print("Total: %d" % len(results))
    print("PASS:  %d" % passed)
    print("ERROR: %d" % (len(results) - passed))
    print("Report:", report)


if __name__ == "__main__":
    main()

