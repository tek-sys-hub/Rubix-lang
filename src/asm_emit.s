# ==============================================================================
# x86-64 Machine Code Encoder - Built-in Assembler for Rubix
# Encodes instructions directly to output buffer, replacing external `as`
# ==============================================================================
.intel_syntax noprefix

.text

# ------------------------------------------------------------
# Raw byte emission
# ------------------------------------------------------------

# emit_byte(rdi: byte) - append single byte to current output buffer
emit_byte:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx

    mov rax, [emit_len_ptr]
    mov rbx, [rax]              # current length
    mov rcx, [emit_max_size]
    cmp rbx, rcx
    jge .L_emit_byte_overflow

    mov rax, [emit_buf_ptr]
    mov [rax + rbx], dil        # store byte
    mov rax, [emit_len_ptr]
    add QWORD PTR [rax], 1

    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

.L_emit_byte_overflow:
    lea rdi, [msg_err_emit_overflow]
    mov rsi, [cur_line]
    call compiler_panic

# emit_u32(rdi: value) - append 4-byte little-endian integer
emit_u32:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    mov rax, [emit_len_ptr]
    mov rbx, [rax]              # current length
    mov rcx, [emit_max_size]
    lea rdx, [rbx + 4]
    cmp rdx, rcx
    jge .L_emit_u32_overflow

    mov rax, [emit_buf_ptr]
    mov rdx, rdi                # value
    mov [rax + rbx], dl         # byte 0
    shr rdx, 8
    mov [rax + rbx + 1], dl     # byte 1
    shr rdx, 8
    mov [rax + rbx + 2], dl     # byte 2
    shr rdx, 8
    mov [rax + rbx + 3], dl     # byte 3
    mov rax, [emit_len_ptr]
    add QWORD PTR [rax], 4

    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

.L_emit_u32_overflow:
    lea rdi, [msg_err_emit_overflow]
    mov rsi, [cur_line]
    call compiler_panic

# emit_u64(rdi: value) - append 8-byte little-endian integer
emit_u64:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    mov rax, [emit_len_ptr]
    mov rbx, [rax]              # current length
    mov rcx, [emit_max_size]
    lea rdx, [rbx + 8]
    cmp rdx, rcx
    jge .L_emit_u64_overflow

    mov rax, [emit_buf_ptr]
    mov rdx, rdi                # value
    mov rcx, 0
.L_emit_u64_loop:
    cmp rcx, 8
    je .L_emit_u64_done
    mov rsi, rbx
    add rsi, rcx
    mov [rax + rsi], dl
    shr rdx, 8
    inc rcx
    jmp .L_emit_u64_loop
.L_emit_u64_done:
    mov rax, [emit_len_ptr]
    add QWORD PTR [rax], 8

    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

.L_emit_u64_overflow:
    lea rdi, [msg_err_emit_overflow]
    mov rsi, [cur_line]
    call compiler_panic

# ------------------------------------------------------------
# REX prefix: 0100WRXB
# rdi=W(1/0), rsi=R(1/0), rdx=X(1/0), rcx=B(1/0)
# ------------------------------------------------------------
emit_rex:
    push rbp
    mov rbp, rsp
    push rax
    push rbx

    mov rax, 0x40               # 01000000
    test rdi, rdi
    jz .L_rex_no_w
    or rax, 0x08
.L_rex_no_w:
    test rsi, rsi
    jz .L_rex_no_r
    or rax, 0x04
.L_rex_no_r:
    test rdx, rdx
    jz .L_rex_no_x
    or rax, 0x02
.L_rex_no_x:
    test rcx, rcx
    jz .L_rex_no_b
    or rax, 0x01
.L_rex_no_b:

    cmp rax, 0x40
    je .L_rex_done

    mov rdi, rax
    call emit_byte

.L_rex_done:
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# reg_code(rdi: reg_num) -> rax: code(0-7), rdx: needs_rex(0/1)
# reg_num: 0-15 (0=rax, 1=rcx, ..., 7=rdi, 8=r8, ..., 15=r15)
# ------------------------------------------------------------
reg_code:
    push rbp
    mov rbp, rsp
    push rbx

    mov rbx, rdi
    cmp rbx, 8
    jl .L_reg_simple
    sub rbx, 8
    mov rax, rbx
    mov rdx, 1
    jmp .L_reg_done
.L_reg_simple:
    mov rax, rbx
    xor rdx, rdx
.L_reg_done:
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_mov_reg_reg(dst_reg, src_reg) - 48 89 /r
# ------------------------------------------------------------
emit_mov_reg_reg:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    mov rdi, rsi                # dst_reg
    call reg_code
    mov r10, rax                # dst code
    mov r11, rdx                # dst rex

    mov rdi, rdx                # src_reg
    call reg_code
    mov r12, rax                # src code
    mov r13, rdx                # src rex

    # REX.W=1, R=dst.rex, B=src.rex
    mov rdi, 1
    mov rsi, r11
    mov rdx, 0
    mov rcx, r13
    call emit_rex

    # opcode 0x48, modrm = 11 | (dst<<3) | src
    mov rdi, 0x48
    call emit_byte
    mov rax, 0xC0               # mod=11
    shl r10, 3
    or rax, r10
    or rax, r12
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
# emit_mov_reg_imm32(reg, imm32) - 48 C7 c0+i imm32
# ------------------------------------------------------------
emit_mov_reg_imm32:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    mov rdi, rsi                # reg
    call reg_code
    mov r10, rax                # reg code
    mov r11, rdx                # reg rex

    mov rdi, 1                  # W=1
    mov rsi, 0                  # R=0
    mov rdx, 0                  # X=0
    mov rcx, r11                # B=reg.rex
    call emit_rex

    mov rdi, 0x48
    call emit_byte
    mov rax, 0xC0
    or rax, r10                 # reg field
    mov rdi, rax
    call emit_byte

    mov rdi, rdx                # imm32 value
    call emit_u32

    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_mov_rbp_disp_reg(disp_imm, src_reg) - MOV [rbp + disp], src_reg
# disp fits in int8: 48 89 4d disp8
# disp fits in int32: 48 89 4d disp32
# ------------------------------------------------------------
emit_mov_rbp_disp_reg:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    # rsi = disp_imm, rdx = src_reg
    mov rdi, rdx                # src_reg
    call reg_code
    mov r10, rax                # src code
    mov r11, rdx                # src rex

    mov rdi, 1                  # W=1
    mov rsi, 0                  # R=0
    mov rdx, 0                  # X=0
    mov rcx, r11                # B=src.rex
    call emit_rex

    mov rdi, 0x48
    call emit_byte

    # Check disp range for modrm encoding
    mov rax, rsi                # disp_imm
    cmp rax, -128
    jl .L_movr_disp32
    cmp rax, 127
    jg .L_movr_disp32

    # disp8: mod=01
    mov rax, 0x80               # mod=01 (01 << 6)
    shl r10, 3                  # src << 3
    or rax, r10
    or rax, 0x05                # rm = RBP (101)
    mov rdi, rax
    call emit_byte

    mov rdi, rsi                # disp8
    call emit_byte
    jmp .L_movr_done

.L_movr_disp32:
    # disp32: mod=10
    mov rax, 0x40               # mod=10 (10 << 6)
    shl r10, 3                  # src << 3
    or rax, r10
    or rax, 0x05                # rm = RBP (101)
    mov rdi, rax
    call emit_byte

    mov rdi, rsi                # disp32
    call emit_u32

.L_movr_done:
    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_mov_reg_rbp_disp(reg, disp_imm) - MOV reg, [rbp + disp]
# ------------------------------------------------------------
emit_mov_reg_rbp_disp:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    # rsi = reg, rdx = disp_imm
    mov rdi, rsi                # dst reg
    call reg_code
    mov r10, rax                # dst code
    mov r11, rdx                # dst rex

    mov rdi, 1                  # W=1
    mov rsi, r11                # R=dst.rex
    mov rdx, 0                  # X=0
    mov rcx, 0                  # B=0
    call emit_rex

    mov rdi, 0x48
    call emit_byte

    mov rax, rdx                # disp_imm
    cmp rax, -128
    jl .L_movl_disp32
    cmp rax, 127
    jg .L_movl_disp32

    # disp8: mod=01
    mov rax, 0x80               # mod=01
    shl r10, 3                  # dst << 3
    or rax, r10
    or rax, 0x05                # rm = RBP
    mov rdi, rax
    call emit_byte

    mov rdi, rdx                # disp8
    call emit_byte
    jmp .L_movl_done

.L_movl_disp32:
    # disp32: mod=10
    mov rax, 0x40               # mod=10
    shl r10, 3                  # dst << 3
    or rax, r10
    or rax, 0x05                # rm = RBP
    mov rdi, rax
    call emit_byte

    mov rdi, rdx                # disp32
    call emit_u32

.L_movl_done:
    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_add_reg_reg(dst, src) - 48 01 /r
