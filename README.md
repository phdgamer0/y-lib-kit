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

The strict-mode type syntax: `int`, `float` (an int is accepted), `num`, `str`, `bool`, `bigint`, `any`, `list`,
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

## Description file

`YMM_LIB_DESCRIBE=<folder> ymm prog.ymm`, where `prog.ymm` imports the library, writes `<folder>/<Module>.json`:
every function, value, class, constructor and method with parameter names, types, optional flags, result type,
doc line, and `sig`, a row in the notation of the strict checker's tables (`@Audio.Clamp(float, float, float?) -> float`).
The language server reads this file; no man page is parsed.

## Test

`test/run.sh /path/to/y---lang` builds `test/module.cpp` and runs `test/test.ymm` on the VM, from `.ymc` and as a
native executable (`ymm -t`), and checks the description file.

## Limits

- Strict mode (`#mode=strict`) refuses an external library today (`S0027 no-signature`). The checker has to learn
  to read the description file; until then a strict file cannot import a kit library.
- A method taken as a value (`let f = o.m`) loses its object in the VM; the kit reports it instead of crashing.
- `dict[K, V]`, `tuple` and `function` types are checked by kind only, not by their inner types.
