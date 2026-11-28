#!/usr/bin/env bash
set -e

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR"

echo "=================================================="
echo "    Rubix Language (.ix) Compiler Test Suite"
echo "    (100% Pure x86-64 Assembly — Built-in Assembler & Linkers)"
echo "=================================================="

# 1. Build Stage 0 rubix_compiler from source assembly
echo "[1/24] Building Stage 0 rubix_compiler..."
as src/main.s -o rubix_compiler.o
ld rubix_compiler.o -o rubix_compiler
rm -f rubix_compiler.o
echo "       rubix_compiler build OK!"

# 2. Test 01_hello.ix
echo "[2/24] Testing examples/01_hello.ix..."
./rubixc -r examples/01_hello.ix > /tmp/rubix_t1.out
grep -q "Hello from Rubix language" /tmp/rubix_t1.out
echo "       Test 01 PASSED!"

# 3. Test 02_arithmetic.ix
echo "[3/24] Testing examples/02_arithmetic.ix..."
./rubixc -r examples/02_arithmetic.ix > /tmp/rubix_t2.out
grep -q "a \* b = 420" /tmp/rubix_t2.out
grep -q "(a + b) \* 2 - 4 = 100" /tmp/rubix_t2.out
echo "       Test 02 PASSED!"

# 4. Test 03_control_flow.ix
echo "[4/24] Testing examples/03_control_flow.ix..."
./rubixc -r examples/03_control_flow.ix > /tmp/rubix_t3.out
grep -q "Sum of 1 to 10 = 55" /tmp/rubix_t3.out
echo "       Test 03 PASSED!"

# 5. Test 04_functions.ix
echo "[5/24] Testing examples/04_functions.ix..."
./rubixc -r examples/04_functions.ix > /tmp/rubix_t4.out
grep -q "max(42, 100) = 100" /tmp/rubix_t4.out
grep -q "55" /tmp/rubix_t4.out
echo "       Test 04 PASSED!"

# 6. Test 05_prime_numbers.ix
echo "[6/24] Testing examples/05_prime_numbers.ix..."
./rubixc -r examples/05_prime_numbers.ix > /tmp/rubix_t5.out
grep -q "Total prime numbers found: 15" /tmp/rubix_t5.out
echo "       Test 05 PASSED!"

# 7. Test 06_arrays.ix (Dynamic heap alloc, indexing, array literals, free)
echo "[7/24] Testing examples/06_arrays.ix (Heap, Indexing, Literals)..."
./rubixc -r examples/06_arrays.ix > /tmp/rubix_t6.out
grep -q "300" /tmp/rubix_t6.out
grep -q "50" /tmp/rubix_t6.out
echo "       Test 06 PASSED!"

# 8. Test 07_types_and_logic.ix (Booleans, Chars, Logic, Optional Types)
echo "[8/24] Testing examples/07_types_and_logic.ix (Bool, Char, &&, ||, !)..."
./rubixc -r examples/07_types_and_logic.ix > /tmp/rubix_t7.out
grep -q "R" /tmp/rubix_t7.out
echo "       Test 07 PASSED!"

# 9. Test 08_many_params.ix (Unbounded >6 parameters)
echo "[9/24] Testing examples/08_many_params.ix (8 parameters caller/callee)..."
./rubixc -r examples/08_many_params.ix > /tmp/rubix_t8.out
grep -q "36" /tmp/rubix_t8.out
echo "       Test 08 PASSED!"

# 10. Test 09_modules.ix (Multi-file module imports)
echo "[10/24] Testing examples/09_modules.ix (import \"module.ix\")..."
./rubixc -r examples/09_modules.ix > /tmp/rubix_t9.out
grep -q "64" /tmp/rubix_t9.out
echo "       Test 09 PASSED!"

# 11. Test 10_safe_math.ix (Runtime integer overflow guard)
echo "[11/24] Testing examples/10_safe_math.ix (Runtime integer overflow guard)..."
set +e
./rubixc -r examples/10_safe_math.ix > /tmp/rubix_t10_safe.out 2>&1
SAFE_RC=$?
set -e
[ "$SAFE_RC" -eq 1 ]
grep -q "9223372036854775807" /tmp/rubix_t10_safe.out
grep -q "Rubix Runtime Error: integer overflow" /tmp/rubix_t10_safe.out
echo "       Test 10 PASSED!"

# 12. Test 11_for_loops.ix (For loops with break, continue, nesting)
echo "[12/24] Testing examples/11_for_loops.ix (For loops, break/continue, nesting)..."
./rubixc -r examples/11_for_loops.ix > /tmp/rubix_t11.out
grep -q "ALL FOR LOOP TESTS PASSED" /tmp/rubix_t11.out
echo "       Test 11 PASSED!"

