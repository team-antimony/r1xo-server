/* GSC preprocessor macros and #if conditions for r1-server's script loader.
 *
 * codol_script_precompile.c reads the directive lines of a file (and of the headers it #inserts) in order and calls
 * the C API at the bottom: #define / #undef add an event to the name's history at the directive's line
 * (CODOL_ScriptMacroSetLine), #if / #elif evaluate through CODOL_ScriptEvalCondition against the definitions so far.
 * Every directive line is blanked there, so line numbers stay those of the file. codol_script_lower.cpp then expands
 * the macros through the file's text (CODOL_ScriptExpandMacros): a use on line L takes the definition in force on L,
 * as in C, so "#undef X" or a redefinition later in the file does not change earlier uses. The history is per file:
 * the precompiler resets it at the start of each file, and the predefined names come back with it.
 *
 * Macros (names are case-sensitive, as in C, so TWICE never touches a function twice):
 *   #define NAME            defined, value 1 in conditions, expands to nothing
 *   #define NAME text       object-like: NAME becomes text
 *   #define NAME(a, b) text function-like: NAME(x, y) becomes text with a and b replaced by x and y
 * An identifier is not expanded after '.', '::', '\', '#' or a prefix '%' (fields, function paths, file paths,
 * animtrees and animations), before '::' or '\', inside strings or comments, or inside its own expansion.
 * Limits: 64 nested expansions, 256 nested sub-expressions in #if, 32 MB of expanded text.
 * Predefined for #if only (never expanded in code): R1_SERVER (1), R1_GSC (the API version, 1). */
#include "codol_script_lower.h"
#include <string>
#include <vector>
#include <map>
#include <set>
#include <climits>
#include <cstring>
#include <cstdlib>
#include <stdexcept>

