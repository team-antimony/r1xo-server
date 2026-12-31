/*
 * On-demand 3.19.26.22 IIPS (.ifs) fastfile cache loader.
 *
 * Reads plain IWff0100 fastfiles from
 * <codol_319IipsPath>\IIPS\IIPSDownload\ff_*.ifs through the installation's own
 * 32-bit IIPS\IFS2.dll (unexported entry points at fixed RVAs, verified by
 * signature bytes) and caches extracted .ff files under <codol_319CachePath> so
 * subsequent boots and map loads skip IFS2 completely.
 */
#include "v461_ifs_cache.h"

#include "mbedtls/aes.h"
#include "zlib/zlib.h"

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef _WIN32
#include <strings.h>
#define _stricmp strcasecmp
#define _strnicmp strncasecmp
#endif
#include <sys/stat.h>

#ifdef CODOL_SERVER
#include "../codol_client_crypto.h"
#include "../codol_iwd_crypto.h"
#include "codol_paths.h"
#include "cvar.h"
#include "qcommon_io.h"
#include "qcommon_parsecmdline.h"
#include "v461_bin_cache.h"
#endif

static uint32_t g_crc32_table[256];
static int g_crc32_init;

static void init_crc32_table(void) {
  uint32_t i;
  if (g_crc32_init)
    return;
  for (i = 0; i < 256; ++i) {
    uint32_t c = i;
    int b;
    for (b = 0; b < 8; ++b)
      c = (c & 1u) ? ((c >> 1) ^ 0xEDB88320u) : (c >> 1);
    g_crc32_table[i] = c;
  }
  g_crc32_init = 1;
}

uint32_t V461_IfsNameCrc32(const char *base_name) {
  size_t i, n;
  uint32_t v;

  if (!base_name)
    return 0;
  init_crc32_table();
  n = strlen(base_name);
  v = ~(uint32_t)n;
  for (i = 0; i < n; ++i)
    v = g_crc32_table[(v ^ (uint8_t)base_name[i]) & 0xFFu] ^ (v >> 8);
  return ~v;
}

static void put_le32(uint8_t *p, uint32_t v) {
  p[0] = (uint8_t)(v & 0xFFu);
  p[1] = (uint8_t)((v >> 8) & 0xFFu);
  p[2] = (uint8_t)((v >> 16) & 0xFFu);
  p[3] = (uint8_t)((v >> 24) & 0xFFu);
}

static uint32_t get_le32(const uint8_t *p) {
  return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) |
         ((uint32_t)p[3] << 24);
}

int V461_IfsDecodeLooseFile(const uint8_t key[24], const char *base_name,
                            const uint8_t *in, size_t in_len, uint8_t **out,
                            size_t *out_len) {
  enum { CHUNK_SIZE = 0x8000, MAX_INFLATE = 64u << 20 };
  size_t body_len, pos;
  uint32_t trailer, crc;
  uint8_t *plain = NULL;
  uint8_t *inflated = NULL;
  size_t cap;
  mbedtls_aes_context aes;
  z_stream zs;
  int zret;

  if (!key || !base_name || !base_name[0] || !in || in_len < 8 || !out ||
      !out_len)
    return 0;
  *out = NULL;
  *out_len = 0;

  body_len = in_len - 4;
  trailer = get_le32(in + body_len);
  crc = V461_IfsNameCrc32(base_name);

  plain = (uint8_t *)malloc(body_len);
  if (!plain)
    return 0;

  mbedtls_aes_init(&aes);
  if (mbedtls_aes_setkey_enc(&aes, key, 192) != 0) {
    mbedtls_aes_free(&aes);
    free(plain);
    return 0;
  }

  for (pos = 0; pos < body_len; pos += CHUNK_SIZE) {
    size_t clen = (body_len - pos > CHUNK_SIZE) ? CHUNK_SIZE : (body_len - pos);
    uint8_t iv[16], stream_block[16];
    size_t nc_off = 0;

    put_le32(iv + 0, crc);
    put_le32(iv + 4, trailer);
    put_le32(iv + 8, (uint32_t)pos);
    put_le32(iv + 12, (uint32_t)clen);
    memset(stream_block, 0, sizeof(stream_block));

    if (mbedtls_aes_crypt_ctr(&aes, clen, &nc_off, iv, stream_block, in + pos,
                              plain + pos) != 0) {
      mbedtls_aes_free(&aes);
      free(plain);
      return 0;
    }
  }
  mbedtls_aes_free(&aes);

  memset(&zs, 0, sizeof(zs));
  zs.next_in = plain;
  zs.avail_in = (uInt)body_len;
  if (inflateInit(&zs) != Z_OK) {
    free(plain);
    return 0;
  }

  cap = body_len * 2;
  if (cap < 4096)
    cap = 4096;
  if (cap > MAX_INFLATE)
    cap = MAX_INFLATE;
  inflated = (uint8_t *)malloc(cap);
  if (!inflated) {
    inflateEnd(&zs);
    free(plain);
    return 0;
  }

  for (;;) {
    zs.next_out = inflated + zs.total_out;
    zs.avail_out = (uInt)(cap - zs.total_out);
    zret = inflate(&zs, Z_NO_FLUSH);
    if (zret == Z_STREAM_END)
      break;
    if (zret != Z_OK && zret != Z_BUF_ERROR) {
      inflateEnd(&zs);
      free(inflated);
      free(plain);
      return 0;
    }
    if (zs.avail_out == 0) {
      size_t next_cap = cap * 2;
      uint8_t *more;
      if (next_cap <= cap || next_cap > MAX_INFLATE) {
        inflateEnd(&zs);
        free(inflated);
        free(plain);
        return 0;
      }
      more = (uint8_t *)realloc(inflated, next_cap);
      if (!more) {
        inflateEnd(&zs);
        free(inflated);
        free(plain);
        return 0;
      }
      inflated = more;
      cap = next_cap;
    } else if (zs.avail_in == 0) {
      /* Truncated zlib stream */
      inflateEnd(&zs);
      free(inflated);
      free(plain);
      return 0;
    }
  }

  *out = inflated;
  *out_len = (size_t)zs.total_out;
  inflateEnd(&zs);
  free(plain);
  return *out_len > 0 ? 1 : 0;
}

#if defined(_WIN32) && defined(CODOL_SERVER)

#define WIN32_LEAN_AND_MEAN
#include <windows.h>

/* 3.19.26.22 (build 1649370) IIPS\IFS2.dll unexported entry-point RVAs */
#define IFS_OPEN_ARCHIVE 0x163E0u
#define IFS_OPEN_FILE 0x1FED0u
#define IFS_READ 0x22570u
#define IFS_CLOSE_FILE 0x210A0u
#define IFS_EXTRACT 0x25DF0u /* signature check only */

