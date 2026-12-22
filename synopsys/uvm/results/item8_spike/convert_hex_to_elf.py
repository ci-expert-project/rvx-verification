
#!/usr/bin/env python3

import struct
from pathlib import Path

source = Path("add-01.hex")
output = Path("rvx_add01.elf")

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
            memory[word_address] = int(token, 16)
            word_address += 1

segments = []
addresses = sorted(memory)

start = addresses[0]
previous = start
words = [memory[start]]

for address in addresses[1:]:
    if address != previous + 1:
        segments.append((start * 4, b"".join(
            struct.pack("<I", value) for value in words
        )))
        start = address
        words = []

    words.append(memory[address])
    previous = address

segments.append((start * 4, b"".join(
    struct.pack("<I", value) for value in words
)))

# ELF32, little-endian, RISC-V, executable.
ELF_HEADER_SIZE = 52
PHDR_SIZE = 32
PHDR_COUNT = len(segments)

def align(value, boundary):
    return (value + boundary - 1) & ~(boundary - 1)

# Reserve the ELF header and program-header table.
cursor = align(ELF_HEADER_SIZE + PHDR_SIZE * PHDR_COUNT, 0x1000)

program_headers = []
payloads = []

for address, data in segments:
    cursor = align(cursor, 0x1000)

    flags = 5 if address == 0 else 6  # RX for code, RW for data

    program_headers.append(struct.pack(
        "<IIIIIIII",
        1,              # PT_LOAD
        cursor,         # p_offset
        address,        # p_vaddr
        address,        # p_paddr
        len(data),      # p_filesz
        len(data),      # p_memsz
        flags,          # p_flags
        0x1000          # p_align
    ))

    payloads.append((cursor, data))
    cursor += len(data)

ident = b"\x7fELF" + bytes([
    1,  # ELFCLASS32
    1,  # ELFDATA2LSB
    1,  # EV_CURRENT
    0,  # System V ABI
    0
]) + bytes(7)

header = struct.pack(
    "<16sHHIIIIIHHHHHH",
    ident,
    2,                  # ET_EXEC
    243,                # EM_RISCV
    1,                  # EV_CURRENT
    0,                  # Entry point
    ELF_HEADER_SIZE,    # Program header offset
    0,                  # Section header offset
    0,                  # Flags
    ELF_HEADER_SIZE,
    PHDR_SIZE,
    PHDR_COUNT,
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

output.write_bytes(image)

print("ELF gerado:", output.resolve())
print("Entry point: 0x00000000")
print("Segmentos:")

for address, data in segments:
    print(
        f"  address=0x{address:08x}, "
        f"size={len(data)} bytes, "
        f"words={len(data)//4}"
    )

print("Total de palavras:", len(memory))
print("Total de segmentos:", len(segments))
