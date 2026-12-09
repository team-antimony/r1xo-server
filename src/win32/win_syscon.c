/*
===========================================================================
    Copyright (C) 1999-2005 Id Software, Inc.

    This file is part of IW4OL source code, a fork of CoD4x.

    IW4OL source code is free software: you can redistribute it and/or modify
    it under the terms of the GNU Affero General Public License as
    published by the Free Software Foundation, either version 3 of the
    License, or (at your option) any later version.

    IW4OL source code is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU Affero General Public License for more details.

    You should have received a copy of the GNU Affero General Public License
    along with this program.  If not, see <http://www.gnu.org/licenses/>
===========================================================================
*/

#include "../cmd.h"
#include "../q_shared.h"
#include "../qcommon.h"
#include "../sys_cod4defs.h"
#include "../sys_main.h"
#include "sys_win32.h"

#include <conio.h>
#include <direct.h>
#include <errno.h>
#include <fcntl.h>
#include <float.h>
#include <io.h>
#include <stdio.h>

#ifndef ENABLE_VIRTUAL_TERMINAL_PROCESSING
#define ENABLE_VIRTUAL_TERMINAL_PROCESSING 0x0004u
#endif

/* Headless TTY ANSI/VT rich-text support (Amber accent for Release, Red for Debug). */
#define HEADLESS_LINE_MAX 4096
static int s_headless_vt_checked;
static int s_headless_vt_on;
static char s_headless_line[HEADLESS_LINE_MAX];
static size_t s_headless_len;

static void con_headless_init_vt(void) {
  HANDLE h;
  DWORD mode = 0;
  if (s_headless_vt_checked)
    return;
  s_headless_vt_checked = 1;
  h = GetStdHandle(STD_OUTPUT_HANDLE);
  if (h && h != INVALID_HANDLE_VALUE && GetConsoleMode(h, &mode)) {
    if (SetConsoleMode(h, mode | ENABLE_VIRTUAL_TERMINAL_PROCESSING)) {
      SetConsoleOutputCP(CP_UTF8);
      s_headless_vt_on = 1;
    }
  }
}

static void con_headless_flush_line(void) {
  SYSTEMTIME st;
  char clean[HEADLESS_LINE_MAX];
  size_t i = 0, out = 0;
  int saw_red = 0, saw_yellow = 0, saw_green = 0;
  const char *lvl = "INFO ";
  const char *lvl_ansi =
#ifdef CODOL_DEBUG_BUILD
      "\x1b[1;38;2;239;68;68m";  /* Red #ef4444 (debug server accent) */
#else
      "\x1b[1;38;2;245;158;11m"; /* Amber #f59e0b (release server accent) */
#endif
  const char *body_ansi = "\x1b[38;2;201;208;218m"; /* #c9d0da */

  while (s_headless_len > 0 &&
         (s_headless_line[s_headless_len - 1] == '\r' || s_headless_line[s_headless_len - 1] == ' '))
    s_headless_len--;
  if (s_headless_len == 0)
    return;
  s_headless_line[s_headless_len] = '\0';

  while (i < s_headless_len && out + 1 < sizeof(clean)) {
    if (s_headless_line[i] == '^' && i + 1 < s_headless_len &&
        s_headless_line[i + 1] >= '0' && s_headless_line[i + 1] <= '9') {
      char c = s_headless_line[i + 1];
      if (c == '1') saw_red = 1;
      else if (c == '3') saw_yellow = 1;
      else if (c == '2') saw_green = 1;
      i += 2;
      continue;
    }
    clean[out++] = s_headless_line[i++];
  }
  clean[out] = '\0';
  s_headless_len = 0;
  if (out == 0)
    return;

  if (saw_red || strstr(clean, "Error:") || strstr(clean, "ERROR") || strstr(clean, "Sys_Error")) {
    lvl = "ERROR";
    lvl_ansi = "\x1b[1;38;2;248;113;113m";
    body_ansi = "\x1b[38;2;248;113;113m";
  } else if (saw_yellow || strstr(clean, "Warning:") || strstr(clean, "WARNING")) {
    lvl = "WARN ";
    lvl_ansi = "\x1b[1;38;2;245;158;11m";
    body_ansi = "\x1b[38;2;245;158;11m";
  } else if (saw_green) {
    lvl = "OK   ";
    lvl_ansi = "\x1b[1;38;2;52;211;153m";
  }

  GetLocalTime(&st);
  if (s_headless_vt_on) {
    fprintf(stdout,
            "\x1b[38;2;98;107;120m[%02u:%02u:%02u.%03u]\x1b[0m "
            "%s[%s]\x1b[0m "
            "%s[server]\x1b[0m "
            "%s%s\x1b[0m\n",
            st.wHour, st.wMinute, st.wSecond, st.wMilliseconds,
            lvl_ansi, lvl,
#ifdef CODOL_DEBUG_BUILD
            "\x1b[38;2;239;68;68m",
#else
            "\x1b[38;2;245;158;11m",
#endif
            body_ansi, clean);
  } else {
    fprintf(stdout, "[%02u:%02u:%02u.%03u] [%s] [server] %s\n",
            st.wHour, st.wMinute, st.wSecond, st.wMilliseconds, lvl, clean);
  }
  fflush(stdout);
}

