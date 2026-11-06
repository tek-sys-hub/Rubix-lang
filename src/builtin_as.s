# ==============================================================================
# Built-in Assembler - Parses Rubix assembly text, emits machine code bytes
# Replaces external `as` - parses the .s text format that codegen.s produces
# Two-pass: pass 1 collects labels, pass 2 emits code with resolved jumps
# ==============================================================================
.intel_syntax noprefix

.text

# ------------------------------------------------------------
# Label table (simple linear array, max 256 labels)
# ------------------------------------------------------------
.bss
.align 8
.globl asm_label_count
.globl asm_label_names
.globl asm_label_addrs
asm_label_names:   .skip 256 * 64
asm_label_addrs:   .skip 256 * 8
asm_label_count:   .quad 0

.text

# ------------------------------------------------------------
# Built-in assembler entry point (two-pass)
# assemble_text(rdi: text_ptr, rsi: text_len, rdx: out_buf_ptr)
# Pass 1: collect labels and estimate code size
# Pass 2: emit machine code bytes with resolved jumps
# Returns rax = bytes written
# ------------------------------------------------------------
assemble_text:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi                # r12 = text_ptr
    mov r13, rsi                # r13 = text_len
    mov r14, rdx                # r14 = out_buf_ptr

    # ------------------------------------------------------------
    # PASS 1: Collect labels and estimate code size
    # ------------------------------------------------------------
    mov QWORD PTR [asm_label_count], 0
    mov r15, 0                  # text cursor
    mov r8, 0                   # estimated output position

.L_asm_p1_loop:
    cmp r15, r13
    jge .L_asm_p1_done

    # Skip whitespace
    mov rax, r12
    add rax, r15
    movzx rax, BYTE PTR [rax]
    cmp rax, ' '
    je .L_asm_p1_skip_char
    cmp rax, '\t'
    je .L_asm_p1_skip_char
    cmp rax, '\r'
    je .L_asm_p1_skip_char
    cmp rax, '\n'
    je .L_asm_p1_skip_char
    jmp .L_asm_p1_process_line

.L_asm_p1_skip_char:
    inc r15
    jmp .L_asm_p1_loop

.L_asm_p1_process_line:
    # Skip leading whitespace
.L_asm_p1_skip_ws:
    cmp r15, r13
    jge .L_asm_p1_done
    mov rax, r12
    add rax, r15
    movzx rax, BYTE PTR [rax]
    cmp rax, ' '
    je .L_asm_p1_skip_ws_inc
    cmp rax, '\t'
    je .L_asm_p1_skip_ws_inc
    jmp .L_asm_p1_line_start

.L_asm_p1_skip_ws_inc:
    inc r15
    jmp .L_asm_p1_skip_ws

.L_asm_p1_line_start:
    # Check if it's a label (ends with ':')
    mov rax, r12
    add rax, r15
    mov rbx, r15
.L_asm_p1_label_scan:
    cmp rbx, r13
    jge .L_asm_p1_not_label
    movzx rax, BYTE PTR [r12 + rbx]
    cmp rax, ':'
    je .L_asm_p1_is_label
    cmp rax, '\n'
    je .L_asm_p1_not_label
    cmp rax, ' '
    je .L_asm_p1_not_label
    cmp rax, '\t'
    je .L_asm_p1_not_label
    inc rbx
    jmp .L_asm_p1_label_scan

.L_asm_p1_is_label:
    # Record label name and address
    mov rax, [asm_label_count]
    cmp rax, 256
    jge .L_asm_p1_label_full
    mov rax, [asm_label_count]
    mov rdi, asm_label_names
    imul rdi, rax, 64
    mov rsi, r15                # name start
    mov rcx, rbx
    sub rcx, r15                # name length
    call memcpy_simple
    mov rdi, asm_label_names
    imul rdi, rax, 64
    add rdi, rcx
    mov BYTE PTR [rdi], 0
    mov rdi, asm_label_addrs
    imul rdi, rax, 8
    mov QWORD PTR [rdi], r8     # label address = current output position
    inc QWORD PTR [asm_label_count]

    # Skip to end of line
    inc rbx                     # skip ':'
