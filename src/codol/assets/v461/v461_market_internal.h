/* Internal shared MarketplaceData (type 45) cache between v461_attach.c and v461_tables.c.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef V461_MARKET_INTERNAL_H
#define V461_MARKET_INTERNAL_H

#include "v461_types.h"
#include "v461_ncs.h"

typedef struct {
    uint16_t    id;
    uint16_t    sub_index;
    uint8_t     b4;
    uint8_t     category;
    uint16_t    flags;
    const char *name;
    const char *icon;
} v461_mkt_item_entry_t;

typedef struct {
    uint16_t        id;
    const char     *name;
    uint32_t        item_count;
    const uint16_t *items;
    uint16_t        defaults[11];
} v461_mkt_operator_t;

int V461_MarketEnsureLoaded(const v461_ncs_paths_t *paths);
unsigned V461_MarketItemCount(void);
const v461_mkt_item_entry_t *V461_MarketItems(void);
const v461_mkt_item_entry_t *V461_MarketFindItemById(uint16_t id);
unsigned V461_MarketOperatorCount(void);
const v461_mkt_operator_t *V461_MarketOperators(void);

#endif /* V461_MARKET_INTERNAL_H */
