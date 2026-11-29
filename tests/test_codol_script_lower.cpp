#include "codol_script_lower.h"
#include <cassert>
#include <cstdlib>
#include <cstring>
#include <string>
#include <algorithm>
#include <cstdio>
static std::string transform(const char *s)
{
    char *out=NULL; size_t n=0;
    assert(CODOL_LowerScriptSyntax(s,strlen(s),&out,&n)==1 && n==strlen(out));
    std::string result(out); free(out); return result;
}
int main()
{
    char *out=(char *)1; size_t n=99;
    const char *plain="main(){ s=\"foreach (x in fake)\"; /* foreach */ // foreach\n return; }";
    assert(CODOL_LowerScriptSyntax(plain,strlen(plain),&out,&n)==0 && out==(char *)1 && n==99);
    const char *nested="main(){ __CODOL_FOREACH_0A=1; foreach (key, value in makeArray())\n if(value) foreach (x in value) { continue; } else break; }";
    std::string result=transform(nested);
    assert(result.find("__codol_foreach_0a_=(makeArray())")!=std::string::npos);
    assert(result.find("key=__codol_foreach_0k[")!=std::string::npos);
    assert(result.find("makeArray()",result.find("makeArray()")+1)==std::string::npos);
    assert(std::count(result.begin(),result.end(),'\n')==1);
    assert(result.find(" else break; } }")!=std::string::npos);
    result=transform("main(){ foreach ( v\n in\n getArray(1, (2,3,4))\n )\n do { break; } while(0); }");
    assert(std::count(result.begin(),result.end(),'\n')==4);
    assert(result.find("while(0); } }")!=std::string::npos);
    result=transform("main(){ self call [[level.func[func]]](); call [[callback]](); }");
    assert(result=="main(){ self      [[level.func[func]]]();      [[callback]](); }");
    result=transform("main(){ foreach(v in call [[getItems]]()) self call [[useItem]](v); }");
    assert(result.find("call")==std::string::npos);
    const char *bad[]={"foreach(x in a)","foreach(x a) {}","foreach(x in a) {", "foreach(,x in a);"};
    for(const char *s:bad) assert(CODOL_LowerScriptSyntax(s,strlen(s),&out,&n)==-1 && out==(char *)1 && n==99);
    result=transform("TABLE = \"mp/test.csv\";\nmain(){ x=table; y=self.table; z=\"TABLE\"; /* TABLE */ if(TABLE==x) return TABLE; }");
    assert(result.find("x=\"mp/test.csv\"")!=std::string::npos);
    assert(result.find("y=self.table; z=\"TABLE\"; /* TABLE */")!=std::string::npos);
    assert(result.find("if(\"mp/test.csv\"==x)")!=std::string::npos);
    assert(std::count(result.begin(),result.end(),'\n')==1);
    result=transform("A=\"a\"; main(){ if(x==A && y || A==z) return A; }");
    assert(result.find("x==\"a\" && y || \"a\"==z")!=std::string::npos);
    result=transform("PATH=\"abc\"; main(){ foreach(x in get(PATH)) call [[fn]](PATH); }");
    assert(result.find("get(\"abc\")")!=std::string::npos && result.find("[[fn]](\"abc\")")!=std::string::npos);
    result=transform("N=3; F=-1.5; main(){ return N+F; }");
    assert(result.find("return 3+(-1.5);")!=std::string::npos);
    result=transform("A=3-1; B=-.5; main(){ return A+B; }");
    assert(result.find("return (3 - 1)+(-.5);")!=std::string::npos);
    const char *non_constant="A=lookup();main(){}";
    assert(CODOL_LowerScriptSyntax(non_constant,strlen(non_constant),&out,&n)==0 &&
           out==(char *)1 && n==99);
    result=transform("A=1+2;main(){return A;}");
    assert(result.find("return (1 + 2);")!=std::string::npos);
    const char *bad_constants[]={"A=\"a\";A=\"b\";",
        "A=\"a\";main(){A=\"b\";}","A=\"a\";main(){A++;}"};
    for(const char *s:bad_constants)
        assert(CODOL_LowerScriptSyntax(s,strlen(s),&out,&n)==-1 && out==(char *)1 && n==99);
    puts("PASS: native foreach lowering, nesting, statement bounds, comments, names and line preservation");

    /* ---- ternary ---- */
    CODOL_ScriptMacrosReset();
    result=transform("main(){ x = isDefined(self.a) ? self.a.b : 0; }");
    assert(result.find("x = __r1_ternary_0(isDefined(self.a));")!=std::string::npos);
    assert(result.find("__r1_ternary_0(__r1_cond)\n{\n\tif(__r1_cond)\n\t\treturn self.a.b;\n\treturn 0;\n}")!=std::string::npos);
    /* locals become parameters; calls, fields, paths, function pointers and keywords do not */
    result=transform("f(a, b){ return a > b ? maps\\mp\\_utility::get(a, level.x) : ::g; }");
    assert(result.find("return __r1_ternary_0(a > b, a);")!=std::string::npos);
    assert(result.find("return maps\\mp\\_utility::get(a, level.x);\n\treturn ::g;")!=std::string::npos);
    /* right-associative chains and nesting; the rightmost ? is lowered first */
    result=transform("f(n){ return n < 0 ? -1 : n > 0 ? 1 : 0; }");
    assert(result.find("return __r1_ternary_1(n < 0, n);")!=std::string::npos);
    assert(result.find("return __r1_ternary_0(n > 0);")!=std::string::npos);
    result=transform("f(a,b,c){ x = a ? (b ? 1 : 2) : c; }");
    assert(result.find("x = __r1_ternary_1(a, b, c);")!=std::string::npos);
    assert(result.find("return (__r1_ternary_0(b));")!=std::string::npos);
    /* arguments, array indices and a case label around it */
    result=transform("f(a){ switch(a){ case 1: g(a ? \"y\" : \"n\", arr[a ? 0 : 1]); break; } }");
    assert(result.find("g(__r1_ternary_1(a), arr[__r1_ternary_0(a)])")!=std::string::npos);
    assert(result.find("case 1:")!=std::string::npos);
    /* lines are kept */
    result=transform("f(a){ x = a\n ? 1\n : 2;\n y = 3; }");
    assert(std::count(result.begin(),result.find("__r1_ternary_0(__r1_cond)")+result.begin(),'\n')==4);
    /* %anim and compound assignments */
    result=transform("f(a){ x += a ? %run : %walk; }");
    assert(result.find("x += __r1_ternary_0(a);")!=std::string::npos && result.find("return %run;")!=std::string::npos);
    const char *bad_ternary[]={"f(){ x = ? 1 : 2; }","f(){ x = a ? 1; }","f(){ x = a ? 1 : ; }"};
    for(const char *s:bad_ternary)
        assert(CODOL_LowerScriptSyntax(s,strlen(s),&out,&n)==-1 && out==(char *)1 && n==99);
    puts("PASS: ternary lowering, precedence, nesting, locals, lines");

    /* ---- macros ---- */
    CODOL_ScriptMacrosReset();
    assert(CODOL_ScriptMacroDefine("MAX_BOTS 18")==0);
    assert(CODOL_ScriptMacroDefine("SQ(x) ((x) * (x))")==0);
    assert(CODOL_ScriptMacroDefine("CLAMP(v, lo, hi) (v < lo ? lo : (v > hi ? hi : v))")==0);
    assert(CODOL_ScriptMacroDefine("FLAG")==0);
    result=transform("f(a){ n = MAX_BOTS + SQ(a + 1); s = \"MAX_BOTS\"; self.max_bots = 1; t = level.MAX_BOTS; }");
    assert(result.find("n = 18 + ((a + 1) * (a + 1));")!=std::string::npos);
    assert(result.find("s = \"MAX_BOTS\"; self.max_bots = 1; t = level.MAX_BOTS;")!=std::string::npos);
    /* a macro using a ternary: expanded first, then lowered */
    result=transform("f(v){ return CLAMP(v, 0, 10); }");
    assert(result.find("__r1_ternary_")!=std::string::npos && result.find("?")==std::string::npos);
    /* paths and function pointers keep the name */
    result=transform("f(){ x = MAX_BOTS::g; y = ::MAX_BOTS; z = MAX_BOTS; }");
    assert(result.find("x = MAX_BOTS::g; y = ::MAX_BOTS; z = 18;")!=std::string::npos);
    /* predefined names never touch code */
    char *mx=(char *)1; size_t mn=0;
    const char *code="f(){ r1_server = 2; return r1_gsc; }";
    CODOL_ScriptMacrosReset();
    assert(CODOL_ScriptExpandMacros(code,strlen(code),&mx,&mn)==0);
    /* conditions */
    long v=0; const char *err=0;
    CODOL_ScriptMacrosReset();
    CODOL_ScriptMacroDefine("LEVEL 3");
    CODOL_ScriptMacroDefine("DEBUG");
    assert(CODOL_ScriptEvalCondition("defined(DEBUG) && LEVEL >= 2",&v,&err)==0 && v==1);
    assert(CODOL_ScriptEvalCondition("!defined NOPE || (LEVEL - 3) * 4",&v,&err)==0 && v==1);
    assert(CODOL_ScriptEvalCondition("UNDEFINED_NAME + 2 == 2",&v,&err)==0 && v==1);
    assert(CODOL_ScriptEvalCondition("R1_SERVER && R1_GSC >= 1",&v,&err)==0 && v==1);
    assert(CODOL_ScriptEvalCondition("LEVEL / 0",&v,&err)==-1 && err);
    assert(CODOL_ScriptEvalCondition("1 +",&v,&err)==-1);
    assert(CODOL_ScriptEvalCondition("(1 | 2) == 3 && 6 & 2",&v,&err)==0 && v==1);
    CODOL_ScriptMacroUndefine("debug"); /* names are case-sensitive: this is another name */
    assert(CODOL_ScriptMacroDefined("DEBUG"));
    CODOL_ScriptMacroUndefine("DEBUG");
    assert(!CODOL_ScriptMacroDefined("DEBUG"));
    CODOL_ScriptMacroDefine("TWICE(x) ((x) * 2)");
    result=transform("twice( n ) { return TWICE(n); }\nf(){ return ::twice; }");
    assert(result.find("twice( n ) { return ((n) * 2); }")!=std::string::npos && result.find("::twice")!=std::string::npos);
    assert(CODOL_ScriptMacroDefine("1BAD")==-1 && CODOL_ScriptMacroDefine("F(a,,b) x")==-1);
    /* wrong argument count is an error */
    CODOL_ScriptMacroDefine("TWO(a, b) a + b");
    const char *wrong="f(){ x = TWO(1); }";
    assert(CODOL_LowerScriptSyntax(wrong,strlen(wrong),&out,&n)==-1);
    puts("PASS: macros, function-like macros, qualification, #if expressions");

    /* ---- paths with / ---- */
    CODOL_ScriptMacrosReset();
    result=transform("#include common_scripts/utility;\nmain(){ replaceFunc( common_scripts/utility::flag_set, ::p ); x = a / b; y = a/b; z = maps/mp/_utility::f(); }");
    assert(result.find("#include common_scripts\\utility;")!=std::string::npos);
    assert(result.find("replaceFunc( common_scripts\\utility::flag_set, ::p )")!=std::string::npos);
    assert(result.find("x = a / b; y = a/b;")!=std::string::npos);
    assert(result.find("z = maps\\mp\\_utility::f()")!=std::string::npos);
    const char *division="main(){ return a/b; }";
    assert(CODOL_LowerScriptSyntax(division,strlen(division),&out,&n)==0);
    puts("PASS: paths written with /");

    /* ---- review cases ---- */
    CODOL_ScriptMacrosReset();
    /* a definition is in force from its line until #undef or a redefinition */
    CODOL_ScriptMacroSetLine(1); CODOL_ScriptMacroDefine("DBG(x) iprintln(x)");
    CODOL_ScriptMacroSetLine(3); CODOL_ScriptMacroUndefine("DBG");
    CODOL_ScriptMacroSetLine(4); CODOL_ScriptMacroDefine("N 1");
    CODOL_ScriptMacroSetLine(6); CODOL_ScriptMacroDefine("N 2");
    result=transform("\nf(){ DBG(\"a\"); }\n\ng(){ DBG(\"b\"); x = N; }\n\nh(){ y = N; }");
    assert(result.find("f(){ iprintln(\"a\"); }")!=std::string::npos);
    assert(result.find("g(){ DBG(\"b\"); x = 1; }")!=std::string::npos);
    assert(result.find("h(){ y = 2; }")!=std::string::npos);
    /* #if arithmetic that traps on the CPU is an error, not a crash; deep nesting too */
    CODOL_ScriptMacrosReset();
    assert(CODOL_ScriptEvalCondition("(-2147483647 - 1) % -1",&v,&err)==-1);
    assert(CODOL_ScriptEvalCondition("(-2147483647 - 1) / -1",&v,&err)==-1);
    std::string deep(5000,'(');
    deep+="1"; deep+=std::string(5000,')');
    assert(CODOL_ScriptEvalCondition(deep.c_str(),&v,&err)==-1);
    assert(CODOL_ScriptEvalCondition(std::string(5000,'!').append("1").c_str(),&v,&err)==-1);
    /* ternary after if (...) / else, <<=, and a local named size */
    result=transform("f(a, c){ if (a) c ? f1() : f2(); else c ? f3() : f4(); }");
    assert(result.find("if (a) __r1_ternary_")!=std::string::npos && result.find("else __r1_ternary_")!=std::string::npos);
    result=transform("f(x, a){ x <<= a ? 1 : 2; }");
    assert(result.find("x <<= __r1_ternary_0(a);")!=std::string::npos);
    result=transform("f(a){ size = 3; x = a ? size : 0; }");
    assert(result.find("__r1_ternary_0(a, size)")!=std::string::npos);
    /* a ? in a string only: nothing to lower */
    const char *qstring="f(){ s = \"why?\"; }";
    assert(CODOL_LowerScriptSyntax(qstring,strlen(qstring),&out,&n)==0);
    puts("PASS: macro scope by line, #if traps and depth, ternary after if/else, <<=, size");
}
