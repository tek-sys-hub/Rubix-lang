.intel_syntax noprefix

.text

# get_cur_tok_ptr() -> rax
get_cur_tok_ptr:
    mov rax, [cur_tok_idx]
    shl rax, 5              # index * 32
    lea rax, [tokens_buf + rax]
    ret

# advance_token()
advance_token:
    inc QWORD PTR [cur_tok_idx]
    ret

# peek_tok_type(rdi: offset) -> rax: type
peek_tok_type:
    mov rax, [cur_tok_idx]
    add rax, rdi
    cmp rax, [tok_count]
    jge .L_peek_eof
    shl rax, 5
    lea rax, [tokens_buf + rax]
    mov rax, [rax + 0]      # token type
    ret
.L_peek_eof:
    mov rax, TOK_EOF
    ret

# expect_tok(rdi: expected_type, rsi: err_msg)
expect_tok:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi

    call get_cur_tok_ptr
    mov rcx, [rax + 0]      # current type
    cmp rcx, rbx
    jne .L_expect_fail

    call advance_token
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

.L_expect_fail:
    call get_cur_tok_ptr
    mov rsi, [rax + 24]     # current line
    mov rdi, r12            # err_msg
    call compiler_panic

# collect_user_functions()
collect_user_functions:
    push rbp
    mov rbp, rsp
    push rbx
    push r12

    mov QWORD PTR [user_fn_count], 0
    xor rbx, rbx

.L_cuf_loop:
    cmp rbx, [tok_count]
    jge .L_cuf_done

    mov rax, rbx
    shl rax, 5              # index * 32
    lea rax, [tokens_buf + rax]
    cmp QWORD PTR [rax + 0], TOK_FN
    jne .L_cuf_next

    # next token must be ident
    inc rbx
    cmp rbx, [tok_count]
    jge .L_cuf_done

    mov rax, rbx
    shl rax, 5
    lea rax, [tokens_buf + rax]
    cmp QWORD PTR [rax + 0], TOK_IDENT
    jne .L_cuf_next

    # scan ahead from rbx for return type
    mov r10, TYPE_INT       # default return type
    mov r11, rbx            # scan index
.L_cuf_scan_ret:
    inc r11
    cmp r11, [tok_count]
    jge .L_cuf_add_fn
    mov rax, r11
    shl rax, 5
    lea rax, [tokens_buf + rax]
    mov r12, [rax + 0]
    cmp r12, TOK_LBRACE
    je .L_cuf_add_fn
    cmp r12, TOK_COLON
    jne .L_cuf_scan_ret
    # Check if next token is TOK_FLOAT_KW
    inc r11
    cmp r11, [tok_count]
    jge .L_cuf_add_fn
    mov rax, r11
    shl rax, 5
    lea rax, [tokens_buf + rax]
    cmp QWORD PTR [rax + 0], TOK_FLOAT_KW
    jne .L_cuf_add_fn
    mov r10, TYPE_FLOAT

.L_cuf_add_fn:
    # add to user_fn_buf
    mov r8, [user_fn_count]
    cmp r8, MAX_USER_FNS
    jge .L_cuf_done

    lea r8, [r8 + r8*2]
    shl r8, 3               # index * 24
    lea r9, [user_fn_buf + r8]
    mov rax, rbx
    shl rax, 5
    lea rax, [tokens_buf + rax]
    mov rcx, [rax + 8]      # name_ptr
    mov rdx, [rax + 16]     # name_len
    mov [r9 + 0], rcx
    mov [r9 + 8], rdx
    mov [r9 + 16], r10     # ret_type
    inc QWORD PTR [user_fn_count]

.L_cuf_next:
    inc rbx
    jmp .L_cuf_loop

.L_cuf_done:
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# is_user_fn(rdi: name_ptr, rsi: name_len) -> rax (1 if user fn, 0 if not)
is_user_fn:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14

    mov r12, rdi            # name_ptr
    mov r13, rsi            # name_len

    xor r14, r14

.L_iuf_loop:
    cmp r14, [user_fn_count]
    jge .L_iuf_no

    mov rbx, r14
    lea rbx, [rbx + rbx*2]
    shl rbx, 3              # index * 24
    lea rbx, [user_fn_buf + rbx]

    mov rdi, r12
    mov rsi, r13
    mov rdx, [rbx + 0]      # entry name_ptr
    mov rcx, [rbx + 8]      # entry name_len
    call str_cmp_n
    cmp rax, 0
    je .L_iuf_yes

    inc r14
    jmp .L_iuf_loop

.L_iuf_yes:
    mov rax, 1
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

.L_iuf_no:
    xor rax, rax
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# get_user_fn_ret_type(rdi: name_ptr, rsi: name_len) -> rax: type_id
get_user_fn_ret_type:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14

    mov r12, rdi            # name_ptr
    mov r13, rsi            # name_len

    xor r14, r14

.L_gfr_loop:
    cmp r14, [user_fn_count]
    jge .L_gfr_default

    mov rbx, r14
    lea rbx, [rbx + rbx*2]
    shl rbx, 3              # index * 24
    lea rbx, [user_fn_buf + rbx]

    mov rdi, r12
    mov rsi, r13
    mov rdx, [rbx + 0]      # entry name_ptr
    mov rcx, [rbx + 8]      # entry name_len
    call str_cmp_n
    cmp rax, 0
    je .L_gfr_found

    inc r14
    jmp .L_gfr_loop

.L_gfr_found:
    mov rax, [rbx + 16]     # ret_type
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

.L_gfr_default:
    mov rax, TYPE_INT
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# --- Parser Entry Point ---
# parse_program()
parse_program:
    push rbp
    mov rbp, rsp
    push rbx

    mov QWORD PTR [cur_tok_idx], 0
    mov QWORD PTR [out_len], 0
    mov QWORD PTR [rodata_len], 0
    mov QWORD PTR [str_label_count], 0
    mov QWORD PTR [main_defined], 0
    mov QWORD PTR [last_loc_line], 0

    # Initialize default code emission to out_buffer
    # Variables already set in main.s before parse_program call

    # Pre-collect user-defined function names so they can override built-in print
    call collect_user_functions

    # Pre-collect all struct declarations across all files and imports
    call collect_structs

    cmp QWORD PTR [cli_target_os], 4
    je .L_prog_loop

    # Emit assembly header
    lea rdi, [str_header]
    call emit_cstr

    # Emit DWARF .file 1 "<path>"
    lea rdi, [str_file_prefix]
    call emit_cstr
    mov rdi, [input_file_path]
    cmp rdi, 0
    jne .L_have_dbg_file
    lea rdi, [str_default_dbg_file]
.L_have_dbg_file:
    call emit_cstr
    lea rdi, [str_file_suffix]
    call emit_cstr

.L_prog_loop:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]      # token type
    cmp rbx, TOK_EOF
    je .L_prog_done

    cmp rbx, TOK_SEMICOLON
    jne .L_prog_chk_fn
    call advance_token
    jmp .L_prog_loop

.L_prog_chk_fn:
    cmp rbx, TOK_FN
    jne .L_prog_chk_struct

    call parse_fn
    jmp .L_prog_loop

.L_prog_chk_struct:
    cmp rbx, TOK_STRUCT
    jne .L_prog_not_fn

    call parse_struct_decl
    jmp .L_prog_loop

.L_prog_not_fn:
    lea rdi, [msg_err_expected_fn]
    call get_cur_tok_ptr
    mov rsi, [rax + 24]
    call compiler_panic

.L_prog_done:
    call append_rodata_and_runtime

    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# --- Function Parsing ---
# parse_fn()
parse_fn:
    push rbp
    mov rbp, rsp
    sub rsp, 96
    push rbx
    push r12
    push r13
    push r14
    push r15

    # Increment function label base for unique labels across functions
    mov rax, [fn_label_base]
    add rax, 1000000
    mov [fn_label_base], rax

    # expect 'fn'
    mov rdi, TOK_FN
    lea rsi, [msg_err_expected_fn]
    call expect_tok

    # expect identifier
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_IDENT
    jne .L_pfn_err_name

    mov r12, [rax + 8]      # fn_name_ptr
    mov r13, [rax + 16]     # fn_name_len
    call advance_token

    # Check for duplicate main definition
    mov rdi, r12
    mov rsi, r13
    lea rdx, [str_main_name]
    mov rcx, 4
    call str_cmp_n
    cmp rax, 0
    jne .L_pfn_not_main_check

    cmp QWORD PTR [main_defined], 1
    je .L_pfn_err_redef_main
    mov QWORD PTR [main_defined], 1

.L_pfn_not_main_check:
    # expect '('
    mov rdi, TOK_LPAREN
    lea rsi, [msg_err_expected_lparen]
    call expect_tok

    # Clear symbol table and stack offset tracker for new function
    call symtab_clear

    # Parse parameter list (up to 6 parameters)
    xor r14, r14            # param count

.L_pfn_param_loop:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_RPAREN
    je .L_pfn_params_end

    # Check if leading type like `char c` or `bool b`
    cmp rbx, TOK_CHAR_KW
    je .L_pfn_skip_type_tok
    cmp rbx, TOK_BOOL_KW
    jne .L_pfn_chk_ident_type
.L_pfn_skip_type_tok:
    call advance_token
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    jmp .L_pfn_check_id

.L_pfn_chk_ident_type:
    cmp rbx, TOK_IDENT
    jne .L_pfn_err_param
    mov rdi, 1
    call peek_tok_type
    cmp rax, TOK_IDENT
    jne .L_pfn_check_id
    # consume type ident (e.g. `int x`)
    call advance_token
    call get_cur_tok_ptr
    mov rbx, [rax + 0]

.L_pfn_check_id:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_IDENT
    jne .L_pfn_err_param

    cmp r14, MAX_PARAMS
    jge .L_pfn_too_many_params

    # Save param info in fn_params_buf
    mov rcx, [rax + 8]      # param name_ptr
    mov rdx, [rax + 16]     # param name_len
    mov r8, r14
    lea r9, [r8 + r8*2]
    shl r9, 3               # r14 * 24
    lea r9, [fn_params_buf + r9]
    mov [r9 + 0], rcx
    mov [r9 + 8], rdx
    mov QWORD PTR [r9 + 16], TYPE_INT  # default int
    mov QWORD PTR [fn_params_extra_buf + r14*8], 0

    call advance_token

    # Check if trailing `: type` like `x: int`
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_COLON
    jne .L_pfn_param_comma
    call advance_token      # skip ':'

    call get_cur_tok_ptr
    mov r8, r14
    lea r8, [r8 + r8*2]
    shl r8, 3               # r14 * 24
    mov rbx, [rax + 0]
    cmp rbx, TOK_FLOAT_KW
    jne .L_pfn_chk_int
    mov QWORD PTR [fn_params_buf + r8 + 16], TYPE_FLOAT
    jmp .L_pfn_param_type_done
.L_pfn_chk_int:
    cmp rbx, TOK_INT_KW
    jne .L_pfn_chk_char
    mov QWORD PTR [fn_params_buf + r8 + 16], TYPE_INT
    jmp .L_pfn_param_type_done
.L_pfn_chk_char:
    cmp rbx, TOK_CHAR_KW
    jne .L_pfn_chk_bool
    mov QWORD PTR [fn_params_buf + r8 + 16], TYPE_CHAR
    jmp .L_pfn_param_type_done
.L_pfn_chk_bool:
    cmp rbx, TOK_BOOL_KW
    jne .L_pfn_chk_ident
    mov QWORD PTR [fn_params_buf + r8 + 16], TYPE_BOOL
    jmp .L_pfn_param_type_done
.L_pfn_chk_ident:
    cmp rbx, TOK_IDENT
    jne .L_pfn_param_type_done
    mov rdi, [rax + 8]
    mov rsi, [rax + 16]
    call struct_find
    test rax, rax
    jz .L_pfn_param_type_done
    mov QWORD PTR [fn_params_buf + r8 + 16], TYPE_STRUCT
    mov [fn_params_extra_buf + r14*8], rax
.L_pfn_param_type_done:
    call advance_token      # skip type

.L_pfn_param_comma:
    inc r14
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_COMMA
    jne .L_pfn_params_end
    call advance_token
    jmp .L_pfn_param_loop

.L_pfn_params_end:
    mov rdi, TOK_RPAREN
    lea rsi, [msg_err_expected_rparen]
    call expect_tok

    # Check if return type `: int` or `: bool` follows ')'
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_COLON
    jne .L_pfn_no_ret_type
    call advance_token      # skip ':'
    call advance_token      # skip return type

.L_pfn_no_ret_type:
    # expect '{'
    mov rdi, TOK_LBRACE
    lea rsi, [msg_err_expected_lbrace]
    call expect_tok

    # Reset fn_body_len and redirect code emission into temporary fn_body_buf while compiling body
    mov QWORD PTR [fn_body_len], 0
    lea rdi, [fn_body_buf]
    lea rsi, [fn_body_len]
    mov rdx, FN_BODY_BUF_SIZE
    call emit_to_fn

    # Enter function root scope
    call scope_enter

    # Spill parameters to stack
    xor r15, r15            # param index
.L_pfn_spill_params:
    cmp r15, r14
    jge .L_pfn_body

    mov r8, r15
    lea r8, [r8 + r8*2]
    shl r8, 3               # r15 * 24
    mov rdi, [fn_params_buf + r8 + 0]       # name_ptr
    mov rsi, [fn_params_buf + r8 + 8]       # name_len
    push QWORD PTR [fn_params_buf + r8 + 16] # param type_id
    call symtab_add         # returns assigned stack offset in rax
    mov r10, rax            # save local offset in r10

    # Record param type in symtab
    mov rdi, r10
    pop rsi                 # param type_id
    mov rdx, [fn_params_extra_buf + r15*8]
    push r10
    call symtab_set_type
    pop r10

    cmp QWORD PTR [cli_target_os], 4
    je .L_pfn_spill_arm64

    # Param register or stack for params 7-12
    cmp r15, 6
    jl .L_pfn_use_reg
    # Stack param: mov rax, QWORD PTR [rbp + 16 + (r15-6)*8]
    mov rax, r15
    sub rax, 6
    shl rax, 3               # (r15-6) * 8
    add rax, 16              # + 16 (after saved rbp + return addr)
    push rax
    lea rdi, [str_mov_rax_rbp_stack]
    call emit_cstr
    pop rax
    call emit_int
    lea rdi, [str_close_bracket_nl]
    call emit_cstr
    # Now store rax (loaded from stack param) to local slot at r10 offset
    mov rax, r10             # restore local offset
    push rax
    lea rdi, [str_mov_qword_rbp]
    call emit_cstr
    pop rax
    call emit_int
    lea rdi, [str_close_bracket_rax]
    call emit_cstr
    jmp .L_pfn_spill_next
.L_pfn_use_reg:
    # emit "    mov QWORD PTR [rbp - {offset}], {reg}\n" into fn_body_buf
    mov rax, r10             # restore local offset from symtab_add
    push rax
    lea rdi, [str_mov_qword_rbp]
    call emit_cstr
    pop rax
    call emit_int
    lea rdi, [str_close_bracket_comma]
    call emit_cstr

    mov rdi, [param_regs + r15*8]
    call emit_cstr
    call emit_nl
    jmp .L_pfn_spill_next

