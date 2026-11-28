.intel_syntax noprefix

.text

# Target buffer redirection for dynamic stack allocation
emit_to_out:
    lea rax, [out_buffer]
    mov [emit_buf_ptr], rax
    lea rax, [out_len]
    mov [emit_len_ptr], rax
    mov QWORD PTR [emit_max_size], OUT_BUF_SIZE
    ret

emit_to_fn:
    lea rax, [fn_body_buf]
    mov [emit_buf_ptr], rax
    lea rax, [fn_body_len]
    mov [emit_len_ptr], rax
    mov QWORD PTR [fn_body_len], 0
    mov QWORD PTR [emit_max_size], FN_BODY_BUF_SIZE
    ret

# emit_str(rdi: str_ptr, rsi: len)
emit_str:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13

    mov r12, rdi
    mov r13, rsi

    mov rax, [emit_len_ptr]
    mov rbx, [rax]
    lea rdx, [rbx + r13]
    cmp rdx, [emit_max_size]
    jge .L_emit_overflow

    mov rax, [emit_buf_ptr]
    lea rdi, [rax + rbx]
    mov rsi, r12
    mov rdx, r13
    call memcpy_simple

    mov rax, [emit_len_ptr]
    add [rax], r13

    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

.L_emit_overflow:
    lea rdi, [msg_err_emit_overflow]
    mov rsi, [cur_line]
    call compiler_panic

# emit_cstr(rdi: null-terminated str_ptr)
emit_cstr:
    push rbp
    mov rbp, rsp
    push rdi
    call str_len
    mov rsi, rax
    pop rdi
    call emit_str
    mov rsp, rbp
    pop rbp
    ret

# emit_int(rax: int)
emit_int:
    push rbp
    mov rbp, rsp
    lea rdi, [tmp_emit_num]
    call int_to_str
    mov rsi, rax
    lea rdi, [tmp_emit_num]
    call emit_str
    mov rsp, rbp
    pop rbp
    ret

# emit_nl()
emit_nl:
    push rbp
    mov rbp, rsp
    lea rdi, [str_newline]
    mov rsi, 1
    call emit_str
    mov rsp, rbp
    pop rbp
    ret

# Helper to append to rodata_buffer
rodata_emit_str:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13

    mov r12, rdi
    mov r13, rsi

    mov rbx, [rodata_len]
    lea rax, [rbx + r13]
    cmp rax, RODATA_BUF_SIZE
    jge .L_rodata_overflow

    lea rdi, [rodata_buffer + rbx]
    mov rsi, r12
    mov rdx, r13
    call memcpy_simple

    add [rodata_len], r13

    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

.L_rodata_overflow:
    lea rdi, [msg_err_rodata_overflow]
    mov rsi, [cur_line]
    call compiler_panic

rodata_emit_cstr:
    push rbp
    mov rbp, rsp
    push rdi
    call str_len
    mov rsi, rax
    pop rdi
    call rodata_emit_str
    mov rsp, rbp
    pop rbp
    ret

rodata_emit_int:
    push rbp
    mov rbp, rsp
    lea rdi, [tmp_emit_num]
    call int_to_str
    mov rsi, rax
    lea rdi, [tmp_emit_num]
    call rodata_emit_str
    mov rsp, rbp
    pop rbp
    ret

# rodata_add_str(rdi: str_ptr, rsi: str_len) -> rax: label_id, rdx: actual_len
rodata_add_str:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi
    mov r13, rsi

    inc QWORD PTR [str_label_count]
    mov r14, [str_label_count]

    lea rdi, [str_lc_prefix]
    call rodata_emit_cstr
    mov rax, r14
    call rodata_emit_int
    lea rdi, [str_lc_colon]
    call rodata_emit_cstr

    xor rbx, rbx
    xor r15, r15

.L_rodata_byte_loop:
    cmp rbx, r13
    jge .L_rodata_byte_done

    movzx rax, BYTE PTR [r12 + rbx]
    cmp rax, '\\'
    jne .L_rodata_output_byte
    lea rcx, [rbx + 1]
    cmp rcx, r13
    jge .L_rodata_output_byte
    inc rbx
    movzx rax, BYTE PTR [r12 + rbx]
    cmp rax, 'n'
    je .L_rodata_esc_n
    cmp rax, 't'
    je .L_rodata_esc_t
    cmp rax, 'r'
    je .L_rodata_esc_r
    cmp rax, '0'
    je .L_rodata_esc_0
    cmp rax, '\\'
    je .L_rodata_esc_slash
    cmp rax, '"'
    je .L_rodata_esc_quote
    jmp .L_rodata_output_byte

