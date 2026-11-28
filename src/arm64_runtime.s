# ==============================================================================
# Rubix Self-Contained ARM64 (AArch64) Linux Runtime Emitter
# Emits pure AArch64 machine code directly into [emit_buf_ptr] with zero libc
# and zero external assembler/linker dependencies.
# Linux AArch64 Syscall ABI: syscall number in X8, args in X0..X5, SVC #0.
# ==============================================================================
.intel_syntax noprefix

.section .text

.globl emit_arm64_runtime
emit_arm64_runtime:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13

    # 1. Assemble runtime .rodata error messages & .bss globals into asm_data_buf / asm_bss_len
    lea rdi, [a64_rt_data_bss_asm]
    lea rsi, [a64_rt_data_bss_asm_end]
    sub rsi, rdi
    call ba_assemble_append

    # --------------------------------------------------------------------------
    # Syscall Wrappers
    # --------------------------------------------------------------------------
    # __rubix_sys_exit(x0: status) -> SYS_exit (93)
    lea rdi, [a64_sym_sys_exit]
    call a64_define_cstr
    mov edi, 8
    mov rsi, 93
    call a64_emit_mov_imm64
    mov edi, 0xD4000001         # svc #0
    call arm64_emit_u32

    # __rubix_sys_write / file_write (x0: fd, x1: buf, x2: len) -> SYS_write (64)
    lea rdi, [a64_sym_sys_write]
    call a64_define_cstr
    lea rdi, [a64_sym_file_write]
    call a64_define_cstr
    mov edi, 8
    mov rsi, 64
    call a64_emit_mov_imm64
    mov edi, 0xD4000001         # svc #0
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    # __rubix_sys_read / file_read (x0: fd, x1: buf, x2: len) -> SYS_read (63)
    lea rdi, [a64_sym_sys_read]
    call a64_define_cstr
    lea rdi, [a64_sym_file_read]
    call a64_define_cstr
    mov edi, 8
    mov rsi, 63
    call a64_emit_mov_imm64
    mov edi, 0xD4000001         # svc #0
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    # __rubix_sys_open / file_open (x0: path, x1: flags, x2: mode) -> openat(-100, path, flags, mode) (56)
    lea rdi, [a64_sym_sys_open]
    call a64_define_cstr
    lea rdi, [a64_sym_file_open]
    call a64_define_cstr
    mov edi, 0xAA0203E3         # mov x3, x2
    call arm64_emit_u32
    mov edi, 0xAA0103E2         # mov x2, x1
    call arm64_emit_u32
    mov edi, 0xAA0003E1         # mov x1, x0
    call arm64_emit_u32
    mov edi, 0x92800C60         # mov x0, #-100 (AT_FDCWD)
    call arm64_emit_u32
    mov edi, 8
    mov rsi, 56
    call a64_emit_mov_imm64
    mov edi, 0xD4000001         # svc #0
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    # __rubix_sys_close / file_close (x0: fd) -> SYS_close (57)
    lea rdi, [a64_sym_sys_close]
    call a64_define_cstr
    lea rdi, [a64_sym_file_close]
    call a64_define_cstr
    mov edi, 8
    mov rsi, 57
    call a64_emit_mov_imm64
    mov edi, 0xD4000001         # svc #0
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    # __rubix_sys_mmap(x0: size) -> mmap(0, size, 3, 0x22, -1, 0) (222)
    lea rdi, [a64_sym_sys_mmap]
    call a64_define_cstr
    mov edi, 0xAA0003E1         # mov x1, x0
    call arm64_emit_u32
    mov edi, 0xAA1F03E0         # mov x0, xzr
    call arm64_emit_u32
    mov edi, 0xD2800062         # mov x2, #3 (PROT_READ|PROT_WRITE)
    call arm64_emit_u32
    mov edi, 0xD2800443         # mov x3, #0x22 (MAP_PRIVATE|MAP_ANONYMOUS)
    call arm64_emit_u32
    mov edi, 0x92800004         # mov x4, #-1
    call arm64_emit_u32
    mov edi, 0xAA1F03E5         # mov x5, xzr
    call arm64_emit_u32
    mov edi, 8
    mov rsi, 222
    call a64_emit_mov_imm64
    mov edi, 0xD4000001         # svc #0
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    # __rubix_sys_munmap(x0: ptr, x1: len) -> SYS_munmap (215)
    lea rdi, [a64_sym_sys_munmap]
    call a64_define_cstr
    mov edi, 8
    mov rsi, 215
    call a64_emit_mov_imm64
    mov edi, 0xD4000001         # svc #0
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    # --------------------------------------------------------------------------
    # Output Routines
    # --------------------------------------------------------------------------
    # __rubix_print_str(x0: ptr, x1: len)
    lea rdi, [a64_sym_print_str]
    call a64_define_cstr
    mov edi, 0xAA0103E2         # mov x2, x1
    call arm64_emit_u32
    mov edi, 0xAA0003E1         # mov x1, x0
    call arm64_emit_u32
    mov edi, 0xD2800020         # mov x0, #1
    call arm64_emit_u32
    lea rdi, [a64_sym_sys_write]
    call a64_emit_b_cstr

    # __rubix_print_char(x0: char)
    lea rdi, [a64_sym_print_char]
    call a64_define_cstr
    mov edi, 16
    call a64_emit_prologue
    mov edi, 0x390003E0         # strb w0, [sp]
    call arm64_emit_u32
    mov edi, 0xD2800020         # mov x0, #1
    call arm64_emit_u32
    mov edi, 0x910003E1         # mov x1, sp
    call arm64_emit_u32
    mov edi, 0xD2800022         # mov x2, #1
    call arm64_emit_u32
    lea rdi, [a64_sym_sys_write]
    call a64_emit_bl_cstr
    call a64_emit_ret_epilogue

    # __rubix_print_int(x0: signed int64)
    lea rdi, [a64_sym_print_int]
    call a64_define_cstr
    mov edi, 48
    call a64_emit_prologue
    mov edi, 0xD2800003         # mov x3, #0 (is_neg)
    call arm64_emit_u32
    mov edi, 0xF100001F         # cmp x0, #0
    call arm64_emit_u32
    mov edi, A64_COND_GE
    lea rsi, [a64_lbl_pi_pos]
    call a64_emit_b_cond_cstr
    mov edi, 0xCB0003E0         # neg x0, x0
    call arm64_emit_u32
    mov edi, 0xD2800023         # mov x3, #1
    call arm64_emit_u32

    lea rdi, [a64_lbl_pi_pos]
    call a64_define_cstr
    mov edi, 0x9100BFE1         # add x1, sp, #47
    call arm64_emit_u32
    mov edi, 0xD2800144         # mov x4, #10
    call arm64_emit_u32
    mov edi, 0x39000024         # strb w4, [x1] ('\n')
    call arm64_emit_u32
    mov edi, 0xD2800022         # mov x2, #1 (len)
    call arm64_emit_u32

    lea rdi, [a64_lbl_pi_lp]
    call a64_define_cstr
    mov edi, 0xD1000421         # sub x1, x1, #1
    call arm64_emit_u32
    mov edi, 0x91000442         # add x2, x2, #1
    call arm64_emit_u32
    mov edi, 0x9AC40805         # udiv x5, x0, x4
    call arm64_emit_u32
    mov edi, 0x9B0480A6         # msub x6, x5, x4, x0
    call arm64_emit_u32
    mov edi, 0x9100C0C6         # add x6, x6, #48 ('0')
    call arm64_emit_u32
    mov edi, 0x39000026         # strb w6, [x1]
    call arm64_emit_u32
    mov edi, 0xAA0503E0         # mov x0, x5
    call arm64_emit_u32
    xor edi, edi                # x0
    lea rsi, [a64_lbl_pi_lp]
    call a64_emit_cbnz_reg_cstr

    mov edi, 3                  # x3
    lea rsi, [a64_lbl_pi_wr]
    call a64_emit_cbz_reg_cstr
    mov edi, 0xD1000421         # sub x1, x1, #1
    call arm64_emit_u32
    mov edi, 0x91000442         # add x2, x2, #1
    call arm64_emit_u32
    mov edi, 0xD28005A6         # mov x6, #45 ('-')
    call arm64_emit_u32
    mov edi, 0x39000026         # strb w6, [x1]
    call arm64_emit_u32

    lea rdi, [a64_lbl_pi_wr]
    call a64_define_cstr
    mov edi, 0xD2800020         # mov x0, #1 (stdout)
    call arm64_emit_u32
    lea rdi, [a64_sym_sys_write]
    call a64_emit_bl_cstr
    call a64_emit_ret_epilogue

    # __rubix_print_float(x0: f64 bits)
    lea rdi, [a64_sym_print_float]
    call a64_define_cstr
    mov edi, 80
    call a64_emit_prologue
    mov edi, 0x9E670000         # fmov d0, x0
    call arm64_emit_u32
    mov edi, 0x910003E9         # mov x9, sp (write cursor)
    call arm64_emit_u32
    mov edi, 0x9E6703E1         # fmov d1, xzr
    call arm64_emit_u32
    mov edi, 0x1E612000         # fcmp d0, d1
    call arm64_emit_u32
    mov edi, A64_COND_PL
    lea rsi, [a64_lbl_pf_pos]
    call a64_emit_b_cond_cstr
    mov edi, 0xD28005A4         # mov x4, #45 ('-')
    call arm64_emit_u32
    mov edi, 0x39000124         # strb w4, [x9]
    call arm64_emit_u32
    mov edi, 0x91000529         # add x9, x9, #1
    call arm64_emit_u32
    mov edi, 0x1E614000         # fneg d0, d0
    call arm64_emit_u32

    lea rdi, [a64_lbl_pf_pos]
    call a64_define_cstr
    mov edi, 0x9E780002         # fcvtzs x2, d0 (int_part)
    call arm64_emit_u32
    mov edi, 0x9E620041         # scvtf d1, x2
    call arm64_emit_u32
    mov edi, 0x1E613800         # fsub d0, d0, d1 (frac_part)
    call arm64_emit_u32

    mov edi, 0xD2800144         # mov x4, #10
    call arm64_emit_u32
    mov edi, 2                  # x2
    lea rsi, [a64_lbl_pf_inz]
    call a64_emit_cbnz_reg_cstr
    mov edi, 0xD2800606         # mov x6, #48 ('0')
    call arm64_emit_u32
    mov edi, 0x39000126         # strb w6, [x9]
    call arm64_emit_u32
    mov edi, 0x91000529         # add x9, x9, #1
    call arm64_emit_u32
    lea rdi, [a64_lbl_pf_dot]
    call a64_emit_b_cstr

    lea rdi, [a64_lbl_pf_inz]
    call a64_define_cstr
    mov edi, 0x91013FE3         # add x3, sp, #79 (79<<10 = 0x13C00 | 0x3E3)
    call arm64_emit_u32
    mov edi, 0xAA0303EA         # mov x10, x3 (upper limit)
    call arm64_emit_u32

    lea rdi, [a64_lbl_pf_ilp]
    call a64_define_cstr
    mov edi, 0x9AC40845         # udiv x5, x2, x4
    call arm64_emit_u32
    mov edi, 0x9B0488A6         # msub x6, x5, x4, x2
    call arm64_emit_u32
    mov edi, 0x9100C0C6         # add x6, x6, #48
    call arm64_emit_u32
    mov edi, 0x39000066         # strb w6, [x3]
    call arm64_emit_u32
    mov edi, 0xD1000463         # sub x3, x3, #1
    call arm64_emit_u32
    mov edi, 0xAA0503E2         # mov x2, x5
    call arm64_emit_u32
    mov edi, 2
    lea rsi, [a64_lbl_pf_ilp]
    call a64_emit_cbnz_reg_cstr

    mov edi, 0x91000463         # add x3, x3, #1
    call arm64_emit_u32
    lea rdi, [a64_lbl_pf_icp]
    call a64_define_cstr
    mov edi, 0xEB0A007F         # cmp x3, x10
    call arm64_emit_u32
    mov edi, A64_COND_HI
    lea rsi, [a64_lbl_pf_dot]
    call a64_emit_b_cond_cstr
    mov edi, 0x39400066         # ldrb w6, [x3]
    call arm64_emit_u32
    mov edi, 0x39000126         # strb w6, [x9]
    call arm64_emit_u32
    mov edi, 0x91000529         # add x9, x9, #1
    call arm64_emit_u32
    mov edi, 0x91000463         # add x3, x3, #1
    call arm64_emit_u32
    lea rdi, [a64_lbl_pf_icp]
    call a64_emit_b_cstr

    lea rdi, [a64_lbl_pf_dot]
    call a64_define_cstr
    mov edi, 0xD28005C6         # mov x6, #46 ('.')
    call arm64_emit_u32
    mov edi, 0x39000126         # strb w6, [x9]
    call arm64_emit_u32
    mov edi, 0x91000529         # add x9, x9, #1
    call arm64_emit_u32

    mov edi, 0x9E620082         # scvtf d2, x4 (10.0)
    call arm64_emit_u32
    mov edi, 0xD28000C7         # mov x7, #6
    call arm64_emit_u32

    lea rdi, [a64_lbl_pf_flp]
    call a64_define_cstr
    mov edi, 0x1E620800         # fmul d0, d0, d2
    call arm64_emit_u32
    mov edi, 0x9E780005         # fcvtzs x5, d0
    call arm64_emit_u32
    mov edi, 0x9E6200A1         # scvtf d1, x5
    call arm64_emit_u32
    mov edi, 0x1E613800         # fsub d0, d0, d1
    call arm64_emit_u32
    mov edi, 0x9100C0A6         # add x6, x5, #48
    call arm64_emit_u32
    mov edi, 0x39000126         # strb w6, [x9]
    call arm64_emit_u32
    mov edi, 0x91000529         # add x9, x9, #1
    call arm64_emit_u32
    mov edi, 0xF10004E7         # subs x7, x7, #1
    call arm64_emit_u32
    mov edi, A64_COND_NE
    lea rsi, [a64_lbl_pf_flp]
    call a64_emit_b_cond_cstr

    mov edi, 0xD2800146         # mov x6, #10 ('\n')
    call arm64_emit_u32
    mov edi, 0x39000126         # strb w6, [x9]
    call arm64_emit_u32
    mov edi, 0x91000529         # add x9, x9, #1
    call arm64_emit_u32

    mov edi, 0xD2800020         # mov x0, #1
    call arm64_emit_u32
    mov edi, 0x910003E1         # mov x1, sp
    call arm64_emit_u32
    mov edi, 0xCB010122         # sub x2, x9, x1
    call arm64_emit_u32
    lea rdi, [a64_sym_sys_write]
    call a64_emit_bl_cstr
    call a64_emit_ret_epilogue

    # --------------------------------------------------------------------------
    # Memory Allocator: __rubix_alloc & __rubix_free (16-Byte Pre-Header Arena)
    # --------------------------------------------------------------------------
    lea rdi, [a64_sym_alloc]
    call a64_define_cstr
    xor edi, edi
    call a64_emit_prologue
    mov edi, 19
    call a64_emit_push_reg
    mov edi, 20
    call a64_emit_push_reg

    mov edi, 0xAA0003F3         # mov x19, x0 (requested bytes)
    call arm64_emit_u32
    mov edi, 0xF100027F         # cmp x19, #0
    call arm64_emit_u32
    mov edi, A64_COND_GT
    lea rsi, [a64_lbl_al_pos]
    call a64_emit_b_cond_cstr
    mov edi, 19
    call arm64_emit_mov_xzr
    mov edi, 20
    call arm64_emit_mov_xzr
    lea rdi, [a64_lbl_al_align]
    call a64_emit_b_cstr

    lea rdi, [a64_lbl_al_pos]
    call a64_define_cstr
    mov edi, 0x91001E74         # add x20, x19, #7
    call arm64_emit_u32
    mov edi, 0xD343FE94         # lsr x20, x20, #3 (elem_capacity)
    call arm64_emit_u32

    lea rdi, [a64_lbl_al_align]
    call a64_define_cstr
    mov edi, 0x91003E73         # add x19, x19, #15
    call arm64_emit_u32
    mov edi, 0x928001E9         # mov x9, #-16
    call arm64_emit_u32
    mov edi, 0x8A090273         # and x19, x19, x9
    call arm64_emit_u32
    mov edi, 0x91004273         # add x19, x19, #16 (total_size)
    call arm64_emit_u32

    mov edi, 9
    mov rsi, 32768
    call a64_emit_mov_imm64
    mov edi, 0xEB09027F         # cmp x19, x9
    call arm64_emit_u32
    mov edi, A64_COND_GT
    lea rsi, [a64_lbl_al_mmap]
    call a64_emit_b_cond_cstr

    mov edi, 1
    lea rsi, [a64_sym_arena_ptr]
    call a64_emit_adrp_add_cstr
    mov edi, 0xF9400020         # ldr x0, [x1]
    call arm64_emit_u32
    xor edi, edi
    lea rsi, [a64_lbl_al_chunk]
    call a64_emit_cbz_reg_cstr

    mov edi, 0x8B130002         # add x2, x0, x19
    call arm64_emit_u32
    mov edi, 3
    lea rsi, [a64_sym_arena_end]
    call a64_emit_adrp_add_cstr
    mov edi, 0xF9400064         # ldr x4, [x3]
    call arm64_emit_u32
    mov edi, 0xEB04005F         # cmp x2, x4
    call arm64_emit_u32
    mov edi, A64_COND_GT
    lea rsi, [a64_lbl_al_chunk]
    call a64_emit_b_cond_cstr

    mov edi, 0xF9000022         # str x2, [x1]
    call arm64_emit_u32
    lea rdi, [a64_lbl_al_hdr]
    call a64_emit_b_cstr

    lea rdi, [a64_lbl_al_chunk]
    call a64_define_cstr
    xor edi, edi
    mov rsi, 65536
    call a64_emit_mov_imm64
    lea rdi, [a64_sym_sys_mmap]
    call a64_emit_bl_cstr
    mov edi, 0xB100041F         # cmn x0, #1
    call arm64_emit_u32
    mov edi, A64_COND_EQ
    lea rsi, [a64_lbl_al_fail]
    call a64_emit_b_cond_cstr
    xor edi, edi
    lea rsi, [a64_lbl_al_fail]
    call a64_emit_cbz_reg_cstr

    mov edi, 0x8B130002         # add x2, x0, x19
    call arm64_emit_u32
    mov edi, 1
    lea rsi, [a64_sym_arena_ptr]
    call a64_emit_adrp_add_cstr
    mov edi, 0xF9000022         # str x2, [x1]
    call arm64_emit_u32

    mov edi, 4
    mov rsi, 65536
    call a64_emit_mov_imm64
    mov edi, 0x8B040004         # add x4, x0, x4
    call arm64_emit_u32
    mov edi, 3
    lea rsi, [a64_sym_arena_end]
    call a64_emit_adrp_add_cstr
    mov edi, 0xF9000064         # str x4, [x3]
    call arm64_emit_u32
    lea rdi, [a64_lbl_al_hdr]
    call a64_emit_b_cstr

    lea rdi, [a64_lbl_al_mmap]
    call a64_define_cstr
    mov edi, 0xAA1303E0         # mov x0, x19
    call arm64_emit_u32
    lea rdi, [a64_sym_sys_mmap]
    call a64_emit_bl_cstr
    mov edi, 0xB100041F         # cmn x0, #1
    call arm64_emit_u32
    mov edi, A64_COND_EQ
    lea rsi, [a64_lbl_al_fail]
    call a64_emit_b_cond_cstr
    xor edi, edi
    lea rsi, [a64_lbl_al_fail]
    call a64_emit_cbz_reg_cstr

    lea rdi, [a64_lbl_al_hdr]
    call a64_define_cstr
    mov edi, 0xF9000013         # str x19, [x0]
    call arm64_emit_u32
    mov edi, 0xF9000414         # str x20, [x0, #8]
    call arm64_emit_u32
    mov edi, 0x91004000         # add x0, x0, #16
    call arm64_emit_u32
    lea rdi, [a64_lbl_al_ret]
    call a64_emit_b_cstr

    lea rdi, [a64_lbl_al_fail]
    call a64_define_cstr
    xor edi, edi
    call arm64_emit_mov_xzr

    lea rdi, [a64_lbl_al_ret]
    call a64_define_cstr
    mov edi, 20
    call a64_emit_pop_reg
    mov edi, 19
    call a64_emit_pop_reg
    call a64_emit_ret_epilogue

    # __rubix_free(x0: ptr, x1: size)
    lea rdi, [a64_sym_free]
    call a64_define_cstr
    xor edi, edi
    lea rsi, [a64_lbl_fr_done]
    call a64_emit_cbz_reg_cstr
    mov edi, 0xF85F0001         # ldur x1, [x0, #-16] (total_size)
    call arm64_emit_u32
    mov edi, 9
    mov rsi, 32768
    call a64_emit_mov_imm64
    mov edi, 0xEB09003F         # cmp x1, x9
    call arm64_emit_u32
    mov edi, A64_COND_LE
    lea rsi, [a64_lbl_fr_done]
    call a64_emit_b_cond_cstr
    mov edi, 0xD1004000         # sub x0, x0, #16
    call arm64_emit_u32
    lea rdi, [a64_sym_sys_munmap]
    call a64_emit_b_cstr

    lea rdi, [a64_lbl_fr_done]
    call a64_define_cstr
    xor edi, edi
    call arm64_emit_mov_xzr
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    # --------------------------------------------------------------------------
    # CLI Arguments: argc() & argv(idx)
    # --------------------------------------------------------------------------
    lea rdi, [a64_sym_argc]
    call a64_define_cstr
    xor edi, edi
    lea rsi, [a64_sym_argc_var]
    call a64_emit_adrp_add_cstr
    mov edi, 0xF9400000         # ldr x0, [x0]
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    lea rdi, [a64_sym_argv]
    call a64_define_cstr
    mov edi, 0xF100001F         # cmp x0, #0
    call arm64_emit_u32
    mov edi, A64_COND_LT
    lea rsi, [a64_lbl_argv_z]
    call a64_emit_b_cond_cstr
    mov edi, 1
    lea rsi, [a64_sym_argc_var]
    call a64_emit_adrp_add_cstr
    mov edi, 0xF9400021         # ldr x1, [x1]
    call arm64_emit_u32
    mov edi, 0xEB01001F         # cmp x0, x1
    call arm64_emit_u32
    mov edi, A64_COND_GE
    lea rsi, [a64_lbl_argv_z]
    call a64_emit_b_cond_cstr
    mov edi, 1
    lea rsi, [a64_sym_argv_var]
    call a64_emit_adrp_add_cstr
    mov edi, 0xF9400021         # ldr x1, [x1]
    call arm64_emit_u32
    mov edi, 0xF8607820         # ldr x0, [x1, x0, lsl #3]
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    lea rdi, [a64_lbl_argv_z]
    call a64_define_cstr
    xor edi, edi
    call arm64_emit_mov_xzr
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    # --------------------------------------------------------------------------
    # Strings: str_len, str_cmp, str_copy, str_cat, puts
    # --------------------------------------------------------------------------
    # str_len(x0: ptr) -> x0: len
    lea rdi, [a64_sym_str_len]
    call a64_define_cstr
    mov edi, 0xAA0003E1         # mov x1, x0
    call arm64_emit_u32
    xor edi, edi                # x0 = 0
    call arm64_emit_mov_xzr
    lea rdi, [a64_lbl_sl_lp]
    call a64_define_cstr
    mov edi, 0x38606822         # ldrb w2, [x1, x0]
    call arm64_emit_u32
    mov edi, 2
    lea rsi, [a64_lbl_sl_dn]
    call a64_emit_cbz_reg_cstr
    mov edi, 0x91000400         # add x0, x0, #1
    call arm64_emit_u32
    lea rdi, [a64_lbl_sl_lp]
    call a64_emit_b_cstr
    lea rdi, [a64_lbl_sl_dn]
    call a64_define_cstr
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    # str_cmp(x0: s1, x1: s2) -> x0: diff
    lea rdi, [a64_sym_str_cmp]
    call a64_define_cstr
    mov edi, 2                  # x2 = 0
    call arm64_emit_mov_xzr
    lea rdi, [a64_lbl_sc_lp]
    call a64_define_cstr
    mov edi, 0x38626803         # ldrb w3, [x0, x2]
    call arm64_emit_u32
    mov edi, 0x38626824         # ldrb w4, [x1, x2]
    call arm64_emit_u32
    mov edi, 0xEB04007F         # cmp x3, x4
    call arm64_emit_u32
    mov edi, A64_COND_NE
    lea rsi, [a64_lbl_sc_df]
    call a64_emit_b_cond_cstr
    mov edi, 3
    lea rsi, [a64_lbl_sc_eq]
    call a64_emit_cbz_reg_cstr
    mov edi, 0x91000442         # add x2, x2, #1
    call arm64_emit_u32
    lea rdi, [a64_lbl_sc_lp]
    call a64_emit_b_cstr
    lea rdi, [a64_lbl_sc_df]
    call a64_define_cstr
    mov edi, 0xCB040060         # sub x0, x3, x4
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32
    lea rdi, [a64_lbl_sc_eq]
    call a64_define_cstr
    xor edi, edi
    call arm64_emit_mov_xzr
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    # str_copy(x0: dst, x1: src) -> x0: dst
    lea rdi, [a64_sym_str_copy]
    call a64_define_cstr
    mov edi, 2                  # x2 = 0
    call arm64_emit_mov_xzr
    lea rdi, [a64_lbl_scpy_lp]
    call a64_define_cstr
    mov edi, 0x38626823         # ldrb w3, [x1, x2]
    call arm64_emit_u32
    mov edi, 0x38226803         # strb w3, [x0, x2]
    call arm64_emit_u32
    mov edi, 3
    lea rsi, [a64_lbl_scpy_dn]
    call a64_emit_cbz_reg_cstr
    mov edi, 0x91000442         # add x2, x2, #1
    call arm64_emit_u32
    lea rdi, [a64_lbl_scpy_lp]
    call a64_emit_b_cstr
    lea rdi, [a64_lbl_scpy_dn]
    call a64_define_cstr
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    # str_cat(x0: dst, x1: src) -> x0: dst
    lea rdi, [a64_sym_str_cat]
    call a64_define_cstr
    mov edi, 0xAA0003E4         # mov x4, x0 (save dst)
    call arm64_emit_u32
    lea rdi, [a64_lbl_scat_fn]
    call a64_define_cstr
    mov edi, 0x39400003         # ldrb w3, [x0]
    call arm64_emit_u32
    mov edi, 3
    lea rsi, [a64_lbl_scat_cp]
    call a64_emit_cbz_reg_cstr
    mov edi, 0x91000400         # add x0, x0, #1
    call arm64_emit_u32
    lea rdi, [a64_lbl_scat_fn]
    call a64_emit_b_cstr
    lea rdi, [a64_lbl_scat_cp]
    call a64_define_cstr
    mov edi, 2
    call arm64_emit_mov_xzr
    lea rdi, [a64_lbl_scat_lp]
    call a64_define_cstr
    mov edi, 0x38626823         # ldrb w3, [x1, x2]
    call arm64_emit_u32
    mov edi, 0x38226803         # strb w3, [x0, x2]
    call arm64_emit_u32
    mov edi, 3
    lea rsi, [a64_lbl_scat_dn]
    call a64_emit_cbz_reg_cstr
    mov edi, 0x91000442         # add x2, x2, #1
    call arm64_emit_u32
    lea rdi, [a64_lbl_scat_lp]
    call a64_emit_b_cstr
    lea rdi, [a64_lbl_scat_dn]
    call a64_define_cstr
    mov edi, 0xAA0403E0         # mov x0, x4
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    # puts(x0: cstr)
    lea rdi, [a64_sym_puts]
    call a64_define_cstr
    xor edi, edi
    call a64_emit_prologue
    mov edi, 19
    call a64_emit_push_reg
    mov edi, 0xAA0003F3         # mov x19, x0
    call arm64_emit_u32
    lea rdi, [a64_sym_str_len]
    call a64_emit_bl_cstr
    mov edi, 0xAA0003E2         # mov x2, x0 (len)
    call arm64_emit_u32
    mov edi, 0xAA1303E1         # mov x1, x19 (buf)
    call arm64_emit_u32
    mov edi, 0xD2800020         # mov x0, #1
    call arm64_emit_u32
    lea rdi, [a64_sym_sys_write]
    call a64_emit_bl_cstr
    mov edi, 19
    call a64_emit_pop_reg
    call a64_emit_ret_epilogue

    # --------------------------------------------------------------------------
    # Math: math_abs, math_min, math_max, math_pow, math_sqrt
    # --------------------------------------------------------------------------
    lea rdi, [a64_sym_math_abs]
    call a64_define_cstr
    mov edi, 0xF100001F         # cmp x0, #0
    call arm64_emit_u32
    mov edi, 0xDA80B400         # cneg x0, x0, lt (csneg x0, x0, x0, ge -> 0xDA80A400? Use b.ge + neg!)
    # Use explicit branch for 100% clarity:
    mov edi, A64_COND_GE
    lea rsi, [a64_lbl_abs_dn]
    # Overwrite the unused word? No, emit clean branch without 0xDA80B400!
    jmp .L_a64_emit_abs_clean
