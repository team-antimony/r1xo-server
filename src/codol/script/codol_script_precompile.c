/* GSC preprocessor directives. Preserve source offsets by blanking excluded
 * text, rather than wrapping it in comments that its own comments can close.
 *   #if <expr> / #ifdef NAME / #ifndef NAME / #elif <expr> / #else / #endif
 *       expressions as C's over integers, defined(NAME) and macros
 *       (codol_script_macros.cpp); the retained "[!]isSyscallDefined <name>"
 *       form still works
 *   #define NAME [text] / #define NAME(a, b) text / #undef NAME
 *       the macros codol_script_lower.cpp expands through the file's code
 *   #insert "path"   a header of directives (#define lists), read through the
 *       script roots; it may not hold code, so line numbers stay the file's
 *   #error text      stops the load with the text
 * GSC's own #include, #using_animtree and #animtree are left alone. Every
 * directive line is blanked, so the compiler never sees one. */
#ifdef CODOL_SERVER
#include "q_shared.h"
#include "qcommon.h"
#include "cmd.h"
#include "scr_vm.h"
#include "codol_script_precompile.h"
#include "codol_script_lower.h"
#include <string.h>
#include <stdlib.h>

typedef struct {
    int parent_active, condition, saw_else;
    unsigned line;
} codol_conditional_t;

static int directive(const char *p, const char *word)
{
    size_t n = strlen(word);
    /* "#if(" and "#elif(" too: a condition may start with its parenthesis */
    return !strncmp(p, word, n) &&
        (!p[n] || p[n]==' ' || p[n]=='\t' || p[n]=='\r' || p[n]=='\n' ||
         (p[n]=='(' && (!strcmp(word,"#if") || !strcmp(word,"#elif"))));
}

/* #insert headers being read: freed at the next file when a Com_Error inside one skipped the free */
static char *insert_buffers[8];

static void free_insert_buffers(void)
{
    int i;
    for(i=0;i<8;++i) { free(insert_buffers[i]); insert_buffers[i]=NULL; }
}

static void blank_line(char *start, char *end)
{
    for(; start<end; ++start)
        if(*start!='\r') *start=' ';
}

/* Remove comments before recognizing directives, preserving offsets and CRLF.
 * This also handles a comment that begins on a directive line: erasing that
 * line must not leave its continuation exposed as script on the next line.
 * Strings (including escaped quotes and comment-like text) remain untouched. */
static void blank_comments(char *p, char *end, unsigned *block, unsigned line)
{
    int quoted=0;
    while(p<end) {
        if(*block) {
            if(*p=='*' && p+1<end && p[1]=='/') {
                *block=0; *p++=' '; *p++=' ';
            } else { if(*p!='\r') *p=' '; ++p; }
        } else if(quoted) {
            if(*p=='\\' && p+1<end) p+=2;
            else { if(*p=='"') quoted=0; ++p; }
        } else if(*p=='/' && p+1<end && p[1]=='/') {
            blank_line(p,end); return;
        } else if(*p=='/' && p+1<end && p[1]=='*') {
            *block=line; *p++=' '; *p++=' ';
        }
        else { if(*p=='"') quoted=1; ++p; }
    }
}

/* #insert "file": read through the server's script roots (cscr_parser.cpp installs it) */
static int (*insert_reader)(const char *name, char **out, size_t *length);
void CODOL_SetScriptInsertReader(int (*reader)(const char *, char **, size_t *))
{
    insert_reader = reader;
}