.L_pfn_spill_arm64:
    cmp r15, 8
    jge .L_pfn_spill_arm64_stack
    mov rdi, r15            # X0..X7
    mov rsi, r10            # local offset
    call a64_emit_store_local
    jmp .L_pfn_spill_next
.L_pfn_spill_arm64_stack:
    mov rax, r15
    sub rax, 8
    shl rax, 3
    add rax, 16             # [X29 + 16 + (r15 - 8)*8]
    mov edi, 9              # X9
    mov esi, 29             # X29
    mov rdx, rax
    push r10
    call a64_emit_ldr_uimm
    pop rsi                 # local offset
    mov edi, 9              # X9
    call a64_emit_store_local

.L_pfn_store_param:
.L_pfn_spill_next:
    inc r15
    jmp .L_pfn_spill_params

.L_pfn_body:
    # Parse statements until '}'
.L_pfn_body_loop:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_RBRACE
    je .L_pfn_body_done
    cmp rbx, TOK_EOF
    je .L_pfn_err_eof

    call parse_statement
    jmp .L_pfn_body_loop

.L_pfn_body_done:
    # expect '}'
    mov rdi, TOK_RBRACE
    lea rsi, [msg_err_expected_rbrace]
    call expect_tok

    # Exit function root scope
    call scope_exit

    # Switch emission back to out_buffer
    lea rdi, [out_buffer]
    lea rsi, [out_len]
    mov rdx, OUT_BUF_SIZE
    call emit_to_out

    # Calculate dynamic stack frame size
    # After push rbp, rsp ≡ 8 (mod 16). Need X ≡ 8 (mod 16) so rsp ≡ 0 (mod 16) before calls.
    mov rax, [max_stack_offset]
    mov rdx, rax
    and rdx, 15             # rdx = rax % 16 (0 or 8 since rax is multiple of 8)
    jnz .L_pfn_ok_mod16     # already ≡ 8 mod 16
    add rax, 8              # ≡ 0 mod 16 → add 8 to make ≡ 8 mod 16
.L_pfn_ok_mod16:
    cmp rax, 8              # minimum 8 bytes for alignment
    jge .L_pfn_frame_ok
    mov rax, 8
.L_pfn_frame_ok:
    push rax                # save frame_size

    cmp QWORD PTR [cli_target_os], 4
    je .L_pfn_arm64_emit_fn

    # Emit: .global <name>\n<name>:\n
    lea rdi, [str_global]
    call emit_cstr
    mov rdi, r12
    mov rsi, r13
    call emit_str
    call emit_nl

    mov rdi, r12
    mov rsi, r13
    call emit_str
    lea rdi, [str_colon_nl]
    call emit_cstr

    # Emit dynamic x86-64 prologue
    lea rdi, [str_push_mov_rbp]
    call emit_cstr
    pop rax                 # frame_size
    call emit_int
    call emit_nl

    # Append all buffered statements from fn_body_buf to out_buffer
    lea rdi, [fn_body_buf]
    mov rsi, [fn_body_len]
    call emit_str

    # Function epilogue (default return 0)
    lea rdi, [str_fn_epilogue]
    call emit_cstr
    jmp .L_pfn_epilogue_done

.L_pfn_arm64_emit_fn:
    # Define function symbol at current out_buffer offset
    mov rdi, r12
    mov rsi, r13
    call a64_define_sym

    # Emit ARM64 dynamic prologue (aligns frame_size to 16 bytes)
    pop rdi                 # frame_size
    call a64_emit_prologue

    # Shift all labels & fixups recorded inside fn_body_buf by current out_len
    mov rdi, [out_len]
    call a64_flush_fn_body_offsets

    # Copy buffered ARM64 machine code body into out_buffer
    lea rdi, [fn_body_buf]
    mov rsi, [fn_body_len]
    call emit_str

    # Default return 0 epilogue
    call a64_emit_fallthrough_epilogue

.L_pfn_epilogue_done:

    # Check if this function is "main"
    mov rdi, r12
    mov rsi, r13
    lea rdx, [str_main_name]
    mov rcx, 4
    call str_cmp_n
    cmp rax, 0
    jne .L_pfn_finish

    # Emit _start entry wrapper
    cmp QWORD PTR [cli_target_os], 4
    je .L_pfn_arm64_start
    lea rdi, [str_start_entry]
    call emit_cstr
    jmp .L_pfn_finish

.L_pfn_arm64_start:
    lea rdi, [str_start_label]
    call a64_define_cstr
    # Capture Linux AArch64 argc = [sp], argv = sp + 8
    mov edi, 0xF94003E0     # ldr x0, [sp]
    call arm64_emit_u32
    mov edi, 1
    lea rsi, [str_argc_sym]
    call a64_emit_adrp_add_cstr
    mov edi, 0xF9000020     # str x0, [x1]
    call arm64_emit_u32

    mov edi, 0x910023E0     # add x0, sp, #8
    call arm64_emit_u32
    mov edi, 1
    lea rsi, [str_argv_sym]
    call a64_emit_adrp_add_cstr
    mov edi, 0xF9000020     # str x0, [x1]
    call arm64_emit_u32

    mov edi, 0xAA1F03FD     # mov x29, xzr
    call arm64_emit_u32
    lea rdi, [str_main_name]
    call a64_emit_bl_cstr
    lea rdi, [str_sys_exit_sym]
    call a64_emit_b_cstr

.L_pfn_finish:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

.L_pfn_err_name:
    lea rdi, [msg_err_expected_fn_name]
    call get_cur_tok_ptr
    mov rsi, [rax + 24]
    call compiler_panic

.L_pfn_err_redef_main:
    lea rdi, [msg_err_redef_main]
    call get_cur_tok_ptr
    mov rsi, [rax + 24]
    call compiler_panic

.L_pfn_err_param:
    lea rdi, [msg_err_expected_param_name]
    call get_cur_tok_ptr
    mov rsi, [rax + 24]
    call compiler_panic

.L_pfn_too_many_params:
    lea rdi, [msg_err_too_many_params]
    call get_cur_tok_ptr
    mov rsi, [rax + 24]
    call compiler_panic

.L_pfn_err_eof:
    lea rdi, [msg_err_unexpected_eof]
    call get_cur_tok_ptr
    mov rsi, [rax + 24]
    call compiler_panic

# emit_loc_directive()
emit_loc_directive:
    push rbp
    mov rbp, rsp
    push rbx
    cmp QWORD PTR [cli_target_os], 4
    je .L_eld_done
    call get_cur_tok_ptr
    mov rbx, [rax + 24]     # token line
    cmp rbx, 0
    jle .L_eld_done
    cmp rbx, [last_loc_line]
    je .L_eld_done
    mov [last_loc_line], rbx

    lea rdi, [str_loc_prefix]
    call emit_cstr
    mov rax, rbx
    call emit_int
    lea rdi, [str_loc_suffix]
    call emit_cstr
.L_eld_done:
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# --- Statements ---
# parse_statement()
parse_statement:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15

    call emit_loc_directive

    call get_cur_tok_ptr
    mov rbx, [rax + 0]      # token type

    cmp rbx, TOK_LET
    je .L_stmt_let
    cmp rbx, TOK_RETURN
    je .L_stmt_return
    cmp rbx, TOK_IF
    je .L_stmt_if
    cmp rbx, TOK_WHILE
    je .L_stmt_while
    cmp rbx, TOK_FOR
    je .L_stmt_for
    cmp rbx, TOK_IDENT
    je .L_stmt_ident
    cmp rbx, TOK_SEMICOLON
    je .L_stmt_semi
    cmp rbx, TOK_BREAK
    je .L_stmt_break
    cmp rbx, TOK_CONTINUE
    je .L_stmt_continue

    # Unexpected token
    lea rdi, [msg_err_unexpected_stmt]
    call get_cur_tok_ptr
    mov rsi, [rax + 24]
    call compiler_panic

.L_stmt_semi:
    call advance_token
    jmp .L_stmt_done

.L_stmt_break:
    call advance_token      # skip 'break'
    call get_current_break_label
    cmp QWORD PTR [cli_target_os], 4
    je .L_break_arm64
    push rax
    lea rdi, [str_jmp_loop_end]
    call emit_cstr
    pop rax
    call emit_int
    call emit_nl
    jmp .L_break_semi
.L_break_arm64:
    lea rdi, [str_label_loop_end]
    mov rsi, rax
    call a64_emit_b_id_label
.L_break_semi:
    # expect semicolon (optional)
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_SEMICOLON
    jne .L_stmt_done
    call advance_token
    jmp .L_stmt_done

.L_stmt_continue:
    call advance_token      # skip 'continue'
    call get_current_continue_label
    cmp QWORD PTR [cli_target_os], 4
    je .L_continue_arm64
    push rax
    lea rdi, [str_jmp_loop_start]
    call emit_cstr
    pop rax
    call emit_int
    call emit_nl
    jmp .L_continue_semi
.L_continue_arm64:
    lea rdi, [str_label_loop]
    mov rsi, rax
    call a64_emit_b_id_label
.L_continue_semi:
    # expect semicolon (optional)
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_SEMICOLON
    jne .L_stmt_done
    call advance_token
    jmp .L_stmt_done

# --- LET STATEMENT ---
# let <id> = <expr>;
# or let <type> <id> = <expr>;
# or let <id>: <type> = <expr>;
.L_stmt_let:
    call advance_token      # skip 'let'
    xor r14, r14            # r14 = declared type (TYPE_UNKNOWN = 0)

    call get_cur_tok_ptr
    mov rbx, [rax + 0]

    # check leading type (e.g. `let char c` or `let bool b` or `let float f` or `let int i`)
    cmp rbx, TOK_INT_KW
    jne .L_let_chk_leading_float
    mov r14, TYPE_INT
    jmp .L_let_skip_type
.L_let_chk_leading_float:
    cmp rbx, TOK_FLOAT_KW
    jne .L_let_chk_leading_char
    mov r14, TYPE_FLOAT
    jmp .L_let_skip_type
.L_let_chk_leading_char:
    cmp rbx, TOK_CHAR_KW
    jne .L_let_chk_leading_bool
    mov r14, TYPE_CHAR
    jmp .L_let_skip_type
.L_let_chk_leading_bool:
    cmp rbx, TOK_BOOL_KW
    jne .L_let_chk_id_type
    mov r14, TYPE_BOOL
    jmp .L_let_skip_type

.L_let_skip_type:
    call advance_token
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    jmp .L_let_got_id

.L_let_chk_id_type:
    cmp rbx, TOK_IDENT
    jne .L_stmt_err_let_id
    mov rdi, 1
    call peek_tok_type
    cmp rax, TOK_IDENT
    jne .L_let_got_id
    # consume type ident (e.g. `let int x`)
    call advance_token
    call get_cur_tok_ptr
    mov rbx, [rax + 0]

.L_let_got_id:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_IDENT
    jne .L_stmt_err_let_id

    mov r12, [rax + 8]      # id_ptr
    mov r13, [rax + 16]     # id_len
    call advance_token

    # check trailing `: type` (e.g. `let x: int = ...`, `let x: float = ...`)
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_COLON
    jne .L_let_assign
    call advance_token      # skip ':'

    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_INT_KW
    jne .L_let_trailing_float
    mov r14, TYPE_INT
    jmp .L_let_trailing_done
.L_let_trailing_float:
    cmp rbx, TOK_FLOAT_KW
    jne .L_let_trailing_char
    mov r14, TYPE_FLOAT
    jmp .L_let_trailing_done
.L_let_trailing_char:
    cmp rbx, TOK_CHAR_KW
    jne .L_let_trailing_bool
    mov r14, TYPE_CHAR
    jmp .L_let_trailing_done
.L_let_trailing_bool:
    cmp rbx, TOK_BOOL_KW
    jne .L_let_trailing_ident
    mov r14, TYPE_BOOL
    jmp .L_let_trailing_done
.L_let_trailing_ident:
    cmp rbx, TOK_IDENT
    jne .L_let_trailing_done
    mov rdi, [rax + 8]
    mov rsi, [rax + 16]
    call struct_find
    test rax, rax
    jz .L_let_trailing_done
    mov r14, TYPE_STRUCT
    mov [cur_var_struct_entry], rax
.L_let_trailing_done:
    call advance_token      # skip type

.L_let_assign:
    # expect '='
    mov rdi, TOK_ASSIGN
    lea rsi, [msg_err_expected_assign]
    call expect_tok

    # parse expression into rax
    call parse_expr

    # If r14 == TYPE_UNKNOWN, infer type from cur_expr_type
    cmp r14, TYPE_UNKNOWN
    jne .L_let_type_resolved
    mov r14, [cur_expr_type]
    mov rax, [cur_expr_struct_entry]
    mov [cur_var_struct_entry], rax
.L_let_type_resolved:

    # allocate stack slot in symtab (with scope redeclaration guard)
    mov rdi, r12
    mov rsi, r13
    call symtab_add         # returns offset in rax
    mov r15, rax            # save offset

    # store type in symtab
    mov rdi, r15            # offset
    mov rsi, r14            # type_id
    mov rdx, [cur_var_struct_entry] # extra (struct entry ptr)
    call symtab_set_type
    mov QWORD PTR [cur_var_struct_entry], 0 # clear after storing

    # emit store: x86-64: mov QWORD PTR [rbp - offset], rax
    # ARM64: store X0 to [X29 - r15]
    cmp QWORD PTR [cli_target_os], 4
    je .L_let_arm64_store
    push r15
    lea rdi, [str_mov_qword_rbp]
    call emit_cstr
    pop rax
    call emit_int
    lea rdi, [str_close_bracket_rax]
    call emit_cstr
    jmp .L_let_store_done

.L_let_arm64_store:
    xor edi, edi            # X0 = value register
    mov rsi, r15            # positive frame offset
    call a64_emit_store_local

.L_let_store_done:

    # optional semicolon
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_SEMICOLON
    jne .L_stmt_done
    call advance_token
    jmp .L_stmt_done

.L_stmt_err_let_id:
    lea rdi, [msg_err_expected_let_ident]
    call get_cur_tok_ptr
    mov rsi, [rax + 24]
    call compiler_panic

# --- RETURN STATEMENT ---
# return <expr>;
.L_stmt_return:
    call advance_token      # skip 'return'

    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_SEMICOLON
    je .L_stmt_ret_zero
    cmp rbx, TOK_RBRACE
    je .L_stmt_ret_zero

    call parse_expr
    jmp .L_stmt_ret_emit

.L_stmt_ret_zero:
    cmp QWORD PTR [cli_target_os], 4
    je .L_ret_zero_arm64
    lea rdi, [str_xor_rax_rax]
    call emit_cstr
    jmp .L_stmt_ret_emit

.L_ret_zero_arm64:
    xor edi, edi
    call arm64_emit_mov_xzr

.L_stmt_ret_emit:
    cmp QWORD PTR [cli_target_os], 4
    je .L_ret_arm64_epi
    lea rdi, [str_ret_code]
    call emit_cstr
    jmp .L_ret_done

.L_ret_arm64_epi:
    call a64_emit_ret_epilogue

.L_ret_done:
    # optional semicolon
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_SEMICOLON
    jne .L_stmt_done
    call advance_token
    jmp .L_stmt_done

