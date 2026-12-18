/* Shared server console/log line contract.
 * Keep this header free of engine headers so tests can compile common_logfmt.c standalone. */
#ifndef COMMON_LOGFMT_H
#define COMMON_LOGFMT_H

#include <stddef.h>

/* Strip IW ^0..^9 colour codes, record which severity colours appeared, and
 * NUL-terminate `out`. Returns the cleaned length. */
size_t Com_LogStripColors(const char *in, size_t in_len, char *out, size_t out_cap,
                          int *saw_red, int *saw_yellow, int *saw_green);

/* Shared severity label ("ERROR", "WARN ", "OK   ", "INFO ") for qconsole.log
 * and headless stdout so one server line reports one level wherever it goes. */
const char *Com_LogClassify(const char *clean, int saw_red, int saw_yellow, int saw_green);

/* Format `[HH:MM:SS.mmm] [lvl] [tag] body` with LF or CRLF. Returns bytes
 * written (0 on invalid arguments; output is always NUL-terminated). */
int Com_LogFormatLine(char *out, size_t cap, int hh, int mm, int ss, int ms,
                      const char *lvl, const char *tag, const char *body, int crlf);

#endif
