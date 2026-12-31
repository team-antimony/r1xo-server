/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* Native server-root and 3.19 game_dir auto-resolution so codoMP_319 can boot
 * directly (e.g. `codoMP_319.exe +map mp_nuked`) without a wrapper script
 * supplying dozens of +set path flags. */

#include "codol_paths.h"
#include "../q_shared.h"
#include "../cvar.h"

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <direct.h>
#include <windows.h>
#else
#include <limits.h>
#include <sys/stat.h>
#include <unistd.h>
#endif

static char g_server_root[MAX_OSPATH];
static int g_server_root_init;

static char g_game_dir[MAX_OSPATH];
static int g_game_dir_init;

static int path_is_dir(const char *path) {
  if (!path || !path[0])
    return 0;
#ifdef _WIN32
  {
    DWORD attr = GetFileAttributesA(path);
    return (attr != INVALID_FILE_ATTRIBUTES) &&
           ((attr & FILE_ATTRIBUTE_DIRECTORY) != 0);
  }
#else
  {
    struct stat st;
    return stat(path, &st) == 0 && S_ISDIR(st.st_mode);
  }
#endif
}

static int path_is_file(const char *path) {
  if (!path || !path[0])
    return 0;
#ifdef _WIN32
  {
    DWORD attr = GetFileAttributesA(path);
    return (attr != INVALID_FILE_ATTRIBUTES) &&
           ((attr & FILE_ATTRIBUTE_DIRECTORY) == 0);
  }
#else
  {
    struct stat st;
    return stat(path, &st) == 0 && S_ISREG(st.st_mode);
  }
#endif
}

static int path_is_absolute(const char *p) {
  if (!p || !p[0])
    return 0;
#ifdef _WIN32
  if (isalpha((unsigned char)p[0]) && p[1] == ':' &&
      (p[2] == '\\' || p[2] == '/'))
    return 1;
  if ((p[0] == '\\' && p[1] == '\\') || (p[0] == '/' && p[1] == '/'))
    return 1;
  return 0;
#else
  return p[0] == '/';
#endif
}

static void strip_trailing_sep(char *p) {
  size_t len = strlen(p);
  while (len > 1 && (p[len - 1] == '/' || p[len - 1] == '\\')) {
#ifdef _WIN32
    if (len == 3 && p[1] == ':')
      break;
#endif
    p[--len] = '\0';
  }
}

static void parent_dir(const char *path, char *out, size_t cap) {
  const char *sep = NULL;
  const char *s;
  size_t len;
  if (!out || cap == 0)
    return;
  out[0] = '\0';
  if (!path || !path[0])
    return;
  for (s = path; *s; ++s) {
    if (*s == '/' || *s == '\\')
      sep = s;
  }
  if (!sep) {
    Q_strncpyz(out, ".", (int)cap);
    return;
  }
  len = (size_t)(sep - path);
#ifdef _WIN32
  if (len == 2 && path[1] == ':')
    len = 3;
#else
  if (len == 0)
    len = 1;
#endif
  if (len >= cap)
    len = cap - 1;
  memcpy(out, path, len);
  out[len] = '\0';
  strip_trailing_sep(out);
}

static const char *base_name(const char *path) {
  const char *sep = NULL;
  const char *s;
  if (!path)
    return "";
  for (s = path; *s; ++s) {
    if (*s == '/' || *s == '\\')
      sep = s;
  }
  return sep ? sep + 1 : path;
}

static void join_path(char *out, size_t cap, const char *a, const char *b) {
  int n;
  if (!out || cap == 0)
    return;
  out[0] = '\0';
  if (!a || !a[0]) {
    if (b)
      Q_strncpyz(out, b, (int)cap);
    return;
  }
  if (!b || !b[0]) {
    Q_strncpyz(out, a, (int)cap);
    return;
  }
#ifdef _WIN32
  n = snprintf(out, cap, "%s\\%s", a, b);
#else
  n = snprintf(out, cap, "%s/%s", a, b);
#endif
  if (n < 0 || (size_t)n >= cap)
    out[0] = '\0';
}

