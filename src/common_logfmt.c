#include "common_logfmt.h"

#include <stdio.h>
#include <string.h>

static int log_ci_equal_n(const char *a, const char *b, size_t n)
{
    size_t i;
    for (i = 0; i < n; i++) {
        char ca = a[i], cb = b[i];
        if (ca >= 'A' && ca <= 'Z')
            ca = (char)(ca + ('a' - 'A'));
        if (cb >= 'A' && cb <= 'Z')
            cb = (char)(cb + ('a' - 'A'));
        if (ca != cb)
            return 0;
        if (!ca)
            return 1;
    }
    return 1;
}

static int log_ci_has(const char *hay, const char *needle)
{
    size_t n = strlen(needle);
    if (!n)
        return 1;
    for (; *hay; hay++) {
        if (log_ci_equal_n(hay, needle, n))
            return 1;
    }
    return 0;
}

size_t Com_LogStripColors(const char *in, size_t in_len, char *out, size_t out_cap,
                          int *saw_red, int *saw_yellow, int *saw_green)
{
    size_t i = 0, o = 0;
    if (saw_red)
        *saw_red = 0;
    if (saw_yellow)
        *saw_yellow = 0;
    if (saw_green)
        *saw_green = 0;
    if (!out || out_cap == 0)
        return 0;
    while (in && i < in_len) {
        if (in[i] == '^' && i + 1 < in_len && in[i + 1] >= '0' && in[i + 1] <= '9') {
            char code = in[i + 1];
            if (code == '1' && saw_red)
                *saw_red = 1;
            else if (code == '3' && saw_yellow)
                *saw_yellow = 1;
            else if (code == '2' && saw_green)
                *saw_green = 1;
            i += 2;
            continue;
        }
        if (o + 1 < out_cap)
            out[o++] = in[i];
        i++;
    }
    out[o] = '\0';
    return o;
}

const char *Com_LogClassify(const char *clean, int saw_red, int saw_yellow, int saw_green)
{
    if (saw_red || log_ci_has(clean, "error:") || log_ci_has(clean, "sys_error") ||
        log_ci_has(clean, "com_error") || log_ci_has(clean, "fatal"))
        return "ERROR";
    if (saw_yellow || log_ci_has(clean, "warning:") || log_ci_has(clean, "warning ") ||
        log_ci_has(clean, "not found") || log_ci_has(clean, "failed"))
        return "WARN ";
    if (saw_green || log_ci_has(clean, "listening") || log_ci_has(clean, "initialized"))
        return "OK   ";
    return "INFO ";
}

int Com_LogFormatLine(char *out, size_t cap, int hh, int mm, int ss, int ms,
                      const char *lvl, const char *tag, const char *body, int crlf)
{
    int n;
    if (!out || cap == 0)
        return 0;
    n = snprintf(out, cap, "[%02d:%02d:%02d.%03d] [%s] [%s] %s%s",
                 hh, mm, ss, ms, lvl ? lvl : "INFO ", tag ? tag : "server",
                 body ? body : "", crlf ? "\r\n" : "\n");
    if (n < 0 || (size_t)n >= cap) {
        out[cap - 1] = '\0';
        n = (int)strlen(out);
    }
    return n;
}
