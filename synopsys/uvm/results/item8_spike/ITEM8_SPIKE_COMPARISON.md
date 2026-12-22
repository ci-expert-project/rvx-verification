# Item 8 — Spike Reference Comparison

## 1. Objective

Validate the architectural execution result of the RVX add-01
test using the Spike RISC-V ISA Simulator and compare its final
memory signature against the original reference signature.

## 2. Environment

- Platform: PC1 / Rocky Linux 8.10
- ISA: RV32I
- Simulator: Spike 1.1.1-dev
- Spike source commit: 54903ac
- Compiler: GCC Toolset 14
- Test: add-01
- ELF format: ELF32 little-endian RISC-V
- Memory: 2 MiB starting at address 0x00000000

## 3. Execution

The original add-01.hex memory image was converted into an
ELF32 RISC-V executable.

The ELF contains two loadable segments:

| Segment | Address | Size | Permissions |
|---|---:|---:|---|
| Program | 0x00000000 | 0x3258 | RX |
| Data | 0x00004000 | 0x0940 | RW |

Spike execution options:

- --isa=rv32i
- --no-dm
- --disable-dtb
- -m0:0x200000
- --pc=0

The simulator executed the program until the finalization
marker was written.

## 4. Finalization evidence

The program generated the following memory writes:

| Address | Value | Meaning |
|---|---:|---|
| 0x00001FFC | 0x00004010 | Signature start |
| 0x00001FF8 | 0x00004940 | Signature end |
| 0x00001000 | 0x00000001 | Test completion marker |

The final PC was 0x00003254, executing an infinite loop.

The signature region contains:

(0x4940 - 0x4010) / 4 = 588 words.

## 5. Signature comparison

The physical memory was exported using the Spike interactive
debugger command:

    dump

The resulting 2 MiB memory image was read as little-endian
32-bit words.

The 588 words in the address range [0x4010, 0x4940) were
compared against add-01.reference.hex.

| Metric | Result |
|---|---:|
| Reference words | 588 |
| Spike words | 588 |
| Matching words | 588 |
| Mismatches | 0 |

**Result: PASS**

All 588 words matched the reference signature.

## 6. Conclusion

The add-01 program completed execution under Spike RV32I and
produced a final memory signature identical to the original
reference signature.

This establishes architectural result agreement for this
test case.

## 7. Scope and limitations

This experiment validates the final architectural memory
signature of add-01 against the reference.

It does not constitute cycle-accurate RTL co-simulation,
formal equivalence, or proof of equivalence for the complete
RVX instruction set.

The ELF was generated from the original add-01 memory image.
The comparison therefore validates the execution result
against the supplied reference, not the correctness of the
ELF conversion independently.

Further tests are required before generalizing this result
to the complete RVX test suite.

## 8. Evidence

- spike_add01_dump.log
- spike_add01_commands.txt
- spike_add01_100k.log
- SHA256SUMS.txt

The original ELF, reference HEX and physical memory dump
are retained under:

    $HOME/tools/tests/spike/rvx_add01/