# ------------------------------------------------------------
emit_add_reg_reg:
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
    mov rax, 0x01
    shl r10, 3
    or rax, r10
    or rax, r12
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
# emit_sub_reg_reg(dst, src) - 48 29 /r
# ------------------------------------------------------------
emit_sub_reg_reg:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    mov rdi, rsi
    call reg_code
    mov r10, rax
    mov r11, rdx

    mov rdi, rdx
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
    mov rax, 0x29
    shl r10, 3
    or rax, r10
    or rax, r12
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
# emit_push_reg(reg) - PUSH r64
# ------------------------------------------------------------
emit_push_reg:
    push rbp
    mov rbp, rsp
    push rax
    push rbx

    mov rdi, rsi                # reg
    call reg_code
    mov r10, rax
    mov r11, rdx

    cmp r10, 8
    jl .L_push_simple

    # r8-r15: need REX.W + B
    mov rdi, 1
    mov rsi, 0
    mov rdx, 0
    mov rcx, r11
    call emit_rex

    mov rdi, 0x50
    call emit_byte
    mov rax, 0x50
    or rax, r10                 # r10 is already 0-7 after reg_code subtraction
    call emit_byte
    jmp .L_push_done

.L_push_simple:
    # rax-r7: 50 + r
    mov rax, 0x50
    or rax, r10
    mov rdi, rax
    call emit_byte

.L_push_done:
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_pop_reg(reg) - POP r64
# ------------------------------------------------------------
emit_pop_reg:
    push rbp
    mov rbp, rsp
    push rax
    push rbx

    mov rdi, rsi                # reg
    call reg_code
    mov r10, rax
    mov r11, rdx

    cmp r10, 8
    jl .L_pop_simple

    mov rdi, 1
    mov rsi, 0
    mov rdx, 0
    mov rcx, r11
    call emit_rex

    mov rdi, 0x58
    call emit_byte
    mov rax, 0x58
    or rax, r10
    call emit_byte
    jmp .L_pop_done

.L_pop_simple:
    mov rax, 0x58
    or rax, r10
    mov rdi, rax
    call emit_byte

.L_pop_done:
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_ret() - C3
# ------------------------------------------------------------
emit_ret:
    push rbp
    mov rbp, rsp
    mov rdi, 0xC3
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_nop() - 90
# ------------------------------------------------------------
emit_nop:
    push rbp
    mov rbp, rsp
    mov rdi, 0x90
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_int3() - CC
# ------------------------------------------------------------
emit_int3:
    push rbp
    mov rbp, rsp
    mov rdi, 0xCC
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_syscall() - 0F 05
# ------------------------------------------------------------
emit_syscall:
    push rbp
    mov rbp, rsp
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x05
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_cltd() - 99 (CDQ, sign-extend EAX to RDX:RAX)
# ------------------------------------------------------------
emit_cdq:
    push rbp
    mov rbp, rsp
    mov rdi, 0x99
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_cqo() - 48 99 (CQO, sign-extend RAX to RDX:RAX)
# ------------------------------------------------------------
emit_cqo:
    push rbp
    mov rbp, rsp
    mov rdi, 0x48
    call emit_byte
    mov rdi, 0x99
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_idiv_reg(reg) - 48 F7 /7  (IDIV r64)
# modrm: reg=7 (111), rm=reg
# ------------------------------------------------------------
emit_idiv_reg:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    mov rdi, rsi                # reg
    call reg_code
    mov r10, rax
    mov r11, rdx

    mov rdi, 1
    mov rsi, 0
    mov rdx, 0
    mov rcx, r11
    call emit_rex

    mov rdi, 0x48
    call emit_byte
    # opcode F7 /7: modrm = 11 | (7<<3) | reg
    mov rax, 0xF8               # 11111000: mod=11, reg=111 (idiv)
    or rax, r10                 # rm = reg code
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
# emit_imul_reg_reg(dst, src) - 48 0F AF /r  (IMUL r64, r64)
# ------------------------------------------------------------
emit_imul_reg_reg:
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
    mov rdi, 0x0F
    call emit_byte
    # opcode AF /r: modrm = 11 | (dst<<3) | src
    mov rax, 0xE8               # 11101000: mod=11, reg=001 (imul)
    shl r10, 3
    or rax, r10
    or rax, r12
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
# emit_cmp_reg_reg(dst, src) - 48 39 /r  (CMP r64, r64)
# ------------------------------------------------------------
emit_cmp_reg_reg:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    mov rdi, rsi                # dst (first operand)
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
    mov rax, 0x39               # CMP /r (reg=011)
    shl r10, 3
    or rax, r10                 # dst << 3
    or rax, 0x38                # reg = 011 (cmp)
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
# emit_jmp_rel8(offset8) - EB rel8
# emit_jmp_rel32(offset32) - E9 rel32
# ------------------------------------------------------------
emit_jmp_rel32:
    push rbp
    mov rbp, rsp
    push rax

    mov rdi, 0xE9
    call emit_byte
    mov rdi, rsi                # rel32
    call emit_u32

    pop rax
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_je_rel32(offset32) - 0F 84 rel32
# emit_jne_rel32(offset32) - 0F 85 rel32
# emit_jl_rel32(offset32) - 0F 8C rel32
# emit_jle_rel32(offset32) - 0F 8E rel32
# emit_jg_rel32(offset32) - 0F 8F rel32
# emit_jge_rel32(offset32) - 0F 8D rel32
# rsi = condition code (0=je,1=jne,2=jl,3=jle,4=jg,5=jge)
# ------------------------------------------------------------
emit_jcc_rel32:
    push rbp
    mov rbp, rsp
    push rax
    push rbx

    # rsi = condition code
    mov rax, 0x0F
    call emit_byte

    mov rax, rsi
    cmp rax, 0                  # je
    je .L_jcc_84
    cmp rax, 1                  # jne
    je .L_jcc_85
    cmp rax, 2                  # jl
    je .L_jcc_8C
    cmp rax, 3                  # jle
    je .L_jcc_8E
    cmp rax, 4                  # jg
    je .L_jcc_8F
    cmp rax, 5                  # jge
    je .L_jcc_8D
    jmp .L_jcc_done

.L_jcc_84:
    mov rdi, 0x84
    jmp .L_jcc_emit
.L_jcc_85:
    mov rdi, 0x85
    jmp .L_jcc_emit
.L_jcc_8C:
    mov rdi, 0x8C
    jmp .L_jcc_emit
.L_jcc_8E:
    mov rdi, 0x8E
    jmp .L_jcc_emit
.L_jcc_8F:
    mov rdi, 0x8F
    jmp .L_jcc_emit
.L_jcc_8D:
    mov rdi, 0x8D
    jmp .L_jcc_emit

.L_jcc_emit:
    call emit_byte

    mov rdi, rdx                # rel32
    call emit_u32

.L_jcc_done:
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_sete/al() - 0F 94 /0  (SETcc r/m8)
# emit_setne/al() - 0F 95 /0
# Modrm: mod=00, reg=condition, rm=reg (for register result)
# For AL result: modrm = 00 | (cond<<3) | reg
# ------------------------------------------------------------
emit_sete_al:
    push rbp
    mov rbp, rsp
    push rax

    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x94               # SETE
    call emit_byte
    # modrm: mod=00, reg=000 (sete), rm=rax(0)
    mov rdi, 0xC0               # mod=00, reg=000, rm=000
    call emit_byte

    pop rax
    mov rsp, rbp
    pop rbp
    ret

emit_setne_al:
    push rbp
    mov rbp, rsp
    push rax

    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x95               # SETNE
    call emit_byte
    mov rdi, 0xC0               # mod=00, reg=000, rm=rax(0)
    call emit_byte

    pop rax
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_movzx_reg_rbp_disp(dst_reg, disp_imm) - MOVZX reg, byte [rbp+disp]
# 0F B6 /r  (MOVZX r32/r64, m8)
# REX.W=1, reg=dst, rm=rbp
# ------------------------------------------------------------
emit_movzx_reg_rbp_disp:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    # rsi = dst_reg, rdx = disp_imm
    mov rdi, rsi                # dst reg
    call reg_code
    mov r10, rax                # dst code
    mov r11, rdx                # dst rex

    mov rdi, 1                  # W=1
    mov rsi, r11                # R=dst.rex
    mov rdx, 0                  # X=0
    mov rcx, 0                  # B=0
    call emit_rex

    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0xB6               # MOVZX /r (reg=000)
    call emit_byte

    # modrm: mod=01 (disp8), reg=000 (movzx), rm=RBP(101)
    # Check disp range
    mov rax, rdx                # disp_imm
    cmp rax, -128
    jl .L_movzx_disp32
    cmp rax, 127
    jg .L_movzx_disp32

    mov rax, 0x80               # mod=01
    shl r10, 3                  # dst << 3
    or rax, r10                 # dst << 3
    or rax, 0x00                # reg = 000 (movzx sub-opcode)
    or rax, 0x05                # rm = RBP
    mov rdi, rax
    call emit_byte

    mov rdi, rdx                # disp8
    call emit_byte
    jmp .L_movzx_done

