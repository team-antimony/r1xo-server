/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* In-process 32-bit listen-server DLL runtime (PROFILE=listen). */

#include "r1xo_listen.h"
#include "r1xo_profile.h"

#if defined(R1XO_PROFILE_LISTEN) && defined(_WIN32)

#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <windows.h>

#include "cmd.h"
#include "cvar.h"
#include "filesystem.h"
#include "q_shared.h"
#include "qcommon.h"
#include "qcommon_io.h"
#include "qcommon_logprint.h"
#include "qcommon_mem.h"
#include "server.h"
#include "sys_main.h"
#include "sys_thread.h"
#include "v461_ifs_cache.h"
#include "v461_tables.h"
#include "win32/sys_win32.h"
#include "xassets/extractor.h"

#include <setjmp.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern void Sys_ForceHeadless(void);
extern void Sys_InitThreadContext(void);
extern void NET_Shutdown(void);
extern cvar_t *com_sv_running;
extern qboolean com_errorEntered;

/* Right-sized power-of-two SPSC loopback rings keeping the ~2.00 MB .bss
 * footprint (0 extra 32-bit VA):
 *  - C2S: 256 slots x 4096 B (1.00 MB; 255 usable slots = 2.55 s at 100 Hz
 *    max_packets, 2x retail 0x005B2C10 CL_WritePacket's 2048 B msg buffer).
 *  - S2C: 64 slots x 16448 B (1.004 MB; 63 usable slots > CODOL_MAX_FRAGMENTS
 *    32 for full CODOL_NetchanSubmit bursts, > SV_OUTPUTBUF_LENGTH 16384 + OOB). */
#define R1XO_LISTEN_C2S_SLOTS 256u
#define R1XO_LISTEN_C2S_MASK (R1XO_LISTEN_C2S_SLOTS - 1u)
#define R1XO_LISTEN_C2S_PKT_MAX 4096u

#define R1XO_LISTEN_S2C_SLOTS 64u
#define R1XO_LISTEN_S2C_MASK (R1XO_LISTEN_S2C_SLOTS - 1u)
#define R1XO_LISTEN_S2C_PKT_MAX 16448u

typedef struct {
  volatile LONG lock;
  volatile uint32_t head;
  volatile uint32_t tail;
  uint32_t mask;
  uint32_t pkt_max;
  uint32_t *lens;
  uint8_t *data;
} r1_spsc_ring_t;

static uint32_t g_c2s_lens[R1XO_LISTEN_C2S_SLOTS];
static uint8_t g_c2s_data[R1XO_LISTEN_C2S_SLOTS][R1XO_LISTEN_C2S_PKT_MAX];
static r1_spsc_ring_t g_c2s_ring = {
    0, 0u, 0u, R1XO_LISTEN_C2S_MASK, R1XO_LISTEN_C2S_PKT_MAX, g_c2s_lens,
    &g_c2s_data[0][0]};

static uint32_t g_s2c_lens[R1XO_LISTEN_S2C_SLOTS];
static uint8_t g_s2c_data[R1XO_LISTEN_S2C_SLOTS][R1XO_LISTEN_S2C_PKT_MAX];
static r1_spsc_ring_t g_s2c_ring = {
    0, 0u, 0u, R1XO_LISTEN_S2C_MASK, R1XO_LISTEN_S2C_PKT_MAX, g_s2c_lens,
    &g_s2c_data[0][0]};

static inline void ring_lock(r1_spsc_ring_t *r) {
  while (InterlockedCompareExchange(&r->lock, 1, 0) != 0)
    __asm__ __volatile__("pause" ::: "memory");
}

static inline void ring_unlock(r1_spsc_ring_t *r) {
  InterlockedExchange(&r->lock, 0);
}

static int ring_push(r1_spsc_ring_t *r, const void *src, int len) {
  uint32_t head, tail, next;
  if (!src || len <= 0 || (uint32_t)len > r->pkt_max)
    return 0;
  ring_lock(r);
  head = r->head;
  tail = r->tail;
  next = (head + 1u) & r->mask;
  if (next == tail) {
    ring_unlock(r);
    return 0; /* ring full: drop like UDP */
  }
  memcpy(r->data + ((size_t)head * r->pkt_max), src, (size_t)len);
  r->lens[head] = (uint32_t)len;
  r->head = next;
  ring_unlock(r);
  return 1;
}

static int ring_pop(r1_spsc_ring_t *r, void *dst, int cap) {
  uint32_t tail, head, len;
  if (!dst || cap <= 0)
    return 0;
  ring_lock(r);
  tail = r->tail;
  head = r->head;
  if (tail == head) {
    ring_unlock(r);
    return 0;
  }
  len = r->lens[tail];
  if (len > (uint32_t)cap)
    len = (uint32_t)cap;
  memcpy(dst, r->data + ((size_t)tail * r->pkt_max), len);
  r->tail = (tail + 1u) & r->mask;
  ring_unlock(r);
  return (int)len;
}