# --- IF STATEMENT ---
# if <expr> { <stmts> } [else [if ...] { <stmts> }]
.L_stmt_if:
    call advance_token      # skip 'if'

    # Generate 2 labels: else, end
    mov rax, [label_ctr]
    add rax, 1
    mov [label_ctr], rax
    mov r12, rax # else label
    mov rax, [label_ctr]
    add rax, 1
    mov [label_ctr], rax
    mov r13, rax # end label

    call parse_expr

    cmp QWORD PTR [cli_target_os], 4
    je .L_if_arm64_cond
    lea rdi, [str_cmp_rax_zero_je]
    call emit_cstr
    mov rax, r12
    call emit_int
    call emit_nl
    jmp .L_if_cond_done

.L_if_arm64_cond:
    lea rdi, [str_label_else]
    mov rsi, r12
    call a64_emit_cbz_x0_id_label

.L_if_cond_done:
    mov rdi, TOK_LBRACE
    lea rsi, [msg_err_expected_lbrace]
    call expect_tok

    call scope_enter

.L_stmt_if_then_loop:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_RBRACE
    je .L_stmt_if_then_end
    cmp rbx, TOK_EOF
    je .L_stmt_if_err_eof

    call parse_statement
    jmp .L_stmt_if_then_loop

.L_stmt_if_then_end:
    mov rdi, TOK_RBRACE
    lea rsi, [msg_err_expected_rbrace]
    call expect_tok

    call scope_exit

    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_ELSE
    jne .L_stmt_if_no_else

    call advance_token      # skip 'else'
    cmp QWORD PTR [cli_target_os], 4
    je .L_if_else_jmp_arm64
    lea rdi, [str_jmp_end]
    call emit_cstr
    mov rax, r13
    call emit_int
    call emit_nl

    lea rdi, [str_label_else]
    call emit_cstr
    mov rax, r12
    call emit_int
    lea rdi, [str_colon_nl]
    call emit_cstr
    jmp .L_if_else_labels

.L_if_else_jmp_arm64:
    lea rdi, [str_label_end]
    mov rsi, r13
    call a64_emit_b_id_label
    lea rdi, [str_label_else]
    mov rsi, r12
    call a64_define_id_label

.L_if_else_labels:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_IF
    jne .L_stmt_if_else_block

    call parse_statement
    jmp .L_stmt_if_emit_end

.L_stmt_if_else_block:
    mov rdi, TOK_LBRACE
    lea rsi, [msg_err_expected_lbrace]
    call expect_tok

    call scope_enter

.L_stmt_if_else_loop:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_RBRACE
    je .L_stmt_if_else_end
    cmp rbx, TOK_EOF
    je .L_stmt_if_err_eof

    call parse_statement
    jmp .L_stmt_if_else_loop

.L_stmt_if_else_end:
    mov rdi, TOK_RBRACE
    lea rsi, [msg_err_expected_rbrace]
    call expect_tok

    call scope_exit

.L_stmt_if_emit_end:
    cmp QWORD PTR [cli_target_os], 4
    je .L_if_end_arm64
    lea rdi, [str_label_end]
    call emit_cstr
    mov rax, r13
    call emit_int
    lea rdi, [str_colon_nl]
    call emit_cstr
    jmp .L_stmt_done
.L_if_end_arm64:
    lea rdi, [str_label_end]
    mov rsi, r13
    call a64_define_id_label
    jmp .L_stmt_done

.L_stmt_if_no_else:
    cmp QWORD PTR [cli_target_os], 4
    je .L_if_no_else_arm64
    lea rdi, [str_label_else]
    call emit_cstr
    mov rax, r12
    call emit_int
    lea rdi, [str_colon_nl]
    call emit_cstr
    jmp .L_stmt_done
.L_if_no_else_arm64:
    lea rdi, [str_label_else]
    mov rsi, r12
    call a64_define_id_label
    jmp .L_stmt_done

.L_stmt_if_err_eof:
    lea rdi, [msg_err_unexpected_eof]
    call get_cur_tok_ptr
    mov rsi, [rax + 24]
    call compiler_panic

# --- WHILE STATEMENT ---
# while <expr> { <stmts> }
.L_stmt_while:
    call advance_token      # skip 'while'

    mov rax, [label_ctr]
    add rax, 1
    mov [label_ctr], rax
    mov r12, rax # start label
    mov rax, [label_ctr]
    add rax, 1
    mov [label_ctr], rax
    mov r13, rax # end label

    cmp QWORD PTR [cli_target_os], 4
    je .L_while_lbl_arm64
    lea rdi, [str_label_loop]
    call emit_cstr
    mov rax, r12
    call emit_int
    lea rdi, [str_colon_nl]
    call emit_cstr
    jmp .L_while_parse_cond
.L_while_lbl_arm64:
    lea rdi, [str_label_loop]
    mov rsi, r12
    call a64_define_id_label

.L_while_parse_cond:
    call parse_expr

    cmp QWORD PTR [cli_target_os], 4
    je .L_while_arm64_cond
    lea rdi, [str_cmp_rax_zero_je_loop]
    call emit_cstr
    mov rax, r13
    call emit_int
    call emit_nl
    jmp .L_while_cond_done

.L_while_arm64_cond:
    lea rdi, [str_label_loop_end]
    mov rsi, r13
    call a64_emit_cbz_x0_id_label

.L_while_cond_done:
    mov rdi, TOK_LBRACE
    lea rsi, [msg_err_expected_lbrace]
    call expect_tok

    call scope_enter

    mov rdi, r13      # break label
    mov rsi, r12      # continue label
    call loop_enter

.L_stmt_while_loop:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_RBRACE
    je .L_stmt_while_done
    cmp rbx, TOK_EOF
    je .L_stmt_if_err_eof

    call parse_statement
    jmp .L_stmt_while_loop

.L_stmt_while_done:
    mov rdi, TOK_RBRACE
    lea rsi, [msg_err_expected_rbrace]
    call expect_tok

    call loop_exit
    call scope_exit

    cmp QWORD PTR [cli_target_os], 4
    je .L_while_jmp_arm64
    lea rdi, [str_jmp_loop]
    call emit_cstr
    mov rax, r12
    call emit_int
    call emit_nl

    lea rdi, [str_label_loop_end]
    call emit_cstr
    mov rax, r13
    call emit_int
    lea rdi, [str_colon_nl]
    call emit_cstr
    jmp .L_stmt_done

.L_while_jmp_arm64:
    lea rdi, [str_label_loop]
    mov rsi, r12
    call a64_emit_b_id_label
    lea rdi, [str_label_loop_end]
    mov rsi, r13
    call a64_define_id_label
    jmp .L_stmt_done

# --- FOR STATEMENT ---
# for (<init>; <cond>; <incr>) { <stmts> }
.L_stmt_for:
    call advance_token      # skip 'for'
    sub rsp, 40             # allocate local frame for this for loop
    call scope_enter        # scope for loop-scoped variables

    mov rax, [label_ctr]
    inc rax
    mov [label_ctr], rax
    mov [rbp - 48], rax     # start_label

    mov rax, [label_ctr]
    inc rax
    mov [label_ctr], rax
    mov [rbp - 56], rax     # step_label (continue target)

    mov rax, [label_ctr]
    inc rax
    mov [label_ctr], rax
    mov [rbp - 64], rax     # end_label (break & false cond target)

    mov rdi, TOK_LPAREN
    lea rsi, [msg_err_expected_lparen]
    call expect_tok

    # 1. Parse <init>:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_SEMICOLON
    je .L_for_init_empty
    cmp rbx, TOK_LET
    je .L_for_init_is_let
    cmp rbx, TOK_IDENT
    jne .L_for_init_expr
    mov rdi, 1
    call peek_tok_type
    cmp rax, TOK_ASSIGN
    jne .L_for_init_expr

    # Init is assignment: ident = expr
    call get_cur_tok_ptr
    mov r8, [rax + 8]
    mov r9, [rax + 16]
    push r8
    push r9
    call advance_token      # skip ident
    call advance_token      # skip '='
    call parse_expr         # result in rax / x0
    pop rsi                 # id_len
    pop rdi                 # id_ptr
    call symtab_find
    cmp rax, -1
    je .L_stmt_err_undef_var
    cmp QWORD PTR [cli_target_os], 4
    je .L_for_init_asgn_arm64
    push rax
    lea rdi, [str_mov_qword_rbp]
    call emit_cstr
    pop rax
    call emit_int
    lea rdi, [str_close_bracket_rax]
    call emit_cstr
    jmp .L_for_init_semi
.L_for_init_asgn_arm64:
    xor edi, edi
    mov rsi, rax
    call a64_emit_store_local
    jmp .L_for_init_semi

.L_for_init_is_let:
    call advance_token      # skip 'let'
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_IDENT
    jne .L_stmt_err_let_id
    mov r15, [rax + 8]      # id_ptr
    push QWORD PTR [rax + 16] # id_len
    push r15                # id_ptr
    call advance_token      # skip id
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_COLON
    jne .L_for_let_no_type
    call advance_token      # skip ':'
    call advance_token      # skip type keyword
.L_for_let_no_type:
    mov rdi, TOK_ASSIGN
    lea rsi, [msg_err_expected_assign]
    call expect_tok
    call parse_expr         # result in rax / x0
    pop rdi                 # id_ptr
    pop rsi                 # id_len
    call symtab_add         # rax = offset
    cmp QWORD PTR [cli_target_os], 4
    je .L_for_init_let_arm64
    push rax
    lea rdi, [str_mov_qword_rbp]
    call emit_cstr
    pop rax
    call emit_int
    lea rdi, [str_close_bracket_rax]
    call emit_cstr
    jmp .L_for_init_semi
.L_for_init_let_arm64:
    xor edi, edi
    mov rsi, rax
    call a64_emit_store_local
    jmp .L_for_init_semi

.L_for_init_expr:
    call parse_expr
    jmp .L_for_init_semi

.L_for_init_empty:
    call advance_token      # skip ';'
    jmp .L_for_after_init

.L_for_init_semi:
    mov rdi, TOK_SEMICOLON
    lea rsi, [msg_err_expected_semi]
    call expect_tok

.L_for_after_init:
    cmp QWORD PTR [cli_target_os], 4
    je .L_for_start_lbl_arm64
    lea rdi, [str_label_loop]
    call emit_cstr
    mov rax, [rbp - 48]
    call emit_int
    lea rdi, [str_colon_nl]
    call emit_cstr
    jmp .L_for_parse_cond
.L_for_start_lbl_arm64:
    lea rdi, [str_label_loop]
    mov rsi, [rbp - 48]
    call a64_define_id_label

.L_for_parse_cond:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_SEMICOLON
    je .L_for_cond_empty

    call parse_expr         # cond in rax / x0
    cmp QWORD PTR [cli_target_os], 4
    je .L_for_cond_arm64
    lea rdi, [str_cmp_rax_zero_je_loop]
    call emit_cstr
    mov rax, [rbp - 64]
    call emit_int
    call emit_nl
    jmp .L_for_cond_semi
.L_for_cond_arm64:
    lea rdi, [str_label_loop_end]
    mov rsi, [rbp - 64]
    call a64_emit_cbz_x0_id_label
    jmp .L_for_cond_semi

.L_for_cond_empty:
.L_for_cond_semi:
    mov rdi, TOK_SEMICOLON
    lea rsi, [msg_err_expected_semi]
    call expect_tok

    mov rax, [cur_tok_idx]
    mov [rbp - 72], rax

    xor rcx, rcx            # paren nesting level = 0
.L_for_scan_step:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_EOF
    je .L_for_err_eof
    cmp rbx, TOK_LPAREN
    jne .L_for_scan_not_lparen
    inc rcx
    call advance_token
    jmp .L_for_scan_step
.L_for_scan_not_lparen:
    cmp rbx, TOK_RPAREN
    jne .L_for_scan_advance
    cmp rcx, 0
    je .L_for_step_found_rparen
    dec rcx
    call advance_token
    jmp .L_for_scan_step
.L_for_scan_advance:
    call advance_token
    jmp .L_for_scan_step

.L_for_step_found_rparen:
    mov rax, [cur_tok_idx]
    mov [rbp - 80], rax
    call advance_token      # skip ')'

    mov rdi, TOK_LBRACE
    lea rsi, [msg_err_expected_lbrace]
    call expect_tok

    mov rdi, [rbp - 64]       # break label = end_label
    mov rsi, [rbp - 56]       # continue label = step_label
    call loop_enter

.L_for_body_loop:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_RBRACE
    je .L_for_body_done
    cmp rbx, TOK_EOF
    je .L_for_err_eof

    call parse_statement
    jmp .L_for_body_loop

.L_for_body_done:
    mov rdi, TOK_RBRACE
    lea rsi, [msg_err_expected_rbrace]
    call expect_tok

    call loop_exit

    cmp QWORD PTR [cli_target_os], 4
    je .L_for_step_lbl_arm64
    lea rdi, [str_label_loop]
    call emit_cstr
    mov rax, [rbp - 56]
    call emit_int
    lea rdi, [str_colon_nl]
    call emit_cstr
    jmp .L_for_parse_step
.L_for_step_lbl_arm64:
    lea rdi, [str_label_loop]
    mov rsi, [rbp - 56]
    call a64_define_id_label

.L_for_parse_step:
    mov rax, [rbp - 72]
    mov rbx, [rbp - 80]
    cmp rax, rbx
    je .L_for_step_done

    push QWORD PTR [cur_tok_idx]
    mov [cur_tok_idx], rax

    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_IDENT
    jne .L_for_step_as_expr
    mov rdi, 1
    call peek_tok_type
    cmp rax, TOK_ASSIGN
    jne .L_for_step_as_expr

    call get_cur_tok_ptr
    mov r8, [rax + 8]
    mov r9, [rax + 16]
    push r8
    push r9
    call advance_token
    call advance_token
    call parse_expr
    pop rsi
    pop rdi
    call symtab_find
    cmp rax, -1
    je .L_stmt_err_undef_var
    cmp QWORD PTR [cli_target_os], 4
    je .L_for_step_asgn_arm64
    push rax
    lea rdi, [str_mov_qword_rbp]
    call emit_cstr
    pop rax
    call emit_int
    lea rdi, [str_close_bracket_rax]
    call emit_cstr
    jmp .L_for_step_restored
.L_for_step_asgn_arm64:
    xor edi, edi
    mov rsi, rax
    call a64_emit_store_local
    jmp .L_for_step_restored

.L_for_step_as_expr:
    call parse_expr

.L_for_step_restored:
    pop QWORD PTR [cur_tok_idx]

.L_for_step_done:
    cmp QWORD PTR [cli_target_os], 4
    je .L_for_tail_arm64
    lea rdi, [str_jmp_loop_start]
    call emit_cstr
    mov rax, [rbp - 48]
    call emit_int
    call emit_nl

    lea rdi, [str_label_loop_end]
    call emit_cstr
    mov rax, [rbp - 64]
    call emit_int
    lea rdi, [str_colon_nl]
    call emit_cstr
    jmp .L_for_cleanup
.L_for_tail_arm64:
    lea rdi, [str_label_loop]
    mov rsi, [rbp - 48]
    call a64_emit_b_id_label
    lea rdi, [str_label_loop_end]
    mov rsi, [rbp - 64]
    call a64_define_id_label

.L_for_cleanup:
    call scope_exit
    add rsp, 40
    jmp .L_stmt_done

.L_for_err_eof:
    lea rdi, [msg_err_unexpected_eof]
    call get_cur_tok_ptr
    mov rsi, [rax + 24]
    call compiler_panic

