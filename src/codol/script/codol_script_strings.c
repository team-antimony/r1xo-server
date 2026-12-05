/* String and type builtins r1-server adds to CoD4x's library (r1-mod's GSC API; docs in r1-server's
 * scripts/r1/README-gsc.md):
 *   typeOf( value )                     "undefined", "int", "float", "string", "istring", "vector", "array", "struct",
 *                                       "entity", "function", "animation", "thread", ...: var_typename's name, with
 *                                       objects told apart
 *   strFind( string, search [, start] ) index of the first occurrence at or after start, -1 when there is none
 *   strStartsWith( string, prefix )     true / false
 *   strEndsWith( string, suffix )       true / false
 *   strICmp( string, string )           case-insensitive compare: 0 when equal, else <0 / >0
 *   strTrim( string )                   without leading and trailing spaces, tabs and line breaks
 * Strings are compared byte for byte (case-sensitive), as isSubStr does, except strICmp. */
#ifdef CODOL_SERVER
#include "q_shared.h"
#include "qcommon.h"
#include "scr_vm.h"
#include "cscr_variable.h"
#include <string.h>

void GScr_TypeOf(void)
{
    unsigned type;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: typeOf( <value> )");
        return;
    }
    type = Scr_GetType(0);
    switch (type) {
    case VAR_UNDEFINED: Scr_AddString("undefined"); return;
    case VAR_INTEGER: Scr_AddString("int"); return;
    case VAR_FLOAT: Scr_AddString("float"); return;
    case VAR_STRING: Scr_AddString("string"); return;
    case VAR_ISTRING: Scr_AddString("istring"); return;
    case VAR_VECTOR: Scr_AddString("vector"); return;
    case VAR_FUNCTION: Scr_AddString("function"); return;
    case VAR_ANIMATION: Scr_AddString("animation"); return;
    case VAR_POINTER: {
        /* an object: its own type tells an array from a struct or an entity */
        unsigned id = gScrVmPub.top[0].u.pointerValue;
        unsigned objtype = Scr_GetObjectType(id);
        Scr_AddString(objtype == VAR_ARRAY ? "array" : objtype == VAR_ENTITY ? "entity" :
                      objtype == VAR_OBJECT ? "struct" : var_typename[objtype]);
        return;
    }
    default:
        Scr_AddString(type < VAR_COUNT ? var_typename[type] : "unknown");
    }
}

void GScr_StrFind(void)
{
    const char *s, *sub, *hit;
    int start = 0, n = Scr_GetNumParam(), len;
    if (n != 2 && n != 3) {
        Scr_Error("Usage: strFind( <string>, <search> [, <start>] )");
        return;
    }
    s = Scr_GetString(0);
    sub = Scr_GetString(1);
    len = (int)strlen(s);
    if (n == 3)
        start = Scr_GetInt(2);
    if (start < 0)
        start = 0;
    if (start > len || !*sub) {
        Scr_AddInt(*sub || start > len ? -1 : start);
        return;
    }
    hit = strstr(s + start, sub);
    Scr_AddInt(hit ? (int)(hit - s) : -1);
}

void GScr_StrStartsWith(void)
{
    const char *s, *p;
    if (Scr_GetNumParam() != 2) {
        Scr_Error("Usage: strStartsWith( <string>, <prefix> )");
        return;
    }
    s = Scr_GetString(0);
    p = Scr_GetString(1);
    Scr_AddBool(!strncmp(s, p, strlen(p)));
}

void GScr_StrEndsWith(void)
{
    const char *s, *p;
    size_t ls, lp;
    if (Scr_GetNumParam() != 2) {
        Scr_Error("Usage: strEndsWith( <string>, <suffix> )");
        return;
    }
    s = Scr_GetString(0);
    p = Scr_GetString(1);
    ls = strlen(s);
    lp = strlen(p);
    Scr_AddBool(lp <= ls && !memcmp(s + ls - lp, p, lp));
}

void GScr_StrICmp(void)
{
    if (Scr_GetNumParam() != 2) {
        Scr_Error("Usage: strICmp( <string>, <string> )");
        return;
    }
    Scr_AddInt(Q_stricmp(Scr_GetString(0), Scr_GetString(1)));
}

void GScr_StrTrim(void)
{
    const char *s, *e;
    char buf[1024];
    size_t n;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: strTrim( <string> )");
        return;
    }
    s = Scr_GetString(0);
    while (*s == ' ' || *s == '\t' || *s == '\r' || *s == '\n')
        ++s;
    e = s + strlen(s);
    while (e > s && (e[-1] == ' ' || e[-1] == '\t' || e[-1] == '\r' || e[-1] == '\n'))
        --e;
    n = (size_t)(e - s);
    if (n >= sizeof(buf)) {
        Scr_Error("strTrim: the string is longer than 1023 characters");
        return;
    }
    memcpy(buf, s, n);
    buf[n] = 0;
    Scr_AddString(buf);
}
#endif