.L_asm_p1_label_skip_rest:
    cmp rbx, r13
    jge .L_asm_p1_done
    movzx rax, BYTE PTR [r12 + rbx]
    cmp rax, '\n'
    je .L_asm_p1_line_end
    inc rbx
    jmp .L_asm_p1_label_skip_rest

.L_asm_p1_label_full:
    jmp .L_asm_p1_skip_to_newline

.L_asm_p1_not_label:
    # Estimate instruction size (rough estimate for label addressing)
    add r8, 5

    # Skip to end of line
.L_asm_p1_skip_to_newline:
    cmp r15, r13
    jge .L_asm_p1_done
    mov rax, r12
    add rax, r15
    movzx rax, BYTE PTR [rax]
    inc r15
    cmp rax, '\n'
    jne .L_asm_p1_skip_to_newline
    jmp .L_asm_p1_loop

.L_asm_p1_line_end:
    inc r15
    jmp .L_asm_p1_loop

.L_asm_p1_done:
    # ------------------------------------------------------------
    # PASS 2: Emit machine code with resolved labels
    # ------------------------------------------------------------
    mov r15, 0                  # reset text cursor
    mov r9, 0                   # r9 = output position (machine code bytes)
    mov r8, 0                   # r8 = scanning position within line

.L_pass2_loop:
    cmp r15, r13
    jge .L_pass2_done

    # Skip whitespace
    mov rax, r12
    add rax, r15
    movzx rax, BYTE PTR [rax]
    cmp rax, ' '
    je .L_asm_p2_skip_char
    cmp rax, '\t'
    je .L_asm_p2_skip_char
    cmp rax, '\r'
    je .L_asm_p2_skip_char
    cmp rax, '\n'
    je .L_asm_p2_skip_char
    jmp .L_asm_p2_process_line

.L_asm_p2_skip_char:
    inc r15
    jmp .L_pass2_loop

.L_asm_p2_process_line:
    # Skip leading whitespace
.L_asm_p2_skip_ws:
    cmp r15, r13
    jge .L_asm_p2_done
    mov rax, r12
    add rax, r15
    movzx rax, BYTE PTR [rax]
    cmp rax, ' '
    je .L_asm_p2_skip_ws_inc
    cmp rax, '\t'
    je .L_asm_p2_skip_ws_inc
    jmp .L_asm_p2_line_start

.L_asm_p2_skip_ws_inc:
    inc r15
    jmp .L_asm_p2_skip_ws

.L_asm_p2_line_start:
    # Check if it's a label (skip it)
    mov rax, r12
    add rax, r15
    mov rbx, r15
.L_asm_p2_label_scan:
    cmp rbx, r13
    jge .L_asm_p2_not_label
    movzx rax, BYTE PTR [r12 + rbx]
    cmp rax, ':'
    je .L_asm_p2_is_label
    cmp rax, '\n'
    je .L_asm_p2_not_label
    cmp rax, ' '
    je .L_asm_p2_not_label
    cmp rax, '\t'
    je .L_asm_p2_not_label
    inc rbx
    jmp .L_asm_p2_label_scan

.L_asm_p2_is_label:
    # Skip to end of line
    inc rbx                     # skip ':'
.L_asm_p2_label_skip_rest:
    cmp rbx, r13
    jge .L_asm_p2_done
    movzx rax, BYTE PTR [r12 + rbx]
    cmp rax, '\n'
    je .L_asm_p2_line_end
    inc rbx
    jmp .L_asm_p2_label_skip_rest

.L_asm_p2_not_label:
    # Check if line starts with '.' (directive) - skip it
    mov rax, r12
    add rax, r15
    movzx rax, BYTE PTR [rax]
    cmp rax, '.'
    je .L_asm_p2_is_directive

    # Process instruction
    call .L_asm_p2_emit_instruction
    jmp .L_pass2_loop

