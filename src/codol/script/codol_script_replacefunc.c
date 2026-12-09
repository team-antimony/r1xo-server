/* replaceFunc( <old function>, <new function> ): every call of the old script function runs the new one instead, as
 * IW4x and Plutonium offer.
 *
 *     main() { replaceFunc( common_scripts\utility::flag_set, ::flag_set_with_print ); }
 *
 * How. A script function is a code position in the program buffer, and every way into one (a call, a thread, a
 * pointer call, a callback started from C) ends with the VM reading the function's first opcode. The builtin writes
 * opcode 0x8B (OP_R1Redirect, unused by the retained VM) over that first byte and records the old byte and the
 * target here. VM_ExecuteInternal treats an opcode above OP_count as a skipped byte; _scr_vm.asm now asks
 * CODOL_ScriptRedirect() first, which answers the replacement's code position, and the VM goes on there. The
 * caller's arguments are still on the stack, so the replacement's own prologue takes them, exactly as if it had been
 * called: a tail call. Only one byte is written, so a function as short as "f() {}" (2 bytes) is safe.
 *
 * Rules: both arguments must be script functions (::name or path::name), not builtins; replacing a function with
 * itself, or into a loop (a -> b, then b -> a), is refused; a function may be replaced again (the newest wins) and
 * restoreFunc( <old> ) gives it back. Records belong to one program buffer: a map change compiles the scripts again
 * into a new one, which starts with none. */
#ifdef CODOL_SERVER
#include "q_shared.h"
#include "qcommon.h"
#include "scr_vm.h"
#include "cscr_variable.h"
#include "cscr_stringlist.h"
#include "codol_script_extensions.h"
#include <ctype.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#define OP_R1_REDIRECT 0x8B
#define MAX_REDIRECTS  1024

typedef struct {
    const char *buffer; /* gScrVarPub.programBuffer when recorded */
    char *pos;          /* the old function's first opcode */
    unsigned char original;
    const char *target;
} codol_redirect_t;

static codol_redirect_t g_redirects[MAX_REDIRECTS];
static int g_count;

static void drop_stale(void)
{
    int i, kept = 0;
    for (i = 0; i < g_count; ++i)
        if (g_redirects[i].buffer == gScrVarPub.programBuffer &&
            *(const unsigned char *)g_redirects[i].pos == OP_R1_REDIRECT)
            g_redirects[kept++] = g_redirects[i];
    g_count = kept;
}

/* a record is live only while its byte still holds the redirect opcode: a recompiled buffer at the same address
 * (Scr_FreeScripts clears the records too) or another function at that offset never matches */
static codol_redirect_t *find(const char *pos)
{
    int i;
    for (i = 0; i < g_count; ++i)
        if (g_redirects[i].pos == pos && g_redirects[i].buffer == gScrVarPub.programBuffer &&
            *(const unsigned char *)pos == OP_R1_REDIRECT)
            return &g_redirects[i];
    return NULL;
}

/* Scr_FreeScripts (cscr_main.cpp): the program buffer is about to go */
void CODOL_ScriptRedirectsClear(void)
{
    g_count = 0;
}

/* the VM, on opcode 0x8B at pos: where to go on. A position this file did not patch (none: the opcode is not
 * emitted by the compiler) is skipped as the VM skips any unknown opcode. */
const char *CODOL_ScriptRedirect(const char *pos)
{
    codol_redirect_t *r = find(pos);
    return r ? r->target : pos + 1;
}

static int in_program(const char *p)
{
    return p && gScrVarPub.programBuffer && p >= gScrVarPub.programBuffer &&
           (!gScrVarPub.endScriptBuffer || p < gScrVarPub.endScriptBuffer);
}

static const char *function_param(unsigned index, const char *what)
{
    VariableValue *v;
    if (index >= gScrVmPub.outparamcount) {
        Scr_Error(va("replaceFunc: %s function missing", what));
        return NULL;
    }
    v = &gScrVmPub.top[-(int)index];
    if (v->type != VAR_FUNCTION) {
        Scr_ParamError(index, va("replaceFunc: the %s argument must be a script function (::name or path::name), "
                                 "not a %s", what, var_typename[v->type]));
        return NULL;
    }
    if (!in_program(v->u.codePosValue)) {
        Scr_ParamError(index, va("replaceFunc: the %s function is outside the script program", what));
        return NULL;
    }
    return v->u.codePosValue;
}

/* where a call of pos ends up now, following redirects (bounded) */
static const char *resolve(const char *pos)
{
    int hops;
    for (hops = 0; hops < MAX_REDIRECTS; ++hops) {
        codol_redirect_t *r = find(pos);
        if (!r) return pos;
        pos = r->target;
    }
    return NULL; /* a loop */
}

