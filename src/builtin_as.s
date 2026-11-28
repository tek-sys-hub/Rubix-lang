# ==============================================================================
# Rubix Built-In x86-64 Assembler (Intel Syntax, Zero External Dependencies)
# Encodes .text, .rodata/.data, and .bss sections with hash-indexed symbol table
# and PC/RIP-relative relocation fixup records.
# ==============================================================================
.intel_syntax noprefix

.equ BA_SEC_TEXT, 0
.equ BA_SEC_DATA, 1
.equ BA_SEC_BSS,  2

.equ BA_MAX_TEXT,    4194304
.equ BA_MAX_DATA,    2097152
.equ BA_MAX_STRPOOL, 524288
.equ BA_MAX_SYMS,    8192
.equ BA_HASH_SIZE,   16384
.equ BA_HASH_MASK,   16383
.equ BA_MAX_RELOCS,  65536

.equ BA_SYM_DEFINED, 0x100
.equ BA_SYM_GLOBAL,  0x200

.equ BA_OP_NONE, 0
.equ BA_OP_REG,  1
.equ BA_OP_IMM,  2
.equ BA_OP_SYM,  3
.equ BA_OP_MEM,  4

# Operand struct layout (64 bytes):
#   +0:  kind       (0=none, 1=reg, 2=imm, 3=sym, 4=mem)
#   +8:  reg_num    (0..15) / sym_idx
#   +16: size       (1,2,4,8,16 for reg; 0,1,2,4,8 for mem)
#   +24: flags      (reg: bit0=needs_rex, bit1=high_byte; mem: seg_prefix)
#   +32: imm_or_disp (int64)
#   +40: base_reg   (-1 or 0..15; -2 if RIP-sym)
#   +48: index_reg  (-1 or 0..15)
#   +56: scale      (1,2,4,8)

.bss
.align 16
.globl asm_text_buf, asm_text_len, asm_data_buf, asm_data_len, asm_bss_len
.globl asm_syms, asm_sym_count, asm_sym_strpool, asm_sym_strpool_len
.globl asm_relocs, asm_reloc_count

asm_text_buf:        .skip BA_MAX_TEXT
asm_text_len:        .quad 0
asm_data_buf:        .skip BA_MAX_DATA
asm_data_len:        .quad 0
asm_bss_len:         .quad 0
asm_cur_sec:         .quad 0

asm_sym_strpool:     .skip BA_MAX_STRPOOL
asm_sym_strpool_len: .quad 0
# Symbol entry (32 bytes): +0 name_off, +8 name_len, +16 sec_flags, +24 value
asm_syms:            .skip (BA_MAX_SYMS * 32)
asm_sym_count:       .quad 0
asm_sym_hash:        .skip (BA_HASH_SIZE * 4)

# Reloc entry (24 bytes): +0 patch_off, +8 next_rip_off, +16 sym_idx
asm_relocs:          .skip (BA_MAX_RELOCS * 24)
asm_reloc_count:     .quad 0
asm_pending_reloc:   .quad 0
asm_line_num:        .quad 0

.align 16
ba_op1:              .skip 64
ba_op2:              .skip 64
ba_op3:              .skip 64
ba_mnem_buf:         .skip 64
ba_tok_buf:          .skip 128

.text

# ------------------------------------------------------------------------------
# ba_reset() - Reset assembler/linker sections, symbols, and relocations
# ------------------------------------------------------------------------------
.globl ba_reset
ba_reset:
    push rbp
    mov rbp, rsp
    push rdi
    push rcx
    push rax

    mov QWORD PTR [asm_text_len], 0
    mov QWORD PTR [asm_data_len], 0
    mov QWORD PTR [asm_bss_len], 0
    mov QWORD PTR [asm_cur_sec], BA_SEC_TEXT
    mov QWORD PTR [asm_sym_strpool_len], 0
    mov QWORD PTR [asm_sym_count], 0
    mov QWORD PTR [asm_reloc_count], 0
    mov QWORD PTR [asm_pending_reloc], -1

    lea rdi, [asm_sym_hash]
    mov ecx, BA_HASH_SIZE
    mov eax, -1
    cld
    rep stosd

    pop rax
    pop rcx
    pop rdi
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------------------------
# Section emission helpers
# ------------------------------------------------------------------------------
ba_emit_text_u8:
    mov rax, [asm_text_len]
    cmp rax, BA_MAX_TEXT
    jge .Lba_err_overflow
    lea rcx, [asm_text_buf]
    mov [rcx + rax], dil
    inc rax
    mov [asm_text_len], rax
    ret

ba_emit_text_u32:
    mov rax, [asm_text_len]
    lea rdx, [rax + 4]
    cmp rdx, BA_MAX_TEXT
    jge .Lba_err_overflow
    lea rcx, [asm_text_buf]
    mov [rcx + rax], edi
    mov [asm_text_len], rdx
    ret

ba_emit_text_u64:
    mov rax, [asm_text_len]
    lea rdx, [rax + 8]
    cmp rdx, BA_MAX_TEXT
    jge .Lba_err_overflow
    lea rcx, [asm_text_buf]
    mov [rcx + rax], rdi
    mov [asm_text_len], rdx
    ret

ba_emit_sec_u8:
    mov rax, [asm_cur_sec]
    cmp rax, BA_SEC_TEXT
    je ba_emit_text_u8
    cmp rax, BA_SEC_BSS
    je .Lba_sec_u8_bss
    mov rax, [asm_data_len]
    cmp rax, BA_MAX_DATA
    jge .Lba_err_overflow
    lea rcx, [asm_data_buf]
    mov [rcx + rax], dil
    inc rax
    mov [asm_data_len], rax
    ret
.Lba_sec_u8_bss:
    inc QWORD PTR [asm_bss_len]
    ret

ba_emit_sec_u64:
    mov rax, [asm_cur_sec]
    cmp rax, BA_SEC_TEXT
    je ba_emit_text_u64
    cmp rax, BA_SEC_BSS
    je .Lba_sec_u64_bss
    mov rax, [asm_data_len]
    lea rdx, [rax + 8]
    cmp rdx, BA_MAX_DATA
    jge .Lba_err_overflow
    lea rcx, [asm_data_buf]
    mov [rcx + rax], rdi
    mov [asm_data_len], rdx
    ret
.Lba_sec_u64_bss:
    add QWORD PTR [asm_bss_len], 8
    ret

# ba_align_sec(rdi: align_pow2)
ba_align_sec:
    cmp rdi, 1
    jle .Lba_align_done
    mov rcx, rdi
    dec rcx
    mov rax, [asm_cur_sec]
    cmp rax, BA_SEC_TEXT
    je .Lba_align_text
    cmp rax, BA_SEC_BSS
    je .Lba_align_bss
.Lba_align_data_lp:
    mov rax, [asm_data_len]
    test rax, rcx
    jz .Lba_align_done
    push rcx
    xor rdi, rdi
    call ba_emit_sec_u8
    pop rcx
    jmp .Lba_align_data_lp
.Lba_align_text:
    mov rax, [asm_text_len]
    test rax, rcx
    jz .Lba_align_done
    push rcx
    mov rdi, 0x90
    call ba_emit_text_u8
    pop rcx
    jmp .Lba_align_text
.Lba_align_bss:
    mov rax, [asm_bss_len]
    add rax, rcx
    not rcx
    and rax, rcx
    mov [asm_bss_len], rax
.Lba_align_done:
    ret

# ------------------------------------------------------------------------------
# Hash-indexed Symbol Table & Relocations
# ba_intern_sym(rdi: ptr, rsi: len) -> rax: sym_idx
# ------------------------------------------------------------------------------
.globl ba_intern_sym
ba_intern_sym:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi
    mov r13, rsi

    # FNV-1a 32-bit hash
    mov eax, 2166136261
    xor rcx, rcx
.Lba_hash_lp:
    cmp rcx, r13
    jge .Lba_hash_done
    movzx edx, BYTE PTR [r12 + rcx]
    xor eax, edx
    imul eax, eax, 16777619
    inc rcx
    jmp .Lba_hash_lp
.Lba_hash_done:
    and eax, BA_HASH_MASK
    mov r14d, eax               # bucket index

.Lba_probe_lp:
    lea rbx, [asm_sym_hash]
    movsxd r15, DWORD PTR [rbx + r14 * 4]
    cmp r15, -1
    je .Lba_sym_insert

    # Compare against asm_syms[r15]
    mov rax, r15
    shl rax, 5
    lea rbx, [asm_syms + rax]
    cmp [rbx + 8], r13
    jne .Lba_probe_next
    mov rdi, [rbx + 0]
    lea rdi, [asm_sym_strpool + rdi]
    xor rcx, rcx
.Lba_scmp_lp:
    cmp rcx, r13
    jge .Lba_sym_found
    mov al, [rdi + rcx]
    cmp al, [r12 + rcx]
    jne .Lba_probe_next
    inc rcx
    jmp .Lba_scmp_lp

.Lba_probe_next:
    inc r14d
    and r14d, BA_HASH_MASK
    jmp .Lba_probe_lp

.Lba_sym_insert:
    mov r15, [asm_sym_count]
    cmp r15, BA_MAX_SYMS
    jge .Lba_err_overflow

    mov rax, [asm_sym_strpool_len]
    lea rdx, [rax + r13 + 1]
    cmp rdx, BA_MAX_STRPOOL
    jge .Lba_err_overflow

    # Copy name to strpool
    lea rdi, [asm_sym_strpool + rax]
    mov rsi, r12
    mov rdx, r13
    call memcpy_simple
    mov rax, [asm_sym_strpool_len]
    lea rdi, [asm_sym_strpool + rax]
    mov BYTE PTR [rdi + r13], 0

    # Fill asm_syms[r15]
    mov rcx, r15
    shl rcx, 5
    lea rbx, [asm_syms + rcx]
    mov [rbx + 0], rax          # name_off
    mov [rbx + 8], r13          # name_len
    mov QWORD PTR [rbx + 16], 0 # sec_flags
    mov QWORD PTR [rbx + 24], 0 # value

    lea rcx, [rax + r13 + 1]
    mov [asm_sym_strpool_len], rcx
    inc QWORD PTR [asm_sym_count]

    lea rbx, [asm_sym_hash]
    mov [rbx + r14 * 4], r15d

.Lba_sym_found:
    mov rax, r15
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# ba_define_sym(rdi: ptr, rsi: len)
ba_define_sym:
    push rbp
    mov rbp, rsp
    push rbx
    call ba_intern_sym
    shl rax, 5
    lea rbx, [asm_syms + rax]

    # If already defined, ignore duplicate (e.g. merged runtime symbols) unless first definition
    mov rcx, [rbx + 16]
    test rcx, BA_SYM_DEFINED
    jnz .Lba_def_keep

    and rcx, BA_SYM_GLOBAL      # preserve global bit if .globl came earlier
    mov rdx, [asm_cur_sec]
    or rcx, rdx
    or rcx, BA_SYM_DEFINED
    mov [rbx + 16], rcx

    cmp rdx, BA_SEC_TEXT
    je .Lba_def_text
    cmp rdx, BA_SEC_BSS
    je .Lba_def_bss
    mov rax, [asm_data_len]
    mov [rbx + 24], rax
    jmp .Lba_def_keep
.Lba_def_text:
    mov rax, [asm_text_len]
    mov [rbx + 24], rax
    jmp .Lba_def_keep
.Lba_def_bss:
    mov rax, [asm_bss_len]
    mov [rbx + 24], rax
.Lba_def_keep:
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# ba_add_reloc(rdi: patch_off, rsi: next_rip_off, rdx: sym_idx) -> rax: reloc_idx
.globl ba_add_reloc
ba_add_reloc:
    mov rax, [asm_reloc_count]
    cmp rax, BA_MAX_RELOCS
    jge .Lba_err_overflow
    imul rcx, rax, 24
    lea r8, [asm_relocs + rcx]
    mov [r8 + 0], rdi
    mov [r8 + 8], rsi
    mov [r8 + 16], rdx
    inc QWORD PTR [asm_reloc_count]
    ret

ba_finish_pending_reloc:
    mov rax, [asm_pending_reloc]
    cmp rax, 0
    jl .Lba_fpr_done
    imul rcx, rax, 24
    lea r8, [asm_relocs + rcx]
    mov rdx, [asm_text_len]
    mov [r8 + 8], rdx
    mov QWORD PTR [asm_pending_reloc], -1
.Lba_fpr_done:
    ret

# ------------------------------------------------------------------------------
# ba_find_sym_vaddr(rdi: ptr, rsi: len, rdx: text_va, rcx: data_va, r8: bss_va)
# Returns rax = virtual address, or -1 if not defined
# ------------------------------------------------------------------------------
.globl ba_find_sym_vaddr
ba_find_sym_vaddr:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    push r14
    mov r12, rdx
    mov r13, rcx
    mov r14, r8
    call ba_intern_sym
    shl rax, 5
    lea rcx, [asm_syms + rax]
    mov rdx, [rcx + 16]
    test rdx, BA_SYM_DEFINED
    jz .Lba_fsv_undef
    and rdx, 0xFF
    mov rax, [rcx + 24]
    cmp rdx, BA_SEC_TEXT
    je .Lba_fsv_text
    cmp rdx, BA_SEC_DATA
    je .Lba_fsv_data
    add rax, r14
    jmp .Lba_fsv_done
.Lba_fsv_text:
    add rax, r12
    jmp .Lba_fsv_done
.Lba_fsv_data:
    add rax, r13
    jmp .Lba_fsv_done
