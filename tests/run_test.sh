#!/usr/bin/env bash
set -euo pipefail

# 1. --version
ver=$(./build/liveasm --version)
expected=$(sed -n 's/^version = "\(.*\)"$/\1/p' asmr.toml)
test -n "$expected"
echo "$ver" | grep -Fq "liveasm $expected"

# 2. One-shot -e evaluation (in-process JIT execution!)
out1=$(./build/liveasm -e 'movq $40, %rax; addq $2, %rax')
echo "$out1" | grep -q "rax = 0x000000000000002a (42)"

# 3. Unsigned limits and byte order in both radix formats.
./build/liveasm -e 'xorq %rax, %rax' | grep -Fxq "rax = 0x0000000000000000 (0)"
./build/liveasm -e 'movq $-1, %rax' | grep -Fxq "rax = 0xffffffffffffffff (18446744073709551615)"
./build/liveasm -e 'movabsq $0x0102030405060708, %rax' | grep -Fxq "rax = 0x0102030405060708 (72623859790382856)"

# 4. Persistent REPL state across multiple lines + :regs + :reset + :quit
out2=$(printf 'movq $10, %%rax\nimulq $4, %%rax\naddq $2, %%rax\nmovq $99, %%rbx\n:regs\n:reset\n:regs\n:quit\n' | ./build/liveasm)
echo "$out2" | grep -q "rax = 0x000000000000002a (42)"
echo "$out2" | grep -q "rbx = 0x0000000000000063 (99)"

echo "liveasm tests passed!"