typedef int(__stdcall *ifs_open_archive_t)(const char *path, int flags);
typedef unsigned char(__stdcall *ifs_open_file_t)(int archive, const char *name,
                                                  int mode, unsigned *out_file,
                                                  int zero);
typedef int(__fastcall *ifs_read_t)(unsigned file, void *buf, unsigned len,
                                    unsigned *out_read, int zero);

typedef struct {
  char *zone_lower; /* e.g. "common_mp.ff" (lowercase) */
  char *ifs_name;   /* e.g. "ff_init_common_mp_V111.ifs" */
  char *inner_path; /* e.g. "client_shipretail\\chinese\\common_mp.ff" */
  unsigned ver_major;
  unsigned ver_minor;
} ifs_index_entry_t;

typedef struct {
  char *ifs_name;
  int handle;
} ifs_open_slot_t;

static HMODULE g_ifs_dll;
static int g_ifs_dll_tried;
static ifs_open_archive_t g_ifs_open_archive;
static ifs_open_file_t g_ifs_open_file;
static ifs_read_t g_ifs_read;
static void *g_ifs_close_file;

static ifs_index_entry_t *g_entries;
static size_t g_entry_count;
static size_t g_entry_cap;
static int g_index_built;

static ifs_open_slot_t *g_open_archives;
static size_t g_open_count;
static size_t g_open_cap;
static CRITICAL_SECTION g_ifs_lock;
static volatile LONG g_ifs_lock_state; /* 0=uninit, 1=initing, 2=ready */
static uint64_t g_ifs_archive_fp;
static int g_ifs_archive_fp_computed;

static void ifs_lock_enter(void) {
  while (InterlockedCompareExchange(&g_ifs_lock_state, 1, 0) == 1)
    Sleep(0);
  if (g_ifs_lock_state == 1) {
    InitializeCriticalSection(&g_ifs_lock);
    InterlockedExchange(&g_ifs_lock_state, 2);
  }
  EnterCriticalSection(&g_ifs_lock);
}

static void ifs_lock_leave(void) { LeaveCriticalSection(&g_ifs_lock); }

static char *dup_str(const char *s) {
  size_t n = strlen(s) + 1;
  char *p = (char *)malloc(n);
  if (p)
    memcpy(p, s, n);
  return p;
}

static void str_to_lower(char *s) {
  for (; *s; ++s)
    *s = (char)tolower((unsigned char)*s);
}

static int file_nonempty(const char *path) {
  struct stat st;
  return path && path[0] && stat(path, &st) == 0 && st.st_size > 0;
}

static void mkdir_p(const char *dir) {
  char buf[MAX_PATH];
  size_t i, n;
  if (!dir || !dir[0])
    return;
  n = strlen(dir);
  if (n >= sizeof(buf))
    return;
  memcpy(buf, dir, n + 1);
  for (i = 0; i < n; ++i) {
    if (buf[i] == '/')
      buf[i] = '\\';
  }
  for (i = 1; i < n; ++i) {
    if (buf[i] == '\\') {
      if (i == 2 && buf[1] == ':')
        continue;
      buf[i] = '\0';
      CreateDirectoryA(buf, NULL);
      buf[i] = '\\';
    }
  }
  CreateDirectoryA(buf, NULL);
}

static void parse_ifs_version(const char *ifs_name, unsigned *major,
                              unsigned *minor) {
  const char *v = NULL;
  const char *p;
  *major = 0;
  *minor = 0;
  for (p = ifs_name; *p; ++p) {
    if ((p[0] == '_' || p[0] == '.') && (p[1] == 'V' || p[1] == 'v') &&
        isdigit((unsigned char)p[2]))
      v = p + 2;
  }
  if (!v)
    return;
  *major = (unsigned)strtoul(v, (char **)&p, 10);
  if (*p == '.' && isdigit((unsigned char)p[1]))
    *minor = (unsigned)strtoul(p + 1, NULL, 10);
}

static int version_newer(unsigned maj_a, unsigned min_a, unsigned maj_b,
                         unsigned min_b) {
  if (maj_a != maj_b)
    return maj_a > maj_b;
  return min_a > min_b;
}

static void index_upsert(const char *zone_lower, const char *ifs_name,
                         const char *inner_path) {
  unsigned maj = 0, min = 0;
  size_t i;

  parse_ifs_version(ifs_name, &maj, &min);
  for (i = 0; i < g_entry_count; ++i) {
    if (strcmp(g_entries[i].zone_lower, zone_lower) == 0) {
      if (version_newer(maj, min, g_entries[i].ver_major,
                        g_entries[i].ver_minor)) {
        char *ni = dup_str(ifs_name);
        char *np = dup_str(inner_path);
        if (ni && np) {
          free(g_entries[i].ifs_name);
          free(g_entries[i].inner_path);
          g_entries[i].ifs_name = ni;
          g_entries[i].inner_path = np;
          g_entries[i].ver_major = maj;
          g_entries[i].ver_minor = min;
        } else {
          free(ni);
          free(np);
        }
      }
      return;
    }
  }

  if (g_entry_count == g_entry_cap) {
    size_t next = g_entry_cap ? g_entry_cap * 2 : 512;
    ifs_index_entry_t *grown =
        (ifs_index_entry_t *)realloc(g_entries, next * sizeof(*grown));
    if (!grown)
      return;
    g_entries = grown;
    g_entry_cap = next;
  }

  g_entries[g_entry_count].zone_lower = dup_str(zone_lower);
  g_entries[g_entry_count].ifs_name = dup_str(ifs_name);
  g_entries[g_entry_count].inner_path = dup_str(inner_path);
  g_entries[g_entry_count].ver_major = maj;
  g_entries[g_entry_count].ver_minor = min;
  if (g_entries[g_entry_count].zone_lower &&
      g_entries[g_entry_count].ifs_name &&
      g_entries[g_entry_count].inner_path) {
    ++g_entry_count;
  } else {
    free(g_entries[g_entry_count].zone_lower);
    free(g_entries[g_entry_count].ifs_name);
    free(g_entries[g_entry_count].inner_path);
  }
}