.Lba_fsv_undef:
    mov rax, -1
.Lba_fsv_done:
    pop r14
    pop r13
    pop r12
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------------------------
# ba_resolve_relocs(rdi: text_va, rsi: data_va, rdx: bss_va)
# ------------------------------------------------------------------------------
.globl ba_resolve_relocs
ba_resolve_relocs:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi                # text_va
    mov r13, rsi                # data_va
    mov r14, rdx                # bss_va
    xor r15, r15                # i = 0

.Lba_rel_lp:
    cmp r15, [asm_reloc_count]
    jge .Lba_rel_done

    imul rcx, r15, 24
    lea rbx, [asm_relocs + rcx]
    mov r8, [rbx + 0]           # patch_off
    mov r9, [rbx + 8]           # next_rip_off
    mov rax, [rbx + 16]         # sym_idx

    shl rax, 5
    lea rcx, [asm_syms + rax]
    mov rdx, [rcx + 16]
    test rdx, BA_SYM_DEFINED
    jz .Lba_err_undef_sym

    and rdx, 0xFF
    mov rax, [rcx + 24]
    cmp rdx, BA_SEC_TEXT
    je .Lba_rel_t
    cmp rdx, BA_SEC_DATA
    je .Lba_rel_d
    add rax, r14
    jmp .Lba_rel_calc
.Lba_rel_t:
    add rax, r12
    jmp .Lba_rel_calc
.Lba_rel_d:
    add rax, r13

.Lba_rel_calc:
    add r9, r12                 # next_rip_va = text_va + next_rip_off
    sub rax, r9                 # S - next_rip_va
    lea rcx, [asm_text_buf]
    mov [rcx + r8], eax

    inc r15
    jmp .Lba_rel_lp

.Lba_rel_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

.Lba_err_undef_sym:
    push rcx
    lea rdi, [ba_msg_undef]
    call print_err
    pop rcx
    mov rax, [rcx + 0]
    lea rdi, [asm_sym_strpool + rax]
    call print_err
    lea rdi, [ba_msg_nl]
    call print_err
    mov rax, SYS_EXIT
    mov rdi, 1
    syscall

.Lba_err_overflow:
    lea rdi, [msg_err_emit_overflow]
    xor rsi, rsi
    call compiler_panic

.Lba_err_syntax:
    lea rdi, [ba_msg_syntax]
    call print_err
    lea rdi, [ba_mnem_buf]
    call print_err
    lea rdi, [ba_msg_nl]
    call print_err
    mov rax, SYS_EXIT
    mov rdi, 1
    syscall

# ------------------------------------------------------------------------------
# Lexical Helpers on Line Slice: r12 = text_base, r8 = cur_pos, r9 = line_end
# ------------------------------------------------------------------------------
ba_skip_ws:
.Lba_sw_lp:
    cmp r8, r9
    jge .Lba_sw_done
    movzx eax, BYTE PTR [r12 + r8]
    cmp al, ' '
    je .Lba_sw_adv
    cmp al, 9
    je .Lba_sw_adv
    cmp al, 13
    je .Lba_sw_adv
    ret
.Lba_sw_adv:
    inc r8
    jmp .Lba_sw_lp
.Lba_sw_done:
    ret

# ba_is_sym_char(al) -> zf=0 (eax=1) if valid symbol char [A-Za-z0-9_.$]
ba_is_sym_char:
    cmp al, 'a'
    jl .Lba_isc_upper
    cmp al, 'z'
    jle .Lba_isc_yes
.Lba_isc_upper:
    cmp al, 'A'
    jl .Lba_isc_digit
    cmp al, 'Z'
    jle .Lba_isc_yes
.Lba_isc_digit:
    cmp al, '0'
    jl .Lba_isc_other
    cmp al, '9'
    jle .Lba_isc_yes
.Lba_isc_other:
    cmp al, '_'
    je .Lba_isc_yes
    cmp al, '.'
    je .Lba_isc_yes
    cmp al, '$'
    je .Lba_isc_yes
    xor eax, eax
    ret
.Lba_isc_yes:
    mov eax, 1
    ret

# ba_parse_int64() -> rax: value (advances r8)
ba_parse_int64:
    push rbx
    push r10
    call ba_skip_ws
    xor rax, rax
    mov r10, 1                  # sign
    cmp r8, r9
    jge .Lba_pi_done

    movzx ecx, BYTE PTR [r12 + r8]
    cmp cl, '\''
    je .Lba_pi_char
    cmp cl, '-'
    je .Lba_pi_neg
    cmp cl, '+'
    je .Lba_pi_pos
    jmp .Lba_pi_chk_hex

.Lba_pi_neg:
    mov r10, -1
    inc r8
    jmp .Lba_pi_chk_hex
.Lba_pi_pos:
    inc r8

.Lba_pi_chk_hex:
    call ba_skip_ws
    xor rax, rax
    lea rcx, [r8 + 2]
    cmp rcx, r9
    jg .Lba_pi_dec
    cmp BYTE PTR [r12 + r8], '0'
    jne .Lba_pi_dec
    movzx ecx, BYTE PTR [r12 + r8 + 1]
    or cl, 0x20
    cmp cl, 'x'
    jne .Lba_pi_dec
    add r8, 2
.Lba_pi_hex_lp:
    cmp r8, r9
    jge .Lba_pi_apply_sign
    movzx ecx, BYTE PTR [r12 + r8]
    cmp cl, '0'
    jl .Lba_pi_apply_sign
    cmp cl, '9'
    jle .Lba_pi_hex_d
    or cl, 0x20
    cmp cl, 'a'
    jl .Lba_pi_apply_sign
    cmp cl, 'f'
    jg .Lba_pi_apply_sign
    sub cl, 'a' - 10
    jmp .Lba_pi_hex_acc
.Lba_pi_hex_d:
    sub cl, '0'
.Lba_pi_hex_acc:
    shl rax, 4
    movzx ecx, cl
    or rax, rcx
    inc r8
    jmp .Lba_pi_hex_lp

.Lba_pi_dec:
    cmp r8, r9
    jge .Lba_pi_apply_sign
    movzx ecx, BYTE PTR [r12 + r8]
    cmp cl, '0'
    jl .Lba_pi_apply_sign
    cmp cl, '9'
    jg .Lba_pi_apply_sign
    sub cl, '0'
    imul rax, rax, 10
    movzx ecx, cl
    add rax, rcx
    inc r8
    jmp .Lba_pi_dec

.Lba_pi_char:
    inc r8                      # skip opening '
    cmp r8, r9
    jge .Lba_pi_done
    movzx eax, BYTE PTR [r12 + r8]
    inc r8
    cmp al, '\\'
    jne .Lba_pi_char_end
    cmp r8, r9
    jge .Lba_pi_done
    movzx eax, BYTE PTR [r12 + r8]
    inc r8
    cmp al, 'n'
    jne .Lba_pi_c_t
    mov eax, 10
    jmp .Lba_pi_char_end
.Lba_pi_c_t:
    cmp al, 't'
    jne .Lba_pi_c_r
    mov eax, 9
    jmp .Lba_pi_char_end
.Lba_pi_c_r:
    cmp al, 'r'
    jne .Lba_pi_c_0
    mov eax, 13
    jmp .Lba_pi_char_end
.Lba_pi_c_0:
    cmp al, '0'
    jne .Lba_pi_char_end
    xor eax, eax
.Lba_pi_char_end:
    cmp r8, r9
    jge .Lba_pi_done
    cmp BYTE PTR [r12 + r8], '\''
    jne .Lba_pi_done
    inc r8
    jmp .Lba_pi_done

.Lba_pi_apply_sign:
    cmp r10, -1
    jne .Lba_pi_done
    neg rax
.Lba_pi_done:
    pop r10
    pop rbx
    ret

# ------------------------------------------------------------------------------
# ba_parse_double_bits() -> rax: IEEE-754 binary64 bits (advances r8)
# ------------------------------------------------------------------------------
ba_parse_double_bits:
    push rbx
    push r13
    push r14
    push r15

    call ba_skip_ws
    xor r13, r13                # sign bit (0 or 1)
    cmp r8, r9
    jge .Lba_pd_zero
    movzx eax, BYTE PTR [r12 + r8]
    cmp al, '-'
    jne .Lba_pd_chk_plus
    mov r13, 1
    inc r8
    jmp .Lba_pd_digits_init
.Lba_pd_chk_plus:
    cmp al, '+'
    jne .Lba_pd_digits_init
    inc r8

.Lba_pd_digits_init:
    xor rax, rax                # mantissa (up to 16 sig digits)
    xor r14, r14                # frac_digits
    xor r15, r15                # sig_digits
    xor ebx, ebx                # seen_dot

.Lba_pd_lp:
    cmp r8, r9
    jge .Lba_pd_conv
    movzx ecx, BYTE PTR [r12 + r8]
    cmp cl, '.'
    je .Lba_pd_dot
    cmp cl, '0'
    jl .Lba_pd_conv
    cmp cl, '9'
    jg .Lba_pd_conv
    sub cl, '0'
    inc r8
    cmp r15, 16
    jge .Lba_pd_extra_digit
    imul rax, rax, 10
    movzx ecx, cl
    add rax, rcx
    test rax, rax
    jz .Lba_pd_chk_frac_zero
    inc r15
.Lba_pd_chk_frac_zero:
    test ebx, ebx
    jz .Lba_pd_lp
    inc r14
    jmp .Lba_pd_lp

.Lba_pd_extra_digit:
    # Beyond 16 sig digits: if before dot, decrement frac_digits (multiply by 10 later)
    test ebx, ebx
    jnz .Lba_pd_lp
    dec r14
    jmp .Lba_pd_lp

.Lba_pd_dot:
    mov ebx, 1
    inc r8
    jmp .Lba_pd_lp

.Lba_pd_conv:
    cvtsi2sd xmm0, rax
    cmp r14, 0
    je .Lba_pd_sign
    jl .Lba_pd_mul10

    # Divide by 10^r14 (chunked up to 10^15 per step for exactness)
.Lba_pd_div_lp:
    cmp r14, 0
    jle .Lba_pd_sign
    mov rcx, r14
    cmp rcx, 15
    jle .Lba_pd_div_step
    mov rcx, 15
.Lba_pd_div_step:
    sub r14, rcx
    mov rdx, 1
.Lba_pd_p10_d:
    test rcx, rcx
    jz .Lba_pd_do_div
    imul rdx, rdx, 10
    dec rcx
    jmp .Lba_pd_p10_d
.Lba_pd_do_div:
    cvtsi2sd xmm1, rdx
    divsd xmm0, xmm1
    jmp .Lba_pd_div_lp

.Lba_pd_mul10:
    neg r14
.Lba_pd_mul_lp:
    cmp r14, 0
    jle .Lba_pd_sign
    mov rdx, 10
    cvtsi2sd xmm1, rdx
    mulsd xmm0, xmm1
    dec r14
    jmp .Lba_pd_mul_lp

.Lba_pd_sign:
    movq rax, xmm0
    test r13, r13
    jz .Lba_pd_ret
    mov rdx, 0x8000000000000000
    xor rax, rdx
    jmp .Lba_pd_ret

.Lba_pd_zero:
    xor rax, rax
.Lba_pd_ret:
    pop r15
    pop r14
    pop r13
    pop rbx
    ret

# ------------------------------------------------------------------------------
# ba_try_parse_reg(rdi: str_ptr, rsi: str_len)
# Returns rax = 1 if matched (rcx = reg_num, rdx = reg_size, r10 = reg_flags), else 0
# ------------------------------------------------------------------------------
ba_try_parse_reg:
    cmp rsi, 2
    jl .Lba_pr_no
    cmp rsi, 5
    jg .Lba_pr_no

    # Check xmm0..xmm15
    cmp rsi, 4
    jl .Lba_pr_gpr
    cmp BYTE PTR [rdi], 'x'
    jne .Lba_pr_gpr
    cmp BYTE PTR [rdi + 1], 'm'
    jne .Lba_pr_gpr
    cmp BYTE PTR [rdi + 2], 'm'
    jne .Lba_pr_gpr
    movzx ecx, BYTE PTR [rdi + 3]
    sub ecx, '0'
    cmp ecx, 9
    ja .Lba_pr_no
    cmp rsi, 4
    je .Lba_pr_xmm_ok
    imul ecx, ecx, 10
    movzx eax, BYTE PTR [rdi + 4]
    sub eax, '0'
    cmp eax, 9
    ja .Lba_pr_no
    add ecx, eax
    cmp ecx, 15
    ja .Lba_pr_no
.Lba_pr_xmm_ok:
    mov edx, 16
    xor r10d, r10d
    mov eax, 1
    ret

.Lba_pr_gpr:
    # Check r8..r15 (+ optional d/w/b suffix)
    cmp BYTE PTR [rdi], 'r'
    jne .Lba_pr_classic
    movzx ecx, BYTE PTR [rdi + 1]
    cmp cl, '8'
    je .Lba_pr_r8_9
    cmp cl, '9'
    je .Lba_pr_r8_9
    cmp cl, '1'
    jne .Lba_pr_classic64
    cmp rsi, 3
    jl .Lba_pr_no
    movzx ecx, BYTE PTR [rdi + 2]
    cmp cl, '0'
    jl .Lba_pr_no
    cmp cl, '5'
    jg .Lba_pr_no
    sub ecx, '0'
    add ecx, 10
    mov eax, 3                  # suffix index
    jmp .Lba_pr_rnew_sfx

.Lba_pr_r8_9:
    sub ecx, '0'
    mov eax, 2                  # suffix index