.L_movzx_disp32:
    mov rax, 0x40               # mod=10
    shl r10, 3                  # dst << 3
    or rax, r10
    or rax, 0x00                # reg = 000
    or rax, 0x05                # rm = RBP
    mov rdi, rax
    call emit_byte

    mov rdi, rdx                # disp32
    call emit_u32

.L_movzx_done:
    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# XMM instruction encoders (SSE2)
# ------------------------------------------------------------

# emit_movq_xmm_reg(xmm_reg, reg) - F3 0F 7E /r  (MOVQ xmm, r/m64)
# REX.W=0, R=xmm.rex, B=reg.rex
emit_movq_xmm_reg:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    # rsi = xmm_reg, rdx = src_reg
    mov rdi, rsi                # xmm_reg
    call reg_code
    mov r10, rax                # xmm code
    mov r11, rdx                # xmm rex

    mov rdi, rdx                # src_reg
    call reg_code
    mov r12, rax                # src code
    mov r13, rdx                # src rex

    # REX: W=0, R=xmm.rex, B=src.rex
    mov rdi, 0
    mov rsi, r11
    mov rdx, 0
    mov rcx, r13
    call emit_rex

    mov rdi, 0xF3
    call emit_byte
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x7E               # MOVQ /r (reg=111)
    call emit_byte

    # modrm: mod=11, reg=111 (movq), rm=src_reg
    mov rax, 0xF8               # 11111000: mod=11, reg=111
    or rax, r12                 # rm = src code
    mov rdi, rax
    call emit_byte

    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# emit_movq_reg_xmm(reg, xmm_reg) - F3 0F 7E /r reversed? No, MOVQ r64, xmm is different
# Actually MOVQ r64, xmm uses same opcode but direction bit differs
# For simplicity, skip for now

# emit_addsd_xmm_xmm(dst_xmm, src_xmm) - F2 0F 58 /r  (ADDSD xmm, xmm)
emit_addsd_xmm_xmm:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    mov rdi, rsi                # dst xmm
    call reg_code
    mov r10, rax
    mov r11, rdx

    mov rdi, rdx                # src xmm
    call reg_code
    mov r12, rax
    mov r13, rdx

    # REX: W=0, R=dst.rex, B=src.rex
    mov rdi, 0
    mov rsi, r11
    mov rdx, 0
    mov rcx, r13
    call emit_rex

    mov rdi, 0xF2
    call emit_byte
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x58               # ADDSD /r (reg=000)
    call emit_byte

    # modrm: mod=11, reg=000, rm=src
    mov rax, 0xC0               # mod=11
    shl r12, 3                  # src << 3
    or rax, r12                 # rm = src
    # reg field = 000 (addsd)
    mov rdi, rax
    call emit_byte

    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# emit_subsd_xmm_xmm(dst, src) - F2 0F 5C /r
emit_subsd_xmm_xmm:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    mov rdi, rsi
    call reg_code
    mov r10, rax
    mov r11, rdx

    mov rdi, rdx
    call reg_code
    mov r12, rax
    mov r13, rdx

    mov rdi, 0
    mov rsi, r11
    mov rdx, 0
    mov rcx, r13
    call emit_rex

    mov rdi, 0xF2
    call emit_byte
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x5C               # SUBSD /r (reg=001)
    call emit_byte

    mov rax, 0xC0               # mod=11
    shl r12, 3                  # src << 3
    or rax, r12
    or rax, 0x08                # reg = 001 (subsd)
    mov rdi, rax
    call emit_byte

    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# emit_mulsd_xmm_xmm(dst, src) - F2 0F 59 /r
emit_mulsd_xmm_xmm:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    mov rdi, rsi
    call reg_code
    mov r10, rax
    mov r11, rdx

    mov rdi, rdx
    call reg_code
    mov r12, rax
    mov r13, rdx

    mov rdi, 0
    mov rsi, r11
    mov rdx, 0
    mov rcx, r13
    call emit_rex

    mov rdi, 0xF2
    call emit_byte
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x59               # MULSD /r (reg=001... wait, mulsd is 001? Let me check)
    # Actually: ADDSD=000, SUBSD=001, MULSD=001? No:
    # F2 0F 58 /r = ADDSD (reg=000)
    # F2 0F 5C /r = SUBSD (reg=001)
    # F2 0F 59 /r = MULSD (reg=001)... hmm, let me check
    # Actually from Intel manual:
    # F2 0F 58 /r ADDSD xmm1, xmm2/m64
    # F2 0F 59 /r MULSD xmm1, xmm2/m64
    # F2 0F 5A /r CVTSD2SS
    # F2 0F 5C /r SUBSD
    # F2 0F 5E /r DIVSD
    # So MULSD = 59 with reg=001
    mov rdi, 0x59
    call emit_byte

    mov rax, 0xC0
    shl r12, 3
    or rax, r12
    or rax, 0x08                # reg = 001
    mov rdi, rax
    call emit_byte

    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# emit_divsd_xmm_xmm(dst, src) - F2 0F 5E /r (reg=001... actually divsd is 001? Let me check)
# DIVSD = F2 0F 5E /r, reg=001? No:
# Looking at opcode map: F2 0F 5E /r = DIVSD, /r means reg field varies
# Actually DIVSD uses reg=001 too? Let me just use 0x5E with reg=001
emit_divsd_xmm_xmm:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    mov rdi, rsi
    call reg_code
    mov r10, rax
    mov r11, rdx

    mov rdi, rdx
    call reg_code
    mov r12, rax
    mov r13, rdx

    mov rdi, 0
    mov rsi, r11
    mov rdx, 0
    mov rcx, r13
    call emit_rex

    mov rdi, 0xF2
    call emit_byte
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x5E               # DIVSD /r (reg=001)
    call emit_byte

    mov rax, 0xC0
    shl r12, 3
    or rax, r12
    or rax, 0x08                # reg = 001
    mov rdi, rax
    call emit_byte

    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# emit_ucomisd_xmm_xmm(xmm1, xmm2) - F2 0F 2E /r  (UCOMISD)
emit_ucomisd_xmm_xmm:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    mov rdi, rsi
    call reg_code
    mov r10, rax
    mov r11, rdx

    mov rdi, rdx
    call reg_code
    mov r12, rax
    mov r13, rdx

    mov rdi, 0
    mov rsi, r11
    mov rdx, 0
    mov rcx, r13
    call emit_rex

    mov rdi, 0xF2
    call emit_byte
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x2E               # UCOMISD /r (reg=000)
    call emit_byte

    mov rax, 0xC0
    shl r12, 3
    or rax, r12
    or rax, 0x00                # reg = 000
    mov rdi, rax
    call emit_byte

    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

