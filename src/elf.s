# ==============================================================================
# Rubix Native Multi-OS Linker & Binary Writers (Zero External Dependencies)
# Supports:
#   1. Linux ELF64 Executable      (elf64_write_linked)
#   2. Windows PE32+ x86-64 (.exe) (pe64_write_linked)
#   3. macOS Mach-O 64-bit x86-64  (macho64_write_linked)
#   4. ELF64 Relocatable Object .o (elf64_obj_write & elf64_obj_load)
# ==============================================================================
.intel_syntax noprefix

.text

# ------------------------------------------------------------------------------
# memset_zero(rdi: dst, rsi: len)
# ------------------------------------------------------------------------------
memset_zero:
    test rsi, rsi
    jle .Lbw_mz_done
    push rdi
    push rcx
    push rax
    mov rcx, rsi
    xor eax, eax
    cld
    rep stosb
    pop rax
    pop rcx
    pop rdi
.Lbw_mz_done:
    ret

# ------------------------------------------------------------------------------
# memcpy_simple(rdi: dst, rsi: src, rdx: len)
# ------------------------------------------------------------------------------
.globl memcpy_simple
memcpy_simple:
    test rdx, rdx
    jle .Lbw_mc_done
    push rdi
    push rsi
    push rcx
    mov rcx, rdx
    cld
    rep movsb
    pop rcx
    pop rsi
    pop rdi
.Lbw_mc_done:
    ret

# ------------------------------------------------------------------------------
# 1. Linux ELF64 Executable Writer: elf64_write_linked(rdi: out_buf) -> rax: size
#    Base VA = 0x400000, Code Offset = 0xB0 (176)
# ------------------------------------------------------------------------------
.globl elf64_write_linked
elf64_write_linked:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi                # out_buf

    mov r13, [asm_text_len]
    add r13, 15
    and r13, -16                # aligned text_len

    mov r14, [asm_data_len]
    add r14, 15
    and r14, -16                # aligned data_len

    mov r15, [asm_bss_len]
    add r15, 15
    and r15, -16                # aligned bss_len

    # Virtual addresses
    # text_va = 0x4000B0
    # data_va = 0x4000B0 + r13
    # bss_va  = data_va + r14
    mov rdi, 0x4000B0
    lea rsi, [rdi + r13]
    lea rdx, [rsi + r14]
    call ba_resolve_relocs

    # Find _start entry vaddr
    lea rdi, [bw_str_start_linux]
    mov rsi, 6
    mov rdx, 0x4000B0
    lea rcx, [rdx + r13]
    lea r8, [rcx + r14]
    call ba_find_sym_vaddr
    cmp rax, -1
    jne .Lbw_elf_got_entry
    # Fallback to "main" or 0x4000B0
    lea rdi, [bw_str_main]
    mov rsi, 4
    mov rdx, 0x4000B0
    lea rcx, [rdx + r13]
    lea r8, [rcx + r14]
    call ba_find_sym_vaddr
    cmp rax, -1
    jne .Lbw_elf_got_entry
    mov rax, 0x4000B0
.Lbw_elf_got_entry:
    mov rbx, rax                # e_entry

    # Zero header area (176 bytes)
    mov rdi, r12
    mov rsi, 176
    call memset_zero

    # ELF64 Header (64 bytes)
    mov DWORD PTR [r12 + 0], 0x464C457F # "\x7FELF"
    mov BYTE PTR  [r12 + 4], 2          # ELFCLASS64
    mov BYTE PTR  [r12 + 5], 1          # ELFDATA2LSB
    mov BYTE PTR  [r12 + 6], 1          # EV_CURRENT
    mov WORD PTR  [r12 + 16], 2         # ET_EXEC
    mov WORD PTR  [r12 + 18], 62        # EM_X86_64
    mov DWORD PTR [r12 + 20], 1         # EV_CURRENT
    mov QWORD PTR [r12 + 24], rbx       # e_entry
    mov QWORD PTR [r12 + 32], 64        # e_phoff
    mov WORD PTR  [r12 + 52], 64        # e_ehsize
    mov WORD PTR  [r12 + 54], 56        # e_phentsize
    mov WORD PTR  [r12 + 56], 1         # e_phnum

    # Program Header PT_LOAD at +64
    lea rax, [r13 + r14 + 176]          # p_filesz
    lea rcx, [rax + r15]                # p_memsz
    mov DWORD PTR [r12 + 64 + 0], 1     # PT_LOAD
    mov DWORD PTR [r12 + 64 + 4], 7     # PF_R | PF_W | PF_X
    mov QWORD PTR [r12 + 64 + 8], 0     # p_offset
    mov QWORD PTR [r12 + 64 + 16], 0x400000 # p_vaddr
    mov QWORD PTR [r12 + 64 + 24], 0x400000 # p_paddr
    mov QWORD PTR [r12 + 64 + 32], rax  # p_filesz
    mov QWORD PTR [r12 + 64 + 40], rcx  # p_memsz
    mov QWORD PTR [r12 + 64 + 48], 4096 # p_align

    # Zero file body region and copy .text & .data
    push rax
    lea rdi, [r12 + 176]
    lea rsi, [r13 + r14]
    call memset_zero

    lea rdi, [r12 + 176]
    lea rsi, [asm_text_buf]
    mov rdx, [asm_text_len]
    call memcpy_simple

    lea rdi, [r12 + 176 + r13]
    lea rsi, [asm_data_buf]
    mov rdx, [asm_data_len]
    call memcpy_simple
    pop rax                     # total file size

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# Legacy compatibility wrapper: elf64_write
.globl elf64_write
elf64_write:
    jmp elf64_write_linked

# ------------------------------------------------------------------------------
# 4. Linux ELF64 Executable Writer for AArch64: arm64_elf64_write_linked(rdi: out_buf) -> rax: size
#    Same ELF64 structure as x86-64, but e_machine = EM_AARCH64 (183)
# ------------------------------------------------------------------------------
.globl arm64_elf64_write_linked
arm64_elf64_write_linked:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi                # out_buf

    mov r13, [asm_text_len]
    add r13, 15
    and r13, -16                # aligned text_len

    mov r14, [asm_data_len]
    add r14, 15
    and r14, -16                # aligned data_len

    mov r15, [asm_bss_len]
    add r15, 15
    and r15, -16                # aligned bss_len

    # Virtual addresses
    # text_va = 0x4000B0
    # data_va = 0x4000B0 + r13
    # bss_va  = data_va + r14
    mov rdi, 0x4000B0
    lea rsi, [rdi + r13]
    lea rdx, [rsi + r14]
    call a64_resolve_relocs

    # Find _start entry vaddr
    lea rdi, [bw_str_start_linux]
    mov rsi, 6
    mov rdx, 0x4000B0
    lea rcx, [rdx + r13]
    lea r8, [rcx + r14]
    call ba_find_sym_vaddr
    cmp rax, -1
    jne .Lbw_a64_elf_got_entry
    # Fallback to "main" or 0x4000B0
    lea rdi, [bw_str_main]
    mov rsi, 4
    mov rdx, 0x4000B0
    lea rcx, [rdx + r13]
    lea r8, [rcx + r14]
    call ba_find_sym_vaddr
    cmp rax, -1
    jne .Lbw_a64_elf_got_entry
    mov rax, 0x4000B0