static int ensure_ifs_dll(const char *iips_root) {
  char dll_path[MAX_PATH];
  char load_path[MAX_PATH];
  const unsigned char *b;

  if (g_ifs_dll)
    return 1;
  if (g_ifs_dll_tried)
    return 0;
  g_ifs_dll_tried = 1;

  if (snprintf(dll_path, sizeof(dll_path), "%s\\IIPS\\IFS2.dll", iips_root) >=
      (int)sizeof(dll_path))
    return 0;

  snprintf(load_path, sizeof(load_path), "%s", dll_path);
  /* When running in-process inside a host that already loaded IFS2.dll, load a
   * private copy from the cache directory so internal archive state never
   * collides. */
  if (GetModuleHandleW(L"IFS2.dll") != NULL) {
    char cdir[512];
    if (V461_BinCacheGetDir(cdir, sizeof(cdir))) {
      char priv_path[MAX_PATH];
      struct stat st_src, st_dst;
      mkdir_p(cdir);
      if (snprintf(priv_path, sizeof(priv_path), "%s\\_r1xo_listen_ifs2.dll",
                   cdir) < (int)sizeof(priv_path)) {
        int need_copy = 1;
        if (stat(dll_path, &st_src) == 0 && stat(priv_path, &st_dst) == 0 &&
            st_src.st_size == st_dst.st_size)
          need_copy = 0;
        if (!need_copy || CopyFileA(dll_path, priv_path, FALSE))
          snprintf(load_path, sizeof(load_path), "%s", priv_path);
      }
    }
  }

  g_ifs_dll = LoadLibraryExA(load_path, NULL, LOAD_WITH_ALTERED_SEARCH_PATH);
  if (!g_ifs_dll) {
    Com_PrintWarning(CON_CHANNEL_SYSTEM,
                     "3.19 IIPS cache: could not load %s (err %lu)\n", dll_path,
                     (unsigned long)GetLastError());
    return 0;
  }

  b = (const unsigned char *)g_ifs_dll;
  if (b[IFS_OPEN_ARCHIVE] != 0x51 || b[IFS_EXTRACT] != 0x8B ||
      b[IFS_CLOSE_FILE] != 0x81 || b[IFS_OPEN_FILE] != 0x55) {
    Com_PrintWarning(CON_CHANNEL_SYSTEM,
                     "3.19 IIPS cache: %s does not match 3.19.26.22 IFS2.dll\n",
                     dll_path);
    FreeLibrary(g_ifs_dll);
    g_ifs_dll = NULL;
    return 0;
  }

  g_ifs_open_archive = (ifs_open_archive_t)(uintptr_t)(b + IFS_OPEN_ARCHIVE);
  g_ifs_open_file = (ifs_open_file_t)(uintptr_t)(b + IFS_OPEN_FILE);
  g_ifs_read = (ifs_read_t)(uintptr_t)(b + IFS_READ);
  g_ifs_close_file = (void *)(uintptr_t)(b + IFS_CLOSE_FILE);
  return 1;
}

static unsigned char *ifs_read_member(int archive, const char *name,
                                      unsigned *out_len) {
  unsigned file = 0, got, cap = 1u << 20, len = 0;
  unsigned char *buf;

  *out_len = 0;
  if (!g_ifs_open_file(archive, name, 1, &file, 0) || !file)
    return NULL;

  buf = (unsigned char *)malloc(cap);
  for (;;) {
    if (!buf)
      break;
    if (len == cap) {
      unsigned new_cap = cap * 2;
      unsigned char *more;
      if (new_cap <= cap) {
        free(buf);
        buf = NULL;
        break;
      }
      more = (unsigned char *)realloc(buf, new_cap);
      if (!more) {
        free(buf);
        buf = NULL;
        break;
      }
      buf = more;
      cap = new_cap;
    }
    got = 0;
    g_ifs_read(file, buf + len, cap - len, &got, 0);
    if (!got)
      break;
    len += got;
  }

  /* close: usercall taking file in esi; callee frees handle */
  __asm__ volatile("call *%1"
                   :
                   : "S"(file), "r"(g_ifs_close_file)
                   : "eax", "ecx", "edx", "memory");
  *out_len = len;
  return buf;
}

static int open_archive_cached(const char *iips_root, const char *ifs_name) {
  char full[MAX_PATH];
  size_t i;
  int h;

  for (i = 0; i < g_open_count; ++i) {
    if (_stricmp(g_open_archives[i].ifs_name, ifs_name) == 0)
      return g_open_archives[i].handle;
  }

  if (snprintf(full, sizeof(full), "%s\\IIPS\\IIPSDownload\\%s", iips_root,
               ifs_name) >= (int)sizeof(full))
    return 0;

  h = g_ifs_open_archive(full, 0);
  if (!h)
    return 0;

  if (g_open_count == g_open_cap) {
    size_t next = g_open_cap ? g_open_cap * 2 : 64;
    ifs_open_slot_t *grown =
        (ifs_open_slot_t *)realloc(g_open_archives, next * sizeof(*grown));
    if (grown) {
      g_open_archives = grown;
      g_open_cap = next;
    }
  }
  if (g_open_count < g_open_cap) {
    char *dup = dup_str(ifs_name);
    if (dup) {
      g_open_archives[g_open_count].ifs_name = dup;
      g_open_archives[g_open_count].handle = h;
      ++g_open_count;
    }
  }
  return h;
}

static unsigned count_ff_ifs_files(const char *iips_root) {
  char pattern[MAX_PATH];
  WIN32_FIND_DATAA fd;
  HANDLE h;
  unsigned count = 0;

  if (snprintf(pattern, sizeof(pattern), "%s\\IIPS\\IIPSDownload\\ff_*.ifs",
               iips_root) >= (int)sizeof(pattern))
    return 0;

  h = FindFirstFileA(pattern, &fd);
  if (h == INVALID_HANDLE_VALUE)
    return 0;
  do {
    if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY))
      ++count;
  } while (FindNextFileA(h, &fd));
  FindClose(h);
  return count;
}

static int load_cached_index(const char *cache_dir,
                             unsigned expected_ifs_count) {
  char idx_path[MAX_PATH];
  char line[512];
  FILE *f;
  unsigned stored_count = 0;

  if (!cache_dir || !cache_dir[0])
    return 0;
  if (snprintf(idx_path, sizeof(idx_path), "%s\\_ifs_index.tsv", cache_dir) >=
      (int)sizeof(idx_path))
    return 0;
  f = fopen(idx_path, "rb");
  if (!f)
    return 0;

  if (!fgets(line, sizeof(line), f) ||
      sscanf(line, "#ifs_count=%u", &stored_count) != 1 ||
      stored_count != expected_ifs_count) {
    fclose(f);
    return 0;
  }

  while (fgets(line, sizeof(line), f)) {
    char *t1, *t2, *nl;
    nl = line + strcspn(line, "\r\n");
    *nl = '\0';
    if (!line[0] || line[0] == '#')
      continue;
    t1 = strchr(line, '\t');
    if (!t1)
      continue;
    *t1++ = '\0';
    t2 = strchr(t1, '\t');
    if (!t2)
      continue;
    *t2++ = '\0';
    index_upsert(line, t1, t2);
  }

  fclose(f);
  return g_entry_count > 0;
}

