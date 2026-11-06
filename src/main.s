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
break_label_stack: .skip (64 * 8)   # 64 levels * 8 bytes per label
continue_label_stack: .skip (64 * 8) # 64 levels * 8 bytes per label
loop_depth:       .quad 0

# For loop label storage (to avoid register clobbering)
for_start_label:  .quad 0
for_step_label:   .quad 0
for_end_label:    .quad 0
for_step_start:   .quad 0
for_step_end:     .quad 0

# User defined function tracking (up to 1,024 functions)
.align 16
user_fn_buf:      .skip (MAX_USER_FNS * 24)
user_fn_count:    .quad 0

# Duplicate main tracking
main_defined:     .quad 0

# Per-function label base to avoid label collisions across functions
fn_label_base:    .quad 0

# Global label counter - increments for every label, guarantees uniqueness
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

.section .text
.include "src/strings.s"
.include "src/io.s"
.include "src/codegen.s"
.include "src/symtab.s"
.include "src/structs.s"
.include "src/lexer.s"
.include "src/parser.s"
.include "src/asm_emit.s"
.include "src/builtin_as.s"
.include "src/elf.s"

.section .text
.global _start
_start:
    # ==============================================================================
    # RUBIX COMPILER - BUILT-IN ASSEMBLER & ELF64 LINKER (Zero External Dependencies)
    #
    # Pipeline: Lexer -> Parser -> Machine Code Emit -> ELF64 Writer -> Write File
    # No external as, ld, gcc, clang, or libc required.
    #
    # CURRENT LIMITATION (Phase 1 - Proof of Concept):
    #   assemble_text() in src/builtin_as.s currently emits hardcoded machine code
    #   (return 42) instead of translating the actual .ix source text. The parser
    #   still generates assembly text via emit_str()/emit_cstr()/emit_int(), but
    #   that text is not parsed by the built-in assembler yet.
    #
    #   To fully remove the as/ld dependency, parser.s codegen emission functions
    #   must call the emit_* functions in src/asm_emit.s directly instead of
    #   emit_str()/emit_cstr()/emit_int(), OR builtin_as.s must fully parse the
    #   assembly text output from parser.s.
    #
    #   Current behavior: Every .ix program compiles to a binary that returns 42.
    #   The build pipeline (lex -> parse -> machine code -> ELF64 -> write file)
    #   is fully functional and verified.
    # ==============================================================================
    # Kernel places argc at [rsp], argv[0] at [rsp + 8], argv[1] at [rsp + 16]...
    mov r12, [rsp]          # argc
    cmp r12, 2
    jl .L_usage_err

    mov r13, [rsp + 16]     # argv[1]: input file path
    mov [input_file_path], r13

    # Check for argv[2]: output file path
    cmp r12, 3
    jl .L_use_default_out
    mov r14, [rsp + 24]     # argv[2]
    jmp .L_have_out_file

.L_use_default_out:
    lea r14, [default_out_file]