# --- IDENTIFIER (Assignment or Call) ---
.L_stmt_ident:
    mov rdi, 1
    call peek_tok_type
    cmp rax, TOK_ASSIGN
    je .L_stmt_assign_var
    cmp rax, TOK_LBRACKET
    je .L_stmt_assign_array
    cmp rax, TOK_DOT
    je .L_stmt_assign_field
    jmp .L_stmt_expr_stmt

.L_stmt_assign_array:
    call get_cur_tok_ptr
    mov r12, [rax + 8]
    mov r13, [rax + 16]

    mov rdi, r12
    mov rsi, r13
    call symtab_find
    cmp rax, -1
    je .L_stmt_err_undef_var
    push rax

    call advance_token
    call advance_token

    call parse_expr

    mov rdi, TOK_RBRACKET
    lea rsi, [msg_err_expected_rbracket]
    call expect_tok

    cmp QWORD PTR [cli_target_os], 4
    je .L_asgn_arr_push_arm64
    lea rdi, [str_push_rax]
    call emit_cstr
    jmp .L_asgn_arr_rhs
.L_asgn_arr_push_arm64:
    xor edi, edi
    call a64_emit_push_reg

.L_asgn_arr_rhs:
    mov rdi, TOK_ASSIGN
    lea rsi, [msg_err_expected_assign]
    call expect_tok

    call parse_expr

    pop r14

    cmp QWORD PTR [cli_target_os], 4
    je .L_asgn_arr_store_arm64
    push rax
    lea rdi, [str_mov_rbx_rbp]
    call emit_cstr
    mov rax, r14
    call emit_int
    lea rdi, [str_close_bracket_nl]
    call emit_cstr
    pop rax

    lea rdi, [str_store_array_elem]
    call emit_cstr
    jmp .L_asgn_arr_semi

.L_asgn_arr_store_arm64:
    mov edi, 1
    mov rsi, r14
    call a64_emit_load_local
    call a64_emit_store_array_elem

.L_asgn_arr_semi:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_SEMICOLON
    jne .L_stmt_done
    call advance_token
    jmp .L_stmt_done

.L_stmt_assign_field:
    call get_cur_tok_ptr
    mov r12, [rax + 8]
    mov r13, [rax + 16]

    mov rdi, r12
    mov rsi, r13
    call symtab_lookup
    cmp rax, 0
    je .L_stmt_err_undef_var
    push QWORD PTR [rax + 72]
    push QWORD PTR [rax + 88]

    call advance_token
    call advance_token

    call get_cur_tok_ptr
    push QWORD PTR [rax + 8]
    push QWORD PTR [rax + 16]
    mov rdi, TOK_IDENT
    lea rsi, [msg_err_expected_field_name]
    call expect_tok

    pop rdx
    pop rsi
    mov rdi, [rsp]
    call struct_get_field_offset
    cmp rax, -1
    je .L_stmt_err_undef_field
    mov r15, rax
    add rsp, 8

    mov rdi, TOK_ASSIGN
    lea rsi, [msg_err_expected_assign]
    call expect_tok

    call parse_expr

    pop r14

    cmp QWORD PTR [cli_target_os], 4
    je .L_asgn_field_arm64
    push rax
    lea rdi, [str_mov_rbx_rbp]
    call emit_cstr
    mov rax, r14
    call emit_int
    lea rdi, [str_close_bracket_nl]
    call emit_cstr

    lea rdi, [str_mov_rbx_field]
    call emit_cstr
    mov rax, r15
    call emit_int
    lea rdi, [str_close_bracket_comma_rax]
    call emit_cstr
    pop rax
    jmp .L_asgn_field_semi

.L_asgn_field_arm64:
    mov edi, 1
    mov rsi, r14
    call a64_emit_load_local
    xor edi, edi
    mov esi, 1
    mov rdx, r15
    call a64_emit_str_uimm

.L_asgn_field_semi:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_SEMICOLON
    jne .L_stmt_done
    call advance_token
    jmp .L_stmt_done

.L_stmt_assign_var:
    call get_cur_tok_ptr
    mov r12, [rax + 8]
    mov r13, [rax + 16]
    call advance_token
    call advance_token

    mov rdi, r12
    mov rsi, r13
    call symtab_lookup
    cmp rax, 0
    je .L_stmt_err_undef_var
    push QWORD PTR [rax + 72]
    push QWORD PTR [rax + 80]

    call parse_expr

    pop r14
    pop r15

    cmp r14, TYPE_UNKNOWN
    je .L_assign_emit
    cmp r14, TYPE_FLOAT
    jne .L_assign_chk_int

    cmp QWORD PTR [cur_expr_type], TYPE_INT
    jne .L_assign_emit
    cmp QWORD PTR [cli_target_os], 4
    je .L_assign_i2f_arm64
    lea rdi, [str_int_to_float_rax]
    call emit_cstr
    jmp .L_assign_emit
.L_assign_i2f_arm64:
    mov edi, 0x9E620000     # scvtf d0, x0
    call arm64_emit_u32
    mov edi, 0x9E660000     # fmov x0, d0
    call arm64_emit_u32
    jmp .L_assign_emit

.L_assign_chk_int:
    cmp r14, TYPE_INT
    jne .L_assign_emit
    cmp QWORD PTR [cur_expr_type], TYPE_FLOAT
    jne .L_assign_emit
    cmp QWORD PTR [cli_target_os], 4
    je .L_assign_f2i_arm64
    lea rdi, [str_float_to_int_rax]
    call emit_cstr
    jmp .L_assign_emit
.L_assign_f2i_arm64:
    mov edi, 0x9E670000     # fmov d0, x0
    call arm64_emit_u32
    mov edi, 0x9E780000     # fcvtzs x0, d0
    call arm64_emit_u32

.L_assign_emit:
    cmp QWORD PTR [cli_target_os], 4
    je .L_assign_store_arm64
    push r15
    lea rdi, [str_mov_qword_rbp]
    call emit_cstr
    pop rax
    call emit_int
    lea rdi, [str_close_bracket_rax]
    call emit_cstr
    jmp .L_assign_semi
.L_assign_store_arm64:
    xor edi, edi
    mov rsi, r15
    call a64_emit_store_local

.L_assign_semi:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_SEMICOLON
    jne .L_stmt_done
    call advance_token
    jmp .L_stmt_done

.L_stmt_expr_stmt:
    # Function call or general expression statement
    call parse_expr
    # optional semicolon
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_SEMICOLON
    jne .L_stmt_done
    call advance_token
    jmp .L_stmt_done

.L_stmt_err_undef_var:
    lea rdi, [msg_err_undef_var]
    call get_cur_tok_ptr
    mov rsi, [rax + 24]
    call compiler_panic

.L_stmt_err_undef_field:
    lea rdi, [msg_err_undef_field]
    call get_cur_tok_ptr
    mov rsi, [rax + 24]
    call compiler_panic

.L_stmt_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# --- Expressions & Operator Precedence ---
# parse_expr() -> evaluates into rax
parse_expr:
    push rbp
    mov rbp, rsp
    mov QWORD PTR [cur_expr_type], TYPE_INT
    call parse_logical_or
    mov rsp, rbp
    pop rbp
    ret

# Logical OR: ||
parse_logical_or:
    push rbp
    mov rbp, rsp
    push rbx
    push r12

    call parse_logical_and

.L_or_loop:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_OR
    jne .L_or_done

    call advance_token
    mov rax, [label_ctr]
    add rax, 1
    mov [label_ctr], rax
    mov r12, rax

    cmp QWORD PTR [cli_target_os], 4
    je .L_or_arm64_cond
    lea rdi, [str_cmp_rax_zero_jne]
    call emit_cstr
    mov rax, r12
    call emit_int
    call emit_nl
    jmp .L_or_cond_done

.L_or_arm64_cond:
    lea rdi, [str_label_or_true]
    mov rsi, r12
    call a64_emit_cbnz_x0_id_label

.L_or_cond_done:
    call parse_logical_and
    mov QWORD PTR [cur_expr_type], TYPE_BOOL

    cmp QWORD PTR [cli_target_os], 4
    je .L_or_rhs_arm64
    lea rdi, [str_or_eval_part]
    call emit_cstr
    mov rax, r12
    call emit_int
    call emit_nl

    lea rdi, [str_label_or_true]
    call emit_cstr
    mov rax, r12
    call emit_int
    lea rdi, [str_colon_nl]
    call emit_cstr

    lea rdi, [str_mov_rax_one]
    call emit_cstr

    lea rdi, [str_label_or_end]
    call emit_cstr
    mov rax, r12
    call emit_int
    lea rdi, [str_colon_nl]
    call emit_cstr
    jmp .L_or_loop

.L_or_rhs_arm64:
    mov edi, 0xF100001F     # cmp x0, #0
    call arm64_emit_u32
    mov edi, 0x9A9F07E0     # cset x0, ne
    call arm64_emit_u32
    lea rdi, [str_label_or_end]
    mov rsi, r12
    call a64_emit_b_id_label

    lea rdi, [str_label_or_true]
    mov rsi, r12
    call a64_define_id_label
    mov edi, 0xD2800020     # mov x0, #1
    call arm64_emit_u32

    lea rdi, [str_label_or_end]
    mov rsi, r12
    call a64_define_id_label
    jmp .L_or_loop

.L_or_done:
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# Logical AND: &&
parse_logical_and:
    push rbp
    mov rbp, rsp
    push rbx
    push r12

    call parse_equality

.L_and_loop:
    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_AND
    jne .L_and_done

    call advance_token
    mov rax, [label_ctr]
    add rax, 1
    mov [label_ctr], rax
    mov r12, rax

    cmp QWORD PTR [cli_target_os], 4
    je .L_and_lhs_arm64
    lea rdi, [str_cmp_rax_zero_je_and]
    call emit_cstr
    mov rax, r12
    call emit_int
    call emit_nl
    jmp .L_and_parse_rhs
.L_and_lhs_arm64:
    lea rdi, [str_label_and_false]
    mov rsi, r12
    call a64_emit_cbz_x0_id_label

.L_and_parse_rhs:
    call parse_equality
    mov QWORD PTR [cur_expr_type], TYPE_BOOL

    cmp QWORD PTR [cli_target_os], 4
    je .L_and_rhs_arm64
    lea rdi, [str_and_eval_part]
    call emit_cstr
    mov rax, r12
    call emit_int
    call emit_nl

    lea rdi, [str_label_and_false]
    call emit_cstr
    mov rax, r12
    call emit_int
    lea rdi, [str_colon_nl]
    call emit_cstr

    lea rdi, [str_xor_rax_rax]
    call emit_cstr

    lea rdi, [str_label_and_end]
    call emit_cstr
    mov rax, r12
    call emit_int
    lea rdi, [str_colon_nl]
    call emit_cstr
    jmp .L_and_loop

.L_and_rhs_arm64:
    mov edi, 0xF100001F     # cmp x0, #0
    call arm64_emit_u32
    mov edi, 0x9A9F07E0     # cset x0, ne
    call arm64_emit_u32
    lea rdi, [str_label_and_end]
    mov rsi, r12
    call a64_emit_b_id_label

    lea rdi, [str_label_and_false]
    mov rsi, r12
    call a64_define_id_label
    xor edi, edi
    call arm64_emit_mov_xzr

    lea rdi, [str_label_and_end]
    mov rsi, r12
    call a64_define_id_label
    jmp .L_and_loop

.L_and_done:
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# Equality: ==, !=
parse_equality:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14

    call parse_relational

.L_eq_loop:
    call get_cur_tok_ptr
    mov r12, [rax + 0]      # token type
    cmp r12, TOK_EQ
    je .L_eq_match
    cmp r12, TOK_NEQ
    je .L_eq_match
    jmp .L_eq_done

.L_eq_match:
    call advance_token
    mov r13, [cur_expr_type]   # save LHS type
    cmp QWORD PTR [cli_target_os], 4
    je .L_eq_push_arm64
    lea rdi, [str_push_rax]
    call emit_cstr
    jmp .L_eq_rhs
.L_eq_push_arm64:
    xor edi, edi
    call a64_emit_push_reg

.L_eq_rhs:
    call parse_relational

    mov r14, [cur_expr_type]   # RHS type
    cmp QWORD PTR [cli_target_os], 4
    je .L_eq_arm64

    cmp r13, TYPE_FLOAT
    je .L_eq_is_float
    cmp r14, TYPE_FLOAT
    je .L_eq_is_float

    lea rdi, [str_pop_cmp]
    call emit_cstr
    mov QWORD PTR [cur_expr_type], TYPE_BOOL
    cmp r12, TOK_EQ
    jne .L_eq_neq
    lea rdi, [str_sete]
    call emit_cstr
    jmp .L_eq_loop
.L_eq_neq:
    lea rdi, [str_setne]
    call emit_cstr
    jmp .L_eq_loop

.L_eq_arm64:
    call a64_emit_pop_rhs_lhs
    mov QWORD PTR [cur_expr_type], TYPE_BOOL
    cmp r13, TYPE_FLOAT
    je .L_eq_arm64_flt
    cmp r14, TYPE_FLOAT
    je .L_eq_arm64_flt
    mov edi, A64_COND_NE    # inv(EQ) = NE
    cmp r12, TOK_EQ
    je .L_eq_arm64_int_do
    mov edi, A64_COND_EQ    # inv(NE) = EQ
.L_eq_arm64_int_do:
    call a64_emit_cmp_cset
    jmp .L_eq_loop

.L_eq_arm64_flt:
    mov rdi, r13
    mov rsi, r14
    mov edx, A64_COND_NE
    cmp r12, TOK_EQ
    je .L_eq_arm64_flt_do
    mov edx, A64_COND_EQ
.L_eq_arm64_flt_do:
    call a64_emit_fcmp_cset
    jmp .L_eq_loop

.L_eq_is_float:
    mov QWORD PTR [cur_expr_type], TYPE_BOOL
    lea rdi, [str_pop_rbx]
    call emit_cstr

    cmp r13, TYPE_FLOAT
    jne .L_eq_f_lhs_int
    cmp r14, TYPE_FLOAT
    jne .L_eq_f_rhs_int
    lea rdi, [str_fcomi]
    call emit_cstr
    jmp .L_eq_f_emit_set
.L_eq_f_lhs_int:
    lea rdi, [str_fcmp_lhs_int]
    call emit_cstr
    jmp .L_eq_f_emit_set
.L_eq_f_rhs_int:
    lea rdi, [str_fcmp_rhs_int]
    call emit_cstr

.L_eq_f_emit_set:
    cmp r12, TOK_EQ
    jne .L_eq_f_neq
    lea rdi, [str_fcomi_sete]
    call emit_cstr
    jmp .L_eq_loop
.L_eq_f_neq:
    lea rdi, [str_fcomi_setne]
    call emit_cstr
    jmp .L_eq_loop

.L_eq_done:
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# Relational: <, <=, >, >=
parse_relational:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14

    call parse_additive

.L_rel_loop:
    call get_cur_tok_ptr
    mov r12, [rax + 0]
    cmp r12, TOK_LT
    je .L_rel_match
    cmp r12, TOK_LTE
    je .L_rel_match
    cmp r12, TOK_GT
    je .L_rel_match
    cmp r12, TOK_GTE
    je .L_rel_match
    jmp .L_rel_done