.Lba_pr_rnew_sfx:
    cmp rax, rsi
    je .Lba_pr_rnew_64
    lea rdx, [rax + 1]
    cmp rdx, rsi
    jne .Lba_pr_no
    movzx eax, BYTE PTR [rdi + rax]
    cmp al, 'd'
    je .Lba_pr_rnew_32
    cmp al, 'w'
    je .Lba_pr_rnew_16
    cmp al, 'b'
    je .Lba_pr_rnew_8
    jmp .Lba_pr_no
.Lba_pr_rnew_64:
    mov edx, 8
    xor r10d, r10d
    mov eax, 1
    ret
.Lba_pr_rnew_32:
    mov edx, 4
    xor r10d, r10d
    mov eax, 1
    ret
.Lba_pr_rnew_16:
    mov edx, 2
    xor r10d, r10d
    mov eax, 1
    ret
.Lba_pr_rnew_8:
    mov edx, 1
    mov r10d, 1                 # needs REX
    mov eax, 1
    ret

.Lba_pr_classic64:
    cmp rsi, 3
    jne .Lba_pr_classic
    mov edx, 8
    xor r10d, r10d
    movzx eax, WORD PTR [rdi + 1]
    cmp ax, 0x7861              # "ax"
    je .Lba_pr_c0
    cmp ax, 0x7863              # "cx"
    je .Lba_pr_c1
    cmp ax, 0x7864              # "dx"
    je .Lba_pr_c2
    cmp ax, 0x7862              # "bx"
    je .Lba_pr_c3
    cmp ax, 0x7073              # "sp"
    je .Lba_pr_c4
    cmp ax, 0x7062              # "bp"
    je .Lba_pr_c5
    cmp ax, 0x6973              # "si"
    je .Lba_pr_c6
    cmp ax, 0x6964              # "di"
    je .Lba_pr_c7
    jmp .Lba_pr_no

.Lba_pr_classic:
    cmp rsi, 3
    je .Lba_pr_3char
    cmp rsi, 2
    je .Lba_pr_2char
    jmp .Lba_pr_no

.Lba_pr_3char:
    cmp BYTE PTR [rdi], 'e'
    je .Lba_pr_e32
    # Check spl, bpl, sil, dil
    cmp BYTE PTR [rdi + 2], 'l'
    jne .Lba_pr_no
    mov edx, 1
    mov r10d, 1                 # needs REX
    movzx eax, WORD PTR [rdi]
    cmp ax, 0x7073              # "sp"
    je .Lba_pr_c4
    cmp ax, 0x7062              # "bp"
    je .Lba_pr_c5
    cmp ax, 0x6973              # "si"
    je .Lba_pr_c6
    cmp ax, 0x6964              # "di"
    je .Lba_pr_c7
    jmp .Lba_pr_no

.Lba_pr_e32:
    mov edx, 4
    xor r10d, r10d
    movzx eax, WORD PTR [rdi + 1]
    cmp ax, 0x7861
    je .Lba_pr_c0
    cmp ax, 0x7863
    je .Lba_pr_c1
    cmp ax, 0x7864
    je .Lba_pr_c2
    cmp ax, 0x7862
    je .Lba_pr_c3
    cmp ax, 0x7073
    je .Lba_pr_c4
    cmp ax, 0x7062
    je .Lba_pr_c5
    cmp ax, 0x6973
    je .Lba_pr_c6
    cmp ax, 0x6964
    je .Lba_pr_c7
    jmp .Lba_pr_no

.Lba_pr_2char:
    xor r10d, r10d
    movzx eax, WORD PTR [rdi]
    # 8-bit low
    mov edx, 1
    cmp ax, 0x6c61              # "al"
    je .Lba_pr_c0
    cmp ax, 0x6c63              # "cl"
    je .Lba_pr_c1
    cmp ax, 0x6c64              # "dl"
    je .Lba_pr_c2
    cmp ax, 0x6c62              # "bl"
    je .Lba_pr_c3
    # 8-bit high
    mov r10d, 2
    cmp ax, 0x6861              # "ah"
    je .Lba_pr_c4
    cmp ax, 0x6863              # "ch"
    je .Lba_pr_c5
    cmp ax, 0x6864              # "dh"
    je .Lba_pr_c6
    cmp ax, 0x6862              # "bh"
    je .Lba_pr_c7
    # 16-bit
    xor r10d, r10d
    mov edx, 2
    cmp ax, 0x7861              # "ax"
    je .Lba_pr_c0
    cmp ax, 0x7863              # "cx"
    je .Lba_pr_c1
    cmp ax, 0x7864              # "dx"
    je .Lba_pr_c2
    cmp ax, 0x7862              # "bx"
    je .Lba_pr_c3
    cmp ax, 0x7073              # "sp"
    je .Lba_pr_c4
    cmp ax, 0x7062              # "bp"
    je .Lba_pr_c5
    cmp ax, 0x6973              # "si"
    je .Lba_pr_c6
    cmp ax, 0x6964              # "di"
    je .Lba_pr_c7
    jmp .Lba_pr_no

.Lba_pr_c0: mov ecx, 0
    mov eax, 1
    ret
.Lba_pr_c1: mov ecx, 1
    mov eax, 1
    ret
.Lba_pr_c2: mov ecx, 2
    mov eax, 1
    ret
.Lba_pr_c3: mov ecx, 3
    mov eax, 1
    ret
.Lba_pr_c4: mov ecx, 4
    mov eax, 1
    ret
.Lba_pr_c5: mov ecx, 5
    mov eax, 1
    ret
.Lba_pr_c6: mov ecx, 6
    mov eax, 1
    ret
.Lba_pr_c7: mov ecx, 7
    mov eax, 1
    ret
.Lba_pr_no:
    xor eax, eax
    ret

# ------------------------------------------------------------------------------
# ba_parse_operand(rdi: op_struct_ptr) - Parses operand at r8..r9
# ------------------------------------------------------------------------------
ba_parse_operand:
    push rbp
    mov rbp, rsp
    push rbx
    push r13
    push r14
    push r15

    mov rbx, rdi
    # Clear operand struct
    mov QWORD PTR [rbx + 0], BA_OP_NONE
    mov QWORD PTR [rbx + 8], 0
    mov QWORD PTR [rbx + 16], 0
    mov QWORD PTR [rbx + 24], 0
    mov QWORD PTR [rbx + 32], 0
    mov QWORD PTR [rbx + 40], -1
    mov QWORD PTR [rbx + 48], -1
    mov QWORD PTR [rbx + 56], 1

    call ba_skip_ws
    cmp r8, r9
    jge .Lba_po_done

    # Check size specifier: BYTE / WORD / DWORD / QWORD PTR
    xor r13d, r13d              # mem_size
    mov r14, r8                 # save pos
    xor rcx, rcx
.Lba_po_w1:
    lea rax, [r8 + rcx]
    cmp rax, r9
    jge .Lba_po_w1_end
    movzx eax, BYTE PTR [r12 + rax]
    call ba_is_sym_char
    test eax, eax
    jz .Lba_po_w1_end
    inc rcx
    jmp .Lba_po_w1
.Lba_po_w1_end:
    cmp rcx, 4
    jne .Lba_po_chk_qword
    mov eax, DWORD PTR [r12 + r8]
    cmp eax, 0x45545942         # "BYTE"
    je .Lba_po_sz1
    cmp eax, 0x44524F57         # "WORD"
    je .Lba_po_sz2
    jmp .Lba_po_not_sz
.Lba_po_chk_qword:
    cmp rcx, 5
    jne .Lba_po_not_sz
    mov eax, DWORD PTR [r12 + r8]
    cmp eax, 0x524F5744         # "DWOR"
    je .Lba_po_sz4
    cmp eax, 0x524F5751         # "QWOR"
    je .Lba_po_sz8
    jmp .Lba_po_not_sz

.Lba_po_sz1: mov r13d, 1
    jmp .Lba_po_skip_ptr
.Lba_po_sz2: mov r13d, 2
    jmp .Lba_po_skip_ptr
.Lba_po_sz4: mov r13d, 4
    jmp .Lba_po_skip_ptr
.Lba_po_sz8: mov r13d, 8

.Lba_po_skip_ptr:
    add r8, rcx
    call ba_skip_ws
    # Optional "PTR"
    lea rax, [r8 + 3]
    cmp rax, r9
    jg .Lba_po_after_ptr
    cmp BYTE PTR [r12 + r8], 'P'
    jne .Lba_po_after_ptr
    cmp BYTE PTR [r12 + r8 + 1], 'T'
    jne .Lba_po_after_ptr
    cmp BYTE PTR [r12 + r8 + 2], 'R'
    jne .Lba_po_after_ptr
    add r8, 3
    call ba_skip_ws
    jmp .Lba_po_after_ptr

.Lba_po_not_sz:
    mov r8, r14

.Lba_po_after_ptr:
    # Check optional "gs:" prefix
    xor r15d, r15d              # seg_prefix
    lea rax, [r8 + 3]
    cmp rax, r9
    jg .Lba_po_chk_bracket
    cmp BYTE PTR [r12 + r8], 'g'
    jne .Lba_po_chk_bracket
    cmp BYTE PTR [r12 + r8 + 1], 's'
    jne .Lba_po_chk_bracket
    cmp BYTE PTR [r12 + r8 + 2], ':'
    jne .Lba_po_chk_bracket
    mov r15d, 0x65
    add r8, 3
    call ba_skip_ws

.Lba_po_chk_bracket:
    cmp BYTE PTR [r12 + r8], '['
    je .Lba_po_mem

    # Check immediate: '-', '+', '\'', or '0'..'9'
    movzx eax, BYTE PTR [r12 + r8]
    cmp al, '-'
    je .Lba_po_imm
    cmp al, '+'
    je .Lba_po_imm
    cmp al, '\''
    je .Lba_po_imm
    cmp al, '0'
    jl .Lba_po_ident
    cmp al, '9'
    jle .Lba_po_imm

.Lba_po_ident:
    mov r14, r8
.Lba_po_id_lp:
    cmp r8, r9
    jge .Lba_po_id_end
    movzx eax, BYTE PTR [r12 + r8]
    call ba_is_sym_char
    test eax, eax
    jz .Lba_po_id_end
    inc r8
    jmp .Lba_po_id_lp
.Lba_po_id_end:
    lea rdi, [r12 + r14]
    mov rsi, r8
    sub rsi, r14
    push rdi
    push rsi
    call ba_try_parse_reg
    pop rsi
    pop rdi
    test eax, eax
    jz .Lba_po_sym
    mov QWORD PTR [rbx + 0], BA_OP_REG
    mov [rbx + 8], rcx
    mov [rbx + 16], rdx
    mov [rbx + 24], r10
    jmp .Lba_po_done

.Lba_po_sym:
    call ba_intern_sym
    mov QWORD PTR [rbx + 0], BA_OP_SYM
    mov [rbx + 8], rax
    jmp .Lba_po_done

.Lba_po_imm:
    call ba_parse_int64
    mov QWORD PTR [rbx + 0], BA_OP_IMM
    mov [rbx + 32], rax
    jmp .Lba_po_done

.Lba_po_mem:
    inc r8                      # skip '['
    mov QWORD PTR [rbx + 0], BA_OP_MEM
    mov [rbx + 16], r13         # mem_size
    mov [rbx + 24], r15         # seg_prefix
    call ba_skip_ws

    # Check if starts with integer displacement (e.g. gs:[0x60])
    movzx eax, BYTE PTR [r12 + r8]
    cmp al, '-'
    je .Lba_po_mem_disp_only
    cmp al, '0'
    jl .Lba_po_mem_first_tok
    cmp al, '9'
    jle .Lba_po_mem_disp_only

.Lba_po_mem_first_tok:
    mov r14, r8
.Lba_po_mft_lp:
    cmp r8, r9
    jge .Lba_po_mft_end
    movzx eax, BYTE PTR [r12 + r8]
    call ba_is_sym_char
    test eax, eax
    jz .Lba_po_mft_end
    inc r8
    jmp .Lba_po_mft_lp
.Lba_po_mft_end:
    lea rdi, [r12 + r14]
    mov rsi, r8
    sub rsi, r14
    push rdi
    push rsi
    call ba_try_parse_reg
    pop rsi
    pop rdi
    test eax, eax
    jz .Lba_po_mem_ripsym

    # First token is base_reg
    mov [rbx + 40], rcx

.Lba_po_mem_terms:
    call ba_skip_ws
    cmp r8, r9
    jge .Lba_po_done
    movzx eax, BYTE PTR [r12 + r8]
    cmp al, ']'
    je .Lba_po_mem_close
    cmp al, '+'
    je .Lba_po_mem_plus
    cmp al, '-'
    je .Lba_po_mem_minus
    inc r8
    jmp .Lba_po_mem_terms

.Lba_po_mem_plus:
    inc r8
    call ba_skip_ws
    movzx eax, BYTE PTR [r12 + r8]
    cmp al, '0'
    jl .Lba_po_mem_plus_id
    cmp al, '9'
    jle .Lba_po_mem_plus_imm
    jmp .Lba_po_mem_plus_id
.Lba_po_mem_plus_imm:
    call ba_parse_int64
    add [rbx + 32], rax
    jmp .Lba_po_mem_terms

.Lba_po_mem_plus_id:
    mov r14, r8
.Lba_po_mpi_lp:
    cmp r8, r9
    jge .Lba_po_mpi_end
    movzx eax, BYTE PTR [r12 + r8]
    call ba_is_sym_char
    test eax, eax
    jz .Lba_po_mpi_end
    inc r8
    jmp .Lba_po_mpi_lp