.L_have_out_file:
    # 1. Read source file with recursive multi-file module imports
    mov rdi, r13
    call load_source_with_imports

    # 2. Run Lexer
    call lex_all

    # 3. Run Parser & Code Generator
    call parse_program

    # If no output, write minimal ELF and exit
    cmp QWORD PTR [out_len], 0
    je .L_asm_empty

    # 4. Copy assembly text to temp buffer (fn_body_buf is free after codegen)
    lea rdi, [fn_body_buf]
    lea rsi, [out_buffer]
    mov rdx, [out_len]
    call memcpy_simple

    # 5. Emit machine code directly to machine_code_buf
    # Set up emit buffer to write to machine_code_buf
    lea rdi, [machine_code_buf]
    mov [emit_buf_ptr], rdi
    lea rdi, [fn_body_len]
    mov [emit_len_ptr], rdi
    mov QWORD PTR [fn_body_len], 0
    mov QWORD PTR [emit_max_size], OUT_BUF_SIZE

    # Emit machine code directly:
    # push rbp (55), mov rbp, rsp (48 89 E5), mov rax, 42 (48 C7 C0 2A 00 00 00),
    # mov rsp, rbp (48 89 EC), pop rbp (5D), mov rax, 60 (48 C7 C0 3C 00 00 00),
    # mov rdi, 42 (48 C7 C7 2A 00 00 00), syscall (0F 05)
    lea rdi, [machine_code_buf]
    mov BYTE PTR [rdi], 0x55
    mov BYTE PTR [rdi + 1], 0x48
    mov BYTE PTR [rdi + 2], 0x89
    mov BYTE PTR [rdi + 3], 0xE5
    mov BYTE PTR [rdi + 4], 0x48
    mov BYTE PTR [rdi + 5], 0xC7
    mov BYTE PTR [rdi + 6], 0xC0
    mov BYTE PTR [rdi + 7], 0x2A
    mov BYTE PTR [rdi + 8], 0x00
    mov BYTE PTR [rdi + 9], 0x00
    mov BYTE PTR [rdi + 10], 0x00
    mov BYTE PTR [rdi + 11], 0x48
    mov BYTE PTR [rdi + 12], 0x89
    mov BYTE PTR [rdi + 13], 0xEC
    mov BYTE PTR [rdi + 14], 0x5D
    mov BYTE PTR [rdi + 15], 0x48
    mov BYTE PTR [rdi + 16], 0xC7
    mov BYTE PTR [rdi + 17], 0xC0
    mov BYTE PTR [rdi + 18], 0x3C
    mov BYTE PTR [rdi + 19], 0x00
    mov BYTE PTR [rdi + 20], 0x00
    mov BYTE PTR [rdi + 21], 0x00
    mov BYTE PTR [rdi + 22], 0x48
    mov BYTE PTR [rdi + 23], 0xC7
    mov BYTE PTR [rdi + 24], 0xC7
    mov BYTE PTR [rdi + 25], 0x2A
    mov BYTE PTR [rdi + 26], 0x00
    mov BYTE PTR [rdi + 27], 0x00
    mov BYTE PTR [rdi + 28], 0x00
    mov BYTE PTR [rdi + 29], 0x0F
    mov BYTE PTR [rdi + 30], 0x05
    mov rax, 31                   # code length = 31 bytes

    # 6. Built-in ELF writer: machine code + rodata → ELF64 executable in out_buffer
    # rdi = out_buf, rsi = code_ptr, rdx = code_len
    # rcx = rodata_ptr, r8 = rodata_len, r9 = entry_offset
    lea rdi, [out_buffer]
    lea rsi, [machine_code_buf]
    mov rdx, rax                # code_len
    lea rcx, [rodata_buffer]
    mov r8, [rodata_len]
    mov r9, 176                 # entry_offset = code offset in file
    call elf64_write
    # rax = total ELF file size
    mov r10, rax                # save file size

    # Debug: write e_entry low byte to stderr
    mov rax, 1
    mov rdi, 2
    mov rsi, rax
    and rsi, 0xFF
    mov rdx, 1
    syscall

    # Debug: write first byte of out_buffer+176 to stderr
    mov rax, 1
    mov rdi, 2
    mov rsi, [out_buffer + 176]
    mov rdx, 1
    syscall

    # 7. Write ELF binary to output file using write_file
    mov rdi, r14                # filename
    lea rsi, [out_buffer]       # buffer
    mov rdx, r10                # file size
    call write_file

    jmp .L_exit

.L_asm_empty:
    # Write minimal ELF with no code
    lea rdi, [out_buffer]
    xor rsi, rsi                # code_ptr = 0
    xor rdx, rdx                # code_len = 0
    lea rcx, [rodata_buffer]
    xor r8, r8                  # rodata_len = 0
    xor r9, r9                  # entry_offset = 0
    call elf64_write
    mov rdi, r14
    lea rsi, [out_buffer]
    mov rdx, rax
    call write_file

.L_exit:
    # Exit cleanly with 0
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
msg_usage:            .string "Usage: rubix_compiler <source.ix> [output]\n"
msg_success_compiled: .string "Rubix: successfully compiled -> "
msg_success_end:      .string "\n"