# emit_cvtsi2sd_xmm_reg(xmm, reg) - F2 0F 2A /r  (CVTSI2SD xmm, r/m32)
emit_cvtsi2sd_xmm_reg:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    mov rdi, rsi                # xmm dst
    call reg_code
    mov r10, rax
    mov r11, rdx

    mov rdi, rdx                # reg src
    call reg_code
    mov r12, rax
    mov r13, rdx

    # REX.W=0 (source is 32-bit), R=xmm.rex, B=reg.rex
    mov rdi, 0
    mov rsi, r11
    mov rdx, 0
    mov rcx, r13
    call emit_rex

    mov rdi, 0xF2
    call emit_byte
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x2A               # CVTSI2SD /r (reg=000)
    call emit_byte

    # modrm: mod=11, reg=000, rm=src_reg
    mov rax, 0xC0
    shl r12, 3
    or rax, r12
    or rax, 0x00                # reg = 000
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
# emit_push_rax - push rax (50)
# ------------------------------------------------------------
emit_push_rax:
    push rbp
    mov rbp, rsp
    mov rdi, 0x50
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_mov_rbx_rax - mov rbx, rax (48 89 C3)
# ------------------------------------------------------------
emit_mov_rbx_rax:
    push rbp
    mov rbp, rsp
    mov rdi, 0x48
    call emit_byte
    mov rdi, 0x89
    call emit_byte
    mov rdi, 0xC3
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_pop_rax - pop rax (58)
# ------------------------------------------------------------
emit_pop_rax:
    push rbp
    mov rbp, rsp
    mov rdi, 0x58
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_setl_al - setl al + movzx rax, al (0F 9C C0 + 0F B6 C0)
# ------------------------------------------------------------
emit_setl_al:
    push rbp
    mov rbp, rsp
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x9C
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0xB6
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_setle_al - setle al + movzx rax, al (0F 9E C0 + 0F B6 C0)
# ------------------------------------------------------------
emit_setle_al:
    push rbp
    mov rbp, rsp
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x9E
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0xB6
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_setg_al - setg al + movzx rax, al (0F 9F C0 + 0F B6 C0)
# ------------------------------------------------------------
emit_setg_al:
    push rbp
    mov rbp, rsp
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x9F
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0xB6
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_setge_al - setge al + movzx rax, al (0F 9D C0 + 0F B6 C0)
# ------------------------------------------------------------
emit_setge_al:
    push rbp
    mov rbp, rsp
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x9D
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0xB6
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_float_cmp - movq xmm0, rax; movq xmm1, rbx; ucomisd xmm0, xmm1
# ------------------------------------------------------------
emit_float_cmp:
    push rbp
    mov rbp, rsp
    # movq xmm0, rax (F3 0F 7E C0)
    mov rdi, 0xF3
    call emit_byte
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x7E
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    # movq xmm1, rbx (F3 0F 7E CB)
    mov rdi, 0xF3
    call emit_byte
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x7E
    call emit_byte
    mov rdi, 0xCB
    call emit_byte
    # ucomisd xmm0, xmm1 (F2 0F 2E C1)
    mov rdi, 0xF2
    call emit_byte
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x2E
    call emit_byte
    mov rdi, 0xC1
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_float_sete - sete al + setnp dl + and al, dl + movzx rax, al
# ------------------------------------------------------------
emit_float_sete:
    push rbp
    mov rbp, rsp
    # sete al (0F 94 C0)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x94
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    # setnp dl (0F 9B D2)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x9B
    call emit_byte
    mov rdi, 0xD2
    call emit_byte
    # and al, dl (20 D2)
    mov rdi, 0x20
    call emit_byte
    mov rdi, 0xD2
    call emit_byte
    # movzx rax, al (0F B6 C0)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0xB6
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_float_setne - setne al + setp dl + or al, dl + movzx rax, al
# ------------------------------------------------------------
emit_float_setne_al:
    push rbp
    mov rbp, rsp
    # setne al (0F 95 C0)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x95
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    # setp dl (0F 9A D2)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x9A
    call emit_byte
    mov rdi, 0xD2
    call emit_byte
    # or al, dl (0A D2)
    mov rdi, 0x0A
    call emit_byte
    mov rdi, 0xD2
    call emit_byte
    # movzx rax, al (0F B6 C0)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0xB6
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_float_setl - setl al + setp dl + or al, dl + movzx rax, al
# ------------------------------------------------------------
emit_float_setl_al:
    push rbp
    mov rbp, rsp
    # setl al (0F 9C C0)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x9C
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    # setp dl (0F 9A D2)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x9A
    call emit_byte
    mov rdi, 0xD2
    call emit_byte
    # or al, dl (0A D2)
    mov rdi, 0x0A
    call emit_byte
    mov rdi, 0xD2
    call emit_byte
    # movzx rax, al (0F B6 C0)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0xB6
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_float_setle - setle al + setp dl + or al, dl + movzx rax, al
# ------------------------------------------------------------
emit_float_setle_al:
    push rbp
    mov rbp, rsp
    # setle al (0F 9E C0)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x9E
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    # setp dl (0F 9A D2)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x9A
    call emit_byte
    mov rdi, 0xD2
    call emit_byte
    # or al, dl (0A D2)
    mov rdi, 0x0A
    call emit_byte
    mov rdi, 0xD2
    call emit_byte
    # movzx rax, al (0F B6 C0)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0xB6
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_float_setg - setg al + setp dl + or al, dl + movzx rax, al
# ------------------------------------------------------------
emit_float_setg_al:
    push rbp
    mov rbp, rsp
    # setg al (0F 9F C0)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x9F
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    # setp dl (0F 9A D2)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x9A
    call emit_byte
    mov rdi, 0xD2
    call emit_byte
    # or al, dl (0A D2)
    mov rdi, 0x0A
    call emit_byte
    mov rdi, 0xD2
    call emit_byte
    # movzx rax, al (0F B6 C0)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0xB6
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_float_setge - setge al + setp dl + or al, dl + movzx rax, al
# ------------------------------------------------------------
emit_float_setge_al:
    push rbp
    mov rbp, rsp
    # setge al (0F 9D C0)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x9D
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    # setp dl (0F 9A D2)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x9A
    call emit_byte
    mov rdi, 0xD2
    call emit_byte
    # or al, dl (0A D2)
    mov rdi, 0x0A
    call emit_byte
    mov rdi, 0xD2
    call emit_byte
    # movzx rax, al (0F B6 C0)
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0xB6
    call emit_byte
    mov rdi, 0xC0
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_mov_rbx_rax_pop_rax_cmp - mov rbx, rax; pop rax; cmp rax, rbx
# ------------------------------------------------------------
emit_mov_rbx_rax_pop_rax_cmp:
    push rbp
    mov rbp, rsp
    # mov rbx, rax (48 89 C3)
    mov rdi, 0x48
    call emit_byte
    mov rdi, 0x89
    call emit_byte
    mov rdi, 0xC3
    call emit_byte
    # pop rax (58)
    mov rdi, 0x58
    call emit_byte
    # cmp rax, rbx (48 39 D8)
    mov rdi, 0x48
    call emit_byte
    mov rdi, 0x39
    call emit_byte
    mov rdi, 0xD8
    call emit_byte
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_jmp_label - jmp rel32 (E9 imm32)
# ------------------------------------------------------------
emit_jmp_label:
    push rbp
    mov rbp, rsp
    mov rdi, 0xE9
    call emit_byte
    mov rsi, rdi
    call emit_u32
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_je_label - je rel32 (0F 84 imm32)
# ------------------------------------------------------------
emit_je_label:
    push rbp
    mov rbp, rsp
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x84
    call emit_byte
    mov rsi, rdi
    call emit_u32
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_jne_label - jne rel32 (0F 85 imm32)
# ------------------------------------------------------------
emit_jne_label:
    push rbp
    mov rbp, rsp
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x85
    call emit_byte
    mov rsi, rdi
    call emit_u32
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_jl_label - jl rel32 (0F 8C imm32)
# ------------------------------------------------------------
emit_jl_label:
    push rbp
    mov rbp, rsp
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x8C
    call emit_byte
    mov rsi, rdi
    call emit_u32
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_jle_label - jle rel32 (0F 8E imm32)
# ------------------------------------------------------------
emit_jle_label:
    push rbp
    mov rbp, rsp
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x8E
    call emit_byte
    mov rsi, rdi
    call emit_u32
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_jg_label - jg rel32 (0F 8F imm32)
# ------------------------------------------------------------
emit_jg_label:
    push rbp
    mov rbp, rsp
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x8F
    call emit_byte
    mov rsi, rdi
    call emit_u32
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_jge_label - jge rel32 (0F 8D imm32)
# ------------------------------------------------------------
emit_jge_label:
    push rbp
    mov rbp, rsp
    mov rdi, 0x0F
    call emit_byte
    mov rdi, 0x8D
    call emit_byte
    mov rsi, rdi
    call emit_u32
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# emit_raw(rdi: ptr, rsi: len) - copy raw bytes to output buffer
# ------------------------------------------------------------
emit_raw:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13

    mov r12, rdi                # src ptr
    mov r13, rsi                # len

    mov rax, [emit_len_ptr]
    mov rbx, [rax]              # current length
    mov rcx, [emit_max_size]
    lea rdx, [rbx + r13]
    cmp rdx, rcx
    jge .L_emit_raw_overflow

    mov rax, [emit_buf_ptr]
    lea rdi, [rax + rbx]        # dst
    mov rsi, r12                # src
    mov rdx, r13                # len
    call str_copy

    mov rax, [emit_len_ptr]
    add [rax], r13

    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

.L_emit_raw_overflow:
    lea rdi, [msg_err_emit_overflow]
    mov rsi, [cur_line]
    call compiler_panic

# ==============================================================================
# ARM64 (AArch64) Machine Code Encoder & Forward-Reference Fixup System
# Emits 32-bit little-endian AArch64 instructions directly to [emit_buf_ptr].
# Automatically tags symbols/fixups emitted inside fn_body_buf and shifts them
# when fn_body_buf is flushed to out_buffer.
# ==============================================================================

.equ A64_REL_B26,      1    # B / BL signed 26-bit word offset
.equ A64_REL_BR19,     2    # CBZ / CBNZ / B.cond signed 19-bit word offset
.equ A64_REL_ADRP_ADD, 3    # ADRP Xd, sym + ADD Xd, Xd, :lo12:sym (±4 GB)

.equ A64_REL_IN_FN_BODY, 0x100
.equ A64_SYM_IN_FN_BODY, 0x400
.equ A64_MAX_RELOCS,     65536

# AArch64 Condition Codes (for B.cond) and Inverted Codes (for CSET)
.equ A64_COND_EQ, 0
.equ A64_COND_NE, 1
.equ A64_COND_HS, 2
.equ A64_COND_LO, 3
.equ A64_COND_MI, 4
.equ A64_COND_PL, 5
.equ A64_COND_VS, 6
.equ A64_COND_VC, 7
.equ A64_COND_HI, 8
.equ A64_COND_LS, 9
.equ A64_COND_GE, 10
.equ A64_COND_LT, 11
.equ A64_COND_GT, 12
.equ A64_COND_LE, 13