#define SYSCON_DEFAULT_WIDTH 540
#define SYSCON_DEFAULT_HEIGHT 450

#define COPY_ID 1
#define QUIT_ID 2
#define CLEAR_ID 3

#define ERRORBOX_ID 10
#define ERRORTEXT_ID 11

#define EDIT_ID 100
#define INPUT_ID 101

// Next default values for new objects
//
#ifdef APSTUDIO_INVOKED
#ifndef APSTUDIO_READONLY_SYMBOLS
#define _APS_NO_MFC 1
#define _APS_NEXT_RESOURCE_VALUE 130
#define _APS_NEXT_COMMAND_VALUE 40001
#define _APS_NEXT_CONTROL_VALUE 1005
#define _APS_NEXT_SYMED_VALUE 101
#endif
#endif

//********************************************************

typedef struct {
  HWND hWnd;
  HWND hwndBuffer;

  HWND hwndButtonClear;
  HWND hwndButtonCopy;
  HWND hwndButtonQuit;

  HWND hwndErrorBox;
  HWND hwndErrorText;

  HBITMAP hbmLogo;
  HBITMAP hbmClearBitmap;

  HBRUSH hbrEditBackground;

  HFONT hfBufferFont;
  HFONT hfButtonFont;

  HWND hwndInputLine;

  char errorString[80];

  char consoleText[512], returnedText[512];
  int visLevel;
  qboolean quitOnClose;
  int windowWidth, windowHeight;

  WNDPROC SysInputLineWndProc;

} WinConData;

static WinConData s_wcd;

/*
** Queued console output.
**
** The console window belongs to the message-loop thread (Sys_EventLoopThread).
* CON_Print used to send it four
** messages per printed line (EM_SETSEL, EM_LINESCROLL, EM_SCROLLCARET,
* EM_REPLACESEL) with SendMessage, so the
** caller, nearly always the server's main thread inside a frame, waited for the
* window thread to wake and
** redraw the edit control each time. Measured 2026-11-27 on 28962: about 2 ms a
* line, 69 % of every stalled
** server frame, and snapshots 60-170 ms late whenever a few dozen lines were
* printed in one frame.
**
** CON_Print now only copies the text into s_pending. The window thread writes
* it to the edit control from its
** own timer (CON_FLUSH_MS), one EM_REPLACESEL for everything that arrived since
* the last tick. The log file is
** not involved: Com_PrintLogfile still writes each line when it is printed.
*/
#define CONSOLE_BUFFER_SIZE 16384
#define CON_PENDING_SIZE (4 * CONSOLE_BUFFER_SIZE)
#define CON_FLUSH_TIMER 2
#define CON_FLUSH_MS 100
#define WM_CON_FLUSH (WM_APP + 1)

static volatile LONG
    s_pendingLock; /* held only for a copy; WINVER 0x501 has no SRWLOCK */
static char s_pending[CON_PENDING_SIZE];
static int s_pendingLen;
static unsigned long
    s_totalChars; /* characters in the edit control; window thread only */

static void CON_PendingLock(void) {
  while (InterlockedExchange(&s_pendingLock, 1)) {
    Sleep(0);
  }
}

static void CON_PendingUnlock(void) { InterlockedExchange(&s_pendingLock, 0); }