static int ring_has_data(r1_spsc_ring_t *r) {
  int has;
  ring_lock(r);
  has = (r->head != r->tail);
  ring_unlock(r);
  return has;
}

static void ring_reset(r1_spsc_ring_t *r) {
  ring_lock(r);
  r->head = 0u;
  r->tail = 0u;
  ring_unlock(r);
}

#define R1XO_LISTEN_CMD_SLOTS 32
#define R1XO_LISTEN_CMD_MAX 4096

typedef struct {
  char cmd[R1XO_LISTEN_CMD_MAX];
  char spawn_map[64];
  char spawn_gametype[32];
  int is_spawn;
} r1_cmd_entry_t;

static HMODULE g_dll_hinst;
static HANDLE g_server_thread;
static DWORD g_server_tid;
static HANDLE g_ready_event;
static HANDLE g_work_event;
static WSAEVENT g_sock_event;
static SOCKET g_sock_bound = INVALID_SOCKET;
static CRITICAL_SECTION g_state_lock;
static volatile LONG g_lock_ready;
static volatile LONG g_shutdown_requested;
static volatile LONG g_inited;
static volatile LONG g_spawn_pending;

static char g_cfg_base_path[MAX_PATH];
static char g_cfg_iips_path[MAX_PATH];
static char g_cfg_cache_path[MAX_PATH];
static uint16_t g_cfg_port;
static r1xo_listen_log_cb_t g_log_cb;
static void *g_log_user;

static r1_cmd_entry_t g_cmd_queue[R1XO_LISTEN_CMD_SLOTS];
static int g_cmd_head;
static int g_cmd_tail;

static r1xo_listen_status_t g_status;

static jmp_buf g_listen_jmp;
static volatile int g_listen_jmp_valid;
static char g_fatal_msg[256];

static uint64_t listen_qpc_ms(void) {
  static LARGE_INTEGER freq;
  LARGE_INTEGER now;
  if (freq.QuadPart == 0) {
    QueryPerformanceFrequency(&freq);
  }
  QueryPerformanceCounter(&now);
  if (freq.QuadPart <= 0)
    return (uint64_t)GetTickCount();
  return (uint64_t)((now.QuadPart * 1000LL) / freq.QuadPart);
}

static void listen_emit_stage(const char *fmt, ...) {
  char body[512];
  char line[600];
  va_list ap;
  va_start(ap, fmt);
  vsnprintf(body, sizeof(body), fmt, ap);
  va_end(ap);
  snprintf(line, sizeof(line), "R1XO_LISTEN_STAGE %s\n", body);
  R1XO_ListenLogLine(line);
}

static void listen_signal_work(void) {
  HANDLE ev = g_work_event;
  if (ev)
    SetEvent(ev);
}

static void listen_prewarm_startup_index(void) {
  static const char *const startup_zones[8] = {
      "code_post_gfx_default_mp",
      "code_post_gfx_mp",
      "localized_code_post_gfx_mp",
      "common_marketplace_lite",
      "common_marketplace_lite1",
      "localized_common_marketplace_lite",
      "common_mp",
      "localized_common_mp",
  };
  char ifs[128], member[256];
  size_t i;
  if (!V461_IfsIsConfigured())
    return;
  for (i = 0; i < sizeof(startup_zones) / sizeof(startup_zones[0]); ++i) {
    (void)V461_IfsResolveZone(startup_zones[i], ifs, sizeof(ifs), member,
                              sizeof(member));
  }
}

static int listen_preflight_map_exists(const char *mapname) {
  char ifs[128], member[256];
  char path[MAX_PATH + 64];
  DWORD attr;
  cvar_t *bp;
  if (!mapname || !mapname[0])
    return 0;
  if (!V461_IfsIsConfigured())
    return 1;
  if (V461_IfsResolveZone(mapname, ifs, sizeof(ifs), member, sizeof(member)))
    return 1;
  bp = Cvar_FindVar("fs_basepath");
  if (bp && bp->string && bp->string[0]) {
    snprintf(path, sizeof(path), "%s\\zone\\%s.ff", bp->string, mapname);
    attr = GetFileAttributesA(path);
    if (attr != INVALID_FILE_ATTRIBUTES && !(attr & FILE_ATTRIBUTE_DIRECTORY))
      return 1;
    snprintf(path, sizeof(path), "%s\\%s.ff", bp->string, mapname);
    attr = GetFileAttributesA(path);
    if (attr != INVALID_FILE_ATTRIBUTES && !(attr & FILE_ATTRIBUTE_DIRECTORY))
      return 1;
  }
  return 0;
}