void GScr_ReplaceFunc(void)
{
    const char *old_pos, *new_pos;
    codol_redirect_t *r;
    if (Scr_GetNumParam() != 2) {
        Scr_Error("Usage: replaceFunc( <old function>, <new function> )");
        return;
    }
    old_pos = function_param(0, "old");
    new_pos = function_param(1, "new");
    if (!old_pos || !new_pos)
        return;
    drop_stale();
    if (resolve(new_pos) == old_pos || new_pos == old_pos) {
        Scr_Error("replaceFunc: the new function leads back to the old one (a loop)");
        return;
    }
    r = find(old_pos);
    if (!r) {
        if (g_count == MAX_REDIRECTS) {
            Scr_Error(va("replaceFunc: more than %d replaced functions", MAX_REDIRECTS));
            return;
        }
        r = &g_redirects[g_count++];
        r->buffer = gScrVarPub.programBuffer;
        r->pos = (char *)old_pos;
        r->original = *(const unsigned char *)old_pos;
    }
    r->target = new_pos;
    *(unsigned char *)old_pos = OP_R1_REDIRECT;
    Com_DPrintf(CON_CHANNEL_SCRIPT, "replaceFunc: code %d -> %d\n", (int)(old_pos - gScrVarPub.programBuffer),
                (int)(new_pos - gScrVarPub.programBuffer));
}

/* restoreFunc( <function> ): the function runs its own code again */
void GScr_RestoreFunc(void)
{
    const char *pos;
    codol_redirect_t *r;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: restoreFunc( <function> )");
        return;
    }
    pos = function_param(0, "replaced");
    if (!pos)
        return;
    r = find(pos);
    if (!r) {
        Scr_AddBool(qfalse);
        return;
    }
    *(unsigned char *)r->pos = r->original;
    *r = g_redirects[--g_count];
    Scr_AddBool(qtrue);
}

/* isFuncReplaced( <function> ) */
void GScr_IsFuncReplaced(void)
{
    const char *pos;
    if (Scr_GetNumParam() != 1) {
        Scr_Error("Usage: isFuncReplaced( <function> )");
        return;
    }
    pos = function_param(0, "checked");
    if (pos)
        Scr_AddBool(find(pos) != NULL);
}

/* -------------------------------------------------------------------------- */
/* getFunction( <scriptPath>, <funcName> ): runtime script-function lookup.   */
/* Scr_EndLoadScripts() frees gScrCompilePub.scriptsPos before scripts run,   */
/* so we snapshot every compiled (script, func) -> codePos into a flat C      */
/* table right before scriptsPos is cleared, and free it in Scr_FreeScripts.  */
/* -------------------------------------------------------------------------- */

typedef struct {
    uint32_t file_hash;
    uint32_t func_hash;
    uint32_t file_off;
    uint32_t func_off;
    const char *pos;
} codol_func_entry_t;

static const char *g_func_buffer = NULL;
static codol_func_entry_t *g_func_entries = NULL;
static size_t g_func_count = 0;
static size_t g_func_cap = 0;
static char *g_func_strings = NULL;
static size_t g_func_str_len = 0;
static size_t g_func_str_cap = 0;

static uint32_t fnv1a_lower(const char *s)
{
    uint32_t h = 2166136261u;
    while (*s) {
        h ^= (unsigned char)tolower((unsigned char)*s);
        h *= 16777619u;
        ++s;
    }
    return h;
}

static void canonicalize_script_path(const char *in, char *out, size_t out_sz)
{
    size_t i = 0, len;
    if (!in || out_sz == 0) {
        if (out_sz)
            out[0] = '\0';
        return;
    }
    while (*in == '/' || *in == '\\')
        ++in;
    while (*in && i + 1 < out_sz) {
        char c = *in++;
        if (c == '\\')
            c = '/';
        else
            c = (char)tolower((unsigned char)c);
        if (c == '/' && i > 0 && out[i - 1] == '/')
            continue;
        out[i++] = c;
    }
    out[i] = '\0';
    len = i;
    if (len >= 4 && !strcmp(out + len - 4, ".gsc"))
        out[len - 4] = '\0';
}

static void canonicalize_func_name(const char *in, char *out, size_t out_sz)
{
    size_t i = 0;
    if (!in || out_sz == 0) {
        if (out_sz)
            out[0] = '\0';
        return;
    }
    while (*in && i + 1 < out_sz)
        out[i++] = (char)tolower((unsigned char)*in++);
    out[i] = '\0';
}

static uint32_t intern_func_str(const char *s)
{
    size_t n = strlen(s) + 1;
    uint32_t off;
    if (g_func_str_len + n > g_func_str_cap) {
        size_t new_cap = g_func_str_cap ? g_func_str_cap * 2 : 16384;
        char *grown;
        while (new_cap < g_func_str_len + n)
            new_cap *= 2;
        grown = (char *)realloc(g_func_strings, new_cap);
        if (!grown)
            return UINT32_MAX;
        g_func_strings = grown;
        g_func_str_cap = new_cap;
    }
    off = (uint32_t)g_func_str_len;
    memcpy(g_func_strings + off, s, n);
    g_func_str_len += n;
    return off;
}

