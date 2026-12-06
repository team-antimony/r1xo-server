/* Modern CoDOL build-profile descriptor (3.19.26.22 primary, parameterized
 * for targeting slightly older modern CoDOL builds without 1.1.1.13 C1 baggage).
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_BUILD_PROFILE_H
#define CODOL_BUILD_PROFILE_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
  const char *id;            /* e.g. "3.19.26.22" */
  uint32_t build_number;     /* e.g. 1649370 */
  uint32_t fastfile_version; /* e.g. 461 (v461) */
  uint32_t cs_count;         /* 8787 on 3.19.26.22 */
  uint32_t cs_weapon_base;   /* 5960 on 3.19.26.22 */
  uint32_t cs_weapon_count;  /* 7796 on 3.19.26.22 */
  uint32_t cs_menu_base;     /* 4769 on 3.19.26.22 */
  uint32_t cs_menu_slots;    /* 64 on 3.19.26.22 */
  int dtls_modern;           /* 1 = SHA1/AES-128-CTR modern DTLS */
  int direct_native_weapons; /* 1 = engine <-> build weapon IDs directly */
  int uses_gvoice;           /* 1 = Tencent GVoice (no IW3 OOB 'v' packets) */
} codol_build_profile_t;

const codol_build_profile_t *CODOL_ActiveBuildProfile(void);
int CODOL_SelectBuildProfile(const char *id);

#ifdef __cplusplus
}
#endif
#endif