static void resolve_against(const char *raw, const char *base_dir, char *out,
                            size_t cap) {
  char joined[MAX_OSPATH];
  if (!out || cap == 0)
    return;
  out[0] = '\0';
  if (!raw || !raw[0])
    return;
  if (path_is_absolute(raw)) {
    Q_strncpyz(joined, raw, sizeof(joined));
  } else if (base_dir && base_dir[0]) {
    join_path(joined, sizeof(joined), base_dir, raw);
  } else {
    Q_strncpyz(joined, raw, sizeof(joined));
  }
#ifdef _WIN32
  if (_fullpath(out, joined, cap) == NULL)
    Q_strncpyz(out, joined, (int)cap);
#else
  if (realpath(joined, out) == NULL)
    Q_strncpyz(out, joined, (int)cap);
#endif
  strip_trailing_sep(out);
}

static void mkdir_recursive(const char *dir) {
  char tmp[MAX_OSPATH];
  char *p;
  if (!dir || !dir[0])
    return;
  Q_strncpyz(tmp, dir, sizeof(tmp));
  strip_trailing_sep(tmp);
  for (p = tmp + 1; *p; ++p) {
    if (*p == '/' || *p == '\\') {
      char saved = *p;
#ifdef _WIN32
      if (p == tmp + 2 && tmp[1] == ':')
        continue;
#endif
      *p = '\0';
      if (!path_is_dir(tmp)) {
#ifdef _WIN32
        (void)_mkdir(tmp);
#else
        (void)mkdir(tmp, 0755);
#endif
      }
      *p = saved;
    }
  }
  if (!path_is_dir(tmp)) {
#ifdef _WIN32
    (void)_mkdir(tmp);
#else
    (void)mkdir(tmp, 0755);
#endif
  }
}

static int is_319_root(const char *dir) {
  char probe[MAX_OSPATH];
  if (!dir || !dir[0] || !path_is_dir(dir))
    return 0;
  join_path(probe, sizeof(probe), dir, "codoMP_client_shipRetail.exe");
  if (path_is_file(probe))
    return 1;
  join_path(probe, sizeof(probe), dir, "IIPS/IFS2.dll");
  if (path_is_file(probe))
    return 1;
  join_path(probe, sizeof(probe), dir, "IIPS/IIPSDownload");
  if (path_is_dir(probe))
    return 1;
  join_path(probe, sizeof(probe), dir, "client_shipRetail/chinese");
  return path_is_dir(probe);
}

static int read_small_file(const char *path, char *buf, size_t cap) {
  FILE *fp;
  size_t n;
  if (!path || !buf || cap < 2)
    return 0;
  fp = fopen(path, "rb");
  if (!fp)
    return 0;
  n = fread(buf, 1, cap - 1, fp);
  fclose(fp);
  buf[n] = '\0';
  return n > 0;
}

/* Minimal JSON string extractor for {"GameDir":"..."} in data/local.json. */
static int parse_local_json_gamedir(const char *json_path, char *out,
                                    size_t cap) {
  char text[4096];
  const char *p;
  size_t w = 0;
  if (!read_small_file(json_path, text, sizeof(text)))
    return 0;
  p = strstr(text, "\"GameDir\"");
  if (!p)
    p = strstr(text, "\"game_dir\"");
  if (!p)
    return 0;
  p = strchr(p + 9, ':');
  if (!p)
    return 0;
  ++p;
  while (*p && isspace((unsigned char)*p))
    ++p;
  if (*p != '"')
    return 0;
  ++p;
  while (*p && *p != '"' && w + 1 < cap) {
    if (*p == '\\' && p[1]) {
      ++p;
      if (*p == 'n')
        out[w++] = '\n';
      else if (*p == 't')
        out[w++] = '\t';
      else
        out[w++] = *p;
      ++p;
    } else {
      out[w++] = *p++;
    }
  }
  out[w] = '\0';
  return w > 0;
}

