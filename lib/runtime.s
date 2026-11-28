# ==============================================================================
# Rubix Standard Runtime Library (Pure x86-64 Assembly)
# Universal Cross-OS Architecture (Linux, Windows, macOS)
# ==============================================================================
.intel_syntax noprefix
.text
.globl __rubix_sys_write, __rubix_sys_read, __rubix_sys_open, __rubix_sys_close
.globl __rubix_sys_mmap, __rubix_sys_munmap, __rubix_sys_exit
.globl __rubix_print_int, __rubix_print_str, __rubix_print_char, __rubix_print_float
.globl __rubix_alloc, __rubix_free
.globl __rubix_win64_init
.globl argc, argv, __rubix_argc, __rubix_argv
.globl file_open, file_read, file_write, file_close
.globl socket, connect, bind, listen, accept, send, recv, setsockopt_reuseaddr, sockaddr_in
.globl str_len, str_cmp, str_copy, str_cat, puts
.globl math_abs, math_min, math_max, math_pow, math_sqrt
.globl float_add, float_sub, float_mul, float_div, float_to_int, int_to_float
.globl mem_get_u8, mem_set_u8, mem_get_u32, mem_set_u32, mem_get_u64, mem_set_u64
.globl __rubix_div_zero_error, __rubix_overflow_error, __rubix_bounds_error

# --- Universal OS Dispatchers ---

__rubix_sys_write:
    push rbp
    mov rbp, rsp
    cmp QWORD PTR [rubix_host_os], 2
    je .L_usw_win
    cmp QWORD PTR [rubix_host_os], 3
    je .L_usw_mac
    mov rax, 1                  # Linux sys_write
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_usw_mac:
    mov rax, 0x2000004          # macOS Darwin sys_write
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_usw_win:
    sub rsp, 48                 # Windows shadow space + 16 bytes local
    cmp rdi, 2
    jle .L_usw_win_stdout
    mov rcx, rdi                # File handle from CreateFileA
    jmp .L_usw_win_call
.L_usw_win_stdout:
    mov rcx, [win_stdout_handle]
.L_usw_win_call:
    mov r8, rdx                 # nNumberOfBytesToWrite
    mov rdx, rsi                # lpBuffer
    lea r9, [rsp + 40]          # lpNumberOfBytesWritten
    mov QWORD PTR [rsp + 32], 0 # lpOverlapped = NULL
    call [win_fn_WriteFile]
    mov rax, [rsp + 40]
    add rsp, 48
    mov rsp, rbp
    pop rbp
    ret

__rubix_sys_read:
    push rbp
    mov rbp, rsp
    cmp QWORD PTR [rubix_host_os], 2
    je .L_usr_win
    cmp QWORD PTR [rubix_host_os], 3
    je .L_usr_mac
    mov rax, 0                  # Linux sys_read
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_usr_mac:
    mov rax, 0x2000003          # macOS Darwin sys_read
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_usr_win:
    sub rsp, 48
    mov rcx, rdi                # hFile
    mov r8, rdx                 # nNumberOfBytesToRead
    mov rdx, rsi                # lpBuffer
    lea r9, [rsp + 40]          # lpNumberOfBytesRead
    mov QWORD PTR [rsp + 32], 0
    call [win_fn_ReadFile]
    mov rax, [rsp + 40]
    add rsp, 48
    mov rsp, rbp
    pop rbp
    ret

__rubix_sys_open:
    push rbp
    mov rbp, rsp
    cmp QWORD PTR [rubix_host_os], 2
    je .L_uso_win
    cmp QWORD PTR [rubix_host_os], 3
    je .L_uso_mac
    mov rax, 2                  # Linux sys_open
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_uso_mac:
    mov rax, 0x2000005          # macOS Darwin sys_open
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_uso_win:
    sub rsp, 64
    mov rcx, rdi                # lpFileName
    cmp rsi, 0
    jne .L_uso_win_write
    mov edx, 0x80000000         # GENERIC_READ
    mov r8d, 1                  # FILE_SHARE_READ
    xor r9, r9                  # lpSecurityAttributes = NULL
    mov QWORD PTR [rsp + 32], 3 # OPEN_EXISTING
    jmp .L_uso_win_call