/* window thread: the queued text into the edit control */
static void CON_FlushPending(void) {
  static char text[CON_PENDING_SIZE + 1];
  char *p = text;
  int len;

  if (!s_wcd.hwndBuffer || !s_pendingLen) {
    return;
  }

  CON_PendingLock();
  len = s_pendingLen;
  memcpy(text, s_pending, len);
  s_pendingLen = 0;
  CON_PendingUnlock();
  text[len] = 0;

  //
  // the edit control keeps CONSOLE_BUFFER_SIZE characters: of a longer batch
  // only the end is shown, from the start of a line
  //
  if (len > CONSOLE_BUFFER_SIZE - 1) {
    char *nl;
    p = text + len - (CONSOLE_BUFFER_SIZE - 1);
    nl = strchr(p, '\n');
    if (nl && nl[1]) {
      p = nl + 1;
    }
    len = strlen(p);
  }

  s_totalChars += len;

  //
  // replace selection instead of appending if we're overflowing
  //
  if (s_totalChars > CONSOLE_BUFFER_SIZE) {
    SendMessageA(s_wcd.hwndBuffer, EM_SETSEL, 0, -1);
    s_totalChars = len;
  } else {
    // NERVE - SMF - always append at the bottom of the textbox
    SendMessageA(s_wcd.hwndBuffer, EM_SETSEL, 0xFFFF, 0xFFFF);
  }

  SendMessageA(s_wcd.hwndBuffer, EM_REPLACESEL, 0, (LPARAM)p);
  SendMessageA(s_wcd.hwndBuffer, EM_LINESCROLL, 0, 0xffff);
  SendMessageA(s_wcd.hwndBuffer, EM_SCROLLCARET, 0, 0);
}

/*
** CON_Flush
** Any thread: the queued text is in the window when this returns (or after half
* a second if the window thread
** does not answer). For the few places that must show the last lines at once;
* normal printing never needs it.
*/
void CON_Flush(void) {
  DWORD_PTR result;

  if (!s_wcd.hWnd) {
    return;
  }
  if (GetWindowThreadProcessId(s_wcd.hWnd, NULL) == GetCurrentThreadId()) {
    CON_FlushPending();
  } else {
    SendMessageTimeoutA(s_wcd.hWnd, WM_CON_FLUSH, 0, 0, SMTO_ABORTIFHUNG, 500,
                        &result);
  }
}

