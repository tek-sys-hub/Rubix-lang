# Rubix Engineering Roadmap & Architectural Milestones

This document tracks completed core systems milestones and open future roadmap items for the Rubix (`.ix`) compiler and pure-assembly runtime.

---

## Completed Milestones

### 1. Built-in x86-64 Assembler & Zero-Binutils Toolchain (`src/builtin_as.s`, `src/elf.s`, `src/main.s`)
* **Status:** Completed
* **Summary:**
  - Implemented a complete Intel-syntax x86-64 + SSE2 assembler (`src/builtin_as.s`) with a 16,384-bucket FNV-1a symbol hash table, `.text`/`.data`/`.rodata`/`.bss` section builders, IEEE-754 `.double` encoding, full GPR + `xmm0..xmm15` + ModRM/SIB/RIP-relative/`gs:[disp]` encoding, and PC-relative relocation patching.
  - Added native ELF64 executable (`ET_EXEC`) and relocatable object (`ET_REL` `.o`) writers and multi-object linkers in `src/elf.s`.
  - Updated `src/main.s` and `rubixc` so `.ix`, `.s`, and `.o` inputs compile and link directly into native binaries with zero external `as` or `ld` calls.

### 2. Native Multi-OS Binary Targets: Linux ELF64, Windows PE64 & macOS Mach-O64 (`src/elf.s`, `lib/runtime.s`)
* **Status:** Completed
* **Summary:**
  - Implemented native Windows PE32+ (`pe64_write_linked`, `-t windows`) and macOS Mach-O 64-bit (`macho64_write_linked`, `-t macos`) executable writers in `src/elf.s` (`__PAGEZERO`, `__TEXT`, `__DATA`, `LC_UNIXTHREAD`).
  - Completed Win64 PEB/export-table runtime resolution in `lib/runtime.s` (`GetStdHandle`, `WriteFile`, `ReadFile`, `CreateFileA`, `CloseHandle`, `VirtualAlloc`, `VirtualFree`, `ExitProcess`) alongside Linux and Darwin syscall layers.

### 3. Self-Hosting Compiler Fixed Point (`rubixc_bootstrap/src/*.ix`)
* **Status:** Completed
* **Summary:**
  - Expanded `tokens.ix`, `lexer.ix`, `symtab.ix`, `codegen.ix`, `parser.ix`, and `main.ix` to support the full Rubix language: recursive `import` loading, CLI `argc()`/`argv()`, `struct` declarations/literals/chained field access & mutation, dynamic function stack frame sizing, `>6` stack-passed parameters, `if`/`else`/`while`/`for`/`break`/`continue`, short-circuit `&&`/`||`/`!`, SSE2 floating-point arithmetic & mixed-type conversions, and length-prefixed arrays.
  - Verified deterministic Stage 1 → Stage 2 → Stage 3 self-hosting fixed point (`stage2.s` and `stage3.s` are byte-for-byte identical).

### 4. BSD Sockets API in Pure Assembly Runtime (`lib/runtime.s`, `examples/19_http_server.ix`)
* **Status:** Completed
* **Summary:**
  - Added zero-libc Linux & Darwin socket syscall wrappers in `lib/runtime.s`: `socket`, `connect`, `bind`, `listen`, `accept`, `send`, `recv`, `setsockopt_reuseaddr`, and `sockaddr_in(port, ipv4_host_u32)`.
  - Verified with `examples/19_http_server.ix` serving `HTTP/1.1 200 OK`.

### 5. Length-Prefixed Arrays & Runtime Bounds Checking (`lib/runtime.s`, `src/parser.s`, `examples/20_bounds_check.ix`)
* **Status:** Completed
* **Summary:**
  - Updated `__rubix_alloc` and `__rubix_free` to store a 16-byte pre-header (`[ptr - 16] = total_size`, `[ptr - 8] = elem_capacity`) while returning a 16-byte-aligned payload pointer compatible with structs and byte buffers.
  - Added runtime bounds checks (`0 <= idx < [arr - 8]`) on array reads and writes, halting cleanly with `Rubix Runtime Error: index out of bounds` (`examples/20_bounds_check.ix`).

---

## Open Roadmap Issues

### Issue 6: ARM64 (AArch64) Instruction Generation Backend
* **Difficulty:** Advanced
* **Area:** Multi-Architecture Support
* **Target Files:** `src/codegen.s`, `src/parser.s`, `src/elf.s`
* **Description:**
  Rubix currently emits x86-64 machine instructions across Linux ELF64, Windows PE64, and macOS Mach-O64.
* **Goal:**
  Add an AArch64 code emission and binary writer mode (`--target=arm64-linux`, `--target=arm64-macos`):
  - Map registers: `x0-x7` for parameters, `x8` / `x16` for syscalls, `sp` and `x29`/`x30` for frame/link registers, `d0-d7` for IEEE-754 floats.
  - Encode fixed-width 32-bit ARM64 instructions (`ldr`, `str`, `add`, `sub`, `madd`, `sdiv`, `fadd`, `b.cond`, `bl`, `svc`).
* **Acceptance Criteria:**
  - Rubix-compiled binaries execute natively on Linux ARM64 and Apple Silicon macOS.

---

### Issue 7: Native Binary DWARF Sections & Source-Line Stack Traces
* **Difficulty:** Intermediate
* **Area:** Debugging & Diagnostics
* **Target Files:** `src/builtin_as.s`, `src/elf.s`, `lib/runtime.s`
* **Goal:**
  - Encode `.debug_line` and `.debug_info` sections directly in `builtin_as.s` / `elf.s` when `-g` is passed, and print source file + line numbers on runtime integer overflow or array bounds errors.

---

### Issue 8: Register Allocation & Peephole Optimization Pass
* **Difficulty:** Advanced
* **Area:** Code Generation Performance
* **Target Files:** `src/parser.s`, `rubixc_bootstrap/src/parser.ix`
* **Goal:**
  - Keep hot loop induction variables in callee-saved registers (`r12`–`r15`) and eliminate redundant `push rax` / `pop rbx` pairs across binary expressions.
