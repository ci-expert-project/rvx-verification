
#!/usr/bin/env python3

import argparse
import csv
import re
import struct
from pathlib import Path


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


def compare_one(row, references, results_dir):
    name = row["test"]
    result = dict(row)

    if row["status"] != "EXECUTION_PASS":
        result["comparison"] = "NOT_EXECUTED"
        result["equal"] = 0
        result["divergent"] = 0
        result["first_mismatch"] = ""
        return result

    ref_path = references / (name + ".reference.hex")

    if not ref_path.exists():
        result["comparison"] = "REFERENCE_MISSING"
        result["equal"] = 0
        result["divergent"] = 0
        result["first_mismatch"] = ""
        return result

    dump_path = Path(row["dump"])
    if not dump_path.is_absolute():
        dump_path = results_dir / dump_path

    if not dump_path.exists():
        result["comparison"] = "DUMP_MISSING"
        result["equal"] = 0
        result["divergent"] = 0
        result["first_mismatch"] = ""
        return result

    data = dump_path.read_bytes()

    start = int(row["start"], 16)
    end = int(row["end"], 16)

    actual = list(struct.unpack(
        "<" + "I" * ((end - start) // 4),
        data[start:end]
    ))

    expected = read_reference(ref_path)

    result["expected_words"] = len(expected)
    result["actual_words"] = len(actual)

    if len(actual) != len(expected):
        result["comparison"] = "SIZE_MISMATCH"
        result["equal"] = 0
        result["divergent"] = abs(len(actual) - len(expected))
        result["first_mismatch"] = ""
        return result

    mismatches = []

    for index, (a, e) in enumerate(zip(actual, expected)):
        if a != e:
            mismatches.append((index, a, e))

    result["equal"] = len(actual) - len(mismatches)
    result["divergent"] = len(mismatches)

    if mismatches:
        index, actual_word, expected_word = mismatches[0]

        result["first_mismatch"] = (
            "%d:actual=0x%08X:expected=0x%08X"
            % (index, actual_word, expected_word)
        )

        result["comparison"] = "SIGNATURE_MISMATCH"
    else:
        result["first_mismatch"] = ""
        result["comparison"] = "PASS"

    return result


def main():
    parser = argparse.ArgumentParser()

    parser.add_argument("--results", required=True)
    parser.add_argument("--references", required=True)
    parser.add_argument("--report", required=True)

    args = parser.parse_args()

    results_path = Path(args.results)
    references = Path(args.references)
    report = Path(args.report)

    with results_path.open() as file:
        rows = list(csv.DictReader(file, delimiter="\t"))

    compared = [
        compare_one(row, references, results_path.resolve().parent)
        for row in rows
    ]

    fields = [
        "test", "status", "comparison",
        "expected_words", "actual_words",
        "equal", "divergent", "first_mismatch",
        "start", "end", "dump"
    ]

    report.parent.mkdir(parents=True, exist_ok=True)

    with report.open("w", newline="") as file:
        writer = csv.DictWriter(
            file,
            fieldnames=fields,
            delimiter="\t",
            extrasaction="ignore"
        )
        writer.writeheader()
        writer.writerows(compared)

    passed = sum(
        1 for row in compared
        if row["comparison"] == "PASS"
    )

    mismatched = sum(
        1 for row in compared
        if row["comparison"] == "SIGNATURE_MISMATCH"
    )

    print("\n=== SIGNATURE COMPARISON ===")
    print("Total:", len(compared))
    print("PASS:", passed)
    print("SIGNATURE_MISMATCH:", mismatched)

    for row in compared:
        print(
            "[%s] %s equal=%s divergent=%s"
            % (
                row["comparison"],
                row["test"],
                row["equal"],
                row["divergent"]
            )
        )

    print("\nReport:", report)


if __name__ == "__main__":
    main()