static void save_cached_index(const char *cache_dir, unsigned ifs_count) {
  char tmp_path[MAX_PATH], idx_path[MAX_PATH];
  FILE *f;
  size_t i;

  if (!cache_dir || !cache_dir[0])
    return;
  mkdir_p(cache_dir);
  if (snprintf(tmp_path, sizeof(tmp_path), "%s\\_ifs_index.tsv.tmp",
               cache_dir) >= (int)sizeof(tmp_path) ||
      snprintf(idx_path, sizeof(idx_path), "%s\\_ifs_index.tsv", cache_dir) >=
          (int)sizeof(idx_path))
    return;

  f = fopen(tmp_path, "wb");
  if (!f)
    return;
  fprintf(f, "#ifs_count=%u\n", ifs_count);
  for (i = 0; i < g_entry_count; ++i)
    fprintf(f, "%s\t%s\t%s\n", g_entries[i].zone_lower, g_entries[i].ifs_name,
            g_entries[i].inner_path);
  fclose(f);
  MoveFileExA(tmp_path, idx_path, MOVEFILE_REPLACE_EXISTING);
}

static void build_index_once(const char *iips_root, const char *cache_dir) {
  char pattern[MAX_PATH];
  WIN32_FIND_DATAA fd;
  HANDLE h;
  unsigned ifs_count;

  if (g_index_built)
    return;
  g_index_built = 1;

  ifs_count = count_ff_ifs_files(iips_root);
  if (!ifs_count)
    return;

  if (load_cached_index(cache_dir, ifs_count)) {
    Com_Printf(CON_CHANNEL_SYSTEM,
               "3.19 IIPS cache: loaded index (%u zones across %u ff_*.ifs "
               "archives)\n",
               (unsigned)g_entry_count, ifs_count);
    return;
  }

  if (!ensure_ifs_dll(iips_root))
    return;

  if (snprintf(pattern, sizeof(pattern), "%s\\IIPS\\IIPSDownload\\ff_*.ifs",
               iips_root) >= (int)sizeof(pattern))
    return;

  h = FindFirstFileA(pattern, &fd);
  if (h == INVALID_HANDLE_VALUE)
    return;

  do {
    int archive;
    unsigned char *list;
    unsigned list_len = 0;
    char *line, *next;

    if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)
      continue;
    archive = open_archive_cached(iips_root, fd.cFileName);
    if (!archive)
      continue;
    list = ifs_read_member(archive, "(listfile)", &list_len);
    if (!list)
      continue;
    list = (unsigned char *)realloc(list, list_len + 1);
    if (!list)
      continue;
    list[list_len] = '\0';

    for (line = (char *)list; line && *line; line = next) {
      size_t len = strcspn(line, "\r\n;");
      const char *base;
      size_t blen;
      char zlow[128];

      next = line[len] ? line + len + 1 : NULL;
      line[len] = '\0';
      if (!len)
        continue;
      base = strrchr(line, '\\');
      if (!base)
        base = strrchr(line, '/');
      base = base ? base + 1 : line;
      blen = strlen(base);
      if (blen < 4 || blen >= sizeof(zlow) ||
          _stricmp(base + blen - 3, ".ff") != 0)
        continue;
      memcpy(zlow, base, blen + 1);
      str_to_lower(zlow);
      index_upsert(zlow, fd.cFileName, line);
    }
    free(list);
  } while (FindNextFileA(h, &fd));
  FindClose(h);

  if (g_entry_count > 0) {
    save_cached_index(cache_dir, ifs_count);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "3.19 IIPS cache: indexed %u zones from %u ff_*.ifs archives\n",
               (unsigned)g_entry_count, ifs_count);
  }
}

void V461_IfsRegisterCvars(void) {
  char cache_default[MAX_OSPATH];
  char mcache_default[MAX_OSPATH];
  Com_StartupVariable("codol_319IipsPath");
  Cvar_RegisterString("codol_319IipsPath", CODOL_DefaultIipsPath(), CVAR_INIT,
                      "3.19.26.22 client root holding IIPS\\IFS2.dll and "
                      "IIPS\\IIPSDownload\\ff_*.ifs / lf_*.ifs; zones and "
                      "streamed models are read from it in memory");
  Com_StartupVariable("codol_319CachePath");
  Cvar_RegisterString("codol_319CachePath",
                      CODOL_DefaultCachePath(cache_default,
                                             sizeof(cache_default)),
                      CVAR_INIT,
                      "Optional writable cache for on-demand .ff extraction "
                      "(the mount and streamed-model paths no longer need it)");
  Com_StartupVariable("codol_319ModelCachePath");
  Cvar_RegisterString(
      "codol_319ModelCachePath",
      CODOL_DefaultModelCachePath(mcache_default, sizeof(mcache_default)),
      CVAR_INIT,
      "Writable cache directory for on-demand decoded 3.19 streamed models "
      "from lf_*.ifs (empty derives <codol_319CachePath>/../models)");
  V461_BinCacheRegisterCvars();
}

int V461_IfsIsConfigured(void) {
  const cvar_t *iips = Cvar_FindVar("codol_319IipsPath");
  return (iips && iips->string[0]) ? 1 : 0;
}

typedef struct {
  char name[MAX_PATH];
  uint64_t size;
} ifs_fp_item_t;

static int cmp_ifs_fp_item(const void *a, const void *b) {
  const ifs_fp_item_t *ia = (const ifs_fp_item_t *)a;
  const ifs_fp_item_t *ib = (const ifs_fp_item_t *)b;
  return strcmp(ia->name, ib->name);
}

uint64_t V461_IfsArchiveFingerprint(void) {
  const cvar_t *iips = Cvar_FindVar("codol_319IipsPath");
  char pattern[MAX_PATH];
  WIN32_FIND_DATAA fd;
  HANDLE h;
  ifs_fp_item_t *items = NULL;
  size_t cnt = 0, cap = 0, i;
  uint64_t fp = V461_CACHE_FNV64_OFFSET;

  if (!iips || !iips->string[0])
    return 0;

  ifs_lock_enter();
  if (g_ifs_archive_fp_computed) {
    uint64_t cached = g_ifs_archive_fp;
    ifs_lock_leave();
    return cached;
  }

  if (snprintf(pattern, sizeof(pattern), "%s\\IIPS\\IIPSDownload\\ff_*.ifs",
               iips->string) < (int)sizeof(pattern)) {
    h = FindFirstFileA(pattern, &fd);
    if (h != INVALID_HANDLE_VALUE) {
      do {
        if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)
          continue;
        if (cnt == cap) {
          size_t ncap = cap ? cap * 2u : 256u;
          ifs_fp_item_t *nb =
              (ifs_fp_item_t *)realloc(items, ncap * sizeof(*nb));
          if (!nb)
            break;
          items = nb;
          cap = ncap;
        }
        snprintf(items[cnt].name, sizeof(items[cnt].name), "%s", fd.cFileName);
        str_to_lower(items[cnt].name);
        items[cnt].size = ((uint64_t)fd.nFileSizeHigh << 32) |
                          (uint64_t)fd.nFileSizeLow;
        ++cnt;
      } while (FindNextFileA(h, &fd));
      FindClose(h);
    }
  }

  /* Retail 3.19 IIPS touches ftLastWriteTime on ff_*.ifs archives on boot
   * without changing their immutable contents, so key only on archive count,
   * sorted lowercase filename, and byte size. */
  if (cnt > 0u) {
    qsort(items, cnt, sizeof(*items), cmp_ifs_fp_item);
    fp = V461_BinCacheFnv64Str(fp, "v461_ifs_fp_v2");
    fp = V461_BinCacheFnv64U32(fp, (uint32_t)cnt);
    for (i = 0; i < cnt; ++i) {
      fp = V461_BinCacheFnv64Str(fp, items[i].name);
      fp = V461_BinCacheFnv64U64(fp, items[i].size);
    }
  } else {
    fp = 0;
  }
  free(items);
  g_ifs_archive_fp = fp;
  g_ifs_archive_fp_computed = 1;
  ifs_lock_leave();
  return fp;
}