/* Minimal INI reader for game_dir= / game_dir_319= in r1xo.ini / r1-mod.ini. */
static int parse_ini_gamedir(const char *ini_path, char *out, size_t cap) {
  char text[8192];
  char *line;
  char *next;
  if (!read_small_file(ini_path, text, sizeof(text)))
    return 0;
  line = text;
  while (line && *line) {
    char *eq;
    char *k;
    char *v;
    char *end;
    next = strchr(line, '\n');
    if (next)
      *next++ = '\0';
    k = line;
    while (*k && isspace((unsigned char)*k))
      ++k;
    if (*k == '#' || *k == ';' || *k == '[' || *k == '\0') {
      line = next;
      continue;
    }
    eq = strchr(k, '=');
    if (!eq) {
      line = next;
      continue;
    }
    *eq = '\0';
    end = eq;
    while (end > k && isspace((unsigned char)end[-1]))
      *--end = '\0';
    if (!Q_stricmp(k, "game_dir") || !Q_stricmp(k, "game_dir_319")) {
      v = eq + 1;
      while (*v && isspace((unsigned char)*v))
        ++v;
      end = v + strlen(v);
      while (end > v && isspace((unsigned char)end[-1]))
        *--end = '\0';
      if (end - v >= 2 &&
          ((v[0] == '"' && end[-1] == '"') ||
           (v[0] == '\'' && end[-1] == '\''))) {
        ++v;
        *--end = '\0';
      }
      if (*v) {
        Q_strncpyz(out, v, (int)cap);
        return 1;
      }
    }
    line = next;
  }
  return 0;
}

const char *CODOL_ServerRoot(void) {
  if (g_server_root_init)
    return g_server_root;
  g_server_root_init = 1;
  Q_strncpyz(g_server_root, ".", sizeof(g_server_root));

  {
    char exe_path[MAX_OSPATH];
    char exe_dir[MAX_OSPATH];
    exe_path[0] = '\0';
#ifdef _WIN32
#ifdef R1XO_PROFILE_LISTEN
    {
      HMODULE self_mod = NULL;
      if (GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                                 GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                             (LPCSTR)&CODOL_ServerRoot, &self_mod) &&
          self_mod) {
        (void)GetModuleFileNameA(self_mod, exe_path, (DWORD)sizeof(exe_path));
      } else {
        (void)GetModuleFileNameA(NULL, exe_path, (DWORD)sizeof(exe_path));
      }
    }
    if (exe_path[0])
#else
    if (GetModuleFileNameA(NULL, exe_path, (DWORD)sizeof(exe_path)) > 0)
#endif
#else
    ssize_t n = readlink("/proc/self/exe", exe_path, sizeof(exe_path) - 1);
    if (n > 0) {
      exe_path[n] = '\0';
    }
    if (exe_path[0])
#endif
    {
      parent_dir(exe_path, exe_dir, sizeof(exe_dir));
      if (exe_dir[0]) {
        Q_strncpyz(g_server_root, exe_dir, sizeof(g_server_root));
        if (!Q_stricmp(base_name(exe_dir), "bin")) {
          char up[MAX_OSPATH];
          char probe_data[MAX_OSPATH];
          char probe_scripts[MAX_OSPATH];
          parent_dir(exe_dir, up, sizeof(up));
          join_path(probe_data, sizeof(probe_data), up, "data");
          join_path(probe_scripts, sizeof(probe_scripts), up, "scripts");
          if (path_is_dir(probe_data) || path_is_dir(probe_scripts))
            Q_strncpyz(g_server_root, up, sizeof(g_server_root));
        }
      }
    }
  }
  strip_trailing_sep(g_server_root);
  return g_server_root;
}

