/* Standalone host test for src/common_logfmt.c.
 * Build: gcc -I src tests/test_logfmt.c src/common_logfmt.c -o test_logfmt */
#include "common_logfmt.h"

#include <stdio.h>
#include <string.h>

static int failures;
static int checks;

static void expect_str(const char *what, const char *got, const char *want)
{
    checks++;
    if (strcmp(got, want) != 0) {
        failures++;
        fprintf(stderr, "FAIL %s\n  got : [%s]\n  want: [%s]\n", what, got, want);
    }
}

static void expect_int(const char *what, int got, int want)
{
    checks++;
    if (got != want) {
        failures++;
        fprintf(stderr, "FAIL %s: got %d want %d\n", what, got, want);
    }
}

static void test_strip_and_classify(void)
{
    char clean[128];
    int red = 0, yellow = 0, green = 0;
    size_t n;

    n = Com_LogStripColors("^1Error: boom^7", strlen("^1Error: boom^7"), clean, sizeof clean, &red, &yellow, &green);
    expect_int("strip len", (int)n, (int)strlen("Error: boom"));
    expect_str("strip text", clean, "Error: boom");
    expect_int("strip red", red, 1);
    expect_int("strip yellow", yellow, 0);
    expect_int("strip green", green, 0);

    n = Com_LogStripColors("^2listening on 28969^0 ok", strlen("^2listening on 28969^0 ok"), clean, sizeof clean, &red, &yellow, &green);
    expect_int("strip green", green, 1);
    expect_str("strip text2", clean, "listening on 28969 ok");
    expect_int("classify colored ok", strcmp(Com_LogClassify(clean, red, yellow, green), "OK   "), 0);

    expect_str("classify Error:", Com_LogClassify("Error: bad packet", 0, 0, 0), "ERROR");
    expect_str("classify Sys_Error", Com_LogClassify("Sys_Error: x", 0, 0, 0), "ERROR");
    expect_str("classify com_error", Com_LogClassify("com_error dump", 0, 0, 0), "ERROR");
    expect_str("classify fatal", Com_LogClassify("fatal: stop", 0, 0, 0), "ERROR");
    expect_str("classify red", Com_LogClassify("anything", 1, 0, 0), "ERROR");
    expect_str("classify Warning:", Com_LogClassify("Warning: slow", 0, 0, 0), "WARN ");
    expect_str("classify not found", Com_LogClassify("cfg not found", 0, 0, 0), "WARN ");
    expect_str("classify failed", Com_LogClassify("bind failed", 0, 0, 0), "WARN ");
    expect_str("classify yellow", Com_LogClassify("anything", 0, 1, 0), "WARN ");
    expect_str("classify listening", Com_LogClassify("listening on 28969", 0, 0, 0), "OK   ");
    expect_str("classify initialized", Com_LogClassify("fs initialized", 0, 0, 0), "OK   ");
    expect_str("classify green", Com_LogClassify("anything", 0, 0, 1), "OK   ");
    expect_str("classify info", Com_LogClassify("client connected", 0, 0, 0), "INFO ");

    n = Com_LogStripColors("0123456789abcdef^1xyz", strlen("0123456789abcdef^1xyz"), clean, 8, &red, &yellow, &green);
    expect_int("strip cap len", (int)n, 7);
    expect_str("strip cap text", clean, "0123456");
}

static void test_format(void)
{
    char out[256];
    int n;

    n = Com_LogFormatLine(out, sizeof out, 12, 34, 56, 789, "WARN ", "server", "file not found", 1);
    expect_int("format crlf len", n, (int)strlen("[12:34:56.789] [WARN ] [server] file not found\r\n"));
    expect_str("format crlf", out, "[12:34:56.789] [WARN ] [server] file not found\r\n");

    n = Com_LogFormatLine(out, sizeof out, 1, 2, 3, 4, "OK   ", "server", "listening on 28969", 0);
    expect_int("format lf len", n, (int)strlen("[01:02:03.004] [OK   ] [server] listening on 28969\n"));
    expect_str("format lf", out, "[01:02:03.004] [OK   ] [server] listening on 28969\n");

    n = Com_LogFormatLine(out, sizeof out, 0, 0, 0, 0, "INFO ", "admin", "kick: player", 0);
    expect_str("format tag", out, "[00:00:00.000] [INFO ] [admin] kick: player\n");

    n = Com_LogFormatLine(out, sizeof out, 0, 0, 0, 0, "INFO ", "server", "hello", 0);
    expect_int("format full len", n, (int)strlen(out));
    expect_int("format truncated", Com_LogFormatLine(out, 16, 12, 34, 56, 789, "INFO ", "server", "hello", 0), 15);
    expect_str("format truncated text", out, "[12:34:56.789] ");
    expect_int("format null cap", Com_LogFormatLine(out, 0, 0, 0, 0, 0, "INFO ", "server", "x", 0), 0);
}

static void emit_samples(void)
{
    static const char *raw_lines[] = {
        "^2listening on 28969^7",
        "^3warning: retrying bind^7",
        "Sys_Error: bad packet header",
        "client connected from 127.0.0.1",
    };
    size_t i;
    char clean[256], out[512];
    for (i = 0; i < sizeof raw_lines / sizeof raw_lines[0]; i++) {
        int red = 0, yellow = 0, green = 0;
        const char *lvl;
        Com_LogStripColors(raw_lines[i], strlen(raw_lines[i]), clean, sizeof clean, &red, &yellow, &green);
        lvl = Com_LogClassify(clean, red, yellow, green);
        Com_LogFormatLine(out, sizeof out, 9, 8, 7, 6, lvl, "server", clean, 0);
        fputs(out, stdout);
    }
}

int main(int argc, char **argv)
{
    if (argc > 1 && !strcmp(argv[1], "--emit")) {
        emit_samples();
        return 0;
    }
    test_strip_and_classify();
    test_format();
    if (failures) {
        fprintf(stderr, "server logfmt: %d/%d checks FAILED\n", failures, checks);
        return 1;
    }
    printf("server logfmt: %d checks passed\n", checks);
    return 0;
}