static void ensure_state_lock(void) {
  while (InterlockedCompareExchange(&g_lock_ready, 1, 0) == 1)
    Sleep(0);
  if (g_lock_ready == 1) {
    InitializeCriticalSection(&g_state_lock);
    InterlockedExchange(&g_lock_ready, 2);
  }
}

static void set_state_locked(int32_t st, const char *err) {
  g_status.state = st;
  if (err) {
    snprintf(g_status.last_error, sizeof(g_status.last_error), "%s", err);
  }
}

static void set_state(int32_t st, const char *err) {
  EnterCriticalSection(&g_state_lock);
  set_state_locked(st, err);
  LeaveCriticalSection(&g_state_lock);
}

static int enqueue_cmd_entry(const char *cmd, const char *spawn_map,
                             const char *spawn_gametype, int is_spawn) {
  int next;
  if (!cmd || !cmd[0])
    return 0;
  EnterCriticalSection(&g_state_lock);
  next = (g_cmd_head + 1) % R1XO_LISTEN_CMD_SLOTS;
  if (next == g_cmd_tail) {
    LeaveCriticalSection(&g_state_lock);
    return 0;
  }
  snprintf(g_cmd_queue[g_cmd_head].cmd, R1XO_LISTEN_CMD_MAX, "%s", cmd);
  snprintf(g_cmd_queue[g_cmd_head].spawn_map,
           sizeof(g_cmd_queue[g_cmd_head].spawn_map), "%s",
           spawn_map ? spawn_map : "");
  snprintf(g_cmd_queue[g_cmd_head].spawn_gametype,
           sizeof(g_cmd_queue[g_cmd_head].spawn_gametype), "%s",
           spawn_gametype ? spawn_gametype : "");
  g_cmd_queue[g_cmd_head].is_spawn = is_spawn;
  g_cmd_head = next;
  LeaveCriticalSection(&g_state_lock);
  listen_signal_work();
  return 1;
}

static int enqueue_cmd(const char *cmd) {
  return enqueue_cmd_entry(cmd, NULL, NULL, 0);
}

static void refresh_status_from_engine(void) {
  cvar_t *mn = Cvar_FindVar("mapname");
  cvar_t *gt = Cvar_FindVar("g_gametype");
  cvar_t *mc = Cvar_FindVar("sv_maxclients");
  cvar_t *np = Cvar_FindVar("net_port");
  int running = (com_sv_running && com_sv_running->boolean) ? 1 : 0;
  int clients = 0;
  int maxc = mc ? mc->integer : 0;
  int i;

  if (running && maxc > 0) {
    int lim = maxc < MAX_CLIENTS ? maxc : MAX_CLIENTS;
    for (i = 0; i < lim; ++i) {
      if (svs.clients[i].state >= CS_CONNECTED &&
          svs.clients[i].netchan.remoteAddress.type != NA_BOT)
        ++clients;
    }
  }

  EnterCriticalSection(&g_state_lock);
  if (!g_shutdown_requested) {
    if (running) {
      if (g_status.state != R1XO_LISTEN_STATE_RUNNING) {
        g_status.last_error[0] = '\0';
      }
      g_status.state = R1XO_LISTEN_STATE_RUNNING;
    } else if (g_status.state != R1XO_LISTEN_STATE_ERROR && !g_spawn_pending) {
      g_status.state = R1XO_LISTEN_STATE_IDLE;
    }
  }
  g_status.net_port =
      (uint16_t)((np && np->integer > 0) ? np->integer : g_cfg_port);
  g_status.client_count = clients;
  g_status.max_clients = maxc;
  snprintf(g_status.mapname, sizeof(g_status.mapname), "%s",
           (running && mn && mn->string) ? mn->string : "");
  snprintf(g_status.gametype, sizeof(g_status.gametype), "%s",
           (running && gt && gt->string) ? gt->string : "");
  LeaveCriticalSection(&g_state_lock);
}

