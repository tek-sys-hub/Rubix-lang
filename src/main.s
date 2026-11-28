.intel_syntax noprefix

.include "src/constants.s"

.section .bss
.align 16
src_buffer:       .skip SRC_BUF_SIZE
src_len:          .quad 0

.align 16
tokens_buf:       .skip (MAX_TOKENS * TOKEN_SIZE)
tok_count:        .quad 0
cur_tok_idx:      .quad 0
cur_line:         .quad 0

.align 16
out_buffer:       .skip OUT_BUF_SIZE
out_len:          .quad 0

.align 16
rodata_buffer:    .skip RODATA_BUF_SIZE
rodata_len:       .quad 0
str_label_count:  .quad 0
label_counter:    .quad 0

.align 16
symtab_buf:       .skip (MAX_SYMBOLS * SYMBOL_SIZE)
sym_count:        .quad 0
cur_stack_offset: .quad 0
fn_params_buf:    .skip (MAX_PARAMS * 24)
cur_expr_type:    .quad 0
cur_expr_struct_entry: .quad 0
cur_var_struct_entry:  .quad 0
fn_params_extra_buf:   .skip (MAX_PARAMS * 8)

# Dynamic function frame sizing buffers
.align 16
fn_body_buf:      .skip FN_BODY_BUF_SIZE
fn_body_len:      .quad 0
emit_buf_ptr:     .quad 0
emit_len_ptr:     .quad 0
emit_max_size:    .quad 0

# Machine code buffer for built-in assembler output
.align 16
machine_code_buf: .skip OUT_BUF_SIZE

# Scope stack for block scoping
.align 16
scope_stack:      .skip (64 * 16)
scope_depth:      .quad 0
max_stack_offset: .quad 0

# Break/continue label stacks for loop tracking
.align 16
break_label_stack: .skip (64 * 8)
continue_label_stack: .skip (64 * 8)
loop_depth:       .quad 0

# For loop label storage
for_start_label:  .quad 0
for_step_label:   .quad 0
for_end_label:    .quad 0
for_step_start:   .quad 0
for_step_end:     .quad 0

# User defined function tracking
.align 16
user_fn_buf:      .skip (MAX_USER_FNS * 24)
user_fn_count:    .quad 0

# Duplicate main tracking
main_defined:     .quad 0

# Per-function label base
fn_label_base:    .quad 0

# Global label counter
label_ctr:        .quad 0

# Import module tracking
.align 16
imported_files_buf: .skip (MAX_IMPORTS * 256)
imported_count:     .quad 0

# Struct definitions tracking
.align 16
structs_buf:        .skip (MAX_STRUCTS * STRUCT_ENTRY_SIZE)
structs_count:      .quad 0

# DWARF and source file tracking
input_file_path:    .quad 0
last_loc_line:      .quad 0

# CLI Driver Options (Zero External Toolchain Mode)
cli_target_os:      .quad 0     # 1 = linux, 2 = windows, 3 = macos
cli_compile_only:   .quad 0     # 1 = -c (.o)
cli_emit_asm:       .quad 0     # 1 = -S or output ends in .s
cli_output_path:    .quad 0
cli_inputs:         .skip (64 * 8)
cli_input_count:    .quad 0

.section .text
.include "src/strings.s"
.include "src/io.s"
.include "src/codegen.s"
.include "src/symtab.s"
.include "src/structs.s"
.include "src/lexer.s"
.include "src/parser.s"
.include "src/builtin_as.s"
.include "src/asm_emit.s"
.include "src/arm64_runtime.s"
.include "src/elf.s"

.section .text

# check_suffix(rdi: cstr, rsi: suffix_cstr) -> rax = 1 if ends with suffix, else 0
check_suffix:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    push r14
    mov r12, rdi
    mov r13, rsi
    call str_len
    mov r14, rax
    mov rdi, r13
    call str_len
    cmp r14, rax
    jl .Lmain_cs_no
    sub r14, rax
    lea rdi, [r12 + r14]
    mov rsi, rax
    mov rdx, r13
    mov rcx, rax
    call str_cmp_n
    test rax, rax
    jnz .Lmain_cs_no
    mov eax, 1
    jmp .Lmain_cs_done
.Lmain_cs_no:
    xor eax, eax
.Lmain_cs_done:
    pop r14
    pop r13
    pop r12
    mov rsp, rbp
    pop rbp
    ret

# parse_target_name(rdi: cstr) -> sets [cli_target_os]
parse_target_name:
    movzx eax, BYTE PTR [rdi]
    or al, 0x20
    cmp al, 'w'
    je .L_ptn_win
    cmp al, 'm'
    je .L_ptn_mac
    cmp al, 'd'
    je .L_ptn_mac
    cmp al, 'a'
    je .L_ptn_arm64
    mov QWORD PTR [cli_target_os], 1
    ret
