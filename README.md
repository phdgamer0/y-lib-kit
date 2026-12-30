# y-lib-kit

One header, `ymmlib.hpp`, for writing a y-- library. A function, value or class is declared once, with parameter
names, types and a doc line. From that declaration come the binding, the argument check at run time, and a
description file that tools read.

```cpp
#include "ymmlib.hpp"
using namespace ymmlib;

extern "C" void YlangLoadModule(std::shared_ptr<Env> env, const std::vector<std::string> &symbols) {
	Module m(env, symbols, "Audio", "Sound playback.");
	m.fn("Clamp", {{"x", "float"}, {"lo", "float"}, {"hi?", "float"}}, "float", "x limited to lo..hi.",
		[](Args &a) { return Value::Float(...); });
	m.value("RATE", Value::Int(48000), "int", "Default sample rate.");

	Class &S = m.cls("Sound", "A loaded sound.");
	S.resource([](void *p) { /* free p */ });   // adds close(), closed() and the destructor
	S.ctor({{"path", "str"}}, "Load a file.", [](Args &a) -> void * { return /* the C object */; });
	S.method("play", {}, "None", "Start playback.", [](Args &a) { auto *s = a.handle<ma_sound>(); ...; return Value::None(); });
	m.finish();
}
```

## Types

The strict-mode type syntax: `int`, `float` (an int is accepted), `num`, `str`, `bool`, `bigint`, `any`, `json` (None, bool, int, bigint,
float, str, a list of json, a dict of str to json; a parameter of this type is checked deeply), `list`,
`list[T]` (every element is checked), `set[T]`, `dict`, `tuple`, `vector`, `function`, a class name, and
`A | B`. A parameter name ending in `?` is optional; ask with `a.has(i)`.

A wrong call raises before the implementation runs:
`KitTest.Add: argument 2 'b' must be int, got str`.

## Resources

A class with `resource(release)` owns a C object. `release` runs exactly once: from `close()`, from `delete o`,
or when the last reference dies (scope end, reassignment, removal from a list, an exception passing through,
program end). After that every method raises `ValueError: <Class> is closed`. A copy `$o` shares the resource;
closing either closes both. `a.handle<T>()` is the resource of `self`, `a.handle<T>(i, Class)` that of argument i.
`Class::make(ptr)` builds an object inside the library, for a function that returns one.

## Calling back into y--

`Caller call = m.caller();` then `call(fn, {args...}, a.line, a.col)` runs a y-- function value and returns its
result; an error it raises comes out as a C++ exception. Declare the parameter as `function`. The VM is not
thread-safe: a library that uses other threads must bring the call back to the thread that runs the program.

## Description file and manifest

`YMM_LIB_DESCRIBE=<folder> ymm prog.ymm`, where `prog.ymm` imports the library, writes two files into the folder:

- `<Module>.json`: every function, value, enum, class, constructor and method with parameter names, types, optional flags,
  result type, doc line, `static`, and `sig`, a row in the notation of the strict checker's tables
  (`@Audio.Clamp(float, float, float?) -> float`).
- `ylib.json`: the library manifest, the same data plus `name`, `version`, `kind` (`"cpp"`), `entry` (`liby-audio.so`),
  `abi` (`YLANG_ABI_VERSION` of the headers it was built with) and `dependencies` (`{"Other": ">=0.1.0"}`).
  `yenv submit` and `yenv install` read it. Set the version with `-DYLIB_VERSION="0.1.0"` at build time or
  `m.version("0.1.0")`; name needed libraries with `m.depends("Other", ">=0.1.0")`.

Extra description for what a row cannot say:

- `cls.property("size", "int", "doc", readonly)`: a field the constructor sets on `a.self()`; listed under the class as `properties`.
- a parameter named `"@out"`: a reference out-parameter (`f(@x)`); the function assigns through it. Listed with `"ref": true`;
  the guard does not type-check it.
- every static function carries `"static": true`.

The language server reads these files; no man page is parsed.

## Test

`test/run.sh /path/to/y---lang` builds `test/module.cpp` and runs `test/test.ymm` on the VM, from `.ymc` and as a
native executable (`ymm -t`), and checks the description file.

A library is tested with `libtest.sh <library folder> <y---lang folder>`: it builds the library, runs every `tests/*.ymm` on the VM, from `.ymc` and
natively against its `.expected` file, and writes `docs/`. `NEW=1` writes the missing `.expected` files. Notes:

- Only the files directly in `tests/` run; a program for the VM alone goes into a folder (`tests/vmonly/`) and is run by hand.
- `tests/LIBS` names other libraries a test imports, one sibling folder per line; they must be built already, with the same ABI.
- A strict test reads the types from the description that an earlier test wrote, so one test that is not strict must come before it in the alphabet
  (`doc.ymm` before `strict.ymm`).
- `tests/NAME.ignore` holds `grep -E` patterns for lines that a library prints by itself and that differ between systems (a random number of the C++
  library). On Windows those lines are left out of the output and of `NAME.expected`. On Linux and macOS the file is not used and `NAME.expected` is compared whole.
- A test that cannot run on a machine (no display, GPU or sound device) prints `SKIP reason` and returns. The lines before it must still match, and the
  last line of the script names the test. A native build that the language refuses as VM-only on this platform (tasks with Visual Studio) is reported the same way.

## Windows

A library builds with Visual Studio (`cl`) into `y-<name>.dll`. A DLL must know every symbol at link time, so it is linked against nothing of ymm:
`ymm.exe`, and a program made by `ymm -t`, export `ylang_host()`, a table of the functions and shared variables that a library uses (`include/ylang/library_host.hpp`).
`ymmlib.hpp` defines `YLANG_LIBRARY` before it includes the headers of ymm; with `cl` that switches the table on. A library that does not use `ymmlib.hpp`
defines `YLANG_LIBRARY` itself, before the first header of ymm (`/DYLANG_LIBRARY`). Linux and macOS are not affected.

Build options, as yenv gives them: `-GNinja`, `cl` for C and C++, `/DNOMINMAX /DWIN32_LEAN_AND_MEAN /utf-8 /bigobj /Zc:__cplusplus` for C++.

Test: `libtest.sh` also runs from git's bash in a shell where `cl` and `ninja` are found. The workflow `.github/workflows/windows.yml` builds ymm once
per commit and then each library on `windows-latest` and `windows-2022`:

    gh workflow run windows.yml -R phdgamer0/y-lib-kit -f ymm=<branch or commit of y---lang> -f branch=<branch of the libraries> -f libs="json toml"

What differs from Linux: no `S_ISDIR`, `arpa/inet.h`, `timegm` or `libm` (use `S_IFMT`, winsock2, `_mkgmtime`, nothing); an open file cannot be removed
or renamed, so a test closes a file before it deletes it; a library that needs a system package (zlib, SQLite, curl) downloads the source with `FetchContent`
and links it statically when `find_package` finds nothing.

## Limits

- Strict mode (`#mode=strict`) reads the types of a library from `ylib.json` or `<Module>.json` next to it (`yenv install`
  puts them there). Without one of them a call is refused (`S0027 no-signature`).
- A method taken as a value (`let f = o.m`) loses its object in the VM; the kit reports it instead of crashing.
- `dict[K, V]`, `tuple` and `function` types are checked by kind only, not by their inner types.