.Lba_po_mpi_end:
    lea rdi, [r12 + r14]
    mov rsi, r8
    sub rsi, r14
    call ba_try_parse_reg
    mov [rbx + 48], rcx         # index_reg
    call ba_skip_ws
    cmp r8, r9
    jge .Lba_po_done
    cmp BYTE PTR [r12 + r8], '*'
    jne .Lba_po_mem_terms
    inc r8
    call ba_parse_int64
    mov [rbx + 56], rax         # scale
    jmp .Lba_po_mem_terms

.Lba_po_mem_minus:
    inc r8
    call ba_parse_int64
    sub [rbx + 32], rax
    jmp .Lba_po_mem_terms

.Lba_po_mem_ripsym:
    call ba_intern_sym
    mov [rbx + 8], rax          # sym_idx
    mov QWORD PTR [rbx + 40], -2 # RIP-sym marker
    jmp .Lba_po_mem_terms

.Lba_po_mem_disp_only:
    call ba_parse_int64
    mov [rbx + 32], rax
    jmp .Lba_po_mem_terms

.Lba_po_mem_close:
    inc r8                      # skip ']'

.Lba_po_done:
    pop r15
    pop r14
    pop r13
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------------------------
# Instruction Encoding Primitives
# ------------------------------------------------------------------------------
# ba_emit_rex_rr(rdi: w, rsi: reg, rdx: rm, rcx: force_rex)
ba_emit_rex_rr:
    xor eax, eax
    test edi, edi
    jz .Lba_rr_nw
    or eax, 8
.Lba_rr_nw:
    cmp rsi, 8
    jl .Lba_rr_nr
    or eax, 4
.Lba_rr_nr:
    cmp rdx, 8
    jl .Lba_rr_nb
    or eax, 1
.Lba_rr_nb:
    test eax, eax
    jnz .Lba_rr_emit
    test ecx, ecx
    jz .Lba_rr_done
.Lba_rr_emit:
    or eax, 0x40
    mov edi, eax
    call ba_emit_text_u8
.Lba_rr_done:
    ret

# ba_emit_insn_mem:
#   rdi = rex_w (0/1)
#   rsi = simd_pfx (0, 0x66, 0xF2, 0xF3)
#   rdx = op1_byte
#   rcx = op2_byte (-1 if single-byte opcode, else second byte after 0x0F, where rdx=0x0F)
#   r8  = reg_field (0..15)
#   r9  = force_rex (0/1)
#   [rsp+8] -> passed via r10 = mem_op_ptr! (Saves stack args; Note: preserves r8/r9 of caller!)
ba_emit_insn_mem:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov rbx, r10                # mem_op_ptr
    mov r12, rdi                # rex_w
    mov r13, rdx                # op1
    mov r14, rcx                # op2
    mov r15, r8                 # reg_field
    push r9                     # [rbp - 48]: force_rex

    # 1. Optional segment override (gs: = 0x65)
    mov rax, [rbx + 24]
    test rax, rax
    jz .Lba_im_no_seg
    push rsi
    mov rdi, rax
    call ba_emit_text_u8
    pop rsi
.Lba_im_no_seg:
    # 2. Optional mandatory SIMD prefix (66 / F2 / F3)
    test rsi, rsi
    jz .Lba_im_no_simd
    mov rdi, rsi
    call ba_emit_text_u8
.Lba_im_no_simd:
    # 3. REX prefix
    xor eax, eax
    test r12d, r12d
    jz .Lba_im_nw
    or eax, 8
.Lba_im_nw:
    cmp r15, 8
    jl .Lba_im_nr
    or eax, 4
.Lba_im_nr:
    mov rcx, [rbx + 48]         # index_reg
    cmp rcx, 8
    jl .Lba_im_nx
    or eax, 2
.Lba_im_nx:
    mov rcx, [rbx + 40]         # base_reg
    cmp rcx, 8
    jl .Lba_im_nb
    or eax, 1
.Lba_im_nb:
    pop r9                      # force_rex
    test eax, eax
    jnz .Lba_im_emit_rex
    test r9d, r9d
    jz .Lba_im_opcode
.Lba_im_emit_rex:
    or eax, 0x40
    mov edi, eax
    call ba_emit_text_u8

.Lba_im_opcode:
    mov rdi, r13
    call ba_emit_text_u8
    cmp r14, 0
    jl .Lba_im_modrm
    mov rdi, r14
    call ba_emit_text_u8

.Lba_im_modrm:
    and r15d, 7
    shl r15d, 3                 # (reg & 7) << 3

    mov rcx, [rbx + 40]         # base_reg
    cmp rcx, -2
    je .Lba_im_ripsym
    cmp rcx, -1
    je .Lba_im_absdisp

    mov rdx, [rbx + 48]         # index_reg
    cmp rdx, -1
    jne .Lba_im_sib

    # [base + disp]
    mov r12, [rbx + 32]         # disp
    mov eax, ecx
    and eax, 7                  # base & 7
    xor r13d, r13d              # mod = 0
    test r12, r12
    jnz .Lba_im_bd_nonzero
    cmp eax, 5                  # rbp/r13 needs disp8=0
    jne .Lba_im_bd_emit
    mov r13d, 1
    jmp .Lba_im_bd_emit
.Lba_im_bd_nonzero:
    cmp r12, -128
    jl .Lba_im_bd_d32
    cmp r12, 127
    jg .Lba_im_bd_d32
    mov r13d, 1
    jmp .Lba_im_bd_emit
.Lba_im_bd_d32:
    mov r13d, 2

.Lba_im_bd_emit:
    shl r13d, 6
    cmp eax, 4                  # rsp/r12 requires SIB 0x24
    je .Lba_im_bd_rsp
    or eax, r13d
    or eax, r15d
    mov edi, eax
    call ba_emit_text_u8
    jmp .Lba_im_emit_disp
.Lba_im_bd_rsp:
    mov edi, r13d
    or edi, r15d
    or edi, 4
    call ba_emit_text_u8
    mov edi, 0x24
    call ba_emit_text_u8
    jmp .Lba_im_emit_disp

.Lba_im_sib:
    # [base + index * scale + disp]
    mov r12, [rbx + 32]         # disp
    mov eax, ecx
    and eax, 7                  # base & 7
    xor r13d, r13d              # mod = 0
    test r12, r12
    jnz .Lba_im_sib_nz
    cmp eax, 5
    jne .Lba_im_sib_mod_ok
    mov r13d, 1
    jmp .Lba_im_sib_mod_ok
.Lba_im_sib_nz:
    cmp r12, -128
    jl .Lba_im_sib_d32
    cmp r12, 127
    jg .Lba_im_sib_d32
    mov r13d, 1
    jmp .Lba_im_sib_mod_ok
.Lba_im_sib_d32:
    mov r13d, 2

.Lba_im_sib_mod_ok:
    mov edi, r13d
    shl edi, 6
    or edi, r15d
    or edi, 4
    push rax
    push rdx
    call ba_emit_text_u8
    pop rdx
    pop rax

    # scale bits
    xor ecx, ecx
    mov r14, [rbx + 56]
    cmp r14, 2
    jne .Lba_im_sc4
    mov ecx, 1
    jmp .Lba_im_sc_ok
.Lba_im_sc4:
    cmp r14, 4
    jne .Lba_im_sc8
    mov ecx, 2
    jmp .Lba_im_sc_ok
.Lba_im_sc8:
    cmp r14, 8
    jne .Lba_im_sc_ok
    mov ecx, 3
.Lba_im_sc_ok:
    shl ecx, 6
    and edx, 7
    shl edx, 3
    or ecx, edx
    or ecx, eax
    mov edi, ecx
    call ba_emit_text_u8

.Lba_im_emit_disp:
    mov eax, r13d
    cmp eax, 64
    jl .Lba_im_check_m12
    shr eax, 6
.Lba_im_check_m12:
    cmp eax, 1
    je .Lba_im_d8
    cmp eax, 2
    je .Lba_im_d32
    jmp .Lba_im_done
.Lba_im_d8:
    mov rdi, r12
    call ba_emit_text_u8
    jmp .Lba_im_done
.Lba_im_d32:
    mov rdi, r12
    call ba_emit_text_u32
    jmp .Lba_im_done

.Lba_im_absdisp:
    mov edi, r15d
    or edi, 4
    call ba_emit_text_u8
    mov edi, 0x25
    call ba_emit_text_u8
    mov rdi, [rbx + 32]
    call ba_emit_text_u32
    jmp .Lba_im_done

.Lba_im_ripsym:
    mov edi, r15d
    or edi, 5
    call ba_emit_text_u8
    mov rdi, [asm_text_len]     # patch_off
    lea rsi, [rdi + 4]          # default next_rip_off
    mov rdx, [rbx + 8]          # sym_idx
    call ba_add_reloc
    mov [asm_pending_reloc], rax
    mov rdi, [rbx + 32]
    call ba_emit_text_u32

.Lba_im_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------------------------
# Mnemonic comparison helper: ba_mnem_eq(rdi: literal_cstr) -> zf=1 if equal
# ------------------------------------------------------------------------------
ba_mnem_eq:
    lea rsi, [ba_mnem_buf]
.Lba_meq_lp:
    mov al, [rdi]
    mov dl, [rsi]
    cmp al, dl
    jne .Lba_meq_end
    test al, al
    jz .Lba_meq_end
    inc rdi
    inc rsi
    jmp .Lba_meq_lp
.Lba_meq_end:
    ret

# ------------------------------------------------------------------------------
# Assemble a single line [r8 .. r9) in r12
# ------------------------------------------------------------------------------
ba_assemble_line:
    push rbp
    mov rbp, rsp
    push rbx
    push r13
    push r14
    push r15

    mov QWORD PTR [asm_pending_reloc], -1

.Lba_line_labels:
    call ba_skip_ws
    cmp r8, r9
    jge .Lba_line_ret

    # Scan ahead to see if token is followed by ':' (and NOT 'gs:[')
    mov r14, r8
.Lba_lbl_scan:
    cmp r14, r9
    jge .Lba_not_label
    movzx eax, BYTE PTR [r12 + r14]
    cmp al, ':'
    je .Lba_chk_gs_colon
    call ba_is_sym_char
    test eax, eax
    jz .Lba_not_label
    inc r14
    jmp .Lba_lbl_scan

.Lba_chk_gs_colon:
    # Make sure it's non-empty
    cmp r14, r8
    je .Lba_not_label
    lea rdi, [r12 + r8]
    mov rsi, r14
    sub rsi, r8
    call ba_define_sym
    lea r8, [r14 + 1]
    jmp .Lba_line_labels

.Lba_not_label:
    cmp BYTE PTR [r12 + r8], '.'
    je .Lba_directive

    # Read mnemonic into ba_mnem_buf (lowercased)
    xor rcx, rcx
.Lba_mn_lp:
    cmp r8, r9
    jge .Lba_mn_done
    movzx eax, BYTE PTR [r12 + r8]
    cmp al, ' '
    je .Lba_mn_done
    cmp al, 9
    je .Lba_mn_done
    cmp al, 13
    je .Lba_mn_done
    cmp al, 'A'
    jl .Lba_mn_store
    cmp al, 'Z'
    jg .Lba_mn_store
    or al, 0x20
.Lba_mn_store:
    cmp rcx, 62
    jge .Lba_mn_skip
    lea rdx, [ba_mnem_buf]
    mov [rdx + rcx], al
    inc rcx
.Lba_mn_skip:
    inc r8
    jmp .Lba_mn_lp
.Lba_mn_done:
    lea rdx, [ba_mnem_buf]
    mov BYTE PTR [rdx + rcx], 0

    # Parse up to 3 comma-separated operands
    mov QWORD PTR [ba_op1 + 0], BA_OP_NONE
    mov QWORD PTR [ba_op2 + 0], BA_OP_NONE
    mov QWORD PTR [ba_op3 + 0], BA_OP_NONE

    call ba_skip_ws
    cmp r8, r9
    jge .Lba_dispatch

    lea rdi, [ba_op1]
    call ba_parse_operand
    call ba_skip_ws
    cmp r8, r9
    jge .Lba_dispatch
    cmp BYTE PTR [r12 + r8], ','
    jne .Lba_dispatch
    inc r8
    lea rdi, [ba_op2]
    call ba_parse_operand
    call ba_skip_ws
    cmp r8, r9
    jge .Lba_dispatch
    cmp BYTE PTR [r12 + r8], ','
    jne .Lba_dispatch
    inc r8
    lea rdi, [ba_op3]
    call ba_parse_operand

