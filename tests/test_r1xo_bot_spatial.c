/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* Standalone portable unit tests for clean-room R1XOSP1 bot spatial priors. */

#define R1XO_BOT_SPATIAL_STANDALONE 1
#include "r1xo_bot_spatial.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int g_fails;

#define CHECK(cond, msg)                                                       \
  do {                                                                         \
    if (!(cond)) {                                                             \
      fprintf(stderr, "FAIL: %s (line %d)\n", (msg), __LINE__);                \
      ++g_fails;                                                               \
    }                                                                          \
  } while (0)

int main(void) {
  float pts[120][3];
  uint8_t stances[120];
  r1xo_spatial_map_t built, loaded, m2;
  const char *tmp = "obj/codol319/test_r1xo_spatial_tmp.bin";
  int i;

  /* 1. Synthesize a 120-node cross-lane map graph (central choke + crouch cover). */
  for (i = 0; i < 120; ++i) {
    int gx = i % 12;
    int gy = i / 12;
    pts[i][0] = (float)(gx * 160 - 880);
    pts[i][1] = (float)(gy * 160 - 720);
    pts[i][2] = 0.0f;
    stances[i] = ((gx == 5 || gx == 6) && (gy >= 3 && gy <= 6)) ? 1u : 0u;
  }

  CHECK(R1XO_BotSpatialBuildFromPoints("mp_test_spatial", pts, stances, 120, &built),
        "build from 120 synthetic points");
  CHECK(built.node_count == 120, "all 120 nodes retained");
  CHECK(built.hold_count > 0, "at least one crouch/cover power hold discovered");
  CHECK(built.preaim_count > 0, "at least one corner pre-aim sightline discovered");

  /* 2. Verify R1XOSP1 multi-map archive save, load, and upsert. */
  CHECK(R1XO_BotSpatialSaveArchive(tmp, &built, 1), "save R1XOSP1 archive");
  CHECK(R1XO_BotSpatialLoadFromArchive(tmp, "mp_test_spatial", &loaded),
        "load R1XOSP1 archive");
  CHECK(loaded.node_count == built.node_count &&
            loaded.hold_count == built.hold_count &&
            loaded.preaim_count == built.preaim_count,
        "round-trip counts match");
  CHECK(memcmp(loaded.nodes, built.nodes,
               loaded.node_count * sizeof(r1xo_spatial_node_t)) == 0,
        "round-trip node bytes exact");

  CHECK(R1XO_BotSpatialBuildFromPoints("mp_test_second", pts, stances, 60, &m2),
        "build second map");
  CHECK(R1XO_BotSpatialUpsertArchive(tmp, &m2), "upsert second map into archive");
  CHECK(R1XO_BotSpatialLoadFromArchive(tmp, "mp_test_spatial", &loaded),
        "first map still loadable after upsert");
  CHECK(R1XO_BotSpatialLoadFromArchive(tmp, "mp_test_second", &loaded) &&
            loaded.node_count == 60,
        "second map loadable after upsert");
  CHECK(!R1XO_BotSpatialLoadFromArchive(tmp, "mp_nonexistent", &loaded),
        "missing map returns 0");

  /* 3. Verify CRC-32 tamper detection. */
  {
    FILE *f = fopen(tmp, "r+b");
    CHECK(f != NULL, "reopen archive for tamper check");
    if (f) {
      uint8_t b = 0;
      fseek(f, 40, SEEK_SET);
      if (fread(&b, 1, 1, f) == 1) {
        b ^= 0xFFu;
        fseek(f, 40, SEEK_SET);
        fwrite(&b, 1, 1, f);
      }
      fclose(f);
    }
    CHECK(!R1XO_BotSpatialLoadFromArchive(tmp, "mp_test_spatial", &loaded),
          "corrupted CRC-32 archive rejected");
    remove(tmp);
  }

  /* 4. Verify per-difficulty scaling (recruit=0 < regular < hardened < veteran). */
  CHECK(R1XO_BotSpatialDifficultyWeight(0) == 0.0f, "recruit weight == 0");
  CHECK(R1XO_BotSpatialDifficultyWeight(1) > 0.0f &&
            R1XO_BotSpatialDifficultyWeight(1) < R1XO_BotSpatialDifficultyWeight(2),
        "regular < hardened");
  CHECK(R1XO_BotSpatialDifficultyWeight(2) < R1XO_BotSpatialDifficultyWeight(3),
        "hardened < veteran");

  {
    float origin[3] = {-800.0f, -640.0f, 0.0f};
    float goal[3], target[3];
    int rec_hits = 0, vet_hits = 0;
    for (i = 0; i < 64; ++i) {
      if (R1XO_BotSpatialPickGoalFromMap(&built, origin, 0, (uint32_t)(i + 1), goal))
        ++rec_hits;
      if (R1XO_BotSpatialPickGoalFromMap(&built, origin, 3, (uint32_t)(i + 1), goal))
        ++vet_hits;
    }
    CHECK(rec_hits == 0, "recruit never uses tactical spatial goal override");
    CHECK(vet_hits == 64, "veteran always selects tactical spatial goal");

    CHECK(!R1XO_BotSpatialPreaimFromMap(&built, built.preaims[0].pos, 60.0f, 0, target),
          "recruit disables spatial pre-aim");
    CHECK(R1XO_BotSpatialPreaimFromMap(&built, built.preaims[0].pos, 60.0f, 3, target),
          "veteran computes spatial pre-aim target");
    CHECK(R1XO_BotSpatialHoldBonusFromMap(&built, built.holds[0].pos, 0) == 0.0f,
          "recruit hold bonus == 0");
    CHECK(R1XO_BotSpatialHoldBonusFromMap(&built, built.holds[0].pos, 3) >
              R1XO_BotSpatialHoldBonusFromMap(&built, built.holds[0].pos, 1),
          "veteran hold bonus > regular hold bonus");
  }

  if (g_fails) {
    fprintf(stderr, "test_r1xo_bot_spatial: %d FAILURE(s)\n", g_fails);
    return 1;
  }
  printf("PASS: test_r1xo_bot_spatial (R1XOSP1 build, CRC-32, upsert, difficulty scaling)\n");
  return 0;
}
