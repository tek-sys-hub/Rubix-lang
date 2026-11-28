// =============================================================================
// Rubix Standard Runtime Library — ARM64 (AArch64) Linux Native Assembly
// Zero libc. Direct Linux AArch64 kernel syscalls via X8 + SVC #0.
// Note: Emitted directly into ARM64 binaries by src/arm64_runtime.s so rubixc
// requires zero external cross-assemblers or linkers at compile time.
// =============================================================================

.text
.global __rubix_sys_exit, __rubix_sys_write, __rubix_sys_read, __rubix_sys_open
.global __rubix_sys_close, __rubix_sys_mmap, __rubix_sys_munmap
.global file_open, file_read, file_write, file_close
.global __rubix_print_str, __rubix_print_char, __rubix_print_int, __rubix_print_float, puts
.global __rubix_alloc, __rubix_free, argc, argv
.global str_len, str_cmp, str_copy, str_cat
.global math_abs, math_min, math_max, math_pow, math_sqrt
.global float_add, fadd, float_sub, fsub, float_mul, fmul, float_div, fdiv
.global float_to_int, int_to_float
.global mem_get_u8, mem_set_u8, mem_get_u32, mem_set_u32, mem_get_u64, mem_set_u64
.global socket, bind, listen, accept, connect, send, recv, setsockopt_reuseaddr, sockaddr_in
.global __rubix_div_zero_error, __rubix_overflow_error, __rubix_bounds_error

__rubix_sys_exit:
    mov x8, #93
    svc #0

__rubix_sys_write:
file_write:
    mov x8, #64
    svc #0
    ret

__rubix_sys_read:
file_read:
    mov x8, #63
    svc #0
    ret

__rubix_sys_open:
file_open:
    mov x3, x2
    mov x2, x1
    mov x1, x0
    mov x0, #-100
    mov x8, #56
    svc #0
    ret

__rubix_sys_close:
file_close:
    mov x8, #57
    svc #0
    ret

__rubix_sys_mmap:
    mov x1, x0
    mov x0, xzr
    mov x2, #3
    mov x3, #0x22
    mov x4, #-1
    mov x5, xzr
    mov x8, #222
    svc #0
    ret

__rubix_sys_munmap:
    mov x8, #215
    svc #0
    ret

__rubix_print_str:
    mov x2, x1
    mov x1, x0
    mov x0, #1
    b __rubix_sys_write

__rubix_print_char:
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    sub sp, sp, #16
    strb w0, [sp]
    mov x0, #1
    mov x1, sp
    mov x2, #1
    bl __rubix_sys_write
    mov sp, x29
    ldp x29, x30, [sp], #16
    ret

