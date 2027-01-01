# r1xo-server GSC Extensions

`r1xo-server` compiles GSC with the retained IW3 compiler, which lacks a preprocessor and ternary operator (`?:`). Before compilation, two source-preserving passes rewrite your script **without changing line numbers**, so compile and runtime errors still point to the exact line you wrote.

Everything below works in every script the server loads: gametypes, `scripts/r1xo`, overlays, and `cx_mod` mods.

## Quick reference

| Feature | Syntax / Example | Notes |
|---|---|---|
| **Preprocessor** | `#define`, `#if`, `#insert` | Case-sensitive macros; line numbers preserved |
| **Forward-slash paths** | `#include common_scripts/utility;` | Equivalent to `\`; division (`a / b`) unaffected |
| **Ternary operator** | `isDefined(x) ? x.y : 0` | True short-circuit; C precedence |
| **Live function hooking** | `replaceFunc(old, new)` | Script functions only; resets on map reload |
| **Extra builtins** | `typeOf`, `strFind`, `strTrim`, `strStartsWith`, `strEndsWith` | Added on top of CoD4x builtins |
| **Utility library** | `#include r1xo\util;` | 15 non-mutating array, string, and math helpers |

## Preprocessor

Directives must start a line. GSC's built-in `#include`, `#using_animtree`, and `#animtree` are untouched.

| Directive | Behavior |
|---|---|
| `#define NAME` | Defines `NAME` (`1` in `#if` conditions; expands to nothing in code) |
| `#define NAME text` | Replaces `NAME` with `text` |
| `#define NAME(a, b) text` | Function-like macro (`(` must immediately follow `NAME`) |
| `#undef NAME` | Removes `NAME` from that line onward |
| `#if expr` / `#elif expr` / `#else` / `#endif` | Keeps or drops lines using C expressions: integers, `defined(NAME)`, macros, `! ~ - +`, `* / %`, `+ -`, `< <= > >=`, `== !=`, `&`, `\|`, `&&`, `\|\|`, `()`. Undefined names evaluate to `0`. Legacy `#if [!]isSyscallDefined <name>` still works. |
| `#ifdef NAME` / `#ifndef NAME` | Shorthand for `#if defined(NAME)` and `#if !defined(NAME)` |
| `#insert "path"` | Loads a **directive-only** header (`#define`, `#if`) via the script roots so line numbers never drift |
| `#error text` | Aborts script load immediately with `text` |

### Expansion rules

- **Case-sensitive:** Unlike GSC identifiers, macros are case-sensitive (`#define TWICE(x)` does not touch a function named `twice`).
- **Top-down scope:** Each line uses the definitions active on that line; each file starts with an empty macro table.
- **No accidental rescan:** A macro expanding to a function-like macro's name is not rescanned into a call (`#define F G` leaves `F(x)` as `G(x)`).
- **Safe exclusions:** Never expands inside strings, after `.`, `::`, `\`, `#`, or `%`, or before `::` or `\`.
- **Predefined `#if` constants:** `R1_SERVER` (`1`) and `R1_GSC` (`1`) work inside `#if` only and never expand in regular code.

```c
#insert "maps/mp/gametypes/_mymod.gsh"   // directive-only header (#define MAX_LIVES 3 ...)
#define SQ(x) ((x) * (x))

#if R1_GSC >= 1
#define HAVE_REPLACEFUNC 1
#endif
```

## Forward-slash paths (`/`)

`common_scripts/utility::flag_set` and `#include common_scripts/utility;` work identically to backslashes (`\`).

- A `name/name/...` sequence is treated as a path **only** when followed immediately by `::` or used with `#include` / `#using_animtree`.
- Normal division (`a / b` and `a/b`) is unaffected.

## Ternary operator (`?:`)

`cond ? a : b` follows standard C precedence (lower than all binary operators, right-associative) with **true short-circuit evaluation** — `isDefined(x) ? x.y : 0` never reads `x.y` when `x` is undefined.

> [!NOTE]
> **Implementation caveat:** Each ternary lowers into a helper function appended at the end of the file (`__r1_ternary_N(cond, locals...)`) called on the same `self`. Runtime errors inside a branch report at end-of-file, and thousands of ternaries in one file will slow down script load.

## Runtime function hooking (`replaceFunc`)

Hook or wrap stock script functions without copying entire files.

| Function | Behavior |
|---|---|
| `replaceFunc( <old>, <new> )` | Redirects all calls, threads, pointer calls, and engine callbacks targeting script function `old` to `new` (same args and `self`). Re-replacing updates the target; cycles (`a -> b -> a`) are rejected. |
| `restoreFunc( <fn> )` | Restores `fn` to its original bytecode. Returns `true` if it was replaced. |
| `isFuncReplaced( <fn> )` | Returns `true` if `fn` currently has an active replacement. |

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

### Limits & lifecycle

- **Script functions only:** Engine builtins cannot be replaced. Taking a pointer to a builtin (`::getEnt`) creates a tiny per-file wrapper, so replacing it only affects pointer calls in that file.
- **How it works:** Writes opcode `0x8B` over the first opcode of `old` (`src/codol/script/codol_script_replacefunc.c`, `src/asmsource/_scr_vm.asm`). Calls already executing in `old` finish normally.
- **Lifetime:** Active until scripts recompile (map change or `map_restart`).

## Extra builtins

Added on top of CoD4x's library (`strTok`, `strRepl`, `toLower`, `getSubStr`, `fs_fopen`, `sha256`, `getRealTime`, etc.):

| Function | Behavior |
|---|---|
| `typeOf( value )` | Returns `"undefined"`, `"int"`, `"float"`, `"string"`, `"istring"`, `"vector"`, `"array"`, `"struct"`, `"entity"`, `"function"`, or `"animation"` |
| `strFind( s, search [, start] )` | 0-based index of the first `search` at or after `start`, or `-1` |
| `strStartsWith( s, prefix )` / `strEndsWith( s, suffix )` | Returns `true` or `false` |
| `strTrim( s )` | Strips leading and trailing spaces, tabs, and line breaks |

## Standard utility library (`#include r1xo\util;`)

Lives in `scripts/r1xo/r1xo/util.gsc`. All array helpers expect 0-indexed lists (`0 .. size - 1`) and return a **new** array without mutating the input:

- **Search & remove:** `arrayContains`, `arrayIndexOf`, `arrayRemoveValue`, `arrayRemoveIndex`
- **Transform & slice:** `arrayCombine`, `arrayReverse`, `arraySlice( list, start [, end] )`, `arrayRandom`, `arrayShuffle`
- **Higher-order:** `arrayFilter( list, ::predicate )`, `arrayMap( list, ::fn )`
- **Strings & math:** `strJoin( list [, separator] )`, `strRepeat( s, count )`, `strPadLeft( s, length [, pad] )`, `clampValue( value, low, high )`

## Verification tests

- **Unit tests:** `make test` builds `tests/test_codol_script_lower.cpp` (covers macros, `#if`, and ternary lowering).
- **VM integration:** A headless server run with a test mod verifies every feature above in the live VM, including `replaceFunc` on a two-byte function.
