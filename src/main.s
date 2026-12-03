# src/main.s — `liveasm`: Pure x86_64 GAS Live Assembly REPL & JIT Evaluator
# Powered by `jit` (W^X executable memory). Zero libc, strict System V ABI.

.include "asmr-reuse/gas-macros/gas_equ.inc"
.include "asmr-reuse/gas-macros/gas_enum.inc"
gas_enum SYS_, 0, READ, WRITE, OPEN, CLOSE
gas_equ SYS_, "FORK, 57", "EXECVE, 59", "EXIT, 60", "WAIT4, 61", "UNLINK, 87"

.equ O_RDONLY,      0
.equ O_WRONLY_CT,   0x241       # O_WRONLY | O_CREAT | O_TRUNC

.section .rodata
la_ver:       .ascii "liveasm 0.1.0 (x86_64-linux-gas, jit-powered)\n"
.equ la_ver_len, . - la_ver
la_usage:     .ascii "Usage: liveasm [-e '<gas asm>'] [--version] [--help]\n  REPL commands: :regs  :reset  :quit\n"
.equ la_usage_len, . - la_usage
la_flag_e:    .asciz "-e"
la_flag_v1:   .asciz "--version"
la_flag_v2:   .asciz "-V"
la_flag_h1:   .asciz "--help"
la_flag_h2:   .asciz "-h"
la_cmd_regs:  .asciz ":regs"
la_cmd_rst:   .asciz ":reset"
la_cmd_quit:  .asciz ":quit"

la_tmp_s:     .asciz "/tmp/liveasm_tmp.s"
la_tmp_o:     .asciz "/tmp/liveasm_tmp.o"
la_tmp_bin:   .asciz "/tmp/liveasm_tmp.bin"
la_as_path:   .asciz "/usr/bin/as"
la_oc_path:   .asciz "/usr/bin/objcopy"
la_arg_o:     .asciz "-o"
la_arg_Ob:    .asciz "-O"
la_arg_bin:   .asciz "binary"
la_arg_j:     .asciz "-j"
la_arg_text:  .asciz ".text"

la_err_asm:   .ascii "liveasm: assembly failed\n"
.equ la_err_asm_len, . - la_err_asm
la_err_jit:   .ascii "liveasm: jit execution failed\n"
.equ la_err_jit_len, . - la_err_jit
la_nl:        .ascii "\n"
la_eq_hex:    .ascii " = 0x"
.equ la_eq_hex_len, . - la_eq_hex
la_lparen:    .ascii " ("
la_rparen:    .ascii ")\n"
la_hex_chars: .ascii "0123456789abcdef"

la_reg_names:
    .ascii "rax\0rbx\0rcx\0rdx\0rsi\0rdi\0r8 \0r9 \0r10\0r11\0"

la_prologue:
    .ascii ".text\npushq %rbx\npushq %r12\nmovq %rdi, %r12\n"
    .ascii "movq 0(%r12), %rax\nmovq 8(%r12), %rbx\nmovq 16(%r12), %rcx\n"
    .ascii "movq 24(%r12), %rdx\nmovq 32(%r12), %rsi\nmovq 48(%r12), %r8\n"
    .ascii "movq 56(%r12), %r9\nmovq 64(%r12), %r10\nmovq 72(%r12), %r11\n"
    .ascii "movq 40(%r12), %rdi\n"
.equ la_prologue_len, . - la_prologue

la_epilogue:
    .ascii "\nmovq %rax, 0(%r12)\nmovq %rbx, 8(%r12)\nmovq %rcx, 16(%r12)\n"
    .ascii "movq %rdx, 24(%r12)\nmovq %rsi, 32(%r12)\nmovq %rdi, 40(%r12)\n"
    .ascii "movq %r8, 48(%r12)\nmovq %r9, 56(%r12)\nmovq %r10, 64(%r12)\n"
    .ascii "movq %r11, 72(%r12)\npopq %r12\npopq %rbx\nxorq %rax, %rax\nret\n"
.equ la_epilogue_len, . - la_epilogue