.L_uso_win_write:
    mov edx, 0xC0000000         # GENERIC_READ | GENERIC_WRITE
    mov r8d, 1                  # FILE_SHARE_READ
    xor r9, r9                  # lpSecurityAttributes = NULL
    mov QWORD PTR [rsp + 32], 2 # CREATE_ALWAYS
.L_uso_win_call:
    mov QWORD PTR [rsp + 40], 0x80 # FILE_ATTRIBUTE_NORMAL
    mov QWORD PTR [rsp + 48], 0    # hTemplateFile = NULL
    call [win_fn_CreateFileA]
    add rsp, 64
    mov rsp, rbp
    pop rbp
    ret

__rubix_sys_close:
    push rbp
    mov rbp, rsp
    cmp QWORD PTR [rubix_host_os], 2
    je .L_usc_win
    cmp QWORD PTR [rubix_host_os], 3
    je .L_usc_mac
    mov rax, 3                  # Linux sys_close
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_usc_mac:
    mov rax, 0x2000006          # macOS Darwin sys_close
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_usc_win:
    sub rsp, 32
    mov rcx, rdi                # hObject
    call [win_fn_CloseHandle]
    xor rax, rax
    add rsp, 32
    mov rsp, rbp
    pop rbp
    ret

__rubix_sys_mmap:
    push rbp
    mov rbp, rsp
    cmp QWORD PTR [rubix_host_os], 2
    je .L_usm_win
    cmp QWORD PTR [rubix_host_os], 3
    je .L_usm_mac
    mov rsi, rdi
    cmp rsi, 0
    jg .L_usm_ok
    mov rsi, 4096
.L_usm_ok:
    xor rdi, rdi
    mov rdx, 3                  # PROT_READ | PROT_WRITE
    mov r10, 34                 # MAP_PRIVATE | MAP_ANONYMOUS
    mov r8, -1
    xor r9, r9
    mov rax, 9                  # Linux sys_mmap
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_usm_mac:
    mov rsi, rdi
    cmp rsi, 0
    jg .L_usm_mac_ok
    mov rsi, 4096
.L_usm_mac_ok:
    xor rdi, rdi
    mov rdx, 3
    mov r10, 0x1002             # Darwin MAP_PRIVATE | MAP_ANON
    mov r8, -1
    xor r9, r9
    mov rax, 0x20000c5          # Darwin mmap
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_usm_win:
    sub rsp, 32
    mov rdx, rdi
    cmp rdx, 0
    jg .L_usm_win_ok
    mov rdx, 4096
.L_usm_win_ok:
    xor rcx, rcx
    mov r8, 0x3000              # MEM_COMMIT | MEM_RESERVE
    mov r9, 0x04                # PAGE_READWRITE
    call [win_fn_VirtualAlloc]
    add rsp, 32
    mov rsp, rbp
    pop rbp
    ret

__rubix_sys_munmap:
    push rbp
    mov rbp, rsp
    cmp QWORD PTR [rubix_host_os], 2
    je .L_usmu_win
    cmp QWORD PTR [rubix_host_os], 3
    je .L_usmu_mac
    mov rax, 11                 # Linux sys_munmap
    syscall
    xor rax, rax
    mov rsp, rbp
    pop rbp
    ret
.L_usmu_mac:
    mov rax, 0x2000049          # Darwin munmap
    syscall
    xor rax, rax
    mov rsp, rbp
    pop rbp
    ret
.L_usmu_win:
    sub rsp, 32
    mov rcx, rdi
    xor rdx, rdx
    mov r8, 0x8000              # MEM_RELEASE
    call [win_fn_VirtualFree]
    xor rax, rax
    add rsp, 32
    mov rsp, rbp
    pop rbp
    ret

__rubix_sys_exit:
    cmp QWORD PTR [rubix_host_os], 2
    je .L_use_win
    cmp QWORD PTR [rubix_host_os], 3
    je .L_use_mac
    mov rax, 60                 # Linux sys_exit
    syscall
.L_use_mac:
    mov rax, 0x2000001          # Darwin sys_exit
    syscall
.L_use_win:
    sub rsp, 32
    mov rcx, rdi
    call [win_fn_ExitProcess]