static LONG WINAPI ConWndProc(HWND hWnd, UINT uMsg, WPARAM wParam,
                              LPARAM lParam) {

  static qboolean s_timePolarity;
  int cx, cy;
  float sx; /*, sy*/
  float x, y, w, h;

  switch (uMsg) {
  case WM_SIZE:
    // NERVE - SMF
    cx = LOWORD(lParam);
    cy = HIWORD(lParam);
    /*
                    if ( cx < SYSCON_DEFAULT_WIDTH )
                            cx = SYSCON_DEFAULT_WIDTH;
                    if ( cy < SYSCON_DEFAULT_HEIGHT )
                            cy = SYSCON_DEFAULT_HEIGHT;
    */
    sx = (float)cx / SYSCON_DEFAULT_WIDTH;
    // sy = (float)cy / SYSCON_DEFAULT_HEIGHT;

    x = 8;
    y = 6;
    w = cx - 15;
    h = cy - 60;
    SetWindowPos(s_wcd.hwndBuffer, NULL, x, y, w, h, 0);

    y = y + h + 4;
    h = 20;
    SetWindowPos(s_wcd.hwndInputLine, NULL, x, y, w, h, 0);

    y = y + h + 4;
    w = 72 * sx;
    h = 24;
    SetWindowPos(s_wcd.hwndButtonCopy, NULL, x, y, w, h, 0);

    x = x + w + 2;
    SetWindowPos(s_wcd.hwndButtonClear, NULL, x, y, w, h, 0);

    x = cx - 6 - w;
    SetWindowPos(s_wcd.hwndButtonQuit, NULL, x, y, w, h, 0);

    s_wcd.windowWidth = cx;
    s_wcd.windowHeight = cy;
    // -NERVE - SMF
    break;
  case WM_ACTIVATE:
    if (LOWORD(wParam) != WA_INACTIVE) {
      SetFocus(s_wcd.hwndInputLine);
    }
    break;

  case WM_CLOSE:
    return 0;
  case WM_CTLCOLORSTATIC:
    if ((HWND)lParam == s_wcd.hwndBuffer) {
      SetBkColor((HDC)wParam, RGB(0, 0, 0));
      SetTextColor((HDC)wParam, RGB(0xff, 0xff, 0xff));

#if 0 // this draws a background in the edit box, but there are issues with this
			if ( ( hdcScaled = CreateCompatibleDC( ( HDC ) wParam ) ) != 0 ) {
				if ( SelectObject( ( HDC ) hdcScaled, s_wcd.hbmLogo ) ) {
					StretchBlt( ( HDC ) wParam, 0, 0, 512, 384,
								hdcScaled, 0, 0, 512, 384,
								SRCCOPY );
				}
				DeleteDC( hdcScaled );
			}
#endif
      return (long)s_wcd.hbrEditBackground;
    }
    break;

  case WM_COMMAND:
    if (wParam == COPY_ID) {
      SendMessageA(s_wcd.hwndBuffer, EM_SETSEL, 0, -1);
      SendMessageA(s_wcd.hwndBuffer, WM_COPY, 0, 0);
    } else if (LOWORD(wParam) == QUIT_ID && HIWORD(wParam) == BN_CLICKED) {
      /* r1xo: this button ends a live match, and it used to do so with no
       * console echo and no logfile line - the log simply stopped, which
       * is exactly how three "the server died on a map change" reports
       * looked.  Accept only a genuine BN_CLICKED from the quit button
       * itself (a real click carries the control HWND in lParam; menu,
       * accelerator and injected WM_COMMANDs carry 0), confirm while a
       * map is loaded, and always record the raw message. */
      /* This window procedure runs on the message-pump thread, so
       * format into a local buffer rather than va() (thread-local). */
      char detail[160];
      if ((HWND)lParam != s_wcd.hwndButtonQuit) {
        Com_sprintf(detail, sizeof(detail),
                    "wParam 0x%08x lParam 0x%08x expected button 0x%08x",
                    (unsigned int)wParam, (unsigned int)lParam,
                    (unsigned int)(size_t)s_wcd.hwndButtonQuit);
        Com_LogLifecycleEvent("console window quit button REJECTED", detail);
        break;
      }
      if (s_wcd.quitOnClose) {
        PostQuitMessage(0);
      } else {
        if (com_sv_running && com_sv_running->boolean) {
          if (MessageBoxA(
                  hWnd,
                  "A match is running on this server.\n\n"
                  "Quitting now disconnects every player and ends the match.\n"
                  "Quit anyway?",
                  CLIENT_WINDOW_TITLE " - confirm quit",
                  MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2) != IDYES) {
            Com_LogLifecycleEvent("console window quit button declined", NULL);
            break;
          }
        }
        Com_sprintf(detail, sizeof(detail), "wParam 0x%08x lParam 0x%08x",
                    (unsigned int)wParam, (unsigned int)lParam);
        Com_LogLifecycleEvent("console window quit button", detail);
        Cbuf_AddText("quit\n");
      }
    } else if (wParam == CLEAR_ID) {
      SendMessageA(s_wcd.hwndBuffer, EM_SETSEL, 0, -1);
      SendMessageA(s_wcd.hwndBuffer, EM_REPLACESEL, FALSE, (LPARAM) "");
      UpdateWindow(s_wcd.hwndBuffer);
      s_totalChars = 0;
    }
    break;
  case WM_CON_FLUSH:
    CON_FlushPending();
    return 0;
  case WM_CREATE:
    //		s_wcd.hbmLogo = LoadBitmap( g_wv.hInstance, MAKEINTRESOURCE(
    // IDB_BITMAP1 ) ); 		s_wcd.hbmClearBitmap = LoadBitmap(
    // g_wv.hInstance, MAKEINTRESOURCE( IDB_BITMAP2 ) );
    s_wcd.hbrEditBackground = CreateSolidBrush(RGB(0, 0, 0));
    SetTimer(hWnd, 1, 1000, NULL);
    SetTimer(hWnd, CON_FLUSH_TIMER, CON_FLUSH_MS, NULL);
    break;
  case WM_ERASEBKGND:
#if 0
		HDC hdcScaled;
		HGDIOBJ oldObject;

#if 1 // a single, large image
		hdcScaled = CreateCompatibleDC( ( HDC ) wParam );
		assert( hdcScaled != 0 );

		if ( hdcScaled ) {
			oldObject = SelectObject( ( HDC ) hdcScaled, s_wcd.hbmLogo );
			assert( oldObject != 0 );
			if ( oldObject ) {
				StretchBlt( ( HDC ) wParam, 0, 0, s_wcd.windowWidth, s_wcd.windowHeight,
							hdcScaled, 0, 0, 512, 384,
							SRCCOPY );
			}
			DeleteDC( hdcScaled );
			hdcScaled = 0;
		}
#else // a repeating brush
		{
			HBRUSH hbrClearBrush;
			RECT r;

			GetWindowRect( hWnd, &r );

			r.bottom = r.bottom - r.top + 1;
			r.right = r.right - r.left + 1;
			r.top = 0;
			r.left = 0;

			hbrClearBrush = CreatePatternBrush( s_wcd.hbmClearBitmap );

			assert( hbrClearBrush != 0 );

			if ( hbrClearBrush ) {
				FillRect( ( HDC ) wParam, &r, hbrClearBrush );
				DeleteObject( hbrClearBrush );
			}
		}
#endif
		return 1;
#endif
    return DefWindowProc(hWnd, uMsg, wParam, lParam);
  case WM_TIMER:
    if (wParam == CON_FLUSH_TIMER) {
      CON_FlushPending();
      return 0;
    }
    if (wParam == 1) {
      s_timePolarity = !s_timePolarity;
      if (s_wcd.hwndErrorBox) {
        InvalidateRect(s_wcd.hwndErrorBox, NULL, FALSE);
      }
    }
    break;
  }

  return DefWindowProc(hWnd, uMsg, wParam, lParam);
}