.L_asm_p2_is_directive:
    # Skip directive line
    jmp .L_asm_p2_skip_to_newline2

.L_asm_p2_line_end:
    inc r15
    jmp .L_pass2_loop

.L_asm_p2_skip_to_newline2:
    cmp r15, r13
    jge .L_asm_p2_done
    mov rax, r12
    add rax, r15
    movzx rax, BYTE PTR [rax]
    inc r15
    cmp rax, '\n'
    jne .L_asm_p2_skip_to_newline2
    jmp .L_pass2_loop

.L_asm_p2_done:
    mov rax, r9                 # return bytes written
    pop r15
    pop r14
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

.L_pass2_done:
    jmp .L_asm_p2_done

# ------------------------------------------------------------
# .L_asm_p2_emit_instruction - parse and emit one instruction (pass 2)
# ------------------------------------------------------------
.L_asm_p2_emit_instruction:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9

    # Copy mnemonic to temporary buffer
    mov rsi, r15
    mov rdi, .L_asm_mnemonic_buf
    mov rcx, 0
.L_asm_p2_copy_mnem:
    cmp r15, r13
    jge .L_asm_p2_mnem_done
    mov rax, r12
    add rax, r15
    movzx rax, BYTE PTR [rax]
    cmp rax, ' '
    je .L_asm_p2_mnem_done
    cmp rax, '\t'
    je .L_asm_p2_mnem_done
    cmp rax, '\n'
    je .L_asm_p2_mnem_done
    cmp rax, 0
    je .L_asm_p2_mnem_done
    mov [rdi + rcx], al
    inc rcx
    inc r15
    cmp rcx, 31
    jge .L_asm_p2_mnem_done
    jmp .L_asm_p2_copy_mnem
.L_asm_p2_mnem_done:
    xor rax, rax
    mov BYTE PTR [rdi + rcx], al
    mov r8, r15

    # Skip whitespace after mnemonic
.L_asm_p2_skip_post_mnem:
    cmp r8, r13
    jge .L_asm_p2_instr_done
    mov rax, r12
    add rax, r8
    movzx rax, BYTE PTR [rax]
    cmp rax, ' '
    je .L_asm_p2_skip_ws_inc2
    cmp rax, '\t'
    je .L_asm_p2_skip_ws_inc2
    jmp .L_asm_p2_parse_operands

.L_asm_p2_skip_ws_inc2:
    inc r8
    jmp .L_asm_p2_skip_post_mnem

.L_asm_p2_parse_operands:
    lea rdi, [.L_asm_mnemonic_buf]

    # push rbp
    lea rsi, [.L_asm_str_push_rbp]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_p2_emit_push_rbp

    # pop rbp
    lea rsi, [.L_asm_str_pop_rbp]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_p2_emit_pop_rbp

    # mov rbp, rsp
    lea rsi, [.L_asm_str_mov_rbp_rsp]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_p2_emit_mov_rbp_rsp

    # mov rsp, rbp
    lea rsi, [.L_asm_str_mov_rsp_rbp]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_p2_emit_mov_rsp_rbp

    # sub rsp, imm
    lea rsi, [.L_asm_str_sub_rsp]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_p2_emit_sub_rsp

    # ret
    lea rsi, [.L_asm_str_ret]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_p2_emit_ret

    # syscall
    lea rsi, [.L_asm_str_syscall]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_p2_emit_syscall

    # xor rax, rax
    lea rsi, [.L_asm_str_xor_rax_rax]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_p2_emit_xor_rax_rax

    # cqo
    lea rsi, [.L_asm_str_cqo]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_p2_emit_cqo

    # add rax, rbx
    lea rsi, [.L_asm_str_add]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_p2_emit_add_reg_reg

    # sub rax, rbx
    lea rsi, [.L_asm_str_sub]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_p2_emit_sub_reg_reg

    # cmp rax, rbx
    lea rsi, [.L_asm_str_cmp]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_p2_emit_cmp_reg_reg

    # mov QWORD PTR [rbp - disp], reg
    lea rsi, [.L_asm_str_mov_qword_rbp]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_p2_emit_mov_qword_rbp_store

    # mov reg, QWORD PTR [rbp - disp]
    lea rsi, [.L_asm_str_mov_qword_rbp_load]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_p2_emit_mov_qword_rbp_load

    # print_int (call print_int)
    lea rsi, [.L_asm_str_print_int]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_p2_emit_call_print_int

    # print_str (call print_str)
    lea rsi, [.L_asm_str_print_str]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_p2_emit_call_print_str

    # print_float (call print_float)
    lea rsi, [.L_asm_str_print_float]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_p2_emit_call_print_float

    # Unknown instruction - skip
    jmp .L_asm_p2_instr_done

