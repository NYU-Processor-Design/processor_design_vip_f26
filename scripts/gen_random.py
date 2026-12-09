#!/usr/bin/env python3
"""Random RV32I programs for the level 3 testbench, which checks them instruction by instruction against Spike.

    usage: scripts/gen_random.py --seeds N [--first S] [--steps K] --out DIR    ->  DIR/rand_<seed>.S

Programs give every register a value first, use all 31 registers, often load a corner value (0, 1, -1,
the most positive and most negative) into a source register right before using it, and keep data
accesses aligned inside RAM. They always end: branches go forward, loops run a fixed number of times on
a counter their body doesn't write, and a backward jal/jalr is reached only through a block that then
leaves forward. They avoid what this core does differently from Spike (undefined encodings,
ECALL/EBREAK, I/O loads, unmapped addresses); the directed tests cover those.
"""
import argparse
import os
import random

DATA = 0x10000000           # .data, the random words that loads read, starts at the base of RAM
DATA_WORDS = 512

CORNERS32 = [0, 1, -1, 0x7fffffff, -0x80000000]
CORNERS12 = [0, 1, -1, 2047, -2048]
R_OPS = "add sub sll slt sltu xor srl sra or and".split()
I_OPS = "addi slti sltiu xori ori andi".split()
SHIFTS = "slli srli srai".split()
BRANCHES = "beq bne blt bge bltu bgeu".split()
LOADS = [("lb", 1), ("lh", 2), ("lw", 4), ("lbu", 1), ("lhu", 2)]
STORES = [("sb", 1), ("sh", 2), ("sw", 4)]


def s32(v):
    v &= 0xffffffff
    return v - (1 << 32) if v & 0x80000000 else v


