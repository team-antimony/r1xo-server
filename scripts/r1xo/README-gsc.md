# r1-server GSC: what it adds to the language

r1-server compiles GSC with the retained IW3 compiler, which knows neither a preprocessor nor `?:`. Before a file
reaches it, two passes rewrite the source; neither changes line numbers, so compile and runtime errors point at the
line you wrote. Everything here works in any script r1-server loads: gametype scripts, the `scripts/r1xo` tree and mods
(`cx_mod`).

## Preprocessor

Directives start a line. GSC's own `#include`, `#using_animtree` and `#animtree` are untouched.

| Directive | |
|---|---|
| `#define NAME` | defined; 1 in conditions; expands to nothing in code |
| `#define NAME text` | every `NAME` in the code becomes `text` |
| `#define NAME(a, b) text` | `NAME(x, y)` becomes `text` with `a` and `b` replaced by `x` and `y` (the `(` right after the name makes it function-like) |
| `#undef NAME` | forgets it |
| `#if expr` / `#elif expr` / `#else` / `#endif` | keeps or drops lines. `expr` is C's: integers, `defined(NAME)` / `defined NAME`, macros, `! ~ - +`, `* / %`, `+ -`, `< <= > >=`, `== !=`, `&`, `|`, `&&`, `\|\|`, parentheses. An undefined name is 0. The older `#if [!]isSyscallDefined <name>` still works |
| `#ifdef NAME` / `#ifndef NAME` | `#if defined(NAME)` / `#if !defined(NAME)` |
| `#insert "path"` | reads a header of directives (`#define` lists, `#if`) through the script roots; it may hold nothing else, so the file's line numbers stay right |
| `#error text` | stops loading with `text` |

Macro names are case-sensitive, as in C (GSC names are not): `#define TWICE(x)` leaves a function `twice` alone.
A use takes the definition in force on its own line, as in C: `#undef` or a redefinition further down does not
change the lines above it. A macro whose text is the name of a function-like macro is not rescanned into a call of
it (`#define F G` then `F(x)` stays `G(x)`).
A name is not expanded in strings, after `.` (fields), `::` (function pointers), `\` or before `::` / `\` (paths), or
after `#` / a prefix `%` (animtrees, animations). Each file starts with no macros of its own. Predefined, for `#if`
only (never expanded in code): `R1_SERVER` (1) and `R1_GSC` (the version of this API, 1).

```c
#insert "maps/mp/gametypes/_mymod.gsh"   // #define MAX_LIVES 3 ...
#define SQ(x) ((x) * (x))
#if R1_GSC >= 1
#define HAVE_REPLACEFUNC 1
#endif
```

## Paths with /

`common_scripts/utility::flag_set` and `#include common_scripts/utility;` work like the backslash spelling. A run
`name/name/...` counts as a path only when `::` follows it at once or it is the operand of `#include` /
`#using_animtree`; `a / b` and `a/b` stay divisions.

## Ternary

`cond ? a : b`, with C's precedence (lower than every binary operator, right-associative). Only the branch taken is
evaluated, so `isDefined(x) ? x.y : 0` is safe. It is rewritten into a call of a function added to the end of the
file (`__r1_ternary_N(cond, locals...)` with `if (cond) return a; return b;`), called on the same `self`. A runtime
error inside a branch is therefore reported in that function, at the end of the file, not on the line of the `?`.
Each ternary costs one pass over the file when it is loaded, so thousands of them in one file slow its load.

## replaceFunc

| Function | |
|---|---|
| `replaceFunc( <old>, <new> )` | every call of the script function `old` (a call, a thread, a pointer call, a callback from the engine) runs `new` with the same arguments and `self`. Both are function pointers (`::name`, `path\file::name`); builtins cannot be replaced. A second `replaceFunc` on the same function replaces the first; a loop (a -> b -> a) is refused |
| `restoreFunc( <f> )` | `f` runs its own code again; true when it was replaced |
| `isFuncReplaced( <f> )` | true / false |

```c
main()
{
    replaceFunc( common_scripts\utility::flag_set, ::flag_set_with_print );
}

flag_set_with_print( flagname )
{
    print( "Flag set: " + flagname );
    level.flag[ flagname ] = 1;
    level notify( flagname );
    common_scripts\utility::set_trigger_flag_permissions( flagname );
}
```

A pointer to a builtin (`::getEnt`) is a small generated script function that calls the builtin, so
`replaceFunc` on it changes only calls made through such pointers in that file, not the builtin itself.

How it works: `replaceFunc` writes opcode 0x8B over the first opcode of `old` and the VM, on that opcode, goes on at
`new` (`src/codol/script/codol_script_replacefunc.c`, `src/asmsource/_scr_vm.asm`). Calls already running in `old`
finish there. Replacements last until the scripts are compiled again (a map change, `map_restart`).

## Builtins

On top of CoD4x's library (`strTok`, `strRepl`, `toLower`, `getSubStr`, `fs_fopen`, `sha256`, `getRealTime`, ...):

| Function | |
|---|---|
| `typeOf( value )` | `"undefined"`, `"int"`, `"float"`, `"string"`, `"istring"`, `"vector"`, `"array"`, `"struct"`, `"entity"`, `"function"`, `"animation"`, ... |
| `strFind( s, search [, start] )` | the index of the first `search` at or after `start`, -1 when there is none |
| `strStartsWith( s, prefix )` / `strEndsWith( s, suffix )` | true / false |
| `strTrim( s )` | without leading and trailing spaces, tabs and line breaks |

## r1xo\util

`#include r1xo\util;` (this tree, `scripts/r1xo/r1xo/util.gsc`). For lists indexed 0 .. size - 1; each returns a new array:
`arrayContains`, `arrayIndexOf`, `arrayRemoveValue`, `arrayRemoveIndex`, `arrayCombine`, `arrayReverse`,
`arraySlice( list, start [, end] )`, `arrayFilter( list, ::predicate )`, `arrayMap( list, ::fn )`, `arrayRandom`,
`arrayShuffle`, `strJoin( list [, separator] )`, `strRepeat( s, count )`, `strPadLeft( s, length [, pad] )`,
`clampValue( value, low, high )`.

## Tests

- `make test` builds `tests/test_codol_script_lower.cpp`: the ternary, macro and `#if` cases.
- A headless server run with a test mod covers every item above in the running VM, `replaceFunc` on a two-byte
  function included.