static void build_init_cmdline(char *out, size_t out_sz) {
  int pos = 0;
  pos += snprintf(out + pos, out_sz - (size_t)pos,
                  "+set dedicated 1 +set sv_lanOnly 1 "
                  "+set codol_quitAfterMatch 0 +set codol_v461Cache 1 "
                  "+set net_port %u",
                  (unsigned)g_cfg_port);
  if (g_cfg_base_path[0] && (size_t)pos < out_sz) {
    char data_base[MAX_PATH + 32];
    char data_home[MAX_PATH + 32];
    char ovl[MAX_PATH + 32];
    DWORD attr;
    snprintf(data_base, sizeof(data_base), "%s\\data\\base", g_cfg_base_path);
    attr = GetFileAttributesA(data_base);
    if (attr != INVALID_FILE_ATTRIBUTES && (attr & FILE_ATTRIBUTE_DIRECTORY)) {
      pos += snprintf(out + pos, out_sz - (size_t)pos,
                      " +set fs_basepath \"%s\"", data_base);
      snprintf(data_home, sizeof(data_home), "%s\\data\\home\\listen",
               g_cfg_base_path);
      if ((size_t)pos < out_sz) {
        pos += snprintf(out + pos, out_sz - (size_t)pos,
                        " +set fs_homepath \"%s\"", data_home);
      }
    } else {
      pos += snprintf(out + pos, out_sz - (size_t)pos,
                      " +set fs_basepath \"%s\"", g_cfg_base_path);
    }
    snprintf(ovl, sizeof(ovl), "%s\\scripts\\overlay319", g_cfg_base_path);
    attr = GetFileAttributesA(ovl);
    if (attr != INVALID_FILE_ATTRIBUTES && (attr & FILE_ATTRIBUTE_DIRECTORY) &&
        (size_t)pos < out_sz) {
      pos += snprintf(out + pos, out_sz - (size_t)pos,
                      " +set codol_scriptNativeOverlay \"%s\"", ovl);
    }
  }
  if (g_cfg_iips_path[0] && (size_t)pos < out_sz) {
    pos += snprintf(out + pos, out_sz - (size_t)pos,
                    " +set codol_319IipsPath \"%s\"", g_cfg_iips_path);
  }
  if (g_cfg_cache_path[0] && (size_t)pos < out_sz) {
    pos += snprintf(out + pos, out_sz - (size_t)pos,
                    " +set codol_319CachePath \"%s\"", g_cfg_cache_path);
  }
}

static void listen_test_fatal_f(void) {
  Com_Error(ERR_FATAL, "r1_listen forced fatal error test");
}

