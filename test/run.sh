#!/usr/bin/env bash
# builds the test library and checks it on the VM, from bytecode and as a native executable, plus the description file
# usage: test/run.sh /path/to/y---lang
set -eu
here=$(cd "$(dirname "$0")" && pwd); R=$(cd "${1:?path of y---lang}" && pwd); Y=$R/build/release/ymm
w=$(mktemp -d); trap 'rm -rf "$w"' EXIT; cd "$w"
g++ -std=c++17 -O1 -fPIC -shared -Wall -Wextra -Wno-unused-parameter -isystem "$R/include" -isystem "$R/include/ylang" -isystem "$R/src" "$here/module.cpp" -o liby-kittest.so
cp "$here/test.ymm" .
clean() { grep -a -v "Program finished" | awk '{ buf = buf $0 "\n" } /^warning: .*\([0-9]+ warnings?\)$/ { buf = "" } END { printf "%s", buf }'; }
YMM_LIB_DESCRIBE=$w "$Y" test.ymm 2>&1 | clean > vm.out
"$Y" -c test.ymm > /dev/null; "$Y" test.ymc 2>&1 | clean > ymc.out
"$Y" -t test.ymm > /dev/null 2>&1; ./test 2>&1 | clean > native.out
fail=0
diff "$here/test.expected" vm.out || { echo "FAIL vm"; fail=1; }
cmp -s vm.out ymc.out || { echo "FAIL ymc differs"; fail=1; }
cmp -s vm.out native.out || { echo "FAIL native differs"; diff vm.out native.out | head; fail=1; }
python3 -c "import json,sys; d=json.load(open('KitTest.json')); assert len(d['functions'])==11 and d['enums'][0]['name']=='Shade' and len(d['classes'][-1]['statics'])==2 and d['classes'][0]['resource'] and d['functions'][0]['sig']=='@KitTest.Add(int, int) -> int', d" || { echo "FAIL description"; fail=1; }
python3 -c "import json; d=json.load(open('ylib.json')); assert d['name']=='KitTest' and d['kind']=='cpp' and d['entry']=='liby-kittest.so' and d['version']=='0.2.0' and d['abi']>=1 and d['dependencies']=={'Other': '>=0.1.0'} and d['classes'][0]['properties'][0]['name']=='capacity' and any(p.get('ref') for f in d['functions'] for p in f['params']) and d['classes'][-1]['statics'][0]['static'], d" || { echo "FAIL manifest"; fail=1; }
[ -n "${KEEP:-}" ] && cp vm.out KitTest.json "$KEEP"/
[ $fail = 0 ] && echo "kit test: pass (vm, ymc, native, description)"
exit $fail
