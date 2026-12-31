/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* Clean-room per-map spatial priors (R1XOSP1) for r1xo-server bot AI.
 *
 * Precomputed or on-the-fly tactical priors derived solely from the server's
 * own waypoint/nav graph:
 *   - Tactical choke / lane nodes (traffic & cover scores)
 *   - Power-position hold anchors (crouch/stand defensive spots)
 *   - Corner pre-aim sightlines (yaw/pitch toward high-traffic lanes)
 *
 * Supports loading a compact CRC-32-verified multi-map binary
 * (data/bot_ai/r1xo_map_spatial_priors.bin, ~10-15 KB/map) for server
 * distribution zips, with automatic in-memory computation fallback on any
 * map not present in the file. */
#ifndef R1XO_BOT_SPATIAL_H
#define R1XO_BOT_SPATIAL_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define R1XO_SPATIAL_MAGIC "R1XOSP1"
#define R1XO_SPATIAL_VERSION 1u
#define R1XO_SPATIAL_MAX_MAPS 128u
#define R1XO_SPATIAL_MAX_NODES 384u
#define R1XO_SPATIAL_MAX_HOLDS 36u
#define R1XO_SPATIAL_MAX_PREAIM 48u

#define R1XO_SPATIAL_NODE_CHOKE  0x01u
#define R1XO_SPATIAL_NODE_CROUCH 0x02u
#define R1XO_SPATIAL_NODE_ANCHOR 0x04u

typedef struct {
  float pos[3];
  float traffic;     /* 0..1 normalized lane/choke traffic weight */
  float cover;       /* 0..1 local cover/stance score */
  float preaim_yaw;  /* degrees */
  float preaim_pitch;/* degrees */
  uint32_t flags;
} r1xo_spatial_node_t;

typedef struct {
  float pos[3];
  float look_yaw;
  float look_pitch;
  float score;
  uint32_t stance;   /* 0=stand, 1=crouch */
} r1xo_spatial_hold_t;

typedef struct {
  float pos[3];
  float yaw;
  float pitch;
  float weight;
} r1xo_spatial_preaim_t;

typedef struct {
  char mapname[32];
  uint32_t node_count;
  uint32_t hold_count;
  uint32_t preaim_count;
  r1xo_spatial_node_t nodes[R1XO_SPATIAL_MAX_NODES];
  r1xo_spatial_hold_t holds[R1XO_SPATIAL_MAX_HOLDS];
  r1xo_spatial_preaim_t preaims[R1XO_SPATIAL_MAX_PREAIM];
} r1xo_spatial_map_t;

/* Pure portable helpers (used both by server runtime and standalone unit tests). */
uint32_t R1XO_BotSpatialCrc32(const void *data, size_t len);
float R1XO_BotSpatialDifficultyWeight(int difficulty);

/* Build clean-room spatial priors directly from a set of 3D nav points and
 * stance flags (0=stand, 1=crouch). Runs in O(N*K) with bounded sampling so
 * even 2,048-node maps compute in a few milliseconds. */
int R1XO_BotSpatialBuildFromPoints(const char *mapname,
                                   const float (*points)[3],
                                   const uint8_t *stances,
                                   uint32_t count,
                                   r1xo_spatial_map_t *out);

/* Serialize/deserialize a multi-map R1XOSP1 binary archive with CRC-32 check. */
int R1XO_BotSpatialSaveArchive(const char *path,
                               const r1xo_spatial_map_t *maps,
                               uint32_t map_count);
int R1XO_BotSpatialLoadFromArchive(const char *path,
                                   const char *mapname,
                                   r1xo_spatial_map_t *out);
int R1XO_BotSpatialUpsertArchive(const char *path,
                                 const r1xo_spatial_map_t *entry);

/* Query functions operating on an active spatial map (pure, testable). */
int R1XO_BotSpatialPickGoalFromMap(const r1xo_spatial_map_t *map,
                                   const float origin[3],
                                   int difficulty,
                                   uint32_t rng_seed,
                                   float out_pos[3]);
int R1XO_BotSpatialPreaimFromMap(const r1xo_spatial_map_t *map,
                                 const float origin[3],
                                 float view_height,
                                 int difficulty,
                                 float out_target[3]);
float R1XO_BotSpatialHoldBonusFromMap(const r1xo_spatial_map_t *map,
                                      const float pos[3],
                                      int difficulty);

#ifndef R1XO_BOT_SPATIAL_STANDALONE
/* Server runtime integration (uses cvars + CODOL_BotNav*). */
void R1XO_BotSpatialRegister(void);
void R1XO_BotSpatialReset(void);
int R1XO_BotSpatialLoadForMap(const char *mapname);
int R1XO_BotSpatialPickGoal(const float origin[3], int difficulty,
                            uint32_t rng_seed, float out_pos[3]);
int R1XO_BotSpatialPreaimTarget(const float origin[3], float view_height,
                                int difficulty, float out_target[3]);
float R1XO_BotSpatialHoldBonus(const float pos[3], int difficulty);
#endif

#ifdef __cplusplus
}
#endif

#endif /* R1XO_BOT_SPATIAL_H */