namespace {
struct Macro {
    bool function;
    std::vector<std::string> params;
    std::string body;
    bool predefined; /* only for #if: never expanded in code, where the name could be a variable */
};
struct Event {
    unsigned line;   /* in force from this line on */
    bool defined;    /* false: #undef */
    Macro m;
};
std::map<std::string, std::vector<Event> > g_history;
unsigned g_line;      /* the directive being processed (CODOL_ScriptMacroSetLine) */
bool g_user_macros;   /* a #define of the file's own: otherwise expansion has nothing to do */
const char *g_error = 0;
const size_t kMaxText = 32u * 1024 * 1024;

bool alpha(char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_'; }
bool digit(char c) { return c >= '0' && c <= '9'; }
bool space(char c) { return c == ' ' || c == '\t' || c == '\r' || c == '\n'; }
std::string lower(std::string s) { for (char &c : s) if (c >= 'A' && c <= 'Z') c += 32; return s; }
std::string trim(const std::string &s)
{
    size_t b = 0, e = s.size();
    while (b < e && space(s[b])) ++b;
    while (e > b && space(s[e - 1])) --e;
    return s.substr(b, e - b);
}

/* the definition of name in force on line (UINT_MAX: the latest), NULL when there is none */
const Macro *lookup(const std::string &name, unsigned line)
{
    auto h = g_history.find(name);
    if (h == g_history.end()) return nullptr;
    const Event *in_force = nullptr;
    for (const Event &e : h->second) {
        if (e.line > line) break;
        in_force = &e;
    }
    return in_force && in_force->defined ? &in_force->m : nullptr;
}

void predefine()
{
    g_history["R1_SERVER"].push_back(Event{0, true, Macro{false, {}, "1", true}});
    g_history["R1_GSC"].push_back(Event{0, true, Macro{false, {}, "1", true}});
}

/* ---- expansion ---- */
struct Expander {
    std::set<std::string> active; /* macros being expanded: not again inside themselves */
    unsigned depth = 0;
    unsigned line = 1;            /* the line of the use being expanded (the outermost text's line) */

    static char before(const std::string &t, size_t b) { while (b > 0 && (t[b - 1] == ' ' || t[b - 1] == '\t')) --b; return b ? t[b - 1] : 0; }
    static size_t after_pos(const std::string &t, size_t e) { while (e < t.size() && (t[e] == ' ' || t[e] == '\t')) ++e; return e; }

    /* a string or comment starting at p: its end, else p */
    static size_t skip_literal(const std::string &t, size_t p)
    {
        if (t[p] == '"') {
            ++p;
            while (p < t.size() && t[p] != '"' && t[p] != '\n') p += t[p] == '\\' && p + 1 < t.size() ? 2 : 1;
            return p < t.size() && t[p] == '"' ? p + 1 : p;
        }
        if (t[p] == '/' && p + 1 < t.size() && t[p + 1] == '/') { while (p < t.size() && t[p] != '\n') ++p; return p; }
        if (t[p] == '/' && p + 1 < t.size() && t[p + 1] == '*') {
            p += 2; while (p + 1 < t.size() && !(t[p] == '*' && t[p + 1] == '/')) ++p;
            return p + 1 < t.size() ? p + 2 : t.size();
        }
        return p;
    }

    /* the arguments of a function-like macro call, from the '(' at p; returns the index after ')', or npos */
    static size_t arguments(const std::string &t, size_t p, std::vector<std::string> &args)
    {
        int depth = 0;
        std::string cur;
        for (++p; p < t.size(); ) {
            size_t q = skip_literal(t, p);
            if (q != p) { cur.append(t, p, q - p); p = q; continue; }
            char c = t[p];
            if (c == '(' || c == '[' || c == '{') ++depth;
            if (c == ')' || c == ']' || c == '}') {
                if (!depth) {
                    if (c != ')') return std::string::npos;
                    args.push_back(trim(cur));
                    return p + 1;
                }
                --depth;
            }
            if (c == ',' && !depth) { args.push_back(trim(cur)); cur.clear(); ++p; continue; }
            cur += c; ++p;
        }
        return std::string::npos;
    }

    /* the body with each parameter identifier replaced by its argument */
    static std::string substitute(const Macro &m, const std::vector<std::string> &args)
    {
        std::string out;
        const std::string &b = m.body;
        for (size_t p = 0; p < b.size();) {
            size_t q = skip_literal(b, p);
            if (q != p) { out.append(b, p, q - p); p = q; continue; }
            if (alpha(b[p])) {
                size_t e = p; while (e < b.size() && (alpha(b[e]) || digit(b[e]))) ++e;
                std::string id = b.substr(p, e - p);
                size_t k = 0;
                for (; k < m.params.size() && m.params[k] != id; ++k) ;
                out += k < m.params.size() ? args[k] : id;
                if (out.size() > kMaxText) throw std::runtime_error("macro expansion too large");
                p = e; continue;
            }
            out += b[p++];
        }
        return out;
    }

    std::string expand(const std::string &t)
    {
        if (++depth > 64) throw std::runtime_error("macro nesting");
        bool outermost = depth == 1;
        std::string out;
        size_t counted = 0; /* the outermost text: newlines counted up to here, for the line of each use */
        for (size_t p = 0; p < t.size();) {
            size_t q = skip_literal(t, p);
            if (q != p) { out.append(t, p, q - p); p = q; continue; }
            if (!alpha(t[p])) {
                /* a number's letters are not names (0x1F) */
                if (digit(t[p])) { size_t e = p; while (e < t.size() && (alpha(t[e]) || digit(t[e]) || t[e] == '.')) ++e; out.append(t, p, e - p); p = e; continue; }
                out += t[p++]; continue;
            }
            size_t e = p; while (e < t.size() && (alpha(t[e]) || digit(t[e]))) ++e;
            std::string name = t.substr(p, e - p);
            if (outermost) {
                for (; counted < p; ++counted) if (t[counted] == '\n') ++line;
            }
            const Macro *m = active.count(name) ? nullptr : lookup(name, line);
            if (!m || m->predefined) { out += name; p = e; continue; }
            char prev = before(t, p);
            size_t prev_at = p;
            while (prev_at > 0 && (t[prev_at - 1] == ' ' || t[prev_at - 1] == '\t')) --prev_at;
            size_t next = after_pos(t, e);
            /* ::NAME (a function pointer) but not "c ? a : NAME" or "case X: NAME" */
            bool after_path = prev == ':' && prev_at >= 2 && t[prev_at - 2] == ':';
            bool qualified = prev == '.' || prev == '#' || prev == '\\' || after_path ||
                             (next + 1 < t.size() && t[next] == ':' && t[next + 1] == ':') ||
                             (next < t.size() && t[next] == '\\');
            if (prev == '%') { /* %anim in prefix position; value % NAME is a remainder */
                char pp = before(t, prev_at - 1);
                if (!(pp == ')' || pp == ']' || alpha(pp) || digit(pp) || pp == '"')) qualified = true;
            }
            if (qualified) { out += name; p = e; continue; }
            std::string text;
            size_t end = e;
            if (m->function) {
                std::vector<std::string> args;
                if (next >= t.size() || t[next] != '(') { out += name; p = e; continue; } /* the name alone */
                end = arguments(t, next, args);
                if (end == std::string::npos) throw std::runtime_error("unterminated macro arguments");
                if (args.size() == 1 && args[0].empty() && m->params.empty()) args.clear();
                if (args.size() != m->params.size()) { g_error = "wrong number of macro arguments"; throw std::runtime_error(g_error); }
                for (std::string &a : args) a = expand(a); /* arguments are expanded first, as in C */
                text = substitute(*m, args);
            } else {
                text = m->body;
            }
            active.insert(name);
            text = expand(text);
            active.erase(name);
            /* keep the line count: a call that spanned lines leaves its newlines after the expansion */
            size_t lines = 0;
            for (size_t k = p; k < end; ++k) if (t[k] == '\n') ++lines;
            for (char &c : text) if (c == '\n') c = ' ';
            out += text;
            out.append(lines, '\n');
            if (out.size() > kMaxText) throw std::runtime_error("macro expansion too large");
            p = end;
        }
        --depth;
        return out;
    }
};

/* ---- #if expressions (the definitions so far: the precompiler evaluates in line order) ---- */
struct Cond {
    std::string s;
    size_t p = 0;
    unsigned depth = 0; /* sub-expressions and macro bodies being evaluated */
    explicit Cond(const std::string &t) : s(t) {}
    void enter() { if (++depth > 256) throw std::runtime_error("expression nested too deeply"); }
    void ws() { while (p < s.size() && space(s[p])) ++p; }
    bool eat(const char *op)
    {
        ws();
        size_t n = std::strlen(op);
        if (s.compare(p, n, op)) return false;
        /* "<" must not take the first half of "<=" etc. */
        if (n == 1 && p + 1 < s.size() && ((op[0] == '<' || op[0] == '>' || op[0] == '=' || op[0] == '!') && s[p + 1] == '='))
            return false;
        if (n == 1 && (op[0] == '&' || op[0] == '|') && p + 1 < s.size() && s[p + 1] == op[0]) return false;
        p += n;
        return true;
    }
    std::string ident()
    {
        ws();
        size_t b = p;
        if (p < s.size() && alpha(s[p])) while (p < s.size() && (alpha(s[p]) || digit(s[p]))) ++p;
        return s.substr(b, p - b);
    }
    long value_of(const std::string &name)
    {
        const Macro *m = lookup(name, UINT_MAX);
        if (!m) return 0;
        if (m->function) throw std::runtime_error("function-like macro in #if");
        std::string body = trim(m->body);
        if (body.empty()) return 1;
        enter();
        Cond inner(body);
        inner.depth = depth;
        long v = inner.full();
        --depth;
        return v;
    }
    long primary()
    {
        long v;
        enter();
        ws();
        if (p >= s.size()) throw std::runtime_error("expression ends early");
        if (eat("(")) { v = expr(); if (!eat(")")) throw std::runtime_error("missing )"); }
        else if (eat("!")) v = !primary();
        else if (eat("-")) { v = primary(); if (v == LONG_MIN) throw std::runtime_error("integer overflow"); v = -v; }
        else if (eat("+")) v = primary();
        else if (eat("~")) v = ~primary();
        else if (digit(s[p])) { char *end; v = std::strtol(s.c_str() + p, &end, 0); p = end - s.c_str(); }
        else {
            std::string id = ident();
            if (id.empty()) throw std::runtime_error("unexpected character");
            if (lower(id) == "defined") {
                bool paren = eat("(");
                std::string name = ident();
                if (name.empty() || (paren && !eat(")"))) throw std::runtime_error("defined needs a name");
                v = lookup(name, UINT_MAX) ? 1 : 0;
            } else {
                v = value_of(id);
            }
        }
        --depth;
        return v;
    }
    static long divide(long v, long d, bool remainder)
    {
        if (!d) throw std::runtime_error("division by zero");
        if (d == -1 && v == LONG_MIN) throw std::runtime_error("integer overflow"); /* the CPU traps on this one */
        return remainder ? v % d : v / d;
    }
    long mul() { long v = primary(); for (;;) { if (eat("*")) v *= primary(); else if (eat("/")) v = divide(v, primary(), false); else if (eat("%")) v = divide(v, primary(), true); else return v; } }
    long add() { long v = mul(); for (;;) { if (eat("+")) v += mul(); else if (eat("-")) v -= mul(); else return v; } }
    long rel() { long v = add(); for (;;) { if (eat("<=")) v = v <= add(); else if (eat(">=")) v = v >= add(); else if (eat("<")) v = v < add(); else if (eat(">")) v = v > add(); else return v; } }
    long eq() { long v = rel(); for (;;) { if (eat("==")) v = v == rel(); else if (eat("!=")) v = v != rel(); else return v; } }
    long band() { long v = eq(); while (eat("&")) v &= eq(); return v; }
    long bor() { long v = band(); while (eat("|")) v |= band(); return v; }
    long land() { long v = bor(); while (eat("&&")) { long r = bor(); v = v && r; } return v; }
    long expr() { long v = land(); while (eat("||")) { long r = land(); v = v || r; } return v; }
    long full() { long v = expr(); ws(); if (p != s.size()) throw std::runtime_error("unexpected text after the expression"); return v; }
};
}

extern "C" void CODOL_ScriptMacrosReset(void)
{
    g_history.clear();
    g_line = 0;
    g_user_macros = false;
    predefine();
}

/* the line the next #define / #undef is on (an #insert header's directives take the #insert's line) */
extern "C" void CODOL_ScriptMacroSetLine(unsigned line)
{
    g_line = line;
}

/* "NAME", "NAME text" or "NAME(a, b) text" (the rest of a #define line). 0 ok, -1 invalid. */
extern "C" int CODOL_ScriptMacroDefine(const char *definition)
{
    try {
        std::string d(definition ? definition : "");
        size_t p = 0;
        while (p < d.size() && space(d[p])) ++p;
        size_t b = p;
        if (p >= d.size() || !alpha(d[p])) return -1;
        while (p < d.size() && (alpha(d[p]) || digit(d[p]))) ++p;
        Macro m{false, {}, "", false};
        std::string name = d.substr(b, p - b);
        if (p < d.size() && d[p] == '(') { /* function-like only when ( follows the name at once */
            m.function = true;
            size_t close = d.find(')', p);
            if (close == std::string::npos) return -1;
            std::string list = d.substr(p + 1, close - p - 1);
            size_t q = 0;
            while (q <= list.size()) {
                size_t comma = list.find(',', q);
                std::string param = trim(list.substr(q, comma == std::string::npos ? std::string::npos : comma - q));
                if (!param.empty()) {
                    for (char c : param) if (!alpha(c) && !digit(c)) return -1;
                    m.params.push_back(param);
                } else if (comma != std::string::npos || !m.params.empty()) {
                    return -1; /* "(a,,b)" or "(a,)" */
                }
                if (comma == std::string::npos) break;
                q = comma + 1;
            }
            p = close + 1;
        }
        m.body = trim(d.substr(p));
        g_history[name].push_back(Event{g_line, true, m});
        g_user_macros = true;
        return 0;
    } catch (...) {
        return -1;
    }
}

extern "C" void CODOL_ScriptMacroUndefine(const char *name)
{
    try {
        if (name) g_history[trim(name)].push_back(Event{g_line, false, Macro{false, {}, "", false}});
    } catch (...) {
    }
}

extern "C" int CODOL_ScriptMacroDefined(const char *name)
{
    try {
        return name && lookup(trim(name), UINT_MAX) ? 1 : 0;
    } catch (...) {
        return 0;
    }
}

extern "C" int CODOL_ScriptMacroCount(void)
{
    int n = 0;
    for (const auto &h : g_history) if (lookup(h.first, UINT_MAX)) ++n;
    return n;
}

/* 0 and *value on success; -1 and *error set otherwise */
extern "C" int CODOL_ScriptEvalCondition(const char *expression, long *value, const char **error)
{
    try {
        Cond c(expression ? expression : "");
        *value = c.full();
        return 0;
    } catch (const std::exception &e) {
        static std::string message;
        try { message = e.what(); } catch (...) { message.clear(); }
        if (error) *error = message.c_str();
        return -1;
    } catch (...) {
        if (error) *error = "invalid expression";
        return -1;
    }
}

/* 1 and *out (malloc'd) when a macro was expanded, 0 when the text has none, -1 on an error */
extern "C" int CODOL_ScriptExpandMacros(const char *source, size_t length, char **out, size_t *out_length)
{
    if (!g_user_macros) /* most files: no #define of their own, nothing to do */
        return 0;
    try {
        std::string text(source, length);
        Expander x;
        std::string result = x.expand(text);
        if (result == text) return 0;
        char *data = static_cast<char *>(std::malloc(result.size() + 1));
        if (!data) return -1;
        std::memcpy(data, result.c_str(), result.size() + 1);
        *out = data;
        *out_length = result.size();
        return 1;
    } catch (...) {
        return -1;
    }
}
