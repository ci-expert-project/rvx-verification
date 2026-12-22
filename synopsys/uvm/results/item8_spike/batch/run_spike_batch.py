
#!/usr/bin/env python3

import argparse
import csv
import subprocess
from pathlib import Path

SPIKE_DEFAULT = Path.home() / "tools/riscv/bin/spike"
MEMORY_SIZE = 0x200000

COMMANDS = """until mem 1000 1
dump
quit
"""


def read_word(data, address):
    import struct
    return struct.unpack_from("<I", data, address)[0]


def run_test(spike, elf, output, timeout):
    name = elf.stem
    run_dir = output / name
    run_dir.mkdir(parents=True, exist_ok=True)

    commands = run_dir / "spike_commands.txt"
    commands.write_text(COMMANDS)

    log = run_dir / "spike.log"

    cmd = [
        str(spike),
        "--isa=rv32i",
        "--no-dm",
        "--disable-dtb",
        "-m0:0x200000",
        "--pc=0",
        "-d",
        "--debug-cmd=" + str(commands.resolve()),
        str(elf.resolve())
    ]

    result = {
        "test": name,
        "status": "",
        "returncode": "",
        "marker": "",
        "start": "",
        "end": "",
        "signature_words": "",
        "dump": ""
    }

    try:
        with log.open("w") as logfile:
            process = subprocess.run(
                cmd,
                cwd=str(run_dir),
                stdout=logfile,
                stderr=subprocess.STDOUT,
                timeout=timeout
            )

        result["returncode"] = process.returncode

        dump = run_dir / "mem.0x0.bin"

        if process.returncode != 0:
            result["status"] = "EXECUTION_ERROR"

        elif not dump.exists():
            result["status"] = "NO_MEMORY_DUMP"

        elif dump.stat().st_size != MEMORY_SIZE:
            result["status"] = "INVALID_DUMP_SIZE"

        else:
            data = dump.read_bytes()

            marker = read_word(data, 0x1000)
            start = read_word(data, 0x1FFC)
            end = read_word(data, 0x1FF8)

            result["marker"] = "0x%08X" % marker
            result["start"] = "0x%08X" % start
            result["end"] = "0x%08X" % end
            result["dump"] = str(dump.relative_to(output))

            if marker != 1:
                result["status"] = "MARKER_NOT_REACHED"

            elif (
                start % 4 != 0
                or end % 4 != 0
                or start >= end
                or end > len(data)
            ):
                result["status"] = "INVALID_SIGNATURE_POINTERS"

            else:
                result["signature_words"] = (end - start) // 4
                result["status"] = "EXECUTION_PASS"

    except subprocess.TimeoutExpired:
        result["status"] = "TIMEOUT"

    except Exception as error:
        result["status"] = "EXECUTION_ERROR: " + str(error)

    print(
        "[%s] %-25s marker=%s words=%s"
        % (
            result["status"],
            name,
            result["marker"],
            result["signature_words"]
        ),
        flush=True
    )

    return result


def main():
    parser = argparse.ArgumentParser()

    parser.add_argument("--elf-dir", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--report", required=True)
    parser.add_argument("--spike", default=str(SPIKE_DEFAULT))
    parser.add_argument("--timeout", type=int, default=300)

    args = parser.parse_args()

    elf_dir = Path(args.elf_dir).resolve()
    output = Path(args.output).resolve()
    report = Path(args.report).resolve()
    spike = Path(args.spike).resolve()

    if not spike.exists():
        raise SystemExit("Spike executable not found: " + str(spike))

    elfs = sorted(elf_dir.glob("*.elf"))

    if not elfs:
        raise SystemExit("No ELF files found in " + str(elf_dir))

    results = []

    for elf in elfs:
        results.append(
            run_test(spike, elf, output, args.timeout)
        )

    report.parent.mkdir(parents=True, exist_ok=True)

    fields = [
        "test", "status", "returncode", "marker",
        "start", "end", "signature_words", "dump"
    ]

    with report.open("w", newline="") as file:
        writer = csv.DictWriter(
            file,
            fieldnames=fields,
            delimiter="\t"
        )
        writer.writeheader()
        writer.writerows(results)

    print("\n=== SPIKE BATCH SUMMARY ===")
    print("Total:", len(results))

    for status in sorted(set(r["status"] for r in results)):
        count = sum(1 for r in results if r["status"] == status)
        print("%-30s %d" % (status, count))

    print("Report:", report)


if __name__ == "__main__":
    main()