LONG WINAPI InputLineWndProc(HWND hWnd, UINT uMsg, WPARAM wParam,
                             LPARAM lParam) {
  char inputBuffer[1024];

  switch (uMsg) {
  case WM_KILLFOCUS:
    if ((HWND)wParam == s_wcd.hWnd || (HWND)wParam == s_wcd.hwndErrorBox) {
      SetFocus(hWnd);
      return 0;
    }
    break;

  case WM_CHAR:
    if (wParam == 13) {
      GetWindowText(s_wcd.hwndInputLine, inputBuffer, sizeof(inputBuffer));
      strncat(s_wcd.consoleText, inputBuffer,
              sizeof(s_wcd.consoleText) - strlen(s_wcd.consoleText) - 5);
      strcat(s_wcd.consoleText, "\n");
      SetWindowText(s_wcd.hwndInputLine, "");

      // CON_Print( va( "]%s\n", inputBuffer ) );

      return 0;
    }
  }

  return CallWindowProc(s_wcd.SysInputLineWndProc, hWnd, uMsg, wParam, lParam);
}

/*
** Sys_CreateConsole
*/
void CON_InitInternal(void) {
  HDC hDC;
  WNDCLASSEX wc;
  RECT rect;
  const char *DEDCLASS = CLIENT_WINDOW_TITLE " Console";
  char windowName[192];

  int nHeight;
  int swidth, sheight;
  int DEDSTYLE = WS_POPUPWINDOW | WS_CAPTION | WS_MINIMIZEBOX | WS_SIZEBOX;

  memset(&wc, 0, sizeof(wc));

  wc.cbSize = sizeof(wc);
  wc.style = 0;
  wc.lpfnWndProc = (WNDPROC)ConWndProc;
  wc.cbClsExtra = 0;
  wc.cbWndExtra = 0;
  wc.hInstance = g_wv.hInstance;
  wc.hIcon = (HICON)LoadImage(g_wv.hInstance, MAKEINTRESOURCE(IDI_ICON1),
                              IMAGE_ICON, GetSystemMetrics(SM_CXICON),
                              GetSystemMetrics(SM_CYICON), LR_DEFAULTCOLOR);
  wc.hIconSm = (HICON)LoadImage(g_wv.hInstance, MAKEINTRESOURCE(IDI_ICON1),
                                IMAGE_ICON, GetSystemMetrics(SM_CXSMICON),
                                GetSystemMetrics(SM_CYSMICON), LR_DEFAULTCOLOR);
  if (!wc.hIcon) {
    wc.hIcon = LoadIcon(g_wv.hInstance, MAKEINTRESOURCE(IDI_ICON1));
  }
  wc.hCursor = LoadCursor(NULL, IDC_ARROW);
  wc.hbrBackground = (void *)COLOR_WINDOW;
  wc.lpszMenuName = 0;
  wc.lpszClassName = DEDCLASS;

  if (!RegisterClassEx(&wc)) {
    return;
  }

  rect.left = 0;
  rect.right = SYSCON_DEFAULT_WIDTH;
  rect.top = 0;
  rect.bottom = SYSCON_DEFAULT_HEIGHT;
  AdjustWindowRect(&rect, DEDSTYLE, FALSE);

  hDC = GetDC(GetDesktopWindow());
  swidth = GetDeviceCaps(hDC, HORZRES);
  sheight = GetDeviceCaps(hDC, VERTRES);
  ReleaseDC(GetDesktopWindow(), hDC);

  s_wcd.windowWidth = rect.right - rect.left + 1;
  s_wcd.windowHeight = rect.bottom - rect.top + 1;

  /* the console window names the same version line the server prints at
   * start-up */
  Com_sprintf(windowName, sizeof(windowName), "%s %s %s build %i Console",
              GAME_STRING, Q3_VERSION, PLATFORM_STRING, Sys_GetBuild());

  s_wcd.hWnd = CreateWindowEx(
      0, DEDCLASS, windowName, DEDSTYLE, (swidth - 600) / 2,
      (sheight - 450) / 2, rect.right - rect.left + 1,
      rect.bottom - rect.top + 1, NULL, NULL, g_wv.hInstance, NULL);

  if (s_wcd.hWnd == NULL) {
    return;
  }

  //
  // create fonts
  //
  hDC = GetDC(s_wcd.hWnd);
  nHeight = -MulDiv(8, GetDeviceCaps(hDC, LOGPIXELSY), 72);

  s_wcd.hfBufferFont =
      CreateFont(nHeight, 0, 0, 0, FW_LIGHT, 0, 0, 0, DEFAULT_CHARSET,
                 OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, DEFAULT_QUALITY,
                 FF_MODERN | FIXED_PITCH, "Courier New");

  ReleaseDC(s_wcd.hWnd, hDC);

  //
  // create the input line
  //
  s_wcd.hwndInputLine =
      CreateWindow("edit", NULL,
                   WS_CHILD | WS_VISIBLE | WS_BORDER | ES_LEFT | ES_AUTOHSCROLL,
                   6, 400, 528, 20, s_wcd.hWnd,
                   (HMENU)INPUT_ID, // child window ID
                   g_wv.hInstance, NULL);

  //
  // create the buttons
  //
  s_wcd.hwndButtonCopy = CreateWindow(
      "button", NULL, BS_PUSHBUTTON | WS_VISIBLE | WS_CHILD | BS_DEFPUSHBUTTON,
      5, 425, 72, 24, s_wcd.hWnd,
      (HMENU)COPY_ID, // child window ID
      g_wv.hInstance, NULL);
  SendMessageA(s_wcd.hwndButtonCopy, WM_SETTEXT, 0, (LPARAM) "copy");

  s_wcd.hwndButtonClear = CreateWindow(
      "button", NULL, BS_PUSHBUTTON | WS_VISIBLE | WS_CHILD | BS_DEFPUSHBUTTON,
      82, 425, 72, 24, s_wcd.hWnd,
      (HMENU)CLEAR_ID, // child window ID
      g_wv.hInstance, NULL);
  SendMessageA(s_wcd.hwndButtonClear, WM_SETTEXT, 0, (LPARAM) "clear");

  s_wcd.hwndButtonQuit = CreateWindow(
      "button", NULL, BS_PUSHBUTTON | WS_VISIBLE | WS_CHILD | BS_DEFPUSHBUTTON,
      462, 425, 72, 24, s_wcd.hWnd,
      (HMENU)QUIT_ID, // child window ID
      g_wv.hInstance, NULL);
  SendMessageA(s_wcd.hwndButtonQuit, WM_SETTEXT, 0, (LPARAM) "quit");

  //
  // create the scrollbuffer
  //
  s_wcd.hwndBuffer =
      CreateWindow("edit", NULL,
                   WS_CHILD | WS_VISIBLE | WS_VSCROLL | WS_BORDER | ES_LEFT |
                       ES_MULTILINE | ES_AUTOVSCROLL | ES_READONLY,
                   6, 6, 526, 390, s_wcd.hWnd,
                   (HMENU)EDIT_ID, // child window ID
                   g_wv.hInstance, NULL);
  SendMessageA(s_wcd.hwndBuffer, WM_SETFONT, (WPARAM)s_wcd.hfBufferFont, 0);

  s_wcd.SysInputLineWndProc = (WNDPROC)SetWindowLong(
      s_wcd.hwndInputLine, GWL_WNDPROC, (long)InputLineWndProc);
  SendMessageA(s_wcd.hwndInputLine, WM_SETFONT, (WPARAM)s_wcd.hfBufferFont, 0);

  ShowWindow(s_wcd.hWnd, SW_SHOWDEFAULT);
  UpdateWindow(s_wcd.hWnd);
  SetForegroundWindow(s_wcd.hWnd);
  SetFocus(s_wcd.hwndInputLine);

  s_wcd.visLevel = 1;
}