static DWORD WINAPI listen_server_thread(LPVOID param) {
  char dll_path[MAX_PATH];
  char cmdline[4096];
  char *last_sep;
  int jmp_rc;
  (void)param;

  g_server_tid = GetCurrentThreadId();
  /* Keep initialization / fastfile decompression below the client render
   * thread so spawning or pre-warming never stutters the main game loop. */
  SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
  Sys_ForceHeadless();

  dll_path[0] = '\0';
  if (GetModuleFileNameA(g_dll_hinst, dll_path, sizeof(dll_path)) > 0 &&
      dll_path[0]) {
    Sys_SetExeFile(dll_path);
    last_sep = strrchr(dll_path, '\\');
    if (last_sep) {
      *last_sep = '\0';
      Sys_SetExeFileShort(last_sep + 1);
      Sys_SetBinaryPath(dll_path);
    }
  }
  if (g_cfg_base_path[0]) {
    Sys_SetDefaultInstallPath(g_cfg_base_path);
  }

  Sys_InitThreadContext();
  Sys_TimerInit();
  Sys_PlatformInit();
  Sys_InitializeCriticalSections();
  Sys_InitMainThread();
  Com_InitSmallZoneMemory();
  CON_Init();
  extractor_init();

  build_init_cmdline(cmdline, sizeof(cmdline));

  g_listen_jmp_valid = 1;
  jmp_rc = setjmp(g_listen_jmp);
  if (jmp_rc != 0) {
    set_state(R1XO_LISTEN_STATE_ERROR,
              g_fatal_msg[0] ? g_fatal_msg : "Com_Init fatal error");
    SetEvent(g_ready_event);
    g_listen_jmp_valid = 0;
    return 1;
  }

  {
    uint64_t t_init0 = listen_qpc_ms();
    uint64_t t_com, t_tables, t_idx;
    listen_emit_stage("{\"schema\":1,\"phase\":\"init\",\"edge\":\"begin\",\"monotonic_ms\":%llu}",
                      (unsigned long long)t_init0);
    Com_Init(cmdline);
    t_com = listen_qpc_ms();
    Cmd_AddCommand("r1xo_listen_test_fatal", listen_test_fatal_f);
    /* Apply standard 3.19 multiplayer gameplay defaults (matching codomp319.mp.cfg.in)
     * so in-process matches have composed weapons, 3.19 anims, tables, and 30 Hz ticks. */
    Cbuf_AddText(
        "set sv_fps 30\n"
        "set codol_qaComposeWeapons all\n"
        "set codol_qaWeaponParts 5:3048\n"
        "set codol_qaDefaultArms fja_redsnake_ss_f_vmchar\n"
        "set codol_qaAppearance \"1 0 0 1 1 71 54 1 0 0 0 0 0 0\"\n"
        "set codol_iw4SpawnRaise 0\n"
        "set codol_qaConstChecksum 2426699851\n"
        "set codol_319WeaponAnims 1\n"
        "set codol_319Arms body_juggernaut_vip_whiteblue_vmchar\n"
        "set codol_319TraceAnims 0\n"
        "set scr_game_playerwaittime 15\n"
        "set scr_game_matchstarttime 5\n"
        "set scr_r1xo_wait_for_human 1\n"
        "set scr_codol_bots 0\n"
        "set sv_botNames \"botnames.txt\"\n"
        "set codol_319Tables \"mp/coAbilityModifiersTable.csv mp/coPerkStatsTable.csv "
        "mp/coKillstreakStatsTable.csv mp/coKnifeStatsTable.csv mp/camoTable.csv "
        "mp/coChestRigs.csv mp/coWeapModels/at4_mp.csv mp/factionTable.csv\"\n");
    Cbuf_Execute();
    /* Pre-warm immutable v461 marketplace/playeranim tables and the 8 base
     * startup zone index entries during background menu login. */
    (void)V461_TablesBuild();
    t_tables = listen_qpc_ms();
    listen_prewarm_startup_index();
    t_idx = listen_qpc_ms();
    listen_emit_stage(
        "{\"schema\":1,\"phase\":\"init\",\"edge\":\"end\",\"com_init_ms\":%llu,"
        "\"v461_tables_ms\":%llu,\"startup_index_ms\":%llu,\"total_ms\":%llu}",
        (unsigned long long)(t_com - t_init0),
        (unsigned long long)(t_tables - t_com),
        (unsigned long long)(t_idx - t_tables),
        (unsigned long long)(t_idx - t_init0));
  }
  set_state(R1XO_LISTEN_STATE_IDLE, "");
  refresh_status_from_engine();
  SetEvent(g_ready_event);

  while (!g_shutdown_requested) {
    int cur_prio = THREAD_PRIORITY_BELOW_NORMAL;
    jmp_rc = setjmp(g_listen_jmp);
    if (jmp_rc != 0) {
      if (g_shutdown_requested)
        break;
      com_errorEntered = qfalse;
      if (com_sv_running && com_sv_running->boolean) {
        SV_Shutdown("Listen server recovered from error");
      }
      r1xo_listen_reset_loopback();
      set_state(R1XO_LISTEN_STATE_ERROR,
                g_fatal_msg[0] ? g_fatal_msg : "Recovered from fatal error");
      g_fatal_msg[0] = '\0';
      SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
      continue;
    }

    /* Run queued commands (including map loads) at BELOW_NORMAL priority so
     * zone decompression does not starve the client's D3D9 render thread.
     * Install a valid Com_Error abortframe around command execution so an
     * ERR_DROP inside Cbuf_Execute() (e.g. map archive failure) never
     * longjmps into an already-returned Com_Frame() stack frame. */
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
    {
      jmp_buf *cmd_abort = (jmp_buf *)Sys_GetValue(2);
      if (!cmd_abort || setjmp(*cmd_abort) == 0) {
        R1XO_ListenProcessCommands();
      } else {
        Sys_EnterCriticalSection(CRITSECT_COM_ERROR);
        com_errorEntered = qfalse;
        Sys_LeaveCriticalSection(CRITSECT_COM_ERROR);
        Cbuf_Init();
        InterlockedExchange(&g_spawn_pending, 0);
      }
    }
    if (g_shutdown_requested)
      break;
    cur_prio = (com_sv_running && com_sv_running->boolean)
                   ? THREAD_PRIORITY_NORMAL
                   : THREAD_PRIORITY_BELOW_NORMAL;
    SetThreadPriority(GetCurrentThread(), cur_prio);
    Com_Frame();
    refresh_status_from_engine();
  }

  {
    uint64_t t_shut0 = listen_qpc_ms();
    g_listen_jmp_valid = 0;
    set_state(R1XO_LISTEN_STATE_STOPPING, NULL);
    if (g_sock_event) {
      if (g_sock_bound != INVALID_SOCKET) {
        WSAEventSelect(g_sock_bound, NULL, 0);
        g_sock_bound = INVALID_SOCKET;
      }
      WSACloseEvent(g_sock_event);
      g_sock_event = NULL;
    }
    if (com_sv_running && com_sv_running->boolean) {
      SV_Shutdown("EXE_SERVERQUIT");
    }
    NET_Shutdown();
    Com_CloseLogFiles();
    FS_Shutdown(qtrue);
    r1xo_listen_reset_loopback();
    listen_emit_stage("{\"schema\":1,\"phase\":\"shutdown\",\"edge\":\"end\",\"elapsed_ms\":%llu}",
                      (unsigned long long)(listen_qpc_ms() - t_shut0));
    set_state(R1XO_LISTEN_STATE_UNINIT, "");
  }
  return 0;
}

