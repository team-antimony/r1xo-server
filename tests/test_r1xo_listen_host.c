/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* Standalone 32-bit Win32 host harness for r1xo-listen.dll.
 * Verifies: dynamic load, init/wait_ready, spawn, UDP + SPSC loopback
 * getstatus, forced Com_Error(ERR_FATAL) recovery (host survives), respawn,
 * mode switch, VA budget measurement, and clean shutdown. */

#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <windows.h>
#include <psapi.h>

#include "r1xo_listen.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef int(__cdecl *fn_api_version_t)(void);
typedef int(__cdecl *fn_init_t)(const r1xo_listen_init_cfg_t *);
typedef int(__cdecl *fn_wait_ready_t)(uint32_t);
typedef int(__cdecl *fn_spawn_t)(const r1xo_listen_spawn_cfg_t *);
typedef int(__cdecl *fn_exec_t)(const char *);
typedef int(__cdecl *fn_killserver_t)(void);
typedef int(__cdecl *fn_status_t)(r1xo_listen_status_t *);
typedef void(__cdecl *fn_shutdown_t)(void);
typedef int(__cdecl *fn_c2s_t)(const void *, int);
typedef int(__cdecl *fn_s2c_t)(void *, int);
typedef void(__cdecl *fn_reset_lb_t)(void);

static int g_verbose;
static int g_minimap_errors;
static int g_stage_init_end;
static int g_stage_spawn_begin;
static int g_stage_spawn_end;
static int g_stage_spawn_rejected;

static void __cdecl on_log(const char *line, void *user) {
  (void)user;
  if (strstr(line, "Not enough or too many minimap_corner"))
    g_minimap_errors++;
  if (strstr(line, "R1XO_LISTEN_STAGE ")) {
    if (strstr(line, "\"phase\":\"init\"") && strstr(line, "\"edge\":\"end\""))
      g_stage_init_end++;
    if (strstr(line, "\"phase\":\"spawn\"") && strstr(line, "\"edge\":\"begin\""))
      g_stage_spawn_begin++;
    if (strstr(line, "\"phase\":\"spawn\"") && strstr(line, "\"edge\":\"end\""))
      g_stage_spawn_end++;
    if (strstr(line, "\"phase\":\"spawn\"") && strstr(line, "\"edge\":\"rejected\""))
      g_stage_spawn_rejected++;
  }
  if (g_verbose || strstr(line, "boot timing") || strstr(line, "ERROR") ||
      strstr(line, "Error:") || strstr(line, "CoDOL map ") ||
      strstr(line, "Listen server") || strstr(line, "R1XO_LISTEN_STAGE ") ||
      strstr(line, "Not enough or too many minimap_corner")) {
    printf("  [DLL] %s", line);
    if (!line[0] || line[strlen(line) - 1] != '\n')
      putchar('\n');
    fflush(stdout);
  }
}

static int udp_getstatus(uint16_t port, char *out, int out_sz) {
  SOCKET s;
  struct sockaddr_in dst;
  DWORD tv = 500;
  int n;
  const char pkt[] = "\xff\xff\xff\xffgetstatus\n";

  s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
  if (s == INVALID_SOCKET)
    return 0;
  setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, (const char *)&tv, sizeof(tv));
  memset(&dst, 0, sizeof(dst));
  dst.sin_family = AF_INET;
  dst.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  dst.sin_port = htons(port);
  sendto(s, pkt, (int)(sizeof(pkt) - 1), 0, (struct sockaddr *)&dst,
         sizeof(dst));
  n = recvfrom(s, out, out_sz - 1, 0, NULL, NULL);
  closesocket(s);
  if (n <= 0)
    return 0;
  out[n] = '\0';
  return n;
}

static int spsc_getstatus(fn_c2s_t c2s, fn_s2c_t s2c, char *out, int out_sz) {
  const char pkt[] = "\xff\xff\xff\xffgetstatus\n";
  DWORD t0 = GetTickCount();
  if (!c2s(pkt, (int)(sizeof(pkt) - 1)))
    return 0;
  while (GetTickCount() - t0 < 2000) {
    int n = s2c(out, out_sz - 1);
    if (n > 0) {
      out[n] = '\0';
      if (strstr(out, "statusResponse"))
        return n;
    }
    Sleep(5);
  }
  return 0;
}