.L_ptn_win:
    mov QWORD PTR [cli_target_os], 2
    ret
.L_ptn_mac:
    mov QWORD PTR [cli_target_os], 3
    ret
.L_ptn_arm64:
    mov QWORD PTR [cli_target_os], 4
    ret

.global _start
_start:
    mov r12, [rsp]              # argc
    lea r13, [rsp + 8]          # argv
    cmp r12, 2
    jl .L_usage_err

    mov QWORD PTR [cli_target_os], 1
    mov QWORD PTR [cli_compile_only], 0
    mov QWORD PTR [cli_emit_asm], 0
    mov QWORD PTR [cli_output_path], 0
    mov QWORD PTR [cli_input_count], 0

    mov r14, 1                  # arg index = 1
.L_arg_loop:
    cmp r14, r12
    jge .L_args_done
    mov r15, [r13 + r14 * 8]    # argv[i]
    cmp BYTE PTR [r15], '-'
    jne .L_arg_positional

    # Flags: -c, -S, -g, -o <out>, -t <target>, --target=<target>
    cmp BYTE PTR [r15 + 1], 'c'
    jne .L_chk_S
    cmp BYTE PTR [r15 + 2], 0
    jne .L_chk_S
    mov QWORD PTR [cli_compile_only], 1
    inc r14
    jmp .L_arg_loop

.L_chk_S:
    cmp BYTE PTR [r15 + 1], 'S'
    jne .L_chk_g
    cmp BYTE PTR [r15 + 2], 0
    jne .L_chk_g
    mov QWORD PTR [cli_emit_asm], 1
    inc r14
    jmp .L_arg_loop

.L_chk_g:
    cmp BYTE PTR [r15 + 1], 'g'
    jne .L_chk_o
    inc r14
    jmp .L_arg_loop

.L_chk_o:
    cmp BYTE PTR [r15 + 1], 'o'
    jne .L_chk_t
    cmp BYTE PTR [r15 + 2], 0
    jne .L_chk_t
    inc r14
    cmp r14, r12
    jge .L_usage_err
    mov rax, [r13 + r14 * 8]
    mov [cli_output_path], rax
    inc r14
    jmp .L_arg_loop

.L_chk_t:
    cmp BYTE PTR [r15 + 1], 't'
    jne .L_chk_long_target
    cmp BYTE PTR [r15 + 2], 0
    jne .L_chk_long_target
    inc r14
    cmp r14, r12
    jge .L_usage_err
    mov rdi, [r13 + r14 * 8]
    call parse_target_name
    inc r14
    jmp .L_arg_loop

.L_chk_long_target:
    # Check --target=...
    cmp BYTE PTR [r15 + 1], '-'
    jne .L_skip_unknown_flag
    cmp BYTE PTR [r15 + 2], 't'
    jne .L_skip_unknown_flag
    lea rdi, [r15 + 9]          # after "--target="
    call parse_target_name
.L_skip_unknown_flag:
    inc r14
    jmp .L_arg_loop

.L_arg_positional:
    mov rax, [cli_input_count]
    cmp rax, 64
    jge .L_skip_unknown_flag
    lea rcx, [cli_inputs]
    mov [rcx + rax * 8], r15
    inc QWORD PTR [cli_input_count]
    inc r14
    jmp .L_arg_loop

.L_args_done:
    mov rax, [cli_input_count]
    cmp rax, 0
    je .L_usage_err

    # Backward compatibility: `rubix_compiler input.ix output` (2 positional args where 2nd is not .ix/.o/.s? If .s, it's output asm!)
    cmp QWORD PTR [cli_output_path], 0
    jne .L_have_out_resolved
    cmp rax, 2
    jne .L_chk_default_out
    mov rdi, [cli_inputs + 8]
    lea rsi, [ext_ix]
    call check_suffix
    test eax, eax
    jnz .L_chk_default_out
    mov rdi, [cli_inputs + 8]
    lea rsi, [ext_o]
    call check_suffix
    test eax, eax
    jnz .L_chk_default_out
    # 2nd positional arg is the output path!
    mov rax, [cli_inputs + 8]
    mov [cli_output_path], rax
    mov QWORD PTR [cli_input_count], 1

.L_chk_default_out:
    cmp QWORD PTR [cli_output_path], 0
    jne .L_have_out_resolved
    lea rax, [default_out_file]
    cmp QWORD PTR [cli_compile_only], 1
    jne .L_set_def_out
    lea rax, [default_obj_file]
.L_set_def_out:
    mov [cli_output_path], rax

.L_have_out_resolved:
    # If output ends with ".s", enable assembly text emission mode
    mov rdi, [cli_output_path]
    lea rsi, [ext_s]
    call check_suffix
    test eax, eax
    jz .L_begin_pipeline
    mov QWORD PTR [cli_emit_asm], 1