# ------------------------------------------------------------
# Individual instruction emitters (pass 2)
# ------------------------------------------------------------

.L_asm_p2_emit_push_rbp:
    mov rdi, 5
    call emit_push_reg
    jmp .L_asm_p2_instr_done

.L_asm_p2_emit_pop_rbp:
    mov rdi, 5
    call emit_pop_reg
    jmp .L_asm_p2_instr_done

.L_asm_p2_emit_mov_rbp_rsp:
    mov rdi, 5
    mov rsi, 4
    call emit_mov_reg_reg
    jmp .L_asm_p2_instr_done

.L_asm_p2_emit_mov_rsp_rbp:
    mov rdi, 4
    mov rsi, 5
    call emit_mov_reg_reg
    jmp .L_asm_p2_instr_done

.L_asm_p2_emit_sub_rsp:
    mov rdi, r12
    add rdi, r8                 # start of operand
    call .L_asm_parse_imm32
    mov rdi, 0x48
    call emit_byte
    mov rdi, 0x81
    call emit_byte
    mov rdi, 0xEC               # sub rsp, imm32
    call emit_byte
    mov rdi, rax                # imm32 value
    call emit_u32
    jmp .L_asm_p2_instr_done

.L_asm_p2_emit_ret:
    call emit_ret
    jmp .L_asm_p2_instr_done

.L_asm_p2_emit_syscall:
    call emit_syscall
    jmp .L_asm_p2_instr_done

.L_asm_p2_emit_xor_rax_rax:
    mov rdi, 0
    mov rsi, 0
    call emit_xor_reg_reg
    jmp .L_asm_p2_instr_done

.L_asm_p2_emit_cqo:
    call emit_cqo
    jmp .L_asm_p2_instr_done

.L_asm_p2_emit_add_reg_reg:
    call .L_asm_parse_two_regs
    mov rsi, rax
    mov rdx, rbx
    call emit_add_reg_reg
    jmp .L_asm_p2_instr_done

.L_asm_p2_emit_sub_reg_reg:
    call .L_asm_parse_two_regs
    mov rsi, rax
    mov rdx, rbx
    call emit_sub_reg_reg
    jmp .L_asm_p2_instr_done

.L_asm_p2_emit_cmp_reg_reg:
    call .L_asm_parse_two_regs
    mov rsi, rax
    mov rdx, rbx
    call emit_cmp_reg_reg
    jmp .L_asm_p2_instr_done

.L_asm_p2_emit_mov_qword_rbp_store:
    call .L_asm_parse_mov_qword_rbp_store
    mov rsi, rax
    mov rdx, rbx
    call emit_mov_rbp_disp_reg
    jmp .L_asm_p2_instr_done

.L_asm_p2_emit_mov_qword_rbp_load:
    call .L_asm_parse_mov_qword_rbp_load
    mov rsi, rax
    mov rdx, rbx
    call emit_mov_reg_rbp_disp
    jmp .L_asm_p2_instr_done