.Lbw_a64_elf_got_entry:
    mov rbx, rax                # e_entry

    # Zero header area (176 bytes)
    mov rdi, r12
    mov rsi, 176
    call memset_zero

    # ELF64 Header (64 bytes)
    mov DWORD PTR [r12 + 0], 0x464C457F # "\x7FELF"
    mov BYTE PTR  [r12 + 4], 2          # ELFCLASS64
    mov BYTE PTR  [r12 + 5], 1          # ELFDATA2LSB
    mov BYTE PTR  [r12 + 6], 1          # EV_CURRENT
    mov WORD PTR  [r12 + 16], 2         # ET_EXEC
    mov WORD PTR  [r12 + 18], 183       # EM_AARCH64
    mov DWORD PTR [r12 + 20], 1         # EV_CURRENT
    mov QWORD PTR [r12 + 24], rbx       # e_entry
    mov QWORD PTR [r12 + 32], 64        # e_phoff
    mov WORD PTR  [r12 + 52], 64        # e_ehsize
    mov WORD PTR  [r12 + 54], 56        # e_phentsize
    mov WORD PTR  [r12 + 56], 1         # e_phnum

    # Program Header PT_LOAD at +64
    lea rax, [r13 + r14 + 176]          # p_filesz
    lea rcx, [rax + r15]                # p_memsz
    mov DWORD PTR [r12 + 64 + 0], 1     # PT_LOAD
    mov DWORD PTR [r12 + 64 + 4], 7     # PF_R | PF_W | PF_X
    mov QWORD PTR [r12 + 64 + 8], 0     # p_offset
    mov QWORD PTR [r12 + 64 + 16], 0x400000 # p_vaddr
    mov QWORD PTR [r12 + 64 + 24], 0x400000 # p_paddr
    mov QWORD PTR [r12 + 64 + 32], rax  # p_filesz
    mov QWORD PTR [r12 + 64 + 40], rcx  # p_memsz
    mov QWORD PTR [r12 + 64 + 48], 4096 # p_align

    # Zero file body region and copy .text & .data
    push rax
    lea rdi, [r12 + 176]
    lea rsi, [r13 + r14]
    call memset_zero

    lea rdi, [r12 + 176]
    lea rsi, [asm_text_buf]
    mov rdx, [asm_text_len]
    call memcpy_simple

    lea rdi, [r12 + 176 + r13]
    lea rsi, [asm_data_buf]
    mov rdx, [asm_data_len]
    call memcpy_simple
    pop rax                     # total file size

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------------------------
# 2. Windows PE32+ Executable Writer: pe64_write_linked(rdi: out_buf) -> rax: size
#    ImageBase = 0x400000, .text RVA = 0x1000, FileAlignment = 0x200
# ------------------------------------------------------------------------------
.globl pe64_write_linked
pe64_write_linked:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48

    mov r12, rdi                # out_buf

    # Compute sizes & RVAs
    mov rax, [asm_text_len]
    test rax, rax
    jnz .Lbw_pe_tnz
    mov rax, 16
.Lbw_pe_tnz:
    mov [rbp - 48], rax         # text_vsize
    mov rcx, rax
    add rcx, 511
    and rcx, -512
    mov r13, rcx                # text_raw_size (multiple of 0x200)

    mov rdx, rax
    add rdx, 4095
    and rdx, -4096              # text_sec_vsize (multiple of 0x1000)
    lea r14, [rdx + 0x1000]     # data_rva

    mov rax, [asm_data_len]
    add rax, 15
    and rax, -16
    mov [rbp - 56], rax         # aligned16(data_len)
    mov rcx, rax
    test rcx, rcx
    jnz .Lbw_pe_dnz
    mov rcx, 16
.Lbw_pe_dnz:
    add rcx, 511
    and rcx, -512
    mov r15, rcx                # data_raw_size (multiple of 0x200)

    # Resolve relocations:
    # text_va = 0x401000
    # data_va = 0x400000 + data_rva
    # bss_va  = data_va + aligned16(data_len)
    mov rdi, 0x401000
    lea rsi, [r14 + 0x400000]
    mov rdx, rsi
    add rdx, [rbp - 56]
    call ba_resolve_relocs

    # Lookup _start_windows
    lea rdi, [bw_str_start_win]
    mov rsi, 14
    mov rdx, 0x401000
    lea rcx, [r14 + 0x400000]
    mov r8, rcx
    add r8, [rbp - 56]
    call ba_find_sym_vaddr
    cmp rax, -1
    jne .Lbw_pe_got_ep
    mov rax, 0x401000
