/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* Clean-room per-map spatial priors (R1XOSP1) for r1xo-server bot AI. */

#include "r1xo_bot_spatial.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef R1XO_BOT_SPATIAL_STANDALONE
#include "codol_bot_nav.h"
#include "cmd.h"
#include "cvar.h"
#include "qcommon.h"
#endif

#define R1XO_PI 3.14159265358979323846f

/* On-disk R1XOSP1 header (32 bytes, little-endian). */
typedef struct {
  char magic[8];       /* "R1XOSP1\0" */
  uint32_t version;    /* 1 */
  uint32_t map_count;
  uint32_t flags;
  uint32_t total_size;
  uint32_t crc32;      /* IEEE CRC-32 over file[32..total_size) */
  uint32_t reserved;
} r1xo_sp_header_t;

/* On-disk directory entry (48 bytes). */
typedef struct {
  char mapname[32];
  uint32_t data_offset;
  uint16_t node_count;
  uint16_t hold_count;
  uint16_t preaim_count;
  uint16_t reserved[3];
} r1xo_sp_dirent_t;

static int sp_stricmp(const char *a, const char *b) {
  unsigned char ca, cb;
  if (!a || !b)
    return a == b ? 0 : (a ? 1 : -1);
  while (*a && *b) {
    ca = (unsigned char)*a++;
    cb = (unsigned char)*b++;
    if (ca >= 'A' && ca <= 'Z') ca = (unsigned char)(ca - 'A' + 'a');
    if (cb >= 'A' && cb <= 'Z') cb = (unsigned char)(cb - 'A' + 'a');
    if (ca != cb)
      return (int)ca - (int)cb;
  }
  return (int)(unsigned char)*a - (int)(unsigned char)*b;
}

uint32_t R1XO_BotSpatialCrc32(const void *data, size_t len) {
  const uint8_t *p = (const uint8_t *)data;
  uint32_t crc = 0xFFFFFFFFu;
  size_t i;
  int b;
  for (i = 0; i < len; ++i) {
    crc ^= (uint32_t)p[i];
    for (b = 0; b < 8; ++b) {
      crc = (crc & 1u) ? ((crc >> 1) ^ 0xEDB88320u) : (crc >> 1);
    }
  }
  return ~crc;
}

float R1XO_BotSpatialDifficultyWeight(int difficulty) {
  switch (difficulty) {
  case 0: return 0.0f;  /* recruit: natural roaming, no tactical pre-aim */
  case 1: return 0.35f; /* regular: light lane bias & occasional pre-aim */
  case 2: return 0.70f; /* hardened: active choke routing & corner pre-aim */
  default: return difficulty > 2 ? 1.0f : 0.0f; /* veteran: full tactical priors */
  }
}

static float sp_dist2(const float a[3], const float b[3]) {
  float dx = a[0] - b[0], dy = a[1] - b[1], dz = a[2] - b[2];
  return dx * dx + dy * dy + dz * dz;
}

static void sp_angles_between(const float from[3], const float to[3],
                              float *yaw, float *pitch) {
  float dx = to[0] - from[0];
  float dy = to[1] - from[1];
  float dz = to[2] - from[2];
  float horiz = sqrtf(dx * dx + dy * dy);
  if (horiz < 1e-3f)
    horiz = 1e-3f;
  *yaw = atan2f(dy, dx) * (180.0f / R1XO_PI);
  *pitch = -atan2f(dz, horiz) * (180.0f / R1XO_PI);
}