.section .bss
.align 8
la_regs:      .skip 80          # 10 * 8B persistent register state
la_line_buf:  .skip 2048
la_code_buf:  .skip 4096
la_num_buf:   .skip 32
la_envp:      .skip 8           # NULL-terminated empty envp

.section .text

liveasm_strlen:
    xorq  %rax, %rax
.Llsl_l:
    cmpb  $0, (%rdi,%rax,1)
    je    .Llsl_d
    incq  %rax
    jmp   .Llsl_l
.Llsl_d:
    ret

liveasm_streq:
    xorq  %rcx, %rcx
.Llse_l:
    movzbl (%rdi,%rcx,1), %eax
    movzbl (%rsi,%rcx,1), %edx
    cmpb  %dl, %al
    jne   .Llse_no
    testb %al, %al
    jz    .Llse_yes
    incq  %rcx
    jmp   .Llse_l
.Llse_yes:
    movq  $1, %rax
    ret
.Llse_no:
    xorq  %rax, %rax
    ret

liveasm_write:
    movq  $SYS_WRITE, %rax
    syscall
    ret

# liveasm_print_u64_hex(rdi=val)
liveasm_print_u64_hex:
    pushq %r12
    movq  %rdi, %r12
    leaq  la_num_buf(%rip), %rsi
    leaq  la_hex_chars(%rip), %r8
    movq  $15, %rcx
.Llph_l:
    movq  %r12, %rax
    andq  $15, %rax
    movzbl (%r8,%rax,1), %edx
    movb  %dl, (%rsi,%rcx,1)
    shrq  $4, %r12
    decq  %rcx
    jns   .Llph_l
    movq  $1, %rdi
    movq  $16, %rdx
    call  liveasm_write
    popq  %r12
    ret

# liveasm_print_u64_dec(rdi=val)
liveasm_print_u64_dec:
    pushq %rbx
    movq  %rdi, %rax
    leaq  la_num_buf(%rip), %r8
    testq %rax, %rax
    jnz   .Llpd_c
    movb  $'0', (%r8)
    movq  $1, %rdx
    jmp   .Llpd_wr
.Llpd_c:
    xorq  %rcx, %rcx
    movq  $10, %rbx
.Llpd_div:
    xorq  %rdx, %rdx
    divq  %rbx
    addb  $'0', %dl
    movb  %dl, (%r8,%rcx,1)
    incq  %rcx
    testq %rax, %rax
    jnz   .Llpd_div
    movq  %rcx, %rdx
    xorq  %r9, %r9
    leaq  -1(%rcx), %r10
.Llpd_rev:
    cmpq  %r10, %r9
    jae   .Llpd_wr
    movb  (%r8,%r9,1), %bl
    movb  (%r8,%r10,1), %r11b
    movb  %r11b, (%r8,%r9,1)
    movb  %bl, (%r8,%r10,1)
    incq  %r9
    decq  %r10
    jmp   .Llpd_rev
.Llpd_wr:
    movq  $1, %rdi
    movq  %r8, %rsi
    call  liveasm_write
    popq  %rbx
    ret

# liveasm_print_reg(rdi=idx 0..9)
liveasm_print_reg:
    pushq %r12
    movq  %rdi, %r12
    leaq  la_reg_names(%rip), %rsi
    leaq  (%rsi,%r12,4), %rsi
    movq  $1, %rdi
    movq  $3, %rdx
    call  liveasm_write

    movq  $1, %rdi
    leaq  la_eq_hex(%rip), %rsi
    movq  $la_eq_hex_len, %rdx
    call  liveasm_write

    leaq  la_regs(%rip), %rax
    movq  (%rax,%r12,8), %rdi
    call  liveasm_print_u64_hex

    movq  $1, %rdi
    leaq  la_lparen(%rip), %rsi
    movq  $2, %rdx
    call  liveasm_write

    leaq  la_regs(%rip), %rax
    movq  (%rax,%r12,8), %rdi
    call  liveasm_print_u64_dec

    movq  $1, %rdi
    leaq  la_rparen(%rip), %rsi
    movq  $2, %rdx
    call  liveasm_write
    popq  %r12
    ret