.Lbw_pe_got_ep:
    sub rax, 0x400000           # entry RVA
    mov rbx, rax

    # Total file size = 0x200 + text_raw_size + data_raw_size
    lea rax, [r13 + r15 + 0x200]
    mov [rbp - 64], rax
    mov rdi, r12
    mov rsi, rax
    call memset_zero

    # DOS Header at +0
    mov WORD PTR  [r12 + 0], 0x5A4D     # "MZ"
    mov DWORD PTR [r12 + 0x3C], 0x40    # e_lfanew = 0x40

    # PE Signature at +0x40
    mov DWORD PTR [r12 + 0x40], 0x00004550 # "PE\0\0"

    # COFF File Header at +0x44 (20 bytes)
    mov WORD PTR  [r12 + 0x44], 0x8664  # IMAGE_FILE_MACHINE_AMD64
    mov WORD PTR  [r12 + 0x46], 2       # NumberOfSections = 2
    mov WORD PTR  [r12 + 0x54], 240     # SizeOfOptionalHeader = 0xF0
    mov WORD PTR  [r12 + 0x56], 0x0022  # EXECUTABLE_IMAGE | LARGE_ADDRESS_AWARE

    # Optional Header PE32+ at +0x58 (240 bytes -> ends at 0x148)
    mov WORD PTR  [r12 + 0x58 + 0],  0x020B     # PE32+ Magic
    mov BYTE PTR  [r12 + 0x58 + 2],  1          # MajorLinkerVersion
    mov DWORD PTR [r12 + 0x58 + 4],  r13d       # SizeOfCode
    mov DWORD PTR [r12 + 0x58 + 8],  r15d       # SizeOfInitializedData
    mov rax, [asm_bss_len]
    mov DWORD PTR [r12 + 0x58 + 12], eax        # SizeOfUninitializedData
    mov DWORD PTR [r12 + 0x58 + 16], ebx        # AddressOfEntryPoint
    mov DWORD PTR [r12 + 0x58 + 20], 0x1000     # BaseOfCode
    mov QWORD PTR [r12 + 0x58 + 24], 0x400000   # ImageBase
    mov DWORD PTR [r12 + 0x58 + 32], 0x1000     # SectionAlignment
    mov DWORD PTR [r12 + 0x58 + 36], 0x200      # FileAlignment
    mov WORD PTR  [r12 + 0x58 + 40], 6          # MajorOperatingSystemVersion
    mov WORD PTR  [r12 + 0x58 + 48], 6          # MajorSubsystemVersion

    # SizeOfImage = align4096(data_rva + aligned16(data_len) + bss_len)
    mov rax, [rbp - 56]
    add rax, [asm_bss_len]
    cmp rax, 0
    jg .Lbw_pe_img_nz
    mov rax, 4096
.Lbw_pe_img_nz:
    add rax, 4095
    and rax, -4096
    add rax, r14
    mov DWORD PTR [r12 + 0x58 + 56], eax        # SizeOfImage
    mov DWORD PTR [r12 + 0x58 + 60], 0x200      # SizeOfHeaders
    mov WORD PTR  [r12 + 0x58 + 68], 3          # IMAGE_SUBSYSTEM_WINDOWS_CUI
    mov QWORD PTR [r12 + 0x58 + 72], 0x100000   # SizeOfStackReserve
    mov QWORD PTR [r12 + 0x58 + 80], 0x10000    # SizeOfStackCommit
    mov QWORD PTR [r12 + 0x58 + 88], 0x100000   # SizeOfHeapReserve
    mov QWORD PTR [r12 + 0x58 + 96], 0x1000     # SizeOfHeapCommit
    mov DWORD PTR [r12 + 0x58 + 108], 16        # NumberOfRvaAndSizes

    # Section Header 1: .text at +0x148 (40 bytes)
    mov rax, 0x000000747865742E                 # ".text\0\0\0"
    mov QWORD PTR [r12 + 0x148 + 0], rax
    mov rax, [rbp - 48]
    mov DWORD PTR [r12 + 0x148 + 8], eax        # VirtualSize
    mov DWORD PTR [r12 + 0x148 + 12], 0x1000    # VirtualAddress
    mov DWORD PTR [r12 + 0x148 + 16], r13d      # SizeOfRawData
    mov DWORD PTR [r12 + 0x148 + 20], 0x200     # PointerToRawData
    mov DWORD PTR [r12 + 0x148 + 36], 0x60000020 # CODE | EXECUTE | READ

    # Section Header 2: .data at +0x170 (40 bytes)
    mov rax, 0x000000617461642E                 # ".data\0\0\0"
    mov QWORD PTR [r12 + 0x170 + 0], rax
    mov rax, [rbp - 56]
    add rax, [asm_bss_len]
    test rax, rax
    jnz .Lbw_pe_dv_nz
    mov rax, 16
.Lbw_pe_dv_nz:
    mov DWORD PTR [r12 + 0x170 + 8], eax        # VirtualSize
    mov DWORD PTR [r12 + 0x170 + 12], r14d      # VirtualAddress
    mov DWORD PTR [r12 + 0x170 + 16], r15d      # SizeOfRawData
    lea eax, [r13 + 0x200]
    mov DWORD PTR [r12 + 0x170 + 20], eax       # PointerToRawData
    mov DWORD PTR [r12 + 0x170 + 36], 0xC0000040 # INITIALIZED_DATA | READ | WRITE

    # Copy .text to +0x200 and .data to +(0x200 + r13)
    lea rdi, [r12 + 0x200]
    lea rsi, [asm_text_buf]
    mov rdx, [asm_text_len]
    call memcpy_simple

    lea rdi, [r12 + 0x200 + r13]
    lea rsi, [asm_data_buf]
    mov rdx, [asm_data_len]
    call memcpy_simple

    mov rax, [rbp - 64]
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------------------------
# 3. macOS Mach-O 64-bit Executable Writer: macho64_write_linked(rdi: out_buf)
#    __TEXT @ 0x100000000 (__text @ +0x1000), __DATA @ 0x100000000 + text_seg_sz
# ------------------------------------------------------------------------------
.globl macho64_write_linked
macho64_write_linked:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 48

    mov r12, rdi                # out_buf

    # text file offset = 0x1000 (4096)
    mov rax, [asm_text_len]
    lea r13, [rax + 0x1000]
    add r13, 4095
    and r13, -4096              # r13 = text_seg_sz (also data fileoff!)

    mov rax, [asm_data_len]
    add rax, 15
    and rax, -16
    mov [rbp - 48], rax         # aligned16(data_len)

    mov r14, rax
    cmp r14, 0
    jg .Lbw_mo_dfsz
    mov r14, 4096
    jmp .Lbw_mo_dfsz_ok
.Lbw_mo_dfsz:
    add r14, 4095
    and r14, -4096
.Lbw_mo_dfsz_ok:                # r14 = data_seg_filesize

    mov r15, [rbp - 48]
    add r15, [asm_bss_len]
    cmp r15, 0
    jg .Lbw_mo_dvmsz
    mov r15, 4096
    jmp .Lbw_mo_dvmsz_ok
.Lbw_mo_dvmsz:
    add r15, 4095
    and r15, -4096
.Lbw_mo_dvmsz_ok:               # r15 = data_seg_vmsize

    # Virtual addresses:
    # text_va = 0x100001000
    # data_va = 0x100000000 + r13
    # bss_va  = data_va + aligned16(data_len)
    mov rbx, 0x100000000
    lea rdi, [rbx + 0x1000]
    lea rsi, [rbx + r13]
    mov rdx, rsi
    add rdx, [rbp - 48]
    call ba_resolve_relocs

    # Lookup _start_macos
    lea rdi, [bw_str_start_mac]
    mov rsi, 12
    lea rdx, [rbx + 0x1000]
    lea rcx, [rbx + r13]
    mov r8, rcx
    add r8, [rbp - 48]
    call ba_find_sym_vaddr
    cmp rax, -1
    jne .Lbw_mo_got_ep
    lea rax, [rbx + 0x1000]