int R1XO_BotSpatialBuildFromPoints(const char *mapname,
                                   const float (*points)[3],
                                   const uint8_t *stances,
                                   uint32_t count,
                                   r1xo_spatial_map_t *out) {
  uint32_t i, j, stride, n_sel = 0;
  float min_x = 1e9f, max_x = -1e9f, min_y = 1e9f, max_y = -1e9f;
  float cx, cy, span2;
  float max_traffic = 1e-4f;

  if (!mapname || !mapname[0] || !points || count == 0 || !out)
    return 0;

  memset(out, 0, sizeof(*out));
  snprintf(out->mapname, sizeof(out->mapname), "%s", mapname);

  for (i = 0; i < count; ++i) {
    if (points[i][0] < min_x) min_x = points[i][0];
    if (points[i][0] > max_x) max_x = points[i][0];
    if (points[i][1] < min_y) min_y = points[i][1];
    if (points[i][1] > max_y) max_y = points[i][1];
  }
  cx = 0.5f * (min_x + max_x);
  cy = 0.5f * (min_y + max_y);
  span2 = (max_x - min_x) * (max_x - min_x) + (max_y - min_y) * (max_y - min_y);
  if (span2 < 256.0f * 256.0f)
    span2 = 256.0f * 256.0f;

  stride = count > R1XO_SPATIAL_MAX_NODES
               ? (count + R1XO_SPATIAL_MAX_NODES - 1u) / R1XO_SPATIAL_MAX_NODES
               : 1u;
  for (i = 0; i < count && n_sel < R1XO_SPATIAL_MAX_NODES; i += stride) {
    r1xo_spatial_node_t *nd = &out->nodes[n_sel++];
    float dx = points[i][0] - cx;
    float dy = points[i][1] - cy;
    float center_w = 1.0f - sqrtf((dx * dx + dy * dy) / span2);
    if (center_w < 0.1f)
      center_w = 0.1f;
    nd->pos[0] = points[i][0];
    nd->pos[1] = points[i][1];
    nd->pos[2] = points[i][2];
    nd->traffic = center_w;
    nd->cover = (stances && stances[i] == 1u) ? 0.75f : 0.25f;
    nd->flags = (stances && stances[i] == 1u) ? R1XO_SPATIAL_NODE_CROUCH : 0u;
  }
  out->node_count = n_sel;

  /* Estimate local lane density (neighbors in [96..420] units) and best
   * medium-range sightline toward a higher-traffic node (280..1100 units). */
  for (i = 0; i < n_sel; ++i) {
    uint32_t deg = 0;
    uint32_t close_cover = 0;
    int best_aim = -1;
    float best_aim_score = -1.0f;
    for (j = 0; j < n_sel; ++j) {
      float d2;
      if (i == j)
        continue;
      d2 = sp_dist2(out->nodes[i].pos, out->nodes[j].pos);
      if (d2 >= 96.0f * 96.0f && d2 <= 420.0f * 420.0f) {
        ++deg;
        if (out->nodes[j].flags & R1XO_SPATIAL_NODE_CROUCH)
          ++close_cover;
      }
      if (d2 >= 280.0f * 280.0f && d2 <= 1100.0f * 1100.0f &&
          fabsf(out->nodes[i].pos[2] - out->nodes[j].pos[2]) <= 160.0f) {
        float sc = out->nodes[j].traffic * (1.0f / (1.0f + sqrtf(d2) * 0.001f));
        if (sc > best_aim_score) {
          best_aim_score = sc;
          best_aim = (int)j;
        }
      }
    }
    out->nodes[i].traffic *= (1.0f + 0.15f * (float)(deg > 16u ? 16u : deg));
    if (close_cover > 0) {
      out->nodes[i].cover += 0.25f;
      if (out->nodes[i].cover > 1.0f)
        out->nodes[i].cover = 1.0f;
    }
    if (best_aim >= 0) {
      sp_angles_between(out->nodes[i].pos, out->nodes[best_aim].pos,
                        &out->nodes[i].preaim_yaw, &out->nodes[i].preaim_pitch);
    }
    if (out->nodes[i].traffic > max_traffic)
      max_traffic = out->nodes[i].traffic;
  }

  for (i = 0; i < n_sel; ++i) {
    out->nodes[i].traffic /= max_traffic;
    if (out->nodes[i].traffic >= 0.65f)
      out->nodes[i].flags |= R1XO_SPATIAL_NODE_CHOKE;
  }

  /* Select top spatially-separated power-position holds (min 240u apart). */
  for (i = 0; i < n_sel && out->hold_count < R1XO_SPATIAL_MAX_HOLDS; ++i) {
    float score = out->nodes[i].cover * 0.6f + out->nodes[i].traffic * 0.4f;
    uint32_t k;
    int too_close = 0;
    if (score < 0.55f)
      continue;
    for (k = 0; k < out->hold_count; ++k) {
      if (sp_dist2(out->nodes[i].pos, out->holds[k].pos) < 240.0f * 240.0f) {
        too_close = 1;
        break;
      }
    }
    if (!too_close) {
      r1xo_spatial_hold_t *h = &out->holds[out->hold_count++];
      memcpy(h->pos, out->nodes[i].pos, sizeof(h->pos));
      h->look_yaw = out->nodes[i].preaim_yaw;
      h->look_pitch = out->nodes[i].preaim_pitch;
      h->score = score;
      h->stance = (out->nodes[i].flags & R1XO_SPATIAL_NODE_CROUCH) ? 1u : 0u;
      out->nodes[i].flags |= R1XO_SPATIAL_NODE_ANCHOR;
    }
  }

  /* Select top spatially-separated corner pre-aim corridors (min 200u apart). */
  for (i = 0; i < n_sel && out->preaim_count < R1XO_SPATIAL_MAX_PREAIM; ++i) {
    uint32_t k;
    int too_close = 0;
    if (out->nodes[i].traffic < 0.50f)
      continue;
    for (k = 0; k < out->preaim_count; ++k) {
      if (sp_dist2(out->nodes[i].pos, out->preaims[k].pos) < 200.0f * 200.0f) {
        too_close = 1;
        break;
      }
    }
    if (!too_close) {
      r1xo_spatial_preaim_t *pa = &out->preaims[out->preaim_count++];
      memcpy(pa->pos, out->nodes[i].pos, sizeof(pa->pos));
      pa->yaw = out->nodes[i].preaim_yaw;
      pa->pitch = out->nodes[i].preaim_pitch;
      pa->weight = out->nodes[i].traffic;
    }
  }

  return 1;
}