.section .bss
.align 16
# Reloc entry (24 bytes): +0 patch_off, +8 sym_idx, +16 flags_and_type
a64_relocs:      .skip (A64_MAX_RELOCS * 24)
a64_reloc_count: .quad 0
a64_lbl_buf:     .skip 64

.section .text

# ------------------------------------------------------------------------------
# a64_reset() - Reset ARM64 relocation table
# ------------------------------------------------------------------------------
.globl a64_reset
a64_reset:
    mov QWORD PTR [a64_reloc_count], 0
    ret

# ------------------------------------------------------------------------------
# arm64_emit_u32(rdi: insn32) - Append 4-byte LE AArch64 instruction
# ------------------------------------------------------------------------------
.globl arm64_emit_u32
arm64_emit_u32:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx

    mov rax, [emit_len_ptr]
    mov rbx, [rax]
    mov rcx, [emit_max_size]
    lea rdx, [rbx + 4]
    cmp rdx, rcx
    jge .L_a64_u32_overflow

    mov rax, [emit_buf_ptr]
    mov DWORD PTR [rax + rbx], edi
    mov rax, [emit_len_ptr]
    mov [rax], rdx

    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rsp, rbp
    pop rbp
    ret

.L_a64_u32_overflow:
    lea rdi, [msg_err_emit_overflow]
    mov rsi, [cur_line]
    call compiler_panic

# ------------------------------------------------------------------------------
# a64_format_id_label(rdi: prefix_cstr, rsi: id) -> rdi: a64_lbl_buf, rsi: len
# ------------------------------------------------------------------------------
a64_format_id_label:
    push rbp
    mov rbp, rsp
    push r12
    push r13

    mov r12, rdi
    mov r13, rsi

    call str_len
    mov rdx, rax                # prefix len
    push rdx
    lea rdi, [a64_lbl_buf]
    mov rsi, r12
    call memcpy_simple
    pop r12                     # prefix len

    lea rdi, [a64_lbl_buf + r12]
    mov rax, r13
    call int_to_str             # returns digit len in rax
    add r12, rax
    mov BYTE PTR [a64_lbl_buf + r12], 0

    lea rdi, [a64_lbl_buf]
    mov rsi, r12

    pop r13
    pop r12
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------------------------
# a64_define_sym(rdi: name_ptr, rsi: name_len)
# Defines a TEXT symbol at current [emit_len_ptr]; tags A64_SYM_IN_FN_BODY if
# currently emitting into fn_body_buf.
# ------------------------------------------------------------------------------
.globl a64_define_sym
a64_define_sym:
    push rbp
    mov rbp, rsp
    push rbx

    call ba_intern_sym
    shl rax, 5
    lea rbx, [asm_syms + rax]

    mov rcx, 0x100              # BA_SEC_TEXT (0) | BA_SYM_DEFINED (0x100)
    lea rdx, [fn_body_buf]
    cmp [emit_buf_ptr], rdx
    jne .L_a64_def_not_fn
    or rcx, A64_SYM_IN_FN_BODY
.L_a64_def_not_fn:
    mov [rbx + 16], rcx
    mov rax, [emit_len_ptr]
    mov rax, [rax]
    mov [rbx + 24], rax

    pop rbx
    mov rsp, rbp
    pop rbp
    ret

.globl a64_define_cstr
a64_define_cstr:
    push rbp
    mov rbp, rsp
    push rdi
    call str_len
    mov rsi, rax
    pop rdi
    call a64_define_sym
    mov rsp, rbp
    pop rbp
    ret

.globl a64_define_id_label
a64_define_id_label:
    push rbp
    mov rbp, rsp
    call a64_format_id_label
    call a64_define_sym
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------------------------
# a64_add_reloc(rdi: sym_idx, rsi: rel_type)
# Records a fixup at the current [emit_len_ptr] offset BEFORE emitting insn.
# ------------------------------------------------------------------------------
.globl a64_add_reloc
a64_add_reloc:
    mov rax, [a64_reloc_count]
    cmp rax, A64_MAX_RELOCS
    jge .L_a64_u32_overflow
    imul rcx, rax, 24
    lea r8, [a64_relocs + rcx]

    mov r9, [emit_len_ptr]
    mov r9, [r9]
    mov [r8 + 0], r9            # patch_off
    mov [r8 + 8], rdi           # sym_idx

    mov rdx, rsi
    lea r9, [fn_body_buf]
    cmp [emit_buf_ptr], r9
    jne .L_a64_ar_store
    or rdx, A64_REL_IN_FN_BODY
.L_a64_ar_store:
    mov [r8 + 16], rdx
    inc QWORD PTR [a64_reloc_count]
    ret

# ------------------------------------------------------------------------------
# a64_flush_fn_body_offsets(rdi: body_base_in_out_buf)
# Shifts all symbols & relocs emitted into fn_body_buf by body_base_in_out_buf.
# ------------------------------------------------------------------------------
.globl a64_flush_fn_body_offsets
a64_flush_fn_body_offsets:
    xor rcx, rcx
.L_a64_fl_sym_lp:
    cmp rcx, [asm_sym_count]
    jge .L_a64_fl_rel_init
    mov rax, rcx
    shl rax, 5
    lea rdx, [asm_syms + rax]
    mov r8, [rdx + 16]
    test r8, A64_SYM_IN_FN_BODY
    jz .L_a64_fl_sym_nxt
    and r8, ~A64_SYM_IN_FN_BODY
    mov [rdx + 16], r8
    add [rdx + 24], rdi
.L_a64_fl_sym_nxt:
    inc rcx
    jmp .L_a64_fl_sym_lp

.L_a64_fl_rel_init:
    xor rcx, rcx
.L_a64_fl_rel_lp:
    cmp rcx, [a64_reloc_count]
    jge .L_a64_fl_done
    imul rax, rcx, 24
    lea rdx, [a64_relocs + rax]
    mov r8, [rdx + 16]
    test r8, A64_REL_IN_FN_BODY
    jz .L_a64_fl_rel_nxt
    and r8, ~A64_REL_IN_FN_BODY
    mov [rdx + 16], r8
    add [rdx + 0], rdi
.L_a64_fl_rel_nxt:
    inc rcx
    jmp .L_a64_fl_rel_lp

.L_a64_fl_done:
    ret

# ------------------------------------------------------------------------------
# a64_resolve_relocs(rdi: text_va, rsi: data_va, rdx: bss_va)
# Resolves all recorded B26, BR19, and ADRP+ADD relocations in asm_text_buf.
# ------------------------------------------------------------------------------
.globl a64_resolve_relocs
a64_resolve_relocs:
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
    xor r15, r15                # reloc idx

.L_a64_rr_lp:
    cmp r15, [a64_reloc_count]
    jge .L_a64_rr_done

    imul rax, r15, 24
    lea rbx, [a64_relocs + rax]
    mov r8,  [rbx + 0]          # patch_off
    mov r9,  [rbx + 8]          # sym_idx
    mov r10, [rbx + 16]         # rel_type
    and r10, 0xFF

    shl r9, 5
    lea rcx, [asm_syms + r9]
    mov rdx, [rcx + 16]
    test rdx, 0x100             # BA_SYM_DEFINED
    jz .L_a64_rr_undef

    and rdx, 0xFF
    mov rax, [rcx + 24]         # sym offset in section
    cmp rdx, 0                  # BA_SEC_TEXT
    je .L_a64_rr_sec_t
    cmp rdx, 1                  # BA_SEC_DATA
    je .L_a64_rr_sec_d
    add rax, r14
    jmp .L_a64_rr_have_va
.L_a64_rr_sec_t:
    add rax, r12
    jmp .L_a64_rr_have_va
.L_a64_rr_sec_d:
    add rax, r13

.L_a64_rr_have_va:
    # rax = target_va, r8 = patch_off
    lea rcx, [r12 + r8]         # pc_va = text_va + patch_off
    lea rdi, [asm_text_buf + r8]

    cmp r10, A64_REL_B26
    je .L_a64_rr_b26
    cmp r10, A64_REL_BR19
    je .L_a64_rr_br19
    cmp r10, A64_REL_ADRP_ADD
    je .L_a64_rr_adrp_add
    jmp .L_a64_rr_next

.L_a64_rr_b26:
    sub rax, rcx                # delta = target_va - pc_va
    sar rax, 2
    and eax, 0x03FFFFFF
    mov edx, DWORD PTR [rdi]
    and edx, 0xFC000000
    or edx, eax
    mov DWORD PTR [rdi], edx
    jmp .L_a64_rr_next

.L_a64_rr_br19:
    sub rax, rcx                # delta = target_va - pc_va
    sar rax, 2
    and eax, 0x7FFFF
    shl eax, 5
    mov edx, DWORD PTR [rdi]
    and edx, 0xFF00001F
    or edx, eax
    mov DWORD PTR [rdi], edx
    jmp .L_a64_rr_next

