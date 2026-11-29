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
#endif