int R1XO_BotSpatialSaveArchive(const char *path,
                               const r1xo_spatial_map_t *maps,
                               uint32_t map_count) {
  r1xo_sp_header_t hdr;
  r1xo_sp_dirent_t *dir;
  uint8_t *buf;
  size_t total, pos;
  uint32_t i;
  FILE *f;

  if (!path || !path[0] || !maps || map_count == 0 ||
      map_count > R1XO_SPATIAL_MAX_MAPS)
    return 0;

  total = sizeof(r1xo_sp_header_t) + (size_t)map_count * sizeof(r1xo_sp_dirent_t);
  for (i = 0; i < map_count; ++i) {
    if (maps[i].node_count > R1XO_SPATIAL_MAX_NODES ||
        maps[i].hold_count > R1XO_SPATIAL_MAX_HOLDS ||
        maps[i].preaim_count > R1XO_SPATIAL_MAX_PREAIM)
      return 0;
    total += (size_t)maps[i].node_count * sizeof(r1xo_spatial_node_t) +
             (size_t)maps[i].hold_count * sizeof(r1xo_spatial_hold_t) +
             (size_t)maps[i].preaim_count * sizeof(r1xo_spatial_preaim_t);
  }

  buf = (uint8_t *)calloc(1, total);
  if (!buf)
    return 0;

  dir = (r1xo_sp_dirent_t *)(buf + sizeof(r1xo_sp_header_t));
  pos = sizeof(r1xo_sp_header_t) + (size_t)map_count * sizeof(r1xo_sp_dirent_t);

  for (i = 0; i < map_count; ++i) {
    size_t nsz = (size_t)maps[i].node_count * sizeof(r1xo_spatial_node_t);
    size_t hsz = (size_t)maps[i].hold_count * sizeof(r1xo_spatial_hold_t);
    size_t psz = (size_t)maps[i].preaim_count * sizeof(r1xo_spatial_preaim_t);
    snprintf(dir[i].mapname, sizeof(dir[i].mapname), "%s", maps[i].mapname);
    dir[i].data_offset = (uint32_t)pos;
    dir[i].node_count = (uint16_t)maps[i].node_count;
    dir[i].hold_count = (uint16_t)maps[i].hold_count;
    dir[i].preaim_count = (uint16_t)maps[i].preaim_count;
    if (nsz) { memcpy(buf + pos, maps[i].nodes, nsz); pos += nsz; }
    if (hsz) { memcpy(buf + pos, maps[i].holds, hsz); pos += hsz; }
    if (psz) { memcpy(buf + pos, maps[i].preaims, psz); pos += psz; }
  }

  memset(&hdr, 0, sizeof(hdr));
  memcpy(hdr.magic, R1XO_SPATIAL_MAGIC, 7);
  hdr.version = R1XO_SPATIAL_VERSION;
  hdr.map_count = map_count;
  hdr.total_size = (uint32_t)total;
  hdr.crc32 = R1XO_BotSpatialCrc32(buf + sizeof(hdr), total - sizeof(hdr));
  memcpy(buf, &hdr, sizeof(hdr));

  f = fopen(path, "wb");
  if (!f) {
    free(buf);
    return 0;
  }
  if (fwrite(buf, 1, total, f) != total) {
    fclose(f);
    free(buf);
    return 0;
  }
  fclose(f);
  free(buf);
  return 1;
}