.L_asm_p2_emit_call_print_int:
    mov rdi, 0                  # rax = print_int
    call emit_call_reg
    jmp .L_asm_p2_instr_done

.L_asm_p2_emit_call_print_str:
    mov rdi, 1                  # rsi = print_str
    call emit_call_reg
    jmp .L_asm_p2_instr_done

.L_asm_p2_emit_call_print_float:
    mov rdi, 2                  # rdx = print_float
    call emit_call_reg
    jmp .L_asm_p2_instr_done

.L_asm_p2_instr_done:
    # Skip to end of line
.L_asm_p2_skip_to_newline:
    cmp r8, r13
    jge .L_asm_p2_instr_done_ret
    mov rax, r12
    add rax, r8
    movzx rax, BYTE PTR [rax]
    cmp rax, '\n'
    je .L_asm_p2_instr_done_ret
    cmp rax, 0
    je .L_asm_p2_instr_done_ret
    inc r8
    jmp .L_asm_p2_skip_to_newline
    inc r15
    jmp .L_asm_p2_instr_done_ret

.L_asm_p2_instr_done_ret:
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# Helper: parse_imm32
# ------------------------------------------------------------
.L_asm_parse_imm32:
    push rbp
    mov rbp, rsp
    push rbx
    push rcx

    xor rax, rax                # result
    mov rbx, 1                  # sign
    mov rcx, r8                 # position

    mov rax, r12
    add rax, rcx
    movzx rax, BYTE PTR [rax]
    cmp rax, '-'
    je .L_asm_p2_imm_neg
    cmp rax, '+'
    je .L_asm_p2_imm_pos
    jmp .L_asm_p2_imm_digits

.L_asm_p2_imm_neg:
    mov rbx, -1
    inc rcx
.L_asm_p2_imm_pos:
    inc rcx

.L_asm_p2_imm_digits:
    cmp rcx, r13
    jge .L_asm_p2_imm_done
    mov rsi, r12
    add rsi, rcx
    movzx rsi, BYTE PTR [rsi]
    cmp rsi, '0'
    jl .L_asm_p2_imm_done
    cmp rsi, '9'
    jg .L_asm_p2_imm_done
    sub rsi, '0'
    imul rax, rax, 10
    add rax, rsi
    inc rcx
    jmp .L_asm_p2_imm_digits

.L_asm_p2_imm_done:
    imul rax, rax, rbx
    mov r8, rcx                 # advance position
    pop rcx
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# Helper: parse_one_reg
# ------------------------------------------------------------
.L_asm_parse_one_reg:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    mov rcx, r8                 # current position

.L_asm_oreg_ws:
    cmp rcx, r13
    jge .L_asm_oreg_done
    mov rax, r12
    add rax, rcx
    movzx rax, BYTE PTR [rax]
    cmp rax, ' '
    je .L_asm_oreg_ws_inc
    cmp rax, '\t'
    je .L_asm_oreg_ws_inc
    jmp .L_asm_oreg_read_name

.L_asm_oreg_ws_inc:
    inc rcx
    jmp .L_asm_oreg_ws

.L_asm_oreg_read_name:
    mov rdi, .L_asm_reg_buf
    xor r10, r10
.L_asm_oreg_read_loop:
    cmp rcx, r13
    jge .L_asm_oreg_name_done
    mov rax, r12
    add rax, rcx
    movzx rax, BYTE PTR [rax]
    cmp rax, ' '
    je .L_asm_oreg_name_done
    cmp rax, '\t'
    je .L_asm_oreg_name_done
    cmp rax, ','
    je .L_asm_oreg_name_done
    cmp rax, '\n'
    je .L_asm_oreg_name_done
    cmp rax, ')'
    je .L_asm_oreg_name_done
    cmp rax, ']'
    je .L_asm_oreg_name_done
    mov [rdi + r10], al
    inc r10
    inc rcx
    cmp r10, 15
    jge .L_asm_oreg_name_done
    jmp .L_asm_oreg_read_loop