const char *CODOL_ResolveGameDir(void) {
  const cvar_t *explicit_iips = Cvar_FindVar("codol_319IipsPath");
  if (explicit_iips && explicit_iips->string && explicit_iips->string[0])
    return explicit_iips->string;

  if (g_game_dir_init)
    return g_game_dir;
  g_game_dir_init = 1;
  g_game_dir[0] = '\0';

  /* 1. R1_GAME_DIR environment variable */
  {
    const char *env = getenv("R1_GAME_DIR");
    if (env && env[0]) {
      char resolved[MAX_OSPATH];
      resolve_against(env, NULL, resolved, sizeof(resolved));
      if (is_319_root(resolved)) {
        Q_strncpyz(g_game_dir, resolved, sizeof(g_game_dir));
        return g_game_dir;
      }
    }
  }

  /* 2. <server_root>/data/local.json */
  {
    const char *root = CODOL_ServerRoot();
    char json_path[MAX_OSPATH];
    char raw[MAX_OSPATH];
    join_path(json_path, sizeof(json_path), root, "data/local.json");
    if (parse_local_json_gamedir(json_path, raw, sizeof(raw))) {
      char resolved[MAX_OSPATH];
      resolve_against(raw, root, resolved, sizeof(resolved));
      if (is_319_root(resolved)) {
        Q_strncpyz(g_game_dir, resolved, sizeof(g_game_dir));
        return g_game_dir;
      }
    }
  }

  /* 3. Launcher r1xo.ini / r1-mod.ini beside or above server root */
  {
    const char *root = CODOL_ServerRoot();
    char above[MAX_OSPATH];
    char above_client[MAX_OSPATH];
    const char *dirs[3];
    static const char *const names[] = {"r1xo.ini", "r1-mod.ini"};
    size_t i, j;

    parent_dir(root, above, sizeof(above));
    join_path(above_client, sizeof(above_client), above, "client");
    dirs[0] = above;
    dirs[1] = above_client;
    dirs[2] = root;

    for (i = 0; i < 3; ++i) {
      for (j = 0; j < 2; ++j) {
        char ini_path[MAX_OSPATH];
        char raw[MAX_OSPATH];
        join_path(ini_path, sizeof(ini_path), dirs[i], names[j]);
        if (parse_ini_gamedir(ini_path, raw, sizeof(raw))) {
          char resolved[MAX_OSPATH];
          resolve_against(raw, dirs[i], resolved, sizeof(resolved));
          if (is_319_root(resolved)) {
            Q_strncpyz(g_game_dir, resolved, sizeof(g_game_dir));
            return g_game_dir;
          }
        }
      }
    }
  }

  return g_game_dir;
}

const char *CODOL_DefaultBasePath(char *buf, size_t cap) {
  const char *root = CODOL_ServerRoot();
  join_path(buf, cap, root, "data/base");
  if (path_is_dir(buf))
    return buf;
  return NULL;
}

const char *CODOL_DefaultHomePath(char *buf, size_t cap) {
  const char *root = CODOL_ServerRoot();
  char data_dir[MAX_OSPATH];
  join_path(data_dir, sizeof(data_dir), root, "data");
  if (!path_is_dir(data_dir))
    return NULL;
  join_path(buf, cap, root, "data/home/mp");
  mkdir_recursive(buf);
  return buf;
}

const char *CODOL_DefaultIipsPath(void) { return CODOL_ResolveGameDir(); }

const char *CODOL_DefaultZonePath(char *buf, size_t cap) {
  const char *game = CODOL_ResolveGameDir();
  if (!buf || cap == 0)
    return "";
  buf[0] = '\0';
  if (game && game[0])
    join_path(buf, cap, game, "client_shipRetail/chinese");
  return buf;
}

const char *CODOL_DefaultUsermapsPath(char *buf, size_t cap) {
  const char *env = getenv("R1_USERMAPS");
  const char *game;
  if (!buf || cap == 0)
    return "";
  buf[0] = '\0';
  if (env && env[0]) {
    resolve_against(env, CODOL_ServerRoot(), buf, cap);
    return buf;
  }
  game = CODOL_ResolveGameDir();
  if (game && game[0])
    join_path(buf, cap, game, "usermaps");
  return buf;
}