# --- Windows Dynamic Resolver ---
__rubix_win64_init:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rax, QWORD PTR gs:[0x60]
    test rax, rax
    jz .L_wi_done
    mov rax, [rax + 0x18]
    mov rbx, [rax + 0x20]
    mov rbx, [rbx]
    mov rbx, [rbx]
    mov r12, [rbx + 0x20]
    mov [win_kernel32_base], r12
    mov eax, [r12 + 0x3c]
    lea r13, [r12 + rax]
    mov eax, [r13 + 0x88]
    test eax, eax
    jz .L_wi_done
    lea r14, [r12 + rax]
    mov eax, [r14 + 0x1c]
    lea r15, [r12 + rax]
    mov [win_addr_functions], r15
    mov eax, [r14 + 0x20]
    lea rbx, [r12 + rax]
    mov [win_addr_names], rbx
    mov eax, [r14 + 0x24]
    lea rcx, [r12 + rax]
    mov [win_addr_ordinals], rcx
    mov eax, [r14 + 0x18]
    mov [win_num_names], rax
    lea rdi, [str_win_GetStdHandle]
    call __rubix_win_get_proc
    mov [win_fn_GetStdHandle], rax
    lea rdi, [str_win_WriteFile]
    call __rubix_win_get_proc
    mov [win_fn_WriteFile], rax
    lea rdi, [str_win_ReadFile]
    call __rubix_win_get_proc
    mov [win_fn_ReadFile], rax
    lea rdi, [str_win_VirtualAlloc]
    call __rubix_win_get_proc
    mov [win_fn_VirtualAlloc], rax
    lea rdi, [str_win_VirtualFree]
    call __rubix_win_get_proc
    mov [win_fn_VirtualFree], rax
    lea rdi, [str_win_ExitProcess]
    call __rubix_win_get_proc
    mov [win_fn_ExitProcess], rax
    lea rdi, [str_win_CreateFileA]
    call __rubix_win_get_proc
    mov [win_fn_CreateFileA], rax
    lea rdi, [str_win_CloseHandle]
    call __rubix_win_get_proc
    mov [win_fn_CloseHandle], rax
    mov rcx, -11
    sub rsp, 32
    call [win_fn_GetStdHandle]
    add rsp, 32
    mov [win_stdout_handle], rax
.L_wi_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

__rubix_win_get_proc:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi
    mov r13, [win_num_names]
    xor r14, r14
.L_wgp_l:
    cmp r14, r13
    jge .L_wgp_nf
    mov rbx, [win_addr_names]
    mov eax, [rbx + r14 * 4]
    add rax, [win_kernel32_base]
    xor rcx, rcx
.L_wgp_c:
    mov dl, BYTE PTR [r12 + rcx]
    mov dh, BYTE PTR [rax + rcx]
    cmp dl, dh
    jne .L_wgp_nxt
    cmp dl, 0
    je .L_wgp_m
    inc rcx
    jmp .L_wgp_c
.L_wgp_nxt:
    inc r14
    jmp .L_wgp_l
.L_wgp_m:
    mov rbx, [win_addr_ordinals]
    movzx eax, WORD PTR [rbx + r14 * 2]
    mov rbx, [win_addr_functions]
    mov eax, [rbx + rax * 4]
    add rax, [win_kernel32_base]
    jmp .L_wgp_d
.L_wgp_nf:
    xor rax, rax
.L_wgp_d:
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# --- Output Routines ---

__rubix_print_int:
    push rbp
    mov rbp, rsp
    sub rsp, 48
    mov rax, rdi
    xor r8, r8
    cmp rax, 0
    jge .L_pi_pos
    neg rax
    mov r8, 1
.L_pi_pos:
    lea r9, [rbp - 1]
    mov BYTE PTR [r9], 10
    mov rcx, 1
    mov rbx, 10
.L_pi_loop:
    dec r9
    inc rcx
    xor rdx, rdx
    div rbx
    add dl, '0'
    mov [r9], dl
    cmp rax, 0
    jne .L_pi_loop
    cmp r8, 1
    jne .L_pi_write
    dec r9
    inc rcx
    mov BYTE PTR [r9], '-'
.L_pi_write:
    mov rdi, 1
    mov rsi, r9
    mov rdx, rcx
    call __rubix_sys_write
    mov rsp, rbp
    pop rbp
    ret

__rubix_print_str:
    push rbp
    mov rbp, rsp
    mov rdx, rsi
    mov rsi, rdi
    mov rdi, 1
    call __rubix_sys_write
    mov rsp, rbp
    pop rbp
    ret