/*
** Sys_DestroyConsole
*/
void CON_Shutdown(void) {
  if (s_wcd.hWnd) {
    CON_Flush();
    ShowWindow(s_wcd.hWnd, SW_HIDE);
    CloseWindow(s_wcd.hWnd);
    DestroyWindow(s_wcd.hWnd);
    s_wcd.hWnd = 0;
  }
}

/*
** Sys_ShowConsole
*/
void CON_Show(int visLevel, qboolean quitOnClose) {
  s_wcd.quitOnClose = quitOnClose;
  mvabuf;

  if (visLevel == s_wcd.visLevel) {
    return;
  }

  s_wcd.visLevel = visLevel;

  if (!s_wcd.hWnd) {
    return;
  }

  switch (visLevel) {
  case 0:
    ShowWindow(s_wcd.hWnd, SW_HIDE);
    break;
  case 1:
    ShowWindow(s_wcd.hWnd, SW_SHOWNORMAL);
    SendMessageA(s_wcd.hwndBuffer, EM_LINESCROLL, 0, 0xffff);
    break;
  case 2:
    ShowWindow(s_wcd.hWnd, SW_MINIMIZE);
    break;
  default:
    Sys_Error(va("Invalid visLevel %d sent to Sys_ShowConsole\n", visLevel));
    break;
  }
}