static int wait_map_running(fn_status_t fn_status, const char *expected_map,
                            DWORD timeout_ms) {
  DWORD t0 = GetTickCount();
  while (GetTickCount() - t0 < timeout_ms) {
    r1xo_listen_status_t st;
    memset(&st, 0, sizeof(st));
    st.struct_size = sizeof(st);
    if (fn_status(&st)) {
      if (st.state == R1XO_LISTEN_STATE_RUNNING &&
          _stricmp(st.mapname, expected_map) == 0) {
        return 1;
      }
      if (st.state == R1XO_LISTEN_STATE_ERROR) {
        return 0;
      }
    }
    Sleep(50);
  }
  return 0;
}

static void print_va_budget(const char *tag) {
  MEMORYSTATUSEX ms;
  PROCESS_MEMORY_COUNTERS_EX pmc;
  memset(&ms, 0, sizeof(ms));
  ms.dwLength = sizeof(ms);
  GlobalMemoryStatusEx(&ms);
  memset(&pmc, 0, sizeof(pmc));
  pmc.cb = sizeof(pmc);
  GetProcessMemoryInfo(GetCurrentProcess(), (PROCESS_MEMORY_COUNTERS *)&pmc,
                       sizeof(pmc));
  printf("  [VA %s] used_VA=%.1f MB / total_VA=%.1f MB | working_set=%.1f MB | "
         "private=%.1f MB\n",
         tag, (double)(ms.ullTotalVirtual - ms.ullAvailVirtual) / (1024.0 * 1024.0),
         (double)ms.ullTotalVirtual / (1024.0 * 1024.0),
         (double)pmc.WorkingSetSize / (1024.0 * 1024.0),
         (double)pmc.PrivateUsage / (1024.0 * 1024.0));
  fflush(stdout);
}