__rubix_print_char:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov [rbp - 8], dil
    mov rdi, 1
    lea rsi, [rbp - 8]
    mov rdx, 1
    call __rubix_sys_write
    mov rsp, rbp
    pop rbp
    ret

__rubix_print_float:
    push rbp
    mov rbp, rsp
    sub rsp, 80
    # Accept float in xmm0 or rdi (bits)
    # If xmm0 is zero and rdi is non-zero, load from rdi
    movq [rbp-8], xmm0
    test rdi, rdi
    jz .L_pf_have_xmm
    # Check if xmm0 is 0
    pxor xmm1, xmm1
    ucomisd xmm0, xmm1
    jp .L_pf_load_rdi
    jnz .L_pf_have_xmm
.L_pf_load_rdi:
    movq xmm0, rdi
    movq [rbp-8], xmm0
.L_pf_have_xmm:
    lea r8, [rbp-64]        # output buffer start
    mov r9, r8             # write cursor

    # Check negative
    pxor xmm1, xmm1
    ucomisd xmm1, xmm0
    jbe .L_pf_non_neg
    # Prepend "-"
    mov BYTE PTR [r9], '-'
    inc r9
    # Negate
    pxor xmm1, xmm1
    subsd xmm1, [rbp-8]
    movsd [rbp-8], xmm1
    movsd xmm0, xmm1

.L_pf_non_neg:
    # Int part
    cvttsd2si rax, xmm0
    mov [rbp-16], rax
    
    # Store int digits backwards on stack
    lea rcx, [rbp-40]
    lea r10, [rbp-40]       # upper limit
    mov rbx, 10
    cmp rax, 0
    jne .L_pf_int_loop
    mov BYTE PTR [r9], '0'
    inc r9
    jmp .L_pf_int_done
.L_pf_int_loop:
    xor rdx, rdx
    div rbx
    add dl, '0'
    mov [rcx], dl
    dec rcx
    cmp rax, 0
    jne .L_pf_int_loop
    # Copy int digits to buffer
    inc rcx
.L_pf_copy_int:
    cmp rcx, r10
    ja .L_pf_int_done
    mov dl, [rcx]
    mov [r9], dl
    inc r9
    inc rcx
    jmp .L_pf_copy_int

.L_pf_int_done:
    # Decimal point
    mov BYTE PTR [r9], '.'
    inc r9

    # Fraction: xmm0 - int(rax)
    mov rax, [rbp-16]
    cvtsi2sd xmm1, rax
    movsd xmm0, [rbp-8]
    subsd xmm0, xmm1

    # 6 digits
    mov QWORD PTR [rbp-24], 6
.L_pf_frac_loop:
    mov rax, 10
    cvtsi2sd xmm1, rax
    mulsd xmm0, xmm1
    cvttsd2si rax, xmm0
    cmp rax, 9
    jle .L_pf_d_ok1
    mov rax, 9
.L_pf_d_ok1:
    cmp rax, 0
    jge .L_pf_d_ok2
    xor rax, rax
.L_pf_d_ok2:
    add al, '0'
    mov [r9], al
    inc r9
    sub al, '0'
    movzx rax, al
    cvtsi2sd xmm1, rax
    subsd xmm0, xmm1
    dec QWORD PTR [rbp-24]
    jnz .L_pf_frac_loop

    # Newline
    mov BYTE PTR [r9], 10
    inc r9

    # Write out via __rubix_sys_write
    mov rdi, 1
    mov rsi, r8
    mov rdx, r9
    sub rdx, r8
    call __rubix_sys_write

    mov rsp, rbp
    pop rbp
    ret

# --- Memory Allocation (16-Byte Length-Prefixed Arena Sub-Allocator + Mmap Fallback) ---
# Header layout before returned pointer `p`:
#   [p - 16]: total allocated byte size (including 16-byte header)
#   [p - 8]:  element capacity = (requested_bytes + 7) >> 3  (used by bounds checker)

__rubix_alloc:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13

    mov r12, rdi            # requested size in bytes
    cmp r12, 0
    jg .L_alloc_pos_req
    xor r12, r12
    xor r13, r13            # 0 elements
    jmp .L_alloc_calc_total
