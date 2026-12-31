/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* Public C ABI and internal server hooks for r1xo-listen.dll (PROFILE=listen). */
#ifndef R1XO_LISTEN_H
#define R1XO_LISTEN_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define R1XO_LISTEN_API_VERSION 1
#define R1XO_LISTEN_LOOPBACK_PORT 65535u

typedef enum {
  R1XO_LISTEN_STATE_UNINIT = 0,
  R1XO_LISTEN_STATE_STARTING = 1,
  R1XO_LISTEN_STATE_IDLE = 2,
  R1XO_LISTEN_STATE_RUNNING = 3,
  R1XO_LISTEN_STATE_ERROR = 4,
  R1XO_LISTEN_STATE_STOPPING = 5
} r1xo_listen_state_t;

typedef void(__cdecl *r1xo_listen_log_cb_t)(const char *line, void *user);

typedef struct {
  uint32_t struct_size; /* sizeof(r1xo_listen_init_cfg_t) */
  const char *base_path;
  const char *iips_path;
  const char *cache_path;
  uint16_t net_port;
  uint16_t reserved;
  r1xo_listen_log_cb_t log_cb;
  void *log_user;
} r1xo_listen_init_cfg_t;

typedef struct {
  uint32_t struct_size; /* sizeof(r1xo_listen_spawn_cfg_t) */
  const char *mapname;
  const char *gametype;
  int cheats;
  int maxclients;
  const char *pre_commands; /* optional semicolon/newline-separated cvars */
} r1xo_listen_spawn_cfg_t;

typedef struct {
  uint32_t struct_size; /* sizeof(r1xo_listen_status_t) */
  int32_t state;
  uint16_t net_port;
  uint16_t reserved;
  int32_t client_count;
  int32_t max_clients;
  char mapname[64];
  char gametype[32];
  char last_error[256];
} r1xo_listen_status_t;

/* ---- Exported C ABI (also mirrored in r1xo-client src/common/r1xo_listen_api.h) ---- */
int __cdecl r1xo_listen_api_version(void);
int __cdecl r1xo_listen_init(const r1xo_listen_init_cfg_t *cfg);
int __cdecl r1xo_listen_wait_ready(uint32_t timeout_ms);
int __cdecl r1xo_listen_spawn(const r1xo_listen_spawn_cfg_t *cfg);
int __cdecl r1xo_listen_exec(const char *cmd);
int __cdecl r1xo_listen_killserver(void);
int __cdecl r1xo_listen_status(r1xo_listen_status_t *out);
void __cdecl r1xo_listen_shutdown(void);
int __cdecl r1xo_listen_client_to_server(const void *data, int len);
int __cdecl r1xo_listen_server_to_client(void *buf, int buf_cap);
void __cdecl r1xo_listen_reset_loopback(void);

#ifdef R1XO_PROFILE_LISTEN
/* ---- Internal server hooks (not exported) ---- */
int R1XO_ListenIsActive(void);
int R1XO_ListenIsShuttingDown(void);
int R1XO_ListenHasPendingWork(void);
void R1XO_ListenWaitForWork(int sock_fd, int usec);
void R1XO_ListenProcessCommands(void);
int R1XO_ListenRecvFromClient(void *buf, int buf_cap);
int R1XO_ListenSendToClient(const void *data, int len);
void R1XO_ListenLogLine(const char *msg);
void R1XO_ListenNoteError(const char *msg);
__attribute__((noreturn)) void R1XO_ListenLongjmpExit(int exit_code);
__attribute__((noreturn)) void R1XO_ListenHandleFatal(const char *msg);
#endif

#ifdef __cplusplus
}
#endif

#endif /* R1XO_LISTEN_H */