static uint8_t *sp_read_verified_file(const char *path, r1xo_sp_header_t *hdr_out) {
  FILE *f;
  long fsz;
  uint8_t *buf;
  r1xo_sp_header_t hdr;
  uint32_t calc_crc;

  f = fopen(path, "rb");
  if (!f)
    return NULL;
  if (fseek(f, 0, SEEK_END) != 0) { fclose(f); return NULL; }
  fsz = ftell(f);
  if (fsz < (long)sizeof(r1xo_sp_header_t) || fsz > 16 * 1024 * 1024) {
    fclose(f);
    return NULL;
  }
  rewind(f);
  buf = (uint8_t *)malloc((size_t)fsz);
  if (!buf) { fclose(f); return NULL; }
  if (fread(buf, 1, (size_t)fsz, f) != (size_t)fsz) {
    fclose(f);
    free(buf);
    return NULL;
  }
  fclose(f);

  memcpy(&hdr, buf, sizeof(hdr));
  if (memcmp(hdr.magic, R1XO_SPATIAL_MAGIC, 7) != 0 ||
      hdr.version != R1XO_SPATIAL_VERSION ||
      hdr.total_size != (uint32_t)fsz ||
      hdr.map_count == 0 || hdr.map_count > R1XO_SPATIAL_MAX_MAPS) {
    free(buf);
    return NULL;
  }
  calc_crc = R1XO_BotSpatialCrc32(buf + sizeof(hdr), (size_t)fsz - sizeof(hdr));
  if (calc_crc != hdr.crc32) {
    free(buf);
    return NULL;
  }
  *hdr_out = hdr;
  return buf;
}

int R1XO_BotSpatialLoadFromArchive(const char *path,
                                   const char *mapname,
                                   r1xo_spatial_map_t *out) {
  r1xo_sp_header_t hdr;
  uint8_t *buf;
  const r1xo_sp_dirent_t *dir;
  uint32_t i;

  if (!path || !path[0] || !mapname || !mapname[0] || !out)
    return 0;

  buf = sp_read_verified_file(path, &hdr);
  if (!buf)
    return 0;

  if (sizeof(hdr) + (size_t)hdr.map_count * sizeof(r1xo_sp_dirent_t) > hdr.total_size) {
    free(buf);
    return 0;
  }
  dir = (const r1xo_sp_dirent_t *)(buf + sizeof(hdr));

  for (i = 0; i < hdr.map_count; ++i) {
    char dname[33];
    memcpy(dname, dir[i].mapname, 32);
    dname[32] = '\0';
    if (sp_stricmp(dname, mapname) == 0) {
      size_t nsz = (size_t)dir[i].node_count * sizeof(r1xo_spatial_node_t);
      size_t hsz = (size_t)dir[i].hold_count * sizeof(r1xo_spatial_hold_t);
      size_t psz = (size_t)dir[i].preaim_count * sizeof(r1xo_spatial_preaim_t);
      size_t off = dir[i].data_offset;
      if (dir[i].node_count > R1XO_SPATIAL_MAX_NODES ||
          dir[i].hold_count > R1XO_SPATIAL_MAX_HOLDS ||
          dir[i].preaim_count > R1XO_SPATIAL_MAX_PREAIM ||
          off + nsz + hsz + psz > hdr.total_size) {
        free(buf);
        return 0;
      }
      memset(out, 0, sizeof(*out));
      memcpy(out->mapname, dir[i].mapname, sizeof(out->mapname) - 1);
      out->mapname[sizeof(out->mapname) - 1] = '\0';
      out->node_count = dir[i].node_count;
      out->hold_count = dir[i].hold_count;
      out->preaim_count = dir[i].preaim_count;
      if (nsz) { memcpy(out->nodes, buf + off, nsz); off += nsz; }
      if (hsz) { memcpy(out->holds, buf + off, hsz); off += hsz; }
      if (psz) { memcpy(out->preaims, buf + off, psz); }
      free(buf);
      return 1;
    }
  }

  free(buf);
  return 0;
}