/* the legacy "[!]isSyscallDefined <name>" condition: 1 and *value when the text is one */
static int syscall_condition(const char *p, int *value)
{
    int negate = 0;
    char name[128];
    size_t n = 0;
    while(*p==' ' || *p=='\t') ++p;
    if(*p=='!') { negate = 1; ++p; }
    if(Q_stricmpn(p, "isSyscallDefined", 16) || (p[16]!=' ' && p[16]!='\t')) return 0;
    p += 16;
    while(*p==' ' || *p=='\t') ++p;
    while(*p && *p!=' ' && *p!='\t' && *p!='\r' && n+1<sizeof(name)) name[n++] = *p++;
    name[n] = 0;
    while(*p==' ' || *p=='\t' || *p=='\r') ++p;
    if(!n || *p) return 0;
    *value = !!Scr_IsSyscallDefined(name) != negate;
    return 1;
}

static const char *word_after(const char *p, size_t skip, char *out, size_t size)
{
    size_t n = 0;
    p += skip;
    while(*p==' ' || *p=='\t') ++p;
    while(*p && *p!=' ' && *p!='\t' && *p!='\r' && n+1<size) out[n++] = *p++;
    out[n] = 0;
    while(*p==' ' || *p=='\t' || *p=='\r') ++p;
    return p; /* what follows the word */
}

/* One file or #inserted header, in place: comments and directive lines blanked, inactive lines blanked.
 * A header may hold only directives (and blank lines), so the including file's lines keep their numbers.
 * Returns 0, or -1 after Com_Error. */
