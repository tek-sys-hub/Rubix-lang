# ==============================================================================
# ELF64 Writer - Built-in Linker for Rubix
# Writes complete ELF64 executable directly, replacing external `ld`
# ==============================================================================
.intel_syntax noprefix

.text

# ------------------------------------------------------------
# elf64_write(rdi: out_buf, rsi: code_ptr, rdx: code_len,
#             rcx: rodata_ptr, r8: rodata_len, r9: entry_offset)
# Writes complete ELF64 executable to out_buf buffer
# Returns rax = total file size
# ------------------------------------------------------------
elf64_write:
    push rbp
    mov rbp, rsp
    push rax
    push rbx
    push rcx
    push rdx
    push rsi
    push r8
    push r9
    push r10
    push r11
    push r12
    push r13
    push r14
    push r15

    # Save arguments
    mov r12, rdi                # r12 = output buffer
    mov r13, rsi                # r13 = code_ptr
    mov r14, rdx                # r14 = code_len
    mov r15, rcx                # r15 = rodata_ptr
    mov r8, r8                  # r8 = rodata_len
    mov r9, r9                  # r9 = entry_offset

    # Calculate layout
    # ELF header: 64 bytes (offset 0)
    # Program header: 56 bytes (offset 64)
    # Code starts at offset 176 (0xB0)
    mov rax, 176                # code file offset
    add rax, r14                # + code_len
    mov rcx, rax                # rodata file offset
    add rax, r8                 # + rodata_len
    mov rdx, rax                # total size (unaligned)
    add rdx, 15
    and rdx, -16
    mov r10, rdx                # r10 = total file size

    # ------------------------------------------------------------
    # Write ELF Header (64 bytes) at offset 0
    # ------------------------------------------------------------
    mov rdi, r12

    # e_ident magic
    mov BYTE PTR [rdi], 0x7F
    mov BYTE PTR [rdi + 1], 0x45
    mov BYTE PTR [rdi + 2], 0x4C
    mov BYTE PTR [rdi + 3], 0x46
    mov BYTE PTR [rdi + 4], 2   # ELFCLASS64
    mov BYTE PTR [rdi + 5], 1   # ELFDATA2LSB
    mov BYTE PTR [rdi + 6], 1   # EV_CURRENT
    mov BYTE PTR [rdi + 7], 0   # ABI: System V
    mov QWORD PTR [rdi + 8], 0  # pad e_ident[8..15]

    # e_type = ET_EXEC (2)
    mov WORD PTR [rdi + 16], 2
    # e_machine = EM_X86_64 (62)
    mov WORD PTR [rdi + 18], 62
    # e_version = 1
    mov DWORD PTR [rdi + 20], 1
    # e_entry = 0x400000 + entry_offset
    mov rax, 0x400000
    add rax, r9
    mov QWORD PTR [rdi + 24], rax
    # e_phoff = 64
    mov QWORD PTR [rdi + 32], 64
    # e_shoff = 0
    mov QWORD PTR [rdi + 40], 0
    # e_flags = 0 (offset 48)
    mov DWORD PTR [rdi + 48], 0
    # e_ehsize = 64 (offset 52)
    mov WORD PTR [rdi + 52], 64
    # e_phentsize = 56 (offset 54)
    mov WORD PTR [rdi + 54], 56
    # e_phnum = 1 (offset 56)
    mov WORD PTR [rdi + 56], 1
    # e_shentsize = 0 (offset 58)
    mov WORD PTR [rdi + 58], 0
    # e_shnum = 0 (offset 60)
    mov WORD PTR [rdi + 60], 0
    # e_shstrndx = 0 (offset 62)
    mov WORD PTR [rdi + 62], 0

    # ------------------------------------------------------------
    # Write Program Header (56 bytes) at offset 64
    # ------------------------------------------------------------
    mov rdi, r12
    add rdi, 64

    # p_type = PT_LOAD (1)
    mov DWORD PTR [rdi], 1
    # p_flags = PF_R | PF_W | PF_X (7)
    mov DWORD PTR [rdi + 4], 7
    # p_offset = 0 (file starts at virtual address 0x400000)
    mov QWORD PTR [rdi + 8], 0
    # p_vaddr = 0x400000
    mov QWORD PTR [rdi + 16], 0x400000
    # p_paddr = 0x400000
    mov QWORD PTR [rdi + 24], 0x400000
    # p_filesz = total size
    mov rax, r10
    mov QWORD PTR [rdi + 32], rax
    # p_memsz = same
    mov QWORD PTR [rdi + 40], rax
    # p_align = 0x1000
    mov QWORD PTR [rdi + 48], 4096

    # ------------------------------------------------------------
    # Copy code (.text) to offset 176
    # ------------------------------------------------------------
    mov rdi, r12
    add rdi, 176                # dest = output + 176
    mov rsi, r13                # src = code_ptr
    mov rdx, r14                # len = code_len
    call memcpy_simple

    # ------------------------------------------------------------
    # Copy .rodata after code
    # ------------------------------------------------------------
    mov rdi, r12
    add rdi, 176                # dest base
    add rdi, r14                # + code_len
    mov rsi, r15                # src = rodata_ptr
    mov rdx, r8                 # len = rodata_len
    call memcpy_simple

    # Return total file size
    mov QWORD PTR [elf_ret_val], r10    # save return value in memory

    pop r15
    pop r14
    pop r13
    pop r12
    pop r11
    pop r10
    pop r9
    pop r8
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    pop rax
    mov rax, QWORD PTR [elf_ret_val]    # restore return value
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------
# memcpy_simple(rdi: dst, rsi: src, rdx: len)
# ------------------------------------------------------------
memcpy_simple:
    push rbp
    mov rbp, rsp
    push rcx
    push r8
    push r10

    mov rcx, rdx
    xor r8, r8
.L_memcpy_loop:
    cmp r8, rcx
    je .L_memcpy_done
    mov r10b, [rsi + r8]
    mov [rdi + r8], r10b
    inc r8
    jmp .L_memcpy_loop
.L_memcpy_done:
    pop r10
    pop r8
    pop rcx
    mov rsp, rbp
    pop rbp
    ret

.data
msg_err_emit_overflow:   .string "Output assembly buffer overflow (internal assembler)"

.bss
elf_ret_val:             .quad 0