int main(int argc, char **argv) {
  const char *dll_path = argc > 1 ? argv[1] : "bin\\r1xo-listen.dll";
  const char *base_path = argc > 2 ? argv[2] : ".";
  const char *iips_path = argc > 3 ? argv[3] : "D:\\CODOL_v3.19.26.22";
  const char *cache_path = argc > 4 ? argv[4] : "";
  uint16_t port = argc > 5 ? (uint16_t)atoi(argv[5]) : 28969u;
  WSADATA wsa;
  HMODULE mod;
  fn_api_version_t fn_api_version;
  fn_init_t fn_init;
  fn_wait_ready_t fn_wait_ready;
  fn_spawn_t fn_spawn;
  fn_exec_t fn_exec;
  fn_killserver_t fn_killserver;
  fn_status_t fn_status;
  fn_shutdown_t fn_shutdown;
  fn_c2s_t fn_c2s;
  fn_s2c_t fn_s2c;
  fn_reset_lb_t fn_reset_lb;
  r1xo_listen_init_cfg_t icfg;
  r1xo_listen_spawn_cfg_t scfg;
  r1xo_listen_status_t st;
  char abs_dll[MAX_PATH], abs_base[MAX_PATH], abs_iips[MAX_PATH], abs_cache[MAX_PATH];
  char orig_cwd[MAX_PATH];
  char resp[8192];
  DWORD t0;

  if (getenv("R1XO_LISTEN_VERBOSE"))
    g_verbose = 1;

  GetCurrentDirectoryA(sizeof(orig_cwd), orig_cwd);
  GetFullPathNameA(dll_path, sizeof(abs_dll), abs_dll, NULL);
  GetFullPathNameA(base_path, sizeof(abs_base), abs_base, NULL);
  GetFullPathNameA(iips_path, sizeof(abs_iips), abs_iips, NULL);
  abs_cache[0] = '\0';
  if (cache_path && cache_path[0])
    GetFullPathNameA(cache_path, sizeof(abs_cache), abs_cache, NULL);

  /* Simulate the retail 3.19 client process CWD (which contains the 5.6 KB
   * localization.txt) so any CWD-relative open or buffer overflow is caught. */
  SetCurrentDirectoryA(abs_iips);

  WSAStartup(MAKEWORD(2, 2), &wsa);
  print_va_budget("before LoadLibrary");

  mod = LoadLibraryA(abs_dll);
  if (!mod) {
    fprintf(stderr, "FAIL: LoadLibraryA(%s) error %lu\n", abs_dll,
            (unsigned long)GetLastError());
    SetCurrentDirectoryA(orig_cwd);
    return 1;
  }
  print_va_budget("after LoadLibrary");

  fn_api_version = (fn_api_version_t)(void *)GetProcAddress(mod, "r1xo_listen_api_version");
  fn_init = (fn_init_t)(void *)GetProcAddress(mod, "r1xo_listen_init");
  fn_wait_ready = (fn_wait_ready_t)(void *)GetProcAddress(mod, "r1xo_listen_wait_ready");
  fn_spawn = (fn_spawn_t)(void *)GetProcAddress(mod, "r1xo_listen_spawn");
  fn_exec = (fn_exec_t)(void *)GetProcAddress(mod, "r1xo_listen_exec");
  fn_killserver = (fn_killserver_t)(void *)GetProcAddress(mod, "r1xo_listen_killserver");
  fn_status = (fn_status_t)(void *)GetProcAddress(mod, "r1xo_listen_status");
  fn_shutdown = (fn_shutdown_t)(void *)GetProcAddress(mod, "r1xo_listen_shutdown");
  fn_c2s = (fn_c2s_t)(void *)GetProcAddress(mod, "r1xo_listen_client_to_server");
  fn_s2c = (fn_s2c_t)(void *)GetProcAddress(mod, "r1xo_listen_server_to_client");
  fn_reset_lb = (fn_reset_lb_t)(void *)GetProcAddress(mod, "r1xo_listen_reset_loopback");

  if (!fn_api_version || !fn_init || !fn_wait_ready || !fn_spawn || !fn_exec ||
      !fn_killserver || !fn_status || !fn_shutdown || !fn_c2s || !fn_s2c ||
      !fn_reset_lb) {
    fprintf(stderr, "FAIL: missing exported symbol in %s\n", dll_path);
    return 1;
  }
  if (fn_api_version() != R1XO_LISTEN_API_VERSION) {
    fprintf(stderr, "FAIL: api_version=%d expected %d\n", fn_api_version(),
            R1XO_LISTEN_API_VERSION);
    return 1;
  }

  memset(&icfg, 0, sizeof(icfg));
  icfg.struct_size = sizeof(icfg);
  icfg.base_path = abs_base;
  icfg.iips_path = abs_iips;
  icfg.cache_path = abs_cache;
  icfg.net_port = port;
  icfg.log_cb = on_log;

  t0 = GetTickCount();
  if (!fn_init(&icfg) || !fn_wait_ready(60000)) {
    fprintf(stderr, "FAIL: r1xo_listen_init / wait_ready failed\n");
    return 1;
  }
  printf("OK: init + wait_ready in %lu ms\n", (unsigned long)(GetTickCount() - t0));
  print_va_budget("after init (idle)");

  /* 1. Spawn mp_killhouse_sh (war) */
  memset(&scfg, 0, sizeof(scfg));
  scfg.struct_size = sizeof(scfg);
  scfg.mapname = "mp_killhouse_sh";
  scfg.gametype = "war";
  scfg.cheats = 0;
  scfg.maxclients = 18;
  t0 = GetTickCount();
  if (!fn_spawn(&scfg) || !wait_map_running(fn_status, "mp_killhouse_sh", 60000)) {
    fprintf(stderr, "FAIL: spawn mp_killhouse_sh timed out\n");
    fn_shutdown();
    return 1;
  }
  printf("OK: spawn mp_killhouse_sh in %lu ms\n", (unsigned long)(GetTickCount() - t0));
  print_va_budget("after mp_killhouse_sh");

  /* 2. Verify UDP getstatus + SPSC loopback getstatus */
  if (!udp_getstatus(port, resp, sizeof(resp)) || !strstr(resp, "mp_killhouse_sh")) {
    fprintf(stderr, "FAIL: UDP getstatus did not report mp_killhouse_sh\n");
    fn_shutdown();
    return 1;
  }
  printf("OK: UDP getstatus verified on :%u\n", (unsigned)port);

  if (!spsc_getstatus(fn_c2s, fn_s2c, resp, sizeof(resp)) ||
      !strstr(resp, "mp_killhouse_sh")) {
    fprintf(stderr, "FAIL: SPSC loopback getstatus did not report mp_killhouse_sh\n");
    fn_shutdown();
    return 1;
  }
  printf("OK: SPSC loopback getstatus verified\n");

  /* 3. Forced Com_Error(ERR_FATAL) recovery — host process MUST survive! */
  if (!fn_exec("r1xo_listen_test_fatal")) {
    fprintf(stderr, "FAIL: exec r1xo_listen_test_fatal failed\n");
    fn_shutdown();
    return 1;
  }
  t0 = GetTickCount();
  for (;;) {
    memset(&st, 0, sizeof(st));
    st.struct_size = sizeof(st);
    fn_status(&st);
    if (st.state == R1XO_LISTEN_STATE_ERROR || st.state == R1XO_LISTEN_STATE_IDLE)
      break;
    if (GetTickCount() - t0 > 10000) {
      fprintf(stderr, "FAIL: server did not recover from fatal error (state=%d)\n",
              st.state);
      fn_shutdown();
      return 1;
    }
    Sleep(25);
  }
  printf("OK: host survived forced Com_Error(ERR_FATAL), state=%d err='%s'\n",
         st.state, st.last_error);

  /* 4. Respawn mp_raid (dm, cheats=1) — matches live Custom Game repro */
  memset(&scfg, 0, sizeof(scfg));
  scfg.struct_size = sizeof(scfg);
  scfg.mapname = "mp_raid";
  scfg.gametype = "dm";
  scfg.cheats = 1;
  scfg.maxclients = 18;
  t0 = GetTickCount();
  if (!fn_spawn(&scfg) || !wait_map_running(fn_status, "mp_raid", 60000)) {
    fprintf(stderr, "FAIL: respawn mp_raid failed after fatal recovery\n");
    fn_shutdown();
    SetCurrentDirectoryA(orig_cwd);
    return 1;
  }
  printf("OK: respawn mp_raid (dm, cheats=1) in %lu ms\n",
         (unsigned long)(GetTickCount() - t0));
  if (!spsc_getstatus(fn_c2s, fn_s2c, resp, sizeof(resp)) || !strstr(resp, "mp_raid")) {
    fprintf(stderr, "FAIL: SPSC getstatus after respawn failed\n");
    fn_shutdown();
    SetCurrentDirectoryA(orig_cwd);
    return 1;
  }

  /* 4b. Spawn mp_highrise (dm) — verifies fs:scripts IWD fallback resolves
   * IWD-only level scripts and minimap setup when loose data/scripts is absent. */
  memset(&scfg, 0, sizeof(scfg));
  scfg.struct_size = sizeof(scfg);
  scfg.mapname = "mp_highrise";
  scfg.gametype = "dm";
  scfg.cheats = 0;
  scfg.maxclients = 18;
  t0 = GetTickCount();
  if (!fn_spawn(&scfg) || !wait_map_running(fn_status, "mp_highrise", 60000)) {
    fprintf(stderr, "FAIL: spawn mp_highrise (dm) failed\n");
    fn_shutdown();
    SetCurrentDirectoryA(orig_cwd);
    return 1;
  }
  printf("OK: spawn mp_highrise (dm) in %lu ms\n",
         (unsigned long)(GetTickCount() - t0));

  /* 4b-burst: Simulate a 2.0 s client 100 Hz usercmd burst (200 x 88-byte C2S
   * packets) during a server hitch without sleeping. The C2S ring must accept
   * all 200 packets without overflowing, NET_Sleep must drain them cleanly,
   * and the S2C ring must buffer >= 63 disconnect OOB replies (> 32 max
   * netchan fragments) before the following SPSC getstatus succeeds. */
  {
    unsigned char burst_pkt[0x58];
    int k, pushed = 0, drained = 0;
    DWORD drain_start, last_rx = 0;
    memset(burst_pkt, 0, sizeof(burst_pkt));
    fn_reset_lb();
    for (k = 0; k < 200; ++k) {
      if (!fn_c2s(burst_pkt, (int)sizeof(burst_pkt)))
        break;
      ++pushed;
    }
    if (pushed != 200) {
      fprintf(stderr,
              "FAIL: C2S burst overflowed at %d/200 packets (88 B each)\n",
              pushed);
      fn_shutdown();
      SetCurrentDirectoryA(orig_cwd);
      return 1;
    }
    drain_start = GetTickCount();
    while (GetTickCount() - drain_start < 500) {
      int got = 0;
      while (fn_s2c(resp, sizeof(resp) - 1) > 0) {
        ++drained;
        got = 1;
        last_rx = GetTickCount();
      }
      if (!got && drained > 0 && GetTickCount() - last_rx >= 50)
        break;
      Sleep(5);
    }
    if (drained < 63) {
      fprintf(stderr,
              "FAIL: S2C ring drained only %d reply packets (expected >= 63)\n",
              drained);
      fn_shutdown();
      SetCurrentDirectoryA(orig_cwd);
      return 1;
    }
    printf("OK: C2S 200-packet burst accepted (%d/200) and S2C drained %d replies\n",
           pushed, drained);
  }

  if (!spsc_getstatus(fn_c2s, fn_s2c, resp, sizeof(resp)) ||
      !strstr(resp, "mp_highrise")) {
    fprintf(stderr, "FAIL: SPSC getstatus on mp_highrise failed\n");
    fn_shutdown();
    SetCurrentDirectoryA(orig_cwd);
    return 1;
  }

  /* 4b-preflight: Requesting a missing map while mp_highrise is running MUST
   * fail pre-flight without tearing down the active match or loopback ring. */
  {
    int prev_rej = g_stage_spawn_rejected;
    memset(&scfg, 0, sizeof(scfg));
    scfg.struct_size = sizeof(scfg);
    scfg.mapname = "mp_r1_nonexistent_preflight_999";
    scfg.gametype = "dm";
    scfg.cheats = 0;
    scfg.maxclients = 18;
    (void)fn_spawn(&scfg);
    t0 = GetTickCount();
    while (GetTickCount() - t0 < 3000) {
      if (g_stage_spawn_rejected > prev_rej)
        break;
      Sleep(20);
    }
    memset(&st, 0, sizeof(st));
    st.struct_size = sizeof(st);
    fn_status(&st);
    if (g_stage_spawn_rejected <= prev_rej ||
        st.state != R1XO_LISTEN_STATE_RUNNING ||
        _stricmp(st.mapname, "mp_highrise") != 0 ||
        !strstr(st.last_error, "preflight")) {
      fprintf(stderr,
              "FAIL: preflight missing map did not preserve running mp_highrise "
              "(rej=%d state=%d map='%s' err='%s')\n",
              g_stage_spawn_rejected - prev_rej, st.state, st.mapname,
              st.last_error);
      fn_shutdown();
      SetCurrentDirectoryA(orig_cwd);
      return 1;
    }
    if (!spsc_getstatus(fn_c2s, fn_s2c, resp, sizeof(resp)) ||
        !strstr(resp, "mp_highrise")) {
      fprintf(stderr, "FAIL: SPSC getstatus broken after preflight rejection\n");
      fn_shutdown();
      SetCurrentDirectoryA(orig_cwd);
      return 1;
    }
    printf("OK: preflight rejected missing map without tearing down mp_highrise ('%s')\n",
           st.last_error);
  }

  /* 4b-telemetry: Verify structured R1XO_LISTEN_STAGE events were emitted. */
  if (g_stage_init_end < 1 || g_stage_spawn_begin < 1 || g_stage_spawn_end < 1) {
    fprintf(stderr,
            "FAIL: missing R1XO_LISTEN_STAGE telemetry (init_end=%d spawn_begin=%d spawn_end=%d)\n",
            g_stage_init_end, g_stage_spawn_begin, g_stage_spawn_end);
    fn_shutdown();
    SetCurrentDirectoryA(orig_cwd);
    return 1;
  }
  printf("OK: R1XO_LISTEN_STAGE telemetry verified (init_end=%d spawn_begin=%d spawn_end=%d rejected=%d)\n",
         g_stage_init_end, g_stage_spawn_begin, g_stage_spawn_end, g_stage_spawn_rejected);
  if (g_minimap_errors != 0) {
    fprintf(stderr, "FAIL: saw %d minimap_corner errors\n", g_minimap_errors);
    fn_shutdown();
    SetCurrentDirectoryA(orig_cwd);
    return 1;
  }

  /* 4c. Forced ERR_DROP fail-fast check: point codol_clientExe at a missing
   * key file so SV_Map_f enters SV_SpawnServer -> CODOL_LoadMapArchives fails
   * -> Com_Error(ERR_DROP). Must transition to R1XO_LISTEN_STATE_ERROR within
   * 5 s with last_error populated and survive the setjmp recovery cleanly. */
  fn_killserver();
  Sleep(200);
  memset(&scfg, 0, sizeof(scfg));
  scfg.struct_size = sizeof(scfg);
  scfg.mapname = "mp_mountain";
  scfg.gametype = "dm";
  scfg.cheats = 0;
  scfg.maxclients = 18;
  scfg.pre_commands = "set codol_clientExe \"C:\\\\r1xo_nonexistent_key.bin\"";
  t0 = GetTickCount();
  if (!fn_spawn(&scfg)) {
    fprintf(stderr, "FAIL: spawn ERR_DROP test refused\n");
    fn_shutdown();
    SetCurrentDirectoryA(orig_cwd);
    return 1;
  }
  for (;;) {
    memset(&st, 0, sizeof(st));
    st.struct_size = sizeof(st);
    fn_status(&st);
    if (st.state == R1XO_LISTEN_STATE_ERROR)
      break;
    if (GetTickCount() - t0 > 5000) {
      fprintf(stderr, "FAIL: ERR_DROP did not transition to ERROR state within 5s (state=%d err='%s')\n",
              st.state, st.last_error);
      fn_shutdown();
      SetCurrentDirectoryA(orig_cwd);
      return 1;
    }
    Sleep(25);
  }
  if (!strstr(st.last_error, "CoDOL map archive loading failed")) {
    fprintf(stderr, "FAIL: unexpected ERR_DROP last_error: '%s'\n", st.last_error);
    fn_shutdown();
    SetCurrentDirectoryA(orig_cwd);
    return 1;
  }
  printf("OK: ERR_DROP fail-fast verified in %lu ms (state=%d err='%s')\n",
         (unsigned long)(GetTickCount() - t0), st.state, st.last_error);

  /* 4d. 6-zone Survival (coop_survival_mp_mountain) under constrained 32-bit VA:
   * reserve dummy VA until ~600 MB free remains (simulating live 3.19 client),
   * then spawn coop_survival_mp_mountain and verify it mounts + responds. */
  {
    void *va_pads[128];
    int va_pad_count = 0;
    MEMORYSTATUSEX ms;
    memset(va_pads, 0, sizeof(va_pads));
    for (; va_pad_count < 128; ) {
      SIZE_T chunk = 64u * 1024u * 1024u;
      void *p;
      memset(&ms, 0, sizeof(ms));
      ms.dwLength = sizeof(ms);
      GlobalMemoryStatusEx(&ms);
      if (ms.ullAvailVirtual <= 640ull * 1024ull * 1024ull)
        break;
      p = VirtualAlloc(NULL, chunk, MEM_RESERVE, PAGE_NOACCESS);
      if (!p) {
        chunk = 16u * 1024u * 1024u;
        p = VirtualAlloc(NULL, chunk, MEM_RESERVE, PAGE_NOACCESS);
      }
      if (!p)
        break;
      va_pads[va_pad_count++] = p;
    }
    print_va_budget("constrained before coop_survival_mp_mountain");
    memset(&scfg, 0, sizeof(scfg));
    scfg.struct_size = sizeof(scfg);
    scfg.mapname = "mp_mountain";
    scfg.gametype = "coop";
    scfg.cheats = 1;
    scfg.maxclients = 4;
    scfg.pre_commands = "reset codol_clientExe\nset codol_sessionMap \"coop_survival_mp_mountain\"\nset fs_game coop";
    t0 = GetTickCount();
    if (!fn_spawn(&scfg) || !wait_map_running(fn_status, "mp_mountain", 60000)) {
      int k;
      memset(&st, 0, sizeof(st));
      st.struct_size = sizeof(st);
      fn_status(&st);
      fprintf(stderr, "FAIL: constrained coop_survival_mp_mountain failed (state=%d err='%s')\n",
              st.state, st.last_error);
      for (k = 0; k < va_pad_count; ++k)
        VirtualFree(va_pads[k], 0, MEM_RELEASE);
      fn_shutdown();
      SetCurrentDirectoryA(orig_cwd);
      return 1;
    }
    printf("OK: constrained coop_survival_mp_mountain in %lu ms\n",
           (unsigned long)(GetTickCount() - t0));
    print_va_budget("constrained after coop_survival_mp_mountain");
    if (!spsc_getstatus(fn_c2s, fn_s2c, resp, sizeof(resp)) || !strstr(resp, "mp_mountain")) {
      int k;
      fprintf(stderr, "FAIL: SPSC getstatus for constrained mp_mountain failed\n");
      for (k = 0; k < va_pad_count; ++k)
        VirtualFree(va_pads[k], 0, MEM_RELEASE);
      fn_shutdown();
      SetCurrentDirectoryA(orig_cwd);
      return 1;
    }

    /* Switch directly to coop_survival_mp_cross_fire while still VA-constrained */
    memset(&scfg, 0, sizeof(scfg));
    scfg.struct_size = sizeof(scfg);
    scfg.mapname = "mp_cross_fire";
    scfg.gametype = "coop";
    scfg.cheats = 1;
    scfg.maxclients = 4;
    scfg.pre_commands = "set codol_sessionMap \"coop_survival_mp_cross_fire\"\nset fs_game coop";
    t0 = GetTickCount();
    if (!fn_spawn(&scfg) || !wait_map_running(fn_status, "mp_cross_fire", 60000)) {
      int k;
      memset(&st, 0, sizeof(st));
      st.struct_size = sizeof(st);
      fn_status(&st);
      fprintf(stderr, "FAIL: constrained coop_survival_mp_cross_fire failed (state=%d err='%s')\n",
              st.state, st.last_error);
      for (k = 0; k < va_pad_count; ++k)
        VirtualFree(va_pads[k], 0, MEM_RELEASE);
      fn_shutdown();
      SetCurrentDirectoryA(orig_cwd);
      return 1;
    }
    printf("OK: constrained coop_survival_mp_cross_fire in %lu ms\n",
           (unsigned long)(GetTickCount() - t0));
    print_va_budget("constrained after coop_survival_mp_cross_fire");
    if (!spsc_getstatus(fn_c2s, fn_s2c, resp, sizeof(resp)) || !strstr(resp, "mp_cross_fire")) {
      int k;
      fprintf(stderr, "FAIL: SPSC getstatus for constrained mp_cross_fire failed\n");
      for (k = 0; k < va_pad_count; ++k)
        VirtualFree(va_pads[k], 0, MEM_RELEASE);
      fn_shutdown();
      SetCurrentDirectoryA(orig_cwd);
      return 1;
    }

    fn_killserver();
    Sleep(300);
    {
      int k;
      for (k = 0; k < va_pad_count; ++k)
        VirtualFree(va_pads[k], 0, MEM_RELEASE);
    }
    print_va_budget("after constrained coop killserver + pad release");
  }

  if (g_minimap_errors != 0) {
    fprintf(stderr, "FAIL: saw %d minimap_corner errors\n", g_minimap_errors);
    fn_shutdown();
    SetCurrentDirectoryA(orig_cwd);
    return 1;
  }

  /* 5. Mode switch to zm_asylum_sh (zm) */
  memset(&scfg, 0, sizeof(scfg));
  scfg.struct_size = sizeof(scfg);
  scfg.mapname = "zm_asylum_sh";
  scfg.gametype = "zm";
  scfg.cheats = 0;
  scfg.maxclients = 4;
  t0 = GetTickCount();
  if (!fn_spawn(&scfg) || !wait_map_running(fn_status, "zm_asylum_sh", 60000)) {
    fprintf(stderr, "FAIL: switch zm_asylum_sh failed\n");
    fn_shutdown();
    return 1;
  }
  printf("OK: switch zm_asylum_sh in %lu ms\n", (unsigned long)(GetTickCount() - t0));
  print_va_budget("after zm_asylum_sh");

  /* 6. Clean shutdown */
  fn_killserver();
  Sleep(200);
  fn_shutdown();
  FreeLibrary(mod);
  WSACleanup();
  SetCurrentDirectoryA(orig_cwd);
  printf("test_r1xo_listen_host: ALL PASS\n");
  return 0;
}