int R1XO_BotSpatialUpsertArchive(const char *path,
                                 const r1xo_spatial_map_t *entry) {
  r1xo_sp_header_t hdr;
  uint8_t *buf;
  r1xo_spatial_map_t *all;
  uint32_t count = 0, i;
  int replaced = 0, ok;

  if (!path || !path[0] || !entry || !entry->mapname[0])
    return 0;

  all = (r1xo_spatial_map_t *)calloc(R1XO_SPATIAL_MAX_MAPS, sizeof(*all));
  if (!all)
    return 0;

  buf = sp_read_verified_file(path, &hdr);
  if (buf) {
    const r1xo_sp_dirent_t *dir = (const r1xo_sp_dirent_t *)(buf + sizeof(hdr));
    for (i = 0; i < hdr.map_count && count < R1XO_SPATIAL_MAX_MAPS; ++i) {
      char dname[33];
      memcpy(dname, dir[i].mapname, 32);
      dname[32] = '\0';
      if (sp_stricmp(dname, entry->mapname) == 0) {
        all[count++] = *entry;
        replaced = 1;
      } else {
        size_t nsz = (size_t)dir[i].node_count * sizeof(r1xo_spatial_node_t);
        size_t hsz = (size_t)dir[i].hold_count * sizeof(r1xo_spatial_hold_t);
        size_t psz = (size_t)dir[i].preaim_count * sizeof(r1xo_spatial_preaim_t);
        size_t off = dir[i].data_offset;
        if (off + nsz + hsz + psz <= hdr.total_size &&
            dir[i].node_count <= R1XO_SPATIAL_MAX_NODES &&
            dir[i].hold_count <= R1XO_SPATIAL_MAX_HOLDS &&
            dir[i].preaim_count <= R1XO_SPATIAL_MAX_PREAIM) {
          r1xo_spatial_map_t *dst = &all[count++];
          memcpy(dst->mapname, dir[i].mapname, sizeof(dst->mapname) - 1);
          dst->mapname[sizeof(dst->mapname) - 1] = '\0';
          dst->node_count = dir[i].node_count;
          dst->hold_count = dir[i].hold_count;
          dst->preaim_count = dir[i].preaim_count;
          if (nsz) { memcpy(dst->nodes, buf + off, nsz); off += nsz; }
          if (hsz) { memcpy(dst->holds, buf + off, hsz); off += hsz; }
          if (psz) { memcpy(dst->preaims, buf + off, psz); }
        }
      }
    }
    free(buf);
  }

  if (!replaced) {
    if (count >= R1XO_SPATIAL_MAX_MAPS) {
      free(all);
      return 0;
    }
    all[count++] = *entry;
  }

  ok = R1XO_BotSpatialSaveArchive(path, all, count);
  free(all);
  return ok;
}

int R1XO_BotSpatialPickGoalFromMap(const r1xo_spatial_map_t *map,
                                   const float origin[3],
                                   int difficulty,
                                   uint32_t rng_seed,
                                   float out_pos[3]) {
  float w = R1XO_BotSpatialDifficultyWeight(difficulty);
  uint32_t roll, i, best_idx = 0;
  int found = 0;
  float best_score = -1.0f;

  if (!map || !origin || !out_pos || map->node_count == 0 || w <= 0.0f)
    return 0;

  /* Scale probability of tactical goal selection by difficulty tier. */
  roll = (rng_seed * 1664525u + 1013904223u) >> 16;
  if (((float)(roll & 0xFFFFu) / 65535.0f) > w)
    return 0;

  /* Sample 16 candidates and pick the highest-traffic reachable-range node. */
  for (i = 0; i < 16u; ++i) {
    uint32_t idx;
    float d2, sc;
    rng_seed = rng_seed * 1664525u + 1013904223u;
    idx = (rng_seed >> 16) % map->node_count;
    d2 = sp_dist2(origin, map->nodes[idx].pos);
    if (d2 < 384.0f * 384.0f || d2 > 2600.0f * 2600.0f)
      continue;
    sc = map->nodes[idx].traffic * (0.5f + 0.5f * w);
    if (map->nodes[idx].flags & R1XO_SPATIAL_NODE_CHOKE)
      sc += 0.25f * w;
    if (!found || sc > best_score) {
      best_score = sc;
      best_idx = idx;
      found = 1;
    }
  }
  if (!found)
    return 0;
  memcpy(out_pos, map->nodes[best_idx].pos, 12);
  return 1;
}