/*
** Headless console input: a reader thread turns stdin (pipe, file or console)
** into lines, and CON_Input drains one line per call without ever blocking the
** frame. Polling was not reliable under Wine, where stdin's file type varies.
*/
static CRITICAL_SECTION s_headlessLock;
static HANDLE s_headlessThread;
static char s_headlessQueue[8192];
static size_t s_headlessQueueLen;
static char s_headlessLine[1024];

static DWORD WINAPI CON_HeadlessReader(LPVOID unused)
{
  char buf[512];
  DWORD got;
  HANDLE h = GetStdHandle(STD_INPUT_HANDLE);
  (void)unused;

  for (;;)
  {
    if (h == NULL || h == INVALID_HANDLE_VALUE)
      break;
    if (!ReadFile(h, buf, sizeof(buf), &got, NULL) || got == 0)
      break;

    EnterCriticalSection(&s_headlessLock);
    if (s_headlessQueueLen + got > sizeof(s_headlessQueue))
    {
      size_t drop = s_headlessQueueLen + got - sizeof(s_headlessQueue);
      if (drop >= s_headlessQueueLen)
        s_headlessQueueLen = 0;
      else
      {
        memmove(s_headlessQueue, s_headlessQueue + drop,
                s_headlessQueueLen - drop);
        s_headlessQueueLen -= drop;
      }
    }
    memcpy(s_headlessQueue + s_headlessQueueLen, buf, got);
    s_headlessQueueLen += got;
    LeaveCriticalSection(&s_headlessLock);
  }
  return 0;
}