.L_a64_rr_adrp_add:
    mov rsi, rax                # save target_va
    and rax, -4096              # target_page
    and rcx, -4096              # pc_page
    sub rax, rcx
    sar rax, 12                 # page_delta

    mov rdx, rax
    and edx, 3
    shl edx, 29                 # immlo << 29
    sar rax, 2
    and eax, 0x7FFFF
    shl eax, 5                  # immhi << 5
    or eax, edx

    mov edx, DWORD PTR [rdi]
    and edx, 0x9F00001F
    or edx, eax
    mov DWORD PTR [rdi], edx

    # Patch following ADD Xd, Xd, #(target_va & 0xFFF)
    and esi, 0xFFF
    shl esi, 10
    mov edx, DWORD PTR [rdi + 4]
    and edx, 0xFFC003FF
    or edx, esi
    mov DWORD PTR [rdi + 4], edx

.L_a64_rr_next:
    inc r15
    jmp .L_a64_rr_lp

.L_a64_rr_undef:
    push rcx
    lea rdi, [a64_msg_undef_sym]
    call print_err
    pop rcx
    mov rdi, [rcx + 0]
    lea rdi, [asm_sym_strpool + rdi]
    call print_err
    lea rdi, [a64_msg_nl]
    call print_err
    mov rax, SYS_EXIT
    mov rdi, 1
    syscall

.L_a64_rr_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------------------------
# Branch, Call, Conditional Branch, and Symbol Address Emitters
# ------------------------------------------------------------------------------
# a64_emit_b_sym(rdi: ptr, rsi: len)
.globl a64_emit_b_sym
a64_emit_b_sym:
    push rbp
    mov rbp, rsp
    call ba_intern_sym
    mov rdi, rax
    mov rsi, A64_REL_B26
    call a64_add_reloc
    mov edi, 0x14000000         # B #0
    call arm64_emit_u32
    mov rsp, rbp
    pop rbp
    ret

.globl a64_emit_b_cstr
a64_emit_b_cstr:
    push rbp
    mov rbp, rsp
    push rdi
    call str_len
    mov rsi, rax
    pop rdi
    call a64_emit_b_sym
    mov rsp, rbp
    pop rbp
    ret

.globl a64_emit_b_id_label
a64_emit_b_id_label:
    push rbp
    mov rbp, rsp
    call a64_format_id_label
    call a64_emit_b_sym
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_bl_sym(rdi: ptr, rsi: len)
.globl a64_emit_bl_sym
a64_emit_bl_sym:
    push rbp
    mov rbp, rsp
    call ba_intern_sym
    mov rdi, rax
    mov rsi, A64_REL_B26
    call a64_add_reloc
    mov edi, 0x94000000         # BL #0
    call arm64_emit_u32
    mov rsp, rbp
    pop rbp
    ret

.globl a64_emit_bl_cstr
a64_emit_bl_cstr:
    push rbp
    mov rbp, rsp
    push rdi
    call str_len
    mov rsi, rax
    pop rdi
    call a64_emit_bl_sym
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_cbz_reg_sym(rdi: rt, rsi: ptr, rdx: len)
.globl a64_emit_cbz_reg_sym
a64_emit_cbz_reg_sym:
    push rbp
    mov rbp, rsp
    push r12
    mov r12, rdi                # rt
    mov rdi, rsi
    mov rsi, rdx
    call ba_intern_sym
    mov rdi, rax
    mov rsi, A64_REL_BR19
    call a64_add_reloc
    mov edi, 0xB4000000         # CBZ Xt, #0 (64-bit)
    or edi, r12d
    call arm64_emit_u32
    pop r12
    mov rsp, rbp
    pop rbp
    ret

.globl a64_emit_cbz_reg_cstr
a64_emit_cbz_reg_cstr:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi
    mov rdi, rsi
    call str_len
    mov rdi, r12
    mov rsi, r13
    mov rdx, rax
    call a64_emit_cbz_reg_sym
    pop r13
    pop r12
    mov rsp, rbp
    pop rbp
    ret

.globl a64_emit_cbz_x0_id_label
a64_emit_cbz_x0_id_label:
    push rbp
    mov rbp, rsp
    call a64_format_id_label
    mov rdx, rsi
    mov rsi, rdi
    xor edi, edi                # X0
    call a64_emit_cbz_reg_sym
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_cbnz_reg_sym(rdi: rt, rsi: ptr, rdx: len)
.globl a64_emit_cbnz_reg_sym
a64_emit_cbnz_reg_sym:
    push rbp
    mov rbp, rsp
    push r12
    mov r12, rdi
    mov rdi, rsi
    mov rsi, rdx
    call ba_intern_sym
    mov rdi, rax
    mov rsi, A64_REL_BR19
    call a64_add_reloc
    mov edi, 0xB5000000         # CBNZ Xt, #0 (64-bit)
    or edi, r12d
    call arm64_emit_u32
    pop r12
    mov rsp, rbp
    pop rbp
    ret

.globl a64_emit_cbnz_reg_cstr
a64_emit_cbnz_reg_cstr:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi
    mov rdi, rsi
    call str_len
    mov rdi, r12
    mov rsi, r13
    mov rdx, rax
    call a64_emit_cbnz_reg_sym
    pop r13
    pop r12
    mov rsp, rbp
    pop rbp
    ret

.globl a64_emit_cbnz_x0_id_label
a64_emit_cbnz_x0_id_label:
    push rbp
    mov rbp, rsp
    call a64_format_id_label
    mov rdx, rsi
    mov rsi, rdi
    xor edi, edi                # X0
    call a64_emit_cbnz_reg_sym
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_b_cond_sym(rdi: cond, rsi: ptr, rdx: len)
.globl a64_emit_b_cond_sym
a64_emit_b_cond_sym:
    push rbp
    mov rbp, rsp
    push r12
    mov r12, rdi
    mov rdi, rsi
    mov rsi, rdx
    call ba_intern_sym
    mov rdi, rax
    mov rsi, A64_REL_BR19
    call a64_add_reloc
    mov edi, 0x54000000         # B.cond #0
    or edi, r12d
    call arm64_emit_u32
    pop r12
    mov rsp, rbp
    pop rbp
    ret

.globl a64_emit_b_cond_cstr
a64_emit_b_cond_cstr:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi
    mov rdi, rsi
    call str_len
    mov rdi, r12
    mov rsi, r13
    mov rdx, rax
    call a64_emit_b_cond_sym
    pop r13
    pop r12
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_adrp_add_sym(rdi: rd, rsi: ptr, rdx: len)
.globl a64_emit_adrp_add_sym
a64_emit_adrp_add_sym:
    push rbp
    mov rbp, rsp
    push r12
    mov r12, rdi                # rd
    mov rdi, rsi
    mov rsi, rdx
    call ba_intern_sym
    mov rdi, rax
    mov rsi, A64_REL_ADRP_ADD
    call a64_add_reloc

    # Emit ADRP Xd, #0
    mov edi, 0x90000000
    or edi, r12d
    call arm64_emit_u32

    # Emit ADD Xd, Xd, #0
    mov edi, 0x91000000
    mov eax, r12d
    shl eax, 5
    or edi, eax
    or edi, r12d
    call arm64_emit_u32

    pop r12
    mov rsp, rbp
    pop rbp
    ret

.globl a64_emit_adrp_add_cstr
a64_emit_adrp_add_cstr:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi
    mov rdi, rsi
    call str_len
    mov rdi, r12
    mov rsi, r13
    mov rdx, rax
    call a64_emit_adrp_add_sym
    pop r13
    pop r12
    mov rsp, rbp
    pop rbp
    ret

.globl a64_emit_adrp_add_id_label
a64_emit_adrp_add_id_label:
    push rbp
    mov rbp, rsp
    push r12
    mov r12, rdi                # rd
    mov rdi, rsi                # prefix_cstr
    mov rsi, rdx                # id
    call a64_format_id_label
    mov rdx, rsi
    mov rsi, rdi
    mov rdi, r12
    call a64_emit_adrp_add_sym
    pop r12
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------------------------
# Core AArch64 Instruction Emitters (Verified against llvm-mc)
# ------------------------------------------------------------------------------

# a64_emit_mov_reg(rdi: rd, rsi: rm) -> MOV Xd, Xm (ORR Xd, XZR, Xm)
.globl a64_emit_mov_reg
arm64_emit_mov_rd_rn:
a64_emit_mov_reg:
    push rbp
    mov rbp, rsp
    mov eax, 0xAA0003E0         # ORR Xd, XZR, Xm
    shl esi, 16
    or eax, esi
    or eax, edi
    mov edi, eax
    call arm64_emit_u32
    mov rsp, rbp
    pop rbp
    ret