.L_rel_match:
    call advance_token
    mov r13, [cur_expr_type]   # save LHS type
    cmp QWORD PTR [cli_target_os], 4
    je .L_rel_push_arm64
    lea rdi, [str_push_rax]
    call emit_cstr
    jmp .L_rel_rhs
.L_rel_push_arm64:
    xor edi, edi
    call a64_emit_push_reg

.L_rel_rhs:
    call parse_additive

    mov r14, [cur_expr_type]   # RHS type
    cmp QWORD PTR [cli_target_os], 4
    je .L_rel_arm64

    cmp r13, TYPE_FLOAT
    je .L_rel_is_float
    cmp r14, TYPE_FLOAT
    je .L_rel_is_float

    lea rdi, [str_pop_cmp]
    call emit_cstr
    mov QWORD PTR [cur_expr_type], TYPE_BOOL
    cmp r12, TOK_LT
    je .L_rel_lt
    cmp r12, TOK_LTE
    je .L_rel_le
    cmp r12, TOK_GT
    je .L_rel_gt
    lea rdi, [str_setge]
    call emit_cstr
    jmp .L_rel_loop

.L_rel_lt:
    lea rdi, [str_setl]
    call emit_cstr
    jmp .L_rel_loop
.L_rel_le:
    lea rdi, [str_setle]
    call emit_cstr
    jmp .L_rel_loop
.L_rel_gt:
    lea rdi, [str_setg]
    call emit_cstr
    jmp .L_rel_loop

.L_rel_arm64:
    call a64_emit_pop_rhs_lhs
    mov QWORD PTR [cur_expr_type], TYPE_BOOL
    cmp r13, TYPE_FLOAT
    je .L_rel_arm64_flt
    cmp r14, TYPE_FLOAT
    je .L_rel_arm64_flt

    cmp r12, TOK_LT
    je .L_rel_a64_lt
    cmp r12, TOK_LTE
    je .L_rel_a64_le
    cmp r12, TOK_GT
    je .L_rel_a64_gt
    mov edi, A64_COND_LT    # inv(GE) = LT
    jmp .L_rel_a64_int_do
.L_rel_a64_lt:
    mov edi, A64_COND_GE    # inv(LT) = GE
    jmp .L_rel_a64_int_do
.L_rel_a64_le:
    mov edi, A64_COND_GT    # inv(LE) = GT
    jmp .L_rel_a64_int_do
.L_rel_a64_gt:
    mov edi, A64_COND_LE    # inv(GT) = LE
.L_rel_a64_int_do:
    call a64_emit_cmp_cset
    jmp .L_rel_loop

.L_rel_arm64_flt:
    mov rdi, r13
    mov rsi, r14
    cmp r12, TOK_LT
    je .L_rel_a64_flt_lt
    cmp r12, TOK_LTE
    je .L_rel_a64_flt_le
    cmp r12, TOK_GT
    je .L_rel_a64_flt_gt
    mov edx, A64_COND_LT    # inv(GE) = LT
    jmp .L_rel_a64_flt_do
.L_rel_a64_flt_lt:
    mov edx, A64_COND_PL    # inv(MI) = PL
    jmp .L_rel_a64_flt_do
.L_rel_a64_flt_le:
    mov edx, A64_COND_HI    # inv(LS) = HI
    jmp .L_rel_a64_flt_do
.L_rel_a64_flt_gt:
    mov edx, A64_COND_LE    # inv(GT) = LE
.L_rel_a64_flt_do:
    call a64_emit_fcmp_cset
    jmp .L_rel_loop

.L_rel_is_float:
    mov QWORD PTR [cur_expr_type], TYPE_BOOL
    lea rdi, [str_pop_rbx]
    call emit_cstr

    cmp r13, TYPE_FLOAT
    jne .L_rel_f_lhs_int
    cmp r14, TYPE_FLOAT
    jne .L_rel_f_rhs_int
    lea rdi, [str_fcomi]
    call emit_cstr
    jmp .L_rel_f_emit_set
.L_rel_f_lhs_int:
    lea rdi, [str_fcmp_lhs_int]
    call emit_cstr
    jmp .L_rel_f_emit_set
.L_rel_f_rhs_int:
    lea rdi, [str_fcmp_rhs_int]
    call emit_cstr

.L_rel_f_emit_set:
    cmp r12, TOK_LT
    je .L_rel_flt
    cmp r12, TOK_LTE
    je .L_rel_fle
    cmp r12, TOK_GT
    je .L_rel_fgt
    lea rdi, [str_fsetae]
    call emit_cstr
    jmp .L_rel_loop

.L_rel_flt:
    lea rdi, [str_fsetb]
    call emit_cstr
    jmp .L_rel_loop
.L_rel_fle:
    lea rdi, [str_fsetbe]
    call emit_cstr
    jmp .L_rel_loop
.L_rel_fgt:
    lea rdi, [str_fseta]
    call emit_cstr
    jmp .L_rel_loop

.L_rel_done:
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# Additive: +, -
parse_additive:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15

    call parse_multiplicative

.L_add_loop:
    call get_cur_tok_ptr
    mov r12, [rax + 0]
    cmp r12, TOK_PLUS
    je .L_add_match
    cmp r12, TOK_MINUS
    je .L_add_match
    jmp .L_add_done

.L_add_match:
    call advance_token
    mov r13, [cur_expr_type]
    cmp QWORD PTR [cli_target_os], 4
    je .L_add_push_arm64
    lea rdi, [str_push_rax]
    call emit_cstr
    jmp .L_add_rhs
.L_add_push_arm64:
    xor edi, edi
    call a64_emit_push_reg

.L_add_rhs:
    call parse_multiplicative

    mov r14, [cur_expr_type]
    cmp QWORD PTR [cli_target_os], 4
    je .L_add_pop_arm64
    lea rdi, [str_pop_rbx]
    call emit_cstr
    jmp .L_add_dispatch

.L_add_pop_arm64:
    call a64_emit_pop_rhs_lhs
    cmp r13, TYPE_FLOAT
    je .L_add_flt_arm64
    cmp r14, TYPE_FLOAT
    je .L_add_flt_arm64
    mov QWORD PTR [cur_expr_type], TYPE_INT
    cmp r12, TOK_PLUS
    jne .L_sub_arm64
    call a64_emit_add_ovf
    jmp .L_add_loop
.L_sub_arm64:
    call a64_emit_sub_ovf
    jmp .L_add_loop
.L_add_flt_arm64:
    mov QWORD PTR [cur_expr_type], TYPE_FLOAT
    mov rdi, r13
    mov rsi, r14
    mov edx, 0x1E612800     # fadd d0, d0, d1
    cmp r12, TOK_PLUS
    je .L_add_flt_a64_do
    mov edx, 0x1E613800     # fsub d0, d0, d1
.L_add_flt_a64_do:
    call a64_emit_fop
    jmp .L_add_loop

.L_add_dispatch:
    cmp r13, TYPE_FLOAT
    je .L_add_is_float
    cmp r14, TYPE_FLOAT
    je .L_add_is_float

    mov QWORD PTR [cur_expr_type], TYPE_INT
    cmp r12, TOK_PLUS
    jne .L_add_sub
    lea rdi, [str_add_rax_rbx]
    call emit_cstr
    jmp .L_add_loop
.L_add_sub:
    lea rdi, [str_sub_rax_rbx]
    call emit_cstr
    jmp .L_add_loop

.L_add_is_float:
    mov QWORD PTR [cur_expr_type], TYPE_FLOAT
    cmp r12, TOK_PLUS
    jne .L_add_float_sub

    cmp r13, TYPE_FLOAT
    jne .L_add_fadd_lhs_int
    cmp r14, TYPE_FLOAT
    jne .L_add_fadd_rhs_int
    lea rdi, [str_fadd]
    call emit_cstr
    jmp .L_add_loop
.L_add_fadd_lhs_int:
    lea rdi, [str_fadd_lhs_int]
    call emit_cstr
    jmp .L_add_loop
.L_add_fadd_rhs_int:
    lea rdi, [str_fadd_rhs_int]
    call emit_cstr
    jmp .L_add_loop

.L_add_float_sub:
    cmp r13, TYPE_FLOAT
    jne .L_add_fsub_lhs_int
    cmp r14, TYPE_FLOAT
    jne .L_add_fsub_rhs_int
    lea rdi, [str_fsub]
    call emit_cstr
    jmp .L_add_loop
.L_add_fsub_lhs_int:
    lea rdi, [str_fsub_lhs_int]
    call emit_cstr
    jmp .L_add_loop
.L_add_fsub_rhs_int:
    lea rdi, [str_fsub_rhs_int]
    call emit_cstr
    jmp .L_add_loop

.L_add_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# Multiplicative: *, /, % (with Division by Zero Guard)
parse_multiplicative:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15

    call parse_primary

.L_mul_loop:
    call get_cur_tok_ptr
    mov r12, [rax + 0]
    cmp r12, TOK_STAR
    je .L_mul_match
    cmp r12, TOK_SLASH
    je .L_mul_match
    cmp r12, TOK_PERCENT
    je .L_mul_match
    jmp .L_mul_done

.L_mul_match:
    call advance_token
    mov r13, [cur_expr_type]
    cmp QWORD PTR [cli_target_os], 4
    je .L_mul_push_arm64
    lea rdi, [str_push_rax]
    call emit_cstr
    jmp .L_mul_rhs
.L_mul_push_arm64:
    xor edi, edi
    call a64_emit_push_reg

.L_mul_rhs:
    call parse_primary

    mov r14, [cur_expr_type]
    cmp QWORD PTR [cli_target_os], 4
    je .L_mul_pop_arm64
    lea rdi, [str_pop_rbx]
    call emit_cstr
    jmp .L_mul_dispatch

.L_mul_pop_arm64:
    call a64_emit_pop_rhs_lhs
    cmp r13, TYPE_FLOAT
    je .L_mul_flt_arm64
    cmp r14, TYPE_FLOAT
    je .L_mul_flt_arm64
    mov QWORD PTR [cur_expr_type], TYPE_INT
    cmp r12, TOK_STAR
    je .L_imul_arm64
    cmp r12, TOK_SLASH
    je .L_div_arm64
    call a64_emit_smod_chk
    jmp .L_mul_loop
.L_imul_arm64:
    call a64_emit_mul_ovf
    jmp .L_mul_loop
.L_div_arm64:
    call a64_emit_sdiv_chk
    jmp .L_mul_loop

.L_mul_flt_arm64:
    mov QWORD PTR [cur_expr_type], TYPE_FLOAT
    cmp r12, TOK_PERCENT
    je .L_mul_flt_mod_err
    mov rdi, r13
    mov rsi, r14
    mov edx, 0x1E610800     # fmul d0, d0, d1
    cmp r12, TOK_STAR
    je .L_mul_flt_a64_do
    mov edx, 0x1E611800     # fdiv d0, d0, d1
.L_mul_flt_a64_do:
    call a64_emit_fop
    jmp .L_mul_loop

.L_mul_dispatch:
    cmp r13, TYPE_FLOAT
    je .L_mul_is_float
    cmp r14, TYPE_FLOAT
    je .L_mul_is_float

    mov QWORD PTR [cur_expr_type], TYPE_INT
    cmp r12, TOK_STAR
    je .L_mul_imul
    cmp r12, TOK_SLASH
    je .L_mul_div
    lea rdi, [str_mod_rax_rbx]
    call emit_cstr
    jmp .L_mul_loop

.L_mul_imul:
    lea rdi, [str_imul_rax_rbx]
    call emit_cstr
    jmp .L_mul_loop

.L_mul_div:
    lea rdi, [str_div_rax_rbx]
    call emit_cstr
    jmp .L_mul_loop

.L_mul_is_float:
    mov QWORD PTR [cur_expr_type], TYPE_FLOAT
    cmp r12, TOK_STAR
    je .L_mul_float_mul
    cmp r12, TOK_SLASH
    je .L_mul_float_div
.L_mul_flt_mod_err:
    lea rdi, [msg_err_float_modulo]
    mov rsi, [cur_line]
    call compiler_panic

.L_mul_float_mul:
    cmp r13, TYPE_FLOAT
    jne .L_mul_fmul_lhs_int
    cmp r14, TYPE_FLOAT
    jne .L_mul_fmul_rhs_int
    lea rdi, [str_fmul]
    call emit_cstr
    jmp .L_mul_loop
.L_mul_fmul_lhs_int:
    lea rdi, [str_fmul_lhs_int]
    call emit_cstr
    jmp .L_mul_loop
.L_mul_fmul_rhs_int:
    lea rdi, [str_fmul_rhs_int]
    call emit_cstr
    jmp .L_mul_loop

.L_mul_float_div:
    cmp r13, TYPE_FLOAT
    jne .L_mul_fdiv_lhs_int
    cmp r14, TYPE_FLOAT
    jne .L_mul_fdiv_rhs_int
    lea rdi, [str_fdiv]
    call emit_cstr
    jmp .L_mul_loop
.L_mul_fdiv_lhs_int:
    lea rdi, [str_fdiv_lhs_int]
    call emit_cstr
    jmp .L_mul_loop
.L_mul_fdiv_rhs_int:
    lea rdi, [str_fdiv_rhs_int]
    call emit_cstr
    jmp .L_mul_loop

.L_mul_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# Primary: numbers, variables, function calls, parentheses, unary minus
parse_primary:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15

    call get_cur_tok_ptr
    mov rbx, [rax + 0]      # token type

    # 1. Number literal
    cmp rbx, TOK_INT
    jne .L_prim_not_int

    mov QWORD PTR [cur_expr_type], TYPE_INT
    mov rax, [rax + 8]      # value

    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_int_arm64

    push rax
    lea rdi, [str_mov_rax_imm]
    call emit_cstr
    pop rax
    call emit_int
    call emit_nl
    call advance_token
    jmp .L_prim_done

.L_prim_int_arm64:
    xor edi, edi            # X0
    mov rsi, rax            # full 64-bit value
    call a64_emit_mov_imm64
    call advance_token
    jmp .L_prim_done

.L_prim_not_int:
    # Float literal
    cmp rbx, TOK_FLOAT
    jne .L_prim_not_float

    mov QWORD PTR [cur_expr_type], TYPE_FLOAT
    call get_cur_tok_ptr
    mov rdi, [rax + 8]      # str_ptr
    mov rsi, [rax + 16]     # str_len
    call rodata_add_float   # returns label_id in rax
    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_flt_arm64
    push rax
    lea rdi, [str_mov_rax_lc_qword]
    call emit_cstr
    pop rax
    call emit_int
    lea rdi, [str_close_bracket_nl]
    call emit_cstr
    call advance_token
    jmp .L_prim_done
.L_prim_flt_arm64:
    xor edi, edi
    lea rsi, [str_lc_dot_prefix]
    mov rdx, rax
    call a64_emit_adrp_add_id_label
    mov edi, 0xF9400000     # ldr x0, [x0]
    call arm64_emit_u32
    call advance_token
    jmp .L_prim_done