# 13. Test 12_stdlib.ix (File I/O, Strings, Math)
echo "[13/24] Testing examples/12_stdlib.ix (File I/O, Strings, Math)..."
./rubixc -r examples/12_stdlib.ix > /tmp/rubix_t12.out
grep -q "ALL STANDARD LIBRARY TESTS PASSED" /tmp/rubix_t12.out
echo "       Test 12 PASSED!"

# 14. Test large_system_test.ix (Large code, 200-elem sort, matrix mult, multi-file)
echo "[14/24] Testing examples/large_system_test.ix (Large code, 200-elem sort, matrix mult)..."
./rubixc -r examples/large_system_test.ix > /tmp/rubix_t13.out
grep -q "ALL LARGE SYSTEM TESTS PASSED" /tmp/rubix_t13.out
echo "       Test 13 PASSED!"

# 15. Test comprehensive_large_test.ix (1000-elem Sieve, recursive bsearch, prefix sums, 4x4 matrix, break/continue)
echo "[15/24] Testing examples/comprehensive_large_test.ix (Grand Final Stress Test)..."
./rubixc -r examples/comprehensive_large_test.ix > /tmp/rubix_t14.out
grep -q "ALL 6 GRAND FINAL STRESS TESTS PASSED" /tmp/rubix_t14.out
echo "       Test 14 PASSED!"

# 16. Test 15_floats.ix (Float/Double f64 arithmetic, conversions, and print_float)
echo "[16/24] Testing examples/15_floats.ix (Float/Double f64, arithmetic, print_float)..."
./rubixc -r examples/15_floats.ix > /tmp/rubix_t15.out
grep -q "3.141592" /tmp/rubix_t15.out
grep -q "26.250000" /tmp/rubix_t15.out
echo "       Test 15 PASSED!"

# 17. Test 16_structs.ix (Struct declarations, literals, field access and mutation)
echo "[17/24] Testing examples/16_structs.ix (Struct definitions, literals, field access)..."
./rubixc -r examples/16_structs.ix > /tmp/rubix_t16.out
grep -q "100" /tmp/rubix_t16.out
grep -q "10000" /tmp/rubix_t16.out
echo "       Test 16 PASSED!"

# 18. Test 17_native_floats.ix (True Type Propagation & SSE2 Native Operators)
echo "[18/24] Testing examples/17_native_floats.ix (Native Float Operators, SSE2, Mixed Math)..."
./rubixc -r examples/17_native_floats.ix > /tmp/rubix_t17.out
grep -Fq "a + b = 13.000000" /tmp/rubix_t17.out
grep -Fq "a * b = 26.250000" /tmp/rubix_t17.out
grep -Fq "3.0^2 + 4.0^2 = 25.000000" /tmp/rubix_t17.out
echo "       Test 17 PASSED!"

# 19. Test 18_compiler_fixes.ix (Struct scoping, SSE2 float comparisons, assignment typing)
echo "[19/24] Testing examples/18_compiler_fixes.ix..."
./rubixc -r examples/18_compiler_fixes.ix > /tmp/rubix_t18.out
grep -q "PASS: -1.5 < -0.5 is TRUE" /tmp/rubix_t18.out
grep -q "ALL COMPILER FIXES VERIFIED" /tmp/rubix_t18.out
echo "       Test 18 PASSED!"

# 20. Test 19_http_server.ix (BSD Sockets Loopback HTTP/1.1 200 OK)
echo "[20/24] Testing examples/19_http_server.ix (BSD Sockets HTTP/1.1 Server)..."
./rubixc -r examples/19_http_server.ix -- --self-test > /tmp/rubix_t19_http.out
grep -q "HTTP/1.1 200 OK" /tmp/rubix_t19_http.out
grep -q "Hello from Rubix HTTP!" /tmp/rubix_t19_http.out
grep -q "ALL BSD SOCKET HTTP TESTS PASSED" /tmp/rubix_t19_http.out
echo "       Test 19 PASSED!"

# 21. Test 20_bounds_check.ix (Length-Prefixed Array Runtime Bounds Check)
echo "[21/24] Testing examples/20_bounds_check.ix (Runtime Array Bounds Guard)..."
set +e
./rubixc -r examples/20_bounds_check.ix > /tmp/rubix_t20_bounds.out 2>&1
BOUNDS_RC=$?
set -e
[ "$BOUNDS_RC" -eq 1 ]
grep -q "444" /tmp/rubix_t20_bounds.out
grep -q "Rubix Runtime Error: index out of bounds" /tmp/rubix_t20_bounds.out
echo "       Test 20 PASSED!"

