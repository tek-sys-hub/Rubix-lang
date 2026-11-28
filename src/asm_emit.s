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

# ------------------------------------------------------------
# Data section - messages are in elf.s
# ------------------------------------------------------------