/* Zone-name lookup in the ff_*.ifs index. The index cache is optional: an
 * empty cache_dir builds it in memory only, so memory callers need no writable
 * directory. */
static const ifs_index_entry_t *zone_find(const char *zone_name) {
  const cvar_t *iips;
  const cvar_t *cache;
  char zlow[128];
  size_t i, zn;
  const ifs_index_entry_t *hit = NULL;

  if (!zone_name || !zone_name[0])
    return NULL;
  if (strpbrk(zone_name, "/\\:") || strstr(zone_name, ".."))
    return NULL;

  iips = Cvar_FindVar("codol_319IipsPath");
  if (!iips || !iips->string[0])
    return NULL;
  cache = Cvar_FindVar("codol_319CachePath");

  build_index_once(iips->string,
                   (cache && cache->string[0]) ? cache->string : "");
  if (!g_entry_count)
    return NULL;

  zn = strlen(zone_name);
  if (zn + 4 >= sizeof(zlow))
    return NULL;
  memcpy(zlow, zone_name, zn);
  memcpy(zlow + zn, ".ff", 4);
  str_to_lower(zlow);

  for (i = 0; i < g_entry_count; ++i) {
    if (strcmp(g_entries[i].zone_lower, zlow) == 0) {
      hit = &g_entries[i];
      break;
    }
  }
  return hit;
}

/* Read one indexed member as stored (the .ff form still needs the container
 * decode). Returns a malloc'd buffer the caller frees. */
static int zone_read_member(const ifs_index_entry_t *hit, unsigned char **out,
                            unsigned *out_len) {
  const cvar_t *iips;
  int archive;

  *out = NULL;
  *out_len = 0;
  if (!hit)
    return 0;
  iips = Cvar_FindVar("codol_319IipsPath");
  if (!iips || !iips->string[0])
    return 0;
  if (!ensure_ifs_dll(iips->string))
    return 0;
  archive = open_archive_cached(iips->string, hit->ifs_name);
  if (!archive)
    return 0;
  *out = ifs_read_member(archive, hit->inner_path, out_len);
  if (!*out || !*out_len) {
    free(*out);
    *out = NULL;
    *out_len = 0;
    return 0;
  }
  return 1;
}

int V461_IfsResolveZone(const char *zone_name, char *ifs_name, size_t ifs_sz,
                        char *inner_path, size_t inner_sz) {
  const ifs_index_entry_t *hit;
  int ok = 0;

  if (!ifs_name || !ifs_sz || !inner_path || !inner_sz)
    return 0;
  ifs_lock_enter();
  hit = zone_find(zone_name);
  if (hit && strlen(hit->ifs_name) + 1 <= ifs_sz &&
      strlen(hit->inner_path) + 1 <= inner_sz) {
    strcpy(ifs_name, hit->ifs_name);
    strcpy(inner_path, hit->inner_path);
    ok = 1;
  }
  ifs_lock_leave();
  return ok;
}

int V461_IfsReadZoneImage(const char *zone_name, uint8_t **out,
                          size_t *out_len) {
  unsigned char *data = NULL;
  unsigned data_len = 0;
  int ok;

  if (!out || !out_len)
    return 0;
  *out = NULL;
  *out_len = 0;
  ifs_lock_enter();
  ok = zone_read_member(zone_find(zone_name), &data, &data_len);
  ifs_lock_leave();
  if (!ok)
    return 0;
  *out = (uint8_t *)data;
  *out_len = (size_t)data_len;
  return 1;
}

int V461_IfsEnsureZone(const char *zone_name, char *out_path, size_t out_sz) {
  const cvar_t *cache;
  const ifs_index_entry_t *hit;
  char cached[MAX_PATH];
  char tmp_path[MAX_PATH];
  unsigned char *data;
  unsigned data_len = 0;
  FILE *f;

  if (!zone_name || !zone_name[0] || !out_path || !out_sz)
    return 0;
  if (strpbrk(zone_name, "/\\:") || strstr(zone_name, ".."))
    return 0;

  cache = Cvar_FindVar("codol_319CachePath");
  if (!cache || !cache->string[0])
    return 0;

  if (snprintf(cached, sizeof(cached), "%s/%s.ff", cache->string, zone_name) >=
      (int)sizeof(cached))
    return 0;

  /* Fast path: already extracted into cache on a previous map load or run. */
  if (file_nonempty(cached)) {
    if (strlen(cached) + 1 > out_sz)
      return 0;
    strcpy(out_path, cached);
    return 1;
  }

  ifs_lock_enter();
  hit = zone_find(zone_name);
  if (!hit || !zone_read_member(hit, &data, &data_len)) {
    ifs_lock_leave();
    return 0;
  }
  ifs_lock_leave();

  mkdir_p(cache->string);
  if (snprintf(tmp_path, sizeof(tmp_path), "%s/%s.ff.tmp", cache->string,
               zone_name) >= (int)sizeof(tmp_path)) {
    free(data);
    return 0;
  }

  f = fopen(tmp_path, "wb");
  if (!f || fwrite(data, 1, data_len, f) != data_len) {
    if (f)
      fclose(f);
    DeleteFileA(tmp_path);
    free(data);
    return 0;
  }
  fclose(f);
  free(data);

  if (!MoveFileExA(tmp_path, cached, MOVEFILE_REPLACE_EXISTING)) {
    DeleteFileA(tmp_path);
    return 0;
  }

  Com_Printf(CON_CHANNEL_SYSTEM,
             "3.19 IIPS cache: extracted %s.ff (%u bytes) from %s\n", zone_name,
             data_len, hit->ifs_name);

  if (strlen(cached) + 1 > out_sz)
    return 0;
  strcpy(out_path, cached);
  return 1;
}