.Lbw_mo_got_ep:
    mov [rbp - 56], rax         # entry_rip

    # Total file size = r13 + r14
    lea rax, [r13 + r14]
    mov [rbp - 64], rax
    mov rdi, r12
    mov rsi, rax
    call memset_zero

    # mach_header_64 (32 bytes at +0)
    mov DWORD PTR [r12 + 0],  0xFEEDFACF # MH_MAGIC_64
    mov DWORD PTR [r12 + 4],  0x01000007 # CPU_TYPE_X86_64
    mov DWORD PTR [r12 + 8],  3          # CPU_SUBTYPE_X86_64_ALL
    mov DWORD PTR [r12 + 12], 2          # MH_EXECUTE
    mov DWORD PTR [r12 + 16], 4          # ncmds = 4
    mov DWORD PTR [r12 + 20], 640        # sizeofcmds = 72 + 152 + 232 + 184
    mov DWORD PTR [r12 + 24], 1          # MH_NOUNDEFS

    # Command 1 at +32 (72 bytes): LC_SEGMENT_64 __PAGEZERO
    lea rdi, [r12 + 32]
    mov DWORD PTR [rdi + 0], 0x19        # LC_SEGMENT_64
    mov DWORD PTR [rdi + 4], 72
    mov DWORD PTR [rdi + 8],  0x41505F5F # "__PA"
    mov DWORD PTR [rdi + 12], 0x455A4547 # "GEZE"
    mov WORD PTR  [rdi + 16], 0x4F52     # "RO"
    mov QWORD PTR [rdi + 32], rbx        # vmsize = 0x100000000

    # Command 2 at +104 (152 bytes): LC_SEGMENT_64 __TEXT + 1 section (__text)
    lea rdi, [r12 + 104]
    mov DWORD PTR [rdi + 0], 0x19        # LC_SEGMENT_64
    mov DWORD PTR [rdi + 4], 152
    mov rax, 0x0000545845545F5F          # "__TEXT\0\0"
    mov QWORD PTR [rdi + 8], rax
    mov QWORD PTR [rdi + 24], rbx        # vmaddr = 0x100000000
    mov QWORD PTR [rdi + 32], r13        # vmsize
    mov QWORD PTR [rdi + 40], 0          # fileoff
    mov QWORD PTR [rdi + 48], r13        # filesize
    mov DWORD PTR [rdi + 56], 5          # maxprot = R|X
    mov DWORD PTR [rdi + 60], 5          # initprot = R|X
    mov DWORD PTR [rdi + 64], 1          # nsects = 1
    # section_64 __text at +176 (80 bytes)
    lea rdi, [r12 + 176]
    mov rax, 0x0000747865745F5F          # "__text\0\0"
    mov QWORD PTR [rdi + 0], rax
    mov rax, 0x0000545845545F5F          # "__TEXT\0\0"
    mov QWORD PTR [rdi + 16], rax
    lea rax, [rbx + 0x1000]
    mov QWORD PTR [rdi + 32], rax        # addr = 0x100001000
    mov rax, [asm_text_len]
    mov QWORD PTR [rdi + 40], rax        # size
    mov DWORD PTR [rdi + 48], 0x1000     # offset = 4096
    mov DWORD PTR [rdi + 52], 4          # align = 2^4
    mov DWORD PTR [rdi + 64], 0x80000400 # S_ATTR_PURE_INSTRUCTIONS | SOME_INSTRUCTIONS

    # Command 3 at +256 (232 bytes): LC_SEGMENT_64 __DATA + 2 sections (__data, __bss)
    lea rdi, [r12 + 256]
    mov DWORD PTR [rdi + 0], 0x19
    mov DWORD PTR [rdi + 4], 232
    mov rax, 0x0000415441445F5F          # "__DATA\0\0"
    mov QWORD PTR [rdi + 8], rax
    lea rax, [rbx + r13]
    mov QWORD PTR [rdi + 24], rax        # vmaddr
    mov QWORD PTR [rdi + 32], r15        # vmsize
    mov QWORD PTR [rdi + 40], r13        # fileoff
    mov QWORD PTR [rdi + 48], r14        # filesize
    mov DWORD PTR [rdi + 56], 3          # maxprot = R|W
    mov DWORD PTR [rdi + 60], 3          # initprot = R|W
    mov DWORD PTR [rdi + 64], 2          # nsects = 2
    # section_64 __data at +328 (80 bytes)
    lea rdi, [r12 + 328]
    mov rax, 0x0000617461645F5F          # "__data\0\0"
    mov QWORD PTR [rdi + 0], rax
    mov rax, 0x0000415441445F5F          # "__DATA\0\0"
    mov QWORD PTR [rdi + 16], rax
    lea rax, [rbx + r13]
    mov QWORD PTR [rdi + 32], rax        # addr
    mov rax, [asm_data_len]
    mov QWORD PTR [rdi + 40], rax        # size
    mov DWORD PTR [rdi + 48], r13d       # offset
    mov DWORD PTR [rdi + 52], 3          # align = 2^3
    # section_64 __bss at +408 (80 bytes)
    lea rdi, [r12 + 408]
    mov rax, 0x0000007373625F5F          # "__bss\0\0\0"
    mov QWORD PTR [rdi + 0], rax
    mov rax, 0x0000415441445F5F          # "__DATA\0\0"
    mov QWORD PTR [rdi + 16], rax
    lea rax, [rbx + r13]
    add rax, [rbp - 48]
    mov QWORD PTR [rdi + 32], rax        # addr
    mov rax, [asm_bss_len]
    mov QWORD PTR [rdi + 40], rax        # size
    mov DWORD PTR [rdi + 52], 3          # align
    mov DWORD PTR [rdi + 64], 1          # S_ZEROFILL

    # Command 4 at +488 (184 bytes): LC_UNIXTHREAD (x86_THREAD_STATE64)
    lea rdi, [r12 + 488]
    mov DWORD PTR [rdi + 0], 5           # LC_UNIXTHREAD
    mov DWORD PTR [rdi + 4], 184         # cmdsize
    mov DWORD PTR [rdi + 8], 4           # x86_THREAD_STATE64
    mov DWORD PTR [rdi + 12], 42         # count = 42 DWORDs (21 QWORDs)
    mov rax, [rbp - 56]
    mov QWORD PTR [rdi + 16 + 16*8], rax # rip (index 16 in x86_thread_state64_t)

    # Copy __text at +0x1000 and __data at +r13
    lea rdi, [r12 + 0x1000]
    lea rsi, [asm_text_buf]
    mov rdx, [asm_text_len]
    call memcpy_simple

    lea rdi, [r12 + r13]
    lea rsi, [asm_data_buf]
    mov rdx, [asm_data_len]
    call memcpy_simple

    mov rax, [rbp - 64]
    add rsp, 48
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------------------------
# 4. ELF64 Relocatable Object (.o) Writer: elf64_obj_write(rdi: out_buf) -> rax
#    Sections: [0] null, [1] .text, [2] .data, [3] .bss,
#              [4] .symtab, [5] .strtab, [6] .rela.text, [7] .shstrtab
# ------------------------------------------------------------------------------
.globl elf64_obj_write
elf64_obj_write:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 88

    mov r12, rdi                # out_buf

    # Order symbols per ELF64 ABI: locals first (after [0]=null), then globals/undefs
    mov QWORD PTR [rbp - 48], 1 # cur_elf_idx = 1 (0 is STN_UNDEF)
    xor rcx, rcx