static char *CON_HeadlessInput(void)
{
  size_t i, skip;
  int eof;

  if (!s_headlessThread)
  {
    InitializeCriticalSection(&s_headlessLock);
    s_headlessThread = CreateThread(NULL, 0, CON_HeadlessReader, NULL, 0, NULL);
  }

  EnterCriticalSection(&s_headlessLock);
  for (i = 0; i < s_headlessQueueLen; i++)
  {
    if (s_headlessQueue[i] == '\n' || s_headlessQueue[i] == '\r')
      break;
  }
  if (i < s_headlessQueueLen)
  {
    memcpy(s_headlessLine, s_headlessQueue, i);
    s_headlessLine[i] = 0;
    skip = i + 1;
    if (s_headlessQueue[i] == '\r' && skip < s_headlessQueueLen &&
        s_headlessQueue[skip] == '\n')
      skip++;
    memmove(s_headlessQueue, s_headlessQueue + skip,
            s_headlessQueueLen - skip);
    s_headlessQueueLen -= skip;
    LeaveCriticalSection(&s_headlessLock);
    return s_headlessLine;
  }
  eof = s_headlessThread &&
        WaitForSingleObject(s_headlessThread, 0) == WAIT_OBJECT_0;
  if (eof && s_headlessQueueLen)
  {
    memcpy(s_headlessLine, s_headlessQueue, s_headlessQueueLen);
    s_headlessLine[s_headlessQueueLen] = 0;
    s_headlessQueueLen = 0;
    LeaveCriticalSection(&s_headlessLock);
    return s_headlessLine;
  }
  LeaveCriticalSection(&s_headlessLock);
  return NULL;
}

/*
** Sys_ConsoleInput
*/
char *CON_Input(void) {
  if (Sys_IsHeadless())
    return CON_HeadlessInput();

  if (s_wcd.consoleText[0] == 0) {
    return NULL;
  }

  strcpy(s_wcd.returnedText, s_wcd.consoleText);
  s_wcd.consoleText[0] = 0;

  return s_wcd.returnedText;
}

/*
** Conbuf_AppendText
*/
void CON_Print(const char *pMsg) {
  char buffer[CONSOLE_BUFFER_SIZE * 2];
  char *b = buffer;
  const char *msg;
  int bufLen;
  int i = 0;

  //
  // if the message is REALLY long, use just the last portion of it
  //
  if (strlen(pMsg) > CONSOLE_BUFFER_SIZE - 1) {
    msg = pMsg + strlen(pMsg) - CONSOLE_BUFFER_SIZE + 1;
  } else {
    msg = pMsg;
  }

  //
  // copy into an intermediate buffer
  //
  while (msg[i] && ((b - buffer) < sizeof(buffer) - 1)) {
    if (msg[i] == '\n' && msg[i + 1] == '\r') {
      b[0] = '\r';
      b[1] = '\n';
      b += 2;
      i++;
    } else if (msg[i] == '\r') {
      b[0] = '\r';
      b[1] = '\n';
      b += 2;
    } else if (msg[i] == '\n') {
      b[0] = '\r';
      b[1] = '\n';
      b += 2;
    } else if (Q_IsColorString(&msg[i])) {
      i++;
    } else {
      *b = msg[i];
      b++;
    }
    i++;
  }
  *b = 0;
  bufLen = b - buffer;

  /* Headless servers feed a wrapper (or systemd) through stdout. When stdout is
     an interactive Windows terminal, emit 24-bit ANSI styling; when piped/redirected,
     emit clean plain structured lines. */
  if (Sys_IsHeadless()) {
    const char *p = pMsg;
    con_headless_init_vt();
    while (*p) {
      char c = *p++;
      if (c == '\n') {
        con_headless_flush_line();
      } else if (c != '\r') {
        if (s_headless_len + 1 < sizeof(s_headless_line))
          s_headless_line[s_headless_len++] = c;
      }
    }
    return;
  }

  //
  // queue it for the window thread (CON_FlushPending); when the queue is full
  // the oldest text goes
  //
  CON_PendingLock();
  if (s_pendingLen + bufLen > CON_PENDING_SIZE) {
    int drop = s_pendingLen + bufLen - CON_PENDING_SIZE;
    memmove(s_pending, s_pending + drop, s_pendingLen - drop);
    s_pendingLen -= drop;
  }
  memcpy(s_pending + s_pendingLen, buffer, bufLen);
  s_pendingLen += bufLen;
  CON_PendingUnlock();
}

void CON_DisableDraw() {
  if (!s_wcd.hwndBuffer)
    return;
  SendMessage(s_wcd.hwndBuffer, WM_SETREDRAW, (WPARAM)FALSE, 0);
}

void CON_EnableDraw() {
  if (!s_wcd.hwndBuffer)
    return;
  SendMessageA(s_wcd.hwndBuffer, WM_SETREDRAW, (WPARAM)TRUE, 0);
}