.L_prim_not_float:
    # 2. Unary minus
    cmp rbx, TOK_MINUS
    jne .L_prim_not_neg

    mov rdi, 1
    call peek_tok_type
    cmp rax, TOK_FLOAT
    jne .L_prim_unary_int_neg

    mov QWORD PTR [cur_expr_type], TYPE_FLOAT
    call advance_token      # skip '-'
    call get_cur_tok_ptr
    mov rdi, [rax + 8]      # str_ptr
    mov rsi, [rax + 16]     # str_len
    call rodata_add_neg_float
    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_flt_arm64
    push rax
    lea rdi, [str_mov_rax_lc_qword]
    call emit_cstr
    pop rax
    call emit_int
    lea rdi, [str_close_bracket_nl]
    call emit_cstr
    call advance_token      # skip float token
    jmp .L_prim_done

.L_prim_unary_int_neg:
    mov QWORD PTR [cur_expr_type], TYPE_INT
    call advance_token
    call parse_primary
    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_neg_arm64
    lea rdi, [str_neg_rax]
    call emit_cstr
    jmp .L_prim_done
.L_prim_neg_arm64:
    cmp QWORD PTR [cur_expr_type], TYPE_FLOAT
    je .L_prim_fneg_arm64
    call a64_emit_neg_ovf
    jmp .L_prim_done
.L_prim_fneg_arm64:
    mov edi, 0x9E670000     # fmov d0, x0
    call arm64_emit_u32
    mov edi, 0x1E614000     # fneg d0, d0
    call arm64_emit_u32
    mov edi, 0x9E660000     # fmov x0, d0
    call arm64_emit_u32
    jmp .L_prim_done

.L_prim_not_neg:
    # 3. Parentheses: ( <expr> )
    cmp rbx, TOK_LPAREN
    jne .L_prim_not_paren

    call advance_token
    call parse_expr
    mov rdi, TOK_RPAREN
    lea rsi, [msg_err_expected_rparen]
    call expect_tok
    jmp .L_prim_done

.L_prim_not_paren:
    # 4. Boolean literals: true / false
    cmp rbx, TOK_TRUE
    jne .L_prim_not_true
    mov QWORD PTR [cur_expr_type], TYPE_BOOL
    call advance_token
    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_true_arm64
    lea rdi, [str_mov_rax_one]
    call emit_cstr
    jmp .L_prim_done
.L_prim_true_arm64:
    mov edi, 0xD2800020     # mov x0, #1
    call arm64_emit_u32
    jmp .L_prim_done

.L_prim_not_true:
    cmp rbx, TOK_FALSE
    jne .L_prim_not_false
    mov QWORD PTR [cur_expr_type], TYPE_BOOL
    call advance_token
    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_false_arm64
    lea rdi, [str_xor_rax_rax]
    call emit_cstr
    jmp .L_prim_done
.L_prim_false_arm64:
    xor edi, edi
    call arm64_emit_mov_xzr
    jmp .L_prim_done

.L_prim_not_false:
    # 5. Logical NOT: ! <primary>
    cmp rbx, TOK_NOT
    jne .L_prim_not_not
    call advance_token
    call parse_primary
    mov QWORD PTR [cur_expr_type], TYPE_BOOL
    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_not_arm64
    lea rdi, [str_logical_not]
    call emit_cstr
    jmp .L_prim_done
.L_prim_not_arm64:
    mov edi, 0xF100001F     # cmp x0, #0
    call arm64_emit_u32
    mov edi, 0x9A9F17E0     # cset x0, eq
    call arm64_emit_u32
    jmp .L_prim_done

.L_prim_not_not:
    # 6. Array literal: [ <expr>, ... ]
    cmp rbx, TOK_LBRACKET
    jne .L_prim_not_lbracket

    call advance_token      # skip '['
    xor r14, r14            # element count

    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_RBRACKET
    je .L_prim_arr_empty

.L_prim_arr_loop:
    call parse_expr
    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_arr_push_a64
    lea rdi, [str_push_rax]
    call emit_cstr
    jmp .L_prim_arr_pushed
.L_prim_arr_push_a64:
    xor edi, edi
    call a64_emit_push_reg
.L_prim_arr_pushed:
    inc r14

    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_COMMA
    jne .L_prim_arr_end
    call advance_token      # skip ','
    jmp .L_prim_arr_loop

.L_prim_arr_end:
    mov rdi, TOK_RBRACKET
    lea rsi, [msg_err_expected_rbracket]
    call expect_tok

    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_arr_end_arm64

    # Allocate memory for array: r14 * 8 bytes (x86-64)
    lea rdi, [str_mov_rdi_imm]
    call emit_cstr
    mov rax, r14
    shl rax, 3
    call emit_int
    call emit_nl

    lea rdi, [str_call_alloc_save_rbx]
    call emit_cstr

    mov r15, r14
.L_prim_arr_pop:
    cmp r15, 0
    je .L_prim_arr_pop_done
    dec r15

    lea rdi, [str_pop_rdx]
    call emit_cstr

    lea rdi, [str_mov_qword_rbx_disp]
    call emit_cstr
    mov rax, r15
    shl rax, 3
    call emit_int
    lea rdi, [str_close_bracket_rdx]
    call emit_cstr
    jmp .L_prim_arr_pop

.L_prim_arr_pop_done:
    lea rdi, [str_mov_rax_rbx]
    call emit_cstr
    jmp .L_prim_done

.L_prim_arr_end_arm64:
    xor edi, edi            # X0 = r14 * 8
    mov rsi, r14
    shl rsi, 3
    call a64_emit_mov_imm64
    lea rdi, [str_rubix_alloc_name]
    call a64_emit_bl_cstr
    mov edi, 0xAA0003E1     # mov x1, x0 (array base)
    call arm64_emit_u32
    mov r15, r14
.L_prim_arr_pop_a64:
    cmp r15, 0
    je .L_prim_arr_pop_a64_done
    dec r15
    mov edi, 2              # pop X2
    call a64_emit_pop_reg
    mov edi, 2
    mov esi, 1              # base X1
    mov rdx, r15
    shl rdx, 3
    call a64_emit_str_uimm
    jmp .L_prim_arr_pop_a64
.L_prim_arr_pop_a64_done:
    mov edi, 0xAA0103E0     # mov x0, x1
    call arm64_emit_u32
    jmp .L_prim_done

.L_prim_arr_empty:
    call advance_token      # skip ']'
    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_arr_empty_a64
    lea rdi, [str_xor_rax_rax]
    call emit_cstr
    lea rdi, [str_call_alloc]
    call emit_cstr
    jmp .L_prim_done
.L_prim_arr_empty_a64:
    xor edi, edi
    call arm64_emit_mov_xzr
    lea rdi, [str_rubix_alloc_name]
    call a64_emit_bl_cstr
    jmp .L_prim_done

.L_prim_not_lbracket:
    # 7. String literal: "..."
    cmp rbx, TOK_STR
    jne .L_prim_not_str

    call get_cur_tok_ptr
    mov rdi, [rax + 8]      # str_ptr
    mov rsi, [rax + 16]     # str_len
    call rodata_add_str     # rax = label_id
    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_str_arm64
    push rax
    lea rdi, [str_lea_rax_lc]
    call emit_cstr
    pop rax
    call emit_int
    lea rdi, [str_close_bracket_nl]
    call emit_cstr
    call advance_token
    jmp .L_prim_done
.L_prim_str_arm64:
    xor edi, edi            # X0
    lea rsi, [str_lc_dot_prefix]
    mov rdx, rax
    call a64_emit_adrp_add_id_label
    call advance_token
    jmp .L_prim_done

.L_prim_not_str:
    # 8. Identifier (Variable, Array Indexing, Struct Literal, Struct Member, or Function Call)
    cmp rbx, TOK_IDENT
    jne .L_prim_err

    mov rdi, 1
    call peek_tok_type
    cmp rax, TOK_LPAREN
    je .L_prim_call
    cmp rax, TOK_LBRACKET
    je .L_prim_array_idx
    cmp rax, TOK_LBRACE
    je .L_prim_chk_struct_lit
    cmp rax, TOK_DOT
    je .L_prim_field_access

.L_prim_var_lookup:
    call get_cur_tok_ptr
    mov rdi, [rax + 8]      # name_ptr
    mov rsi, [rax + 16]     # name_len
    call symtab_lookup
    cmp rax, 0
    je .L_prim_err_undef

    mov rbx, [rax + 80]     # type_id
    mov [cur_expr_type], rbx
    mov rcx, [rax + 88]
    mov [cur_expr_struct_entry], rcx
    mov rax, [rax + 72]     # stack_offset

    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_var_load_arm64
    push rax
    lea rdi, [str_mov_rax_rbp]
    call emit_cstr
    pop rax
    call emit_int
    lea rdi, [str_close_bracket_nl]
    call emit_cstr
    call advance_token
    jmp .L_prim_done

.L_prim_var_load_arm64:
    xor edi, edi            # X0
    mov rsi, rax            # positive frame offset
    call a64_emit_load_local
    call advance_token
    jmp .L_prim_done

.L_prim_chk_struct_lit:
    call get_cur_tok_ptr
    mov rdi, [rax + 8]      # ident name
    mov rsi, [rax + 16]     # ident len
    call struct_find
    cmp rax, 0
    je .L_prim_var_lookup   # not a struct, fall back to variable lookup
    mov r12, rax            # struct_entry_ptr

    mov r13, [r12 + 40]     # field_count
    mov rax, r13
    shl rax, 3
    test rax, rax
    jnz .L_psl_have_sz
    mov rax, 8
.L_psl_have_sz:
    cmp QWORD PTR [cli_target_os], 4
    je .L_psl_alloc_arm64
    push rax
    lea rdi, [str_mov_rdi_imm]
    call emit_cstr
    pop rax
    call emit_int
    call emit_nl
    lea rdi, [str_call_alloc_push]
    call emit_cstr
    jmp .L_psl_after_alloc
.L_psl_alloc_arm64:
    xor edi, edi
    mov rsi, rax
    call a64_emit_mov_imm64
    lea rdi, [str_rubix_alloc_name]
    call a64_emit_bl_cstr
    xor edi, edi
    call a64_emit_push_reg

.L_psl_after_alloc:
    call advance_token      # skip struct name
    call advance_token      # skip '{'

    xor r14, r14            # field index
.L_psl_init_loop:
    call get_cur_tok_ptr
    mov rax, [rax + 0]
    cmp rax, TOK_RBRACE
    je .L_psl_init_done
    cmp rax, TOK_EOF
    je .L_psl_err_eof

    mov rdi, 1
    call peek_tok_type
    cmp rax, TOK_COLON
    jne .L_psl_positional

    call get_cur_tok_ptr
    mov rdi, r12
    mov rsi, [rax + 8]
    mov rdx, [rax + 16]
    call struct_get_field_offset
    mov r15, rax            # offset
    call advance_token      # skip field name
    call advance_token      # skip ':'
    jmp .L_psl_parse_field_val

.L_psl_positional:
    mov r15, r14
    shl r15, 3

.L_psl_parse_field_val:
    push r14
    push r15
    call parse_expr         # value in rax / x0
    pop r15
    pop r14

    cmp QWORD PTR [cli_target_os], 4
    je .L_psl_store_field_arm64
    push rax
    lea rdi, [str_mov_rbx_rsp]
    call emit_cstr
    lea rdi, [str_mov_rbx_field]
    call emit_cstr
    mov rax, r15
    call emit_int
    lea rdi, [str_close_bracket_comma_rax]
    call emit_cstr
    pop rax
    jmp .L_psl_next_field

.L_psl_store_field_arm64:
    mov edi, 0xF94003E1     # ldr x1, [sp]
    call arm64_emit_u32
    xor edi, edi            # X0 = value
    mov esi, 1              # X1 = struct base
    mov rdx, r15
    call a64_emit_str_uimm

.L_psl_next_field:
    inc r14
    call get_cur_tok_ptr
    mov rax, [rax + 0]
    cmp rax, TOK_COMMA
    jne .L_psl_init_loop
    call advance_token
    jmp .L_psl_init_loop

.L_psl_init_done:
    call advance_token      # skip '}'
    mov QWORD PTR [cur_expr_type], TYPE_STRUCT
    mov [cur_expr_struct_entry], r12
    cmp QWORD PTR [cli_target_os], 4
    je .L_psl_pop_arm64
    lea rdi, [str_pop_rax]
    call emit_cstr
    jmp .L_prim_done
.L_psl_pop_arm64:
    xor edi, edi
    call a64_emit_pop_reg
    jmp .L_prim_done

.L_psl_err_eof:
    lea rdi, [msg_err_unexpected_eof]
    call get_cur_tok_ptr
    mov rsi, [rax + 24]
    call compiler_panic

.L_prim_field_access:
    # Field read: <var>.<field>...
    call get_cur_tok_ptr
    mov rdi, [rax + 8]      # var name ptr
    mov rsi, [rax + 16]     # var name len
    call symtab_lookup
    cmp rax, 0
    je .L_prim_err_undef

    mov r14, [rax + 88]     # struct_entry_ptr
    mov rax, [rax + 72]     # stack_offset

    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_fa_load_arm64
    push rax
    lea rdi, [str_mov_rax_rbp]
    call emit_cstr
    pop rax
    call emit_int
    lea rdi, [str_close_bracket_nl]
    call emit_cstr
    jmp .L_prim_fa_skip_var
.L_prim_fa_load_arm64:
    xor edi, edi
    mov rsi, rax
    call a64_emit_load_local

.L_prim_fa_skip_var:
    call advance_token      # skip variable ident

.L_prim_fa_loop:
    call get_cur_tok_ptr
    mov rax, [rax + 0]
    cmp rax, TOK_DOT
    jne .L_prim_done
    call advance_token      # skip '.'

    call get_cur_tok_ptr
    push QWORD PTR [rax + 8]    # field name ptr
    push QWORD PTR [rax + 16]   # field name len
    mov rdi, TOK_IDENT
    lea rsi, [msg_err_expected_field_name]
    call expect_tok

    pop rdx                     # field name len
    pop rsi                     # field name ptr
    mov rdi, r14                # search variable's struct (or 0 if untyped)
    call struct_get_field_offset
    cmp rax, -1
    je .L_stmt_err_undef_field
    mov r15, rax            # offset

    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_fa_step_arm64
    push rax
    lea rdi, [str_mov_rax_rax_field]
    call emit_cstr
    mov rax, r15
    call emit_int
    lea rdi, [str_close_bracket_nl]
    call emit_cstr
    pop rax
    jmp .L_prim_fa_loop

.L_prim_fa_step_arm64:
    xor edi, edi            # X0 = [X0 + r15]
    xor esi, esi
    mov rdx, r15
    call a64_emit_ldr_uimm
    jmp .L_prim_fa_loop

.L_prim_array_idx:
    # Array indexing: <id>[<expr>]
    call get_cur_tok_ptr
    mov rdi, [rax + 8]      # name_ptr
    mov rsi, [rax + 16]     # name_len
    call symtab_find
    cmp rax, -1
    je .L_prim_err_undef
    push rax                # save array variable offset

    call advance_token      # skip ident
    call advance_token      # skip '['

    call parse_expr         # evaluate index into rax / x0

    mov rdi, TOK_RBRACKET
    lea rsi, [msg_err_expected_rbracket]
    call expect_tok

    pop r14                 # restore array variable offset

    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_arr_idx_arm64
    push rax
    lea rdi, [str_mov_rbx_rbp]
    call emit_cstr
    mov rax, r14
    call emit_int
    lea rdi, [str_close_bracket_nl]
    call emit_cstr
    pop rax

    lea rdi, [str_load_array_elem]
    call emit_cstr
    jmp .L_prim_done

