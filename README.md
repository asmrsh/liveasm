# `liveasm`

<!-- readmeter:views -->
![README](https://github.com/LIghtJUNction/gh-readmeter/releases/download/portfolio-readmeters/repo-1479941433.gif)![README views (estimated)](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fapi.github.com%2Frepos%2FLIghtJUNction%2Fgh-readmeter%2Freleases%2Fassets%2F872175410&query=%24.download_count&label=README%20%E6%9F%A5%E7%9C%8B%E6%AC%A1%E6%95%B0%EF%BC%88%E4%BC%B0%E7%AE%97%EF%BC%89&style=flat-square&labelColor=24292f&color=087f70)
<!-- /readmeter:views -->

Pure x86_64 Linux GAS assembly **live REPL & in-process JIT instruction evaluator** (`kind = "bin"`, zero libc, powered by [`jit`](https://github.com/asmrsh/jit)).

## Features

- **In-Process W^X Execution**: Assembles x86_64 GAS instructions on the fly and runs the raw machine code in-process inside a `jit` W^X buffer (`PROT_READ | PROT_EXEC`).
- **Persistent Register State**: `rax`, `rbx`, `rcx`, `rdx`, `rsi`, `rdi`, `r8`–`r11` persist across REPL lines!
- **REPL Commands**: `:regs` (dump all registers), `:reset` (zero all registers), `:quit` / EOF.
- **One-Shot Eval**: `liveasm -e "movq \$40, %rax; addq \$2, %rax"`.

## Install & Run

```sh
asmr x liveasm -e 'movq $40, %rax; addq $2, %rax'
# or interactive REPL:
asmr install liveasm && liveasm
```

To build from source, use ASMR 0.10 or later. Run `asmr sync` to restore the JIT and memory exports and GAS macros in `asmr.reuse.lock`, then run `asmr build`.

## Documentation

[Project documentation](https://asmrsh.github.io/liveasm/) is generated from the package manifest and assembly source. Run `asmr docs` to open the same reference locally.