int R1XO_BotSpatialPreaimFromMap(const r1xo_spatial_map_t *map,
                                 const float origin[3],
                                 float view_height,
                                 int difficulty,
                                 float out_target[3]) {
  float w = R1XO_BotSpatialDifficultyWeight(difficulty);
  uint32_t i;
  int best = -1;
  float best_d2 = 220.0f * 220.0f;

  if (!map || !origin || !out_target || map->preaim_count == 0 || w <= 0.0f)
    return 0;

  for (i = 0; i < map->preaim_count; ++i) {
    float d2 = sp_dist2(origin, map->preaims[i].pos);
    if (d2 < best_d2 && fabsf(origin[2] - map->preaims[i].pos[2]) <= 96.0f) {
      best_d2 = d2;
      best = (int)i;
    }
  }
  if (best < 0)
    return 0;

  {
    float yaw_rad = map->preaims[best].yaw * (R1XO_PI / 180.0f);
    float pitch_rad = -map->preaims[best].pitch * (R1XO_PI / 180.0f);
    float dist = 320.0f + 160.0f * w;
    float cp = cosf(pitch_rad);
    out_target[0] = origin[0] + cosf(yaw_rad) * cp * dist;
    out_target[1] = origin[1] + sinf(yaw_rad) * cp * dist;
    out_target[2] = origin[2] + view_height + sinf(pitch_rad) * dist;
  }
  return 1;
}

float R1XO_BotSpatialHoldBonusFromMap(const r1xo_spatial_map_t *map,
                                      const float pos[3],
                                      int difficulty) {
  float w = R1XO_BotSpatialDifficultyWeight(difficulty);
  uint32_t i;
  float best = 0.0f;
  if (!map || !pos || map->hold_count == 0 || w <= 0.0f)
    return 0.0f;
  for (i = 0; i < map->hold_count; ++i) {
    float d2 = sp_dist2(pos, map->holds[i].pos);
    if (d2 <= 160.0f * 160.0f) {
      float b = map->holds[i].score * 120.0f * w;
      if (b > best)
        best = b;
    }
  }
  return best;
}

#ifndef R1XO_BOT_SPATIAL_STANDALONE

static r1xo_spatial_map_t g_spatial_map;
static int g_spatial_loaded;
static cvar_t *g_spatial_mode;
static cvar_t *g_spatial_path;

static void spatial_dump_cmd_f(void) {
  const char *out_path = NULL;
  char fallback[256];
  if (!g_spatial_loaded || !g_spatial_map.mapname[0]) {
    Com_Printf(CON_CHANNEL_AI, "r1xo_botSpatialDump: no spatial map loaded\n");
    return;
  }
  if (Cmd_Argc() >= 2 && Cmd_Argv(1)[0]) {
    out_path = Cmd_Argv(1);
  } else if (g_spatial_path && g_spatial_path->string && g_spatial_path->string[0]) {
    out_path = g_spatial_path->string;
  } else {
    snprintf(fallback, sizeof(fallback), "data/bot_ai/r1xo_map_spatial_priors.bin");
    out_path = fallback;
  }
  if (R1XO_BotSpatialUpsertArchive(out_path, &g_spatial_map)) {
    Com_Printf(CON_CHANNEL_AI,
               "r1xo_botSpatialDump: saved '%s' (%u nodes, %u holds, %u preaims) -> %s\n",
               g_spatial_map.mapname, g_spatial_map.node_count,
               g_spatial_map.hold_count, g_spatial_map.preaim_count, out_path);
  } else {
    Com_Printf(CON_CHANNEL_AI,
               "r1xo_botSpatialDump: failed writing %s\n", out_path);
  }
}

void R1XO_BotSpatialRegister(void) {
  g_spatial_mode = Cvar_RegisterInt(
      "r1xo_botSpatialMode", 1, 0, 1, 0,
      "Enable clean-room per-map spatial priors for bot AI (0=off, 1=on)");
  g_spatial_path = Cvar_RegisterString(
      "r1xo_botSpatialPath", "data/bot_ai/r1xo_map_spatial_priors.bin", 0,
      "Path to r1xo_map_spatial_priors.bin (R1XOSP1 multi-map archive)");
  Cmd_AddCommand("r1xo_botSpatialDump", spatial_dump_cmd_f);
}