.L_a64_emit_abs_clean:
    # Undo the 4 bytes we did NOT call arm64_emit_u32 on (we only loaded edi!)
    mov edi, A64_COND_GE
    lea rsi, [a64_lbl_abs_dn]
    call a64_emit_b_cond_cstr
    mov edi, 0xCB0003E0         # neg x0, x0
    call arm64_emit_u32
    lea rdi, [a64_lbl_abs_dn]
    call a64_define_cstr
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    lea rdi, [a64_sym_math_min]
    call a64_define_cstr
    mov edi, 0xEB01001F         # cmp x0, x1
    call arm64_emit_u32
    mov edi, 0x9A81D000         # csel x0, x0, x1, le
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    lea rdi, [a64_sym_math_max]
    call a64_define_cstr
    mov edi, 0xEB01001F         # cmp x0, x1
    call arm64_emit_u32
    mov edi, 0x9A81A000         # csel x0, x0, x1, ge
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    lea rdi, [a64_sym_math_pow]
    call a64_define_cstr
    mov edi, 0xF100003F         # cmp x1, #0
    call arm64_emit_u32
    mov edi, A64_COND_LT
    lea rsi, [a64_lbl_pow_z]
    call a64_emit_b_cond_cstr
    mov edi, 0xAA0003E2         # mov x2, x0 (base)
    call arm64_emit_u32
    mov edi, 0xD2800020         # mov x0, #1 (acc)
    call arm64_emit_u32
    lea rdi, [a64_lbl_pow_lp]
    call a64_define_cstr
    mov edi, 1
    lea rsi, [a64_lbl_pow_dn]
    call a64_emit_cbz_reg_cstr
    mov edi, 0x9B027C00         # mul x0, x0, x2
    call arm64_emit_u32
    mov edi, 0xD1000421         # sub x1, x1, #1
    call arm64_emit_u32
    lea rdi, [a64_lbl_pow_lp]
    call a64_emit_b_cstr
    lea rdi, [a64_lbl_pow_z]
    call a64_define_cstr
    xor edi, edi
    call arm64_emit_mov_xzr
    lea rdi, [a64_lbl_pow_dn]
    call a64_define_cstr
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    # math_sqrt(x0: n) -> integer floor sqrt
    lea rdi, [a64_sym_math_sqrt]
    call a64_define_cstr
    mov edi, 0xF100001F         # cmp x0, #0
    call arm64_emit_u32
    mov edi, A64_COND_LE
    lea rsi, [a64_lbl_sq_z]
    call a64_emit_b_cond_cstr
    mov edi, 0xAA0003E1         # mov x1, x0 (n)
    call arm64_emit_u32
    mov edi, 0xD2800022         # mov x2, #1 (lo)
    call arm64_emit_u32
    mov edi, 0xAA0103E3         # mov x3, x1 (hi)
    call arm64_emit_u32
    xor edi, edi                # x0 = 0 (ans)
    call arm64_emit_mov_xzr
    lea rdi, [a64_lbl_sq_lp]
    call a64_define_cstr
    mov edi, 0xEB03005F         # cmp x2, x3
    call arm64_emit_u32
    mov edi, A64_COND_GT
    lea rsi, [a64_lbl_sq_dn]
    call a64_emit_b_cond_cstr
    mov edi, 0x8B030044         # add x4, x2, x3
    call arm64_emit_u32
    mov edi, 0xD341FC84         # lsr x4, x4, #1 (mid)
    call arm64_emit_u32
    mov edi, 0x9AC40825         # udiv x5, x1, x4 (n / mid, overflow-safe!)
    call arm64_emit_u32
    mov edi, 0xEB05009F         # cmp x4, x5
    call arm64_emit_u32
    mov edi, A64_COND_GT
    lea rsi, [a64_lbl_sq_hi]
    call a64_emit_b_cond_cstr
    mov edi, 0xAA0403E0         # mov x0, x4 (ans = mid)
    call arm64_emit_u32
    mov edi, 0x91000482         # add x2, x4, #1 (lo = mid + 1)
    call arm64_emit_u32
    lea rdi, [a64_lbl_sq_lp]
    call a64_emit_b_cstr
    lea rdi, [a64_lbl_sq_hi]
    call a64_define_cstr
    mov edi, 0xD1000483         # sub x3, x4, #1 (hi = mid - 1)
    call arm64_emit_u32
    lea rdi, [a64_lbl_sq_lp]
    call a64_emit_b_cstr
    lea rdi, [a64_lbl_sq_z]
    call a64_define_cstr
    xor edi, edi
    call arm64_emit_mov_xzr
    lea rdi, [a64_lbl_sq_dn]
    call a64_define_cstr
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    # --------------------------------------------------------------------------
    # Floating-Point Helpers (f64)
    # --------------------------------------------------------------------------
    lea rdi, [a64_sym_float_add]
    call a64_define_cstr
    lea rdi, [a64_sym_fadd]
    call a64_define_cstr
    mov edi, 0x9E670000         # fmov d0, x0
    call arm64_emit_u32
    mov edi, 0x9E670021         # fmov d1, x1
    call arm64_emit_u32
    mov edi, 0x1E612800         # fadd d0, d0, d1
    call arm64_emit_u32
    mov edi, 0x9E660000         # fmov x0, d0
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    lea rdi, [a64_sym_float_sub]
    call a64_define_cstr
    lea rdi, [a64_sym_fsub]
    call a64_define_cstr
    mov edi, 0x9E670000
    call arm64_emit_u32
    mov edi, 0x9E670021
    call arm64_emit_u32
    mov edi, 0x1E613800         # fsub d0, d0, d1
    call arm64_emit_u32
    mov edi, 0x9E660000
    call arm64_emit_u32
    mov edi, 0xD65F03C0
    call arm64_emit_u32

    lea rdi, [a64_sym_float_mul]
    call a64_define_cstr
    lea rdi, [a64_sym_fmul]
    call a64_define_cstr
    mov edi, 0x9E670000
    call arm64_emit_u32
    mov edi, 0x9E670021
    call arm64_emit_u32
    mov edi, 0x1E610800         # fmul d0, d0, d1
    call arm64_emit_u32
    mov edi, 0x9E660000
    call arm64_emit_u32
    mov edi, 0xD65F03C0
    call arm64_emit_u32

    lea rdi, [a64_sym_float_div]
    call a64_define_cstr
    lea rdi, [a64_sym_fdiv]
    call a64_define_cstr
    mov edi, 0x9E670000
    call arm64_emit_u32
    mov edi, 0x9E670021
    call arm64_emit_u32
    mov edi, 0x1E611800         # fdiv d0, d0, d1
    call arm64_emit_u32
    mov edi, 0x9E660000
    call arm64_emit_u32
    mov edi, 0xD65F03C0
    call arm64_emit_u32

    lea rdi, [a64_sym_float_to_int]
    call a64_define_cstr
    mov edi, 0x9E670000         # fmov d0, x0
    call arm64_emit_u32
    mov edi, 0x9E780000         # fcvtzs x0, d0
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    lea rdi, [a64_sym_int_to_float]
    call a64_define_cstr
    mov edi, 0x9E620000         # scvtf d0, x0
    call arm64_emit_u32
    mov edi, 0x9E660000         # fmov x0, d0
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    # --------------------------------------------------------------------------
    # Byte & Word Memory Primitives
    # --------------------------------------------------------------------------
    lea rdi, [a64_sym_mem_get_u8]
    call a64_define_cstr
    mov edi, 0x38616800         # ldrb w0, [x0, x1]
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    lea rdi, [a64_sym_mem_set_u8]
    call a64_define_cstr
    mov edi, 0x38216802         # strb w2, [x0, x1]
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    lea rdi, [a64_sym_mem_get_u32]
    call a64_define_cstr
    mov edi, 0xB8616800         # ldr w0, [x0, x1]
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    lea rdi, [a64_sym_mem_set_u32]
    call a64_define_cstr
    mov edi, 0xB8216802         # str w2, [x0, x1]
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    lea rdi, [a64_sym_mem_get_u64]
    call a64_define_cstr
    mov edi, 0xF8616800         # ldr x0, [x0, x1]
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    lea rdi, [a64_sym_mem_set_u64]
    call a64_define_cstr
    mov edi, 0xF8216802         # str x2, [x0, x1]
    call arm64_emit_u32
    mov edi, 0xD65F03C0         # ret
    call arm64_emit_u32

    # --------------------------------------------------------------------------
    # BSD Sockets (Linux AArch64 Syscalls)
    # --------------------------------------------------------------------------
    lea rdi, [a64_sym_socket]
    call a64_define_cstr
    mov edi, 8
    mov rsi, 198                # SYS_socket
    call a64_emit_mov_imm64
    mov edi, 0xD4000001
    call arm64_emit_u32
    mov edi, 0xD65F03C0
    call arm64_emit_u32

    lea rdi, [a64_sym_bind]
    call a64_define_cstr
    mov edi, 8
    mov rsi, 200                # SYS_bind
    call a64_emit_mov_imm64
    mov edi, 0xD4000001
    call arm64_emit_u32
    mov edi, 0xD65F03C0
    call arm64_emit_u32

    lea rdi, [a64_sym_listen]
    call a64_define_cstr
    mov edi, 8
    mov rsi, 201                # SYS_listen
    call a64_emit_mov_imm64
    mov edi, 0xD4000001
    call arm64_emit_u32
    mov edi, 0xD65F03C0
    call arm64_emit_u32

    lea rdi, [a64_sym_accept]
    call a64_define_cstr
    mov edi, 8
    mov rsi, 202                # SYS_accept
    call a64_emit_mov_imm64
    mov edi, 0xD4000001
    call arm64_emit_u32
    mov edi, 0xD65F03C0
    call arm64_emit_u32

    lea rdi, [a64_sym_connect]
    call a64_define_cstr
    mov edi, 8
    mov rsi, 203                # SYS_connect
    call a64_emit_mov_imm64
    mov edi, 0xD4000001
    call arm64_emit_u32
    mov edi, 0xD65F03C0
    call arm64_emit_u32

    lea rdi, [a64_sym_send]
    call a64_define_cstr
    mov edi, 4
    call arm64_emit_mov_xzr     # dest_addr = NULL
    mov edi, 5
    call arm64_emit_mov_xzr     # addrlen = 0
    mov edi, 8
    mov rsi, 206                # SYS_sendto
    call a64_emit_mov_imm64
    mov edi, 0xD4000001
    call arm64_emit_u32
    mov edi, 0xD65F03C0
    call arm64_emit_u32

    lea rdi, [a64_sym_recv]
    call a64_define_cstr
    mov edi, 4
    call arm64_emit_mov_xzr     # src_addr = NULL
    mov edi, 5
    call arm64_emit_mov_xzr     # addrlen = NULL
    mov edi, 8
    mov rsi, 207                # SYS_recvfrom
    call a64_emit_mov_imm64
    mov edi, 0xD4000001
    call arm64_emit_u32
    mov edi, 0xD65F03C0
    call arm64_emit_u32

    lea rdi, [a64_sym_setsockopt_reuse]
    call a64_define_cstr
    mov edi, 16
    call a64_emit_prologue
    mov edi, 0xD2800021         # mov x1, #1 (SOL_SOCKET)
    call arm64_emit_u32
    mov edi, 0xB90003E1         # str w1, [sp] (optval = 1)
    call arm64_emit_u32
    mov edi, 0xD2800042         # mov x2, #2 (SO_REUSEADDR)
    call arm64_emit_u32
    mov edi, 0x910003E3         # mov x3, sp (&optval)
    call arm64_emit_u32
    mov edi, 0xD2800084         # mov x4, #4 (optlen)
    call arm64_emit_u32
    mov edi, 8
    mov rsi, 208                # SYS_setsockopt
    call a64_emit_mov_imm64
    mov edi, 0xD4000001
    call arm64_emit_u32
    call a64_emit_ret_epilogue

    # sockaddr_in(x0: port, x1: ip_host_u32) -> 16-byte heap sockaddr_in
    lea rdi, [a64_sym_sockaddr_in]
    call a64_define_cstr
    xor edi, edi
    call a64_emit_prologue
    mov edi, 19
    call a64_emit_push_reg
    mov edi, 20
    call a64_emit_push_reg
    mov edi, 0xAA0003F3         # mov x19, x0 (port)
    call arm64_emit_u32
    mov edi, 0xAA0103F4         # mov x20, x1 (ip)
    call arm64_emit_u32
    xor edi, edi
    mov rsi, 16
    call a64_emit_mov_imm64
    lea rdi, [a64_sym_alloc]
    call a64_emit_bl_cstr
    mov edi, 0xF900001F         # str xzr, [x0]
    call arm64_emit_u32
    mov edi, 0xF900041F         # str xzr, [x0, #8]
    call arm64_emit_u32
    mov edi, 0xD2800042         # mov x2, #2 (AF_INET)
    call arm64_emit_u32
    mov edi, 0x39000002         # strb w2, [x0]
    call arm64_emit_u32
    # htons(x19) -> [x0 + 2], [x0 + 3]
    mov edi, 0xD348FE62         # lsr x2, x19, #8
    call arm64_emit_u32
    mov edi, 0x39000802         # strb w2, [x0, #2]
    call arm64_emit_u32
    mov edi, 0x39000C13         # strb w19, [x0, #3]
    call arm64_emit_u32
    # htonl(x20) -> [x0 + 4..7]
    mov edi, 0xD358FE82         # lsr x2, x20, #24
    call arm64_emit_u32
    mov edi, 0x39001002         # strb w2, [x0, #4]
    call arm64_emit_u32
    mov edi, 0xD350FE82         # lsr x2, x20, #16
    call arm64_emit_u32
    mov edi, 0x39001402         # strb w2, [x0, #5]
    call arm64_emit_u32
    mov edi, 0xD348FE82         # lsr x2, x20, #8
    call arm64_emit_u32
    mov edi, 0x39001802         # strb w2, [x0, #6]
    call arm64_emit_u32
    mov edi, 0x39001C14         # strb w20, [x0, #7]
    call arm64_emit_u32
    mov edi, 20
    call a64_emit_pop_reg
    mov edi, 19
    call a64_emit_pop_reg
    call a64_emit_ret_epilogue

    # --------------------------------------------------------------------------
    # Runtime Safety Guards
    # --------------------------------------------------------------------------
    lea rdi, [a64_sym_div0_err]
    call a64_define_cstr
    xor edi, edi
    lea rsi, [a64_lbl_msg_div0]
    call a64_emit_adrp_add_cstr
    mov edi, 1
    mov rsi, 39
    call a64_emit_mov_imm64
    lea rdi, [a64_sym_print_str]
    call a64_emit_bl_cstr
    mov edi, 0xD2800020         # mov x0, #1
    call arm64_emit_u32
    lea rdi, [a64_sym_sys_exit]
    call a64_emit_b_cstr

    lea rdi, [a64_sym_ovf_err]
    call a64_define_cstr
    xor edi, edi
    lea rsi, [a64_lbl_msg_ovf]
    call a64_emit_adrp_add_cstr
    mov edi, 1
    mov rsi, 38
    call a64_emit_mov_imm64
    lea rdi, [a64_sym_print_str]
    call a64_emit_bl_cstr
    mov edi, 0xD2800020
    call arm64_emit_u32
    lea rdi, [a64_sym_sys_exit]
    call a64_emit_b_cstr

    lea rdi, [a64_sym_bounds_err]
    call a64_define_cstr
    xor edi, edi
    lea rsi, [a64_lbl_msg_bounds]
    call a64_emit_adrp_add_cstr
    mov edi, 1
    mov rsi, 41
    call a64_emit_mov_imm64
    lea rdi, [a64_sym_print_str]
    call a64_emit_bl_cstr
    mov edi, 0xD2800020
    call arm64_emit_u32
    lea rdi, [a64_sym_sys_exit]
    call a64_emit_b_cstr

    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