void CODOL_ScriptFunctionsClear(void)
{
    free(g_func_entries);
    free(g_func_strings);
    g_func_entries = NULL;
    g_func_strings = NULL;
    g_func_count = 0;
    g_func_cap = 0;
    g_func_str_len = 0;
    g_func_str_cap = 0;
    g_func_buffer = NULL;
}

void CODOL_ScriptFunctionsSnapshot(void)
{
    unsigned int file_var;

    CODOL_ScriptFunctionsClear();
    if (!gScrCompilePub.scriptsPos || !gScrVarPub.programBuffer)
        return;

    g_func_buffer = gScrVarPub.programBuffer;

    for (file_var = FindFirstSibling(gScrCompilePub.scriptsPos);
         file_var;
         file_var = FindNextSibling(file_var)) {
        unsigned int file_name_id = GetVariableName(file_var);
        const char *raw_file = file_name_id ? SL_ConvertToString(file_name_id) : NULL;
        unsigned int file_obj = FindObject(file_var);
        char canon_file[MAX_QPATH];
        uint32_t file_hash, file_off;
        unsigned int fn_var;

        if (!raw_file || !raw_file[0] || !file_obj)
            continue;
        canonicalize_script_path(raw_file, canon_file, sizeof(canon_file));
        if (!canon_file[0])
            continue;
        file_hash = fnv1a_lower(canon_file);
        file_off = intern_func_str(canon_file);
        if (file_off == UINT32_MAX)
            return;

        for (fn_var = FindFirstSibling(file_obj);
             fn_var;
             fn_var = FindNextSibling(fn_var)) {
            unsigned int fn_name_id, fn_obj, pos_id;
            const char *raw_fn;
            VariableValue val;
            char canon_fn[128];
            uint32_t func_off;

            if (GetValueType(fn_var) != VAR_POINTER)
                continue;
            fn_obj = FindObject(fn_var);
            if (!fn_obj)
                continue;
            pos_id = FindVariable(fn_obj, 1);
            if (!pos_id)
                continue;
            val = Scr_EvalVariable(pos_id);
            if (val.type != VAR_CODEPOS && val.type != VAR_DEVELOPER_CODEPOS)
                continue;
            if (!in_program(val.u.codePosValue))
                continue;

            fn_name_id = GetVariableName(fn_var);
            raw_fn = fn_name_id ? SL_ConvertToString(fn_name_id) : NULL;
            if (!raw_fn || !raw_fn[0])
                continue;

            canonicalize_func_name(raw_fn, canon_fn, sizeof(canon_fn));
            func_off = intern_func_str(canon_fn);
            if (func_off == UINT32_MAX)
                return;

            if (g_func_count == g_func_cap) {
                size_t new_cap = g_func_cap ? g_func_cap * 2 : 1024;
                codol_func_entry_t *grown = (codol_func_entry_t *)realloc(
                    g_func_entries, new_cap * sizeof(*grown));
                if (!grown)
                    return;
                g_func_entries = grown;
                g_func_cap = new_cap;
            }
            g_func_entries[g_func_count].file_hash = file_hash;
            g_func_entries[g_func_count].func_hash = fnv1a_lower(canon_fn);
            g_func_entries[g_func_count].file_off = file_off;
            g_func_entries[g_func_count].func_off = func_off;
            g_func_entries[g_func_count].pos = val.u.codePosValue;
            ++g_func_count;
        }
    }
}

void GScr_GetFunction(void)
{
    const char *raw_script, *raw_func;
    char canon_file[MAX_QPATH], canon_fn[128];
    uint32_t file_hash, func_hash;
    size_t i;

    if (Scr_GetNumParam() != 2) {
        Scr_Error("Usage: getFunction( <scriptPath>, <funcName> )");
        return;
    }
    raw_script = Scr_GetString(0);
    raw_func = Scr_GetString(1);
    if (!raw_script || !raw_script[0] || !raw_func || !raw_func[0] ||
        !gScrVarPub.programBuffer || g_func_buffer != gScrVarPub.programBuffer) {
        Scr_AddUndefined();
        return;
    }

    canonicalize_script_path(raw_script, canon_file, sizeof(canon_file));
    canonicalize_func_name(raw_func, canon_fn, sizeof(canon_fn));
    file_hash = fnv1a_lower(canon_file);
    func_hash = fnv1a_lower(canon_fn);

    for (i = 0; i < g_func_count; ++i) {
        const codol_func_entry_t *e = &g_func_entries[i];
        if (e->file_hash == file_hash && e->func_hash == func_hash &&
            !strcmp(g_func_strings + e->file_off, canon_file) &&
            !strcmp(g_func_strings + e->func_off, canon_fn)) {
            Scr_AddFunc(e->pos);
            return;
        }
    }
    Scr_AddUndefined();
}
#endif