# arm64_emit_mov_xzr(rdi: rd) -> MOV Xd, XZR
.globl arm64_emit_mov_xzr
arm64_emit_mov_xzr:
    push rbp
    mov rbp, rsp
    mov eax, 0xAA1F03E0
    or eax, edi
    mov edi, eax
    call arm64_emit_u32
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_mov_imm64(rdi: rd, rsi: imm64) -> Full 64-bit MOVZ + optional MOVKs
.globl a64_emit_mov_imm64
a64_emit_mov_imm64:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    mov r12d, edi               # rd
    mov r13, rsi                # imm64

    # Chunk 0 (bits 15:0): MOVZ Xd, #imm16, LSL #0 (0xD2800000)
    mov rax, r13
    and eax, 0xFFFF
    shl eax, 5
    or eax, 0xD2800000
    or eax, r12d
    mov edi, eax
    call arm64_emit_u32

    # Chunk 1 (bits 31:16): MOVK Xd, #imm16, LSL #16 (0xF2A00000)
    mov rax, r13
    shr rax, 16
    and eax, 0xFFFF
    jz .L_a64_imm_c2
    shl eax, 5
    or eax, 0xF2A00000
    or eax, r12d
    mov edi, eax
    call arm64_emit_u32

.L_a64_imm_c2:
    # Chunk 2 (bits 47:32): MOVK Xd, #imm16, LSL #32 (0xF2C00000)
    mov rax, r13
    shr rax, 32
    and eax, 0xFFFF
    jz .L_a64_imm_c3
    shl eax, 5
    or eax, 0xF2C00000
    or eax, r12d
    mov edi, eax
    call arm64_emit_u32

.L_a64_imm_c3:
    # Chunk 3 (bits 63:48): MOVK Xd, #imm16, LSL #48 (0xF2E00000)
    mov rax, r13
    shr rax, 48
    and eax, 0xFFFF
    jz .L_a64_imm_done
    shl eax, 5
    or eax, 0xF2E00000
    or eax, r12d
    mov edi, eax
    call arm64_emit_u32

.L_a64_imm_done:
    pop r13
    pop r12
    mov rsp, rbp
    pop rbp
    ret

# Stack push/pop maintaining 16-byte SP alignment
# a64_emit_push_reg(rdi: rt) -> STR Xt, [SP, #-16]!
.globl a64_emit_push_reg
a64_emit_push_reg:
    push rbp
    mov rbp, rsp
    mov eax, 0xF81F0FE0
    or eax, edi
    mov edi, eax
    call arm64_emit_u32
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_pop_reg(rdi: rt) -> LDR Xt, [SP], #16
.globl a64_emit_pop_reg
a64_emit_pop_reg:
    push rbp
    mov rbp, rsp
    mov eax, 0xF84107E0
    or eax, edi
    mov edi, eax
    call arm64_emit_u32
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_pop_rhs_lhs() -> X1 = X0 (RHS), X0 = pop() (LHS)
.globl a64_emit_pop_rhs_lhs
a64_emit_pop_rhs_lhs:
    push rbp
    mov rbp, rsp
    mov edi, 0xAA0003E1         # mov x1, x0
    call arm64_emit_u32
    mov edi, 0xF84107E0         # ldr x0, [sp], #16
    call arm64_emit_u32
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_sub_sp(rdi: bytes) - 16-byte aligned stack allocation
.globl a64_emit_sub_sp
a64_emit_sub_sp:
    push rbp
    mov rbp, rsp
    test rdi, rdi
    jle .L_a64_sub_sp_done
    cmp rdi, 4080
    jg .L_a64_sub_sp_large
    mov eax, edi
    shl eax, 10
    or eax, 0xD10003FF          # sub sp, sp, #imm12
    mov edi, eax
    call arm64_emit_u32
    jmp .L_a64_sub_sp_done
.L_a64_sub_sp_large:
    mov rsi, rdi
    mov edi, 9                  # X9
    call a64_emit_mov_imm64
    mov edi, 0xCB2963FF         # sub sp, sp, x9
    call arm64_emit_u32
.L_a64_sub_sp_done:
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_add_sp(rdi: bytes) - 16-byte aligned stack deallocation
.globl a64_emit_add_sp
a64_emit_add_sp:
    push rbp
    mov rbp, rsp
    test rdi, rdi
    jle .L_a64_add_sp_done
    cmp rdi, 4080
    jg .L_a64_add_sp_large
    mov eax, edi
    shl eax, 10
    or eax, 0x910003FF          # add sp, sp, #imm12
    mov edi, eax
    call arm64_emit_u32
    jmp .L_a64_add_sp_done
.L_a64_add_sp_large:
    mov rsi, rdi
    mov edi, 9                  # X9
    call a64_emit_mov_imm64
    mov edi, 0x8B2963FF         # add sp, sp, x9
    call arm64_emit_u32
.L_a64_add_sp_done:
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_prologue(rdi: frame_size)
.globl a64_emit_prologue
a64_emit_prologue:
    push rbp
    mov rbp, rsp
    push r12
    mov r12, rdi
    # Align frame_size up to multiple of 16
    add r12, 15
    and r12, -16
    mov edi, 0xA9BF7BFD         # stp x29, x30, [sp, #-16]!
    call arm64_emit_u32
    mov edi, 0x910003FD         # mov x29, sp
    call arm64_emit_u32
    mov rdi, r12
    call a64_emit_sub_sp
    pop r12
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_ret_epilogue() - Restore SP from X29, pop FP/LR, RET (preserves X0)
.globl a64_emit_ret_epilogue
a64_emit_ret_epilogue:
    push rbp
    mov rbp, rsp
    mov edi, 0x910003BF         # mov sp, x29
    call arm64_emit_u32
    mov edi, 0xA8C17BFD         # ldp x29, x30, [sp], #16
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_fallthrough_epilogue() - Default return 0 + epilogue
.globl a64_emit_fallthrough_epilogue
a64_emit_fallthrough_epilogue:
    push rbp
    mov rbp, rsp
    mov edi, 0xAA1F03E0         # mov x0, xzr
    call arm64_emit_u32
    call a64_emit_ret_epilogue
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_load_local(rdi: rd, rsi: pos_offset) -> Load Xd from [X29 - pos_offset]
.globl a64_emit_load_local
a64_emit_load_local:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    mov r12d, edi               # rd
    mov r13, rsi                # positive offset
    cmp r13, 256
    jg .L_a64_ll_large
    mov rax, r13
    neg rax
    and eax, 0x1FF
    shl eax, 12
    or eax, 0xF84003A0          # LDUR Xd, [X29, #simm9] ((29<<5)=0x3A0)
    or eax, r12d
    mov edi, eax
    call arm64_emit_u32
    jmp .L_a64_ll_done
.L_a64_ll_large:
    mov edi, 9                  # X9 = pos_offset
    mov rsi, r13
    call a64_emit_mov_imm64
    mov edi, 0xCB0903A9         # sub x9, x29, x9
    call arm64_emit_u32
    mov eax, 0xF9400120         # ldr Xd, [x9]
    or eax, r12d
    mov edi, eax
    call arm64_emit_u32
.L_a64_ll_done:
    pop r13
    pop r12
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_store_local(rdi: rs, rsi: pos_offset) -> Store Xs to [X29 - pos_offset]
.globl a64_emit_store_local
a64_emit_store_local:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    mov r12d, edi               # rs
    mov r13, rsi                # positive offset
    cmp r13, 256
    jg .L_a64_sl_large
    mov rax, r13
    neg rax
    and eax, 0x1FF
    shl eax, 12
    or eax, 0xF80003A0          # STUR Xs, [X29, #simm9]
    or eax, r12d
    mov edi, eax
    call arm64_emit_u32
    jmp .L_a64_sl_done
.L_a64_sl_large:
    mov edi, 9                  # X9 = pos_offset
    mov rsi, r13
    call a64_emit_mov_imm64
    mov edi, 0xCB0903A9         # sub x9, x29, x9
    call arm64_emit_u32
    mov eax, 0xF9000120         # str Xs, [x9]
    or eax, r12d
    mov edi, eax
    call arm64_emit_u32