.section .data
a64_rt_data_bss_asm:
    .ascii "\n.section .rodata\n"
    .ascii ".L_a64_msg_div_zero:\n    .string \"Rubix Runtime Error: division by zero\\n\"\n"
    .ascii ".L_a64_msg_overflow:\n    .string \"Rubix Runtime Error: integer overflow\\n\"\n"
    .ascii ".L_a64_msg_bounds:\n    .string \"Rubix Runtime Error: index out of bounds\\n\"\n"
    .ascii "\n.section .bss\n.align 8\n"
    .ascii "__rubix_argc:    .quad 0\n"
    .ascii "__rubix_argv:    .quad 0\n"
    .ascii "rubix_arena_ptr: .quad 0\n"
    .ascii "rubix_arena_end: .quad 0\n"
a64_rt_data_bss_asm_end:
    .byte 0

a64_sym_sys_exit:         .string "__rubix_sys_exit"
a64_sym_sys_write:        .string "__rubix_sys_write"
a64_sym_sys_read:         .string "__rubix_sys_read"
a64_sym_sys_open:         .string "__rubix_sys_open"
a64_sym_sys_close:        .string "__rubix_sys_close"
a64_sym_sys_mmap:         .string "__rubix_sys_mmap"
a64_sym_sys_munmap:       .string "__rubix_sys_munmap"
a64_sym_file_open:        .string "file_open"
a64_sym_file_read:        .string "file_read"
a64_sym_file_write:       .string "file_write"
a64_sym_file_close:       .string "file_close"
a64_sym_print_str:        .string "__rubix_print_str"
a64_sym_print_char:       .string "__rubix_print_char"
a64_sym_print_int:        .string "__rubix_print_int"
a64_sym_print_float:      .string "__rubix_print_float"
a64_sym_puts:             .string "puts"
a64_sym_alloc:            .string "__rubix_alloc"
a64_sym_free:             .string "__rubix_free"
a64_sym_argc:             .string "argc"
a64_sym_argv:             .string "argv"
a64_sym_argc_var:         .string "__rubix_argc"
a64_sym_argv_var:         .string "__rubix_argv"
a64_sym_arena_ptr:        .string "rubix_arena_ptr"
a64_sym_arena_end:        .string "rubix_arena_end"
a64_sym_str_len:          .string "str_len"
a64_sym_str_cmp:          .string "str_cmp"
a64_sym_str_copy:         .string "str_copy"
a64_sym_str_cat:          .string "str_cat"
a64_sym_math_abs:         .string "math_abs"
a64_sym_math_min:         .string "math_min"
a64_sym_math_max:         .string "math_max"
a64_sym_math_pow:         .string "math_pow"
a64_sym_math_sqrt:        .string "math_sqrt"
a64_sym_float_add:        .string "float_add"
a64_sym_fadd:             .string "fadd"
a64_sym_float_sub:        .string "float_sub"
a64_sym_fsub:             .string "fsub"
a64_sym_float_mul:        .string "float_mul"
a64_sym_fmul:             .string "fmul"
a64_sym_float_div:        .string "float_div"
a64_sym_fdiv:             .string "fdiv"
a64_sym_float_to_int:     .string "float_to_int"
a64_sym_int_to_float:     .string "int_to_float"
a64_sym_mem_get_u8:       .string "mem_get_u8"
a64_sym_mem_set_u8:       .string "mem_set_u8"
a64_sym_mem_get_u32:      .string "mem_get_u32"
a64_sym_mem_set_u32:      .string "mem_set_u32"
a64_sym_mem_get_u64:      .string "mem_get_u64"
a64_sym_mem_set_u64:      .string "mem_set_u64"
a64_sym_socket:           .string "socket"
a64_sym_bind:             .string "bind"
a64_sym_listen:           .string "listen"
a64_sym_accept:           .string "accept"
a64_sym_connect:          .string "connect"
a64_sym_send:             .string "send"
a64_sym_recv:             .string "recv"
a64_sym_setsockopt_reuse: .string "setsockopt_reuseaddr"
a64_sym_sockaddr_in:      .string "sockaddr_in"
a64_sym_div0_err:         .string "__rubix_div_zero_error"
a64_sym_ovf_err:          .string "__rubix_overflow_error"
a64_sym_bounds_err:       .string "__rubix_bounds_error"