.L_alloc_pos_req:
    mov r13, r12
    add r13, 7
    shr r13, 3              # elem_capacity = ceil(requested_bytes / 8)

.L_alloc_calc_total:
    # Align payload size to 16 bytes, then add 16-byte header
    add r12, 15
    and r12, -16
    add r12, 16             # total bytes including [total_size, elem_capacity] header

    # If total size > 32KB (32768), do a direct mmap
    cmp r12, 32768
    jg .L_alloc_direct_mmap

    # Small allocation: check current bump arena
    mov rax, [rubix_arena_ptr]
    test rax, rax
    jz .L_alloc_new_arena_chunk

    mov rcx, rax
    add rcx, r12            # potential new arena ptr
    cmp rcx, [rubix_arena_end]
    jg .L_alloc_new_arena_chunk

    # Fits in current arena block
    mov [rubix_arena_ptr], rcx
    mov [rax], r12          # [p - 16] = total_size
    mov [rax + 8], r13      # [p - 8]  = elem_capacity
    add rax, 16
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

.L_alloc_new_arena_chunk:
    # Request a 64KB block (65536 bytes) from OS
    mov rdi, 65536
    call __rubix_sys_mmap
    cmp rax, -1
    je .L_alloc_failed
    test rax, rax
    jz .L_alloc_failed

    # New block base is in rax
    mov rbx, rax
    add rax, r12            # current arena ptr = base + total_size
    mov [rubix_arena_ptr], rax
    add rbx, 65536          # arena end = base + 65536
    mov [rubix_arena_end], rbx

    sub rax, r12            # base pointer
    mov [rax], r12          # [p - 16] = total_size
    mov [rax + 8], r13      # [p - 8]  = elem_capacity
    add rax, 16
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

.L_alloc_direct_mmap:
    mov rdi, r12
    call __rubix_sys_mmap
    cmp rax, -1
    je .L_alloc_failed
    test rax, rax
    jz .L_alloc_failed
    mov [rax], r12          # [p - 16] = total_size
    mov [rax + 8], r13      # [p - 8]  = elem_capacity
    add rax, 16
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

.L_alloc_failed:
    xor rax, rax
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

__rubix_free:
    # rdi: ptr, rsi: size
    test rdi, rdi
    jz .L_free_done
    mov rsi, [rdi - 16]     # total allocated bytes including 16-byte header
    cmp rsi, 32768
    jle .L_free_done        # Arena sub-allocations are retained in the block
    sub rdi, 16
    jmp __rubix_sys_munmap
.L_free_done:
    xor rax, rax
    ret

# --- CLI Arguments ---

argc:
    mov rax, [__rubix_argc]
    ret

argv:
    mov rax, [__rubix_argv]
    test rax, rax
    jz .L_argv_empty
    cmp rdi, 0
    jl .L_argv_empty
    cmp rdi, [__rubix_argc]
    jge .L_argv_empty
    mov rax, [rax + rdi * 8]
    ret
.L_argv_empty:
    xor rax, rax
    ret

# --- Standard Library: BSD Sockets (Linux & macOS) ---

socket:
    push rbp
    mov rbp, rsp
    cmp QWORD PTR [rubix_host_os], 3
    je .L_sock_mac
    mov rax, 41                 # Linux sys_socket
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_sock_mac:
    mov rax, 0x2000061          # Darwin sys_socket
    syscall
    mov rsp, rbp
    pop rbp
    ret

connect:
    push rbp
    mov rbp, rsp
    cmp QWORD PTR [rubix_host_os], 3
    je .L_conn_mac
    mov rax, 42                 # Linux sys_connect
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_conn_mac:
    mov rax, 0x2000062          # Darwin sys_connect
    syscall
    mov rsp, rbp
    pop rbp
    ret

accept:
    push rbp
    mov rbp, rsp
    cmp QWORD PTR [rubix_host_os], 3
    je .L_acc_mac
    mov rax, 43                 # Linux sys_accept
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_acc_mac:
    mov rax, 0x200001e          # Darwin sys_accept
    syscall
    mov rsp, rbp
    pop rbp
    ret