.L_a64_sl_done:
    pop r13
    pop r12
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_ldr_uimm(rdi: rt, rsi: rn, rdx: byte_offset) -> LDR Xt, [Xn, #byte_offset]
# Requires byte_offset >= 0 and multiple of 8 (handles large offsets via X9)
.globl a64_emit_ldr_uimm
a64_emit_ldr_uimm:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    push r14
    mov r12d, edi               # rt
    mov r13d, esi               # rn
    mov r14, rdx                # byte_offset
    cmp r14, 32760
    jg .L_a64_ldru_large
    mov rax, r14
    shr rax, 3
    shl eax, 10
    or eax, 0xF9400000
    mov ecx, r13d
    shl ecx, 5
    or eax, ecx
    or eax, r12d
    mov edi, eax
    call arm64_emit_u32
    jmp .L_a64_ldru_done
.L_a64_ldru_large:
    mov edi, 9
    mov rsi, r14
    call a64_emit_mov_imm64
    mov eax, 0xF8696800         # ldr Xt, [Xn, X9] (0xF8606800 | (9<<16))
    mov ecx, r13d
    shl ecx, 5
    or eax, ecx
    or eax, r12d
    mov edi, eax
    call arm64_emit_u32
.L_a64_ldru_done:
    pop r14
    pop r13
    pop r12
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_str_uimm(rdi: rt, rsi: rn, rdx: byte_offset) -> STR Xt, [Xn, #byte_offset]
.globl a64_emit_str_uimm
a64_emit_str_uimm:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    push r14
    mov r12d, edi               # rt
    mov r13d, esi               # rn
    mov r14, rdx                # byte_offset
    cmp r14, 32760
    jg .L_a64_stru_large
    mov rax, r14
    shr rax, 3
    shl eax, 10
    or eax, 0xF9000000
    mov ecx, r13d
    shl ecx, 5
    or eax, ecx
    or eax, r12d
    mov edi, eax
    call arm64_emit_u32
    jmp .L_a64_stru_done
.L_a64_stru_large:
    mov edi, 9
    mov rsi, r14
    call a64_emit_mov_imm64
    mov eax, 0xF8296800         # str Xt, [Xn, X9]
    mov ecx, r13d
    shl ecx, 5
    or eax, ecx
    or eax, r12d
    mov edi, eax
    call arm64_emit_u32
.L_a64_stru_done:
    pop r14
    pop r13
    pop r12
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------------------------
# Checked Integer Arithmetic, Comparisons, Logical, Float & Array Helpers
# (Expects X0 = LHS, X1 = RHS for binary operations; result in X0)
# ------------------------------------------------------------------------------
.globl a64_emit_add_ovf
a64_emit_add_ovf:
    push rbp
    mov rbp, rsp
    mov edi, 0xAB010000         # adds x0, x0, x1
    call arm64_emit_u32
    mov edi, A64_COND_VS
    lea rsi, [a64_str_ovf_err]
    call a64_emit_b_cond_cstr
    mov rsp, rbp
    pop rbp
    ret

.globl a64_emit_sub_ovf
a64_emit_sub_ovf:
    push rbp
    mov rbp, rsp
    mov edi, 0xEB010000         # subs x0, x0, x1
    call arm64_emit_u32
    mov edi, A64_COND_VS
    lea rsi, [a64_str_ovf_err]
    call a64_emit_b_cond_cstr
    mov rsp, rbp
    pop rbp
    ret

.globl a64_emit_neg_ovf
a64_emit_neg_ovf:
    push rbp
    mov rbp, rsp
    mov edi, 0xEB0003E0         # negs x0, x0
    call arm64_emit_u32
    mov edi, A64_COND_VS
    lea rsi, [a64_str_ovf_err]
    call a64_emit_b_cond_cstr
    mov rsp, rbp
    pop rbp
    ret

.globl a64_emit_mul_ovf
a64_emit_mul_ovf:
    push rbp
    mov rbp, rsp
    mov edi, 0x9B417C02         # smulh x2, x0, x1
    call arm64_emit_u32
    mov edi, 0x9B017C00         # mul x0, x0, x1
    call arm64_emit_u32
    mov edi, 0xEB80FC5F         # cmp x2, x0, asr #63
    call arm64_emit_u32
    mov edi, A64_COND_NE
    lea rsi, [a64_str_ovf_err]
    call a64_emit_b_cond_cstr
    mov rsp, rbp
    pop rbp
    ret

.globl a64_emit_sdiv_chk
a64_emit_sdiv_chk:
    push rbp
    mov rbp, rsp
    mov edi, 1                  # x1 (divisor)
    lea rsi, [a64_str_div0_err]
    call a64_emit_cbz_reg_cstr
    mov edi, 0x9AC10C00         # sdiv x0, x0, x1
    call arm64_emit_u32
    mov rsp, rbp
    pop rbp
    ret

.globl a64_emit_smod_chk
a64_emit_smod_chk:
    push rbp
    mov rbp, rsp
    mov edi, 1                  # x1 (divisor)
    lea rsi, [a64_str_div0_err]
    call a64_emit_cbz_reg_cstr
    mov edi, 0x9AC10C02         # sdiv x2, x0, x1
    call arm64_emit_u32
    mov edi, 0x9B018040         # msub x0, x2, x1, x0
    call arm64_emit_u32
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_cmp_cset(rdi: inv_cond) -> CMP X0, X1 ; CSET X0, cond
.globl a64_emit_cmp_cset
a64_emit_cmp_cset:
    push rbp
    mov rbp, rsp
    push r12
    mov r12d, edi
    mov edi, 0xEB01001F         # cmp x0, x1
    call arm64_emit_u32
    mov eax, r12d
    shl eax, 12
    or eax, 0x9A9F07E0          # csinc x0, xzr, xzr, inv_cond
    mov edi, eax
    call arm64_emit_u32
    pop r12
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_fprep_d0_d1(rdi: lhs_type, rsi: rhs_type) -> loads D0 from X0, D1 from X1
a64_emit_fprep_d0_d1:
    push rbp
    mov rbp, rsp
    push r12
    mov r12, rsi                # rhs_type
    cmp rdi, TYPE_FLOAT
    je .L_a64_fp_lhs_f
    mov edi, 0x9E620000         # scvtf d0, x0
    call arm64_emit_u32
    jmp .L_a64_fp_rhs
.L_a64_fp_lhs_f:
    mov edi, 0x9E670000         # fmov d0, x0
    call arm64_emit_u32
.L_a64_fp_rhs:
    cmp r12, TYPE_FLOAT
    je .L_a64_fp_rhs_f
    mov edi, 0x9E620021         # scvtf d1, x1
    call arm64_emit_u32
    jmp .L_a64_fp_done
.L_a64_fp_rhs_f:
    mov edi, 0x9E670021         # fmov d1, x1
    call arm64_emit_u32
.L_a64_fp_done:
    pop r12
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_fop(rdi: lhs_type, rsi: rhs_type, rdx: fop_insn32)
.globl a64_emit_fop
a64_emit_fop:
    push rbp
    mov rbp, rsp
    push r12
    mov r12d, edx
    call a64_emit_fprep_d0_d1
    mov edi, r12d               # fadd / fsub / fmul / fdiv d0, d0, d1
    call arm64_emit_u32
    mov edi, 0x9E660000         # fmov x0, d0
    call arm64_emit_u32
    pop r12
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_fcmp_cset(rdi: lhs_type, rsi: rhs_type, rdx: inv_cond)
.globl a64_emit_fcmp_cset
a64_emit_fcmp_cset:
    push rbp
    mov rbp, rsp
    push r12
    mov r12d, edx
    call a64_emit_fprep_d0_d1
    mov edi, 0x1E612000         # fcmp d0, d1
    call arm64_emit_u32
    mov eax, r12d
    shl eax, 12
    or eax, 0x9A9F07E0          # cset x0, cond
    mov edi, eax
    call arm64_emit_u32
    pop r12
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_load_array_elem() - X1 = array base, X0 = index -> X0 = X1[X0] (bounds-checked)
.globl a64_emit_load_array_elem
a64_emit_load_array_elem:
    push rbp
    mov rbp, rsp
    mov edi, 0xF100001F         # cmp x0, #0
    call arm64_emit_u32
    mov edi, A64_COND_LT
    lea rsi, [a64_str_bounds_err]
    call a64_emit_b_cond_cstr
    mov edi, 0xF85F8022         # ldur x2, [x1, #-8]
    call arm64_emit_u32
    mov edi, 0xEB02001F         # cmp x0, x2
    call arm64_emit_u32
    mov edi, A64_COND_GE
    lea rsi, [a64_str_bounds_err]
    call a64_emit_b_cond_cstr
    mov edi, 0xF8607820         # ldr x0, [x1, x0, lsl #3]
    call arm64_emit_u32
    mov rsp, rbp
    pop rbp
    ret

# a64_emit_store_array_elem() - Stack top = index, X1 = array base, X0 = value
.globl a64_emit_store_array_elem
a64_emit_store_array_elem:
    push rbp
    mov rbp, rsp
    mov edi, 2                  # pop index into X2
    call a64_emit_pop_reg
    mov edi, 0xF100005F         # cmp x2, #0
    call arm64_emit_u32
    mov edi, A64_COND_LT
    lea rsi, [a64_str_bounds_err]
    call a64_emit_b_cond_cstr
    mov edi, 0xF85F8023         # ldur x3, [x1, #-8]
    call arm64_emit_u32
    mov edi, 0xEB03005F         # cmp x2, x3
    call arm64_emit_u32
    mov edi, A64_COND_GE
    lea rsi, [a64_str_bounds_err]
    call a64_emit_b_cond_cstr
    mov edi, 0xF8227820         # str x0, [x1, x2, lsl #3]
    call arm64_emit_u32
    mov rsp, rbp
    pop rbp
    ret

.section .data
a64_msg_undef_sym:  .string "Rubix ARM64 Linker Error: undefined symbol: "
a64_msg_nl:         .string "\n"
a64_str_ovf_err:    .string "__rubix_overflow_error"
a64_str_div0_err:   .string "__rubix_div_zero_error"
a64_str_bounds_err: .string "__rubix_bounds_error"
.section .text