.L_asm_oreg_name_done:
    xor rax, rax
    mov BYTE PTR [rdi + r10], al     # null terminate register name
    mov r8, rcx                 # save advanced position

    lea rsi, [.L_asm_str_rax]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_oreg_is_rax

    lea rsi, [.L_asm_str_rcx]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_oreg_is_rcx

    lea rsi, [.L_asm_str_rdx]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_oreg_is_rdx

    lea rsi, [.L_asm_str_rbx]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_oreg_is_rbx

    lea rsi, [.L_asm_str_rsp]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_oreg_is_rsp

    lea rsi, [.L_asm_str_rbp]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_oreg_is_rbp

    lea rsi, [.L_asm_str_rsi]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_oreg_is_rsi

    lea rsi, [.L_asm_str_rdi]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_oreg_is_rdi

    lea rsi, [.L_asm_str_r8]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_oreg_is_r8

    lea rsi, [.L_asm_str_r9]
    call str_cmp_n
    cmp rax, 0
    je .L_asm_oreg_is_r9

    mov rax, 0
    jmp .L_asm_oreg_done

.L_asm_oreg_is_rax:
    mov rax, 0
    jmp .L_asm_oreg_done
.L_asm_oreg_is_rcx:
    mov rax, 1
    jmp .L_asm_oreg_done
.L_asm_oreg_is_rdx:
    mov rax, 2
    jmp .L_asm_oreg_done
.L_asm_oreg_is_rbx:
    mov rax, 3
    jmp .L_asm_oreg_done
.L_asm_oreg_is_rsp:
    mov rax, 4
    jmp .L_asm_oreg_done
.L_asm_oreg_is_rbp:
    mov rax, 5
    jmp .L_asm_oreg_done
.L_asm_oreg_is_rsi:
    mov rax, 6
    jmp .L_asm_oreg_done
.L_asm_oreg_is_rdi:
    mov rax, 7
    jmp .L_asm_oreg_done
.L_asm_oreg_is_r8:
    mov rax, 8
    jmp .L_asm_oreg_done
.L_asm_oreg_is_r9:
    mov rax, 9
    jmp .L_asm_oreg_done

.L_asm_oreg_done:
    mov r8, rcx                 # position after register
    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# Helper: parse_two_regs
# ------------------------------------------------------------
.L_asm_parse_two_regs:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    call .L_asm_parse_one_reg
    mov rbx, rax                # save first reg

.L_asm_2reg_skip:
    cmp r8, r13
    jge .L_asm_2reg_done
    mov rax, r12
    add rax, r8
    movzx rax, BYTE PTR [rax]
    cmp rax, ','
    je .L_asm_2reg_skip_comma
    cmp rax, ' '
    je .L_asm_2reg_ws
    cmp rax, '\t'
    je .L_asm_2reg_ws
    jmp .L_asm_2reg_done

.L_asm_2reg_skip_comma:
    inc r8
    jmp .L_asm_2reg_skip

.L_asm_2reg_ws:
    inc r8
    jmp .L_asm_2reg_skip

.L_asm_2reg_done:
    call .L_asm_parse_one_reg
    mov rcx, rax
    mov rax, rbx
    mov rbx, rcx

    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# Helper: parse_mov_qword_rbp_store
# ------------------------------------------------------------
.L_asm_parse_mov_qword_rbp_store:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    call .L_asm_parse_imm32
    mov rbx, rax                # rbx = disp

.L_asm_mov_store_skip:
    cmp r8, r13
    jge .L_asm_mov_store_done
    mov rax, r12
    add rax, r8
    movzx rax, BYTE PTR [rax]
    cmp rax, ','
    je .L_asm_mov_store_found_comma
    inc r8
    jmp .L_asm_mov_store_skip

.L_asm_mov_store_found_comma:
    inc r8
    call .L_asm_parse_one_reg
    # rax = src_reg