liveasm_print_all_regs:
    pushq %r12
    xorq  %r12, %r12
.Llpar_l:
    cmpq  $10, %r12
    jae   .Llpar_d
    movq  %r12, %rdi
    call  liveasm_print_reg
    incq  %r12
    jmp   .Llpar_l
.Llpar_d:
    popq  %r12
    ret

# liveasm_run_proc(rdi=path, rsi=argv) -> rax = exit_status (0 = ok)
liveasm_run_proc:
    pushq %rbp
    movq  %rsp, %rbp
    pushq %r12
    pushq %r13
    subq  $16, %rsp             # [rsp] = wait status

    movq  %rdi, %r12
    movq  %rsi, %r13

    movq  $SYS_FORK, %rax
    syscall
    testq %rax, %rax
    js    .Llrp_err
    jnz   .Llrp_parent

    # Child: execve(path, argv, envp)
    movq  $SYS_EXECVE, %rax
    movq  %r12, %rdi
    movq  %r13, %rsi
    leaq  la_envp(%rip), %rdx
    syscall
    movq  $SYS_EXIT, %rax
    movq  $127, %rdi
    syscall

.Llrp_parent:
    movq  %rax, %rdi
    movq  %rsp, %rsi
    xorq  %rdx, %rdx
    xorq  %r10, %r10
    movq  $SYS_WAIT4, %rax
    syscall
    movl  0(%rsp), %eax
    jmp   .Llrp_done

.Llrp_err:
    movq  $-1, %rax
.Llrp_done:
    addq  $16, %rsp
    popq  %r13
    popq  %r12
    popq  %rbp
    ret