.Lba_dispatch:
    # --- 0-operand ---
    lea rdi, [ba_s_ret]
    call ba_mnem_eq
    je .Lba_i_ret
    lea rdi, [ba_s_syscall]
    call ba_mnem_eq
    je .Lba_i_syscall
    lea rdi, [ba_s_cqo]
    call ba_mnem_eq
    je .Lba_i_cqo
    lea rdi, [ba_s_cdq]
    call ba_mnem_eq
    je .Lba_i_cdq
    lea rdi, [ba_s_nop]
    call ba_mnem_eq
    je .Lba_i_nop

    # --- Stack & Unary ---
    lea rdi, [ba_s_push]
    call ba_mnem_eq
    je .Lba_i_push
    lea rdi, [ba_s_pop]
    call ba_mnem_eq
    je .Lba_i_pop
    lea rdi, [ba_s_neg]
    call ba_mnem_eq
    je .Lba_i_neg
    lea rdi, [ba_s_inc]
    call ba_mnem_eq
    je .Lba_i_inc
    lea rdi, [ba_s_dec]
    call ba_mnem_eq
    je .Lba_i_dec
    lea rdi, [ba_s_idiv]
    call ba_mnem_eq
    je .Lba_i_idiv
    lea rdi, [ba_s_div]
    call ba_mnem_eq
    je .Lba_i_div

    # --- Data Movement ---
    lea rdi, [ba_s_mov]
    call ba_mnem_eq
    je .Lba_i_mov
    lea rdi, [ba_s_movabs]
    call ba_mnem_eq
    je .Lba_i_mov
    lea rdi, [ba_s_lea]
    call ba_mnem_eq
    je .Lba_i_lea
    lea rdi, [ba_s_movzx]
    call ba_mnem_eq
    je .Lba_i_movzx

    # --- ALU ---
    lea rdi, [ba_s_add]
    call ba_mnem_eq
    jne .Lba_chk_sub
    mov r14d, 0
    jmp .Lba_i_alu
.Lba_chk_sub:
    lea rdi, [ba_s_sub]
    call ba_mnem_eq
    jne .Lba_chk_and
    mov r14d, 5
    jmp .Lba_i_alu
.Lba_chk_and:
    lea rdi, [ba_s_and]
    call ba_mnem_eq
    jne .Lba_chk_or
    mov r14d, 4
    jmp .Lba_i_alu
.Lba_chk_or:
    lea rdi, [ba_s_or]
    call ba_mnem_eq
    jne .Lba_chk_xor
    mov r14d, 1
    jmp .Lba_i_alu
.Lba_chk_xor:
    lea rdi, [ba_s_xor]
    call ba_mnem_eq
    jne .Lba_chk_cmp
    mov r14d, 6
    jmp .Lba_i_alu
.Lba_chk_cmp:
    lea rdi, [ba_s_cmp]
    call ba_mnem_eq
    jne .Lba_chk_test
    mov r14d, 7
    jmp .Lba_i_alu

.Lba_chk_test:
    lea rdi, [ba_s_test]
    call ba_mnem_eq
    je .Lba_i_test
    lea rdi, [ba_s_imul]
    call ba_mnem_eq
    je .Lba_i_imul

    # --- Shifts ---
    lea rdi, [ba_s_shr]
    call ba_mnem_eq
    jne .Lba_chk_shl
    mov r14d, 5
    jmp .Lba_i_shift
.Lba_chk_shl:
    lea rdi, [ba_s_shl]
    call ba_mnem_eq
    jne .Lba_chk_sal
    mov r14d, 4
    jmp .Lba_i_shift
.Lba_chk_sal:
    lea rdi, [ba_s_sal]
    call ba_mnem_eq
    jne .Lba_chk_sar
    mov r14d, 4
    jmp .Lba_i_shift
.Lba_chk_sar:
    lea rdi, [ba_s_sar]
    call ba_mnem_eq
    jne .Lba_chk_br
    mov r14d, 7
    jmp .Lba_i_shift

.Lba_chk_br:
    # --- Branches & Calls ---
    lea rdi, [ba_s_jmp]
    call ba_mnem_eq
    je .Lba_i_jmp
    lea rdi, [ba_s_call]
    call ba_mnem_eq
    je .Lba_i_call

    # Check jcc (starts with 'j')
    cmp BYTE PTR [ba_mnem_buf], 'j'
    je .Lba_i_jcc
    # Check setcc (starts with "set")
    cmp BYTE PTR [ba_mnem_buf], 's'
    jne .Lba_chk_sse
    cmp BYTE PTR [ba_mnem_buf + 1], 'e'
    jne .Lba_chk_sse
    cmp BYTE PTR [ba_mnem_buf + 2], 't'
    je .Lba_i_setcc

.Lba_chk_sse:
    lea rdi, [ba_s_movq]
    call ba_mnem_eq
    je .Lba_i_movq
    lea rdi, [ba_s_movsd]
    call ba_mnem_eq
    je .Lba_i_movsd
    lea rdi, [ba_s_addsd]
    call ba_mnem_eq
    jne .Lba_chk_subsd
    mov r13d, 0xF2
    mov r14d, 0x58
    jmp .Lba_i_sse_bin
.Lba_chk_subsd:
    lea rdi, [ba_s_subsd]
    call ba_mnem_eq
    jne .Lba_chk_mulsd
    mov r13d, 0xF2
    mov r14d, 0x5C
    jmp .Lba_i_sse_bin
.Lba_chk_mulsd:
    lea rdi, [ba_s_mulsd]
    call ba_mnem_eq
    jne .Lba_chk_divsd
    mov r13d, 0xF2
    mov r14d, 0x59
    jmp .Lba_i_sse_bin
.Lba_chk_divsd:
    lea rdi, [ba_s_divsd]
    call ba_mnem_eq
    jne .Lba_chk_ucomisd
    mov r13d, 0xF2
    mov r14d, 0x5E
    jmp .Lba_i_sse_bin
.Lba_chk_ucomisd:
    lea rdi, [ba_s_ucomisd]
    call ba_mnem_eq
    jne .Lba_chk_pxor
    mov r13d, 0x66
    mov r14d, 0x2E
    jmp .Lba_i_sse_bin
.Lba_chk_pxor:
    lea rdi, [ba_s_pxor]
    call ba_mnem_eq
    jne .Lba_chk_cvtsi2sd
    mov r13d, 0x66
    mov r14d, 0xEF
    jmp .Lba_i_sse_bin
.Lba_chk_cvtsi2sd:
    lea rdi, [ba_s_cvtsi2sd]
    call ba_mnem_eq
    je .Lba_i_cvtsi2sd
    lea rdi, [ba_s_cvttsd2si]
    call ba_mnem_eq
    je .Lba_i_cvttsd2si

    jmp .Lba_err_syntax

# --- Instruction Implementations ---
.Lba_i_ret:
    mov edi, 0xC3
    call ba_emit_text_u8
    jmp .Lba_line_ret
.Lba_i_syscall:
    mov edi, 0x0F
    call ba_emit_text_u8
    mov edi, 0x05
    call ba_emit_text_u8
    jmp .Lba_line_ret
.Lba_i_cqo:
    mov edi, 0x48
    call ba_emit_text_u8
    mov edi, 0x99
    call ba_emit_text_u8
    jmp .Lba_line_ret
.Lba_i_cdq:
    mov edi, 0x99
    call ba_emit_text_u8
    jmp .Lba_line_ret
.Lba_i_nop:
    mov edi, 0x90
    call ba_emit_text_u8
    jmp .Lba_line_ret

.Lba_i_push:
    cmp QWORD PTR [ba_op1 + 0], BA_OP_REG
    jne .Lba_i_push_imm
    mov rbx, [ba_op1 + 8]
    cmp rbx, 8
    jl .Lba_push_low
    mov edi, 0x41
    call ba_emit_text_u8
.Lba_push_low:
    and ebx, 7
    lea edi, [rbx + 0x50]
    call ba_emit_text_u8
    jmp .Lba_line_ret
.Lba_i_push_imm:
    mov edi, 0x68
    call ba_emit_text_u8
    mov rdi, [ba_op1 + 32]
    call ba_emit_text_u32
    jmp .Lba_line_ret

.Lba_i_pop:
    mov rbx, [ba_op1 + 8]
    cmp rbx, 8
    jl .Lba_pop_low
    mov edi, 0x41
    call ba_emit_text_u8
.Lba_pop_low:
    and ebx, 7
    lea edi, [rbx + 0x58]
    call ba_emit_text_u8
    jmp .Lba_line_ret

.Lba_i_neg:
    mov r14d, 3
    mov r13d, 0xF7
    jmp .Lba_i_unary_r64
.Lba_i_idiv:
    mov r14d, 7
    mov r13d, 0xF7
    jmp .Lba_i_unary_r64
.Lba_i_div:
    mov r14d, 6
    mov r13d, 0xF7
    jmp .Lba_i_unary_r64
.Lba_i_inc:
    mov r14d, 0
    mov r13d, 0xFF
    jmp .Lba_i_incdec
.Lba_i_dec:
    mov r14d, 1
    mov r13d, 0xFF
.Lba_i_incdec:
    cmp QWORD PTR [ba_op1 + 0], BA_OP_MEM
    jne .Lba_i_unary_r64
    mov edi, 1
    cmp QWORD PTR [ba_op1 + 16], 4
    jne .Lba_id_mem_go
    xor edi, edi
.Lba_id_mem_go:
    xor esi, esi
    mov edx, r13d
    mov rcx, -1
    mov r8d, r14d
    xor r9d, r9d
    lea r10, [ba_op1]
    call ba_emit_insn_mem
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

.Lba_i_unary_r64:
    mov rbx, [ba_op1 + 8]
    mov edi, 1
    xor esi, esi
    mov rdx, rbx
    xor ecx, ecx
    call ba_emit_rex_rr
    mov edi, r13d
    call ba_emit_text_u8
    and ebx, 7
    shl r14d, 3
    lea edi, [rbx + 0xC0]
    or edi, r14d
    call ba_emit_text_u8
    jmp .Lba_line_ret

# --- MOV ---
.Lba_i_mov:
    mov rax, [ba_op1 + 0]
    cmp rax, BA_OP_REG
    je .Lba_mov_dst_reg
    cmp rax, BA_OP_MEM
    je .Lba_mov_dst_mem
    jmp .Lba_err_syntax

.Lba_mov_dst_reg:
    mov rbx, [ba_op1 + 8]       # dst reg
    mov r13, [ba_op1 + 16]      # dst size
    mov rax, [ba_op2 + 0]
    cmp rax, BA_OP_IMM
    je .Lba_mov_r_imm
    cmp rax, BA_OP_REG
    je .Lba_mov_r_r
    cmp rax, BA_OP_MEM
    je .Lba_mov_r_m
    jmp .Lba_err_syntax

.Lba_mov_r_imm:
    mov r14, [ba_op2 + 32]      # imm64
    cmp r13, 8
    je .Lba_mov_r64_imm
    cmp r13, 4
    je .Lba_mov_r32_imm
    cmp r13, 1
    je .Lba_mov_r8_imm
    jmp .Lba_err_syntax

.Lba_mov_r64_imm:
    mov rax, -2147483648
    cmp r14, rax
    jl .Lba_mov_r64_imm64
    mov rax, 2147483647
    cmp r14, rax
    jg .Lba_mov_r64_imm64
    mov edi, 1
    xor esi, esi
    mov rdx, rbx
    xor ecx, ecx
    call ba_emit_rex_rr
    mov edi, 0xC7
    call ba_emit_text_u8
    and ebx, 7
    lea edi, [rbx + 0xC0]
    call ba_emit_text_u8
    mov rdi, r14
    call ba_emit_text_u32
    jmp .Lba_line_ret

.Lba_mov_r64_imm64:
    mov edi, 0x48
    cmp rbx, 8
    jl .Lba_m64i_rex
    mov edi, 0x49
.Lba_m64i_rex:
    call ba_emit_text_u8
    and ebx, 7
    lea edi, [rbx + 0xB8]
    call ba_emit_text_u8
    mov rdi, r14
    call ba_emit_text_u64
    jmp .Lba_line_ret

.Lba_mov_r32_imm:
    cmp rbx, 8
    jl .Lba_m32i_op
    mov edi, 0x41
    call ba_emit_text_u8
.Lba_m32i_op:
    and ebx, 7
    lea edi, [rbx + 0xB8]
    call ba_emit_text_u8
    mov rdi, r14
    call ba_emit_text_u32
    jmp .Lba_line_ret

.Lba_mov_r8_imm:
    cmp rbx, 8
    jl .Lba_m8i_chk_rex
    mov edi, 0x41
    call ba_emit_text_u8
    jmp .Lba_m8i_op
.Lba_m8i_chk_rex:
    test QWORD PTR [ba_op1 + 24], 1
    jz .Lba_m8i_op
    mov edi, 0x40
    call ba_emit_text_u8
.Lba_m8i_op:
    and ebx, 7
    lea edi, [rbx + 0xB0]
    call ba_emit_text_u8
    mov rdi, r14
    call ba_emit_text_u8
    jmp .Lba_line_ret

.Lba_mov_r_r:
    mov r14, [ba_op2 + 8]       # src reg
    cmp r13, 1
    je .Lba_mov_r8_r8
    xor edi, edi
    cmp r13, 8
    jne .Lba_mrr_rex
    mov edi, 1
.Lba_mrr_rex:
    mov rsi, r14
    mov rdx, rbx
    xor ecx, ecx
    call ba_emit_rex_rr
    mov edi, 0x89
    call ba_emit_text_u8
    and r14d, 7
    shl r14d, 3
    and ebx, 7
    lea edi, [rbx + 0xC0]
    or edi, r14d
    call ba_emit_text_u8
    jmp .Lba_line_ret

.Lba_mov_r8_r8:
    mov ecx, [ba_op1 + 24]
    or ecx, [ba_op2 + 24]
    and ecx, 1
    xor edi, edi
    mov rsi, r14
    mov rdx, rbx
    call ba_emit_rex_rr
    mov edi, 0x88
    call ba_emit_text_u8
    and r14d, 7
    shl r14d, 3
    and ebx, 7
    lea edi, [rbx + 0xC0]
    or edi, r14d
    call ba_emit_text_u8
    jmp .Lba_line_ret