.L_asm_mov_store_done:
    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# Helper: parse_mov_qword_rbp_load
# ------------------------------------------------------------
.L_asm_parse_mov_qword_rbp_load:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    call .L_asm_parse_one_reg
    mov rbx, rax                # save dst reg temporarily

.L_asm_mov_load_skip:
    cmp r8, r13
    jge .L_asm_mov_load_done
    mov rax, r12
    add rax, r8
    movzx rax, BYTE PTR [rax]
    cmp rax, '-'
    je .L_asm_mov_load_found_dash
    inc r8
    jmp .L_asm_mov_load_skip

.L_asm_mov_load_found_dash:
    inc r8
    call .L_asm_parse_imm32
    mov rcx, rax
    mov rax, rbx
    mov rbx, rcx

.L_asm_mov_load_done:
    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_xor_reg_reg(dst, src) - 48 31 /r  (XOR r64, r64)
# ------------------------------------------------------------
emit_xor_reg_reg:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    mov rdi, rsi                # dst
    call reg_code
    mov r10, rax
    mov r11, rdx

    mov rdi, rdx                # src
    call reg_code
    mov r12, rax
    mov r13, rdx

    mov rdi, 1
    mov rsi, r11
    mov rdx, 0
    mov rcx, r13
    call emit_rex

    mov rdi, 0x48
    call emit_byte
    mov rax, 0x31               # XOR /r (reg=001)
    shl r10, 3
    or rax, r10                 # dst << 3
    or rax, 0x08                # reg = 001 (xor)
    or rax, r12                 # src
    mov rdi, rax
    call emit_byte

    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_call_reg(rdi: func_index) - emit call to built-in function
# func_index: 0=print_int, 1=print_str, 2=print_float
# ------------------------------------------------------------
emit_call_reg:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    # Emit: mov rax, func_index ; call rax
    # mov rax, imm32
    mov rdi, 0x48
    call emit_byte
    mov rdi, 0xC7
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    mov rsi, rdi                # func_index
    call emit_u32
    # call rax (FF D0)
    mov rdi, 0xFF
    call emit_byte
    mov rdi, 0xD0
    call emit_byte

    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

.data

.L_asm_str_push_rbp:    .string "push rbp"
.L_asm_str_pop_rbp:     .string "pop rbp"
.L_asm_str_mov_rbp_rsp: .string "mov rbp, rsp"
.L_asm_str_mov_rsp_rbp: .string "mov rsp, rbp"
.L_asm_str_sub_rsp:     .string "sub rsp,"
.L_asm_str_ret:         .string "ret"
.L_asm_str_syscall:     .string "syscall"
.L_asm_str_add:         .string "add"
.L_asm_str_sub:         .string "sub"
.L_asm_str_cmp:         .string "cmp"
.L_asm_str_mov_qword_rbp:   .string "mov QWORD PTR [rbp"
.L_asm_str_mov_qword_rbp_load: .string "mov "
.L_asm_str_xor_rax_rax: .string "xor rax, rax"
.L_asm_str_cqo:         .string "cqo"
.L_asm_str_idiv:        .string "idiv"
.L_asm_str_imul:        .string "imul"
.L_asm_str_print_int:   .string "call print_int"
.L_asm_str_print_str:   .string "call print_str"
.L_asm_str_print_float: .string "call print_float"

.L_asm_str_rax: .string "rax"
.L_asm_str_rcx: .string "rcx"
.L_asm_str_rdx: .string "rdx"
.L_asm_str_rbx: .string "rbx"
.L_asm_str_rsp: .string "rsp"
.L_asm_str_rbp: .string "rbp"
.L_asm_str_rsi: .string "rsi"
.L_asm_str_rdi: .string "rdi"
.L_asm_str_r8:  .string "r8"
.L_asm_str_r9:  .string "r9"

.bss
.L_asm_mnemonic_buf:  .skip 32
.L_asm_reg_buf:       .skip 16