.L_rodata_esc_n:
    mov rax, 10
    jmp .L_rodata_output_byte
.L_rodata_esc_t:
    mov rax, 9
    jmp .L_rodata_output_byte
.L_rodata_esc_r:
    mov rax, 13
    jmp .L_rodata_output_byte
.L_rodata_esc_0:
    mov rax, 0
    jmp .L_rodata_output_byte
.L_rodata_esc_slash:
    mov rax, '\\'
    jmp .L_rodata_output_byte
.L_rodata_esc_quote:
    mov rax, '"'

.L_rodata_output_byte:
    push rax
    call rodata_emit_int
    lea rdi, [str_comma_space]
    call rodata_emit_cstr
    pop rax
    inc r15
    inc rbx
    jmp .L_rodata_byte_loop

.L_rodata_byte_done:
    lea rdi, [str_zero_nl]
    call rodata_emit_cstr

    mov rax, r14
    mov rdx, r15

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# rodata_add_float(rdi: str_ptr, rsi: str_len) -> rax: label_id
rodata_add_float:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14

    mov r12, rdi
    mov r13, rsi

    inc QWORD PTR [str_label_count]
    mov r14, [str_label_count]

    lea rdi, [str_lc_prefix]
    call rodata_emit_cstr
    mov rax, r14
    call rodata_emit_int
    lea rdi, [str_lc_colon_double]
    call rodata_emit_cstr

    mov rdi, r12
    mov rsi, r13
    call rodata_emit_str

    lea rdi, [str_newline]
    call rodata_emit_cstr

    mov rax, r14
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# rodata_add_neg_float(rdi: str_ptr, rsi: str_len) -> rax: label_id
rodata_add_neg_float:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14

    mov r12, rdi
    mov r13, rsi

    inc QWORD PTR [str_label_count]
    mov r14, [str_label_count]

    lea rdi, [str_lc_prefix]
    call rodata_emit_cstr
    mov rax, r14
    call rodata_emit_int
    lea rdi, [str_lc_colon_double_neg]
    call rodata_emit_cstr

    mov rdi, r12
    mov rsi, r13
    call rodata_emit_str

    lea rdi, [str_newline]
    call rodata_emit_cstr

    mov rax, r14
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# append_rodata_and_runtime()
append_rodata_and_runtime:
    push rbp
    mov rbp, rsp

    cmp QWORD PTR [cli_target_os], 4
    je .L_append_arm64_rodata_and_rt

    mov rax, [rodata_len]
    cmp rax, 0
    je .L_skip_rodata

    lea rdi, [str_sec_rodata]
    call emit_cstr
    lea rdi, [rodata_buffer]
    mov rsi, [rodata_len]
    call emit_str

.L_skip_rodata:
    lea rdi, [str_sec_text]
    call emit_cstr
    lea rdi, [str_runtime_code]
    lea rsi, [str_runtime_code_end]
    sub rsi, rdi
    call emit_str

    mov rsp, rbp
    pop rbp
    ret

.L_append_arm64_rodata_and_rt:
    # Assemble user .rodata (.LC strings & .double constants) into asm_data_buf & asm_syms
    mov rax, [rodata_len]
    test rax, rax
    jz .L_a64_skip_user_rodata

    lea rdi, [str_sec_rodata]
    call str_len
    push rax
    lea rdi, [fn_body_buf]
    lea rsi, [str_sec_rodata]
    mov rdx, rax
    call memcpy_simple
    pop rcx                     # header len

    lea rdi, [fn_body_buf + rcx]
    lea rsi, [rodata_buffer]
    mov rdx, [rodata_len]
    push rcx
    call memcpy_simple
    pop rcx

    lea rdi, [fn_body_buf]
    mov rsi, [rodata_len]
    add rsi, rcx
    call ba_assemble_append

.L_a64_skip_user_rodata:
    # Emit pure AArch64 runtime functions into out_buffer + runtime data/bss
    call emit_arm64_runtime
    mov rsp, rbp
    pop rbp
    ret

.data
str_newline:             .string "\n"
str_lc_prefix:           .string ".LC"
str_lc_colon:            .string ":\n    .byte "
str_lc_colon_double:     .string ":\n    .double "
str_lc_colon_double_neg: .string ":\n    .double -"
str_comma_space:         .string ", "
str_zero_nl:             .string "0\n"
str_sec_rodata:          .string "\n.section .rodata\n"
str_sec_text:            .string "\n.section .text\n"
msg_err_rodata_overflow: .string "Rodata buffer overflow"

str_runtime_code:
.incbin "lib/runtime.s"
str_runtime_code_end:
.byte 0

.bss
tmp_emit_num: .skip 32