# 22. Test Multi-Target Native Writers (-t windows PE64, -t macos Mach-O64, -t arm64 AArch64, -c ELF64 .o)
echo "[22/24] Testing Windows PE64, macOS Mach-O64, ARM64 ELF64 & Relocatable (-c)..."
./rubixc -t windows examples/01_hello.ix -o test_win_pe
file test_win_pe.exe | grep -q "PE32+ executable"
./rubixc -t macos examples/01_hello.ix -o test_mac_macho
file test_mac_macho | grep -q "Mach-O 64-bit x86_64 executable"
./rubixc -t arm64 examples/01_hello.ix -o test_arm64_elf
file test_arm64_elf | grep -q "ARM aarch64"
./rubixc -t arm64 examples/comprehensive_large_test.ix -o test_arm64_stress
file test_arm64_stress | grep -q "ARM aarch64"
./rubixc -c examples/01_hello.ix -o test_sep.o
file test_sep.o | grep -q "ELF 64-bit LSB relocatable"
./rubixc test_sep.o -o test_sep_bin
./test_sep_bin | grep -q "Hello from Rubix"
rm -f test_arm64_elf test_arm64_stress
echo "       Test 21 PASSED!"

# 23. Test Zero-Binutils Toolchain Independence (as & ld blocked)
echo "[23/24] Verifying Zero External as/ld Dependency..."
NO_BINUTILS_DIR="/tmp/rubix_no_binutils_$$"
mkdir -p "$NO_BINUTILS_DIR"
printf '#!/bin/sh\necho "FORBIDDEN external assembler invoked" >&2\nexit 127\n' > "$NO_BINUTILS_DIR/as"
printf '#!/bin/sh\necho "FORBIDDEN external linker invoked" >&2\nexit 127\n' > "$NO_BINUTILS_DIR/ld"
chmod +x "$NO_BINUTILS_DIR/as" "$NO_BINUTILS_DIR/ld"
PATH="$NO_BINUTILS_DIR:$PATH" ./rubixc -r examples/15_floats.ix -o /tmp/rubix_nobin_bin > /tmp/rubix_t22_nobin.out
grep -q "3.141592" /tmp/rubix_t22_nobin.out
rm -rf "$NO_BINUTILS_DIR" /tmp/rubix_nobin_bin
echo "       Test 22 PASSED!"

# 24. Test Full Self-Hosting Compiler (Stage 1 -> Stage 2 -> Stage 3 Fixed Point)
echo "[24/24] Testing rubixc_bootstrap Self-Hosting Fixed Point (Stage 1 -> Stage 2 -> Stage 3)..."
./rubixc -r rubixc_bootstrap/src/main.ix -o rubixc_boot_test > /tmp/rubix_t23_demo.out
grep -q "SELF-HOSTING MILESTONE ACHIEVED" /tmp/rubix_t23_demo.out
./rubix_compiler demo_prog.s -o demo_prog
set +e
./demo_prog
DEMO_RC=$?
set -e
[ "$DEMO_RC" -eq 210 ]
./rubixc_boot_test rubixc_bootstrap/src/main.ix /tmp/rubix_stage2.s > /dev/null
./rubix_compiler /tmp/rubix_stage2.s -o /tmp/rubix_stage2_bin
/tmp/rubix_stage2_bin rubixc_bootstrap/src/main.ix /tmp/rubix_stage3.s > /dev/null
diff -q /tmp/rubix_stage2.s /tmp/rubix_stage3.s
echo "       Test 23 (Stage 2 == Stage 3 Fixed Point) PASSED!"

# Clean up test output binaries
rm -f 01_hello 02_arithmetic 03_control_flow 04_functions 05_prime_numbers 06_arrays 07_types_and_logic 08_many_params 09_modules 10_safe_math 11_for_loops 12_stdlib large_system_test comprehensive_large_test 15_floats 16_structs 17_native_floats 18_compiler_fixes 19_http_server 20_bounds_check test_win_pe.exe test_mac_macho test_sep.o test_sep_bin rubixc_boot_test demo_prog.ix demo_prog.s demo_prog out out.o out.s /tmp/rubix_stage2.s /tmp/rubix_stage3.s /tmp/rubix_stage2_bin

echo "=================================================="
echo "    ALL 24 TESTS PASSED FOR RUBIX (.ix)!"
echo "=================================================="