BOOL WINAPI DllMain(HINSTANCE hinst, DWORD reason, LPVOID reserved) {
  (void)reserved;
  if (reason == DLL_PROCESS_ATTACH) {
    g_dll_hinst = hinst;
    DisableThreadLibraryCalls(hinst);
  }
  return TRUE;
}

/* ---- Internal server hooks ---- */

int R1XO_ListenIsActive(void) { return g_inited != 0; }

int R1XO_ListenIsShuttingDown(void) { return g_shutdown_requested != 0; }

int R1XO_ListenHasPendingWork(void) {
  int has_cmd;
  if (g_shutdown_requested)
    return 1;
  if (ring_has_data(&g_c2s_ring))
    return 1;
  EnterCriticalSection(&g_state_lock);
  has_cmd = (g_cmd_head != g_cmd_tail);
  LeaveCriticalSection(&g_state_lock);
  return has_cmd;
}

void R1XO_ListenWaitForWork(int sock_fd, int usec) {
  HANDLE handles[2];
  DWORD count = 0;
  DWORD timeout_ms;
  DWORD rc;
  SOCKET s = (SOCKET)sock_fd;

  if (usec <= 0 || g_shutdown_requested || R1XO_ListenHasPendingWork())
    return;

  if (g_work_event)
    handles[count++] = g_work_event;

  if (s != INVALID_SOCKET) {
    if (!g_sock_event)
      g_sock_event = WSACreateEvent();
    if (g_sock_event) {
      if (g_sock_bound != s) {
        if (g_sock_bound != INVALID_SOCKET)
          WSAEventSelect(g_sock_bound, NULL, 0);
        if (WSAEventSelect(s, g_sock_event, FD_READ) == 0)
          g_sock_bound = s;
      }
      if (g_sock_bound == s)
        handles[count++] = g_sock_event;
    }
  }

  timeout_ms = (DWORD)((usec + 999) / 1000);
  if (timeout_ms == 0)
    timeout_ms = 1;

  if (count == 0) {
    Sleep(timeout_ms);
    return;
  }

  rc = WaitForMultipleObjects(count, handles, FALSE, timeout_ms);
  if (g_sock_event && rc == WAIT_OBJECT_0 + (g_work_event ? 1u : 0u)) {
    WSAResetEvent(g_sock_event);
  }
}

void R1XO_ListenProcessCommands(void) {
  r1_cmd_entry_t entry;
  for (;;) {
    EnterCriticalSection(&g_state_lock);
    if (g_cmd_head == g_cmd_tail) {
      LeaveCriticalSection(&g_state_lock);
      break;
    }
    entry = g_cmd_queue[g_cmd_tail];
    g_cmd_tail = (g_cmd_tail + 1) % R1XO_LISTEN_CMD_SLOTS;
    LeaveCriticalSection(&g_state_lock);

    if (entry.is_spawn) {
      if (!listen_preflight_map_exists(entry.spawn_map)) {
        char err[256];
        int running = (com_sv_running && com_sv_running->boolean) ? 1 : 0;
        snprintf(err, sizeof(err),
                 "CoDOL map preflight failed: %s not found", entry.spawn_map);
        listen_emit_stage(
            "{\"schema\":1,\"phase\":\"spawn\",\"edge\":\"rejected\","
            "\"map\":\"%s\",\"reason\":\"map_not_found\"}",
            entry.spawn_map);
        EnterCriticalSection(&g_state_lock);
        if (running) {
          snprintf(g_status.last_error, sizeof(g_status.last_error), "%s", err);
        } else {
          set_state_locked(R1XO_LISTEN_STATE_ERROR, err);
        }
        LeaveCriticalSection(&g_state_lock);
        InterlockedExchange(&g_spawn_pending, 0);
        continue;
      }
      {
        uint64_t t0 = listen_qpc_ms();
        int ok;
        r1xo_listen_reset_loopback();
        EnterCriticalSection(&g_state_lock);
        g_status.last_error[0] = '\0';
        LeaveCriticalSection(&g_state_lock);
        listen_emit_stage(
            "{\"schema\":1,\"phase\":\"spawn\",\"edge\":\"begin\","
            "\"map\":\"%s\",\"gametype\":\"%s\",\"monotonic_ms\":%llu}",
            entry.spawn_map, entry.spawn_gametype, (unsigned long long)t0);
        Cbuf_AddText(entry.cmd);
        Cbuf_AddText("\n");
        Cbuf_Execute();
        ok = (com_sv_running && com_sv_running->boolean) ? 1 : 0;
        listen_emit_stage(
            "{\"schema\":1,\"phase\":\"spawn\",\"edge\":\"end\","
            "\"map\":\"%s\",\"gametype\":\"%s\",\"elapsed_ms\":%llu,\"ok\":%s}",
            entry.spawn_map, entry.spawn_gametype,
            (unsigned long long)(listen_qpc_ms() - t0), ok ? "true" : "false");
        InterlockedExchange(&g_spawn_pending, 0);
        continue;
      }
    }

    Cbuf_AddText(entry.cmd);
    Cbuf_AddText("\n");
    Cbuf_Execute();
    InterlockedExchange(&g_spawn_pending, 0);
  }
}