.L_prim_arr_idx_arm64:
    mov edi, 1              # X1 = array base
    mov rsi, r14
    call a64_emit_load_local
    call a64_emit_load_array_elem
    jmp .L_prim_done

.L_prim_call:
    # Function call
    call get_cur_tok_ptr
    mov r12, [rax + 8]      # fn_ptr
    mov r13, [rax + 16]     # fn_len
    call advance_token      # skip fn_name
    call advance_token      # skip '('

    mov rdi, r12
    mov rsi, r13
    call is_user_fn
    cmp rax, 1
    je .L_prim_user_call

    # Check built-in: "print" (len 5)
    cmp r13, 5
    jne .L_prim_check_print_str
    mov rdi, r12
    mov rsi, r13
    lea rdx, [str_fn_print]
    mov rcx, 5
    call str_cmp_n
    cmp rax, 0
    jne .L_prim_check_print_str

    call parse_expr
    mov rdi, TOK_RPAREN
    lea rsi, [msg_err_expected_rparen]
    call expect_tok

    cmp QWORD PTR [cur_expr_type], TYPE_FLOAT
    jne .L_prim_print_int
    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_print_float_arm64
    lea rdi, [str_call_print_float]
    call emit_cstr
    jmp .L_prim_done
.L_prim_print_float_arm64:
    lea rdi, [str_rubix_print_float_name]
    call a64_emit_bl_cstr
    xor edi, edi
    call arm64_emit_mov_xzr
    jmp .L_prim_done

.L_prim_print_int:
    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_print_int_arm64
    lea rdi, [str_call_print_int]
    call emit_cstr
    jmp .L_prim_done
.L_prim_print_int_arm64:
    lea rdi, [str_rubix_print_int_name]
    call a64_emit_bl_cstr
    xor edi, edi
    call arm64_emit_mov_xzr
    jmp .L_prim_done

.L_prim_check_print_str:
    # Check built-in: "print_str" (len 9)
    cmp r13, 9
    jne .L_prim_check_print_char
    mov rdi, r12
    mov rsi, r13
    lea rdx, [str_fn_print_str]
    mov rcx, 9
    call str_cmp_n
    cmp rax, 0
    jne .L_prim_check_print_char

    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_STR
    jne .L_prim_print_str_expr

    mov rdi, [rax + 8]      # str_ptr
    mov rsi, [rax + 16]     # str_len
    call rodata_add_str     # rax = label_id, rdx = actual_len
    push rax
    push rdx
    call advance_token      # skip string

    mov rdi, TOK_RPAREN
    lea rsi, [msg_err_expected_rparen]
    call expect_tok

    pop rdx                 # actual_len
    pop rax                 # label_id

    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_print_str_lit_arm64

    push rdx
    push rax
    lea rdi, [str_lea_rdi_lc]
    call emit_cstr
    pop rax
    call emit_int
    lea rdi, [str_close_bracket_nl]
    call emit_cstr

    lea rdi, [str_mov_rsi_imm]
    call emit_cstr
    pop rax
    call emit_int
    call emit_nl

    lea rdi, [str_call_rubix_print_str]
    call emit_cstr
    jmp .L_prim_done

.L_prim_print_str_lit_arm64:
    push rdx                # save actual_len
    xor edi, edi            # X0 = address of .LC{label_id}
    lea rsi, [str_lc_dot_prefix]
    mov rdx, rax
    call a64_emit_adrp_add_id_label
    pop rsi                 # actual_len
    mov edi, 1              # X1 = len
    call a64_emit_mov_imm64
    lea rdi, [str_rubix_print_str_name]
    call a64_emit_bl_cstr
    xor edi, edi
    call arm64_emit_mov_xzr
    jmp .L_prim_done

.L_prim_print_str_expr:
    call parse_expr
    mov rdi, TOK_RPAREN
    lea rsi, [msg_err_expected_rparen]
    call expect_tok
    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_puts_arm64
    lea rdi, [str_call_puts]
    call emit_cstr
    jmp .L_prim_done
.L_prim_puts_arm64:
    lea rdi, [str_puts_name]
    call a64_emit_bl_cstr
    xor edi, edi
    call arm64_emit_mov_xzr
    jmp .L_prim_done

.L_prim_check_print_char:
    # Check built-in: "print_char" (len 10)
    cmp r13, 10
    jne .L_prim_check_print_float
    mov rdi, r12
    mov rsi, r13
    lea rdx, [str_fn_print_char]
    mov rcx, 10
    call str_cmp_n
    cmp rax, 0
    jne .L_prim_check_print_float

    call parse_expr
    mov rdi, TOK_RPAREN
    lea rsi, [msg_err_expected_rparen]
    call expect_tok

    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_print_char_arm64
    lea rdi, [str_call_print_char]
    call emit_cstr
    jmp .L_prim_done
.L_prim_print_char_arm64:
    lea rdi, [str_rubix_print_char_name]
    call a64_emit_bl_cstr
    xor edi, edi
    call arm64_emit_mov_xzr
    jmp .L_prim_done

.L_prim_check_print_float:
    # Check built-in: "print_float" (len 11)
    cmp r13, 11
    jne .L_prim_check_alloc
    mov rdi, r12
    mov rsi, r13
    lea rdx, [str_fn_print_float]
    mov rcx, 11
    call str_cmp_n
    cmp rax, 0
    jne .L_prim_check_alloc

    call parse_expr
    mov rdi, TOK_RPAREN
    lea rsi, [msg_err_expected_rparen]
    call expect_tok

    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_print_float_arm64
    lea rdi, [str_call_print_float]
    call emit_cstr
    jmp .L_prim_done

.L_prim_check_alloc:
    # Check built-in: "alloc" (len 5)
    cmp r13, 5
    jne .L_prim_check_free
    mov rdi, r12
    mov rsi, r13
    lea rdx, [str_fn_alloc]
    mov rcx, 5
    call str_cmp_n
    cmp rax, 0
    jne .L_prim_check_free

    call parse_expr
    mov rdi, TOK_RPAREN
    lea rsi, [msg_err_expected_rparen]
    call expect_tok

    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_alloc_arm64
    lea rdi, [str_call_alloc]
    call emit_cstr
    jmp .L_prim_done
.L_prim_alloc_arm64:
    lea rdi, [str_rubix_alloc_name]
    call a64_emit_bl_cstr
    jmp .L_prim_done

.L_prim_check_free:
    # Check built-in: "free" (len 4)
    cmp r13, 4
    jne .L_prim_user_call
    mov rdi, r12
    mov rsi, r13
    lea rdx, [str_fn_free]
    mov rcx, 4
    call str_cmp_n
    cmp rax, 0
    jne .L_prim_user_call

    call parse_expr         # ptr
    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_free_push_a64
    lea rdi, [str_push_rax]
    call emit_cstr
    jmp .L_prim_free_arg2
.L_prim_free_push_a64:
    xor edi, edi
    call a64_emit_push_reg

.L_prim_free_arg2:
    mov rdi, TOK_COMMA
    lea rsi, [msg_err_expected_comma]
    call expect_tok
    call parse_expr         # size
    mov rdi, TOK_RPAREN
    lea rsi, [msg_err_expected_rparen]
    call expect_tok

    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_free_arm64
    lea rdi, [str_pop_rdi]
    call emit_cstr
    lea rdi, [str_mov_rsi_rax]
    call emit_cstr
    lea rdi, [str_call_free]
    call emit_cstr
    jmp .L_prim_done
.L_prim_free_arm64:
    mov edi, 0xAA0003E1     # mov x1, x0 (size)
    call arm64_emit_u32
    xor edi, edi            # pop x0 (ptr)
    call a64_emit_pop_reg
    lea rdi, [str_rubix_free_name]
    call a64_emit_bl_cstr
    xor edi, edi
    call arm64_emit_mov_xzr
    jmp .L_prim_done

.L_prim_user_call:
    # User-defined or standard-library function call
    xor r14, r14            # arg count

    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_RPAREN
    je .L_prim_call_no_args

.L_prim_arg_loop:
    call parse_expr
    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_arg_push_a64
    lea rdi, [str_push_rax]
    call emit_cstr
    jmp .L_prim_arg_pushed
.L_prim_arg_push_a64:
    xor edi, edi
    call a64_emit_push_reg
.L_prim_arg_pushed:
    inc r14

    call get_cur_tok_ptr
    mov rbx, [rax + 0]
    cmp rbx, TOK_COMMA
    jne .L_prim_args_end
    call advance_token
    jmp .L_prim_arg_loop

.L_prim_args_end:
.L_prim_call_no_args:
    mov rdi, TOK_RPAREN
    lea rsi, [msg_err_expected_rparen]
    call expect_tok

    cmp r14, MAX_PARAMS
    jg .L_prim_err_too_many_args

    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_call_arm64_args

    cmp r14, 6
    jg .L_prim_call_many_args

    # Pop args into System V registers in reverse order (x86-64)
    mov r15, r14
.L_prim_pop_args:
    cmp r15, 0
    je .L_prim_do_call
    dec r15

    lea rdi, [str_pop_reg]
    call emit_cstr
    mov rdi, [param_regs + r15*8]
    call emit_cstr
    call emit_nl
    jmp .L_prim_pop_args

.L_prim_call_many_args:
    xor r15, r15
.L_prim_load_reg_args:
    cmp r15, 6
    jge .L_prim_reorder_stack_args

    lea rdi, [str_mov_reg_rsp]
    call emit_cstr
    mov rdi, [param_regs + r15*8]
    call emit_cstr
    lea rdi, [str_rsp_disp_bracket]
    call emit_cstr
    mov rax, r14
    sub rax, 1
    sub rax, r15
    shl rax, 3
    call emit_int
    lea rdi, [str_close_bracket_nl]
    call emit_cstr
    inc r15
    jmp .L_prim_load_reg_args

.L_prim_reorder_stack_args:
    mov rbx, r14
    sub rbx, 6
    xor r15, r15
.L_prim_swap_loop:
    mov rax, rbx
    shr rax, 1
    cmp r15, rax
    jge .L_prim_do_call

    lea rdi, [str_swap_part1]
    call emit_cstr
    mov rax, r15
    shl rax, 3
    call emit_int
    lea rdi, [str_swap_part2]
    call emit_cstr
    mov rax, rbx
    sub rax, 1
    sub rax, r15
    shl rax, 3
    call emit_int
    lea rdi, [str_swap_part3]
    call emit_cstr
    mov rax, r15
    shl rax, 3
    call emit_int
    lea rdi, [str_swap_part4]
    call emit_cstr
    mov rax, rbx
    sub rax, 1
    sub rax, r15
    shl rax, 3
    call emit_int
    lea rdi, [str_close_bracket_rax]
    call emit_cstr

    inc r15
    jmp .L_prim_swap_loop

.L_prim_do_call:
    lea rdi, [str_call]
    call emit_cstr
    mov rdi, r12
    mov rsi, r13
    call emit_str
    call emit_nl
    jmp .L_call_cleanup_start

.L_prim_call_arm64_args:
    cmp r14, 8
    jg .L_prim_call_a64_many

    # Pop up to 8 args into X0..X7
    mov r15, r14
.L_prim_pop_a64_lp:
    cmp r15, 0
    je .L_prim_do_call_a64_simple
    dec r15
    mov rdi, r15
    call a64_emit_pop_reg
    jmp .L_prim_pop_a64_lp

.L_prim_do_call_a64_simple:
    mov rdi, r12
    mov rsi, r13
    call a64_emit_bl_sym
    jmp .L_call_ret_type_only

.L_prim_call_a64_many:
    # r14 > 8: each pushed arg occupies 16 bytes at [SP + (r14 - 1 - idx) * 16]
    # 1. Load X0..X7
    xor r15, r15
.L_prim_a64_reg_lp:
    cmp r15, 8
    jge .L_prim_a64_stk_prep
    mov rax, r14
    sub rax, 1
    sub rax, r15
    shl rax, 4              # (r14 - 1 - r15) * 16
    mov rdi, r15
    mov esi, 31             # SP
    mov rdx, rax
    call a64_emit_ldr_uimm
    inc r15
    jmp .L_prim_a64_reg_lp

.L_prim_a64_stk_prep:
    # K = r14 - 8 stack args, stack_bytes = ((K + 1) & -2) * 8
    mov rbx, r14
    sub rbx, 8              # K
    lea rax, [rbx + 1]
    and rax, -2
    shl rax, 3              # stack_bytes (multiple of 16)
    push rax                # save stack_bytes
    mov rdi, rax
    call a64_emit_sub_sp

    xor r15, r15            # j = 0 .. K-1
.L_prim_a64_stk_lp:
    cmp r15, rbx
    jge .L_prim_a64_stk_call
    mov rax, rbx
    sub rax, 1
    sub rax, r15
    shl rax, 4              # (K - 1 - j) * 16
    add rax, [rsp]          # + stack_bytes
    mov edi, 9              # X9
    mov esi, 31             # SP
    mov rdx, rax
    call a64_emit_ldr_uimm

    mov edi, 9              # X9
    mov esi, 31             # SP
    mov rdx, r15
    shl rdx, 3              # j * 8
    call a64_emit_str_uimm
    inc r15
    jmp .L_prim_a64_stk_lp

.L_prim_a64_stk_call:
    mov rdi, r12
    mov rsi, r13
    call a64_emit_bl_sym

    pop rdi                 # stack_bytes
    mov rax, r14
    shl rax, 4              # r14 * 16
    add rdi, rax
    call a64_emit_add_sp
    jmp .L_call_ret_type_only

.L_call_cleanup_start:
    # Check if this user-defined function has a declared return type
    mov rdi, r12
    mov rsi, r13
    call get_user_fn_ret_type
    mov [cur_expr_type], rax
    cmp rax, TYPE_FLOAT
    je .L_call_cleanup

    # Check if built-in / stdlib function returns float
    cmp r13, 12
    jne .L_call_chk_float_pfx
    mov rdi, r12
    mov rsi, r13
    lea rdx, [str_int_to_float]
    mov rcx, 12
    call str_cmp_n
    cmp rax, 0
    jne .L_call_chk_float_pfx
    mov QWORD PTR [cur_expr_type], TYPE_FLOAT
    jmp .L_call_cleanup

.L_call_chk_float_pfx:
    cmp r13, 6
    jl .L_call_cleanup
    mov rdi, r12
    mov rsi, 6
    lea rdx, [str_float_prefix]
    mov rcx, 6
    call str_cmp_n
    cmp rax, 0
    jne .L_call_cleanup
    cmp r13, 12
    jne .L_call_is_flt_ret
    mov rdi, r12
    mov rsi, r13
    lea rdx, [str_float_to_int]
    mov rcx, 12
    call str_cmp_n
    cmp rax, 0
    je .L_call_cleanup
.L_call_is_flt_ret:
    mov QWORD PTR [cur_expr_type], TYPE_FLOAT

.L_call_cleanup:
    cmp QWORD PTR [cli_target_os], 4
    je .L_prim_done
    cmp r14, 6
    jle .L_prim_done

    lea rdi, [str_add_rsp]
    call emit_cstr
    mov rax, r14
    shl rax, 3
    call emit_int
    call emit_nl
    jmp .L_prim_done

.L_call_ret_type_only:
    jmp .L_call_cleanup_start

