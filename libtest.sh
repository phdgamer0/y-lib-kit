#!/usr/bin/env bash
# Build one library and check it: every tests/*.ymm must print its .expected on the VM, from .ymc and as a native
# executable (ymm -t); then the manual in docs/ is rewritten from the library's own description.
# usage: libtest.sh <library folder> <y---lang folder>      NEW=1 writes missing .expected files from the VM run
#        BUILD_ONLY=1 stops after the build. On Windows: from git's bash, in a terminal where cl (Visual Studio) and ninja are found
set -u
kit=$(cd "$(dirname "$0")" && pwd); lib=$(cd "${1:?library folder}" && pwd); R=$(cd "${2:?y---lang folder}" && pwd)
out='liby-*.so'; opt=(); lines=cat; ign=
case $(uname -s) in MINGW* | MSYS*)
	kit=$(cygpath -m "$kit"); lib=$(cygpath -m "$lib"); R=$(cygpath -m "$R"); out='y-*.dll'; lines='sed s/\r$//'; ign=1
	# the options that yenv gives a library on Windows (Yenv/src/cli.cpp)
	opt=(-GNinja -DCMAKE_C_COMPILER=cl -DCMAKE_CXX_COMPILER=cl "-DCMAKE_CXX_FLAGS_INIT=/DYLANG_LIBRARY /DNOMINMAX /DWIN32_LEAN_AND_MEAN /utf-8 /bigobj /Zc:__cplusplus") ;;
esac
Y=$R/build/release/ymm; b=$lib/build; mkdir -p "$b"
cmake -S "$lib" -B "$b" -DCMAKE_BUILD_TYPE=Release -DYLANG_DIR="$R" -DYLIB_KIT_DIR="$kit" ${opt[@]+"${opt[@]}"} > "$b/cfg.log" 2>&1 || { grep -iE "error|could not" -A4 "$b/cfg.log" | head -20; echo "FAIL configure"; exit 1; }
nice cmake --build "$b" --parallel 4 > "$b/build.log" 2>&1; rc=$?
grep -E "error|warning: |unresolved" -A3 "$b/build.log" | grep -v "_deps/" | head -30
[ $rc = 0 ] || { echo "FAIL build"; exit 1; }
ls "$b"/$out > /dev/null 2>&1 || { echo "FAIL build"; exit 1; }
[ -z "${BUILD_ONLY:-}" ] || { echo "$(basename "$lib"): built"; exit 0; }
w=$(mktemp -d); trap 'rm -rf "$w"' EXIT
[ "$out" = 'liby-*.so' ] || w=$(cygpath -m "$w")
cp "$b"/$out "$w"/; cp -r "$lib"/tests/. "$w"/
# tests/LIBS names other libraries the tests import (one sibling folder per line); they must be built already
[ -f "$lib/tests/LIBS" ] && for dep in $(tr -d '\r' < "$lib/tests/LIBS"); do cp "$lib/../$dep"/build/$out "$w"/ || { echo "FAIL: build $dep first"; exit 1; }; done
cd "$w"
# program output only: compile diagnostics (printed before a run, ending in "warning: x.ymm (N warnings)") and the
# finish line are dropped, as the language's own transpile tests do; the lint changes without the program changing
# tests/NAME.ignore, on Windows only: grep -E patterns of lines that a library prints by itself and that change between systems; they are left out of the program output and of the .expected file (which keeps them for Linux and macOS)
drop() { if [ -n "$ign" ] && [ -f "$x.ignore" ]; then grep -a -v -E -f "$x.ignore"; else cat; fi; }
clean() { $lines | grep -a -v "Program finished" | drop | awk '{ buf = buf $0 "\n" } /^warning: .*\([0-9]+ warnings?\)$/ { buf = "" } END { printf "%s", buf }'; }
fail=0; n=0
for t in *.ymm; do
	n=$((n + 1)); x=${t%.ymm}
	YMM_LIB_DESCRIBE=$w timeout 60 "$Y" "$t" 2>&1 | clean > "$x.vm"
	[ -f "$x.expected" ] || { [ -n "${NEW:-}" ] && cp "$x.vm" "$lib/tests/$x.expected" && cp "$x.vm" "$x.expected" && echo "new: $x.expected"; }
	# a test that cannot run on this machine (no display, GPU or sound device) prints "SKIP reason" and returns: the lines before it must still match
	k=$(grep -a -n '^SKIP ' "$x.vm" | head -1 | cut -d: -f1); cmpn=999999999
	[ -z "$k" ] || { cmpn=$((k - 1)); skipped="${skipped:-} $x"; echo "skip $x after $cmpn line(s): $(sed -n "${k}p" "$x.vm")"; }
	diff -a --strip-trailing-cr <(drop < "$x.expected" | head -n $cmpn) <(head -n $cmpn "$x.vm") > "$x.diff" 2>&1 || { echo "FAIL $x (vm)"; head -8 "$x.diff"; fail=1; continue; }
	timeout 60 "$Y" -c "$t" > /dev/null 2>&1; timeout 60 "$Y" "$x.ymc" 2>&1 | clean > "$x.b"
	cmp -s "$x.vm" "$x.b" || { echo "FAIL $x (ymc)"; diff "$x.vm" "$x.b" | head -6; fail=1; }
	timeout 900 "$Y" -t "$t" > "$x.build" 2>&1 || { rc=$?; grep -q "VM-only on this platform" "$x.build" && { echo "skip native $x: the language builds no tasks natively here"; nonative="${nonative:-} $x"; continue; }; echo "FAIL $x (native build, rc=$rc$([ $rc = 124 ] && echo ': over 900 s'))"; tail -3 "$x.build"; fail=1; continue; }
	timeout 60 ./"$x" 2>&1 | clean > "$x.n"
	cmp -s "$x.vm" "$x.n" || { echo "FAIL $x (native)"; diff "$x.vm" "$x.n" | head -6; fail=1; }
done
# only the modules this folder builds: a test may import other libraries, which describe themselves too (on Windows none: the manual is the one from Linux)
[ "$out" = 'liby-*.so' ] && for j in $(grep -l "\"module\":" *.json 2>/dev/null); do
	mod=$(basename "$j" .json | tr A-Z a-z); [ -f "$b/liby-$mod.so" ] && python3 "$kit/gen_docs.py" "$j" "$lib/docs"
done
[ $fail = 0 ] && echo "$(basename "$lib"): $n test program(s) pass on vm, ymc, native${skipped:+ (skipped after their first lines:$skipped)}${nonative:+ (no native build, VM-only here:$nonative)}"
exit $fail