# liveasm_eval(rdi=asm_cstr) -> rax = 0 ok, -1 err
liveasm_eval:
    pushq %rbp
    movq  %rsp, %rbp
    pushq %r12
    pushq %r13
    pushq %r14
    subq  $72, %rsp             # [rsp..63] = argv array

    movq  %rdi, %r12            # asm_cstr

    # 1. Write /tmp/liveasm_tmp.s
    movq  $SYS_OPEN, %rax
    leaq  la_tmp_s(%rip), %rdi
    movq  $O_WRONLY_CT, %rsi
    movq  $0644, %rdx
    syscall
    testq %rax, %rax
    js    .Lle_err_asm
    movq  %rax, %r13            # fd

    movq  %r13, %rdi
    leaq  la_prologue(%rip), %rsi
    movq  $la_prologue_len, %rdx
    call  liveasm_write

    movq  %r12, %rdi
    call  liveasm_strlen
    movq  %r13, %rdi
    movq  %r12, %rsi
    movq  %rax, %rdx
    call  liveasm_write

    movq  %r13, %rdi
    leaq  la_epilogue(%rip), %rsi
    movq  $la_epilogue_len, %rdx
    call  liveasm_write

    movq  $SYS_CLOSE, %rax
    movq  %r13, %rdi
    syscall

    # 2. Run /usr/bin/as /tmp/liveasm_tmp.s -o /tmp/liveasm_tmp.o
    leaq  la_as_path(%rip), %rax
    movq  %rax, 0(%rsp)
    leaq  la_tmp_s(%rip), %rax
    movq  %rax, 8(%rsp)
    leaq  la_arg_o(%rip), %rax
    movq  %rax, 16(%rsp)
    leaq  la_tmp_o(%rip), %rax
    movq  %rax, 24(%rsp)
    movq  $0, 32(%rsp)
    leaq  la_as_path(%rip), %rdi
    movq  %rsp, %rsi
    call  liveasm_run_proc
    testq %rax, %rax
    jnz   .Lle_err_asm

    # 3. Run /usr/bin/objcopy -O binary -j .text /tmp/liveasm_tmp.o /tmp/liveasm_tmp.bin
    leaq  la_oc_path(%rip), %rax
    movq  %rax, 0(%rsp)
    leaq  la_arg_Ob(%rip), %rax
    movq  %rax, 8(%rsp)
    leaq  la_arg_bin(%rip), %rax
    movq  %rax, 16(%rsp)
    leaq  la_arg_j(%rip), %rax
    movq  %rax, 24(%rsp)
    leaq  la_arg_text(%rip), %rax
    movq  %rax, 32(%rsp)
    leaq  la_tmp_o(%rip), %rax
    movq  %rax, 40(%rsp)
    leaq  la_tmp_bin(%rip), %rax
    movq  %rax, 48(%rsp)
    movq  $0, 56(%rsp)
    leaq  la_oc_path(%rip), %rdi
    movq  %rsp, %rsi
    call  liveasm_run_proc
    testq %rax, %rax
    jnz   .Lle_err_asm

    # 4. Read raw x86_64 machine code from /tmp/liveasm_tmp.bin
    movq  $SYS_OPEN, %rax
    leaq  la_tmp_bin(%rip), %rdi
    movq  $O_RDONLY, %rsi
    xorq  %rdx, %rdx
    syscall
    testq %rax, %rax
    js    .Lle_err_jit
    movq  %rax, %r13

    movq  $SYS_READ, %rax
    movq  %r13, %rdi
    leaq  la_code_buf(%rip), %rsi
    movq  $4096, %rdx
    syscall
    movq  %rax, %r14            # code_len

    movq  $SYS_CLOSE, %rax
    movq  %r13, %rdi
    syscall

    # Clean up temp files
    movq  $SYS_UNLINK, %rax
    leaq  la_tmp_s(%rip), %rdi
    syscall
    movq  $SYS_UNLINK, %rax
    leaq  la_tmp_o(%rip), %rdi
    syscall
    movq  $SYS_UNLINK, %rax
    leaq  la_tmp_bin(%rip), %rdi
    syscall

    cmpq  $0, %r14
    jle   .Lle_err_jit

    # 5. Load raw machine code into W^X `jit` buffer and execute in-process!
    movq  $4096, %rdi
    call  jit_create
    testq %rax, %rax
    jz    .Lle_err_jit
    movq  %rax, %r13            # jit_buf

    movq  %r13, %rdi
    leaq  la_code_buf(%rip), %rsi
    movq  %r14, %rdx
    call  jit_emit_bytes

    movq  %r13, %rdi
    call  jit_finalize
    testq %rax, %rax
    jz    .Lle_jit_clean

    # Execute JIT function: fn(&la_regs, 0)
    movq  %rax, %rdi
    leaq  la_regs(%rip), %rsi
    xorq  %rdx, %rdx
    call  jit_call2

    movq  %r13, %rdi
    call  jit_destroy

    # Print rax result
    xorq  %rdi, %rdi
    call  liveasm_print_reg
    xorq  %rax, %rax
    jmp   .Lle_done

.Lle_jit_clean:
    movq  %r13, %rdi
    call  jit_destroy
.Lle_err_jit:
    movq  $2, %rdi
    leaq  la_err_jit(%rip), %rsi
    movq  $la_err_jit_len, %rdx
    call  liveasm_write
    movq  $-1, %rax
    jmp   .Lle_done

.Lle_err_asm:
    movq  $2, %rdi
    leaq  la_err_asm(%rip), %rsi
    movq  $la_err_asm_len, %rdx
    call  liveasm_write
    movq  $-1, %rax
.Lle_done:
    addq  $72, %rsp
    popq  %r14
    popq  %r13
    popq  %r12
    popq  %rbp
    ret

# liveasm_read_line(rdi=buf, rsi=max_len) -> rax = len (or -1 on EOF)
liveasm_read_line:
    pushq %r12
    pushq %r13
    pushq %r14
    movq  %rdi, %r12
    movq  %rsi, %r13
    decq  %r13
    xorq  %r14, %r14