.Lbw_ow_loc_lp:
    cmp rcx, [asm_sym_count]
    jge .Lbw_ow_loc_done
    mov rax, rcx
    shl rax, 5
    lea rdx, [asm_syms + rax]
    mov r8, [rdx + 16]
    test r8, BA_SYM_DEFINED
    jz .Lbw_ow_loc_nxt          # undefined must be global
    test r8, BA_SYM_GLOBAL
    jnz .Lbw_ow_loc_nxt
    mov rax, [rbp - 48]
    lea r9, [bw_sym_elf_idx]
    mov [r9 + rcx * 4], eax
    inc QWORD PTR [rbp - 48]
.Lbw_ow_loc_nxt:
    inc rcx
    jmp .Lbw_ow_loc_lp
.Lbw_ow_loc_done:
    mov rax, [rbp - 48]
    mov [rbp - 56], rax         # first_global_idx (sh_info of .symtab!)

    xor rcx, rcx
.Lbw_ow_glb_lp:
    cmp rcx, [asm_sym_count]
    jge .Lbw_ow_glb_done
    mov rax, rcx
    shl rax, 5
    lea rdx, [asm_syms + rax]
    mov r8, [rdx + 16]
    test r8, BA_SYM_DEFINED
    jz .Lbw_ow_is_glb
    test r8, BA_SYM_GLOBAL
    jz .Lbw_ow_glb_nxt
.Lbw_ow_is_glb:
    mov rax, [rbp - 48]
    lea r9, [bw_sym_elf_idx]
    mov [r9 + rcx * 4], eax
    inc QWORD PTR [rbp - 48]
.Lbw_ow_glb_nxt:
    inc rcx
    jmp .Lbw_ow_glb_lp
.Lbw_ow_glb_done:
    # Total Elf64_Sym count = [rbp - 48]

    # Layout offsets:
    # +0:   ELF Header (64B)
    # +64:  .text (aligned 16)
    mov r13, 64                 # off_text = 64
    mov rax, [asm_text_len]
    add rax, 15
    and rax, -16
    lea r14, [r13 + rax]        # off_data
    mov rax, [asm_data_len]
    add rax, 15
    and rax, -16
    lea r15, [r14 + rax]        # off_symtab

    mov rax, [rbp - 48]
    imul rax, rax, 24           # symtab_size
    mov [rbp - 64], rax
    lea rbx, [r15 + rax]        # off_strtab

    mov rax, [asm_sym_strpool_len]
    inc rax                     # +1 leading null byte
    mov [rbp - 72], rax         # strtab_size
    add rax, rbx
    add rax, 7
    and rax, -8
    mov [rbp - 80], rax         # off_rela

    mov rcx, [asm_reloc_count]
    imul rcx, rcx, 24
    mov [rbp - 88], rcx         # rela_size
    add rax, rcx                # off_shstrtab
    mov [rbp - 96], rax

    lea rcx, [rax + 56]         # shstrtab is 50B -> align 8 -> +56 = off_shdrs
    mov [rbp - 104], rcx
    lea rax, [rcx + 8 * 64]     # total_size (8 section headers)
    mov [rbp - 112], rax

    mov rdi, r12
    mov rsi, rax
    call memset_zero

    # ELF64 Header (ET_REL = 1)
    mov DWORD PTR [r12 + 0], 0x464C457F
    mov BYTE PTR  [r12 + 4], 2
    mov BYTE PTR  [r12 + 5], 1
    mov BYTE PTR  [r12 + 6], 1
    mov WORD PTR  [r12 + 16], 1         # ET_REL
    mov WORD PTR  [r12 + 18], 62        # EM_X86_64
    mov DWORD PTR [r12 + 20], 1
    mov rax, [rbp - 104]
    mov QWORD PTR [r12 + 40], rax       # e_shoff
    mov WORD PTR  [r12 + 52], 64        # e_ehsize
    mov WORD PTR  [r12 + 58], 64        # e_shentsize
    mov WORD PTR  [r12 + 60], 8         # e_shnum
    mov WORD PTR  [r12 + 62], 7         # e_shstrndx = 7

    # Copy .text & .data
    lea rdi, [r12 + r13]
    lea rsi, [asm_text_buf]
    mov rdx, [asm_text_len]
    call memcpy_simple

    lea rdi, [r12 + r14]
    lea rsi, [asm_data_buf]
    mov rdx, [asm_data_len]
    call memcpy_simple

    # Write .strtab (leading 0 byte + asm_sym_strpool)
    mov BYTE PTR [r12 + rbx], 0
    lea rdi, [r12 + rbx + 1]
    lea rsi, [asm_sym_strpool]
    mov rdx, [asm_sym_strpool_len]
    call memcpy_simple

    # Write .symtab entries
    xor rcx, rcx