a64_lbl_pi_pos:     .string ".La64_pi_pos"
a64_lbl_pi_lp:      .string ".La64_pi_lp"
a64_lbl_pi_wr:      .string ".La64_pi_wr"
a64_lbl_pf_pos:     .string ".La64_pf_pos"
a64_lbl_pf_inz:     .string ".La64_pf_inz"
a64_lbl_pf_ilp:     .string ".La64_pf_ilp"
a64_lbl_pf_icp:     .string ".La64_pf_icp"
a64_lbl_pf_dot:     .string ".La64_pf_dot"
a64_lbl_pf_flp:     .string ".La64_pf_flp"
a64_lbl_al_pos:     .string ".La64_al_pos"
a64_lbl_al_align:   .string ".La64_al_align"
a64_lbl_al_chunk:   .string ".La64_al_chunk"
a64_lbl_al_mmap:    .string ".La64_al_mmap"
a64_lbl_al_hdr:     .string ".La64_al_hdr"
a64_lbl_al_fail:    .string ".La64_al_fail"
a64_lbl_al_ret:     .string ".La64_al_ret"
a64_lbl_fr_done:    .string ".La64_fr_done"
a64_lbl_argv_z:     .string ".La64_argv_z"
a64_lbl_sl_lp:      .string ".La64_sl_lp"
a64_lbl_sl_dn:      .string ".La64_sl_dn"
a64_lbl_sc_lp:      .string ".La64_sc_lp"
a64_lbl_sc_df:      .string ".La64_sc_df"
a64_lbl_sc_eq:      .string ".La64_sc_eq"
a64_lbl_scpy_lp:    .string ".La64_scpy_lp"
a64_lbl_scpy_dn:    .string ".La64_scpy_dn"
a64_lbl_scat_fn:    .string ".La64_scat_fn"
a64_lbl_scat_cp:    .string ".La64_scat_cp"
a64_lbl_scat_lp:    .string ".La64_scat_lp"
a64_lbl_scat_dn:    .string ".La64_scat_dn"
a64_lbl_abs_dn:     .string ".La64_abs_dn"
a64_lbl_pow_lp:     .string ".La64_pow_lp"
a64_lbl_pow_z:      .string ".La64_pow_z"
a64_lbl_pow_dn:     .string ".La64_pow_dn"
a64_lbl_sq_lp:      .string ".La64_sq_lp"
a64_lbl_sq_hi:      .string ".La64_sq_hi"
a64_lbl_sq_z:       .string ".La64_sq_z"
a64_lbl_sq_dn:      .string ".La64_sq_dn"
a64_lbl_msg_div0:   .string ".L_a64_msg_div_zero"
a64_lbl_msg_ovf:    .string ".L_a64_msg_overflow"
a64_lbl_msg_bounds: .string ".L_a64_msg_bounds"
.section .text