int R1XO_ListenRecvFromClient(void *buf, int buf_cap) {
  return ring_pop(&g_c2s_ring, buf, buf_cap);
}

int R1XO_ListenSendToClient(const void *data, int len) {
  return ring_push(&g_s2c_ring, data, len);
}

void R1XO_ListenLogLine(const char *msg) {
  r1xo_listen_log_cb_t cb = g_log_cb;
  if (cb && msg)
    cb(msg, g_log_user);
}

void R1XO_ListenNoteError(const char *msg) {
  if (!g_inited)
    return;
  r1xo_listen_reset_loopback();
  InterlockedExchange(&g_spawn_pending, 0);
  set_state(R1XO_LISTEN_STATE_ERROR,
            (msg && msg[0]) ? msg : "Server error");
}

__attribute__((noreturn)) void R1XO_ListenLongjmpExit(int exit_code) {
  if (GetCurrentThreadId() == g_server_tid && g_listen_jmp_valid) {
    longjmp(g_listen_jmp, exit_code ? 2 : 1);
  }
  ExitThread((DWORD)exit_code);
}

__attribute__((noreturn)) void R1XO_ListenHandleFatal(const char *msg) {
  if (msg && msg[0]) {
    snprintf(g_fatal_msg, sizeof(g_fatal_msg), "%s", msg);
  } else {
    snprintf(g_fatal_msg, sizeof(g_fatal_msg), "fatal server error");
  }
  R1XO_ListenLongjmpExit(2);
}

/* ---- Exported C ABI ---- */

int __cdecl r1xo_listen_api_version(void) { return R1XO_LISTEN_API_VERSION; }

int __cdecl r1xo_listen_init(const r1xo_listen_init_cfg_t *cfg) {
  ensure_state_lock();
  if (!cfg || cfg->struct_size < sizeof(r1xo_listen_init_cfg_t))
    return 0;
  if (InterlockedCompareExchange(&g_inited, 1, 0) != 0)
    return 1; /* already initialized */

  g_shutdown_requested = 0;
  g_spawn_pending = 0;
  g_cmd_head = 0;
  g_cmd_tail = 0;
  g_fatal_msg[0] = '\0';
  ring_reset(&g_c2s_ring);
  ring_reset(&g_s2c_ring);

  snprintf(g_cfg_base_path, sizeof(g_cfg_base_path), "%s",
           cfg->base_path ? cfg->base_path : "");
  snprintf(g_cfg_iips_path, sizeof(g_cfg_iips_path), "%s",
           cfg->iips_path ? cfg->iips_path : "");
  snprintf(g_cfg_cache_path, sizeof(g_cfg_cache_path), "%s",
           cfg->cache_path ? cfg->cache_path : "");
  g_cfg_port = cfg->net_port ? cfg->net_port : 28971u;
  g_log_cb = cfg->log_cb;
  g_log_user = cfg->log_user;

  memset(&g_status, 0, sizeof(g_status));
  g_status.struct_size = sizeof(g_status);
  g_status.state = R1XO_LISTEN_STATE_STARTING;
  g_status.net_port = g_cfg_port;

  g_ready_event = CreateEventA(NULL, TRUE, FALSE, NULL);
  if (!g_ready_event) {
    InterlockedExchange(&g_inited, 0);
    return 0;
  }
  g_work_event = CreateEventA(NULL, FALSE, FALSE, NULL);
  if (!g_work_event) {
    CloseHandle(g_ready_event);
    g_ready_event = NULL;
    InterlockedExchange(&g_inited, 0);
    return 0;
  }

  /* Match the dedicated server's 8 MB main-thread stack for GSC/v461. */
  g_server_thread = CreateThread(NULL, 0x800000u, listen_server_thread, NULL,
                                 STACK_SIZE_PARAM_IS_A_RESERVATION, NULL);
  if (!g_server_thread) {
    CloseHandle(g_work_event);
    g_work_event = NULL;
    CloseHandle(g_ready_event);
    g_ready_event = NULL;
    InterlockedExchange(&g_inited, 0);
    return 0;
  }
  return 1;
}