.Lbw_ow_wsym:
    cmp rcx, [asm_sym_count]
    jge .Lbw_ow_wsym_done
    lea r9, [bw_sym_elf_idx]
    mov eax, [r9 + rcx * 4]
    imul rax, rax, 24
    lea rdi, [r12 + r15]
    add rdi, rax                # Elf64_Sym*

    mov rax, rcx
    shl rax, 5
    lea rsi, [asm_syms + rax]
    mov rax, [rsi + 0]
    inc eax                     # +1 for leading null in .strtab
    mov DWORD PTR [rdi + 0], eax # st_name

    mov r8, [rsi + 16]          # sec_flags
    test r8, BA_SYM_DEFINED
    jz .Lbw_ow_sym_undef

    # Defined: section index = (sec & 0xFF) + 1  (1=.text, 2=.data, 3=.bss)
    mov eax, r8d
    and eax, 0xFF
    inc eax
    mov WORD PTR [rdi + 6], ax  # st_shndx
    mov rax, [rsi + 24]
    mov QWORD PTR [rdi + 8], rax # st_value

    mov al, 0                   # STB_LOCAL (0 << 4)
    test r8, BA_SYM_GLOBAL
    jz .Lbw_ow_sym_info
    mov al, 0x10                # STB_GLOBAL (1 << 4)
.Lbw_ow_sym_info:
    mov BYTE PTR [rdi + 4], al
    jmp .Lbw_ow_wsym_nxt

.Lbw_ow_sym_undef:
    mov BYTE PTR [rdi + 4], 0x10 # STB_GLOBAL
    mov WORD PTR [rdi + 6], 0    # SHN_UNDEF

.Lbw_ow_wsym_nxt:
    inc rcx
    jmp .Lbw_ow_wsym
.Lbw_ow_wsym_done:

    # Write .rela.text entries (24B each: r_offset, r_info, r_addend)
    mov r8, [rbp - 80]          # off_rela
    xor rcx, rcx
.Lbw_ow_wrel:
    cmp rcx, [asm_reloc_count]
    jge .Lbw_ow_wrel_done
    imul rax, rcx, 24
    lea rsi, [asm_relocs + rax]
    lea rdi, [r12 + r8]
    add rdi, rax

    mov rax, [rsi + 0]          # patch_off
    mov [rdi + 0], rax          # r_offset
    mov rdx, [rsi + 8]          # next_rip_off
    sub rax, rdx                # r_addend = patch_off - next_rip_off (e.g. -4, -5, -8)
    mov [rdi + 16], rax

    mov rax, [rsi + 16]         # ba_sym_idx
    lea r9, [bw_sym_elf_idx]
    mov eax, [r9 + rax * 4]
    shl rax, 32
    or rax, 2                   # R_X86_64_PC32 = 2
    mov [rdi + 8], rax

    inc rcx
    jmp .Lbw_ow_wrel
.Lbw_ow_wrel_done:

    # Copy .shstrtab (50 bytes)
    mov rax, [rbp - 96]
    lea rdi, [r12 + rax]
    lea rsi, [bw_shstrtab]
    mov rdx, 50
    call memcpy_simple

    # Write Section Headers (8 * 64B) at [rbp - 104]
    mov rax, [rbp - 104]
    lea rdi, [r12 + rax]

    # [1] .text (name=1)
    mov DWORD PTR [rdi + 64*1 + 0], 1
    mov DWORD PTR [rdi + 64*1 + 4], 1   # SHT_PROGBITS
    mov QWORD PTR [rdi + 64*1 + 8], 6   # SHF_ALLOC | SHF_EXECINSTR
    mov QWORD PTR [rdi + 64*1 + 24], r13
    mov rax, [asm_text_len]
    mov QWORD PTR [rdi + 64*1 + 32], rax
    mov QWORD PTR [rdi + 64*1 + 48], 16

    # [2] .data (name=7)
    mov DWORD PTR [rdi + 64*2 + 0], 7
    mov DWORD PTR [rdi + 64*2 + 4], 1   # SHT_PROGBITS
    mov QWORD PTR [rdi + 64*2 + 8], 3   # SHF_ALLOC | SHF_WRITE
    mov QWORD PTR [rdi + 64*2 + 24], r14
    mov rax, [asm_data_len]
    mov QWORD PTR [rdi + 64*2 + 32], rax
    mov QWORD PTR [rdi + 64*2 + 48], 8

    # [3] .bss (name=13)
    mov DWORD PTR [rdi + 64*3 + 0], 13
    mov DWORD PTR [rdi + 64*3 + 4], 8   # SHT_NOBITS
    mov QWORD PTR [rdi + 64*3 + 8], 3   # SHF_ALLOC | SHF_WRITE
    mov QWORD PTR [rdi + 64*3 + 24], r15
    mov rax, [asm_bss_len]
    mov QWORD PTR [rdi + 64*3 + 32], rax
    mov QWORD PTR [rdi + 64*3 + 48], 8

    # [4] .symtab (name=18)
    mov DWORD PTR [rdi + 64*4 + 0], 18
    mov DWORD PTR [rdi + 64*4 + 4], 2   # SHT_SYMTAB
    mov QWORD PTR [rdi + 64*4 + 24], r15
    mov rax, [rbp - 64]
    mov QWORD PTR [rdi + 64*4 + 32], rax
    mov DWORD PTR [rdi + 64*4 + 40], 5  # sh_link = .strtab
    mov rax, [rbp - 56]
    mov DWORD PTR [rdi + 64*4 + 44], eax # sh_info = first_global
    mov QWORD PTR [rdi + 64*4 + 48], 8
    mov QWORD PTR [rdi + 64*4 + 56], 24 # sh_entsize

    # [5] .strtab (name=26)
    mov DWORD PTR [rdi + 64*5 + 0], 26
    mov DWORD PTR [rdi + 64*5 + 4], 3   # SHT_STRTAB
    mov QWORD PTR [rdi + 64*5 + 24], rbx
    mov rax, [rbp - 72]
    mov QWORD PTR [rdi + 64*5 + 32], rax
    mov QWORD PTR [rdi + 64*5 + 48], 1

    # [6] .rela.text (name=34)
    mov DWORD PTR [rdi + 64*6 + 0], 34
    mov DWORD PTR [rdi + 64*6 + 4], 4   # SHT_RELA
    mov rax, [rbp - 80]
    mov QWORD PTR [rdi + 64*6 + 24], rax
    mov rax, [rbp - 88]
    mov QWORD PTR [rdi + 64*6 + 32], rax
    mov DWORD PTR [rdi + 64*6 + 40], 4  # sh_link = .symtab
    mov DWORD PTR [rdi + 64*6 + 44], 1  # sh_info = .text
    mov QWORD PTR [rdi + 64*6 + 48], 8
    mov QWORD PTR [rdi + 64*6 + 56], 24 # sh_entsize

    # [7] .shstrtab (name=45 -> wait: 1+6+6+5+8+8+11 = 45? check bw_shstrtab offsets!)
    mov DWORD PTR [rdi + 64*7 + 0], 45
    mov DWORD PTR [rdi + 64*7 + 4], 3   # SHT_STRTAB
    mov rax, [rbp - 96]
    mov QWORD PTR [rdi + 64*7 + 24], rax
    mov QWORD PTR [rdi + 64*7 + 32], 55
    mov QWORD PTR [rdi + 64*7 + 48], 1

    mov rax, [rbp - 112]
    add rsp, 88
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