/* ---------- On-demand lf_*.ifs streamed model cache ---------- */

typedef struct {
  char *name_lower; /* e.g. "mp_vehicle_hummv" (lowercase) */
  char *ifs_name;   /* e.g. "lf_init_mp_raid_V3.ifs" */
  char *inner_path; /* original-case member path, e.g.
                       "main\\models\\mp_vehicle_hummv" */
  unsigned ver_major;
  unsigned ver_minor;
} lf_model_entry_t;

static lf_model_entry_t *g_model_entries;
static size_t g_model_count;
static size_t g_model_cap;
static size_t *g_model_ht;     /* open-addressing table: index+1, 0 = empty */
static size_t g_model_ht_mask; /* power-of-2 - 1 */
static int g_model_index_built;

static uint8_t g_lf_key[24];
static int g_lf_key_ready;
static int g_lf_key_tried;

static uint32_t fnv1a_str(const char *s) {
  uint32_t h = 2166136261u;
  for (; *s; ++s) {
    h ^= (uint8_t)*s;
    h *= 16777619u;
  }
  return h;
}

static int model_ht_grow(size_t min_slots) {
  size_t slots = 1024;
  size_t *ht;
  size_t i;

  while (slots < min_slots)
    slots <<= 1;
  ht = (size_t *)calloc(slots, sizeof(*ht));
  if (!ht)
    return 0;
  for (i = 0; i < g_model_count; ++i) {
    size_t pos = fnv1a_str(g_model_entries[i].name_lower) & (slots - 1);
    while (ht[pos] != 0)
      pos = (pos + 1) & (slots - 1);
    ht[pos] = i + 1;
  }
  free(g_model_ht);
  g_model_ht = ht;
  g_model_ht_mask = slots - 1;
  return 1;
}

static lf_model_entry_t *model_index_find(const char *name_lower) {
  size_t pos;
  if (!g_model_ht || !g_model_count)
    return NULL;
  pos = fnv1a_str(name_lower) & g_model_ht_mask;
  while (g_model_ht[pos] != 0) {
    lf_model_entry_t *e = &g_model_entries[g_model_ht[pos] - 1];
    if (strcmp(e->name_lower, name_lower) == 0)
      return e;
    pos = (pos + 1) & g_model_ht_mask;
  }
  return NULL;
}

static void model_index_upsert(const char *name_lower, const char *ifs_name,
                               const char *inner_path) {
  unsigned maj = 0, min = 0;
  lf_model_entry_t *existing;
  size_t pos;

  parse_ifs_version(ifs_name, &maj, &min);
  existing = model_index_find(name_lower);
  if (existing) {
    if (version_newer(maj, min, existing->ver_major, existing->ver_minor)) {
      char *ni = dup_str(ifs_name);
      char *np = dup_str(inner_path);
      if (ni && np) {
        free(existing->ifs_name);
        free(existing->inner_path);
        existing->ifs_name = ni;
        existing->inner_path = np;
        existing->ver_major = maj;
        existing->ver_minor = min;
      } else {
        free(ni);
        free(np);
      }
    }
    return;
  }

  if (g_model_count == g_model_cap) {
    size_t next = g_model_cap ? g_model_cap * 2 : 4096;
    lf_model_entry_t *grown =
        (lf_model_entry_t *)realloc(g_model_entries, next * sizeof(*grown));
    if (!grown)
      return;
    g_model_entries = grown;
    g_model_cap = next;
  }
  if (!g_model_ht || (g_model_count + 1) * 2 >= g_model_ht_mask + 1) {
    if (!model_ht_grow((g_model_count + 1) * 4))
      return;
  }

  g_model_entries[g_model_count].name_lower = dup_str(name_lower);
  g_model_entries[g_model_count].ifs_name = dup_str(ifs_name);
  g_model_entries[g_model_count].inner_path = dup_str(inner_path);
  g_model_entries[g_model_count].ver_major = maj;
  g_model_entries[g_model_count].ver_minor = min;
  if (!g_model_entries[g_model_count].name_lower ||
      !g_model_entries[g_model_count].ifs_name ||
      !g_model_entries[g_model_count].inner_path) {
    free(g_model_entries[g_model_count].name_lower);
    free(g_model_entries[g_model_count].ifs_name);
    free(g_model_entries[g_model_count].inner_path);
    return;
  }

  pos = fnv1a_str(g_model_entries[g_model_count].name_lower) & g_model_ht_mask;
  while (g_model_ht[pos] != 0)
    pos = (pos + 1) & g_model_ht_mask;
  g_model_ht[pos] = g_model_count + 1;
  ++g_model_count;
}

static unsigned count_lf_ifs_files(const char *iips_root) {
  char pattern[MAX_PATH];
  WIN32_FIND_DATAA fd;
  HANDLE h;
  unsigned count = 0;

  if (snprintf(pattern, sizeof(pattern), "%s\\IIPS\\IIPSDownload\\lf_*.ifs",
               iips_root) >= (int)sizeof(pattern))
    return 0;

  h = FindFirstFileA(pattern, &fd);
  if (h == INVALID_HANDLE_VALUE)
    return 0;
  do {
    if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY))
      ++count;
  } while (FindNextFileA(h, &fd));
  FindClose(h);
  return count;
}

static int load_cached_model_index(const char *cache_dir,
                                   unsigned expected_lf_count) {
  char idx_path[MAX_PATH];
  char line[512];
  FILE *f;
  unsigned stored_count = 0;

  if (!cache_dir || !cache_dir[0])
    return 0;
  if (snprintf(idx_path, sizeof(idx_path), "%s\\_lf_models_index.tsv",
               cache_dir) >= (int)sizeof(idx_path))
    return 0;
  f = fopen(idx_path, "rb");
  if (!f)
    return 0;

  if (!fgets(line, sizeof(line), f) ||
      sscanf(line, "#lf_ifs_count=%u", &stored_count) != 1 ||
      stored_count != expected_lf_count) {
    fclose(f);
    return 0;
  }

  while (fgets(line, sizeof(line), f)) {
    char *t1, *t2, *nl;
    nl = line + strcspn(line, "\r\n");
    *nl = '\0';
    if (!line[0] || line[0] == '#')
      continue;
    t1 = strchr(line, '\t');
    if (!t1)
      continue;
    *t1++ = '\0';
    t2 = strchr(t1, '\t');
    if (!t2)
      continue;
    *t2++ = '\0';
    model_index_upsert(line, t1, t2);
  }

  fclose(f);
  return g_model_count > 0;
}

