/* CoD Online 3.19.26.22 (v461) typed zone structures and compile-time layout assertions.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef V461_TYPES_H
#define V461_TYPES_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define V461_FF_VERSION       461u
#define V461_CS_COUNT         12761u
#define V461_NCS_CAT_COUNT    23u
#define V461_PTR_INLINE       0xFFFFFFFFu
#define V461_PTR_NULL         0x00000000u

/* 3.19 asset type numbers (codol_load_blocks.c / DB_XAssetType) */
enum {
    V461_ASSET_WEAPON       = 28,
    V461_ASSET_RAWFILE      = 36,
    V461_ASSET_STRINGTABLE  = 37,
    V461_ASSET_STRUCTDATA   = 39,
    V461_ASSET_ATTACHMENT   = 43,
    V461_ASSET_NETCONSTSTR  = 44,
    V461_ASSET_MARKETPLACE  = 45
};

/* 3.19 NetConstStrings asset header (20 bytes, 0x495D60 / codol_load_blocks.c:1964) */
typedef struct {
    uint32_t name_ptr;      /* +0x00 */
    uint32_t category;      /* +0x04 (0..22) */
    uint32_t source_type;   /* +0x08 */
    uint32_t count;         /* +0x0C */
    uint32_t strings_ptr;   /* +0x10 */
} v461_ncs_header_t;

_Static_assert(sizeof(v461_ncs_header_t) == 20, "v461_ncs_header_t size");
_Static_assert(offsetof(v461_ncs_header_t, category) == 4, "ncs category");
_Static_assert(offsetof(v461_ncs_header_t, count) == 12, "ncs count");
_Static_assert(offsetof(v461_ncs_header_t, strings_ptr) == 16, "ncs strings_ptr");

/* 3.19 WeaponAttachment asset header (12 bytes) & field override record (12 bytes) */
typedef struct {
    uint32_t name_ptr;      /* +0x00 */
    uint32_t count;         /* +0x04 */
    uint32_t fields_ptr;    /* +0x08 */
} v461_attach_header_t;

_Static_assert(sizeof(v461_attach_header_t) == 12, "v461_attach_header_t size");
_Static_assert(offsetof(v461_attach_header_t, count) == 4, "attach count");
_Static_assert(offsetof(v461_attach_header_t, fields_ptr) == 8, "attach fields_ptr");

typedef struct {
    uint8_t  type;          /* +0x00 (value/string type tag, sub_491A80) */
    uint8_t  op;            /* +0x01 (override op: 0=set, 7=add, 8=mul+add, 9=mul) */
    uint16_t pad2;          /* +0x02 */
    uint32_t offset;        /* +0x04 (WeaponDef byte offset) */
    uint32_t value;         /* +0x08 (scalar i32/f32 or inline string ptr) */
} v461_attach_field_t;

_Static_assert(sizeof(v461_attach_field_t) == 12, "v461_attach_field_t size");
_Static_assert(offsetof(v461_attach_field_t, offset) == 4, "attach field offset");
_Static_assert(offsetof(v461_attach_field_t, value) == 8, "attach field value");

/* 3.19 StringTable asset header (16 bytes) */
typedef struct {
    uint32_t name_ptr;      /* +0x00 */
    int32_t  column_count;  /* +0x04 */
    int32_t  row_count;     /* +0x08 */
    uint32_t values_ptr;    /* +0x0C */
} v461_stringtable_header_t;

_Static_assert(sizeof(v461_stringtable_header_t) == 16, "v461_stringtable_header_t size");
_Static_assert(offsetof(v461_stringtable_header_t, column_count) == 4, "st column_count");
_Static_assert(offsetof(v461_stringtable_header_t, row_count) == 8, "st row_count");

/* 3.19 RawFile asset header (16 bytes) */
typedef struct {
    uint32_t name_ptr;        /* +0x00 */
    uint32_t compressed_len;  /* +0x04 */
    uint32_t len;             /* +0x08 */
    uint32_t buffer_ptr;      /* +0x0C */
} v461_rawfile_header_t;

_Static_assert(sizeof(v461_rawfile_header_t) == 16, "v461_rawfile_header_t size");
_Static_assert(offsetof(v461_rawfile_header_t, len) == 8, "rawfile len");

typedef struct {
    uint32_t    base;
    uint32_t    capacity;
    uint32_t    offset;
    const char *name;
} v461_ncs_layout_t;

/* 3.19 MarketplaceData (type 45, mp/coMarketplaceItems.csv in code_post_gfx_mp.ff) */
#define V461_MARKET_HEADER_SIZE 0x30ECu

typedef struct {
    uint16_t pad0;          /* +0x00 */
    uint16_t sub_index;     /* +0x02 */
    uint8_t  pad4;          /* +0x04 */
    uint8_t  category;      /* +0x05 (0=wea, 1=part, 2=cha, ...) */
    uint16_t pad6;          /* +0x06 */
    uint32_t str_ptrs[5];   /* +0x08..+0x18 ([0]=internal name) */
    uint32_t unk1c;         /* +0x1C */
    uint16_t flags;         /* +0x20 (& 1 = active) */
    uint16_t extra_count;   /* +0x22 */
    uint32_t extra_ptr;     /* +0x24 */
} v461_market_item_t;