# ------------------------------------------------------------------------------
# 5. ELF64 Relocatable Object (.o) Loader/Merger:
#    elf64_obj_load(rdi: obj_buf, rsi: obj_len)
#    Merges sections, symbols, and .rela.text into the built-in linker state!
# ------------------------------------------------------------------------------
.globl elf64_obj_load
elf64_obj_load:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 72

    mov r12, rdi                # obj_buf
    cmp DWORD PTR [r12], 0x464C457F
    jne .Lbw_ol_err

    # Align current linker sections before merging new object
    mov QWORD PTR [asm_cur_sec], BA_SEC_TEXT
    mov rdi, 16
    call ba_align_sec
    mov rax, [asm_text_len]
    mov [rbp - 48], rax         # text_base

    mov QWORD PTR [asm_cur_sec], BA_SEC_DATA
    mov rdi, 16
    call ba_align_sec
    mov rax, [asm_data_len]
    mov [rbp - 56], rax         # data_base

    mov QWORD PTR [asm_cur_sec], BA_SEC_BSS
    mov rdi, 16
    call ba_align_sec
    mov rax, [asm_bss_len]
    mov [rbp - 64], rax         # bss_base

    mov r13, [r12 + 40]         # e_shoff
    add r13, r12                # shdrs base
    movzx r14d, WORD PTR [r12 + 60] # e_shnum

    # Map each section [0..r14-1] into asm_text_buf / asm_data_buf / asm_bss_len
    # Record section's (ba_sec, base_off) in bw_sec_map (16B per sec: +0 sec, +8 base)
    xor r15, r15
    mov QWORD PTR [rbp - 72], 0 # symtab_shdr
    mov QWORD PTR [rbp - 80], 0 # strtab_ptr

.Lbw_ol_sec_lp:
    cmp r15, r14
    jge .Lbw_ol_sec_done
    mov rax, r15
    shl rax, 6
    lea rbx, [r13 + rax]        # Elf64_Shdr*

    mov eax, [rbx + 4]          # sh_type
    cmp eax, 2                  # SHT_SYMTAB
    je .Lbw_ol_found_symtab
    cmp eax, 1                  # SHT_PROGBITS
    je .Lbw_ol_progbits
    cmp eax, 8                  # SHT_NOBITS (.bss)
    je .Lbw_ol_nobits
    jmp .Lbw_ol_sec_nxt

.Lbw_ol_found_symtab:
    mov [rbp - 72], rbx
    mov eax, [rbx + 40]         # sh_link = strtab section index
    shl rax, 6
    lea rcx, [r13 + rax]
    mov rax, [rcx + 24]         # strtab sh_offset
    add rax, r12
    mov [rbp - 80], rax
    jmp .Lbw_ol_sec_nxt

.Lbw_ol_progbits:
    mov rax, [rbx + 8]          # sh_flags
    test rax, 2                 # SHF_ALLOC
    jz .Lbw_ol_sec_nxt
    test rax, 4                 # SHF_EXECINSTR -> .text
    jnz .Lbw_ol_copy_text
    # Otherwise .data / .rodata -> align 8 and append to asm_data_buf
    mov QWORD PTR [asm_cur_sec], BA_SEC_DATA
    mov rdi, 8
    call ba_align_sec
    mov rax, [asm_data_len]
    mov rcx, r15
    shl rcx, 4
    lea rdx, [bw_sec_map + rcx]
    mov QWORD PTR [rdx + 0], BA_SEC_DATA
    mov [rdx + 8], rax

    lea rdi, [asm_data_buf + rax]
    mov rsi, [rbx + 24]
    add rsi, r12
    mov rdx, [rbx + 32]
    add [asm_data_len], rdx
    call memcpy_simple
    jmp .Lbw_ol_sec_nxt

.Lbw_ol_copy_text:
    mov QWORD PTR [asm_cur_sec], BA_SEC_TEXT
    mov rdi, 16
    call ba_align_sec
    mov rax, [asm_text_len]
    mov rcx, r15
    shl rcx, 4
    lea rdx, [bw_sec_map + rcx]
    mov QWORD PTR [rdx + 0], BA_SEC_TEXT
    mov [rdx + 8], rax

    lea rdi, [asm_text_buf + rax]
    mov rsi, [rbx + 24]
    add rsi, r12
    mov rdx, [rbx + 32]
    add [asm_text_len], rdx
    call memcpy_simple
    jmp .Lbw_ol_sec_nxt

.Lbw_ol_nobits:
    mov QWORD PTR [asm_cur_sec], BA_SEC_BSS
    mov rdi, 8
    call ba_align_sec
    mov rax, [asm_bss_len]
    mov rcx, r15
    shl rcx, 4
    lea rdx, [bw_sec_map + rcx]
    mov QWORD PTR [rdx + 0], BA_SEC_BSS
    mov [rdx + 8], rax
    mov rdx, [rbx + 32]
    add [asm_bss_len], rdx

.Lbw_ol_sec_nxt:
    inc r15
    jmp .Lbw_ol_sec_lp
.Lbw_ol_sec_done:

    # Load symbols from .symtab into asm_syms, recording map in bw_sym_elf_idx
    mov rbx, [rbp - 72]
    test rbx, rbx
    jz .Lbw_ol_done
    mov rax, [rbx + 32]         # sh_size
    xor rdx, rdx
    mov rcx, 24
    div rcx
    mov [rbp - 88], rax         # nsyms
    mov r15, [rbx + 24]
    add r15, r12                # Elf64_Sym* base

    mov rcx, 1                  # skip [0] STN_UNDEF