int __cdecl r1xo_listen_wait_ready(uint32_t timeout_ms) {
  DWORD rc;
  if (!g_inited || !g_ready_event)
    return 0;
  rc = WaitForSingleObject(g_ready_event, (DWORD)timeout_ms);
  if (rc != WAIT_OBJECT_0)
    return 0;
  return g_status.state == R1XO_LISTEN_STATE_IDLE ||
         g_status.state == R1XO_LISTEN_STATE_RUNNING;
}

int __cdecl r1xo_listen_spawn(const r1xo_listen_spawn_cfg_t *cfg) {
  char buf[R1XO_LISTEN_CMD_MAX];
  int pos = 0;
  if (!g_inited || !cfg || cfg->struct_size < sizeof(r1xo_listen_spawn_cfg_t) ||
      !cfg->mapname || !cfg->mapname[0])
    return 0;

  EnterCriticalSection(&g_state_lock);
  InterlockedExchange(&g_spawn_pending, 1);
  if (g_status.state == R1XO_LISTEN_STATE_ERROR) {
    set_state_locked(R1XO_LISTEN_STATE_IDLE, "");
  }
  LeaveCriticalSection(&g_state_lock);

  if (cfg->pre_commands && cfg->pre_commands[0]) {
    pos += snprintf(buf + pos, sizeof(buf) - (size_t)pos, "%s\n",
                    cfg->pre_commands);
  }
  if (cfg->gametype && cfg->gametype[0] && (size_t)pos < sizeof(buf)) {
    pos += snprintf(buf + pos, sizeof(buf) - (size_t)pos,
                    "set g_gametype %s\n", cfg->gametype);
  }
  if (cfg->maxclients > 0 && (size_t)pos < sizeof(buf)) {
    pos += snprintf(buf + pos, sizeof(buf) - (size_t)pos,
                    "set sv_maxclients %d\n", cfg->maxclients);
  }
  if ((size_t)pos < sizeof(buf)) {
    pos += snprintf(buf + pos, sizeof(buf) - (size_t)pos, "%s %s\n",
                    cfg->cheats ? "devmap" : "map", cfg->mapname);
  }
  if (!enqueue_cmd_entry(buf, cfg->mapname, cfg->gametype, 1)) {
    InterlockedExchange(&g_spawn_pending, 0);
    return 0;
  }
  return 1;
}

int __cdecl r1xo_listen_exec(const char *cmd) {
  if (!g_inited || !cmd || !cmd[0])
    return 0;
  return enqueue_cmd(cmd);
}

int __cdecl r1xo_listen_killserver(void) {
  if (!g_inited)
    return 0;
  r1xo_listen_reset_loopback();
  return enqueue_cmd("killserver");
}

int __cdecl r1xo_listen_status(r1xo_listen_status_t *out) {
  if (!out || out->struct_size < sizeof(r1xo_listen_status_t))
    return 0;
  if (!g_lock_ready) {
    memset(out, 0, sizeof(*out));
    out->struct_size = sizeof(*out);
    out->state = R1XO_LISTEN_STATE_UNINIT;
    return 1;
  }
  EnterCriticalSection(&g_state_lock);
  *out = g_status;
  out->struct_size = sizeof(*out);
  LeaveCriticalSection(&g_state_lock);
  return 1;
}

void __cdecl r1xo_listen_shutdown(void) {
  if (!InterlockedCompareExchange(&g_inited, 1, 1))
    return;
  InterlockedExchange(&g_shutdown_requested, 1);
  listen_signal_work();
  if (g_server_thread) {
    WaitForSingleObject(g_server_thread, 10000);
    CloseHandle(g_server_thread);
    g_server_thread = NULL;
  }
  if (g_work_event) {
    CloseHandle(g_work_event);
    g_work_event = NULL;
  }
  if (g_ready_event) {
    CloseHandle(g_ready_event);
    g_ready_event = NULL;
  }
  InterlockedExchange(&g_inited, 0);
}

int __cdecl r1xo_listen_client_to_server(const void *data, int len) {
  int ok;
  if (!g_inited)
    return 0;
  ok = ring_push(&g_c2s_ring, data, len);
  if (ok)
    listen_signal_work();
  return ok;
}

int __cdecl r1xo_listen_server_to_client(void *buf, int buf_cap) {
  if (!g_inited)
    return 0;
  return ring_pop(&g_s2c_ring, buf, buf_cap);
}

void __cdecl r1xo_listen_reset_loopback(void) {
  ring_reset(&g_c2s_ring);
  ring_reset(&g_s2c_ring);
}

#else /* !R1XO_PROFILE_LISTEN || !_WIN32 */

int __cdecl r1xo_listen_api_version(void) { return R1XO_LISTEN_API_VERSION; }

#endif