_Static_assert(sizeof(v461_market_item_t) == 40, "v461_market_item_t size");
_Static_assert(offsetof(v461_market_item_t, sub_index) == 2, "market item sub_index");
_Static_assert(offsetof(v461_market_item_t, category) == 5, "market item category");
_Static_assert(offsetof(v461_market_item_t, str_ptrs) == 8, "market item str_ptrs");
_Static_assert(offsetof(v461_market_item_t, flags) == 0x20, "market item flags");
_Static_assert(offsetof(v461_market_item_t, extra_ptr) == 0x24, "market item extra_ptr");

typedef struct {
    uint16_t part_item_id;    /* +0x00 */
    uint16_t pad2;            /* +0x02 */
    uint32_t attach_name_ptr; /* +0x04 */
    uint32_t unk8;            /* +0x08 */
    uint32_t unkc;            /* +0x0C */
} v461_market_weap_attach_t;

_Static_assert(sizeof(v461_market_weap_attach_t) == 16, "v461_market_weap_attach_t size");
_Static_assert(offsetof(v461_market_weap_attach_t, attach_name_ptr) == 4, "market weap attach_name_ptr");

typedef struct {
    uint8_t  head[14];          /* +0x00 */
    uint16_t default_parts[11]; /* +0x0E */
    uint32_t item_count;        /* +0x24 */
    uint32_t items_ptr;         /* +0x28 */
    uint32_t extra_count;       /* +0x2C */
    uint32_t extra_ptr;         /* +0x30 */
} v461_market_char_t;

_Static_assert(sizeof(v461_market_char_t) == 52, "v461_market_char_t size");
_Static_assert(offsetof(v461_market_char_t, default_parts) == 14, "market char default_parts");
_Static_assert(offsetof(v461_market_char_t, item_count) == 36, "market char item_count");
_Static_assert(offsetof(v461_market_char_t, items_ptr) == 40, "market char items_ptr");

/* 3.19 StructuredDataDefSet (type 39, e.g. mp/playerdata.def in code_post_gfx_mp.ff) */
typedef struct {
    uint32_t name_ptr;  /* +0x00 */
    uint32_t count;     /* +0x04 */
    uint32_t defs_ptr;  /* +0x08 */
} v461_structdata_header_t;

_Static_assert(sizeof(v461_structdata_header_t) == 12, "v461_structdata_header_t size");
_Static_assert(offsetof(v461_structdata_header_t, defs_ptr) == 8, "structdata defs_ptr");

typedef struct {
    uint32_t version;           /* +0x00 */
    uint32_t checksum;          /* +0x04 */
    uint32_t enum_count;        /* +0x08 */
    uint32_t enums_ptr;         /* +0x0C */
    uint32_t struct_count;      /* +0x10 */
    uint32_t structs_ptr;       /* +0x14 */
    uint32_t indexed_count;     /* +0x18 */
    uint32_t indexed_ptr;       /* +0x1C */
    uint32_t enum_arr_count;    /* +0x20 */
    uint32_t enum_arr_ptr;      /* +0x24 */
    uint32_t root_kind;         /* +0x28 */
    uint32_t root_index;        /* +0x2C */
    uint32_t record_size;       /* +0x30 */
    uint32_t offset_map_count;  /* +0x34 */
    uint32_t offset_map_ptr;    /* +0x38 */
} v461_structdata_def_t;

_Static_assert(sizeof(v461_structdata_def_t) == 60, "v461_structdata_def_t size");
_Static_assert(offsetof(v461_structdata_def_t, record_size) == 48, "structdata record_size");
_Static_assert(offsetof(v461_structdata_def_t, offset_map_ptr) == 56, "structdata offset_map_ptr");

typedef struct {
    uint32_t prop_count;    /* +0x00 */
    uint32_t props_ptr;     /* +0x04 */
    uint32_t size;          /* +0x08 */
    uint32_t bit_offset;    /* +0x0C */
    uint32_t logical_count; /* +0x10 */
} v461_structdata_struct_t;

_Static_assert(sizeof(v461_structdata_struct_t) == 20, "v461_structdata_struct_t size");
_Static_assert(offsetof(v461_structdata_struct_t, logical_count) == 16, "structdata logical_count");

typedef struct {
    uint32_t name_ptr;      /* +0x00 */
    uint32_t type_kind;     /* +0x04 */
    uint32_t type_index;    /* +0x08 */
    uint32_t logical_index; /* +0x0C */
    uint32_t extra0;        /* +0x10 */
    uint32_t extra1;        /* +0x14 */
} v461_structdata_prop_t;

_Static_assert(sizeof(v461_structdata_prop_t) == 24, "v461_structdata_prop_t size");
_Static_assert(offsetof(v461_structdata_prop_t, logical_index) == 12, "structdata prop logical_index");

typedef struct {
    uint32_t count_or_enum; /* +0x00 */
    uint32_t elem_kind;     /* +0x04 */
    uint32_t elem_index;    /* +0x08 */
    uint32_t stride;        /* +0x0C */
} v461_structdata_array_t;

_Static_assert(sizeof(v461_structdata_array_t) == 16, "v461_structdata_array_t size");
_Static_assert(offsetof(v461_structdata_array_t, stride) == 12, "structdata array stride");

#ifdef __cplusplus
}
#endif

#endif /* V461_TYPES_H */