send:
    # send(fd: rdi, buf: rsi, len: rdx, flags: rcx) -> sendto(..., NULL, 0)
    push rbp
    mov rbp, rsp
    mov r10, rcx
    xor r8, r8
    xor r9, r9
    cmp QWORD PTR [rubix_host_os], 3
    je .L_send_mac
    mov rax, 44                 # Linux sys_sendto
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_send_mac:
    mov rax, 0x2000085          # Darwin sys_sendto
    syscall
    mov rsp, rbp
    pop rbp
    ret

recv:
    # recv(fd: rdi, buf: rsi, len: rdx, flags: rcx) -> recvfrom(..., NULL, NULL)
    push rbp
    mov rbp, rsp
    mov r10, rcx
    xor r8, r8
    xor r9, r9
    cmp QWORD PTR [rubix_host_os], 3
    je .L_recv_mac
    mov rax, 45                 # Linux sys_recvfrom
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_recv_mac:
    mov rax, 0x200001d          # Darwin sys_recvfrom
    syscall
    mov rsp, rbp
    pop rbp
    ret

bind:
    push rbp
    mov rbp, rsp
    cmp QWORD PTR [rubix_host_os], 3
    je .L_bind_mac
    mov rax, 49                 # Linux sys_bind
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_bind_mac:
    mov rax, 0x2000068          # Darwin sys_bind
    syscall
    mov rsp, rbp
    pop rbp
    ret

listen:
    push rbp
    mov rbp, rsp
    cmp QWORD PTR [rubix_host_os], 3
    je .L_listen_mac
    mov rax, 50                 # Linux sys_listen
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_listen_mac:
    mov rax, 0x200006a          # Darwin sys_listen
    syscall
    mov rsp, rbp
    pop rbp
    ret

setsockopt_reuseaddr:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov DWORD PTR [rbp - 8], 1
    cmp QWORD PTR [rubix_host_os], 3
    je .L_sso_mac
    mov rsi, 1                  # SOL_SOCKET (Linux)
    mov rdx, 2                  # SO_REUSEADDR (Linux)
    lea r10, [rbp - 8]
    mov r8, 4
    mov rax, 54                 # Linux sys_setsockopt
    syscall
    mov rsp, rbp
    pop rbp
    ret
.L_sso_mac:
    mov rsi, 0xffff             # SOL_SOCKET (Darwin)
    mov rdx, 0x0004             # SO_REUSEADDR (Darwin)
    lea r10, [rbp - 8]
    mov r8, 4
    mov rax, 0x2000069          # Darwin sys_setsockopt
    syscall
    mov rsp, rbp
    pop rbp
    ret

# sockaddr_in(port: int, ip_host_u32: int) -> heap ptr to 16-byte struct sockaddr_in
sockaddr_in:
    push rbp
    mov rbp, rsp
    push r12
    push r13
    mov r12, rdi                # port (host byte order)
    mov r13, rsi                # ipv4 (host byte order, e.g. 0x7f000001 = 2130706433)
    mov rdi, 16
    call __rubix_alloc
    mov QWORD PTR [rax], 0
    mov QWORD PTR [rax + 8], 0
    cmp QWORD PTR [rubix_host_os], 3
    je .L_sin_mac
    mov BYTE PTR [rax], 2       # AF_INET = 2 (little-endian u16)
    jmp .L_sin_port
.L_sin_mac:
    mov BYTE PTR [rax], 16      # sin_len = 16
    mov BYTE PTR [rax + 1], 2   # sin_family = AF_INET
.L_sin_port:
    # htons(r12) -> [rax + 2], [rax + 3]
    mov rcx, r12
    shr rcx, 8
    mov [rax + 2], cl
    mov rcx, r12
    mov [rax + 3], cl
    # htonl(r13) -> [rax + 4..7]
    mov rcx, r13
    shr rcx, 24
    mov [rax + 4], cl
    mov rcx, r13
    shr rcx, 16
    mov [rax + 5], cl
    mov rcx, r13
    shr rcx, 8
    mov [rax + 6], cl
    mov rcx, r13
    mov [rax + 7], cl
    pop r13
    pop r12
    mov rsp, rbp
    pop rbp
    ret

# --- Standard Library: File I/O ---

file_open:
    jmp __rubix_sys_open

file_read:
    jmp __rubix_sys_read

file_write:
    jmp __rubix_sys_write

file_close:
    jmp __rubix_sys_close

# --- Standard Library: Strings ---

str_len:
    xor rax, rax