.Lbw_ol_sym_lp:
    cmp rcx, [rbp - 88]
    jge .Lbw_ol_rela_pass
    push rcx
    imul rax, rcx, 24
    lea rbx, [r15 + rax]        # Elf64_Sym*

    movzx eax, BYTE PTR [rbx + 4] # st_info
    mov edx, eax
    and edx, 0xF                # st_type
    shr eax, 4                  # st_bind (0=LOCAL, 1=GLOBAL)
    mov [rbp - 96], rax         # save st_bind

    cmp edx, 3                  # STT_SECTION
    je .Lbw_ol_sym_sec

    mov eax, [rbx + 0]          # st_name
    mov rdi, [rbp - 80]
    add rdi, rax                # name cstr
    cmp QWORD PTR [rbp - 96], 0
    je .Lbw_ol_sym_local

    # Global symbol: intern by name
    push rdi
    call str_len
    mov rsi, rax
    pop rdi
    call ba_intern_sym
    mov r8, rax                 # ba_sym_idx

    movzx edx, WORD PTR [rbx + 6] # st_shndx
    test edx, edx
    jz .Lbw_ol_sym_record
    cmp edx, 0xFF00
    jae .Lbw_ol_sym_record

    shl rdx, 4
    lea r9, [bw_sec_map + rdx]
    mov r10, [r9 + 0]           # ba_sec
    mov r11, [r9 + 8]           # sec_base
    add r11, [rbx + 8]          # + st_value

    mov rax, r8
    shl rax, 5
    lea r9, [asm_syms + rax]
    test QWORD PTR [r9 + 16], BA_SYM_DEFINED
    jnz .Lbw_ol_sym_record
    or r10, (BA_SYM_DEFINED | BA_SYM_GLOBAL)
    mov [r9 + 16], r10
    mov [r9 + 24], r11
    jmp .Lbw_ol_sym_record

.Lbw_ol_sym_sec:
    # Section symbol -> unhashed anonymous defined symbol at section base
    mov r8, [asm_sym_count]
    cmp r8, BA_MAX_SYMS
    jge .Lbw_ol_err
    inc QWORD PTR [asm_sym_count]
    movzx edx, WORD PTR [rbx + 6]
    shl rdx, 4
    lea r9, [bw_sec_map + rdx]
    mov r10, [r9 + 0]
    or r10, BA_SYM_DEFINED
    mov r11, [r9 + 8]
    mov rax, r8
    shl rax, 5
    lea r9, [asm_syms + rax]
    mov QWORD PTR [r9 + 0], 0
    mov QWORD PTR [r9 + 8], 0
    mov [r9 + 16], r10
    mov [r9 + 24], r11
    jmp .Lbw_ol_sym_record

.Lbw_ol_sym_local:
    # Local symbol -> unhashed per-object symbol so .LC1 / .L_1 never collide across .o files!
    mov r8, [asm_sym_count]
    cmp r8, BA_MAX_SYMS
    jge .Lbw_ol_err
    inc QWORD PTR [asm_sym_count]
    movzx edx, WORD PTR [rbx + 6]
    shl rdx, 4
    lea r9, [bw_sec_map + rdx]
    mov r10, [r9 + 0]
    or r10, BA_SYM_DEFINED
    mov r11, [r9 + 8]
    add r11, [rbx + 8]
    mov rax, r8
    shl rax, 5
    lea r9, [asm_syms + rax]
    mov QWORD PTR [r9 + 0], 0
    mov QWORD PTR [r9 + 8], 0
    mov [r9 + 16], r10
    mov [r9 + 24], r11

.Lbw_ol_sym_record:
    pop rcx
    lea r9, [bw_sym_elf_idx]
    mov [r9 + rcx * 4], r8d
    inc rcx
    jmp .Lbw_ol_sym_lp

.Lbw_ol_rela_pass:
    xor r15, r15
.Lbw_ol_rsec_lp:
    cmp r15, r14
    jge .Lbw_ol_done
    mov rax, r15
    shl rax, 6
    lea rbx, [r13 + rax]
    cmp DWORD PTR [rbx + 4], 4  # SHT_RELA
    jne .Lbw_ol_rsec_nxt

    # Only relocate .text sections
    mov eax, [rbx + 44]         # sh_info = target section idx
    shl rax, 4
    lea rdx, [bw_sec_map + rax]
    cmp QWORD PTR [rdx + 0], BA_SEC_TEXT
    jne .Lbw_ol_rsec_nxt
    mov r10, [rdx + 8]          # target text_base

    mov rax, [rbx + 32]         # sh_size
    xor rdx, rdx
    mov rcx, 24
    div rcx
    mov r11, rax                # nrelocs
    mov r8, [rbx + 24]
    add r8, r12                 # Elf64_Rela*

    xor rcx, rcx
.Lbw_ol_rel_lp:
    cmp rcx, r11
    jge .Lbw_ol_rsec_nxt
    push rcx
    push r8
    push r10
    push r11
    imul rax, rcx, 24
    lea r9, [r8 + rax]
    mov rdi, [r9 + 0]
    add rdi, r10                # patch_off
    mov rsi, rdi
    sub rsi, [r9 + 16]          # next_rip_off = patch_off - r_addend
    mov rax, [r9 + 8]
    shr rax, 32
    lea r9, [bw_sym_elf_idx]
    mov edx, [r9 + rax * 4]     # sym_idx
    call ba_add_reloc
    pop r11
    pop r10
    pop r8
    pop rcx

    inc rcx
    jmp .Lbw_ol_rel_lp

.Lbw_ol_rsec_nxt:
    inc r15
    jmp .Lbw_ol_rsec_lp

.Lbw_ol_done:
    add rsp, 72
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov rsp, rbp
    pop rbp
    ret

.Lbw_ol_err:
    lea rdi, [bw_msg_bad_obj]
    call print_err
    mov rax, SYS_EXIT
    mov rdi, 1
    syscall

.data
.globl msg_err_emit_overflow
msg_err_emit_overflow: .string "Output assembly buffer overflow (internal assembler)"
bw_str_start_linux:    .string "_start"
bw_str_start_win:      .string "_start_windows"
bw_str_start_mac:      .string "_start_macos"
bw_str_main:           .string "main"
bw_msg_bad_obj:        .string "Rubix Linker Error: invalid ELF64 object file\n"

# Exact offsets in bw_shstrtab:
# 0:  ""           (1)
# 1:  ".text"      (6)
# 7:  ".data"      (6)
# 13: ".bss"       (5)
# 18: ".symtab"    (8)
# 26: ".strtab"    (8)
# 34: ".rela.text" (11)
# 45: ".shstrtab"  (10) -> total 55 bytes!
bw_shstrtab:
    .byte 0
    .string ".text"
    .string ".data"
    .string ".bss"
    .string ".symtab"
    .string ".strtab"
    .string ".rela.text"
    .string ".shstrtab"

.bss
.align 16
bw_sym_elf_idx: .skip (BA_MAX_SYMS * 4)
bw_sec_map:     .skip (64 * 16)