.Lba_mov_r_m:
    cmp r13, 1
    je .Lba_mov_r8_m
    xor edi, edi
    cmp r13, 8
    jne .Lba_mrm_go
    mov edi, 1
.Lba_mrm_go:
    xor esi, esi
    mov edx, 0x8B
    mov rcx, -1
    mov r8, rbx
    xor r9d, r9d
    lea r10, [ba_op2]
    call ba_emit_insn_mem
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

.Lba_mov_r8_m:
    xor edi, edi
    xor esi, esi
    mov edx, 0x8A
    mov rcx, -1
    mov r8, rbx
    mov r9, [ba_op1 + 24]
    and r9d, 1
    lea r10, [ba_op2]
    call ba_emit_insn_mem
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

.Lba_mov_dst_mem:
    mov rax, [ba_op2 + 0]
    cmp rax, BA_OP_REG
    je .Lba_mov_m_r
    cmp rax, BA_OP_IMM
    je .Lba_mov_m_imm
    jmp .Lba_err_syntax

.Lba_mov_m_r:
    mov rbx, [ba_op2 + 8]       # src reg
    mov r13, [ba_op2 + 16]      # src size
    cmp r13, 1
    je .Lba_mov_m_r8
    xor edi, edi
    cmp r13, 8
    jne .Lba_mmr_go
    mov edi, 1
.Lba_mmr_go:
    xor esi, esi
    mov edx, 0x89
    mov rcx, -1
    mov r8, rbx
    xor r9d, r9d
    lea r10, [ba_op1]
    call ba_emit_insn_mem
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

.Lba_mov_m_r8:
    xor edi, edi
    xor esi, esi
    mov edx, 0x88
    mov rcx, -1
    mov r8, rbx
    mov r9, [ba_op2 + 24]
    and r9d, 1
    lea r10, [ba_op1]
    call ba_emit_insn_mem
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

.Lba_mov_m_imm:
    mov r13, [ba_op1 + 16]      # mem_size
    cmp r13, 1
    je .Lba_mov_m8_imm
    cmp r13, 4
    je .Lba_mov_m32_imm
    # default / QWORD
    mov edi, 1
    xor esi, esi
    mov edx, 0xC7
    mov rcx, -1
    xor r8d, r8d
    xor r9d, r9d
    lea r10, [ba_op1]
    call ba_emit_insn_mem
    mov rdi, [ba_op2 + 32]
    call ba_emit_text_u32
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

.Lba_mov_m32_imm:
    xor edi, edi
    xor esi, esi
    mov edx, 0xC7
    mov rcx, -1
    xor r8d, r8d
    xor r9d, r9d
    lea r10, [ba_op1]
    call ba_emit_insn_mem
    mov rdi, [ba_op2 + 32]
    call ba_emit_text_u32
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

.Lba_mov_m8_imm:
    xor edi, edi
    xor esi, esi
    mov edx, 0xC6
    mov rcx, -1
    xor r8d, r8d
    xor r9d, r9d
    lea r10, [ba_op1]
    call ba_emit_insn_mem
    mov rdi, [ba_op2 + 32]
    call ba_emit_text_u8
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

# --- LEA ---
.Lba_i_lea:
    mov edi, 1
    xor esi, esi
    mov edx, 0x8D
    mov rcx, -1
    mov r8, [ba_op1 + 8]
    xor r9d, r9d
    lea r10, [ba_op2]
    call ba_emit_insn_mem
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

# --- MOVZX ---
.Lba_i_movzx:
    mov rbx, [ba_op1 + 8]       # dst reg
    xor r13d, r13d
    cmp QWORD PTR [ba_op1 + 16], 8
    jne .Lba_mzx_chk_src
    mov r13d, 1                 # rex_w
.Lba_mzx_chk_src:
    cmp QWORD PTR [ba_op2 + 0], BA_OP_REG
    je .Lba_mzx_reg
    # Memory source
    mov ecx, 0xB6
    cmp QWORD PTR [ba_op2 + 16], 2
    jne .Lba_mzx_mem_go
    mov ecx, 0xB7
.Lba_mzx_mem_go:
    mov edi, r13d
    xor esi, esi
    mov edx, 0x0F
    mov r8, rbx
    xor r9d, r9d
    lea r10, [ba_op2]
    call ba_emit_insn_mem
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

.Lba_mzx_reg:
    mov r14, [ba_op2 + 8]
    mov ecx, [ba_op2 + 24]
    and ecx, 1
    mov edi, r13d
    mov rsi, rbx
    mov rdx, r14
    call ba_emit_rex_rr
    mov edi, 0x0F
    call ba_emit_text_u8
    mov edi, 0xB6
    cmp QWORD PTR [ba_op2 + 16], 2
    jne .Lba_mzx_r_op
    mov edi, 0xB7
.Lba_mzx_r_op:
    call ba_emit_text_u8
    and ebx, 7
    shl ebx, 3
    and r14d, 7
    lea edi, [r14 + 0xC0]
    or edi, ebx
    call ba_emit_text_u8
    jmp .Lba_line_ret

# --- Unified ALU (r14d = digit: add=0, or=1, and=4, sub=5, xor=6, cmp=7) ---
.Lba_i_alu:
    mov rax, [ba_op1 + 0]
    cmp rax, BA_OP_REG
    je .Lba_alu_dst_r
    cmp rax, BA_OP_MEM
    je .Lba_alu_dst_m
    jmp .Lba_err_syntax

.Lba_alu_dst_r:
    mov rbx, [ba_op1 + 8]       # dst reg
    mov r13, [ba_op1 + 16]      # dst size
    mov rax, [ba_op2 + 0]
    cmp rax, BA_OP_REG
    je .Lba_alu_r_r
    cmp rax, BA_OP_IMM
    je .Lba_alu_r_imm
    cmp rax, BA_OP_MEM
    je .Lba_alu_r_m
    jmp .Lba_err_syntax

.Lba_alu_r_r:
    mov r15, [ba_op2 + 8]       # src reg
    cmp r13, 1
    je .Lba_alu_r8_r8
    xor edi, edi
    cmp r13, 8
    jne .Lba_al_rr_go
    mov edi, 1
.Lba_al_rr_go:
    mov rsi, r15
    mov rdx, rbx
    xor ecx, ecx
    call ba_emit_rex_rr
    lea edi, [r14 * 8 + 1]
    call ba_emit_text_u8
    and r15d, 7
    shl r15d, 3
    and ebx, 7
    lea edi, [rbx + 0xC0]
    or edi, r15d
    call ba_emit_text_u8
    jmp .Lba_line_ret

.Lba_alu_r8_r8:
    mov ecx, [ba_op1 + 24]
    or ecx, [ba_op2 + 24]
    and ecx, 1
    xor edi, edi
    mov rsi, r15
    mov rdx, rbx
    call ba_emit_rex_rr
    lea edi, [r14 * 8]
    call ba_emit_text_u8
    and r15d, 7
    shl r15d, 3
    and ebx, 7
    lea edi, [rbx + 0xC0]
    or edi, r15d
    call ba_emit_text_u8
    jmp .Lba_line_ret

.Lba_alu_r_m:
    xor edi, edi
    cmp r13, 8
    jne .Lba_al_rm_go
    mov edi, 1
.Lba_al_rm_go:
    xor esi, esi
    lea edx, [r14 * 8 + 3]
    mov rcx, -1
    mov r8, rbx
    xor r9d, r9d
    lea r10, [ba_op2]
    call ba_emit_insn_mem
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

.Lba_alu_r_imm:
    mov r15, [ba_op2 + 32]      # imm
    cmp r13, 1
    je .Lba_alu_r8_imm
    xor edi, edi
    cmp r13, 8
    jne .Lba_al_ri_rex
    mov edi, 1
.Lba_al_ri_rex:
    xor esi, esi
    mov rdx, rbx
    xor ecx, ecx
    call ba_emit_rex_rr
    cmp r15, -128
    jl .Lba_al_ri_32
    cmp r15, 127
    jg .Lba_al_ri_32
    mov edi, 0x83
    call ba_emit_text_u8
    and ebx, 7
    shl r14d, 3
    lea edi, [rbx + 0xC0]
    or edi, r14d
    call ba_emit_text_u8
    mov rdi, r15
    call ba_emit_text_u8
    jmp .Lba_line_ret
.Lba_al_ri_32:
    mov edi, 0x81
    call ba_emit_text_u8
    and ebx, 7
    shl r14d, 3
    lea edi, [rbx + 0xC0]
    or edi, r14d
    call ba_emit_text_u8
    mov rdi, r15
    call ba_emit_text_u32
    jmp .Lba_line_ret

.Lba_alu_r8_imm:
    mov ecx, [ba_op1 + 24]
    and ecx, 1
    xor edi, edi
    xor esi, esi
    mov rdx, rbx
    call ba_emit_rex_rr
    mov edi, 0x80
    call ba_emit_text_u8
    and ebx, 7
    shl r14d, 3
    lea edi, [rbx + 0xC0]
    or edi, r14d
    call ba_emit_text_u8
    mov rdi, r15
    call ba_emit_text_u8
    jmp .Lba_line_ret

.Lba_alu_dst_m:
    cmp QWORD PTR [ba_op2 + 0], BA_OP_REG
    je .Lba_alu_m_r
    # [mem], imm
    mov r15, [ba_op2 + 32]
    cmp QWORD PTR [ba_op1 + 16], 1
    je .Lba_alu_m8_imm
    mov edi, 1
    cmp QWORD PTR [ba_op1 + 16], 4
    jne .Lba_al_mi_chk8
    xor edi, edi
.Lba_al_mi_chk8:
    cmp r15, -128
    jl .Lba_al_mi_32
    cmp r15, 127
    jg .Lba_al_mi_32
    xor esi, esi
    mov edx, 0x83
    mov rcx, -1
    mov r8d, r14d
    xor r9d, r9d
    lea r10, [ba_op1]
    call ba_emit_insn_mem
    mov rdi, r15
    call ba_emit_text_u8
    call ba_finish_pending_reloc
    jmp .Lba_line_ret
.Lba_al_mi_32:
    xor esi, esi
    mov edx, 0x81
    mov rcx, -1
    mov r8d, r14d
    xor r9d, r9d
    lea r10, [ba_op1]
    call ba_emit_insn_mem
    mov rdi, r15
    call ba_emit_text_u32
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

.Lba_alu_m8_imm:
    xor edi, edi
    xor esi, esi
    mov edx, 0x80
    mov rcx, -1
    mov r8d, r14d
    xor r9d, r9d
    lea r10, [ba_op1]
    call ba_emit_insn_mem
    mov rdi, r15
    call ba_emit_text_u8
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

.Lba_alu_m_r:
    mov rbx, [ba_op2 + 8]
    xor edi, edi
    cmp QWORD PTR [ba_op2 + 16], 8
    jne .Lba_al_mr_go
    mov edi, 1
.Lba_al_mr_go:
    xor esi, esi
    lea edx, [r14 * 8 + 1]
    mov rcx, -1
    mov r8, rbx
    xor r9d, r9d
    lea r10, [ba_op1]
    call ba_emit_insn_mem
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

# --- TEST ---
.Lba_i_test:
    mov rbx, [ba_op1 + 8]
    mov r15, [ba_op2 + 8]
    cmp QWORD PTR [ba_op1 + 16], 1
    je .Lba_test_r8
    xor edi, edi
    cmp QWORD PTR [ba_op1 + 16], 8
    jne .Lba_test_go
    mov edi, 1
.Lba_test_go:
    mov rsi, r15
    mov rdx, rbx
    xor ecx, ecx
    call ba_emit_rex_rr
    mov edi, 0x85
    call ba_emit_text_u8
    and r15d, 7
    shl r15d, 3
    and ebx, 7
    lea edi, [rbx + 0xC0]
    or edi, r15d
    call ba_emit_text_u8
    jmp .Lba_line_ret
.Lba_test_r8:
    mov ecx, [ba_op1 + 24]
    or ecx, [ba_op2 + 24]
    and ecx, 1
    xor edi, edi
    mov rsi, r15
    mov rdx, rbx
    call ba_emit_rex_rr
    mov edi, 0x84
    call ba_emit_text_u8
    and r15d, 7
    shl r15d, 3
    and ebx, 7
    lea edi, [rbx + 0xC0]
    or edi, r15d
    call ba_emit_text_u8
    jmp .Lba_line_ret

# --- IMUL ---
.Lba_i_imul:
    mov rbx, [ba_op1 + 8]       # dst
    cmp QWORD PTR [ba_op3 + 0], BA_OP_IMM
    je .Lba_imul_3op
    cmp QWORD PTR [ba_op2 + 0], BA_OP_IMM
    je .Lba_imul_2op_imm
    mov r15, [ba_op2 + 8]       # src
    mov edi, 1
    mov rsi, rbx
    mov rdx, r15
    xor ecx, ecx
    call ba_emit_rex_rr
    mov edi, 0x0F
    call ba_emit_text_u8
    mov edi, 0xAF
    call ba_emit_text_u8
    and ebx, 7
    shl ebx, 3
    and r15d, 7
    lea edi, [r15 + 0xC0]
    or edi, ebx
    call ba_emit_text_u8
    jmp .Lba_line_ret

.Lba_imul_2op_imm:
    mov r15, rbx
    mov r14, [ba_op2 + 32]
    jmp .Lba_imul_imm_emit
.Lba_imul_3op:
    mov r15, [ba_op2 + 8]
    mov r14, [ba_op3 + 32]
