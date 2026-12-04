/* Differential test for L4 native v461_tables:
 * 1. Verifies 0 diffs across all 751 rows of r1-mod_player_anims319.tsv.
 * 2. Verifies 0 diffs across all 84 operators & customization item lists of
 * r1-mod_chars319.tsv.
 * 3. Verifies 3.19 mp/playerdata.def (type 39) class layout leaves & swordWpn.
 * 4. Classifies the mp/coMarketplaceItems.csv catalogue (type 37 StringTable)
 * against the native MarketplaceData (type 45) records: exact id+name, id
 * remap, absent name. The two are different assets with different id spaces, so
 * only the exact-match floor is asserted. SPDX-License-Identifier:
 * AGPL-3.0-or-later */
#include "v461_attach.h"
#include "v461_ncs.h"
#include "v461_tables.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

typedef struct cvar_s cvar_t;
cvar_t *Cvar_FindVar(const char *name) {
  (void)name;
  return NULL;
}

static int test_player_anims(const char *path) {
  FILE *f = fopen(path, "rb");
  char line[512];
  int checked = 0, errs = 0;

  if (!f) {
    printf("SKIP player_anims319.tsv (missing %s)\n", path);
    return 0;
  }
  while (fgets(line, sizeof(line), f)) {
    char *tab = strchr(line, '\t'), *end;
    unsigned idx;
    const char *nat;
    if (!tab)
      continue;
    *tab++ = 0;
    end = strpbrk(tab, "\r\n");
    if (end)
      *end = 0;
    idx = (unsigned)strtoul(line, NULL, 10);
    nat = V461_TablesPlayerAnimName(idx);
    if (!nat || strcmp(nat, tab) != 0) {
      if (errs < 15)
        printf("ANIM DIFF [%u] oracle='%s' native='%s'\n", idx, tab,
               nat ? nat : "(null)");
      ++errs;
    }
    ++checked;
  }
  fclose(f);
  if ((int)V461_TablesPlayerAnimCount() != checked) {
    printf("ANIM COUNT DIFF oracle=%d native=%u\n", checked,
           V461_TablesPlayerAnimCount());
    ++errs;
  }
  printf("%s player_anims319 (%d rows checked, errs=%d)\n",
         errs ? "FAIL" : "PASS", checked, errs);
  return errs ? 1 : 0;
}

static int test_chars(const char *path) {
  FILE *f = fopen(path, "rb");
  char *line;
  int checked = 0, errs = 0;

  if (!f) {
    printf("SKIP chars319.tsv (missing %s)\n", path);
    return 0;
  }
  line = (char *)malloc(16384u);
  if (!line) {
    fclose(f);
    return 1;
  }
  while (fgets(line, 16384, f)) {
    char *t1 = strchr(line, '\t'), *t2, *t3;
    unsigned oid, ocnt, nid = 0, ncnt = 0, k;
    const uint16_t *nitems = NULL;
    const char *nname = NULL;
    int ngender = -1;

    if (!t1)
      continue;
    *t1++ = 0;
    t2 = strchr(t1, '\t');
    if (!t2)
      continue;
    *t2++ = 0;
    t3 = strchr(t2, '\t');
    if (t3)
      *t3 = 0;

    oid = (unsigned)strtoul(line, NULL, 10);
    ocnt = (unsigned)strtoul(t1, NULL, 10);

    if (!V461_TablesOperatorAt((unsigned)checked, &nid, &nname, &nitems, &ncnt,
                               &ngender)) {
      printf("CHAR DIFF missing row %d (oracle id=%u)\n", checked, oid);
      ++errs;
      break;
    }
    if (nid != oid || ncnt != ocnt) {
      if (errs < 10)
        printf("CHAR DIFF row=%d oracle=(id=%u,cnt=%u) native=(id=%u,cnt=%u)\n",
               checked, oid, ocnt, nid, ncnt);
      ++errs;
    } else {
      const char *p = t2;
      for (k = 0; k < ocnt; ++k) {
        char *endp = NULL;
        unsigned v = (unsigned)strtoul(p, &endp, 10);
        if (!nitems || nitems[k] != v) {
          if (errs < 10)
            printf("CHAR ITEM DIFF id=%u [%u] oracle=%u native=%u\n", oid, k, v,
                   nitems ? nitems[k] : 0u);
          ++errs;
          break;
        }
        p = (endp && *endp == ',') ? endp + 1 : endp;
      }
    }
    ++checked;
  }
  free(line);
  fclose(f);
  if ((int)V461_TablesOperatorCount() != checked) {
    printf("CHAR COUNT DIFF oracle=%d native=%u\n", checked,
           V461_TablesOperatorCount());
    ++errs;
  }
  printf("%s chars319 (%d operators checked, errs=%d)\n",
         errs ? "FAIL" : "PASS", checked, errs);
  return errs ? 1 : 0;
}