.L_begin_pipeline:
    call ba_reset
    call a64_reset

    xor r14, r14                # input index = 0
.L_inp_loop:
    cmp r14, [cli_input_count]
    jge .L_inputs_assembled

    lea rcx, [cli_inputs]
    mov r15, [rcx + r14 * 8]    # input path
    mov [input_file_path], r15

    # Dispatch by extension: .o -> elf64_obj_load, .s -> read_file + ba_assemble_append, else .ix -> full compile
    mov rdi, r15
    lea rsi, [ext_o]
    call check_suffix
    test eax, eax
    jnz .L_inp_is_obj

    mov rdi, r15
    lea rsi, [ext_s]
    call check_suffix
    test eax, eax
    jnz .L_inp_is_asm

    # .ix input: load_source_with_imports -> lex_all -> parse_program
    mov rdi, r15
    call load_source_with_imports
    call lex_all

    lea rdi, [out_buffer]
    mov [emit_buf_ptr], rdi
    lea rdi, [out_len]
    mov [emit_len_ptr], rdi
    mov QWORD PTR [emit_max_size], OUT_BUF_SIZE
    mov QWORD PTR [out_len], 0

    call parse_program

    cmp QWORD PTR [cli_emit_asm], 1
    je .L_write_asm_out

    # ARM64 target: machine code bytes already emitted directly, skip text assembler
    cmp QWORD PTR [cli_target_os], 4
    je .L_inp_arm64_done

    lea rdi, [out_buffer]
    mov rsi, [out_len]
    call ba_assemble_append
    jmp .L_inp_next

.L_inp_arm64_done:
    # Copy emitted ARM64 machine code bytes from out_buffer into asm_text_buf
    lea rdi, [asm_text_buf]
    lea rsi, [out_buffer]
    mov rdx, [out_len]
    call memcpy_simple
    mov rax, [out_len]
    mov [asm_text_len], rax
    jmp .L_inp_next

.L_inp_is_asm:
    mov rdi, r15
    call read_file
    lea rdi, [src_buffer]
    mov rsi, [src_len]
    call ba_assemble_append
    jmp .L_inp_next

.L_inp_is_obj:
    mov rdi, r15
    call read_file
    lea rdi, [src_buffer]
    mov rsi, [src_len]
    call elf64_obj_load

.L_inp_next:
    inc r14
    jmp .L_inp_loop

.L_write_asm_out:
    mov rdi, [cli_output_path]
    lea rsi, [out_buffer]
    mov rdx, [out_len]
    call write_file
    jmp .L_exit

.L_inputs_assembled:
    cmp QWORD PTR [cli_compile_only], 1
    je .L_write_obj_out

    mov rax, [cli_target_os]
    cmp rax, 2
    je .L_write_pe_out
    cmp rax, 3
    je .L_write_macho_out
    cmp rax, 4
    je .L_write_arm64_out

    # Default: Linux ELF64 executable
    lea rdi, [machine_code_buf]
    call elf64_write_linked
    mov r12, rax
    jmp .L_write_exec_file

.L_write_arm64_out:
    lea rdi, [machine_code_buf]
    call arm64_elf64_write_linked
    mov r12, rax
    jmp .L_write_exec_file

.L_write_pe_out:
    lea rdi, [machine_code_buf]
    call pe64_write_linked
    mov r12, rax
    jmp .L_write_exec_file

.L_write_macho_out:
    lea rdi, [machine_code_buf]
    call macho64_write_linked
    mov r12, rax

.L_write_exec_file:
    mov rdi, [cli_output_path]
    lea rsi, [machine_code_buf]
    mov rdx, r12
    call write_file

    # chmod +x (0755 = 493) via Linux sys_chmod (90)
    mov rax, 90
    mov rdi, [cli_output_path]
    mov rsi, 493
    syscall
    jmp .L_exit

.L_write_obj_out:
    lea rdi, [machine_code_buf]
    call elf64_obj_write
    mov rdx, rax
    mov rdi, [cli_output_path]
    lea rsi, [machine_code_buf]
    call write_file

.L_exit:
    mov rax, SYS_EXIT
    xor rdi, rdi
    syscall

.L_usage_err:
    lea rdi, [msg_usage]
    call print_err
    mov rax, SYS_EXIT
    mov rdi, 1
    syscall

.section .data
default_out_file:     .string "out"
default_obj_file:     .string "out.o"
ext_ix:               .string ".ix"
ext_s:                .string ".s"
ext_o:                .string ".o"
msg_usage:            .string "Usage: rubix_compiler [-c|-S|-t linux|windows|macos] <input.ix|.s|.o ...> [-o output]\n"
msg_success_compiled: .string "Rubix: successfully compiled -> "
msg_success_end:      .string "\n"