.Lba_imul_imm_emit:
    mov edi, 1
    mov rsi, rbx
    mov rdx, r15
    xor ecx, ecx
    call ba_emit_rex_rr
    cmp r14, -128
    jl .Lba_imul_i32
    cmp r14, 127
    jg .Lba_imul_i32
    mov edi, 0x6B
    call ba_emit_text_u8
    and ebx, 7
    shl ebx, 3
    and r15d, 7
    lea edi, [r15 + 0xC0]
    or edi, ebx
    call ba_emit_text_u8
    mov rdi, r14
    call ba_emit_text_u8
    jmp .Lba_line_ret
.Lba_imul_i32:
    mov edi, 0x69
    call ba_emit_text_u8
    and ebx, 7
    shl ebx, 3
    and r15d, 7
    lea edi, [r15 + 0xC0]
    or edi, ebx
    call ba_emit_text_u8
    mov rdi, r14
    call ba_emit_text_u32
    jmp .Lba_line_ret

# --- SHIFTS (r14d = digit) ---
.Lba_i_shift:
    mov rbx, [ba_op1 + 8]
    mov r15, [ba_op2 + 32]
    mov edi, 1
    xor esi, esi
    mov rdx, rbx
    xor ecx, ecx
    call ba_emit_rex_rr
    cmp r15, 1
    je .Lba_sh_one
    mov edi, 0xC1
    call ba_emit_text_u8
    and ebx, 7
    shl r14d, 3
    lea edi, [rbx + 0xC0]
    or edi, r14d
    call ba_emit_text_u8
    mov rdi, r15
    call ba_emit_text_u8
    jmp .Lba_line_ret
.Lba_sh_one:
    mov edi, 0xD1
    call ba_emit_text_u8
    and ebx, 7
    shl r14d, 3
    lea edi, [rbx + 0xC0]
    or edi, r14d
    call ba_emit_text_u8
    jmp .Lba_line_ret

# --- JMP & CALL ---
.Lba_i_jmp:
    cmp QWORD PTR [ba_op1 + 0], BA_OP_SYM
    jne .Lba_err_syntax
    mov edi, 0xE9
    call ba_emit_text_u8
    mov rdi, [asm_text_len]
    lea rsi, [rdi + 4]
    mov rdx, [ba_op1 + 8]
    call ba_add_reloc
    xor edi, edi
    call ba_emit_text_u32
    jmp .Lba_line_ret

.Lba_i_call:
    mov rax, [ba_op1 + 0]
    cmp rax, BA_OP_SYM
    je .Lba_call_sym
    cmp rax, BA_OP_MEM
    je .Lba_call_mem
    cmp rax, BA_OP_REG
    je .Lba_call_reg
    jmp .Lba_err_syntax
.Lba_call_sym:
    mov edi, 0xE8
    call ba_emit_text_u8
    mov rdi, [asm_text_len]
    lea rsi, [rdi + 4]
    mov rdx, [ba_op1 + 8]
    call ba_add_reloc
    xor edi, edi
    call ba_emit_text_u32
    jmp .Lba_line_ret
.Lba_call_mem:
    xor edi, edi
    xor esi, esi
    mov edx, 0xFF
    mov rcx, -1
    mov r8d, 2
    xor r9d, r9d
    lea r10, [ba_op1]
    call ba_emit_insn_mem
    call ba_finish_pending_reloc
    jmp .Lba_line_ret
.Lba_call_reg:
    mov rbx, [ba_op1 + 8]
    cmp rbx, 8
    jl .Lba_call_r_low
    mov edi, 0x41
    call ba_emit_text_u8
.Lba_call_r_low:
    mov edi, 0xFF
    call ba_emit_text_u8
    and ebx, 7
    lea edi, [rbx + 0xD0]
    call ba_emit_text_u8
    jmp .Lba_line_ret

# --- Condition Code Lookup: ba_parse_cc(rdi: suffix_cstr) -> eax = 0..15 or -1 ---
ba_parse_cc:
    movzx eax, BYTE PTR [rdi]
    movzx ecx, BYTE PTR [rdi + 1]
    movzx edx, BYTE PTR [rdi + 2]

    cmp al, 'e'
    je .Lba_cc_e
    cmp al, 'z'
    je .Lba_cc_e
    cmp al, 'o'
    je .Lba_cc_o
    cmp al, 'p'
    je .Lba_cc_p
    cmp al, 's'
    je .Lba_cc_s
    cmp al, 'l'
    je .Lba_cc_l
    cmp al, 'g'
    je .Lba_cc_g
    cmp al, 'b'
    je .Lba_cc_b
    cmp al, 'a'
    je .Lba_cc_a
    cmp al, 'n'
    je .Lba_cc_n
    mov eax, -1
    ret
.Lba_cc_o:
    test cl, cl
    jnz .Lba_cc_bad
    mov eax, 0
    ret
.Lba_cc_e:
    test cl, cl
    jnz .Lba_cc_bad
    mov eax, 4
    ret
.Lba_cc_s:
    test cl, cl
    jnz .Lba_cc_bad
    mov eax, 8
    ret
.Lba_cc_p:
    test cl, cl
    jnz .Lba_cc_bad
    mov eax, 0xA
    ret
.Lba_cc_l:
    test cl, cl
    jz .Lba_cc_l_only
    cmp cl, 'e'
    jne .Lba_cc_bad
    test dl, dl
    jnz .Lba_cc_bad
    mov eax, 0xE
    ret
.Lba_cc_l_only:
    mov eax, 0xC
    ret
.Lba_cc_g:
    test cl, cl
    jz .Lba_cc_g_only
    cmp cl, 'e'
    jne .Lba_cc_bad
    test dl, dl
    jnz .Lba_cc_bad
    mov eax, 0xD
    ret
.Lba_cc_g_only:
    mov eax, 0xF
    ret
.Lba_cc_b:
    test cl, cl
    jz .Lba_cc_b_only
    cmp cl, 'e'
    jne .Lba_cc_bad
    test dl, dl
    jnz .Lba_cc_bad
    mov eax, 6
    ret
.Lba_cc_b_only:
    mov eax, 2
    ret
.Lba_cc_a:
    test cl, cl
    jz .Lba_cc_a_only
    cmp cl, 'e'
    jne .Lba_cc_bad
    test dl, dl
    jnz .Lba_cc_bad
    mov eax, 3
    ret
.Lba_cc_a_only:
    mov eax, 7
    ret
.Lba_cc_n:
    test dl, dl
    jnz .Lba_cc_bad
    cmp cl, 'e'
    je .Lba_cc_ne
    cmp cl, 'z'
    je .Lba_cc_ne
    cmp cl, 'p'
    je .Lba_cc_np
    cmp cl, 'o'
    je .Lba_cc_no
    cmp cl, 's'
    je .Lba_cc_ns
    jmp .Lba_cc_bad
.Lba_cc_ne: mov eax, 5
    ret
.Lba_cc_np: mov eax, 0xB
    ret
.Lba_cc_no: mov eax, 1
    ret
.Lba_cc_ns: mov eax, 9
    ret
.Lba_cc_bad:
    mov eax, -1
    ret

.Lba_i_jcc:
    lea rdi, [ba_mnem_buf + 1]
    call ba_parse_cc
    cmp eax, 0
    jl .Lba_err_syntax
    mov ebx, eax
    mov edi, 0x0F
    call ba_emit_text_u8
    lea edi, [rbx + 0x80]
    call ba_emit_text_u8
    mov rdi, [asm_text_len]
    lea rsi, [rdi + 4]
    mov rdx, [ba_op1 + 8]
    call ba_add_reloc
    xor edi, edi
    call ba_emit_text_u32
    jmp .Lba_line_ret

.Lba_i_setcc:
    lea rdi, [ba_mnem_buf + 3]
    call ba_parse_cc
    cmp eax, 0
    jl .Lba_err_syntax
    mov r14d, eax
    mov rbx, [ba_op1 + 8]
    mov ecx, [ba_op1 + 24]
    and ecx, 1
    xor edi, edi
    xor esi, esi
    mov rdx, rbx
    call ba_emit_rex_rr
    mov edi, 0x0F
    call ba_emit_text_u8
    lea edi, [r14 + 0x90]
    call ba_emit_text_u8
    and ebx, 7
    lea edi, [rbx + 0xC0]
    call ba_emit_text_u8
    jmp .Lba_line_ret

# --- SSE2 Instructions ---
.Lba_i_movq:
    cmp QWORD PTR [ba_op1 + 0], BA_OP_REG
    je .Lba_movq_dst_r
    # movq [mem], xmm
    xor edi, edi
    mov esi, 0x66
    mov edx, 0x0F
    mov ecx, 0xD6
    mov r8, [ba_op2 + 8]
    xor r9d, r9d
    lea r10, [ba_op1]
    call ba_emit_insn_mem
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

.Lba_movq_dst_r:
    cmp QWORD PTR [ba_op1 + 16], 16
    je .Lba_movq_xmm_src
    # movq r64, xmm
    mov edi, 0x66
    call ba_emit_text_u8
    mov rbx, [ba_op2 + 8]       # xmm
    mov r14, [ba_op1 + 8]       # r64
    mov edi, 1
    mov rsi, rbx
    mov rdx, r14
    xor ecx, ecx
    call ba_emit_rex_rr
    mov edi, 0x0F
    call ba_emit_text_u8
    mov edi, 0x7E
    call ba_emit_text_u8
    and ebx, 7
    shl ebx, 3
    and r14d, 7
    lea edi, [r14 + 0xC0]
    or edi, ebx
    call ba_emit_text_u8
    jmp .Lba_line_ret

.Lba_movq_xmm_src:
    cmp QWORD PTR [ba_op2 + 0], BA_OP_MEM
    je .Lba_movq_xmm_m
    # movq xmm, r64
    mov edi, 0x66
    call ba_emit_text_u8
    mov rbx, [ba_op1 + 8]       # xmm
    mov r14, [ba_op2 + 8]       # r64
    mov edi, 1
    mov rsi, rbx
    mov rdx, r14
    xor ecx, ecx
    call ba_emit_rex_rr
    mov edi, 0x0F
    call ba_emit_text_u8
    mov edi, 0x6E
    call ba_emit_text_u8
    and ebx, 7
    shl ebx, 3
    and r14d, 7
    lea edi, [r14 + 0xC0]
    or edi, ebx
    call ba_emit_text_u8
    jmp .Lba_line_ret

.Lba_movq_xmm_m:
    xor edi, edi
    mov esi, 0xF3
    mov edx, 0x0F
    mov ecx, 0x7E
    mov r8, [ba_op1 + 8]
    xor r9d, r9d
    lea r10, [ba_op2]
    call ba_emit_insn_mem
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

.Lba_i_movsd:
    cmp QWORD PTR [ba_op1 + 0], BA_OP_MEM
    je .Lba_movsd_st
    mov r13d, 0xF2
    mov r14d, 0x10
    jmp .Lba_i_sse_bin
.Lba_movsd_st:
    xor edi, edi
    mov esi, 0xF2
    mov edx, 0x0F
    mov ecx, 0x11
    mov r8, [ba_op2 + 8]
    xor r9d, r9d
    lea r10, [ba_op1]
    call ba_emit_insn_mem
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

# Generic SSE2 binary: r13d = prefix (F2/66), r14d = opcode2
.Lba_i_sse_bin:
    cmp QWORD PTR [ba_op2 + 0], BA_OP_MEM
    je .Lba_sse_bin_m
    mov edi, r13d
    call ba_emit_text_u8
    mov rbx, [ba_op1 + 8]
    mov r15, [ba_op2 + 8]
    xor edi, edi
    mov rsi, rbx
    mov rdx, r15
    xor ecx, ecx
    call ba_emit_rex_rr
    mov edi, 0x0F
    call ba_emit_text_u8
    mov edi, r14d
    call ba_emit_text_u8
    and ebx, 7
    shl ebx, 3
    and r15d, 7
    lea edi, [r15 + 0xC0]
    or edi, ebx
    call ba_emit_text_u8
    jmp .Lba_line_ret

.Lba_sse_bin_m:
    xor edi, edi
    mov esi, r13d
    mov edx, 0x0F
    mov ecx, r14d
    mov r8, [ba_op1 + 8]
    xor r9d, r9d
    lea r10, [ba_op2]
    call ba_emit_insn_mem
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

.Lba_i_cvtsi2sd:
    mov r14d, 0x2A
    jmp .Lba_cvt_common
.Lba_i_cvttsd2si:
    mov r14d, 0x2C
.Lba_cvt_common:
    cmp QWORD PTR [ba_op2 + 0], BA_OP_MEM
    je .Lba_cvt_m
    mov edi, 0xF2
    call ba_emit_text_u8
    mov rbx, [ba_op1 + 8]
    mov r15, [ba_op2 + 8]
    mov edi, 1
    mov rsi, rbx
    mov rdx, r15
    xor ecx, ecx
    call ba_emit_rex_rr
    mov edi, 0x0F
    call ba_emit_text_u8
    mov edi, r14d
    call ba_emit_text_u8
    and ebx, 7
    shl ebx, 3
    and r15d, 7
    lea edi, [r15 + 0xC0]
    or edi, ebx
    call ba_emit_text_u8
    jmp .Lba_line_ret
.Lba_cvt_m:
    mov edi, 1
    mov esi, 0xF2
    mov edx, 0x0F
    mov ecx, r14d
    mov r8, [ba_op1 + 8]
    xor r9d, r9d
    lea r10, [ba_op2]
    call ba_emit_insn_mem
    call ba_finish_pending_reloc
    jmp .Lba_line_ret