class Gen:
    def __init__(self, seed):
        self.r = random.Random(seed)
        self.lines = []
        self.n = 0

    def label(self):
        self.n += 1
        return f"L{self.n}"

    def emit(self, s):
        self.lines.append("    " + s)

    def place(self, label):
        self.lines.append(f"{label}:")

    def reg(self, avoid=(), zero=0.05):
        if self.r.random() < zero:
            return 0
        return self.r.choice([x for x in range(1, 32) if x not in avoid])

    def val32(self):
        return self.r.choice(CORNERS32) if self.r.random() < 0.5 else self.r.randint(-2**31, 2**31 - 1)

    def imm12(self):
        return self.r.choice(CORNERS12) if self.r.random() < 0.4 else self.r.randint(-2048, 2047)

    def set_reg(self, x, v=None):
        self.emit(f"li x{x}, {s32(self.val32() if v is None else v)}")

    def corner(self, x, avoid):
        """Sometimes give source register x a corner value just before it is used."""
        if x != 0 and x not in avoid and self.r.random() < 0.3:
            self.set_reg(x, self.r.choice(CORNERS32))

    def simple(self, avoid=()):
        """One instruction that falls through, plus any li it needs; never writes a register in avoid."""
        kind = self.r.choices(["r", "i", "shift", "upper", "load", "store", "reseed"],
                              [30, 20, 10, 5, 12, 12, 5])[0]
        rd = self.reg(avoid)
        if kind == "r":
            a, b = self.reg(), self.reg()
            self.corner(a, avoid)
            self.corner(b, avoid)
            self.emit(f"{self.r.choice(R_OPS)} x{rd}, x{a}, x{b}")
        elif kind == "i":
            a = self.reg()
            self.corner(a, avoid)
            self.emit(f"{self.r.choice(I_OPS)} x{rd}, x{a}, {self.imm12()}")
        elif kind == "shift":
            a = self.reg()
            self.corner(a, avoid)
            self.emit(f"{self.r.choice(SHIFTS)} x{rd}, x{a}, {self.r.choice([0, 1, 31, self.r.randint(2, 30)])}")
        elif kind == "upper":
            self.emit(f"{self.r.choice(['lui', 'auipc'])} x{rd}, {self.r.randint(0, 0xfffff)}")
        elif kind in ("load", "store"):
            op, size = self.r.choice(LOADS if kind == "load" else STORES)
            addr = DATA + self.r.randrange(0, DATA_WORDS * 4, size)
            imm = self.imm12()
            base = self.reg(avoid, zero=0)
            self.set_reg(base, addr - imm)
            if kind == "load":
                self.emit(f"{op} x{rd}, {imm}(x{base})")
            else:
                self.emit(f"{op} x{self.reg()}, {imm}(x{base})")
        else:
            self.set_reg(self.reg(avoid, zero=0))

    def branch(self):
        """A forward branch over a few instructions; often with equal operands."""
        a, b = self.reg(), self.reg()
        if self.r.random() < 0.3:
            b = a
        else:
            self.corner(a, ())
            self.corner(b, ())
        end = self.label()
        self.emit(f"{self.r.choice(BRANCHES)} x{a}, x{b}, {end}")
        for _ in range(self.r.randint(0, 3)):
            self.simple()
        self.place(end)

    def loop(self):
        """A loop on a counter counting down from 1-4, ending with any of the six branches.
        Its body never writes the counter, nor the register holding 1 that bgeu compares with."""
        rc = self.reg(zero=0)
        top = self.label()
        avoid = {rc}
        n = self.r.randint(1, 4)
        op = self.r.choice(BRANCHES)
        if op == "beq":                     # taken while the counter is 0: exactly two passes
            n, cond = 1, f"beq x{rc}, x0"
        elif op == "bge":                   # taken while the counter is >= 0
            cond = f"bge x{rc}, x0"
        elif op == "bgeu":                  # taken while the counter is >= 1 (unsigned)
            rl = self.reg(avoid, zero=0)
            avoid.add(rl)
            self.set_reg(rl, 1)
            cond = f"bgeu x{rc}, x{rl}"
        else:
            cond = {"bne": f"bne x{rc}, x0", "blt": f"blt x0, x{rc}", "bltu": f"bltu x0, x{rc}"}[op]
        self.set_reg(rc, n)
        self.place(top)
        for _ in range(self.r.randint(1, 5)):
            self.simple(avoid=avoid)
        self.emit(f"addi x{rc}, x{rc}, -1")
        self.emit(f"{cond}, {top}")

    def jump_to(self, target):
        """jal, or jalr through a register: k plus the register lands on target, sometimes with bit 0 set."""
        rd = self.reg()
        if self.r.random() < 0.5:
            self.emit(f"jal x{rd}, {target}")
        else:
            t = self.reg(zero=0)
            k = self.r.choice([-8, -4, 0, 4, 8])
            self.emit(f"la x{t}, {target} - {k}" if k >= 0 else f"la x{t}, {target} + {-k}")
            self.emit(f"jalr x{rd}, {k + self.r.choice([0, 1])}(x{t})")

    def jump(self):
        end = self.label()
        self.jump_to(end)
        for _ in range(self.r.randint(0, 3)):
            self.simple()
        self.place(end)

    def jump_back(self):
        """Skip a block, jump back into it, then leave it forward."""
        back, mid, out = self.label(), self.label(), self.label()
        self.emit(f"j {mid}")
        self.place(back)
        for _ in range(self.r.randint(0, 2)):
            self.simple()
        self.emit(f"j {out}")
        self.place(mid)
        for _ in range(self.r.randint(0, 2)):
            self.simple()
        self.jump_to(back)
        self.place(out)

    def program(self, steps):
        for x in range(1, 32):
            self.set_reg(x)
        for _ in range(steps):
            step = self.r.choices([self.simple, self.branch, self.loop, self.jump, self.jump_back],
                                  [70, 12, 6, 7, 5])[0]
            step()
        words = [f"0x{self.r.getrandbits(32):08x}" for _ in range(DATA_WORDS)]
        data = [".word " + ", ".join(words[i:i + 8]) for i in range(0, DATA_WORDS, 8)]
        return "\n".join([
            '#include "riscv_test.h"',
            "RVTEST_RV32U",
            "RVTEST_CODE_BEGIN",
            *self.lines,
            "    RVTEST_PASS",
            "RVTEST_CODE_END",
            "    .data",
            "RVTEST_DATA_BEGIN",
            *("    " + d for d in data),
            "RVTEST_DATA_END",
            "",
        ])


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--seeds", type=int, required=True, help="number of programs")
    ap.add_argument("--first", type=int, default=1, help="first seed")
    ap.add_argument("--steps", type=int, default=400, help="random steps per program")
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    for seed in range(args.first, args.first + args.seeds):
        with open(os.path.join(args.out, f"rand_{seed:05d}.S"), "w") as f:
            f.write(Gen(seed).program(args.steps))


if __name__ == "__main__":
    main()