.L_r_sl_loop:
    cmp BYTE PTR [rdi + rax], 0
    je .L_r_sl_done
    inc rax
    jmp .L_r_sl_loop
.L_r_sl_done:
    ret

str_cmp:
    xor rcx, rcx
.L_r_sc_loop:
    movzx rax, BYTE PTR [rdi + rcx]
    movzx rdx, BYTE PTR [rsi + rcx]
    cmp rax, rdx
    jne .L_r_sc_diff
    cmp rax, 0
    je .L_r_sc_eq
    inc rcx
    jmp .L_r_sc_loop
.L_r_sc_diff:
    sub rax, rdx
    ret
.L_r_sc_eq:
    xor rax, rax
    ret

str_copy:
    mov rax, rdi
    xor rcx, rcx
.L_r_scpy_loop:
    mov dl, BYTE PTR [rsi + rcx]
    mov BYTE PTR [rdi + rcx], dl
    cmp dl, 0
    je .L_r_scpy_done
    inc rcx
    jmp .L_r_scpy_loop
.L_r_scpy_done:
    ret

str_cat:
    mov rax, rdi
.L_r_scat_find:
    cmp BYTE PTR [rdi], 0
    je .L_r_scat_copy
    inc rdi
    jmp .L_r_scat_find
.L_r_scat_copy:
    xor rcx, rcx
.L_r_scat_loop:
    mov dl, BYTE PTR [rsi + rcx]
    mov BYTE PTR [rdi + rcx], dl
    cmp dl, 0
    je .L_r_scat_done
    inc rcx
    jmp .L_r_scat_loop
.L_r_scat_done:
    ret

puts:
    push rbp
    mov rbp, rsp
    push rdi
    call str_len
    mov rdx, rax
    pop rsi
    mov rdi, 1
    call __rubix_sys_write
    mov rsp, rbp
    pop rbp
    ret

# --- Standard Library: Math ---

math_abs:
    mov rax, rdi
    cmp rax, 0
    jge .L_r_ma_done
    neg rax
.L_r_ma_done:
    ret

math_min:
    mov rax, rdi
    cmp rax, rsi
    jle .L_r_mmin_done
    mov rax, rsi
.L_r_mmin_done:
    ret

math_max:
    mov rax, rdi
    cmp rax, rsi
    jge .L_r_mmax_done
    mov rax, rsi
.L_r_mmax_done:
    ret

math_pow:
    cmp rsi, 0
    jl .L_r_pow_zero
    je .L_r_pow_one
    mov rax, 1
    mov rcx, rsi
.L_r_pow_loop:
    cmp rcx, 0
    jle .L_r_pow_done
    imul rax, rdi
    dec rcx
    jmp .L_r_pow_loop
.L_r_pow_zero:
    xor rax, rax
    ret
.L_r_pow_one:
    mov rax, 1
    ret
.L_r_pow_done:
    ret

math_sqrt:
    mov rcx, rdi
    cmp rcx, 0
    jle .L_r_sqrt_zero
    cmp rcx, 1
    je .L_r_sqrt_one
    mov r8, 1
    mov r9, rcx
    xor rax, rax
.L_r_sqrt_loop:
    cmp r8, r9
    jg .L_r_sqrt_done
    mov r10, r8
    add r10, r9
    shr r10, 1
    mov r11, r10
    imul r11, r10
    cmp r11, rcx
    je .L_r_sqrt_exact
    jl .L_r_sqrt_less
    lea r9, [r10 - 1]
    jmp .L_r_sqrt_loop
.L_r_sqrt_less:
    mov rax, r10
    lea r8, [r10 + 1]
    jmp .L_r_sqrt_loop
.L_r_sqrt_exact:
    mov rax, r10
    ret
.L_r_sqrt_zero:
    xor rax, rax
    ret
.L_r_sqrt_one:
    mov rax, 1
    ret
.L_r_sqrt_done:
    ret

# --- Standard Library: Floating-point Math (f64 / double) ---

float_add:
fadd:
    movq xmm0, rdi
    movq xmm1, rsi
    addsd xmm0, xmm1
    movq rax, xmm0
    ret

float_sub:
fsub:
    movq xmm0, rdi
    movq xmm1, rsi
    subsd xmm0, xmm1
    movq rax, xmm0
    ret