.Llrl_loop:
    cmpq  %r13, %r14
    jae   .Llrl_term
    movq  $SYS_READ, %rax
    xorq  %rdi, %rdi
    leaq  (%r12,%r14,1), %rsi
    movq  $1, %rdx
    syscall
    cmpq  $0, %rax
    jle   .Llrl_eof
    movzbl (%r12,%r14,1), %eax
    cmpb  $'\n', %al
    je    .Llrl_term
    cmpb  $'\r', %al
    je    .Llrl_loop
    incq  %r14
    jmp   .Llrl_loop
.Llrl_eof:
    testq %r14, %r14
    jnz   .Llrl_term
    movq  $-1, %rax
    jmp   .Llrl_done
.Llrl_term:
    movb  $0, (%r12,%r14,1)
    movq  %r14, %rax
.Llrl_done:
    popq  %r14
    popq  %r13
    popq  %r12
    ret

.globl _start
_start:
    movq  0(%rsp), %r12         # argc
    leaq  8(%rsp), %r13         # argv
    andq  $-16, %rsp

    cmpq  $2, %r12
    jl    .Lrepl_loop

    movq  8(%r13), %r14         # argv[1]

    movq  %r14, %rdi
    leaq  la_flag_v1(%rip), %rsi
    call  liveasm_streq
    testq %rax, %rax
    jnz   .Lshow_ver

    movq  %r14, %rdi
    leaq  la_flag_v2(%rip), %rsi
    call  liveasm_streq
    testq %rax, %rax
    jnz   .Lshow_ver

    movq  %r14, %rdi
    leaq  la_flag_h1(%rip), %rsi
    call  liveasm_streq
    testq %rax, %rax
    jnz   .Lshow_help

    movq  %r14, %rdi
    leaq  la_flag_h2(%rip), %rsi
    call  liveasm_streq
    testq %rax, %rax
    jnz   .Lshow_help

    movq  %r14, %rdi
    leaq  la_flag_e(%rip), %rsi
    call  liveasm_streq
    testq %rax, %rax
    jz    .Lshow_help

    cmpq  $3, %r12
    jl    .Lshow_help
    movq  16(%r13), %rdi        # argv[2]
    call  liveasm_eval
    testq %rax, %rax
    jnz   .Lexit_err
    jmp   .Lexit_ok

.Lrepl_loop:
    leaq  la_line_buf(%rip), %rdi
    movq  $2048, %rsi
    call  liveasm_read_line
    cmpq  $0, %rax
    jl    .Lexit_ok
    jz    .Lrepl_loop           # skip blank lines

    leaq  la_line_buf(%rip), %rdi
    leaq  la_cmd_quit(%rip), %rsi
    call  liveasm_streq
    testq %rax, %rax
    jnz   .Lexit_ok

    leaq  la_line_buf(%rip), %rdi
    leaq  la_cmd_regs(%rip), %rsi
    call  liveasm_streq
    testq %rax, %rax
    jnz   .Ldo_regs

    leaq  la_line_buf(%rip), %rdi
    leaq  la_cmd_rst(%rip), %rsi
    call  liveasm_streq
    testq %rax, %rax
    jnz   .Ldo_reset

    leaq  la_line_buf(%rip), %rdi
    call  liveasm_eval
    jmp   .Lrepl_loop

.Ldo_regs:
    call  liveasm_print_all_regs
    jmp   .Lrepl_loop

.Ldo_reset:
    leaq  la_regs(%rip), %rdi
    xorq  %rcx, %rcx
.Lrst_l:
    cmpq  $10, %rcx
    jae   .Lrepl_loop
    movq  $0, (%rdi,%rcx,8)
    incq  %rcx
    jmp   .Lrst_l

.Lshow_ver:
    movq  $1, %rdi
    leaq  la_ver(%rip), %rsi
    movq  $la_ver_len, %rdx
    call  liveasm_write
    jmp   .Lexit_ok

.Lshow_help:
    movq  $1, %rdi
    leaq  la_usage(%rip), %rsi
    movq  $la_usage_len, %rdx
    call  liveasm_write

.Lexit_ok:
    movq  $SYS_EXIT, %rax
    xorq  %rdi, %rdi
    syscall

.Lexit_err:
    movq  $SYS_EXIT, %rax
    movq  $1, %rdi
    syscall