void R1XO_BotSpatialReset(void) {
  memset(&g_spatial_map, 0, sizeof(g_spatial_map));
  g_spatial_loaded = 0;
}

int R1XO_BotSpatialLoadForMap(const char *mapname) {
  const char *candidates[4];
  char base_buf[256];
  int i, ncand = 0;
  cvar_t *bp;

  R1XO_BotSpatialReset();
  if (!mapname || !mapname[0])
    return 0;

  if (g_spatial_path && g_spatial_path->string && g_spatial_path->string[0])
    candidates[ncand++] = g_spatial_path->string;
  candidates[ncand++] = "data/bot_ai/r1xo_map_spatial_priors.bin";
  candidates[ncand++] = "bot_ai/r1xo_map_spatial_priors.bin";
  bp = Cvar_FindVar("fs_basepath");
  if (bp && bp->string && bp->string[0]) {
    snprintf(base_buf, sizeof(base_buf), "%s/bot_ai/r1xo_map_spatial_priors.bin",
             bp->string);
    candidates[ncand++] = base_buf;
  }

  for (i = 0; i < ncand; ++i) {
    if (R1XO_BotSpatialLoadFromArchive(candidates[i], mapname, &g_spatial_map)) {
      g_spatial_loaded = 1;
      Com_Printf(CON_CHANNEL_AI,
                 "r1xo bot spatial: loaded '%s' from %s (%u nodes, %u holds, %u preaims)\n",
                 mapname, candidates[i], g_spatial_map.node_count,
                 g_spatial_map.hold_count, g_spatial_map.preaim_count);
      return 1;
    }
  }

  /* Clean-room fallback: compute directly from the active waypoint graph. */
  {
    int nav_n = CODOL_BotNavCount();
    if (nav_n > 0) {
      float (*pts)[3] = (float (*)[3])malloc((size_t)nav_n * sizeof(*pts));
      uint8_t *st = (uint8_t *)malloc((size_t)nav_n);
      if (pts && st) {
        int k;
        for (k = 0; k < nav_n; ++k) {
          const float *p = CODOL_BotNavPoint(k);
          pts[k][0] = p[0];
          pts[k][1] = p[1];
          pts[k][2] = p[2];
          st[k] = (CODOL_BotNavStance(k) == CODOL_BOT_CROUCH) ? 1u : 0u;
        }
        if (R1XO_BotSpatialBuildFromPoints(mapname, pts, st, (uint32_t)nav_n,
                                           &g_spatial_map)) {
          g_spatial_loaded = 1;
          Com_Printf(CON_CHANNEL_AI,
                     "r1xo bot spatial: built '%s' from %d nav nodes (%u nodes, %u holds, %u preaims)\n",
                     mapname, nav_n, g_spatial_map.node_count,
                     g_spatial_map.hold_count, g_spatial_map.preaim_count);
        }
      }
      free(pts);
      free(st);
    }
  }
  return g_spatial_loaded;
}

int R1XO_BotSpatialPickGoal(const float origin[3], int difficulty,
                            uint32_t rng_seed, float out_pos[3]) {
  if (!g_spatial_loaded || (g_spatial_mode && !g_spatial_mode->integer))
    return 0;
  return R1XO_BotSpatialPickGoalFromMap(&g_spatial_map, origin, difficulty,
                                        rng_seed, out_pos);
}

int R1XO_BotSpatialPreaimTarget(const float origin[3], float view_height,
                                int difficulty, float out_target[3]) {
  if (!g_spatial_loaded || (g_spatial_mode && !g_spatial_mode->integer))
    return 0;
  return R1XO_BotSpatialPreaimFromMap(&g_spatial_map, origin, view_height,
                                      difficulty, out_target);
}

float R1XO_BotSpatialHoldBonus(const float pos[3], int difficulty) {
  if (!g_spatial_loaded || (g_spatial_mode && !g_spatial_mode->integer))
    return 0.0f;
  return R1XO_BotSpatialHoldBonusFromMap(&g_spatial_map, pos, difficulty);
}

#endif /* !R1XO_BOT_SPATIAL_STANDALONE */
