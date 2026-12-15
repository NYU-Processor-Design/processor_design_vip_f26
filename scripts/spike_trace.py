#!/usr/bin/env python3
"""Turn a Spike --log-commits log (stdin) into the trace the level 3
scoreboard reads (stdout): one retired instruction per line, eight hex fields

    pc instr rd rd_val kind addr data size

rd = 0 means no register write (Spike never logs x0). kind: 0 none, 1 load,
2 store. data and size (bytes) are for stores only. The trace stops after the
first store to the verdict address. Exit status 1 if that store never came.
"""
import sys

VERDICT = int(sys.argv[1], 16) if len(sys.argv) > 1 else 0xC0000000


def main():
    for line in sys.stdin:
        f = line.split()
        if len(f) < 5 or f[0] != "core":
            continue
        pc, instr = int(f[3], 16), int(f[4].strip("()"), 16)
        rd = rd_val = kind = addr = data = size = 0
        rest = f[5:]
        if rest and rest[0].startswith("x"):
            rd, rd_val = int(rest[0][1:]), int(rest[1], 16)
            rest = rest[2:]
        if rest and rest[0] == "mem":
            addr = int(rest[1], 16)
            if len(rest) > 2:
                kind, data, size = 2, int(rest[2], 16), (len(rest[2]) - 2) // 2
            else:
                kind = 1
        print(f"{pc:08x} {instr:08x} {rd:02x} {rd_val:08x} {kind:x} {addr:08x} {data:08x} {size:x}")
        if kind == 2 and addr == VERDICT:
            return 0
    print("spike_trace: no verdict store in the log", file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())