static void save_cached_model_index(const char *cache_dir, unsigned lf_count) {
  char tmp_path[MAX_PATH], idx_path[MAX_PATH];
  FILE *f;
  size_t i;

  if (!cache_dir || !cache_dir[0])
    return;
  mkdir_p(cache_dir);
  if (snprintf(tmp_path, sizeof(tmp_path), "%s\\_lf_models_index.tsv.tmp",
               cache_dir) >= (int)sizeof(tmp_path) ||
      snprintf(idx_path, sizeof(idx_path), "%s\\_lf_models_index.tsv",
               cache_dir) >= (int)sizeof(idx_path))
    return;

  f = fopen(tmp_path, "wb");
  if (!f)
    return;
  fprintf(f, "#lf_ifs_count=%u\n", lf_count);
  for (i = 0; i < g_model_count; ++i)
    fprintf(f, "%s\t%s\t%s\n", g_model_entries[i].name_lower,
            g_model_entries[i].ifs_name, g_model_entries[i].inner_path);
  fclose(f);
  MoveFileExA(tmp_path, idx_path, MOVEFILE_REPLACE_EXISTING);
}

static void build_model_index_once(const char *iips_root,
                                   const char *cache_dir) {
  char pattern[MAX_PATH];
  WIN32_FIND_DATAA fd;
  HANDLE h;
  unsigned lf_count;

  if (g_model_index_built)
    return;
  g_model_index_built = 1;

  lf_count = count_lf_ifs_files(iips_root);
  if (!lf_count)
    return;

  if (load_cached_model_index(cache_dir, lf_count)) {
    Com_Printf(CON_CHANNEL_SYSTEM,
               "3.19 IIPS model cache: loaded index (%u models across %u "
               "lf_*.ifs archives)\n",
               (unsigned)g_model_count, lf_count);
    return;
  }

  if (!ensure_ifs_dll(iips_root))
    return;

  if (snprintf(pattern, sizeof(pattern), "%s\\IIPS\\IIPSDownload\\lf_*.ifs",
               iips_root) >= (int)sizeof(pattern))
    return;

  h = FindFirstFileA(pattern, &fd);
  if (h == INVALID_HANDLE_VALUE)
    return;

  do {
    int archive;
    unsigned char *list;
    unsigned list_len = 0;
    char *line, *next;

    if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)
      continue;
    archive = open_archive_cached(iips_root, fd.cFileName);
    if (!archive)
      continue;
    list = ifs_read_member(archive, "(listfile)", &list_len);
    if (!list)
      continue;
    list = (unsigned char *)realloc(list, list_len + 1);
    if (!list)
      continue;
    list[list_len] = '\0';

    for (line = (char *)list; line && *line; line = next) {
      size_t len = strcspn(line, "\r\n;");
      const char *base;
      size_t blen;
      char mlow[128];

      next = line[len] ? line + len + 1 : NULL;
      line[len] = '\0';
      if (len <= 12)
        continue;
      if (_strnicmp(line, "main\\models\\", 12) != 0 &&
          _strnicmp(line, "main/models/", 12) != 0)
        continue;
      base = line + 12;
      if (!base[0] || strpbrk(base, "/\\:"))
        continue;
      blen = strlen(base);
      if (blen >= sizeof(mlow))
        continue;
      memcpy(mlow, base, blen + 1);
      str_to_lower(mlow);
      model_index_upsert(mlow, fd.cFileName, line);
    }
    free(list);
  } while (FindNextFileA(h, &fd));
  FindClose(h);

  if (g_model_count > 0) {
    save_cached_model_index(cache_dir, lf_count);
    Com_Printf(
        CON_CHANNEL_SYSTEM,
        "3.19 IIPS model cache: indexed %u models from %u lf_*.ifs archives\n",
        (unsigned)g_model_count, lf_count);
  }
}

static int resolve_model_cache_dir(char *out, size_t out_sz) {
  const cvar_t *mcache = Cvar_FindVar("codol_319ModelCachePath");
  const cvar_t *zcache = Cvar_FindVar("codol_319CachePath");

  if (mcache && mcache->string[0]) {
    if (strlen(mcache->string) + 1 > out_sz)
      return 0;
    strcpy(out, mcache->string);
    return 1;
  }
  if (zcache && zcache->string[0]) {
    if (snprintf(out, out_sz, "%s\\..\\models", zcache->string) >= (int)out_sz)
      return 0;
    return 1;
  }
  return 0;
}

static int ensure_lf_key(const char *iips_root) {
  const cvar_t *cexe;
  const cvar_t *basepath;
  char candidate[MAX_PATH];

  if (g_lf_key_ready)
    return 1;
  if (g_lf_key_tried)
    return 0;
  g_lf_key_tried = 1;

  cexe = Cvar_FindVar("codol_clientExe");
  if (cexe && cexe->string[0] && CODOL_ReadIwdKey(cexe->string, g_lf_key)) {
    g_lf_key_ready = 1;
    return 1;
  }
  if (iips_root && iips_root[0] &&
      snprintf(candidate, sizeof(candidate), "%s\\codoMP_client_shipRetail.exe",
               iips_root) < (int)sizeof(candidate) &&
      CODOL_ReadIwdKey(candidate, g_lf_key)) {
    g_lf_key_ready = 1;
    return 1;
  }
  basepath = Cvar_FindVar("fs_basepath");
  if (basepath && basepath->string[0] &&
      CODOL_DefaultClientKeyPath(basepath->string, candidate,
                                 sizeof(candidate)) &&
      CODOL_ReadIwdKey(candidate, g_lf_key)) {
    g_lf_key_ready = 1;
    return 1;
  }

  Com_PrintWarning(CON_CHANNEL_SYSTEM,
                   "3.19 IIPS model cache: could not read AES-192 key from "
                   "codol_clientExe / game exe / c1_keys.bin\n");
  return 0;
}

/* Model lookup in the lf_*.ifs index. The index cache is optional, as for
 * zones: an empty cache_dir builds it in memory only. */
static const lf_model_entry_t *model_find(const char *model_name) {
  const cvar_t *iips;
  char model_cache[MAX_PATH];
  char mlow[128];
  size_t mn;

  if (!model_name || !model_name[0])
    return NULL;
  if (strpbrk(model_name, "/\\:") || strcmp(model_name, ".") == 0 ||
      strcmp(model_name, "..") == 0)
    return NULL;

  iips = Cvar_FindVar("codol_319IipsPath");
  if (!iips || !iips->string[0])
    return NULL;
  if (!resolve_model_cache_dir(model_cache, sizeof(model_cache)))
    model_cache[0] = '\0';

  build_model_index_once(iips->string, model_cache);
  if (!g_model_count)
    return NULL;

  mn = strlen(model_name);
  if (mn >= sizeof(mlow))
    return NULL;
  memcpy(mlow, model_name, mn + 1);
  str_to_lower(mlow);
  return model_index_find(mlow);
}

