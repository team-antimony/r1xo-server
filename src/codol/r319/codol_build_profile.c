/* Modern CoDOL build-profile table.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_build_profile.h"
#include <string.h>

static const codol_build_profile_t profiles[] = {
    {
        "3.19.26.22", /* id */
        1649370u,     /* build_number */
        461u,         /* fastfile_version */
        8787u,        /* cs_count */
        5960u,        /* cs_weapon_base */
        7796u,        /* cs_weapon_count */
        4769u,        /* cs_menu_base */
        64u,          /* cs_menu_slots */
        1,            /* dtls_modern */
        1,            /* direct_native_weapons */
        1,            /* uses_gvoice */
    },
};

static const codol_build_profile_t *active_profile = &profiles[0];

const codol_build_profile_t *CODOL_ActiveBuildProfile(void) {
  return active_profile;
}

int CODOL_SelectBuildProfile(const char *id) {
  unsigned i;
  if (!id || !*id)
    return 0;
  for (i = 0; i < sizeof(profiles) / sizeof(profiles[0]); ++i) {
    if (!strcmp(profiles[i].id, id)) {
      active_profile = &profiles[i];
      return 1;
    }
  }
  return 0;
}
