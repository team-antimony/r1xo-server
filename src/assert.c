#include "q_shared.h"
#include "qcommon_io.h"
#include "sys_main.h"
#include <stdlib.h>
#ifdef _WIN32
#include <windows.h>
#endif

qboolean Assert_MyHandler(const char* exp, const char *filename, int line, const char* func, const char *fmt, ...)
{
    char buf[8192];
    const char* message = "";

    if(fmt != NULL)
    {
        strcpy(buf, "\nAssert Message: ");
        int l = (int)strlen(buf);
        va_list argptr;
        va_start (argptr,fmt);
        Q_vsnprintf(buf +l, sizeof(buf) -l, fmt, argptr);
        va_end (argptr);
        message = buf;
    }
    Com_PrintError(CON_CHANNEL_ERROR, "Assert failed - Exp: %s, File: %s, Line: %d, Function: %s %s\n",exp, filename, line, func, message);
    Sys_PrintBacktrace();
#ifdef CODOL_DEBUG_BUILD
    {
        const char *fatal = getenv("CODOL_ASSERT_FATAL");
        int shouldBreak = (fatal != NULL && fatal[0] == '1' && fatal[1] == '\0');
#ifdef _WIN32
        if (IsDebuggerPresent())
            shouldBreak = 1;
#endif
        if (shouldBreak)
            asm("int $3");
    }
#else
    asm("int $3");
#endif
    return 0;
}