/* Read and decode one indexed model member into memory. The name CRC uses the
 * member's original-case basename, as the client does. Returns a malloc'd
 * buffer the caller frees. */
static int model_read_decoded(const char *model_name, uint8_t **out,
                              size_t *out_len,
                              const lf_model_entry_t **hit_out) {
  const cvar_t *iips;
  const lf_model_entry_t *hit;
  const char *orig_base;
  int archive;
  unsigned char *raw = NULL;
  unsigned raw_len = 0;

  *out = NULL;
  *out_len = 0;
  if (hit_out)
    *hit_out = NULL;

  hit = model_find(model_name);
  if (!hit)
    return 0;
  iips = Cvar_FindVar("codol_319IipsPath");
  if (!iips || !iips->string[0])
    return 0;
  if (!ensure_ifs_dll(iips->string) || !ensure_lf_key(iips->string))
    return 0;

  archive = open_archive_cached(iips->string, hit->ifs_name);
  if (!archive)
    return 0;

  raw = ifs_read_member(archive, hit->inner_path, &raw_len);
  if (!raw || raw_len < 8) {
    free(raw);
    return 0;
  }

  orig_base = strrchr(hit->inner_path, '\\');
  if (!orig_base)
    orig_base = strrchr(hit->inner_path, '/');
  orig_base = orig_base ? orig_base + 1 : hit->inner_path;

  if (!V461_IfsDecodeLooseFile(g_lf_key, orig_base, raw, raw_len, out,
                               out_len)) {
    Com_PrintWarning(CON_CHANNEL_SYSTEM,
                     "3.19 IIPS model cache: failed to decode %s from %s\n",
                     model_name, hit->ifs_name);
    free(raw);
    return 0;
  }
  free(raw);
  if (hit_out)
    *hit_out = hit;
  return 1;
}

int V461_IfsReadModelImage(const char *model_name, uint8_t **out,
                           size_t *out_len) {
  int ok;
  if (!out || !out_len)
    return 0;
  ifs_lock_enter();
  ok = model_read_decoded(model_name, out, out_len, NULL);
  ifs_lock_leave();
  return ok;
}

int V461_IfsEnsureModel(const char *model_name, char *out_path, size_t out_sz) {
  char model_cache[MAX_PATH];
  char cached[MAX_PATH];
  char tmp_path[MAX_PATH];
  uint8_t *decoded = NULL;
  size_t decoded_len = 0;
  FILE *f;

  if (!model_name || !model_name[0] || !out_path || !out_sz)
    return 0;
  if (strpbrk(model_name, "/\\:") || strcmp(model_name, ".") == 0 ||
      strcmp(model_name, "..") == 0)
    return 0;

  if (!resolve_model_cache_dir(model_cache, sizeof(model_cache)))
    return 0;

  if (snprintf(cached, sizeof(cached), "%s/%s", model_cache, model_name) >=
      (int)sizeof(cached))
    return 0;

  /* Fast path: already decoded and cached on a previous boot or map load. */
  if (file_nonempty(cached)) {
    if (strlen(cached) + 1 > out_sz)
      return 0;
    strcpy(out_path, cached);
    return 1;
  }

  ifs_lock_enter();
  if (!model_read_decoded(model_name, &decoded, &decoded_len, NULL)) {
    ifs_lock_leave();
    return 0;
  }
  ifs_lock_leave();

  mkdir_p(model_cache);
  if (snprintf(tmp_path, sizeof(tmp_path), "%s/%s.tmp", model_cache,
               model_name) >= (int)sizeof(tmp_path)) {
    free(decoded);
    return 0;
  }

  f = fopen(tmp_path, "wb");
  if (!f || fwrite(decoded, 1, decoded_len, f) != decoded_len) {
    if (f)
      fclose(f);
    DeleteFileA(tmp_path);
    free(decoded);
    return 0;
  }
  fclose(f);
  free(decoded);

  if (!MoveFileExA(tmp_path, cached, MOVEFILE_REPLACE_EXISTING)) {
    DeleteFileA(tmp_path);
    return 0;
  }

  if (strlen(cached) + 1 > out_sz)
    return 0;
  strcpy(out_path, cached);
  return 1;
}

#else /* !_WIN32 || !CODOL_SERVER */

void V461_IfsRegisterCvars(void) {
#ifdef CODOL_SERVER
  char cache_default[MAX_OSPATH];
  char mcache_default[MAX_OSPATH];
  Com_StartupVariable("codol_319IipsPath");
  Cvar_RegisterString("codol_319IipsPath", CODOL_DefaultIipsPath(), CVAR_INIT,
                      "3.19.26.22 client root holding IIPS\\IFS2.dll and "
                      "IIPS\\IIPSDownload\\ff_*.ifs / lf_*.ifs (Windows only)");
  Com_StartupVariable("codol_319CachePath");
  Cvar_RegisterString("codol_319CachePath",
                      CODOL_DefaultCachePath(cache_default,
                                             sizeof(cache_default)),
                      CVAR_INIT,
                      "Optional writable cache for on-demand .ff extraction "
                      "(Windows only)");
  Com_StartupVariable("codol_319ModelCachePath");
  Cvar_RegisterString(
      "codol_319ModelCachePath",
      CODOL_DefaultModelCachePath(mcache_default, sizeof(mcache_default)),
      CVAR_INIT,
      "Writable cache directory for on-demand decoded 3.19 "
      "streamed models from lf_*.ifs (Windows only)");
#endif
}

int V461_IfsIsConfigured(void) { return 0; }

uint64_t V461_IfsArchiveFingerprint(void) { return 0; }

int V461_IfsEnsureZone(const char *zone_name, char *out_path, size_t out_sz) {
  (void)zone_name;
  (void)out_path;
  (void)out_sz;
  return 0;
}

int V461_IfsReadZoneImage(const char *zone_name, uint8_t **out,
                          size_t *out_len) {
  (void)zone_name;
  if (out)
    *out = NULL;
  if (out_len)
    *out_len = 0;
  return 0;
}

int V461_IfsResolveZone(const char *zone_name, char *ifs_name, size_t ifs_sz,
                        char *inner_path, size_t inner_sz) {
  (void)zone_name;
  (void)ifs_name;
  (void)ifs_sz;
  (void)inner_path;
  (void)inner_sz;
  return 0;
}

int V461_IfsEnsureModel(const char *model_name, char *out_path, size_t out_sz) {
  (void)model_name;
  (void)out_path;
  (void)out_sz;
  return 0;
}

int V461_IfsReadModelImage(const char *model_name, uint8_t **out,
                           size_t *out_len) {
  (void)model_name;
  if (out)
    *out = NULL;
  if (out_len)
    *out_len = 0;
  return 0;
}

#endif