.L_prim_err_undef:
    lea rdi, [msg_err_undef_var]
    call get_cur_tok_ptr
    mov rsi, [rax + 24]
    call compiler_panic

.L_prim_err_str_arg:
    lea rdi, [msg_err_expected_str_arg]
    call get_cur_tok_ptr
    mov rsi, [rax + 24]
    call compiler_panic

.L_prim_err_too_many_args:
    lea rdi, [msg_err_too_many_args]
    call get_cur_tok_ptr
    mov rsi, [rax + 24]
    call compiler_panic

.L_prim_err:
    lea rdi, [msg_err_expected_expr]
    call get_cur_tok_ptr
    mov rsi, [rax + 24]
    call compiler_panic

.L_prim_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

.data
str_header:           .string ".intel_syntax noprefix\n.text\n"
str_global:           .string ".global "
str_colon_nl:         .string ":\n"
str_start_label:      .string "_start"
str_lc_dot_prefix:    .string ".LC"
str_rubix_alloc_name:       .string "__rubix_alloc"
str_rubix_free_name:        .string "__rubix_free"
str_rubix_print_int_name:   .string "__rubix_print_int"
str_rubix_print_str_name:   .string "__rubix_print_str"
str_rubix_print_char_name:  .string "__rubix_print_char"
str_rubix_print_float_name: .string "__rubix_print_float"
str_puts_name:              .string "puts"
str_argc_sym:               .string "__rubix_argc"
str_argv_sym:               .string "__rubix_argv"
str_sys_exit_sym:           .string "__rubix_sys_exit"
str_push_mov_rbp:     .string "    push rbp\n    mov rbp, rsp\n    sub rsp, "
str_fn_epilogue:      .string "    xor rax, rax\n    mov rsp, rbp\n    pop rbp\n    ret\n\n"
str_main_name:        .string "main"
str_start_entry:      .string ".global _start, _start_linux, _start_windows, _start_macos\n_start:\n_start_linux:\n    mov QWORD PTR [rubix_host_os], 1\n    mov rax, QWORD PTR [rsp]\n    mov QWORD PTR [__rubix_argc], rax\n    lea rax, [rsp + 8]\n    mov QWORD PTR [__rubix_argv], rax\n    jmp _start_common\n_start_windows:\n    mov QWORD PTR [rubix_host_os], 2\n    jmp _start_common\n_start_macos:\n    mov QWORD PTR [rubix_host_os], 3\n    mov rax, QWORD PTR [rsp]\n    mov QWORD PTR [__rubix_argc], rax\n    lea rax, [rsp + 8]\n    mov QWORD PTR [__rubix_argv], rax\n    jmp _start_common\n_start_common:\n    cmp QWORD PTR [rubix_host_os], 2\n    jne .L_init_skip_win\n    call __rubix_win64_init\n.L_init_skip_win:\n    and rsp, -16\n    call main\n    mov rdi, rax\n    jmp __rubix_sys_exit\n\n"

str_mov_qword_rbp:    .string "    mov QWORD PTR [rbp - "
str_close_bracket_comma: .string "], "
str_close_bracket_rax:   .string "], rax\n"
str_close_bracket_nl:    .string "]\n"
str_mov_rax_rbp:      .string "    mov rax, QWORD PTR [rbp - "
str_mov_rax_rbp_stack: .string "    mov rax, QWORD PTR [rbp + "
str_mov_rax_imm:      .string "    mov rax, "
str_neg_rax:          .string "    neg rax\n    jo __rubix_overflow_error\n"
str_xor_rax_rax:      .string "    xor rax, rax\n"
str_ret_code:         .string "    mov rsp, rbp\n    pop rbp\n    ret\n"

str_push_rax:         .string "    push rax\n"
str_pop_rbx:          .string "    mov rbx, rax\n    pop rax\n"
str_pop_cmp:          .string "    mov rbx, rax\n    pop rax\n    cmp rax, rbx\n"

str_sete:             .string "    sete al\n    movzx rax, al\n"
str_setne:            .string "    setne al\n    movzx rax, al\n"
str_setl:             .string "    setl al\n    movzx rax, al\n"
str_setle:            .string "    setle al\n    movzx rax, al\n"
str_setg:             .string "    setg al\n    movzx rax, al\n"
str_setge:            .string "    setge al\n    movzx rax, al\n"

str_fcomi:           .string "    movq xmm0, rax\n    movq xmm1, rbx\n    ucomisd xmm0, xmm1\n"
str_fcomi_sete:      .string "    sete al\n    setnp dl\n    and al, dl\n    movzx rax, al\n"
str_fcomi_setne:     .string "    setne al\n    setp dl\n    or al, dl\n    movzx rax, al\n"
str_fcmp_lhs_int:     .string "    cvtsi2sd xmm0, rax\n    movq xmm1, rbx\n    ucomisd xmm0, xmm1\n"
str_fcmp_rhs_int:     .string "    movq xmm0, rax\n    cvtsi2sd xmm1, rbx\n    ucomisd xmm0, xmm1\n"
str_fsetb:            .string "    setb al\n    movzx rax, al\n"
str_fsetbe:           .string "    setbe al\n    movzx rax, al\n"
str_fseta:            .string "    seta al\n    movzx rax, al\n"
str_fsetae:           .string "    setae al\n    movzx rax, al\n"

str_add_rax_rbx:      .string "    add rax, rbx\n    jo __rubix_overflow_error\n"
str_sub_rax_rbx:      .string "    sub rax, rbx\n    jo __rubix_overflow_error\n"
str_imul_rax_rbx:     .string "    imul rax, rbx\n    jo __rubix_overflow_error\n"
str_div_rax_rbx:      .string "    cmp rbx, 0\n    je __rubix_div_zero_error\n    cqo\n    idiv rbx\n"
str_mod_rax_rbx:      .string "    cmp rbx, 0\n    je __rubix_div_zero_error\n    cqo\n    idiv rbx\n    mov rax, rdx\n"

str_cmp_rax_zero_je:  .string "    cmp rax, 0\n    je .L_else_"
str_jmp_end:          .string "    jmp .L_end_"
str_label_else:       .string ".L_else_"
str_label_end:        .string ".L_end_"

str_label_loop:       .string ".L_loop_"
str_cmp_rax_zero_je_loop: .string "    cmp rax, 0\n    je .L_loop_end_"
str_jmp_loop:         .string "    jmp .L_loop_"
str_jmp_loop_end:     .string "    jmp .L_loop_end_"
str_jmp_loop_start:   .string "    jmp .L_loop_"
str_label_loop_end:   .string ".L_loop_end_"

str_mov_rbx_rbp:          .string "    mov rbx, QWORD PTR [rbp - "
str_store_array_elem:     .string "    pop rcx\n    cmp rcx, 0\n    jl __rubix_bounds_error\n    cmp rcx, QWORD PTR [rbx - 8]\n    jge __rubix_bounds_error\n    mov QWORD PTR [rbx + rcx * 8], rax\n"
str_load_array_elem:      .string "    cmp rax, 0\n    jl __rubix_bounds_error\n    cmp rax, QWORD PTR [rbx - 8]\n    jge __rubix_bounds_error\n    mov rax, QWORD PTR [rbx + rax * 8]\n"
str_mov_rdi_imm:          .string "    mov rdi, "
str_call_alloc_save_rbx:  .string "    call __rubix_alloc\n    mov rbx, rax\n"
str_call_alloc:           .string "    mov rdi, rax\n    call __rubix_alloc\n"
str_mov_rax_rbx:          .string "    mov rax, rbx\n"
str_pop_rdx:              .string "    pop rdx\n"
str_pop_rdi:              .string "    pop rdi\n"
str_mov_rsi_rax:          .string "    mov rsi, rax\n"
str_mov_qword_rbx_disp:   .string "    mov QWORD PTR [rbx + "
str_close_bracket_rdx:    .string "], rdx\n"

str_mov_rax_one:          .string "    mov rax, 1\n"
str_logical_not:          .string "    test rax, rax\n    sete al\n    movzx rax, al\n"
str_cmp_rax_zero_jne:     .string "    cmp rax, 0\n    jne .L_or_true_"
str_or_eval_part:         .string "    cmp rax, 0\n    setne al\n    movzx rax, al\n    jmp .L_or_end_"
str_label_or_true:        .string ".L_or_true_"
str_label_or_end:         .string ".L_or_end_"
str_cmp_rax_zero_je_and:  .string "    cmp rax, 0\n    je .L_and_false_"
str_and_eval_part:        .string "    cmp rax, 0\n    setne al\n    movzx rax, al\n    jmp .L_and_end_"
str_label_and_false:      .string ".L_and_false_"
str_label_and_end:        .string ".L_and_end_"

str_fn_print:         .string "print"
str_fn_print_str:     .string "print_str"
str_fn_print_char:    .string "print_char"
str_fn_alloc:         .string "alloc"
str_fn_free:          .string "free"
str_call_print_int:   .string "    mov rdi, rax\n    call __rubix_print_int\n    xor rax, rax\n"
str_call_print_char:  .string "    mov rdi, rax\n    call __rubix_print_char\n    xor rax, rax\n"
str_call_free:        .string "    call __rubix_free\n    xor rax, rax\n"
str_lea_rdi_lc:       .string "    lea rdi, [.LC"
str_lea_rax_lc:       .string "    lea rax, [.LC"
str_mov_rsi_imm:      .string "    mov rsi, "
str_call_rubix_print_str: .string "    call __rubix_print_str\n    xor rax, rax\n"
str_call_puts:        .string "    mov rdi, rax\n    call puts\n    xor rax, rax\n"
str_pop_reg:          .string "    pop "
str_call:             .string "    call "
str_add_rsp:          .string "    add rsp, "

str_mov_reg_rsp:      .string "    mov "
str_rsp_disp_bracket: .string ", QWORD PTR [rsp + "
str_swap_part1:       .string "    mov rax, QWORD PTR [rsp + "
str_swap_part2:       .string "]\n    mov r10, QWORD PTR [rsp + "
str_swap_part3:       .string "]\n    mov QWORD PTR [rsp + "
str_swap_part4:       .string "], r10\n    mov QWORD PTR [rsp + "

reg_rdi: .string "rdi"
reg_rsi: .string "rsi"
reg_rdx: .string "rdx"
reg_rcx: .string "rcx"
reg_r8:  .string "r8"
reg_r9:  .string "r9"

.align 8
param_regs:
    .quad reg_rdi
    .quad reg_rsi
    .quad reg_rdx
    .quad reg_rcx
    .quad reg_r8
    .quad reg_r9

msg_err_expected_fn:         .string "Expected function definition ('fn')"
msg_err_expected_fn_name:    .string "Expected function name identifier"
msg_err_expected_lparen:     .string "Expected '('"
msg_err_expected_rparen:     .string "Expected ')'"
msg_err_expected_lbrace:     .string "Expected '{'"
msg_err_expected_rbrace:     .string "Expected '}'"
msg_err_expected_param_name: .string "Expected parameter name identifier"
msg_err_too_many_params:     .string "Too many parameters (maximum 64 supported)"
msg_err_unexpected_eof:      .string "Unexpected end of file"
msg_err_unexpected_stmt:     .string "Unexpected token in statement"
msg_err_expected_let_ident:  .string "Expected identifier after 'let'"
msg_err_expected_assign:     .string "Expected '=' in variable assignment"
msg_err_undef_var:           .string "Undefined variable"
msg_err_expected_expr:       .string "Expected expression"
msg_err_expected_str_arg:    .string "Expected string literal argument in print_str"
msg_err_too_many_args:       .string "Too many arguments in function call (maximum 64 supported)"
msg_err_redef_main:          .string "Redefinition of main"
msg_err_expected_rbracket:   .string "Expected ']'"
msg_err_expected_comma:      .string "Expected ','"
msg_err_expected_semi:       .string "Expected ';'"
msg_err_undef_field:         .string "Undefined struct field"

str_file_prefix:        .string ".file 1 \""
str_file_suffix:        .string "\"\n"
str_default_dbg_file:   .string "rubix_input.ix"
str_loc_prefix:         .string "    .loc 1 "
str_loc_suffix:         .string " 0\n"

str_mov_rax_lc_qword:   .string "    mov rax, QWORD PTR [.LC"
str_mov_rbx_field:      .string "    mov QWORD PTR [rbx + "
str_close_bracket_comma_rax: .string "], rax\n"
str_call_alloc_push:    .string "    call __rubix_alloc\n    push rax\n"
str_mov_rbx_rsp:        .string "    mov rbx, [rsp]\n"
str_mov_rax_rax_field:  .string "    mov rax, QWORD PTR [rax + "

str_fn_print_float:     .string "print_float"
str_call_print_float:   .string "    mov rdi, rax\n    movq xmm0, rax\n    call __rubix_print_float\n    xor rax, rax\n"
str_pop_rax:            .string "    pop rax\n"

str_fadd:            .string "    movq xmm0, rax\n    movq xmm1, rbx\n    addsd xmm0, xmm1\n    movq rax, xmm0\n"
str_fadd_lhs_int:    .string "    cvtsi2sd xmm0, rax\n    movq xmm1, rbx\n    addsd xmm0, xmm1\n    movq rax, xmm0\n"
str_fadd_rhs_int:    .string "    movq xmm0, rax\n    cvtsi2sd xmm1, rbx\n    addsd xmm0, xmm1\n    movq rax, xmm0\n"

str_fsub:            .string "    movq xmm0, rax\n    movq xmm1, rbx\n    subsd xmm0, xmm1\n    movq rax, xmm0\n"
str_fsub_lhs_int:    .string "    cvtsi2sd xmm0, rax\n    movq xmm1, rbx\n    subsd xmm0, xmm1\n    movq rax, xmm0\n"
str_fsub_rhs_int:    .string "    movq xmm0, rax\n    cvtsi2sd xmm1, rbx\n    subsd xmm0, xmm1\n    movq rax, xmm0\n"

str_fmul:            .string "    movq xmm0, rax\n    movq xmm1, rbx\n    mulsd xmm0, xmm1\n    movq rax, xmm0\n"
str_fmul_lhs_int:    .string "    cvtsi2sd xmm0, rax\n    movq xmm1, rbx\n    mulsd xmm0, xmm1\n    movq rax, xmm0\n"
str_fmul_rhs_int:    .string "    movq xmm0, rax\n    cvtsi2sd xmm1, rbx\n    mulsd xmm0, xmm1\n    movq rax, xmm0\n"

str_fdiv:            .string "    movq xmm0, rax\n    movq xmm1, rbx\n    divsd xmm0, xmm1\n    movq rax, xmm0\n"
str_fdiv_lhs_int:    .string "    cvtsi2sd xmm0, rax\n    movq xmm1, rbx\n    divsd xmm0, xmm1\n    movq rax, xmm0\n"
str_fdiv_rhs_int:    .string "    movq xmm0, rax\n    cvtsi2sd xmm1, rbx\n    divsd xmm0, xmm1\n    movq rax, xmm0\n"

msg_err_float_modulo: .string "Floating point modulo is not supported"
str_float_prefix:    .string "float_"
str_int_to_float:    .string "int_to_float"
str_float_to_int:    .string "float_to_int"
str_int_to_float_rax: .string "    call int_to_float\n"
str_float_to_int_rax: .string "    call float_to_int\n"