# ------------------------------------------------------------------------------
# Directives (.text, .data, .rodata, .bss, .section, .globl, .align, .byte, .quad, .double, .string)
# ------------------------------------------------------------------------------
.Lba_directive:
    xor rcx, rcx
.Lba_dir_rd:
    cmp r8, r9
    jge .Lba_dir_rd_done
    movzx eax, BYTE PTR [r12 + r8]
    cmp al, ' '
    je .Lba_dir_rd_done
    cmp al, 9
    je .Lba_dir_rd_done
    cmp al, 13
    je .Lba_dir_rd_done
    cmp rcx, 62
    jge .Lba_dir_rd_sk
    lea rdx, [ba_mnem_buf]
    mov [rdx + rcx], al
    inc rcx
.Lba_dir_rd_sk:
    inc r8
    jmp .Lba_dir_rd
.Lba_dir_rd_done:
    lea rdx, [ba_mnem_buf]
    mov BYTE PTR [rdx + rcx], 0

    lea rdi, [ba_d_intel]
    call ba_mnem_eq
    je .Lba_line_ret
    lea rdi, [ba_d_file]
    call ba_mnem_eq
    je .Lba_line_ret
    lea rdi, [ba_d_loc]
    call ba_mnem_eq
    je .Lba_line_ret

    lea rdi, [ba_d_text]
    call ba_mnem_eq
    je .Lba_set_text
    lea rdi, [ba_d_data]
    call ba_mnem_eq
    je .Lba_set_data
    lea rdi, [ba_d_rodata]
    call ba_mnem_eq
    je .Lba_set_data
    lea rdi, [ba_d_bss]
    call ba_mnem_eq
    je .Lba_set_bss
    lea rdi, [ba_d_section]
    call ba_mnem_eq
    je .Lba_dir_section
    lea rdi, [ba_d_global]
    call ba_mnem_eq
    je .Lba_dir_globl
    lea rdi, [ba_d_globl]
    call ba_mnem_eq
    je .Lba_dir_globl
    lea rdi, [ba_d_align]
    call ba_mnem_eq
    je .Lba_dir_align
    lea rdi, [ba_d_byte]
    call ba_mnem_eq
    je .Lba_dir_byte
    lea rdi, [ba_d_quad]
    call ba_mnem_eq
    je .Lba_dir_quad
    lea rdi, [ba_d_double]
    call ba_mnem_eq
    je .Lba_dir_double
    lea rdi, [ba_d_string]
    call ba_mnem_eq
    je .Lba_dir_string
    lea rdi, [ba_d_asciz]
    call ba_mnem_eq
    je .Lba_dir_string
    lea rdi, [ba_d_skip]
    call ba_mnem_eq
    je .Lba_dir_skip
    lea rdi, [ba_d_zero]
    call ba_mnem_eq
    je .Lba_dir_skip
    jmp .Lba_line_ret

.Lba_set_text:
    mov QWORD PTR [asm_cur_sec], BA_SEC_TEXT
    jmp .Lba_line_ret
.Lba_set_data:
    mov QWORD PTR [asm_cur_sec], BA_SEC_DATA
    mov rdi, 8
    call ba_align_sec
    jmp .Lba_line_ret
.Lba_set_bss:
    mov QWORD PTR [asm_cur_sec], BA_SEC_BSS
    mov rdi, 8
    call ba_align_sec
    jmp .Lba_line_ret

.Lba_dir_section:
    call ba_skip_ws
    cmp r8, r9
    jge .Lba_line_ret
    # Check .text / .rodata / .data / .bss
    cmp BYTE PTR [r12 + r8 + 1], 't'
    je .Lba_set_text
    cmp BYTE PTR [r12 + r8 + 1], 'b'
    je .Lba_set_bss
    jmp .Lba_set_data

.Lba_dir_globl:
.Lba_gl_lp:
    call ba_skip_ws
    cmp r8, r9
    jge .Lba_line_ret
    mov r14, r8
.Lba_gl_id:
    cmp r8, r9
    jge .Lba_gl_id_end
    movzx eax, BYTE PTR [r12 + r8]
    call ba_is_sym_char
    test eax, eax
    jz .Lba_gl_id_end
    inc r8
    jmp .Lba_gl_id
.Lba_gl_id_end:
    cmp r8, r14
    je .Lba_line_ret
    lea rdi, [r12 + r14]
    mov rsi, r8
    sub rsi, r14
    call ba_intern_sym
    shl rax, 5
    lea rcx, [asm_syms + rax]
    or QWORD PTR [rcx + 16], BA_SYM_GLOBAL
    call ba_skip_ws
    cmp r8, r9
    jge .Lba_line_ret
    cmp BYTE PTR [r12 + r8], ','
    jne .Lba_line_ret
    inc r8
    jmp .Lba_gl_lp

.Lba_dir_align:
    call ba_parse_int64
    mov rdi, rax
    call ba_align_sec
    jmp .Lba_line_ret

.Lba_dir_byte:
.Lba_db_lp:
    call ba_skip_ws
    cmp r8, r9
    jge .Lba_line_ret
    call ba_parse_int64
    mov rdi, rax
    call ba_emit_sec_u8
    call ba_skip_ws
    cmp r8, r9
    jge .Lba_line_ret
    cmp BYTE PTR [r12 + r8], ','
    jne .Lba_line_ret
    inc r8
    jmp .Lba_db_lp

.Lba_dir_quad:
.Lba_dq_lp:
    call ba_skip_ws
    cmp r8, r9
    jge .Lba_line_ret
    call ba_parse_int64
    mov rdi, rax
    call ba_emit_sec_u64
    call ba_skip_ws
    cmp r8, r9
    jge .Lba_line_ret
    cmp BYTE PTR [r12 + r8], ','
    jne .Lba_line_ret
    inc r8
    jmp .Lba_dq_lp

.Lba_dir_double:
    call ba_parse_double_bits
    mov rdi, rax
    call ba_emit_sec_u64
    jmp .Lba_line_ret

.Lba_dir_skip:
    call ba_parse_int64
    mov r14, rax
.Lba_dsk_lp:
    cmp r14, 0
    jle .Lba_line_ret
    xor edi, edi
    call ba_emit_sec_u8
    dec r14
    jmp .Lba_dsk_lp

.Lba_dir_string:
    call ba_skip_ws
    cmp r8, r9
    jge .Lba_line_ret
    cmp BYTE PTR [r12 + r8], '"'
    jne .Lba_line_ret
    inc r8
.Lba_ds_lp:
    cmp r8, r9
    jge .Lba_ds_end
    movzx eax, BYTE PTR [r12 + r8]
    inc r8
    cmp al, '"'
    je .Lba_ds_end
    cmp al, '\\'
    jne .Lba_ds_emit
    cmp r8, r9
    jge .Lba_ds_end
    movzx eax, BYTE PTR [r12 + r8]
    inc r8
    cmp al, 'n'
    jne .Lba_ds_t
    mov eax, 10
    jmp .Lba_ds_emit
.Lba_ds_t:
    cmp al, 't'
    jne .Lba_ds_r
    mov eax, 9
    jmp .Lba_ds_emit
.Lba_ds_r:
    cmp al, 'r'
    jne .Lba_ds_0
    mov eax, 13
    jmp .Lba_ds_emit
.Lba_ds_0:
    cmp al, '0'
    jne .Lba_ds_emit
    xor eax, eax
.Lba_ds_emit:
    mov edi, eax
    call ba_emit_sec_u8
    jmp .Lba_ds_lp
.Lba_ds_end:
    xor edi, edi
    call ba_emit_sec_u8

.Lba_line_ret:
    pop r15
    pop r14
    pop r13
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------------------------
# Public Entry Points:
#   ba_assemble_append(rdi: text_ptr, rsi: text_len) -> rax = asm_text_len
#   assemble_text(rdi: text_ptr, rsi: text_len) -> resets & assembles
# ------------------------------------------------------------------------------
.globl ba_assemble_append
ba_assemble_append:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi                # text_ptr
    mov r13, rsi                # text_len
    mov QWORD PTR [asm_cur_sec], BA_SEC_TEXT
    xor r15, r15                # text cursor
    mov QWORD PTR [asm_line_num], 1

.Lba_main_lp:
    cmp r15, r13
    jge .Lba_main_done

    # Find end of current line, tracking quotes to strip unquoted '#' comments
    mov r8, r15                 # line_start
    mov r14, r15                # scan cursor
    mov r9, -1                  # effective line_end (before comment)
    xor ebx, ebx                # quote state: 0=none, 1='"', 2='\''

.Lba_scan_nl:
    cmp r14, r13
    jge .Lba_got_nl
    movzx eax, BYTE PTR [r12 + r14]
    cmp al, 10
    je .Lba_got_nl
    test ebx, ebx
    jnz .Lba_in_q
    cmp al, '"'
    je .Lba_ent_dq
    cmp al, '\''
    je .Lba_ent_sq
    cmp al, '#'
    jne .Lba_scan_adv
    cmp r9, -1
    jne .Lba_scan_adv
    mov r9, r14                 # mark start of comment
    jmp .Lba_scan_adv

.Lba_ent_dq:
    mov ebx, 1
    jmp .Lba_scan_adv
.Lba_ent_sq:
    mov ebx, 2
    jmp .Lba_scan_adv

.Lba_in_q:
    cmp al, '\\'
    jne .Lba_chk_qend
    inc r14
    jmp .Lba_scan_adv
.Lba_chk_qend:
    cmp ebx, 1
    jne .Lba_chk_sqend
    cmp al, '"'
    jne .Lba_scan_adv
    xor ebx, ebx
    jmp .Lba_scan_adv
.Lba_chk_sqend:
    cmp al, '\''
    jne .Lba_scan_adv
    xor ebx, ebx

.Lba_scan_adv:
    inc r14
    jmp .Lba_scan_nl

.Lba_got_nl:
    cmp r9, -1
    jne .Lba_trim_end
    mov r9, r14
.Lba_trim_end:
    # Trim trailing spaces/tabs/\r
    cmp r9, r8
    jle .Lba_do_line
    movzx eax, BYTE PTR [r12 + r9 - 1]
    cmp al, ' '
    je .Lba_trim_dec
    cmp al, 9
    je .Lba_trim_dec
    cmp al, 13
    je .Lba_trim_dec
    jmp .Lba_do_line
.Lba_trim_dec:
    dec r9
    jmp .Lba_trim_end

.Lba_do_line:
    cmp r8, r9
    jge .Lba_next_line
    call ba_assemble_line

.Lba_next_line:
    lea r15, [r14 + 1]
    inc QWORD PTR [asm_line_num]
    jmp .Lba_main_lp

.Lba_main_done:
    mov rax, [asm_text_len]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

.globl assemble_text
assemble_text:
    push rbp
    mov rbp, rsp
    push rdi
    push rsi
    call ba_reset
    pop rsi
    pop rdi
    call ba_assemble_append
    mov rsp, rbp
    pop rbp
    ret

.data
ba_s_ret:        .string "ret"
ba_s_syscall:    .string "syscall"
ba_s_cqo:        .string "cqo"
ba_s_cdq:        .string "cdq"
ba_s_nop:        .string "nop"
ba_s_push:       .string "push"
ba_s_pop:        .string "pop"
ba_s_neg:        .string "neg"
ba_s_inc:        .string "inc"
ba_s_dec:        .string "dec"
ba_s_idiv:       .string "idiv"
ba_s_div:        .string "div"
ba_s_mov:        .string "mov"
ba_s_movabs:     .string "movabs"
ba_s_lea:        .string "lea"
ba_s_movzx:      .string "movzx"
ba_s_add:        .string "add"
ba_s_sub:        .string "sub"
ba_s_and:        .string "and"
ba_s_or:         .string "or"
ba_s_xor:        .string "xor"
ba_s_cmp:        .string "cmp"
ba_s_test:       .string "test"
ba_s_imul:       .string "imul"
ba_s_shr:        .string "shr"
ba_s_shl:        .string "shl"
ba_s_sal:        .string "sal"
ba_s_sar:        .string "sar"
ba_s_jmp:        .string "jmp"
ba_s_call:       .string "call"
ba_s_movq:       .string "movq"
ba_s_movsd:      .string "movsd"
ba_s_addsd:      .string "addsd"
ba_s_subsd:      .string "subsd"
ba_s_mulsd:      .string "mulsd"
ba_s_divsd:      .string "divsd"
ba_s_ucomisd:    .string "ucomisd"
ba_s_pxor:       .string "pxor"
ba_s_cvtsi2sd:   .string "cvtsi2sd"
ba_s_cvttsd2si:  .string "cvttsd2si"

ba_d_intel:      .string ".intel_syntax"
ba_d_file:       .string ".file"
ba_d_loc:        .string ".loc"
ba_d_text:       .string ".text"
ba_d_data:       .string ".data"
ba_d_rodata:     .string ".rodata"
ba_d_bss:        .string ".bss"
ba_d_section:    .string ".section"
ba_d_global:     .string ".global"
ba_d_globl:      .string ".globl"
ba_d_align:      .string ".align"
ba_d_byte:       .string ".byte"
ba_d_quad:       .string ".quad"
ba_d_double:     .string ".double"
ba_d_string:     .string ".string"
ba_d_asciz:      .string ".asciz"
ba_d_skip:       .string ".skip"
ba_d_zero:       .string ".zero"

ba_msg_undef:    .string "Rubix Built-in Linker Error: undefined symbol: "
ba_msg_syntax:   .string "Rubix Built-in Assembler Error: unrecognized instruction: "
ba_msg_nl:       .string "\n"