float_mul:
fmul:
    movq xmm0, rdi
    movq xmm1, rsi
    mulsd xmm0, xmm1
    movq rax, xmm0
    ret

float_div:
fdiv:
    movq xmm0, rdi
    movq xmm1, rsi
    divsd xmm0, xmm1
    movq rax, xmm0
    ret

float_to_int:
    movq xmm0, rdi
    cvttsd2si rax, xmm0
    ret

int_to_float:
    cvtsi2sd xmm0, rdi
    movq rax, xmm0
    ret

# --- Runtime Guards ---


# --- Byte & Word Memory Primitives ---
# mem_get_u8(base_ptr: int, offset: int) -> int
mem_get_u8:
    movzx rax, BYTE PTR [rdi + rsi]
    ret

# mem_set_u8(base_ptr: int, offset: int, val: int)
mem_set_u8:
    mov [rdi + rsi], dl
    ret

# mem_get_u32(base_ptr: int, offset: int) -> int
mem_get_u32:
    mov eax, DWORD PTR [rdi + rsi]
    ret

# mem_set_u32(base_ptr: int, offset: int, val: int)
mem_set_u32:
    mov [rdi + rsi], edx
    ret

# mem_get_u64(base_ptr: int, offset: int) -> int
mem_get_u64:
    mov rax, QWORD PTR [rdi + rsi]
    ret

# mem_set_u64(base_ptr: int, offset: int, val: int)
mem_set_u64:
    mov [rdi + rsi], rdx
    ret

__rubix_div_zero_error:
    lea rdi, [.L_msg_div_zero]
    mov rsi, 39
    call __rubix_print_str
    mov rdi, 1
    jmp __rubix_sys_exit

__rubix_overflow_error:
    lea rdi, [.L_msg_overflow]
    mov rsi, 38
    call __rubix_print_str
    mov rdi, 1
    jmp __rubix_sys_exit

__rubix_bounds_error:
    lea rdi, [.L_msg_bounds]
    mov rsi, 41
    call __rubix_print_str
    mov rdi, 1
    jmp __rubix_sys_exit

.L_fcmp_unordered:
    xor rax, rax
    ret

.section .rodata
.L_msg_div_zero:
    .string "Rubix Runtime Error: division by zero\n"
.L_msg_overflow:
    .string "Rubix Runtime Error: integer overflow\n"
.L_msg_bounds:
    .string "Rubix Runtime Error: index out of bounds\n"
str_win_GetStdHandle: .string "GetStdHandle\0"
str_win_WriteFile:    .string "WriteFile\0"
str_win_ReadFile:     .string "ReadFile\0"
str_win_VirtualAlloc: .string "VirtualAlloc\0"
str_win_VirtualFree:  .string "VirtualFree\0"
str_win_ExitProcess:  .string "ExitProcess\0"
str_win_CreateFileA:  .string "CreateFileA\0"
str_win_CloseHandle:  .string "CloseHandle\0"

.data
.align 8
.globl rubix_host_os
rubix_host_os:        .quad 1

.bss
.align 8
__rubix_argc:         .quad 0
__rubix_argv:         .quad 0
win_stdout_handle:    .quad 0
win_kernel32_base:    .quad 0
win_addr_functions:   .quad 0
win_addr_names:       .quad 0
win_addr_ordinals:    .quad 0
win_num_names:        .quad 0
win_fn_GetStdHandle:  .quad 0
win_fn_WriteFile:     .quad 0
win_fn_ReadFile:      .quad 0
win_fn_VirtualAlloc:  .quad 0
win_fn_VirtualFree:   .quad 0
win_fn_ExitProcess:   .quad 0
win_fn_CreateFileA:   .quad 0
win_fn_CloseHandle:   .quad 0
rubix_arena_ptr:      .quad 0
rubix_arena_end:      .quad 0

# ==============================================================================
# ARM64 (AArch64) Runtime Note:
# When targeting `-t arm64`, AArch64 Linux runtime equivalents of all functions
# above (using X0-X7 args, X8 syscall IDs: read=63, write=64, openat=56,
# close=57, exit=93, munmap=215, mmap=222, socket=198..208, and SVC #0) are
# emitted directly as native 32-bit AArch64 machine code by src/arm64_runtime.s
# (reference AArch64 source in lib/runtime_arm64.s).
# ==============================================================================