const char *CODOL_DefaultClientExe(char *buf, size_t cap) {
  const char *game = CODOL_ResolveGameDir();
  if (!buf || cap == 0)
    return "";
  buf[0] = '\0';
  if (game && game[0]) {
    join_path(buf, cap, game, "codoMP_client_shipRetail.exe");
    if (!path_is_file(buf)) {
      join_path(buf, cap, game, "..\\codoMP_client_shipRetail.exe");
      if (!path_is_file(buf))
        buf[0] = '\0';
    }
  }
  return buf;
}

const char *CODOL_DefaultCachePath(char *buf, size_t cap) {
  const char *root = CODOL_ServerRoot();
  char data_dir[MAX_OSPATH];
  if (!buf || cap == 0)
    return "";
  buf[0] = '\0';
  join_path(data_dir, sizeof(data_dir), root, "data");
  if (path_is_dir(data_dir))
    join_path(buf, cap, root, "data/cache/zones");
  return buf;
}

const char *CODOL_DefaultModelCachePath(char *buf, size_t cap) {
  const char *root = CODOL_ServerRoot();
  char data_dir[MAX_OSPATH];
  if (!buf || cap == 0)
    return "";
  buf[0] = '\0';
  join_path(data_dir, sizeof(data_dir), root, "data");
  if (path_is_dir(data_dir))
    join_path(buf, cap, root, "data/cache/models");
  return buf;
}

const char *CODOL_DefaultProfilePath(char *buf, size_t cap) {
  const char *root = CODOL_ServerRoot();
  char above[MAX_OSPATH];
  char probe[MAX_OSPATH];
  char data_dir[MAX_OSPATH];
  if (!buf || cap == 0)
    return "";
  buf[0] = '\0';
  parent_dir(root, above, sizeof(above));
  join_path(probe, sizeof(probe), above, "client/backend");
  if (path_is_dir(probe)) {
    join_path(buf, cap, above, "client/backend/state/profiles");
    mkdir_recursive(buf);
    return buf;
  }
  join_path(probe, sizeof(probe), above, "backend");
  if (path_is_dir(probe)) {
    join_path(buf, cap, above, "backend/state/profiles");
    mkdir_recursive(buf);
    return buf;
  }
  join_path(data_dir, sizeof(data_dir), root, "data");
  if (path_is_dir(data_dir)) {
    join_path(buf, cap, root, "data/state/profiles");
    mkdir_recursive(buf);
  }
  return buf;
}

const char *CODOL_DefaultSecurityKeyPath(char *buf, size_t cap) {
  const char *root = CODOL_ServerRoot();
  char above[MAX_OSPATH];
  char probe[MAX_OSPATH];
  if (!buf || cap == 0)
    return "";
  buf[0] = '\0';
  parent_dir(root, above, sizeof(above));

  join_path(probe, sizeof(probe), above, "client/backend/state/securitykey.bin");
  if (path_is_file(probe)) {
    Q_strncpyz(buf, probe, (int)cap);
    return buf;
  }
  join_path(probe, sizeof(probe), above, "backend/state/securitykey.bin");
  if (path_is_file(probe)) {
    Q_strncpyz(buf, probe, (int)cap);
    return buf;
  }
  join_path(probe, sizeof(probe), root, "data/state/securitykey.bin");
  if (path_is_file(probe)) {
    Q_strncpyz(buf, probe, (int)cap);
    return buf;
  }
  return buf;
}

const char *CODOL_DefaultScriptSubdir(const char *rel, const char *fallback,
                                      char *buf, size_t cap) {
  const char *root = CODOL_ServerRoot();
  if (!buf || cap == 0)
    return fallback ? fallback : "";
  buf[0] = '\0';
  if (rel && rel[0]) {
    join_path(buf, cap, root, rel);
    if (path_is_dir(buf))
      return buf;
  }
  Q_strncpyz(buf, fallback ? fallback : "", (int)cap);
  return buf;
}