/* base_line: 0 for the loaded file; for an #insert header, the line of its #insert, which its #define lines take */
static int precompile(char *source, const char *filename, int header, unsigned insert_depth, unsigned base_line)
{
    codol_conditional_t stack[128];
    unsigned line=1, depth=0, block=0;
    int active=1;
    char *start=source;
    while(*start) {
        char *end=strchr(start,'\n'), *p=start;
        int kind=0;
        if(!end) end=start+strlen(start);
        blank_comments(start,end,&block,line);
        while(p<end && (*p==' ' || *p=='\t' || *p=='\r')) ++p;
        if(p<end) {
            if(directive(p,"#if")) kind=1;
            else if(directive(p,"#else")) kind=2;
            else if(directive(p,"#endif")) kind=3;
            else if(directive(p,"#ifdef")) kind=4;
            else if(directive(p,"#ifndef")) kind=5;
            else if(directive(p,"#elif")) kind=6;
            else if(directive(p,"#define")) kind=7;
            else if(directive(p,"#undef")) kind=8;
            else if(directive(p,"#insert")) kind=9;
            else if(directive(p,"#error")) kind=10;
        }
        if(kind) {
            const char *error=NULL, *detail=NULL;
            char saved=*end, word[128];
            *end=0;
            if(kind==1 || kind==4 || kind==5) {
                int condition=0;
                if(depth==sizeof(stack)/sizeof(stack[0])) error="conditional nesting limit exceeded";
                else if(active) {
                    if(kind==4 || kind==5) {
                        const char *rest=word_after(p,kind==4 ? 6 : 7,word,sizeof(word));
                        if(!*word || *rest) error="expected #ifdef / #ifndef <name>";
                        else condition=CODOL_ScriptMacroDefined(word) == (kind==4);
                    } else if(!syscall_condition(p+3,&condition)) {
                        long value=0;
                        if(CODOL_ScriptEvalCondition(p+3,&value,&detail)) error="bad #if expression";
                        else condition=value!=0;
                    }
                }
                if(!error) {
                    stack[depth].parent_active=active;
                    stack[depth].condition=condition; /* a branch has been taken */
                    stack[depth].saw_else=0;
                    stack[depth].line=line;
                    ++depth;
                    active=active && condition;
                }
            } else if(kind==2 || kind==3 || kind==6) {
                if(!depth) error="conditional directive without #if";
                else if(kind!=6 && *word_after(p,kind==2 ? 5 : 6,word,sizeof(word))) error="unexpected conditional arguments";
                else if(kind==2 || kind==6) {
                    codol_conditional_t *c=&stack[depth-1];
                    if(c->saw_else) error=kind==2 ? "duplicate #else" : "#elif after #else";
                    else if(kind==2) {
                        c->saw_else=1;
                        active=c->parent_active && !c->condition;
                        c->condition=1;
                    } else if(!c->parent_active || c->condition) {
                        active=0; /* a branch was taken already (or the whole block is inactive) */
                    } else {
                        long value=0;
                        int legacy=0;
                        if(syscall_condition(p+5,&legacy)) { active=legacy; c->condition=active; }
                        else if(CODOL_ScriptEvalCondition(p+5,&value,&detail)) error="bad #elif expression";
                        else { active=value!=0; c->condition=active; }
                    }
                } else active=stack[--depth].parent_active;
            } else if(active) {
                if(kind==7 || kind==8)
                    CODOL_ScriptMacroSetLine(base_line ? base_line : line); /* in force from this line on */
                if(kind==7) {
                    if(CODOL_ScriptMacroDefine(p+7)) error="bad #define (NAME, NAME text or NAME(a, b) text)";
                } else if(kind==8) {
                    const char *rest=word_after(p,6,word,sizeof(word));
                    if(!*word || *rest) error="expected #undef <name>";
                    else CODOL_ScriptMacroUndefine(word);
                } else if(kind==10) {
                    detail=p+6;
                    error="#error";
                } else {
                    /* #insert "path" */
                    const char *q=p+7, *close;
                    char path[256], *text=NULL;
                    size_t length=0;
                    int status;
                    while(*q==' ' || *q=='\t') ++q;
                    close=*q=='"' ? strchr(q+1,'"') : NULL;
                    if(!close || (size_t)(close-q-1)>=sizeof(path)) error="expected #insert \"path\"";
                    else if(insert_depth>=8) error="#insert nesting limit (8) exceeded";
                    else if(!insert_reader) error="#insert is not available here";
                    else {
                        memcpy(path,q+1,(size_t)(close-q-1));
                        path[close-q-1]=0;
                        status=insert_reader(path,&text,&length);
                        insert_buffers[insert_depth]=text;
                        if(status!=1) { error="#insert: header not found or unreadable"; detail=path; }
                        else {
                            int failed;
                            *end=saved; /* the header's errors return through Com_Error */
                            failed=precompile(text,path,1,insert_depth+1,base_line ? base_line : line);
                            free(text);
                            insert_buffers[insert_depth]=NULL;
                            if(failed) return -1;
                            saved=*end;
                            *end=0;
                        }
                    }
                }
            }
            *end=saved;
            if(error) {
                if(detail)
                    Com_Error(ERR_SCRIPT,"Script precompile error: %s, line %u: %s: %s",filename,line,error,detail);
                else
                    Com_Error(ERR_SCRIPT,"Script precompile error: %s, line %u: %s",filename,line,error);
                return -1;
            }
            blank_line(start,end);
        } else {
            if(!active) blank_line(start,end);
            else if(header) {
                const char *q=start;
                while(q<end && (*q==' ' || *q=='\t' || *q=='\r')) ++q;
                if(q<end) {
                    Com_Error(ERR_SCRIPT,"Script precompile error: %s, line %u: an #insert header may hold only "
                              "directives (#define, #if ...)",filename,line);
                    return -1;
                }
            }
        }
        if(!*end) break;
        start=end+1; ++line;
    }
    if(block) {
        Com_Error(ERR_SCRIPT,"Script precompile error: %s, line %u: unterminated comment",
                  filename,block);
        return -1;
    }
    if(depth) {
        Com_Error(ERR_SCRIPT,"Script precompile error: %s, line %u: missing #endif",
                  filename,stack[depth-1].line);
        return -1;
    }
    return 0;
}

void CODOL_PrecompileScript(char *source, const char *filename)
{
    if(!source) return;
    /* each file starts with its own macros (and the predefined R1_SERVER, R1_GSC) */
    CODOL_ScriptMacrosReset();
    free_insert_buffers();
    precompile(source,filename,0,0,0);
}
#endif