static int test_class_schema(void) {
  unsigned cnt = V461_TablesClassLeafCount(), i;
  int has_cur_char = 0, has_pbase0 = 0, has_sword0 = 0, has_wcard0 = 0,
      has_ldbl0 = 0;

  if (cnt < 2000u) {
    printf("FAIL class_schema: only %u leaves\n", cnt);
    return 1;
  }
  for (i = 0; i < cnt; ++i) {
    const v461_class_leaf_t *lf = V461_TablesClassLeafAt(i);
    if (!lf)
      continue;
    if (lf->klass == -1 && strcmp(lf->field, "currentCharacterIndex") == 0)
      has_cur_char = 1;
    if (lf->klass == 0 && strcmp(lf->field, "primaryBase") == 0)
      has_pbase0 = 1;
    if (lf->klass == 0 && strcmp(lf->field, "swordWpn") == 0 &&
        lf->offset == 15159)
      has_sword0 = 1;
    if (lf->klass == 0 && strcmp(lf->field, "wildcards") == 0 && lf->index == 0)
      has_wcard0 = 1;
    if (lf->klass == 0 && strcmp(lf->field, "lethalDoubleAmmo") == 0 &&
        lf->bit >= 0)
      has_ldbl0 = 1;
  }
  if (!has_cur_char || !has_pbase0 || !has_sword0 || !has_wcard0 ||
      !has_ldbl0) {
    printf(
        "FAIL class_schema flags: cur=%d pbase=%d sword=%d wcard=%d ldbl=%d\n",
        has_cur_char, has_pbase0, has_sword0, has_wcard0, has_ldbl0);
    return 1;
  }
  printf("PASS class_schema (%u leaves, swordWpn[0]=15159, splash rows=%d)\n",
         cnt, V461_TablesSplashRow("headshot") >= 0 ? 1 : 0);
  return 0;
}

/* The dump is the client's mp/coMarketplaceItems.csv StringTable (type 37);
 * V461_TablesMarketItem* is the runtime MarketplaceData (type 45). They are
 * different assets in different id spaces: type 45 maps 39,324 ids onto 21,740
 * records (many ids alias one record, e.g. type95_mp at 2199/3007/.../10000),
 * while the catalogue lists 20,208 rows. Measured 2026-12-04 on the retail
 * zones: 19,365 rows agree on id+name, 605 keep the name under another id
 * (mostly block-60 catalogue ids pointing at the base id), and 238 names are
 * absent from the type-45 records (208 of them wat). Id equality is therefore
 * not an oracle; classify the three cases and use the exact-match floor as the
 * regression guard. */
static int market_gameplay_type(const char *ty) {
  return ty && (!strcmp(ty, "wea") || !strcmp(ty, "wat") ||
                !strcmp(ty, "equ") || !strcmp(ty, "kis") || !strcmp(ty, "per"));
}

static int test_market(const char *path) {
  FILE *f = fopen(path, "rb");
  char line[1024];
  int checked = 0, exact = 0, remap = 0, absent = 0, absent_other = 0,
      printed = 0;
  unsigned mcnt = V461_TablesMarketItemCount(), mi;
  if (!f) {
    printf("SKIP market (missing %s)\n", path);
    return 0;
  }
  while (fgets(line, sizeof(line), f)) {
    char *end, *name, *comma;
    long id = strtol(line, &end, 10);
    int found = 0;
    if (end == line || *end != ',' || id <= 0)
      continue;
    name = end + 1;
    comma = strchr(name, ',');
    if (!comma || comma == name)
      continue;
    *comma = 0;
    for (mi = 0; mi < mcnt && !found; ++mi) {
      int nid = 0;
      const char *nm = NULL;
      unsigned char cat = 0xFF;
      char grp[8];
      if (V461_TablesMarketItemAt(mi, &nid, &nm, &cat, grp) && nid == id &&
          nm && !strcasecmp(nm, name))
        found = 1;
    }
    if (found) {
      ++exact;
    } else {
      char *ty = comma + 1, *e2 = strchr(ty, ',');
      unsigned k;
      int alt = 0;
      if (e2)
        *e2 = 0;
      for (k = 0; k < mcnt && !alt; ++k) {
        int n2 = 0;
        const char *m2 = NULL;
        unsigned char c2 = 0xFF;
        char g2[8];
        if (V461_TablesMarketItemAt(k, &n2, &m2, &c2, g2) && m2 &&
            !strcasecmp(m2, name))
          alt = n2;
      }
      if (alt > 0) {
        ++remap;
      } else if (market_gameplay_type(ty)) {
        if (printed++ < 20)
          printf("MARKET ABSENT id=%ld %s type=%s\n", id, name, ty);
        ++absent;
      } else {
        ++absent_other;
      }
    }
    ++checked;
  }
  fclose(f);
  printf("%s market (%d rows: exact=%d id-remap=%d absent=%d "
         "absent-other-type=%d; native ids=%u)\n",
         (exact < 19000 || absent > 250) ? "FAIL" : "PASS", checked, exact,
         remap, absent, absent_other, mcnt);
  return (exact < 19000 || absent > 250) ? 1 : 0;
}

int main(void) {
  v461_ncs_paths_t paths = {
      "D:/r1xo-dev/r1xo-server/server/data/cache/zones",
      "D:/r1xo-dev/r1xo-server/server/data/cache/zones;d:/r1-server-319/data/"
      "cache/zones;D:/r1-mod/private/zones319_ifs",
      "D:/CODOL_v3.19.26.22/usermaps",
      "D:/CODOL_v3.19.26.22/codoMP_client_shipRetail.exe"};
  int rc = 0;

  if (!V461_TablesBuildFromPaths(&paths)) {
    printf("FAIL V461_TablesBuildFromPaths\n");
    return 1;
  }
  rc |= test_player_anims("D:/CODOL_v3.19.26.22/r1-mod_player_anims319.tsv");
  rc |= test_chars("D:/CODOL_v3.19.26.22/r1-mod_chars319.tsv");
  rc |= test_class_schema();
  rc |= test_market("D:/r1-mod/private/data/mp_coMarketplaceItems319.csv");
  return rc;
}
