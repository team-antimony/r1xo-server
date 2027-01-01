#include "codol_build_profile.h"
#include "codol_movement_dvars.h"
#include <math.h>
#include <stdio.h>
/*
===========================================================================
    Copyright (C) 2010-2013  Ninja and TheKelm
    Copyright (C) 1999-2005 Id Software, Inc.

    This file is part of IW4OL source code, a fork of CoD4x.

    IW4OL source code is free software: you can redistribute it and/or modify
    it under the terms of the GNU Affero General Public License as
    published by the Free Software Foundation, either version 3 of the
    License, or (at your option) any later version.

    IW4OL source code is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU Affero General Public License for more details.

    You should have received a copy of the GNU Affero General Public License
    along with this program.  If not, see <http://www.gnu.org/licenses/>
===========================================================================
*/

#include "bg.h"
#include "bg_public.h"
#include "cm_public.h"
#include "g_shared.h"
#include "g_sv_shared.h"
#include "huffman.h"
#include "msg.h"
#include "net_game_conf.h"
#include "q_shared.h"
#include "qcommon_io.h"
#include "server.h"
#include "sys_main.h"

#include "codol_entitystate_ext.h"
#include "codol_playerstate_ext.h"
#include "codol_events.h"

/* 0xdeadbeef frame markers in the archived snapshot stream were a debug-build
 * wire addition: a release server never writes them and a client cannot parse
 * them, so a debug server was not wire-compatible. Keep them behind their own
 * switch instead of NDEBUG so the debug asserts that ride the same reads stay
 * available. */
#ifdef CODOL_DEBUG_WIRE
#define CODOL_WIRE_MARKER(x) MSG_WriteLong(msg, (x))
#define CODOL_READ_MARKER(m, x) assert(MSG_ReadLong(m) == (x))
#else
#define CODOL_WIRE_MARKER(x) ((void)0)
#define CODOL_READ_MARKER(m, x) ((void)0)
#endif
#include "codol_radar_state.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#ifdef CODOL_SERVER
#include "codol_319_csmap.h"
#include "codol_configstrings.h"
#include "codol_frame_builder.h"
#include "codol_killcam_state.h"
#include "codol_loop_sound.h"
#include "codol_pmove_c1_mantle.h"
#include "codol_qa_csmap.h"
#include "codol_qa_gamestate.h"
#include "codol_script_objectives.h"
#include "codol_script_dmz.h"
#include "codol_script_pve_builtins.h"
#include "codol_script_host.h"
#include "codol_qa_inventory.h"
#include "codol_sv_frame.h"
#include "codol_sv_state.h"
#include "codol_vehicle_assets.h"
#include "codol_weapon_slots.h"
#include "v461_tables.h"
#include "xassets/weapondef.h"
extern char codol_entity_seed_failure[160];
#include "codol_actor_state.h"
#include "codol_model_animation.h"
#include "codol_sv_weapons.h"
#include "cscr_stringlist.h"
#include "xassets/xanims.h"
extern struct XAnimTree_s *CODOL_ActorOwnedTree(gentity_t *entity);
extern const void *CODOL_ActorAnimsForSelector(unsigned treeSelector);
extern int CODOL_ServerMaterialToWire(unsigned index);
#include "codol_actor_delivery.h"
#include "codol_clientstate_ext.h"
#include "codol_engine_state.h"
#include "codol_entities.h"
#include "codol_entitystate_ext.h"
#include "codol_glass_snapshot.h"
#include "codol_player_appearance.h"
#include "codol_playerstate.h"
#include "codol_script_model_scale.h"
#include "codol_sprint_state.h"
#include "codol_weapon_state.h"
int CODOL_QASeedEntity(const entityState_t *source, unsigned recipient,
                       codol_entity_state_t *out, unsigned *primary_weapon);

/* Any other entity kind: the C1 wire state (same seed as the C1 path), retyped
 * and copied field by field into QA's table for that type (QA offset = C1
 * offset below 0xA0, C1 + 4 above it). QA eType = C1 eType for 0..9, +1
 * for 10..20 (QA inserts ET_PROCEDURAL_LINE_FX at 10), and 22 + QA event for
 * event entities. Configstring-indexed fields are renumbered: models (+152, or
 * a script mover's +92) to QA model slots, weapons (+208, a script mover's
 * +104) to QA weapon ids, a loop effect (+220) and sound/effect event
 * parameters to QA slots. Kinds whose fields are not verified for QA are not
 * sent: actors. */
/* client whose view the QA entity list is being built for (ps->clientNum: the
 * recipient live, the followed killer in a killcam) */
static int qa_viewed_client = -1;
/* per client: 1 while its playerState is mid-mantle (restart toggle for the
 * mantle anim) */
static int ps_mantle_reset[MAX_CLIENTS];
/* per client: the engine weapon last held, kept in the QA playerState across
 * the C1 port's ladder/mantle holster (see the weapon block in the QA snapshot
 * path) */
static unsigned qa_ps_last_gun[MAX_CLIENTS];

/* a flag dvar read on every snapshot or entity: the pointer kept, read by its
 * type (Cvar_VariableIntegerValue looked it up by name and took the cvar lock
 * each time) */
static int SV_QAFlag(const cvar_t **slot, const char *name) {
  const cvar_t *v = *slot ? *slot : (*slot = Cvar_FindVar(name));
  if (!v)
    return 0;
  switch (v->type) {
  case CVAR_BOOL:
    return v->boolean;
  case CVAR_FLOAT:
    return (int)v->value;
  case CVAR_INT:
    return v->integer;
  case CVAR_STRING:
    return v->string ? atoi(v->string) : 0;
  default:
    return 0;
  }
}
#define SV_QA_FLAG(name)                                                       \
  ({                                                                           \
    static const cvar_t *flag_slot_;                                           \
    SV_QAFlag(&flag_slot_, name);                                              \
  })

/* Brush models (doors, movers, Highrise's crane arms and platform) name an
 * inline model of the map's clipMap, which the QA client looks up in its own.
 * QA's prediction traced one and faulted in the clip code (0x589F07 from
 * 0x58A650/0x58ACC0: a leaf whose brush range ran past the brush array) when
 * the numbering was not the client's. On a map the server loads from QA's own
 * zone (a map only QA ships) it is the same clipMap, so the brush model is sent
 * there; elsewhere it keeps the origin-only form and a brush script mover is
 * left out. codol_qaNoBrushModels 1 turns it off. */
static int SV_QABrushModelsMatch(void) {
  static char map[MAX_QPATH];
  static int match;
  const char *current = sv_mapname ? sv_mapname->string : "";
  if (SV_QA_FLAG("codol_qaNoBrushModels"))
    return 0;
  /* Every server map is now mounted from the 3.19 zone the client loads, so
   * the inline (brush) model numbering is the client's own. */
  if (strcmp(map, current)) {
    Q_strncpyz(map, current, sizeof(map));
    match = 1;
    Com_Printf(CON_CHANNEL_SERVER, "QA brush models on %s: sent (3.19 zone)\n",
               current);
  }
  return match;
}

unsigned long long codol_qa_delta_snapshots, codol_qa_full_snapshots,
    codol_qa_delta_fallbacks, codol_qa_delta_carried, codol_qa_delta_written;
/* why a snapshot went out full with deltas on: 0 no acknowledged message, 1
 * acknowledged too long ago, 2 that message's record is not held, 3 it is
 * another message's, 4 another connection's, 5 client entries changed, 6
 * baseline frame or no map centre */
unsigned long long codol_qa_full_reason[7];

/* C1 entity field at a byte offset, for the QA translation below: index into
 * the C1 table of this type, or CODOL_ENTITY_FIELDS when the type has no field
 * there. The translation asked CODOL_EntityField for every C1 field of every QA
 * field of every entity in every snapshot (61 x 66 calls an entity); a sampling
 * profile of a server with one QA client showed that search as a third of all
 * server time (2026-11-10). The table is built once per C1 type; the first
 * field with an offset wins, as the search did. */
static unsigned char qa_c1_field_at(unsigned c1_type, unsigned offset) {
  static unsigned char map[22][0x200];
  static unsigned char built[22];
  unsigned t = c1_type < 21 ? c1_type : 21, k;
  if (c1_type > 255 || offset >= 0x200)
    return CODOL_ENTITY_FIELDS;
  if (!built[t]) {
    memset(map[t], CODOL_ENTITY_FIELDS, sizeof(map[t]));
    for (k = CODOL_ENTITY_FIELDS; k-- > 0;) {
      const codol_entity_field_t *f = CODOL_EntityField(c1_type, k);
      if (f && f->offset < 0x200)
        map[t][f->offset] = (unsigned char)k;
    }
    built[t] = 1;
  }
  return map[t][offset];
}

/* QA corpseIndex (ps+0xe8). QA's death camera (sub_51C770, pm_type >= 8) sits
 * on centity 19 + corpseIndex: in QA it is the body's entity slot. C1's ps+e4
 * is the corpse-info slot (G_GetFreePlayerCorpseIndex), a separate choice from
 * the body's entity (G_SpawnPlayerClone rotates through 19..26 on its own), so
 * sent as is the camera sat on whichever body held that entity slot: another
 * player's, somewhere else on the map. Send the body's entity slot. */
int G_PlayerCorpseEntityNum(unsigned index);
static uint32_t SV_QACorpseIndex(int client, unsigned slot) {
  static int logged[MAX_CLIENTS];
  int entnum = G_PlayerCorpseEntityNum(slot);
  uint32_t qa = entnum >= 19 && entnum < 27 ? (uint32_t)(entnum - 19) : slot;
  if (client >= 0 && client < MAX_CLIENTS && entnum >= 0 &&
      logged[client] != (int)(slot | (unsigned)entnum << 4) && qa != slot) {
    logged[client] = (int)(slot | (unsigned)entnum << 4);
    Com_DPrintf(CON_CHANNEL_SERVER,
                "QA death camera: client %d corpse slot %u is entity %d -> "
                "corpseIndex %u\n",
                client, slot, entnum, qa);
  }
  return qa;
}

/* ---- codoMP_319: entities in 3.19's entityState (codol_319_entities.h) ----
 * Every 3.19 field is filled from the engine's wire state (CODOL_QASeedEntity,
 * the C1 layout the engine keeps) at the offset the generated table names for
 * it (tools/r319/gen_319_entity_tables.py), then the values that name something
 * are put in 3.19's numbering: weapons (CODOL_319WeaponId / per player
 * CODOL_319WeaponForClient), models and effects by name (r1-mod_ncs319.tsv),
 * dynamic sounds and effects by slot, player animations by name
 * (codol_319_anims.h), events by name (codol_319_event_map.inc). A value 3.19
 * cannot name leaves the entity or the event out. */
#include "codol_319_anims.h"
#include "codol_319_entities.h"
#include "codol_319_pmweapon.h"
#include "codol_319_snapshot.h"
#include "codol_animation_tables.h"
#include "codol_player_worldweapon.h"
#define SV_319_SOUND_BASE                                                      \
  3624 /* 3.19 sound n = configstring 3624 + n (QA 3107 + 517) */
#define SV_319_EFFECT_BASE 4136 /* 3.19 effect n = configstring 4136 + n */
#define SV_319_MODEL_BASE 2568

/* engine model configstring slot (C1 wire numbering) -> 3.19 model number; 0
 * when 3.19 cannot name it */
static unsigned SV_319Model(unsigned c1_slot) {
  const char *name;
  unsigned qa;
  int id, cs;
  if (!c1_slot)
    return 0;
  name = CODOL_GetEffectiveConfigstring(CODOL_ServerConfigstrings(),
                                        CODOL_ServerInheritedConfigstrings(),
                                        CODOL_CS_MODELS + c1_slot);
  if (name && name[0] && (id = CODOL_319ModelId(name)) > 0)
    return (unsigned)id;
  if (!CODOL_QALookupSlot(CODOL_CS_MODELS + c1_slot, 2051, &qa))
    return 0;
  cs = CODOL_319ConfigstringIndex(2051 + qa);
  return cs > SV_319_MODEL_BASE && cs < SV_319_MODEL_BASE + 1024
             ? (unsigned)(cs - SV_319_MODEL_BASE)
             : 0;
}

/* rcon codol_319models: every model of this match and how a 3.19 client gets it
 * numbered -- by name (a net-const of the client's zones, r1-mod_ncs319.tsv),
 * by the shifted server slot (lands on whatever 3.19 holds there), or not at
 * all (0: the entity is drawn without its model). Diagnostic for zombies maps
 * whose props and barriers did not show. */
void SV_319DumpModels_f(void) {
  unsigned slot, shown = 0, byname = 0, byslot = 0, none = 0;
  FILE *f = fopen("codol_319models.txt", "wb");
  if (!f)
    return;
  CODOL_RefreshServerAssetNames();
  for (slot = 1; slot < 1024; ++slot) {
    const char *name = CODOL_GetEffectiveConfigstring(
        CODOL_ServerConfigstrings(), CODOL_ServerInheritedConfigstrings(),
        CODOL_CS_MODELS + slot);
    unsigned qa = 0, via = 0, final;
    int id, cs;
    if (!name || !name[0])
      continue;
    id = CODOL_319ModelId(name);
    if (CODOL_QALookupSlot(CODOL_CS_MODELS + slot, 2051, &qa)) {
      cs = CODOL_319ConfigstringIndex(2051 + qa);
      via = (cs > SV_319_MODEL_BASE && cs < SV_319_MODEL_BASE + 1024)
                ? (unsigned)(cs - SV_319_MODEL_BASE)
                : 0;
    }
    final = SV_319Model(slot);
    if (id > 0)
      ++byname;
    else if (final)
      ++byslot;
    else
      ++none;
    fprintf(f, "model c1 %3u %-44s by-name %4d via-slot %4u -> %4u %s\n", slot,
            name, id, via, final,
            id > 0  ? ""
            : final ? "SLOT-ONLY"
                    : "NONE");
    ++shown;
  }
  fclose(f);
  Com_Printf(CON_CHANNEL_SERVER,
             "codol_319models: %u model(s): %u by name, %u by server slot "
             "only, %u not nameable\n",
             shown, byname, byslot, none);
}

static int SV_319HintString(unsigned c1_slot) {
  const char *name;
  unsigned qa;
  int id, cs;
  name = CODOL_GetEffectiveConfigstring(CODOL_ServerConfigstrings(),
                                        CODOL_ServerInheritedConfigstrings(),
                                        CODOL_CS_HINTSTRINGS + c1_slot);
  if (name && name[0] && (id = CODOL_319HintStringId(name)) >= 0)
    return id;
  if (!CODOL_QALookupSlot(CODOL_CS_HINTSTRINGS + c1_slot, 856, &qa))
    return -1;
  cs = CODOL_319ConfigstringIndex(856 + qa);
  return (cs >= 856 && cs < 856 + 96) ? (cs - 856) : -1;
}

static unsigned SV_319Effect(unsigned c1_slot) {
  const char *name;
  unsigned qa;
  int id, cs;
  if (!c1_slot)
    return 0;
  name = CODOL_GetEffectiveConfigstring(CODOL_ServerConfigstrings(),
                                        CODOL_ServerInheritedConfigstrings(),
                                        CODOL_CS_EFFECTS + c1_slot);
  if (name && name[0] && (id = CODOL_319EffectId(name)) > 0)
    return (unsigned)id;
  /* Dynamic (non-NCS) effects such as weapon/grenade/fx_molotov_mp are
   * allocated in untyped slots of the VFX range (4137..4535; cgs.fxs at
   * 0x1C243BC holds 400 entries, registered in CG_RegisterGraphics 0x44EBB4).
   */
  if (!CODOL_QALookupSlot(CODOL_CS_EFFECTS + c1_slot, 3619, &qa))
    return 0;
  cs = CODOL_319ConfigstringIndex(3619 + qa);
  return cs > SV_319_EFFECT_BASE && cs < SV_319_EFFECT_BASE + 400
             ? (unsigned)(cs - SV_319_EFFECT_BASE)
             : 0;
}

/* 3.19's sound aliases are net-consts without configstring slots
 * (r1-mod_ncs319.tsv index -1); the server's own (dynamic) sounds are
 * configstrings 3624 + n, 8-bit in entities */
static unsigned SV_319Sound(unsigned c1_slot) {
  unsigned qa;
  int cs;
  if (!c1_slot || !CODOL_QALookupSlot(CODOL_CS_SOUNDS + c1_slot, 3107, &qa))
    return 0;
  cs = CODOL_319ConfigstringIndex(3107 + qa);
  return cs > SV_319_SOUND_BASE && cs < SV_319_SOUND_BASE + 512
             ? (unsigned)(cs - SV_319_SOUND_BASE)
             : 0;
}

/* the client whose own events are being translated (-1: an entity's), for its
 * per-player weapon ids */
static int sv_319_event_client = -1;
int CODOL_DroppedWeaponOwner(
    int entnum,
    int weapon); /* codol_weapon_give.c: who dropped this weapon entity, -1 */
int CODOL_DroppedWeapon319(
    int entnum,
    int weapon); /* codol_weapon_give.c: 3.19 wire id captured at Drop_Weapon */

static int SV_319DroppedWeaponId(int entnum, unsigned engine_weapon) {
  int w = CODOL_DroppedWeapon319(entnum, (int)engine_weapon);
  if (w <= 0) {
    int owner = CODOL_DroppedWeaponOwner(entnum, (int)engine_weapon);
    if (owner >= 0 && owner < MAX_CLIENTS)
      w = CODOL_319WeaponForClient(owner, engine_weapon);
  }
  if (w <= 0)
    w = CODOL_319WeaponFromEngine(engine_weapon);
  return w;
}

/* One line whenever the 3.19 weapon a client's player state (kind 0) or its
 * entity (kind 1) carries changes. */
static void SV_319TraceWeapon(int kind, int client, unsigned engine, int id) {
  static int last[3][MAX_CLIENTS];
  const struct WeaponDef *def;
  const char *name319;
  if (client < 0 || client >= MAX_CLIENTS || last[kind][client] == id + 1)
    return;
  last[kind][client] = id + 1;
  def = engine && (int)engine < BG_GetNumWeapons()
            ? BG_GetWeaponDef((int)engine)
            : NULL;
  name319 = id > 0 ? (id >= CODOL_319_COMPOSED_FIRST
                          ? CODOL_319ComposedText(
                                (unsigned)(id - CODOL_319_COMPOSED_FIRST))
                          : CODOL_319WeaponName((unsigned)id))
                   : NULL;
  Com_DPrintf(CON_CHANNEL_SERVER,
              "3.19 weapon: client %d %s engine %u (%s) -> %d (%s)\n", client,
              kind == 2 ? "world gun"
              : kind    ? "entity"
                        : "playerstate",
              engine, def && def->szInternalName ? def->szInternalName : "-", id,
              name319 ? name319 : "-");
}

extern int __cdecl SV_DObjGetBoneIndex(struct gentity_s *ent,
                                       unsigned int boneName);

/* Pack a server-side tagged effect (CS 0x6a2 + slot) into 3.19's 18-bit
 * EV_PLAY_FX_ON_TAG / EV_STOP_FX_ON_TAG / EV_KILL_FX_ON_TAG parameter
 * (retail 3.19 sub_452970 / sub_452D60 / sub_452DF0):
 *   bits 0..8  = 9-bit 3.19 VFX index (1..399, dword_1C243BC[])
 *   bits 9..16 = 8-bit DObj bone index on target entity (0..254, 255 -> 2047 root)
 *   bit  17    = bolted flag (0 for standard playFxOnTag) */
static int SV_319PackTaggedEffect(unsigned engine_ev, int target_ent,
                                  int recipient, uint32_t param,
                                  uint32_t *out) {
  unsigned tagged = param, prefix = 0, digits = 2, native_effect = 0, j;
  uint32_t audience = 0xFFFFFFFFu, fx319;
  int handle, bone = 255;
  const char *native, *tag_name;
  if (engine_ev == EV_PLAY_FX_ON_TAG_FOR_CLIENTS) {
    if (!CODOL_ReadMaskedTaggedEffect(param, &tagged, &audience))
      return 0;
    if (recipient >= 0 && recipient < 32 && !(audience & (1u << recipient)))
      return 0;
  }
  if (tagged < 1u || tagged >= 256u)
    return 0;
  handle = SV_GetConfigstringIndex(0x6a2 + (int)tagged);
  if (!handle || handle == sv.emptyConfigString)
    return 0;
  native = SL_ConvertToString(handle);
  if (!native)
    return 0;
  if (native[0] == '@') {
    prefix = 1;
    digits = 3;
  }
  if (strlen(native) < prefix + digits)
    return 0;
  for (j = prefix; j < prefix + digits; ++j) {
    if (native[j] < '0' || native[j] > '9')
      return 0;
    native_effect = native_effect * 10u + (unsigned)(native[j] - '0');
  }
  fx319 = SV_319Effect(native_effect);
  if (!fx319 || fx319 >= 0x190u)
    return 0;
  tag_name = native + prefix + digits;
  if (tag_name[0]) {
    unsigned tag_sl;
    gentity_t *target = (target_ent >= 0 && target_ent < MAX_GENTITIES)
                            ? SV_GentityNum(target_ent)
                            : NULL;
    if (!target || !target->r.inuse)
      return 0;
    tag_sl = SL_FindLowercaseString(tag_name);
    if (!tag_sl)
      return 0;
    bone = SV_DObjGetBoneIndex(target, tag_sl);
    if (bone < 0 || bone > 254)
      return 0;
  }
  *out = (fx319 & 0x1FFu) | (((uint32_t)bone & 0xFFu) << 9);
  return 1;
}

/* An event parameter in 3.19's numbering: 1 = *out, 0 = 3.19 cannot name it
 * (the event is not sent). */
static int SV_319EventParam(unsigned ev, unsigned engine_ev, int target_ent,
                            int recipient, uint32_t param, uint32_t *out) {
  const char *name = CODOL_319EventName(ev);
  *out = param;
  if (!strcmp(name, "EV_SOUND_ALIAS") ||
      !strcmp(name, "EV_SOUND_ALIAS_AS_MASTER") ||
      !strcmp(name, "EV_STOPSOUND"))
    return !param || (*out = SV_319Sound(param)) != 0;
  if (!strcmp(name, "EV_PLAY_FX") || !strcmp(name, "EV_TIMED_FX"))
    return !param || (*out = SV_319Effect(param)) != 0;
  if (!strcmp(name, "EV_PLAY_FX_ON_TAG") ||
      !strcmp(name, "EV_PLAY_FX_ON_TAG_NO_SCALE") ||
      !strcmp(name, "EV_STOP_FX_ON_TAG") ||
      !strcmp(name, "EV_KILL_FX_ON_TAG"))
    return SV_319PackTaggedEffect(engine_ev, target_ent, recipient, param, out);
  if (strstr(name, "FX_ON_TAG") || strstr(name, "FX_ON_CUSTOMIZATION_TAG") ||
      strstr(name, "PROCEDURAL_LINE_FX"))
    return 0; /* viewmodel/weapon/customization/procedural: not mapped yet */
  if (!strcmp(name, "EV_ITEM_PICKUP") || !strcmp(name, "EV_AMMO_PICKUP") ||
      !strcmp(name, "EV_WEAPON_SWITCH_STARTED") ||
      !strcmp(name, "EV_PULLBACK_WEAPON") || !strcmp(name, "EV_PREP_OFFHAND") ||
      !strcmp(name, "EV_USE_OFFHAND") || !strcmp(name, "EV_SWITCH_OFFHAND")) {
    int item =
        !strcmp(name, "EV_ITEM_PICKUP") || !strcmp(name, "EV_AMMO_PICKUP");
    int offhand = strstr(name, "OFFHAND") != NULL;
    unsigned weapon = item ? CODOL_ItemIndexWeapon(param) : param;
    int w = !weapon ? 0
            : offhand || sv_319_event_client < 0
                ? CODOL_319WeaponFromEngine(weapon)
                : CODOL_319WeaponForClient(sv_319_event_client, weapon);
    if (weapon && w <= 0)
      return 0;
    *out = (uint32_t)w;
    return 1;
  }
  if (!strcmp(name, "EV_OBITUARY"))
    return 0; /* 3.19's parameter (12 bits) is not mapped yet */
  return 1;
}

/* Set the field at a 3.19 offset of e's table (when the type has it). */
static void sv_319_set(codol_319_entity_t *e, unsigned offset, uint32_t value) {
  int i = CODOL_319EntityFieldAt(e->etype, offset);
  if (i > 0)
    e->field[i] = value;
}

static uint32_t sv_319_get(const codol_319_entity_t *e, unsigned offset) {
  int i = CODOL_319EntityFieldAt(e->etype, offset);
  return i > 0 ? e->field[i] : 0;
}

static int SV_319HasDmzCompassEvent(const entityState_t *es) {
  unsigned k;
  for (k = 0; k < 4; ++k) {
    uint32_t ev;
    memcpy(&ev, &es->events[k], sizeof(ev));
    if (ev == CODOL_EV_COMPASS_DISC_COLOR ||
        ev == CODOL_EV_COMPASS_DISC_RADIUS ||
        ev == CODOL_EV_COMPASS_DISC_DELETE)
      return 1;
  }
  return 0;
}

static void SV_319Events(const entityState_t *es, int recipient,
                         codol_319_entity_t *e) {
  unsigned k;
  for (k = 0; k < 4; ++k) {
    uint32_t ev, p;
    int n;
    memcpy(&ev, &es->events[k], sizeof(ev));
    memcpy(&p, &es->eventParms[k], sizeof(p));
    n = ev ? CODOL_319EventFromEngine(ev) : 0;
    if (n <= 0 ||
        !SV_319EventParam((unsigned)n, ev, es->number, recipient, p, &p))
      continue;
    sv_319_set(e, CODOL_319_ES_EVENT0 + 8 * k, (uint32_t)n);
    e->event_param[k] = p;
  }
}

/* the entity's 3.19 eType, or -1 when it is not sent */
static int SV_319EntityType(const entityState_t *es, unsigned c1_type) {
  if (es->eType >= ET_EVENTS) {
    int ev = CODOL_319EventFromEngine((unsigned)(es->eType - ET_EVENTS));
    return ev > 0 ? CODOL_319_ET_EVENTS + ev : -1;
  }
  if (es->eType == ET_PLAYER)
    return CODOL_319_ET_PLAYER;
  /* 3.19 eTypes 0..21 are QA's: the engine's (C1) 0..9 as they are, 10..20 one
   * up (ET_PROCEDURAL_LINE_FX inserted at 10); actors (19..21),
   * and 3.19's new 22 not sent */
  if (c1_type < 10)
    return (int)c1_type;
  if (c1_type <= 20 && c1_type + 1 < 19)
    return (int)c1_type + 1;
  /* the actor entity (QA / 3.19 eType 19, engine 18) is sent with its
   * composition record (SV_319BuildActor); its corpse (3.19 eType 21, engine
   * 20) carries its slot, tree selector, body model (+88) and attachment
   * models (+108/+112). Its spawner (20) stays server-only. */
  if (c1_type == 18)
    return 19;
  if (c1_type == 20)
    return 21;
  return -1;
}

/* The canonical (QA / C1) actor composition record -> 3.19's
 * (codol_319_snapshot.h): the base model and the part models by name
 * (SV_319Model), the part tags by name (CODOL_319TagId); the parts are
 * contiguous, so the first one 3.19 cannot name ends the list. 0 when the base
 * model is not nameable: that actor is not sent. */
static uint32_t sv_319_actor_word(const codol_actor_state_t *a,
                                  unsigned offset) {
  uint32_t v;
  memcpy(&v, a->data + offset, 4);
  return v;
}
/* The journal's actor animation commands in 3.19's terms. The journal numbers
 * an animation by its index in the actor's server animation tree; the 3.19
 * client numbers them by its own animation list, so the name is the bridge:
 * tree index -> script name -> the client's animation number (CODOL_319AnimId).
 * A command whose animation 3.19 does not hold is dropped (counted in *dropped;
 * the first few names are traced), the rest keep the journal's order. */
static size_t SV_319AnimCommands(const codol_animcmd_t *in, unsigned n,
                                 const codol_319_entity_t *ents, size_t nents,
                                 int archived, codol_319_animcmd_t *out,
                                 unsigned capacity, unsigned *dropped) {
  size_t count = 0;
  unsigned i;
  static char seen[24][48];
  static unsigned nseen;
  for (i = 0; i < n && count < capacity; ++i) {
    const codol_animcmd_t *c = &in[i];
    codol_319_animcmd_t *o = &out[count];
    const void *anims = NULL;
    const char *name = NULL, *root = NULL;
    unsigned id = 0, id2 = 0;
    if (!archived) {
      gentity_t *ent =
          c->entity < MAX_GENTITIES ? SV_GentityNum(c->entity) : NULL;
      struct XAnimTree_s *tree =
          ent && ent->r.inuse ? CODOL_ActorOwnedTree(ent) : NULL;
      if (tree)
        anims = tree->anims;
    }
    if (!anims && ents) {
      /* Archived killcam frames may reference an actor that already died or
       * was recycled in live gameplay: resolve its server anim set from the
       * archived entity's treeSelector (+88 high byte) instead of reading
       * live g_entities (which dropped every non-root command as '?'). */
      size_t ei;
      for (ei = 0; ei < nents; ++ei) {
        if (ents[ei].etype == 19 && ents[ei].number == c->entity) {
          unsigned sel = (sv_319_get(&ents[ei], 88) >> 8) & 0xFFu;
          anims = CODOL_ActorAnimsForSelector(sel);
          break;
        }
      }
    }
    if (anims) {
      if (c->ref)
        name = CODOL_ServerAnimNameByAnims(anims, c->ref);
      if (c->type == 5 && c->sub)
        root = CODOL_ServerAnimNameByAnims(anims, c->sub);
    }
    if (c->ref)
      id = (unsigned)CODOL_319AnimId(name);
    if (c->type == 5 && c->sub)
      id2 = (unsigned)CODOL_319AnimId(root);
    if ((c->ref && !id) || (c->type == 5 && c->sub && !id2)) {
      unsigned s;
      const char *shown = name && c->ref && !id ? name : root ? root : "?";
      ++*dropped;
      for (s = 0; s < nseen && strcmp(seen[s], shown); ++s) {
      }
      if (s == nseen && nseen < 24) {
        snprintf(seen[nseen++], sizeof(seen[0]), "%s", shown);
        Com_Printf(CON_CHANNEL_SERVER,
                   "3.19 actors: no 3.19 animation for '%s' (entity %u, type "
                   "%u, tree index %u)\n",
                   shown, (unsigned)c->entity, (unsigned)c->type,
                   (unsigned)c->ref);
      }
      continue;
    }
    memset(o, 0, sizeof(*o));
    o->time = c->time;
    o->entity = c->entity;
    o->id = (uint16_t)id;
    o->id2 = (uint16_t)id2;
    o->type = c->type;
    o->arg2 = c->arg2;
    o->goal_weight = c->goal_weight;
    o->playback_rate = c->playback_rate;
    o->blend = c->blend;
    o->fraction = c->fraction;
    ++count;
  }
  return count;
}

static int SV_319BuildActor(const codol_actor_state_t *a,
                            codol_319_actor_t *out) {
  unsigned p, entity = sv_319_actor_word(a, 0x04), model,
              flags = sv_319_actor_word(a, 0x34);
  static const unsigned part_model_row[4] = {13, 14, 16, 18},
                        part_tag_row[4] = {23, 15, 17, 19};
  if (entity >= 2047 || a->number >= 32)
    return 0;
  model = SV_319Model(sv_319_actor_word(a, 0x0c));
  if (!model || model > 1023)
    return 0;
  memset(out, 0, sizeof(*out));
  out->number = a->number;
  memcpy(out->field, CODOL_319ActorDefault(),
         sizeof(out->field)); /* what the client starts a new actor from */
  out->field[8] = model;
  out->field[20] = entity;
  /* 3.19 sub_5192E0 / sub_54B3F0 / sub_51C380 read team from actorInfo+0x14
   * (field[21], default 2 = TEAM_ALLIES) and ownerClient from actorInfo+0x10
   * (field[22], default 0xFFFFFFFF = -1). Populate both so FFA/Axis actors
   * classify friend vs foe accurately on the client compass and UAV sweeps. */
  out->field[21] = a->actorTeam < 2048u ? a->actorTeam : 0u;
  out->field[22] =
      (a->ownerClient >= 0 && a->ownerClient < 2048)
          ? (uint32_t)a->ownerClient
          : 0xFFFFFFFFu;
  out->field[12] = 0; /* part flags: set per kept part below */
  for (p = 0; p < 4; ++p)
    out->field[part_model_row[p]] = out->field[part_tag_row[p]] =
        0; /* no parts until proven */
  for (p = 0; p < 4; ++p) {
    unsigned pm = sv_319_actor_word(a, 0x14 + 4 * p),
             pt = sv_319_actor_word(a, 0x24 + 4 * p), id, tag;
    const char *tag_name;
    if (!pm)
      break;
    id = SV_319Model(pm);
    { /* the engine's own tag name for this part: the C1 tag configstring is not
         a reliable name source here */
      const gentity_t *ge = SV_GentityNum((int)entity);
      tag_name = ge && ge->attachTagNames[p]
                     ? SL_ConvertToString(ge->attachTagNames[p])
                     : NULL;
      if (!tag_name || !*tag_name)
        tag_name = CODOL_GetEffectiveConfigstring(
            CODOL_ServerConfigstrings(), CODOL_ServerInheritedConfigstrings(),
            CODOL_CS_TAGS + pt);
    }
    tag = (unsigned)CODOL_319TagId(tag_name);
    /* an empty tag is valid: a skinned head shares the body's skeleton and
     * attaches at no bone (tag 0) */
    if (!id || id > 1023 || tag > 63 || (!tag && tag_name && *tag_name))
      break;
    out->field[part_model_row[p]] = id;
    out->field[part_tag_row[p]] = tag;
    if (flags & (1u << p))
      out->field[12] |= 1u << p;
  }
  return 1;
}

/* rcon codol_319actors: what actor delivery would send a 3.19 client right now,
 * to codol_319actors.txt: every actor the server holds
 * (CODOL_ProduceActorStates), its model, parts and tags as the engine names
 * them, and what 3.19 makes of each (SV_319BuildActor), then every actor-type
 * entity in the world. Diagnostic: needs no client. */
void SV_319DumpActors_f(void) {
  codol_actor_state_t canon[32];
  unsigned n = 0, i, built = 0, p;
  int e;
  FILE *f = fopen("codol_319actors.txt", "wb");
  if (!f)
    return;
  if (!CODOL_ProduceActorStates(canon, 32, &n)) {
    fprintf(f, "CODOL_ProduceActorStates FAILED (a live actor has a model or "
               "tag the wire cannot carry)\n");
    n = 0;
  }
  for (i = 0; i < n; ++i) {
    codol_319_actor_t rec;
    unsigned model = sv_319_actor_word(&canon[i], 0x0c);
    const char *name = CODOL_GetEffectiveConfigstring(
        CODOL_ServerConfigstrings(), CODOL_ServerInheritedConfigstrings(),
        CODOL_CS_MODELS + model);
    int ok = SV_319BuildActor(&canon[i], &rec);
    fprintf(f,
            "actor slot %u entity %u base model c1 %u '%s' -> 3.19 %u : %s\n",
            canon[i].number, sv_319_actor_word(&canon[i], 0x04), model,
            name ? name : "?", SV_319Model(model), ok ? "BUILT" : "NOT SENT");
    for (p = 0; p < 4; ++p) {
      unsigned pm = sv_319_actor_word(&canon[i], 0x14 + 4 * p),
               pt = sv_319_actor_word(&canon[i], 0x24 + 4 * p);
      const char *pn, *tn;
      if (!pm)
        break;
      pn = CODOL_GetEffectiveConfigstring(CODOL_ServerConfigstrings(),
                                          CODOL_ServerInheritedConfigstrings(),
                                          CODOL_CS_MODELS + pm);
      tn = CODOL_GetEffectiveConfigstring(CODOL_ServerConfigstrings(),
                                          CODOL_ServerInheritedConfigstrings(),
                                          CODOL_CS_TAGS + pt);
      fprintf(f, "    part %u model '%s' -> %u, tag '%s' -> %d\n", p,
              pn ? pn : "?", SV_319Model(pm), tn ? tn : "?",
              CODOL_319TagId(tn));
      {
        const gentity_t *ge =
            SV_GentityNum((int)sv_319_actor_word(&canon[i], 0x04));
        const char *raw = ge && ge->attachTagNames[p]
                              ? SL_ConvertToString(ge->attachTagNames[p])
                              : NULL;
        fprintf(f,
                "      wire tag slot %u, engine tag name '%s' -> 3.19 tag %d\n",
                pt, raw ? raw : "?", CODOL_319TagId(raw));
      }
    }
    if (ok)
      ++built;
  }
  fprintf(f, "%u actor(s), %u built\n\nactor-type entities:\n", n, built);
  {
    unsigned hist[64] = {0};
    fprintf(f, "entities in use by eType (and every one from 600 up):\n");
    for (e = 0; e < MAX_GENTITIES; ++e) {
      const gentity_t *g = SV_GentityNum(e);
      if (!g || !g->r.inuse)
        continue;
      if ((unsigned)g->s.eType < 64)
        ++hist[g->s.eType];
      if ((e >= 430 && e <= 470) || g->s.eType == ET_ACTOR ||
          g->s.eType == ET_ACTOR_CORPSE)
        fprintf(f,
                "  entity %d eType %d solid %d svFlags %x origin (%.0f %.0f "
                "%.0f) model %u index %u\n",
                e, (int)g->s.eType, (int)g->s.solid, (unsigned)g->r.svFlags,
                g->r.currentOrigin[0], g->r.currentOrigin[1],
                g->r.currentOrigin[2], (unsigned)g->model,
                (unsigned)g->s.index);
    }
    for (e = 0; e < 64; ++e)
      if (hist[e])
        fprintf(f, "eType %d: %u\n", e, hist[e]);
  }
  fclose(f);
  Com_Printf(CON_CHANNEL_SERVER,
             "codol_319actors: %u actor(s), %u built, written to "
             "codol_319actors.txt\n",
             n, built);
}

/* rcon codol_scriptmodels: every script_model the spawner kept, one line per
 * entity, for a row-for-row comparison with the map's own MapEnts entity
 * string (work/dump/script_model.tsv, tools/dump-tool/dump_zone_mapents.c).
 * Needs no client. The model name is the server's configstring for the entity
 * slot, so a model the match could not mount shows as modelindex 0 / empty
 * name. modelscale is the scale the snapshot publishes (1.0 when the spawn
 * keys only carried the map's editor value). */
void SV_319DumpScriptModels_f(void) {
  FILE *f = fopen("codol_scriptmodels.txt", "wb");
  unsigned total = 0, nomodel = 0, scaled = 0;
  int e;
  if (!f)
    return;
  fprintf(f,
          "#entnum\teType\tclassname\ttargetname\ttarget\tmodel\tengine_model"
          "\torigin\tangles\tspawnflags\tmodelscale\n");
  for (e = 0; e < MAX_GENTITIES; ++e) {
    const gentity_t *g = SV_GentityNum(e);
    const char *cls, *tn, *tg, *mdl = "";
    float scale;
    if (!g || !g->r.inuse)
      continue;
    cls = g->classname ? SL_ConvertToString(g->classname) : NULL;
    if (!cls || strcmp(cls, "script_model"))
      continue;
    if (g->model) {
      const char *name = SL_ConvertToString(G_ModelName(g->model));
      if (name)
        mdl = name;
    }
    tn = g->targetname ? SL_ConvertToString(g->targetname) : NULL;
    tg = g->target ? SL_ConvertToString(g->target) : NULL;
    scale = CODOL_EntityModelScale(e);
    fprintf(f,
            "%d\t%d\t%s\t%s\t%s\t%s\t%u\t%.6g %.6g %.6g\t%.6g %.6g %.6g"
            "\t%d\t%g\n",
            e, (int)g->s.eType, cls, tn ? tn : "", tg ? tg : "", mdl,
            (unsigned)g->model, g->r.currentOrigin[0], g->r.currentOrigin[1],
            g->r.currentOrigin[2], g->r.currentAngles[0], g->r.currentAngles[1],
            g->r.currentAngles[2], g->spawnflags, scale);
    ++total;
    if (!mdl[0])
      ++nomodel;
    if (scale != 1.0f)
      ++scaled;
  }
  fclose(f);
  Com_Printf(CON_CHANNEL_SERVER,
             "codol_scriptmodels: %u script_model(s), %u without a model, "
             "%u scaled, written to codol_scriptmodels.txt\n",
             total, nomodel, scaled);
}

static int SV_319BuildEntity(const entityState_t *es, unsigned recipient,
                             codol_319_entity_t *e, uint32_t server_time,
                             int viewed_client, int archived) {
  codol_entity_state_t c1;
  unsigned primary = 0, i;
  int type, brush = es->solid == SOLID_BMODEL;
  if (brush && !SV_QABrushModelsMatch())
    return 0;
  if (!CODOL_QASeedEntity(es, recipient, &c1, &primary))
    return 0;
  if (es->eType == ET_ACTOR_CORPSE) {
    /* codol_319TraceCorpses 1: what a dead zombie's entity holds, to design
     * its 3.19 corpse entity (eType 21; fields +88 slot | tree << 8 | corpse
     * model << 16, +108 / +112 attachment models, see the Ember Forge entity
     * writer 0x4C6DB8).  Once per entity number and server second. */
    static const cvar_t *trace;
    static int last_sec[2048];
    if (!trace)
      trace = Cvar_FindVar("codol_319TraceCorpses");
    if (trace && trace->integer && es->number >= 0 && es->number < 2048 &&
        last_sec[es->number] != svs.time / 1000) {
      unsigned k;
      char line[900];
      size_t n;
      last_sec[es->number] = svs.time / 1000;
      n = (size_t)snprintf(
          line, sizeof line,
          "3.19 corpse: entity %d c1 type %u client %d index %d:", es->number,
          c1.type, es->clientNum, (int)es->index);
      for (k = 0; k < CODOL_ENTITY_FIELDS && n < sizeof line - 24; ++k)
        if (c1.field[k])
          n += (size_t)snprintf(line + n, sizeof line - n, " [%u]=%x", k,
                                (unsigned)c1.field[k]);
      Com_Printf(CON_CHANNEL_SERVER, "%s\n", line);
    }
  }
  if ((type = SV_319EntityType(es, c1.type)) < 0)
    return 0;
  memset(e, 0, sizeof(*e));
  e->number = (unsigned)es->number;
  e->etype = (unsigned)type;
  e->server_time = server_time;
  for (i = 1; i < CODOL_319_ENTITY_FIELDS; ++i) {
    const short *f = CODOL_319EntityField(e->etype, i);
    unsigned k;
    if (!f || f[3] < 0 || f[1] == -94 || f[1] == -55)
      continue;
    k = qa_c1_field_at(c1.type, (unsigned)f[3]);
    if (k < CODOL_ENTITY_FIELDS)
      e->field[i] = c1.field[k];
  }
  /* Retail 3.19 CG_EntityBounds (sub_46D6E0) unpacks mins.z = 1 - (byte1 - 1)
   * = 2 - byte1, matching IW3 SV_LinkEntity's raw byte1 = clamp(1 - mins.z).
   * CODOL_QASeedEntity inverted byte1 for C1; restore the raw IW3 word for
   * 3.19 non-bmodel solid entities without affecting C1/QA clients. */
  if (es->solid && es->solid != SOLID_BMODEL)
    sv_319_set(e, 172, (uint32_t)es->solid & UINT32_C(0xFFFFFF));
  if (type == CODOL_319_ET_PLAYER) {
    int w;
    unsigned current = 0, prim = 0;
    if (es->clientNum < 0 || es->clientNum > 63)
      return 0;
    {
      /* codol_319EntityPlainWeapons 1: the plain base gun on player entities
       * (experiment: do composed world guns draw on other players? 2026-11-18,
       * bots never showed a gun in hand) */
      static const cvar_t *plain;
      if (!plain)
        plain = Cvar_FindVar("codol_319EntityPlainWeapons");
      w = plain && plain->integer
              ? CODOL_319WeaponFromEngine((unsigned)es->weapon)
              : CODOL_319WeaponForClient(es->number, (unsigned)es->weapon);
    }
    if (w > 0)
      current = (unsigned)w;
    SV_319TraceWeapon(1, es->number, (unsigned)es->weapon, w);
    w = CODOL_319WeaponForClient(es->number, primary);
    if (w > 0)
      prim = (unsigned)w;
    {
      /* The high word is the gun whose model is drawn in the player's hands (C1
       * BG_PlayerStateToEntityState 40d0fd writes word +d6 = the current
       * weapon, or for an alternate fire mode, inventory type 3, its parent
       * gun). The engine's "primary" binding went there unconditionally -
       * usually 0 - so no player was ever drawn holding a gun on 3.19
       * (2026-11-18). */
      unsigned drawn = current;
      const unsigned char *def = current ? BG_WeaponDef((int)current) : NULL;
      int inventory_type = 0;
      if (def)
        memcpy(&inventory_type, def + 1416, 4);
      if (inventory_type == 3) {
        int parent = 0;
        memcpy(&parent, def + 3720,
               4); /* the alternate fire's link back to its gun */
        drawn = parent > 0 ? (unsigned)parent : (prim ? prim : current);
      }
      sv_319_set(e, CODOL_319_ES_WEAPON,
                 (current & 0xFFFFu) | (drawn & 0xFFFFu) << 16);
    }
    /* +104 (16 bits) on a 3.19 player entity is the knife-table row: cgame
     * 0x40AB30 copies es+100 (the drawn gun, else the high word of +216) and
     * es+104 into clientInfo +904 / +908, and the player DObj attach callback
     * 0x4534A0 hangs that row's world knife (column 16) on the hand while
     * meleeing. The 2026-11-18 experiment that put the held gun here
     * (codol_319EntityWeapon104) read as a knife row, so it is gone. */
    sv_319_set(e, 104, CODOL_ServerMeleeRow(es->clientNum) & 0xFFFFu);
    w = CODOL_319WeaponFromEngine(CODOL_EntityStateHeldOffhand(es));
    sv_319_set(e, 96, w > 0 ? (uint32_t)w : 0);
    sv_319_set(e, CODOL_319_ES_LEGS,
               CODOL_319PlayerAnim(sv_319_get(e, CODOL_319_ES_LEGS)));
    sv_319_set(e, CODOL_319_ES_TORSO,
               CODOL_319PlayerAnim(sv_319_get(e, CODOL_319_ES_TORSO)));
    {
      /* codol_319TraceTorso 1: each change of a player entity's legs / torso
       * animation, by the server's name, with the 3.19 index sent and the held
       * weapon's playerAnimType (third-person animation checks, 2026-11-25) */
      static const cvar_t *tt;
      static unsigned last_legs[64], last_torso[64];
      if (!tt)
        tt = Cvar_FindVar("codol_319TraceTorso");
      if (tt && tt->integer && es->clientNum >= 0 && es->clientNum < 64 &&
          (last_legs[es->clientNum] != (unsigned)es->legsAnim ||
           last_torso[es->clientNum] != (unsigned)es->torsoAnim)) {
        const struct WeaponDef *wd =
            es->weapon ? BG_GetWeaponDef((int)es->weapon) : NULL;
        unsigned li = (unsigned)es->legsAnim & 0x3FFu,
                 ti = (unsigned)es->torsoAnim & 0x3FFu;
        last_legs[es->clientNum] = (unsigned)es->legsAnim;
        last_torso[es->clientNum] = (unsigned)es->torsoAnim;
        Com_Printf(CON_CHANNEL_SERVER,
                   "3.19 torso: client %d weapon %u %s type %d legs %u %s -> "
                   "%u torso %u %s -> %u\n",
                   es->clientNum, (unsigned)es->weapon,
                   wd && wd->szInternalName ? wd->szInternalName : "-",
                   wd ? wd->playerAnimType : -1, li,
                   li < CODOL_AnimationCount
                       ? (const char *)&CODOL_AnimationRecords[0x60 * li]
                       : "?",
                   sv_319_get(e, CODOL_319_ES_LEGS) & 0x3FFu, ti,
                   ti < CODOL_AnimationCount
                       ? (const char *)&CODOL_AnimationRecords[0x60 * ti]
                       : "?",
                   sv_319_get(e, CODOL_319_ES_TORSO) & 0x3FFu);
      }
    }
    /* mantle: played by name on the legs, restarted at each new mantle, torso
     * to 0 (see the QA builder) */
    if (es->clientNum < MAX_CLIENTS) {
      static unsigned toggle[MAX_CLIENTS];
      static int mantling[MAX_CLIENTS];
      const playerState_t *ps = SV_GameClientNum(es->clientNum);
      const char *name =
          ps && (es->lerp.eFlags & 0x10000) ? CODOL_MantleAnimName(ps) : NULL;
      unsigned anim = name ? CODOL_319PlayerAnimByName(name) : 0;
      if (anim) {
        if (!mantling[es->clientNum])
          toggle[es->clientNum] ^= 0x400u;
        mantling[es->clientNum] = 1;
        sv_319_set(e, CODOL_319_ES_LEGS, anim | toggle[es->clientNum]);
        sv_319_set(e, CODOL_319_ES_TORSO,
                   sv_319_get(e, CODOL_319_ES_TORSO) & 0x400u);
      } else {
        mantling[es->clientNum] = 0;
      }
    }
    /* the killer a killcam follows: events only, its body hidden (eFlags 0x10,
     * as QA) */
    if (archived && es->number == viewed_client)
      sv_319_set(e, 8, sv_319_get(e, 8) | 0x10u);
  } else if (type >= CODOL_319_ET_EVENTS &&
             !strcmp(CODOL_319EventName((unsigned)type - CODOL_319_ET_EVENTS),
                     "EV_OBITUARY")) {
    /* 3.19 CG obituary sub_531080 (EV_OBITUARY, CG_EntityEvent 0x532910 case
     * 143): victim +132, attacker +136 (a client 0..18, else world), parameter
     * & 0xFFF = the killer's 3.19 weapon id, or 1700 + means of death
     * (killicon: 8 melee, 9 headshot, 11 dogs, 13 crush, 14 falling, 15
     * suicide, 16 died, 18 impact: the engine's numbering with both 11
     * MOD_DOGBITE and 12 MOD_SPECIAL_ATTACK inserted after 10 MOD_GAS). */
    int w = es->index ? CODOL_319WeaponFromEngine((unsigned)es->weapon) : 0;
    int mod = es->eventParm;
    uint32_t attacker = (uint32_t)es->attackerEntityNum;
    if (es->otherEntityNum < 0 || es->otherEntityNum > 18 || mod < 0 ||
        mod > 99)
      return 0;
    if (es->attackerEntityNum < 0 || es->attackerEntityNum > 18)
      attacker = 2046;
    if (mod >= 11)
      mod += 2;
    sv_319_set(e, 132, (uint32_t)es->otherEntityNum);
    sv_319_set(e, 136, attacker);
    sv_319_set(e, CODOL_319_ES_EVENT_PARM,
               w > 0 && w < 1700 ? (uint32_t)w : 1700u + (uint32_t)mod);
  } else if (type >= CODOL_319_ET_EVENTS) {
    unsigned ev = (unsigned)type - CODOL_319_ET_EVENTS;
    uint32_t p = sv_319_get(e, CODOL_319_ES_EVENT_PARM);
    if (!SV_319EventParam(ev, (unsigned)(es->eType - ET_EVENTS),
                          es->otherEntityNum, (int)recipient, p, &p))
      return 0;
    sv_319_set(e, CODOL_319_ES_EVENT_PARM, p);
    /* Weapon fire temp events (41 EV_FIRE_WEAPON, 42 EV_FIRE_WEAPON_LASTSHOT,
     * e.g. AI magicBullet): retail CG_EntityEvent reads es->weapon (+216) for
     * 3D directional fire sound and muzzle flash. Remap engine index -> 3.19 ID. */
    if ((ev == 41u || ev == 42u) && es->weapon > 0) {
      int owner = (es->otherEntityNum >= 0 && es->otherEntityNum < MAX_CLIENTS)
                      ? es->otherEntityNum
                      : -1;
      int w = CODOL_319WeaponForWorldGun(owner, (unsigned)es->weapon);
      if (w <= 0)
        w = CODOL_319WeaponFromEngine((unsigned)es->weapon);
      sv_319_set(e, CODOL_319_ES_WEAPON, w > 0 ? (uint32_t)w : 0u);
    }
    /* Bullet impact / tracer temp events (82 EV_BULLET_TRACER, 83 EV_BULLET_HIT,
     * 86/87 EV_BULLET_HIT_CLIENT_SMALL/LARGE): retail CG_EntityEvent (0x5359e4)
     * passes es->weapon (+216) to sub_59ADB0 to resolve the shooter's WeaponDef
     * and tracerDef. Remap from engine weapon index to 3.19 weapon ID. */
    if ((ev == 82u || ev == 83u || ev == 86u || ev == 87u) && es->weapon > 0) {
      int w = (es->otherEntityNum >= 0 && es->otherEntityNum < MAX_CLIENTS)
                  ? CODOL_319WeaponForClient(es->otherEntityNum,
                                             (unsigned)es->weapon)
                  : CODOL_319WeaponFromEngine((unsigned)es->weapon);
      if (w <= 0)
        w = CODOL_319WeaponFromEngine((unsigned)es->weapon);
      sv_319_set(e, CODOL_319_ES_WEAPON, w > 0 ? (uint32_t)w : 0u);
    }
    /* Explosion temp events (98 EV_GRENADE_EXPLODE, 101/102 EV_ROCKET_EXPLODE,
     * 103 EV_FLASHBANG_EXPLODE, 104/105 EV_CUSTOM_EXPLODE, 107 EV_DUD_EXPLODE,
     * 108 EV_DUD_IMPACT, 109 EV_TROPHY_EXPLODE): retail CG_EntityEvent
     * (0x532910) resolves WeaponDef from es->weapon (+216) for
     * projExplosionEffect/projExplosionSound. CODOL_QASeedEntity seeded C1's
     * weapon ID; remap from engine weapon index to 3.19 weapon ID. */
    if ((ev == 98u || ev == 101u || ev == 102u || ev == 103u || ev == 104u ||
         ev == 105u || ev == 107u || ev == 108u || ev == 109u) &&
        es->weapon > 0) {
      int w = CODOL_319WeaponFromEngine((unsigned)es->weapon);
      sv_319_set(e, CODOL_319_ES_WEAPON, w > 0 ? (uint32_t)w : 0u);
    }
  } else {
    uint32_t v;
    /* 12 = turret (sentry, SAM), 14 = plane (UAV, Harrier, AC-130, Stealth
     * Bomber): their model is at +156 (10 bits, engine +152). Remap to 3.19's
     * net-const model numbering so the client draws them. */
    if ((type == 0 || type == 2 || type == 12 || type == 14) && !brush &&
        (v = sv_319_get(e, 156)) != 0) {
      if (!(v = SV_319Model(v)))
        return 0; /* a model the client cannot name */
      sv_319_set(e, 156, v);
    }
    if (type == 12 && es->number >= 0 && es->number < MAX_GENTITIES) {
      /* A carried sentry is moved by its script every server frame (origin /
       * angles set outright), which leaves both trajectories stationary: the
       * client then draws it at the newest snapshot's spot and it steps along
       * beside its carrier. As an interpolated trajectory (1, what players use)
       * the client blends between the two snapshots. Only while carried; a
       * placed turret stays as the engine wrote it. codol_319CarryLerp 0 sends
       * it as before (2026-11-28). */
      const gentity_t *tg = SV_GentityNum(es->number);
      static const cvar_t *lerp;
      if (!lerp)
        lerp = Cvar_RegisterBool(
            "codol_319CarryLerp", qtrue, 0,
            "Send a carried sentry's position as an interpolated trajectory");
      if (lerp->boolean && tg && tg->pTurretInfo &&
          tg->pTurretInfo->sentryCarried) {
        if (sv_319_get(e, 12) == 0)
          sv_319_set(e, 12, 1);
        if (sv_319_get(e, 48) == 0)
          sv_319_set(e, 48, 1);
      }
    }
    if (type == 3) {
      /* dropped weapon: 3.19's item +156 is a 12-bit weapon id, composed ids
       * included, so a gun its dropper held composed (parts, camo) is sent as
       * that player's composed id (captured at Drop_Weapon); otherwise plain */
      unsigned engine_weapon = CODOL_ItemIndexWeapon(es->index);
      int w = SV_319DroppedWeaponId(es->number, engine_weapon);
      if (w <= 0)
        return 0;
      sv_319_set(e, 156, (uint32_t)w);
    }
    if ((v = sv_319_get(e, CODOL_319_ES_WEAPON)) != 0) {
      /* a corpse keeps its player's gun as that player had it (composed: parts,
       * camo), not the plain base */
      int w =
          !es->weapon ? 0
          : type == 2 && es->clientNum >= 0 && es->clientNum < MAX_CLIENTS
              ? CODOL_319WeaponForClient(es->clientNum, (unsigned)es->weapon)
              : CODOL_319WeaponFromEngine((unsigned)es->weapon);
      if (type == 13 || type == 15)
        sv_319_set(e, CODOL_319_ES_WEAPON,
                   (v & 0xFFFF0000u) | (w > 0 ? ((uint32_t)w & 0xFFFFu) : 0u));
      else
        sv_319_set(e, CODOL_319_ES_WEAPON, w > 0 ? (uint32_t)w : 0);
      if (type == 2) {
        static const cvar_t *w104c;
        if (!w104c)
          w104c = Cvar_FindVar("codol_319EntityWeapon104");
        if (w104c && w104c->integer)
          sv_319_set(e, 104, w > 0 ? (uint32_t)w & 0xFFFFu : 0);
      }
    }
    if (type == 6 && !brush) {
      /* script mover: model at +92, weapon at +104 (a player's world gun on its
       * hand tag). For a world-weapon mover, retail sub_51FE00 builds the DObj
       * from +104 (weaponIndex), not +92 (tag_origin), so never drop the mover
       * if tag_origin is absent from 3.19's model table. */
      if ((v = sv_319_get(e, 92)) != 0) {
        v = SV_319Model(v);
        if (!v && !es->lerp.u.scriptMover.weaponIndex)
          return 0;
      }
      sv_319_set(e, 92, v);
      if (es->lerp.u.scriptMover.weaponIndex) {
        /* A player's gun in third person is only ever this linked mover: 3.19's
         * player DObj attach callback (cgame 0x4534A0) adds the knife /
         * left-hand models alone, and the mover draws its +104 weapon through
         * sub_51FE00, which builds parts only for a composed ("*") weapon. A
         * plain 3.19 id draws the record's shared placeholder model, i.e.
         * nothing: no one was seen holding a gun (2026-11-18). So the gun goes
         * out as its owner's composed id, the one that player's own view uses
         * (11 bits here).
         *
         * Always read owner and tag from the entity state's own
         * archived/captured link first: during a killcam (archived == 1), the
         * victim (and any player who died or switched weapons since the
         * archived frame) already freed or recycled its live world-weapon
         * mover, so querying live owners[] returned -1 -> plain weapon id
         * (invisible) and raw C1 link tag (unattached). */
        unsigned engine_weapon = (unsigned)es->lerp.u.scriptMover.weaponIndex;
        unsigned link_info = 0;
        float link_origin[3], link_angles[3];
        int owner = -1;
        int link_parent = -1;
        const char *tag_name = NULL;
        if (CODOL_EntityStateLink(es, &link_info, link_origin, link_angles) &&
            (link_info & 0xFFFFu) > 0) {
          unsigned parent = (link_info & 0xFFFFu) - 1u;
          unsigned c1_tag = (link_info >> 16) & 0xFFu;
          if (parent < ENTITYNUM_WORLD)
            link_parent = (int)parent;
          if (parent < MAX_CLIENTS)
            owner = (int)parent;
          else if (parent < ENTITYNUM_WORLD) {
            unsigned podium_client = 0, podium_flags = 0;
            uint32_t podium_rf = 0;
            const gentity_t *pent = SV_GentityNum((int)parent);
            if (pent && pent->r.inuse &&
                CODOL_EntityStatePodiumClone(&pent->s, &podium_client,
                                             &podium_flags, &podium_rf) &&
                podium_client > 0 && podium_client <= MAX_CLIENTS)
              owner = (int)(podium_client - 1u);
          }
          if (c1_tag > 0 && c1_tag < CODOL_TAG_SLOTS)
            tag_name = CODOL_GetEffectiveConfigstring(
                CODOL_ServerConfigstrings(),
                CODOL_ServerInheritedConfigstrings(), CODOL_CS_TAGS + c1_tag);
        }
        if (!archived) {
          if (owner < 0)
            owner = CODOL_PlayerWorldWeaponOwner((unsigned)es->number);
          if (link_parent < 0 && owner >= 0)
            link_parent = owner;
          if (!tag_name || !tag_name[0])
            tag_name = CODOL_PlayerWorldWeaponTag((unsigned)es->number);
        }
        int w = CODOL_319WeaponForWorldGun(owner, engine_weapon);
        if (w <= 0 || w > 0x7FF)
          w = CODOL_319WeaponFromEngine(engine_weapon);
        if (owner >= 0)
          SV_319TraceWeapon(2, owner, engine_weapon, w);
        sv_319_set(e, 104, w > 0 ? (uint32_t)w : 0);
        /* Link word +236 (C1 0x0e8: parent + 1 | tag << 16, bit 25 = no
         * tag). 3.19 places a linked mover on its parent's tag every client
         * frame (cgame 0x523950), the tag named by configstring 12248 + tag:
         * 3.19's own link-tag range (its G code 0x4EAAD0 registers there),
         * where the server's C1 tag slot named nothing. The hand tags are
         * published at 12248 + 253.. (codol_configstrings.c). Unlinked, the gun
         * followed the hand at snapshot rate and lagged behind the body's bob
         * (2026-11-18). codol_319WorldGunLink 0 sends it unlinked. */
        if (link_parent >= 0) {
          int tag = CODOL_319LinkTag(tag_name);
          uint32_t word = sv_319_get(e, 236);
          if (owner >= 0 && owner == viewed_client && tag <= 0)
            return 0; /* unlinked it would hang at the camera */
          /* The gun of the player this view looks through (yourself, or whom
           * you follow) always goes out linked: 3.19's mover draw (cgame
           * 0x522040) skips a gun whose parent is the view player unless the
           * camera is third person, and draws it on that player's hand
           * otherwise. Actor world guns (link_parent >= MAX_CLIENTS) also link
           * to tag_weapon_right so soldiers visibly hold their modular firearms. */
          if (((owner >= 0 && owner == viewed_client) ||
               link_parent >= MAX_CLIENTS ||
               SV_QA_FLAG("codol_319WorldGunLink")) &&
              tag > 0)
            word = (word & ~(UINT32_C(0xFFFFFF) | (UINT32_C(2) << 24))) |
                   (uint32_t)(link_parent + 1) | (uint32_t)tag << 16;
          else
            word &= ~(UINT32_C(0xFFFFFF) | (UINT32_C(2) << 24));
          sv_319_set(e, 236, word);
        }
      }
    }
    if ((type == 8 || type == 9) && (v = sv_319_get(e, 228)) != 0) {
      /* 3.19 CG_StartFx (0x525990, shared by ET_FX type 8 and ET_LOOP_FX type
       * 9) reads the 9-bit fxId from nextState+0x58 (offset 88, centity+0x14C),
       * not C1's un1 (+228). For ET_LOOP_FX (CG_LoopFx 0x525F20), cullDist sits
       * at +92 and period at +96 (shifted +4 from C1's +88/+92). */
      if (!(v = SV_319Effect(v)))
        return 0;
      if (type == 9) {
        uint32_t cull = sv_319_get(e, 88);
        uint32_t period = sv_319_get(e, 92);
        sv_319_set(e, 92, cull);
        sv_319_set(e, 96, period);
      }
      sv_319_set(e, 88, v);
      sv_319_set(e, 228, 0);
    }
    if (type == 2) { /* corpse legs / torso */
      sv_319_set(e, CODOL_319_ES_LEGS,
                 CODOL_319PlayerAnim(sv_319_get(e, CODOL_319_ES_LEGS)));
      sv_319_set(e, CODOL_319_ES_TORSO,
                 CODOL_319PlayerAnim(sv_319_get(e, CODOL_319_ES_TORSO)));
    }
    if (type == 19) {
      /* actor: its model also sits at +156 on the entity (10 bits), in the
       * client's numbering; +96 (5 bits) is its composition slot and is kept;
       * its animation words (xor-delta words 100..108, +112, legs / torso) hold
       * engine animation numbers 3.19's trees do not share, so they stay 0 for
       * now (a wrong index would play whatever the client's tree holds there)
       */
      static const unsigned anim_words[] = {
          100, 104, 108, 112, CODOL_319_ES_LEGS, CODOL_319_ES_TORSO};
      unsigned w;
      if ((v = sv_319_get(e, 156)) != 0) {
        if (!(v = SV_319Model(v)))
          return 0;
        sv_319_set(e, 156, v);
      }
      for (w = 0; w < sizeof(anim_words) / sizeof(anim_words[0]); ++w)
        sv_319_set(e, anim_words[w], 0);
    }
    if (type == 21) {
      /* actor corpse (retail 3.19 sub_530AF0 / sub_530E70 / sub_52FBE0):
       * +88 = corpseSlot (byte 0) | treeSelector (byte 1) | bodyModel319 (hi16)
       * +108 / +112 (-56) = four 10-bit 3.19 attachment model indices. */
      uint32_t w88 = sv_319_get(e, 88);
      uint32_t p108 = sv_319_get(e, 108), p112 = sv_319_get(e, 112);
      unsigned slot = w88 & 0xFFu, tree = (w88 >> 8) & 0xFFu;
      unsigned body = SV_319Model((w88 >> 16) & 0xFFFFu);
      unsigned a0, a1, a2, a3;
      if (!body || body > 1023u || slot >= 32u || tree >= 5u)
        return 0;
      sv_319_set(e, 88, slot | (tree << 8) | (body << 16));
      a0 = SV_319Model(p108 & 0xFFFFu);
      a1 = SV_319Model((p108 >> 16) & 0xFFFFu);
      a2 = SV_319Model(p112 & 0xFFFFu);
      a3 = SV_319Model((p112 >> 16) & 0xFFFFu);
      if (a0 > 1023u)
        a0 = 0;
      if (a1 > 1023u)
        a1 = 0;
      if (a2 > 1023u)
        a2 = 0;
      if (a3 > 1023u)
        a3 = 0;
      sv_319_set(e, 108, a0 | (a1 << 16));
      sv_319_set(e, 112, a2 | (a3 << 16));
    }
    if (type == 13 || type == 15) {
      /* helicopter / vehicle. +88 is (definition << 4 | instance); the engine's
       * definition number names a vehicle configstring of its own, while 3.19
       * numbers its vehicle definitions as net-consts (cobra_mp, pavelow_mp,
       * littlebird_mp, rc_car_medium_mp ...), so the definition goes by name.
       * The visual model (+232, low word) the same, like every other entity
       * model. A vehicle 3.19 does not know is not sent (an unmapped definition
       * crashed the QA client). */
      uint32_t ident = sv_319_get(e, 88), visual = sv_319_get(e, 232);
      const char *vname = (ident >> 4)
                              ? CODOL_GetEffectiveConfigstring(
                                    CODOL_ServerConfigstrings(),
                                    CODOL_ServerInheritedConfigstrings(),
                                    CODOL_CS_VEHICLES + (ident >> 4))
                              : NULL;
      int vid = CODOL_319VehicleId(vname);
      unsigned model;
      if (vid <= 0) {
        static char last_dropped[48];
        if (strncmp(last_dropped, vname ? vname : "",
                    sizeof(last_dropped) - 1)) {
          snprintf(last_dropped, sizeof(last_dropped), "%s",
                   vname ? vname : "");
          Com_Printf(CON_CHANNEL_SERVER,
                     "3.19: vehicle definition '%s' (entity %d) is not a 3.19 "
                     "net-const; not sent\n",
                     vname ? vname : "?", es->number);
        }
        return 0;
      }
      sv_319_set(e, 88, ((uint32_t)vid << 4) | (ident & 0xFu));
      if ((visual & 0xFFFFu) != 0) {
        if (!(model = SV_319Model(visual & 0xFFFFu)))
          return 0;
        sv_319_set(e, 232, (visual & 0xFFFF0000u) | model);
      }
    }
  }
  /* looping sound (engine +0x8c, 3.19 +144): a dynamic sound slot or none */
  if (sv_319_get(e, CODOL_LOOP_SOUND_ENTITY_FIELD + 4))
    sv_319_set(e, CODOL_LOOP_SOUND_ENTITY_FIELD + 4,
               SV_319Sound(sv_319_get(e, CODOL_LOOP_SOUND_ENTITY_FIELD + 4)));
  if (type < CODOL_319_ET_EVENTS) {
    SV_319Events(es, (int)recipient, e);
    /* The 3.19 compass-disc events read the disc centre from wire field +132
     * of the emitting entity. Model-less script-model anchors carry their own
     * entity number in otherEntityNum; copy it after the generic field map
     * (which leaves +132 zero for script movers). */
    if (SV_319HasDmzCompassEvent(es))
      sv_319_set(e, 132, (uint32_t)es->otherEntityNum);
  }
  return 1;
}

extern void SV_CodolTraceAckPublication(client_t *cl, const char *kind,
                                        int packet, int wireAck,
                                        qboolean transmitted,
                                        qboolean recovered);
/* Readiness describes a completed native snapshot, live or archived. The
 * gameplay converter validates the sequence-matched captured channels. */
static unsigned char codol_snapshot_ready[MAX_CLIENTS];
static uint32_t codol_snapshot_sequence[MAX_CLIENTS];
#define SV_WIRE_SERVERCOMMAND 1
#define SV_WIRE_EOF 5
#else
#define SV_SEND_HUFFMAN
#define SV_WIRE_SERVERCOMMAND svc_serverCommand
#define SV_WIRE_EOF svc_EOF
#endif
/*
=============================================================================

Delta encode a client frame onto the network channel

A normal server packet will look like:

4	sequence number (high bit set if an oversize fragment)
<optional reliable commands>
1	svc_snapshot
4	last client reliable command
4	serverTime
1	lastframe for delta compression
1	snapFlags
1	areaBytes
<areabytes>
<playerstate>
<packetentities>

=============================================================================
*/

/*
==================
SV_UpdateServerCommandsToClient

(re)send all server commands the client hasn't acknowledged yet
==================
*/
__cdecl void SV_UpdateServerCommandsToClient(client_t *client, msg_t *msg) {
  int i;
  //	extclient_t* extcl = &svs.extclients[ client - svs.clients ];

  // write any unacknowledged serverCommands
  for (i = client->reliableAcknowledge + 1; i <= client->reliableSequence;
       i++) {
    MSG_WriteByte(msg, SV_WIRE_SERVERCOMMAND);
    MSG_WriteLong(msg, i);
    // MSG_WriteString( msg, extcl->reliableCommands[ i & (
    // MAX_RELIABLE_COMMANDS - 1 ) ].command );
    MSG_WriteString(
        msg, client->reliableCommands[i & (MAX_RELIABLE_COMMANDS - 1)].command);
  }

  client->reliableSent = client->reliableSequence;
}

void SV_UpdateServerCommandsToClientRecover(client_t *client, msg_t *msg) {
  int i;
  int cmdlen;

  for (i = client->reliableAcknowledge + 1; i <= client->reliableSequence;
       i++) {

    cmdlen = strlen(
        client->reliableCommands[i & (MAX_RELIABLE_COMMANDS - 1)].command);

    if (cmdlen + msg->cursize + 6 >= msg->maxsize)
      break;

    MSG_WriteByte(msg, SV_WIRE_SERVERCOMMAND);
    MSG_WriteLong(msg, i);
    MSG_WriteString(
        msg, client->reliableCommands[i & (MAX_RELIABLE_COMMANDS - 1)].command);
  }
  if (i - 1 > client->reliableSent)
    client->reliableSent = i - 1;
}

#ifdef CODOL_SERVER
void CODOL_ResetClientOriginPolicy(unsigned slot) { (void)slot; }
/* C1 MSG_WriteDeltaPlayerstate 0x5a619b..0x5a6238 suppresses the origin only
 * when the reported prediction has the exact outgoing commandTime and is
 * within 0.1 units of the authoritative result.  A missing delta base cannot
 * safely suppress it: C1's refill falls back to that base on a prediction-ring
 * miss, which is how a single missed spawn seed persisted as (0,0,0). */
/* 2026-09-16 sniper-sway investigation: every frame this returns 1 republishes
 * the whole hint-3 group -- origin, velocity, viewangles AND bobCycle -- with a
 * zero delta base, i.e. it overrides the client's own prediction. C1 draws the
 * scoped weapon's sway from ps->bobCycle (0x00424d90, gated on WeaponDef+0x694,
 * so scoped weapons only), so a forced hint-3 frame lands directly on a
 * sniper's scope. The counters name which gate fires; the sum is printed once
 * per second per client so a live session says whether the cause is the
 * commandTime handshake or a genuine pmove divergence. */
/* src/codol/player/codol_pmove_trace.c -- the per-command decomposition of the
 * very disagreement this gate acts on.  It is driven from here, and only from
 * here, so that its divergence count is by construction the `toofar` count. */
void CODOL_PmoveTraceReport(unsigned client, const float *serverOrigin,
                            const float *predictedOrigin, int predictedTime);
/* src/codol/snapshot/codol_snapshot_pacing.c -- measures how evenly this
 * server consumes usercmds, in the only units the client can see: the
 * per-snapshot advance of the published ps.commandTime. */
void CODOL_PacingSnapshot(unsigned client, int psCommandTime, int serverTime,
                          int rateDelayed);

typedef struct {
  unsigned total, sent, no_base, not_active, follow, viewlock, intermission;
  unsigned no_pred_time, time_mismatch, too_far;
  float worst_dist, last_dist;
  int last_pred_time, last_cmd_time;
} codol_rov_stats_t;
static codol_rov_stats_t codol_rov_stats[MAX_CLIENTS];
static int CODOL_ReadOriginVelocityFlag(unsigned slot, const client_t *client,
                                        const clientSnapshot_t *frame,
                                        int has_base) {
  const playerState_t *ps = &frame->ps;
  codol_rov_stats_t *st;
  float dx, dy, dz, d2;
  if (slot >= MAX_CLIENTS)
    return 1;
  st = &codol_rov_stats[slot];
  ++st->total;
  st->last_pred_time = client->predictedOriginServerTime;
  st->last_cmd_time = ps->commandTime;
  if (!has_base) {
    ++st->no_base;
    ++st->sent;
    return 1;
  }
  if (client->state != CS_ACTIVE) {
    ++st->not_active;
    ++st->sent;
    return 1;
  }
  if (ps->otherFlags & POF_FOLLOW) {
    ++st->follow;
    ++st->sent;
    return 1;
  }
  if (ps->viewlocked_entNum != ENTITYNUM_NONE) {
    ++st->viewlock;
    ++st->sent;
    return 1;
  }
  if (ps->pm_type == 6) {
    ++st->intermission;
    ++st->sent;
    return 1;
  }
  if (client->predictedOriginServerTime <= 0) {
    ++st->no_pred_time;
    ++st->sent;
    return 1;
  }
  if (client->predictedOriginServerTime != ps->commandTime) {
    ++st->time_mismatch;
    ++st->sent;
    return 1;
  }
  dx = ps->origin[0] - client->predictedOrigin[0];
  dy = ps->origin[1] - client->predictedOrigin[1];
  dz = ps->origin[2] - client->predictedOrigin[2];
  d2 = dx * dx + dy * dy + dz * dz;
  st->last_dist = d2 > 0.0f ? (float)sqrt((double)d2) : 0.0f;
  if (st->last_dist > st->worst_dist)
    st->worst_dist = st->last_dist;
  if (CODOL_TRACE_ON())
    CODOL_PmoveTraceReport(slot, ps->origin, client->predictedOrigin,
                           ps->commandTime);
  if (d2 > 0.01f) {
    ++st->too_far;
    ++st->sent;
    return 1;
  }
  return 0;
}
static void CODOL_ReportOriginVelocityFlag(unsigned slot) {
  static int last[MAX_CLIENTS];
  codol_rov_stats_t *st;
  if (slot >= MAX_CLIENTS)
    return;
  st = &codol_rov_stats[slot];
  if (!st->total)
    return;
  if (!CODOL_TRACE_ON())
    return;
  if (svs.time - last[slot] < 1000 && svs.time >= last[slot])
    return;
  last[slot] = svs.time;
  Com_Printf(
      CON_CHANNEL_SERVER,
      "CoDOL rov: client %u sent %u/%u (nobase %u inactive %u follow %u "
      "viewlock %u "
      "interm %u nopredtime %u timemismatch %u toofar %u) dist %.3f worst %.3f "
      "predTime %d cmdTime %d\n",
      slot, st->sent, st->total, st->no_base, st->not_active, st->follow,
      st->viewlock, st->intermission, st->no_pred_time, st->time_mismatch,
      st->too_far, (double)st->last_dist, (double)st->worst_dist,
      st->last_pred_time, st->last_cmd_time);
  memset(st, 0, sizeof(*st));
}
#endif
__cdecl void SV_WriteSnapshotToClient(client_t *client, msg_t *msg) {
#ifdef CODOL_SERVER
  /* Both the direct sender and batched sender reach this function. A zombie
   * retains reliable disconnect commands but has no gameplay frame. */
  if (client->state == CS_ZOMBIE)
    return;
  unsigned slot = (unsigned)(client - svsHeader.clients);
  uint32_t sequence = (uint32_t)client->netchan.outgoingSequence;
  const codol_native_frame_t *native = CODOL_ClientNativeFrame(slot, sequence);
  const codol_animcmd_t *commands;
  size_t command_count;
  unsigned flags = (unsigned)svsHeader.snapFlagServerBit;
  uint32_t acknowledged;
  int rov;
  codol_delta_context_t context = {svsHeader.time, {0, 0, 0}, 0, 0};
  clientSnapshot_t *frame = &client->frames[sequence & PACKET_MASK];
  frame->var_03 = svsHeader.time;
  if (CODOL_TRACE_ON())
    CODOL_PacingSnapshot(slot, frame->ps.commandTime, svs.time,
                         (int)client->rateDelayed);
  if (client->rateDelayed)
    flags |= 1;
  if (client->state == CS_ACTIVE)
    client->unksnapshotvar = 1;
  else if (client->state != CS_ZOMBIE)
    client->unksnapshotvar = 0;
  if (!client->unksnapshotvar)
    flags |= 2;
  if (!native) {
    static char why[200];
    snprintf(why, sizeof(why),
             "no native frame for sequence %u (ready %u, ready sequence %u, "
             "builder: %s)",
             sequence, (unsigned)codol_snapshot_ready[slot],
             codol_snapshot_sequence[slot],
             codol_frame_failure ? codol_frame_failure : "none");
    codol_snapshot_failure = why;
    msg->overflowed = qtrue;
    return;
  }
  commands = CODOL_NativeFrameCommands(native, &command_count);
  acknowledged = client->state == CS_ACTIVE && client->deltaMessage > 0
                     ? (uint32_t)client->deltaMessage
                     : 0;
  rov = CODOL_ReadOriginVelocityFlag(
      slot, client, frame,
      CODOL_ClientSnapshotHasBase(slot, acknowledged, sequence, flags));
  CODOL_ReportOriginVelocityFlag(slot);
  CODOL_PrepareClientSnapshot(slot, msg, CODOL_NativeFrameState(native),
                              acknowledged, CODOL_NativeFrameUpdates(native),
                              commands, command_count, flags, rov, &context);
  if (CODOL_TRACE_ON() && com_developer && com_developer->integer) {
    static int last_report[MAX_CLIENTS];
    if (slot < MAX_CLIENTS && svs.time - last_report[slot] >= 1000) {
      const codol_snapshot_state_t *debug_state =
          CODOL_NativeFrameState(native);
      int debug_ent0 = -1;
      size_t debug_i;
      for (debug_i = 0; debug_state && debug_i < debug_state->entity_count;
           ++debug_i)
        if (debug_state->entities[debug_i].number == 0) {
          debug_ent0 = (int)debug_state->entities[debug_i].type;
          break;
        }
      last_report[slot] = svs.time;
      Com_DPrintf(CON_CHANNEL_SERVER,
                  "CoDOL snapshot clock: client %u seq %u ack %d delta %d gap "
                  "%d server %d command %d lastcmd %d age %d rov %d flags 0x%x "
                  "stance %d vh %.1f/%d lerp %d/%d/%d ent0 %d pof 0x%x\n",
                  slot, sequence, client->messageAcknowledge,
                  client->deltaMessage, (int)sequence - client->deltaMessage,
                  svsHeader.time, frame->ps.commandTime,
                  client->lastUsercmd.serverTime,
                  svsHeader.time - frame->ps.commandTime, rov, flags,
                  frame->ps.pm_flags & 3, frame->ps.viewHeightCurrent,
                  frame->ps.viewHeightTarget, frame->ps.viewHeightLerpTime,
                  frame->ps.viewHeightLerpTarget, frame->ps.viewHeightLerpDown,
                  debug_ent0, (unsigned)frame->ps.otherFlags);
    }
  }
#else

  snapshotInfo_t snapInfo;
  int lastframe;
  int from_num_entities;
  int newindex, oldindex, newnum, oldnum;
  clientState_t *newcs, *oldcs;
  entityState_t *newent, *oldent;
  clientSnapshot_t *frame, *oldframe;
  int i;
  int snapFlags;
  int var_x, from_first_entity, from_num_clients, from_first_client;

  snapInfo.clnum = client - svsHeader.clients;
  snapInfo.client = (void *)client;
  snapInfo.snapshotDeltaTime = 0;
  snapInfo.fromBaseline = 0;
  snapInfo.archived = 0;

  frame = &client->frames[client->netchan.outgoingSequence & PACKET_MASK];
  frame->var_03 = svsHeader.time;

  if (client->deltaMessage <= 0 || client->state != CS_ACTIVE) {
    oldframe = NULL;
    lastframe = 0;
    var_x = 0;

  } else if (client->netchan.outgoingSequence - client->deltaMessage >=
             PACKET_BACKUP - 3) {
    Com_DPrintf(CON_CHANNEL_SERVER,
                "%s: Delta request from out of date packet.\n", client->name);
    oldframe = NULL;
    lastframe = 0;
    var_x = 0;

  } else if (client->demoDeltaFrameCount <= 0 && client->demorecording) {

    oldframe = NULL;
    lastframe = 0;
    var_x = 0;
    client->demowaiting = qfalse;
    Com_DPrintf(CON_CHANNEL_SERVER,
                "Force a nondelta frame for %s for demo recording\n",
                client->name);

    if (client->demoMaxDeltaFrames < 1024) {
      client->demoMaxDeltaFrames <<= 1;
    }
    client->demoDeltaFrameCount = client->demoMaxDeltaFrames;

  } else {
    oldframe = &client->frames[client->deltaMessage & PACKET_MASK];
    lastframe = client->netchan.outgoingSequence - client->deltaMessage;
    var_x = oldframe->var_03;
    client->demoDeltaFrameCount--;

    if (oldframe->first_entity <
        svsHeader.nextSnapshotEntities - svsHeader.numSnapshotEntities) {
      Com_DPrintWarning(CON_CHANNEL_SERVER,
                        "%s: Delta request from out of date entities - delta "
                        "against entity %i, oldest is %i, current is %i.  "
                        "Their old snapshot had %i entities in it\n",
                        client->name, oldframe->first_entity,
                        svs.nextSnapshotEntities - svs.numSnapshotEntities,
                        svs.nextSnapshotEntities, oldframe->num_entities);
      oldframe = NULL;
      lastframe = 0;
      var_x = 0;

    } else if (oldframe->first_client <
               svsHeader.nextSnapshotClients - svsHeader.numSnapshotClients) {

      Com_DPrintWarning(CON_CHANNEL_SERVER,
                        "%s: Delta request from out of date clients - delta "
                        "against client %i, oldest is %i, current is %i.  "
                        "Their old snapshot had %i clients in it\n",
                        client->name, oldframe->first_client,
                        svs.nextSnapshotClients - svs.numSnapshotClients,
                        svs.nextSnapshotClients, oldframe->num_clients);
      oldframe = NULL;
      lastframe = 0;
      var_x = 0;
    }
  }

  MSG_WriteByte(msg, svc_snapshot);
  MSG_WriteLong(msg, svsHeader.time);
  MSG_WriteByte(msg, lastframe);
  snapInfo.snapshotDeltaTime = var_x;

  snapFlags = svsHeader.snapFlagServerBit;

  if (client->rateDelayed) {
    snapFlags |= 1;
  }

  if (client->state == CS_ACTIVE) {

    client->unksnapshotvar = 1;

  } else {
    if (client->state != CS_ZOMBIE) {
      client->unksnapshotvar = 0;
    }
  }

  if (!client->unksnapshotvar) {
    snapFlags |= 2;
  }

  MSG_WriteByte(msg, snapFlags);

  if (oldframe) {
    MSG_WriteDeltaPlayerstate(&snapInfo, msg, svsHeader.time, &oldframe->ps,
                              &frame->ps);
    from_num_entities = oldframe->num_entities;
    from_first_entity = oldframe->first_entity;
    from_num_clients = oldframe->num_clients;
    from_first_client = oldframe->first_client;
  } else {
    MSG_WriteDeltaPlayerstate(&snapInfo, msg, svsHeader.time, 0, &frame->ps);
    from_num_entities = 0;
    from_first_entity = 0;
    from_num_clients = 0;
    from_first_client = 0;
  }

  MSG_ClearLastReferencedEntity(msg);

  newindex = 0;
  oldindex = 0;

  //    Com_Printf(CON_CHANNEL_SERVER,"Delta client: %i:\n", snapInfo.clnum);

  while (newindex < frame->num_entities || oldindex < from_num_entities) {
    if (newindex >= frame->num_entities) {
      newnum = 9999;
      newent = NULL;
    } else {
      newent = &svsHeader.snapshotEntities[(frame->first_entity + newindex) %
                                           svsHeader.numSnapshotEntities];
      newnum = newent->number;
    }

    if (oldindex >= from_num_entities) {
      oldnum = 9999;
      oldent = NULL;
    } else {
      oldent = &svsHeader.snapshotEntities[(from_first_entity + oldindex) %
                                           svsHeader.numSnapshotEntities];
      oldnum = oldent->number;
    }

    if (newnum == oldnum) {
      // delta update from old position
      // because the force parm is qfalse, this will not result
      // in any bytes being emited if the entity has not changed at all
      //		Com_Printf(CON_CHANNEL_SERVER,"^2Delta Update Entity -
      // New delta: %i Old delta: %i\n", newent->number, oldent->number);
      MSG_WriteDeltaEntity(&snapInfo, msg, svsHeader.time, oldent, newent,
                           qfalse);
      oldindex++;
      newindex++;
      continue;
    }

    if (newnum < oldnum) {
      // this is a new entity, send it from the baseline
      snapInfo.fromBaseline = 1;
      //		Com_Printf(CON_CHANNEL_SERVER,"Delta Add Entity: %i\n",
      // newent->number);
      MSG_WriteDeltaEntity(&snapInfo, msg, svsHeader.time,
                           &svsHeader.svEntities[newnum].baseline.s, newent,
                           qtrue);
      snapInfo.fromBaseline = 0;
      newindex++;
      continue;
    }

    if (newnum > oldnum) {
      // the old entity isn't present in the new message
      //		Com_Printf(CON_CHANNEL_SERVER,"Delta Remove Entity:
      //%i\n", oldent->number);
      MSG_WriteDeltaEntity(&snapInfo, msg, svsHeader.time, oldent, NULL, qtrue);
      oldindex++;
      continue;
    }
  }

  MSG_WriteEntityIndex(&snapInfo, msg, (MAX_GENTITIES - 1), GENTITYNUM_BITS);
  MSG_ClearLastReferencedEntity(msg);

  newindex = 0;
  oldindex = 0;

  while (newindex < frame->num_clients || oldindex < from_num_clients) {
    if (newindex >= frame->num_clients) {
      newnum = 9999;
      newcs = NULL;
    } else {

      newcs = &svsHeader.snapshotClients[(frame->first_client + newindex) %
                                         svsHeader.numSnapshotClients];
      newnum = newcs->clientIndex;
    }

    if (oldindex >= from_num_clients) {
      oldnum = 9999;
      oldcs = NULL;
    } else {

      oldcs = &svsHeader.snapshotClients[(from_first_client + oldindex) %
                                         svsHeader.numSnapshotClients];
      oldnum = oldcs->clientIndex;
    }

    if (newnum == oldnum) {
      // delta update from old position
      // because the force parm is qfalse, this will not result
      // in any bytes being emited if the entity has not changed at all
      MSG_WriteDeltaClient(&snapInfo, msg, svsHeader.time, oldcs, newcs,
                           qfalse);
      oldindex++;
      newindex++;
      continue;
    }

    if (newnum < oldnum) {
      MSG_WriteDeltaClient(&snapInfo, msg, svsHeader.time, NULL, newcs, qtrue);
      newindex++;
      continue;
    }

    if (newnum > oldnum) {
      MSG_WriteDeltaClient(&snapInfo, msg, svsHeader.time, oldcs, NULL, qtrue);
      oldindex++;
      continue;
    }
  }

  MSG_WriteBit0(msg);

  if (sv_padPackets->integer) {
    for (i = 0; i < sv_padPackets->integer; i++) {
      MSG_WriteByte(msg, 0); // svc_nop
    }
  }
#endif
}

void SV_WriteClientConfigInfo(msg_t *msg, client_t *cl, int messageNum) {
  // cl: client about which we write updates
  MSG_WriteByte(msg, svc_configclient);
  if (messageNum != -1) // Only in gamestate this will be -1
  {
    MSG_WriteLong(msg, messageNum);
  }
  MSG_WriteByte(msg, cl - svs.clients);
  MSG_WriteString(msg, cl->name);
  MSG_WriteString(msg, cl->clantag);
}

void SV_UpdateConfigData(client_t *cl, msg_t *msg) {
#ifdef CODOL_SERVER
  /* CoDOL acknowledges reliable commands, not IW4OL's config-data stream.
   * Player identity belongs in its clientState section. Sending the legacy
   * envelope here also eventually drops clients on an ACK they cannot send. */
  (void)cl;
  (void)msg;
#else
  int i;
  unsigned int index;

  if (cl->gamestateSent < 2) {
    return; // reset sent, need to wait till client has gamestate acknowledged
  }

  // cl: client to whom we write updates
  if (svs.configDataSequence - MAX_CONFIGDATACACHE >=
      cl->configDataAcknowledge) {
    cl->delayDropMsg = "svs.configDataSequence - MAX_CONFIGDATACACHE >= "
                       "cl->configDataAcknowledge";
    return;
  }

  if (svs.configDataSequence < cl->configDataAcknowledge) {
    cl->delayDropMsg = "svs.configDataSequence < cl->configDataAcknowledge";
    return;
  }
  for (i = cl->configDataAcknowledge + 1; i <= svs.configDataSequence; ++i) {
    //	Com_Printf(CON_CHANNEL_SERVER,"Write Data: %d, Sequence %d\n", i,
    // svs.configDataSequence);
    index = svs.changedConfigData[i % MAX_CONFIGDATACACHE];

    if (index < 64) {
      SV_WriteClientConfigInfo(msg, &svs.clients[index], i);
    }
  }

#endif
}

/*
====================
SV_RateMsec

Return the number of msec a given size message is supposed
to take to clear, based on the current rate
TTimo - use sv_maxRate or sv_dl_maxRate depending on regular or downloading
client
====================
*/
#define HEADER_RATE_BYTES 48 // include our header, IP header, and some overhead

static int SV_RateMsec(client_t *client, int messageSize) {
  int rate;
  int rateMsec;
  int maxRate;

#ifdef CODOL_SERVER
  /* CODOL_NetchanSubmit sends every fragment of a message in the same
   * frame, so charge all of it plus each fragment's header: a 4.3 KB full
   * frame used to be charged as 1.5 KB and went out as four back-to-back
   * packets at the full snapshot rate. */
  messageSize += HEADER_RATE_BYTES * ((messageSize - 1) / 1162);
#else
  // individual messages will never be larger than fragment size
  if (messageSize > 1500) {
    messageSize = 1500;
  }
#endif
  // low watermark for sv_maxRate, never 0 < sv_maxRate < 1000 (0 is no
  // limitation)
  if (sv_maxRate->integer && sv_maxRate->integer < 1000) {
    Cvar_SetInt(sv_maxRate, 1000);
  }
  rate = client->rate;
  maxRate = sv_maxRate->integer;

  if (maxRate) {
    if (maxRate < rate) {
      rate = maxRate;
    }
  }
  rateMsec = (messageSize + HEADER_RATE_BYTES) * 1000 / rate;

  return rateMsec;
}

void SV_TrackHuffmanCompression(int compsize, int uncompsize) {
  static int totaluncompbytes = 0;
  static int totalcompbytes = 0;
  static int nextnotifybytes = 0;

  totaluncompbytes += uncompsize;
  totalcompbytes += compsize;

  if (totalcompbytes > nextnotifybytes) {
    Com_Printf(CON_CHANNEL_SERVER, "Huffman compressionrate: %.2f\n",
               (float)totaluncompbytes / (float)totalcompbytes);
    nextnotifybytes += 1024 * 16;
  }
}

/*
=======================
SV_SendMessageToClient

Called by SV_SendClientSnapshot and SV_SendClientGameState
=======================
*/
__cdecl qboolean SV_SendMessageToClient(msg_t *msg, client_t *client) {
  int rateMsec;
#ifdef CODOL_SERVER
  clientSnapshot_t *attemptedFrame =
      &client->frames[client->netchan.outgoingSequence & PACKET_MASK];
  int oldSize = attemptedFrame->messageSize;
  unsigned oldSent = attemptedFrame->messageSent,
           oldAcked = attemptedFrame->messageAcked;
  if (msg->overflowed)
    return qfalse;
#endif

#ifdef SV_SEND_HUFFMAN
  byte svCompressBuf[4 * 65536];
  int len;
  *(int32_t *)svCompressBuf = *(int32_t *)msg->data;
  len = MSG_WriteBitsCompress(msg->data + 4, (byte *)svCompressBuf + 4,
                              msg->cursize - 4);
  //	SV_TrackHuffmanCompression(len, msg->cursize - 4);
  len += 4;
#endif
  if (client->delayDropMsg) {
    SV_DropClient(client, client->delayDropMsg);
#ifdef CODOL_SERVER
    return qfalse;
#endif
  }

  if (client->demorecording && !client->demowaiting &&
      client->demofile.handleFiles.file.o) {
#ifdef SV_SEND_HUFFMAN
    SV_WriteDemoMessageForClient(svCompressBuf, len, client);
#else
    SV_WriteDemoMessageForClient(msg->data, msg->cursize, client);
#endif
  }

  // record information about the message
#ifdef SV_SEND_HUFFMAN
  client->frames[client->netchan.outgoingSequence & PACKET_MASK].messageSize =
      len;
#else
  client->frames[client->netchan.outgoingSequence & PACKET_MASK].messageSize =
      msg->cursize;
#endif
  client->frames[client->netchan.outgoingSequence & PACKET_MASK].messageSent =
      Sys_Milliseconds();
  client->frames[client->netchan.outgoingSequence & PACKET_MASK].messageAcked =
      0xFFFFFFFF;

  // send the datagram
#ifdef SV_SEND_HUFFMAN
  SV_Netchan_Transmit(client, svCompressBuf, len);
#else
  if (!SV_Netchan_Transmit(client, msg->data, msg->cursize)) {
#ifdef CODOL_SERVER
    attemptedFrame->messageSize = oldSize;
    attemptedFrame->messageSent = oldSent;
    attemptedFrame->messageAcked = oldAcked;
    client->nextSnapshotTime = svs.time + client->snapshotMsec;
#endif
    return qfalse;
  }
#endif
  // set nextSnapshotTime based on rate and requested number of updates

  // local clients get snapshots every frame
  // TTimo - show_bug.cgi?id=491
  // added sv_lanForceRate check

#ifdef CODOL_SERVER
  /* IW3's 28 messages were 1.4 s at 20 Hz; at 60 Hz they are under half a
   * second, so an ordinary internet hiccup froze snapshots for 3 s. Keep
   * the 1.4 s meaning. */
  {
    int lagLimit = client->snapshotMsec > 0 ? 1400 / client->snapshotMsec : 28;
    if (lagLimit < 28)
      lagLimit = 28;
    if (client->state == CS_ACTIVE && client->deltaMessage >= 0 &&
        client->netchan.outgoingSequence - client->deltaMessage > lagLimit) {
      client->nextSnapshotTime = svs.time + 3000 + client->snapshotMsec;
    }
  }
#else
  if (client->state == CS_ACTIVE && client->deltaMessage >= 0 &&
      client->netchan.outgoingSequence - client->deltaMessage > 28) {
    client->nextSnapshotTime = svs.time + 3000 + client->snapshotMsec;
  }
#endif

  /* No QA-specific rate cap: a 20 Hz cap made QA entities and viewmodels
   * choppy, because QA CL_AdjustTimeDelta (0x4FA5B0) keeps the client clock
   * only 16 ms behind the newest snapshot, so at 50 ms spacing it extrapolates
   * most of every interval. The second-long lag that cap was meant for came
   * from the client's timescale dvar 1867 = 50 (r1-mod's timescale guard). */
  if (client->netchan.remoteAddress.type == NA_LOOPBACK ||
      Sys_IsLANAddress(&client->netchan.remoteAddress)) {
    client->nextSnapshotTime = svs.time - 1;
    return qtrue;
  }

  // normal rate / snapshotMsec calculation
  rateMsec = SV_RateMsec(client, msg->cursize);

  // TTimo - during a download, ignore the snapshotMsec
  // the update server on steroids, with this disabled and sv_fps 60, the
  // download can reach 30 kb/s on a regular server, we will still top at 20
  // kb/s because of sv_fps 20
  if (!*client->downloadName && rateMsec < client->snapshotMsec) {
    // never send more packets than this, no matter what the rate is at
    rateMsec = client->snapshotMsec;
    client->rateDelayed = qfalse;
  } else {
    client->rateDelayed = qtrue;
  }

  client->nextSnapshotTime = svs.time + rateMsec;

  // don't pile up empty snapshots while connecting
  if (client->state != CS_ACTIVE && !*client->downloadName) {
    // a gigantic connection message may have already put the nextSnapshotTime
    // more than a second away, so don't shorten it
    // do shorten if client is downloading
    if (client->nextSnapshotTime < svs.time + 1000) {
      client->nextSnapshotTime = svs.time + 1000;
    }
  }
#ifdef SV_SEND_HUFFMAN
  sv.bpsTotalBytes += len;
#else
  sv.bpsTotalBytes += msg->cursize;
#endif
  return qtrue;
}

#ifdef CODOL_SERVER
static void SV_AddEntitiesVisibleFromPoint(float *origin, int clientNum,
                                           snapshotEntityNumbers_t *eNums);

/* Snap flag 0x08 marks a baseline frame. QA CL_ParseSnapshot (0x46D170) drops a
 * full frame (deltaNum 0) without it until a baseline is stored, and then never
 * sets newSnapshots, so the client stays in connection state 9. But the cgame
 * draw path skips the world for any snapshot with 0x08 or 0x02 set (test
 * [snap+3524h], 0Ah at 0x5263C6), so a client fed only baseline frames stays
 * black. Send 0x08 until the client is in game: QA sends usercmds only from
 * state 10, which it reaches only after parsing a baseline frame, and its first
 * usercmd makes the client CS_ACTIVE here. After that, plain full frames
 * (accepted against the stored baseline). The baseline frame must be empty (no
 * entities, no client entries): QA CL_ParseSnapshot copies a 0x08 frame to
 * unk_7996128 (0x46D673) and decodes every later deltaNum-0 frame against it.
 * Its entities and clients are only first-index + count into the parse rings
 * (clients: 608 entries, 0x46AE19), which our 60 Hz full frames wrap within
 * seconds: the merge then copied stale ring entries forward (one client entry
 * at a time read team 0 / no appearance, cycling every ~3.4 s; old entities
 * could linger as ghosts). An empty baseline makes every later frame a plain
 * full frame. */
static uint8_t SV_QASnapFlags(const client_t *cl) {
  return cl->state >= CS_ACTIVE ? 0 : 0x08;
}

/* Character configuration is shared until per-player appearance is implemented.
 * Refresh on string changes, including recovery after a rejected configuration.
 */
static const codol_qa_client_t *SV_QAAppearance(void) {
  static char *cached_spec;
  static codol_qa_client_t appearance;
  const cvar_t *cv = Cvar_FindVar("codol_qaAppearance");
  /* type 1, male, skin wht; jacket 71 and hands 54. */
  const char *spec =
      cv && cv->string[0] ? cv->string : "1 0 0 0 0 71 54 0 0 0 0 0 0 0";
  if (!cached_spec || strcmp(cached_spec, spec)) {
    size_t size = strlen(spec) + 1;
    char *copy = (char *)malloc(size);
    if (!copy)
      return NULL;
    memcpy(copy, spec, size);
    free(cached_spec);
    cached_spec = copy;
    memset(&appearance, 0, sizeof(appearance));
    if (!CODOL_QAParseAppearance(spec, &appearance))
      Com_Printf(CON_CHANNEL_SERVER, "QA appearance: rejected (none sent)\n");
    else
      Com_Printf(CON_CHANNEL_SERVER, "QA appearance: \"%s\" -> packed\n", spec);
  }
  return &appearance;
}

const char *CODOL_QAClientOperator(unsigned client); /* codol_qa_loadout.c */
int CODOL_QAClientCharacterSlots(unsigned client,
                                 int slots[9]); /* codol_qa_loadout.c */
const char *CODOL_QAOperatorName(unsigned index);

/* The operator bot `slot` wears: entry slot % n of the codol_qaBotOperators
 * list, else one of the first QA_BOT_OPERATORS marketplace operators by slot.
 */
#define QA_BOT_OPERATORS 14
static const char *SV_QABotOperator(int slot) {
  static char name[64], list[MAX_STRING_CHARS];
  const char *p;
  int count = 0, pick, i;
  size_t len;
  Cvar_VariableStringBuffer("codol_qaBotOperators", list, sizeof(list));
  for (p = list; *p;) {
    while (*p == ' ' || *p == ',')
      ++p;
    if (!*p)
      break;
    ++count;
    while (*p && *p != ' ' && *p != ',')
      ++p;
  }
  if (!count)
    return CODOL_QAOperatorName((unsigned)slot % QA_BOT_OPERATORS);
  pick = slot % count;
  for (p = list, i = 0;; ++i) {
    while (*p == ' ' || *p == ',')
      ++p;
    for (len = 0; p[len] && p[len] != ' ' && p[len] != ','; ++len) {
    }
    if (i == pick)
      break;
    p += len;
  }
  if (len >= sizeof(name))
    len = sizeof(name) - 1;
  memcpy(name, p, len);
  name[len] = 0;
  return name;
}

/* The appearance of one client: a QA player wears the operator its playerdata
 * upload selects; a bot wears SV_QABotOperator (codol_qaSharedBotLook 1: the
 * shared look); anyone else, or an operator with no parts, keeps the shared
 * codol_qaAppearance. Cached per slot and operator. */
static const codol_qa_client_t *
SV_QAPlayerAppearance(int slot, const codol_qa_client_t *shared) {
  static char worn[MAX_CLIENTS][64];
  static codol_qa_client_t looks[MAX_CLIENTS];
  static int resolved[MAX_CLIENTS];
  const char *op;
  if (slot < 0 || slot >= MAX_CLIENTS)
    return shared;
  if (svs.clients[slot].netchan.remoteAddress.type == NA_BOT)
    op = SV_QA_FLAG("codol_qaSharedBotLook") ? NULL : SV_QABotOperator(slot);
  else
    op = CODOL_QAClientOperator((unsigned)slot);
  if (!op)
    return shared;
  if (strcmp(worn[slot], op)) {
    Q_strncpyz(worn[slot], op, sizeof(worn[slot]));
    memset(&looks[slot], 0, sizeof(looks[slot]));
    resolved[slot] = CODOL_QAOperatorAppearance(op, &looks[slot]);
    Com_Printf(CON_CHANNEL_SERVER, "QA operator: client %d (%s) %s %s\n", slot,
               svs.clients[slot].name,
               resolved[slot] ? "wears" : "has no parts for", op);
  }
  return resolved[slot] ? &looks[slot] : shared;
}

/* codoMP_319: the marketplace item id of the character client `slot` wears
 * (client field 20, +124), from the operator the QA path already settles on
 * (playerdata upload for a player, codol_qaBotOperators for a bot) looked up by
 * name in codol_qaMarketplacePath ("<id>,cha_<name>,cha,..."); cha_INFbaseA
 * (545) when it has none. */
unsigned CODOL_319CharacterItem(int slot) {
  static char loaded_path[MAX_OSPATH];
  static char names[256][48];
  static unsigned ids[256], count;
  const cvar_t *path;
  const char *op = NULL;
  unsigned i, fallback = 545;
  if (slot >= 0 && slot < MAX_CLIENTS)
    op = svs.clients[slot].netchan.remoteAddress.type == NA_BOT
             ? SV_QABotOperator(slot)
             : CODOL_QAClientOperator((unsigned)slot);
  if (V461_TablesIsLoaded() || V461_TablesBuild())
    return V461_TablesCharacterItemByName(op) & 0xFFFFu;
  path = Cvar_FindVar("codol_qaMarketplacePath");
  if (path && path->string[0] && strcmp(loaded_path, path->string)) {
    char line[512];
    FILE *f = fopen(path->string, "rb");
    Q_strncpyz(loaded_path, path->string, sizeof(loaded_path));
    count = 0;
    while (f && count < 256 && fgets(line, sizeof(line), f)) {
      char *name = strchr(line, ','), *end;
      if (!name || strncmp(name + 1, "cha_", 4))
        continue;
      end = strchr(name + 1, ',');
      if (!end || strncmp(end, ",cha,", 5))
        continue;
      *end = 0;
      Q_strncpyz(names[count], name + 1, sizeof(names[count]));
      ids[count++] = (unsigned)strtoul(line, NULL, 10);
    }
    if (f)
      fclose(f);
    Com_Printf(CON_CHANNEL_SERVER, "3.19 characters: %u in %s\n", count,
               loaded_path);
  }
  if (slot >= 0 && slot < MAX_CLIENTS)
    op = svs.clients[slot].netchan.remoteAddress.type == NA_BOT
             ? SV_QABotOperator(slot)
             : CODOL_QAClientOperator((unsigned)slot);
  for (i = 0; i < count; ++i) {
    if (!Q_stricmp(names[i], "cha_INFbaseA"))
      fallback = ids[i];
    if (op && !Q_stricmp(names[i], op))
      return ids[i] & 0xFFFFu;
  }
  return fallback;
}

/* Operators' customization lists, from r1-mod `cx_chars319`
 * (codol_319CharsPath, r1-mod_chars319.tsv): per operator item id, its list of
 * item ids in the client's own order. cgame sub_80E600 dresses a player from
 * the client entry's operator (+124) and a 384-bit mask at +76..+123: bit i
 * (word i >> 5, 1 << (i & 31)) = list item i worn. Gender
 * (+340, 0 male / 1 female; cgame stores it + 1 and picks each part's model
 * variant with it, sub_80DEF0) comes from 3.19's mp/coCharItemsCha.csv column
 * 26, by the operator name the dump carries. */
#define SV_319_OPERATORS 128
#define SV_319_OPERATOR_ITEMS 384
static struct {
  unsigned id, count;
  unsigned short items[SV_319_OPERATOR_ITEMS];
  int gender; /* -1 unknown */
} sv_319_operators[SV_319_OPERATORS];
static unsigned sv_319_operator_count;

static int SV_319OperatorGender(const char *name) {
  char path[MAX_OSPATH], line[1024];
  const cvar_t *dir = Cvar_FindVar("codol_319TablesPath");
  FILE *f;
  int gender = -1;
  if (!dir || !dir->string[0] || !name)
    return -1;
  Com_sprintf(path, sizeof(path), "%s/mp_cocharitemscha.csv", dir->string);
  if (!(f = fopen(path, "rb")))
    return -1;
  while (fgets(line, sizeof(line), f)) {
    char *cell[32];
    unsigned n = 0;
    char *p = line;
    cell[n++] = p;
    while (*p && n < 32) {
      if (*p == ',') {
        *p = 0;
        cell[n++] = p + 1;
      }
      ++p;
    }
    if (n > 26 && !Q_stricmp(cell[0], name)) {
      gender = cell[26][0] == 'f' ? 1 : cell[26][0] == 'm' ? 0 : -1;
      break;
    }
  }
  fclose(f);
  return gender;
}

static void SV_319LoadOperators(void) {
  static char loaded[MAX_OSPATH];
  static int last_check, loaded_native;
  const cvar_t *cv;
  FILE *f;
  char *line;
  if (loaded_native)
    return;
  if (V461_TablesIsLoaded() || V461_TablesBuild()) {
    unsigned n = V461_TablesOperatorCount(), idx;
    sv_319_operator_count = 0;
    for (idx = 0; idx < n && sv_319_operator_count < SV_319_OPERATORS; ++idx) {
      unsigned oid = 0, icnt = 0, m;
      const uint16_t *items = NULL;
      int gender = -1;
      if (!V461_TablesOperatorAt(idx, &oid, NULL, &items, &icnt, &gender))
        continue;
      sv_319_operators[sv_319_operator_count].id = oid;
      if (icnt > SV_319_OPERATOR_ITEMS)
        icnt = SV_319_OPERATOR_ITEMS;
      for (m = 0; m < icnt && items; ++m)
        sv_319_operators[sv_319_operator_count].items[m] = items[m];
      sv_319_operators[sv_319_operator_count].count = icnt;
      sv_319_operators[sv_319_operator_count].gender = gender;
      ++sv_319_operator_count;
    }
    loaded_native = 1;
    Com_Printf(CON_CHANNEL_SERVER,
               "3.19 operators: %u native customization lists loaded\n",
               sv_319_operator_count);
    return;
  }
  cv = Cvar_FindVar("codol_319CharsPath");
  if (!cv || !cv->string[0]) {
    sv_319_operator_count = 0;
    loaded[0] = 0;
    return;
  }
  if (!strcmp(loaded, cv->string) && svs.time - last_check < 5000 &&
      svs.time >= last_check)
    return;
  last_check = svs.time;
  if (!strcmp(loaded, cv->string) && sv_319_operator_count)
    return;
  Q_strncpyz(loaded, cv->string, sizeof(loaded));
  sv_319_operator_count = 0;
  if (!(f = fopen(cv->string, "rb")))
    return;
  line = malloc(16384);
  while (line && sv_319_operator_count < SV_319_OPERATORS &&
         fgets(line, 16384, f)) {
    char *tab = strchr(line, '\t'), *list, *p, *name = NULL;
    unsigned id = (unsigned)strtoul(line, NULL, 10), n = 0;
    if (!id || !tab || !(list = strchr(tab + 1, '\t')))
      continue;
    ++list;
    sv_319_operators[sv_319_operator_count].id = id;
    for (p = list;
         *p && *p != '\t' && *p != '\n' && n < SV_319_OPERATOR_ITEMS;) {
      sv_319_operators[sv_319_operator_count].items[n++] =
          (unsigned short)strtoul(p, &p, 10);
      if (*p == ',')
        ++p;
    }
    sv_319_operators[sv_319_operator_count].count = n;
    /* the item record's strings: the first "cha_" one is the operator name */
    for (p = list; (p = strchr(p, '\t')) != NULL;) {
      char *q = strchr(++p, ':');
      if (q && !Q_stricmpn(q + 1, "cha_", 4)) {
        char *end = q + 1 + strcspn(q + 1, "\t\r\n");
        *end = 0;
        name = q + 1;
        /* the record names the operator's icon: cha_<name>_item_icon */
        if (strlen(name) > 10 &&
            !Q_stricmp(name + strlen(name) - 10, "_item_icon"))
          name[strlen(name) - 10] = 0;
        break;
      }
    }
    sv_319_operators[sv_319_operator_count].gender = SV_319OperatorGender(name);
    ++sv_319_operator_count;
  }
  free(line);
  fclose(f);
  Com_Printf(CON_CHANNEL_SERVER,
             "3.19 operators: %u customization lists from %s\n",
             sv_319_operator_count, cv->string);
}

/* Juggernaut look. The 3.19 client dresses a player only from the operator and
 * the worn-items mask (see above), never from the entity model a script sets,
 * so a Juggernaut (script setModel to mp_fullbody_juggernaut_*) stayed the
 * operator in everyone's view and in the killcam. The wargod set is four
 * customization items every operator's list carries (fja / fpa / han / heg
 * _wargodjugg1, marketplace ids 23379..23382): the mask of such a player gets
 * those four and loses the other jacket, pants, hands and head-gear items. */
#define SV_319_JUGG_TYPES 4
static const char *const sv_319_jugg_type_names[SV_319_JUGG_TYPES] = {
    "fja", "fpa", "han", "heg"};
/* prio: 1 = the wargodjugg1 piece, 2.. = the other wargod outfits an operator's
 * list may carry instead (0 = not a wargod piece) */
static struct {
  unsigned short id;
  unsigned char type, prio;
} sv_319_jugg_items[2048];
static unsigned sv_319_jugg_item_count;

static void SV_319LoadJuggItems(void) {
  static char loaded[MAX_OSPATH];
  static int loaded_native;
  const cvar_t *cv;
  char line[512];
  FILE *f;
  if (loaded_native)
    return;
  if (V461_TablesIsLoaded() || V461_TablesBuild()) {
    unsigned n = V461_TablesJuggItemCount(), idx;
    sv_319_jugg_item_count = 0;
    for (idx = 0; idx < n && sv_319_jugg_item_count < 2048; ++idx) {
      uint16_t id = 0;
      uint8_t type = 0, prio = 0;
      if (!V461_TablesJuggItemAt(idx, &id, &type, &prio))
        continue;
      sv_319_jugg_items[sv_319_jugg_item_count].id = id;
      sv_319_jugg_items[sv_319_jugg_item_count].type = type;
      sv_319_jugg_items[sv_319_jugg_item_count].prio = prio;
      ++sv_319_jugg_item_count;
    }
    loaded_native = 1;
    Com_Printf(CON_CHANNEL_SERVER,
               "3.19 juggernaut look: %u native customization items loaded\n",
               sv_319_jugg_item_count);
    return;
  }
  cv = Cvar_FindVar("codol_qaMarketplacePath");
  if (!cv || !cv->string[0]) {
    sv_319_jugg_item_count = 0;
    loaded[0] = 0;
    return;
  }
  if (!strcmp(loaded, cv->string))
    return;
  Q_strncpyz(loaded, cv->string, sizeof(loaded));
  sv_319_jugg_item_count = 0;
  if (!(f = fopen(cv->string, "rb")))
    return;
  while (fgets(line, sizeof(line), f) && sv_319_jugg_item_count < 2048) {
    char *c1 = strchr(line, ','), *c2, *c3, *c4;
    unsigned id = (unsigned)strtoul(line, NULL, 10), t;
    if (!id || id > 0xFFFF || !c1 || !(c2 = strchr(c1 + 1, ',')) ||
        !(c3 = strchr(c2 + 1, ',')))
      continue;
    c4 = strchr(c3 + 1, ',');
    if (!c4 || c4 - c3 - 1 != 3)
      continue;
    for (t = 0; t < SV_319_JUGG_TYPES &&
                Q_stricmpn(c3 + 1, sv_319_jugg_type_names[t], 3);
         ++t) {
    }
    if (t == SV_319_JUGG_TYPES)
      continue;
    sv_319_jugg_items[sv_319_jugg_item_count].id = (unsigned short)id;
    sv_319_jugg_items[sv_319_jugg_item_count].type = (unsigned char)t;
    {
      static const char *const prio_names[] = {
          "_wargodjugg1", "s11wargod1", "_mr17wargod", "mr18wargodhelmet1",
          "esportsbundle_wargod"};
      unsigned n;
      *c2 = 0;
      sv_319_jugg_items[sv_319_jugg_item_count].prio = 0;
      for (n = 0; n < sizeof(prio_names) / sizeof(prio_names[0]); ++n) {
        const char *at = strstr(c1 + 1, prio_names[n]);
        if (at && !at[strlen(prio_names[n])]) {
          sv_319_jugg_items[sv_319_jugg_item_count].prio =
              (unsigned char)(n + 1);
          break;
        }
      }
    }
    ++sv_319_jugg_item_count;
  }
  fclose(f);
  Com_Printf(
      CON_CHANNEL_SERVER,
      "3.19 juggernaut look: %u jacket/pants/hands/head-gear items in %s\n",
      sv_319_jugg_item_count, cv->string);
}

static int SV_319PlayerIsJuggernaut(int slot) {
  const gentity_t *ge;
  const char *name;
  if (slot < 0 || slot >= MAX_CLIENTS || !(ge = SV_GentityNum(slot)) ||
      !ge->model)
    return 0;
  name = SL_ConvertToString(G_ModelName(ge->model));
  return name && !Q_stricmpn(name, "mp_fullbody_juggernaut", 22);
}

static void SV_319ApplyJuggLook(unsigned k, uint32_t mask[12]) {
  static unsigned logged_op, logged_mask0;
  unsigned j, i, t, set = 0, cleared = 0;
  int best[SV_319_JUGG_TYPES], best_prio[SV_319_JUGG_TYPES];
  SV_319LoadJuggItems();
  /* per type: the operator's own wargod piece of the lowest priority (not every
   * operator carries the wargodjugg set) */
  for (t = 0; t < SV_319_JUGG_TYPES; ++t) {
    best[t] = -1;
    best_prio[t] = 99;
  }
  for (j = 0; j < sv_319_operators[k].count; ++j)
    for (i = 0; i < sv_319_jugg_item_count; ++i)
      if (sv_319_jugg_items[i].id == sv_319_operators[k].items[j]) {
        t = sv_319_jugg_items[i].type;
        if (sv_319_jugg_items[i].prio &&
            sv_319_jugg_items[i].prio < best_prio[t]) {
          best_prio[t] = sv_319_jugg_items[i].prio;
          best[t] = (int)j;
        }
        break;
      }
  for (j = 0; j < sv_319_operators[k].count; ++j)
    for (i = 0; i < sv_319_jugg_item_count; ++i)
      if (sv_319_jugg_items[i].id == sv_319_operators[k].items[j]) {
        t = sv_319_jugg_items[i].type;
        if (best[t] < 0)
          break; /* no wargod piece of this type: leave what is worn */
        if ((int)j == best[t]) {
          mask[j >> 5] |= UINT32_C(1) << (j & 31);
          ++set;
        } else {
          if (mask[j >> 5] & (UINT32_C(1) << (j & 31)))
            ++cleared;
          mask[j >> 5] &= ~(UINT32_C(1) << (j & 31));
        }
        break;
      }
  /* once per operator / mask change, not per snapshot */
  if (logged_op != sv_319_operators[k].id ||
      logged_mask0 != (mask[0] ^ mask[5] ^ mask[7] ^ mask[8])) {
    logged_op = sv_319_operators[k].id;
    logged_mask0 = mask[0] ^ mask[5] ^ mask[7] ^ mask[8];
    Com_Printf(CON_CHANNEL_SERVER,
               "3.19 juggernaut look: operator %u list %u items, wargod worn "
               "%u, other jacket/pants/hands/gear dropped %u\n",
               sv_319_operators[k].id, sv_319_operators[k].count, set, cleared);
  }
}

/* The playercard a 3.19 client says it has ("r1card", g_cmds.c): rank, prestige
 * and the rows of its emblem, title, background, nameplate and frame in 3.19's
 * mp/callsign*.csv tables. The server has no other source: the gametype scripts
 * read a stand-in profile, and the 3.19 playerdata keeps the card as (partly
 * obfuscated) marketplace item ids, which r1-mod resolves with the game's own
 * getters. Written to the client entry (codol_319_snapshot.c), where a
 * killcam's card (cgame sub_7C31B0, HUD sub_6F2720) reads them. Cleared when
 * the slot connects or leaves. */
static struct {
  int known;
  unsigned v[CODOL_319_CARD_VALUES];
} sv_319_cards[MAX_CLIENTS];
static const unsigned sv_319_card_bits[CODOL_319_CARD_VALUES] = {8,  8,  10, 10,
                                                                 11, 10, 10};

int CODOL_319SetClientCard(int slot, const unsigned v[CODOL_319_CARD_VALUES]) {
  unsigned i;
  if (slot < 0 || slot >= MAX_CLIENTS || !v)
    return 0;
  for (i = 0; i < CODOL_319_CARD_VALUES; ++i)
    if (v[i] >= 1u << sv_319_card_bits[i])
      return 0;
  memcpy(sv_319_cards[slot].v, v, sizeof(sv_319_cards[slot].v));
  sv_319_cards[slot].known = 1;
  return 1;
}

int CODOL_319ClientCard(int slot, unsigned v[CODOL_319_CARD_VALUES]) {
  if (slot < 0 || slot >= MAX_CLIENTS || !sv_319_cards[slot].known)
    return 0;
  if (v)
    memcpy(v, sv_319_cards[slot].v, sizeof(sv_319_cards[slot].v));
  return 1;
}

void CODOL_319ResetClientCard(int slot) {
  if (slot >= 0 && slot < MAX_CLIENTS)
    memset(&sv_319_cards[slot], 0, sizeof(sv_319_cards[slot]));
}

/* The look client `slot` sends: operator item id (field 20), worn-items mask
 * (fields 21..32) and gender (field 18, -1 = not known). Players: their
 * playerdata upload's selected character (slot 0 operator, 1..8 worn items);
 * bots and players without an upload: CODOL_319CharacterItem with its default
 * parts. */
void CODOL_319CharacterLook(int slot, unsigned *op, uint32_t mask[12],
                            int *gender) {
  int slots[9], i, have = 0;
  unsigned k;
  memset(mask, 0, 12 * sizeof(uint32_t));
  *gender = -1;
  SV_319LoadOperators();
  if (slot >= 0 && slot < MAX_CLIENTS &&
      svs.clients[slot].netchan.remoteAddress.type != NA_BOT)
    have = CODOL_QAClientCharacterSlots((unsigned)slot, slots);
  *op = have ? (unsigned)slots[0] : CODOL_319CharacterItem(slot);
  for (k = 0; k < sv_319_operator_count && sv_319_operators[k].id != *op; ++k) {
  }
  if (k == sv_319_operator_count) {
    /* an operator 3.19 has no list for: keep the old path's choice (its name
     * lookup has a fallback) */
    if (have && sv_319_operator_count)
      *op = CODOL_319CharacterItem(slot);
    return;
  }
  *gender = sv_319_operators[k].gender;
  for (i = 1; have && i < 9; ++i) {
    unsigned j;
    if (!slots[i])
      continue;
    for (j = 0; j < sv_319_operators[k].count; ++j)
      if (sv_319_operators[k].items[j] == (unsigned)slots[i]) {
        mask[j >> 5] |= UINT32_C(1) << (j & 31);
        break;
      }
  }
  if (SV_319PlayerIsJuggernaut(slot))
    SV_319ApplyJuggLook(k, mask);
}

typedef struct {
  int valid;
  uint32_t seq;
  int challenge;
  int checksum_feed;
  int snap_server_bit;
  uint8_t snap_flags;
  uint8_t nactors;
  uint16_t nanims;
  uint16_t nents;
  uint16_t ents_cap;
  codol_319_entity_t *ents;
  uint32_t client_mask;
  codol_319_client_wire_t clients[32];
  size_t nglass;
  codol_glass_wire_piece_t glass[CODOL_GLASS_MAX_PIECES];
} sv_319_delta_frame_t;

typedef struct {
  sv_319_delta_frame_t frames[32];
} sv_319_delta_ring_t;

static sv_319_delta_ring_t *sv_319_delta_rings[MAX_CLIENTS];

static sv_319_delta_ring_t *SV_319DeltaRing(int slot) {
  if (slot < 0 || slot >= MAX_CLIENTS)
    return NULL;
  if (!sv_319_delta_rings[slot]) {
    sv_319_delta_rings[slot] =
        (sv_319_delta_ring_t *)calloc(1, sizeof(sv_319_delta_ring_t));
  }
  return sv_319_delta_rings[slot];
}

static int SV_319DeltaHasEtypeChange(const codol_319_entity_t *cur,
                                     size_t cur_n,
                                     const codol_319_entity_t *old,
                                     size_t old_n) {
  size_t i = 0, j = 0;
  while (i < cur_n && j < old_n) {
    if (cur[i].number < old[j].number) {
      ++i;
    } else if (old[j].number < cur[i].number) {
      ++j;
    } else {
      if (cur[i].etype != old[j].etype)
        return 1;
      ++i;
      ++j;
    }
  }
  return 0;
}

/* ACK+EOF until the client has its gamestate; then, if enabled, the empty QA
 * snapshot. */
static int SV_WriteQAProbeMessage(msg_t *msg, client_t *cl) {
  if (CODOL_QASnapshotProbeEnabled() && cl->state >= CS_PRIMED) {
    codol_qa_bincmd_t cmds[8];
    size_t n = 0, budget = 0;
    int i;
    /* Publish names registered since the last frame ("d" for a sound, material
     * or model first used mid-match, e.g. MP_hit_alert at the first hit), as
     * the C1 path does in SV_BeginClientSnapshot; the commands below then carry
     * them before anything names them. */
    CODOL_RefreshServerAssetNames();
    CODOL_RefreshServerPlayerNames();
    /* Keep the whole message in one fragment (QA stride 1154): a message that
     * fragments stalled the stream, so send at most ~900 bytes of commands per
     * snapshot and the rest after the client has acknowledged these. */
    for (i = cl->reliableAcknowledge + 1; i <= cl->reliableSequence && n < 8;
         ++i) {
      const char *command =
          cl->reliableCommands[i & (MAX_RELIABLE_COMMANDS - 1)].command;
      size_t len = CODOL_QADecodeBinaryCommand(command, cmds[n].data,
                                               sizeof(cmds[n].data));
      cmds[n].text = NULL;
      if (!len) {
        /* ordinary text command ("d" configstrings, prints, dvars) */
        len = strlen(command);
        if (n && budget + len + 6 > 900)
          break;
        budget += len + 6;
        cmds[n].seq = (uint32_t)i;
        cmds[n].len = 0;
        cmds[n].text = command;
        ++n;
        continue;
      }
      if (n && budget + len + 7 > 900)
        break;
      budget += len + 7;
      cmds[n].seq = (uint32_t)i;
      cmds[n].len = (uint16_t)len;
      ++n;
    }
    /* Everything up to the last command written is now on the wire. sub_530FC0
     * coalesces only commands after reliableSent; without this it replaced a
     * sent 'b' in place, the client kept the old text, and every client packet
     * keyed on it decoded as garbage (bad command byte 6,
     * EXE_LOSTRELIABLECOMMANDS). */
    if (n && (int)cmds[n - 1].seq > cl->reliableSent)
      cl->reliableSent = (int)cmds[n - 1].seq;
    /* Placement playerState: enough for the client to place the player
     * (time, origin, view angles, view height, speed, gravity). Weapon,
     * ammo, perk, event, HUD, objective and actor state stay absent, so
     * this is still a placement frame, not gameplay parity. */
    {
      const playerState_t *ps = SV_GameClientNum((int)(cl - svs.clients));
      codol_qa_playerstate_t placement;
      /* fields only the 3.19 block below fills: zero in every build */
      memset(&placement.link_weapon_ent1, 0,
             sizeof(placement.link_weapon_ent1));
      placement.link_flags = placement.viewlocked_ent1 =
          placement.viewlocked_type = placement.pm_flags_clear = 0;
      placement.location_selection_info = 0;
      placement.knife_row = 0;
      memset(placement.link_weapview_bits, 0,
             sizeof(placement.link_weapview_bits));
      memset(placement.link_angle_bits, 0, sizeof(placement.link_angle_bits));
      if (ps) {
        placement.command_time = ps->commandTime;
        placement.origin[0] = ps->origin[0];
        placement.origin[1] = ps->origin[1];
        placement.origin[2] = ps->origin[2];
        placement.yaw = ps->viewangles[1];
        placement.pitch = ps->viewangles[0];
        placement.view_height = ps->viewHeightCurrent;
        placement.view_height_target = ps->viewHeightTarget;
        placement.speed = (uint32_t)ps->speed;
        placement.gravity = (uint32_t)ps->gravity;
        placement.predicted = 1;
        placement.weap319 = NULL;
        placement.events319 = 0;
        placement.cursor_hint = 0;
        placement.cursor_hint_ent = CODOL_QA_ENTITY_NONE;
        placement.cursor_hint_string = -1;
        /* the use hint over a dropped gun or a use trigger: 3.19 shows "pick up
         * / swap" from it (sub_45A510). Forced script hints use ENTITYNUM_NONE
         * with cursorHint 1..3 (sm_PLATFORM_PICKUPHEALTH handles v14 == 2047). */
        if (ps->cursorHint > 0 &&
            ((ps->cursorHintEntIndex >= 0 &&
              ps->cursorHintEntIndex < ENTITYNUM_WORLD) ||
             (ps->cursorHint < 4 && ps->cursorHintEntIndex == ENTITYNUM_NONE))) {
          /* 1..3 icons; C1's icon 4 would read as weapon 0 in 3.19 (hint - 4),
           * so it is not sent */
          if (ps->cursorHint < 4)
            placement.cursor_hint = (uint32_t)ps->cursorHint;
          else if (ps->cursorHint > 4) {
            unsigned engine_w = (unsigned)(ps->cursorHint - 4);
            const gentity_t *he = SV_GentityNum(ps->cursorHintEntIndex);
            int w = (he && he->r.inuse && he->s.eType == ET_ITEM)
                        ? SV_319DroppedWeaponId(ps->cursorHintEntIndex, engine_w)
                        : CODOL_319WeaponFromEngine(engine_w);
            if (w > 0)
              placement.cursor_hint = 4u + (uint32_t)w;
          }
          if (placement.cursor_hint) {
            placement.cursor_hint_ent = (uint32_t)ps->cursorHintEntIndex;
            if (ps->cursorHintString >= 0)
              placement.cursor_hint_string =
                  SV_319HintString((unsigned)ps->cursorHintString);
          }
        }
        placement.weap319 = BG_WeaponState(ps->clientNum);
        /* an archived frame (killcam): SV_GetArchivedClientInfo moved its
         * clocks forward by the archive displacement it also added to
         * deltaTime, so the frame's own command time is commandTime -
         * deltaTime; use the killer's archived 3.19 weapon state from then,
         * never falling back to the killer's live state (which may have
         * weapon==0 after death or a different weapon after respawn). */
        if (G_GetClientArchiveTime((int)(cl - svs.clients)) > 0) {
          placement.weap319 =
              ps->deltaTime > 0
                  ? BG_WeaponStateAt(ps->clientNum,
                                     ps->commandTime - ps->deltaTime)
                  : NULL;
        }
        placement.weap_flags = 0;
        placement.other_flags = (uint32_t)ps->otherFlags;
        /* killcam: the archive displacement SV_GetArchivedClientInfo put in
         * deltaTime, and the entity the camera follows (ENTITYNUM_NONE for a
         * gun kill). Only while this client views an archived frame, so a live
         * spectator never enters the killcam state. */
        placement.delta_time = 0;
        placement.killcam_entity = CODOL_QA_ENTITY_NONE;
        placement.killcam_lookat_entity = CODOL_QA_ENTITY_NONE;
        placement.location_selection_info =
            (G_GetClientArchiveTime((int)(cl - svs.clients)) > 0)
                ? 0u
                : ((uint32_t)ps->locationSelectionInfo & 0xFFu);
        if (G_GetClientArchiveTime((int)(cl - svs.clients)) > 0 &&
            ps->deltaTime != 0 && SV_QA_FLAG("codol_qaKillcamState") != 0) {
          int kce =
              ps->killCamEntity >= 0 && ps->killCamEntity < ENTITYNUM_WORLD
                  ? ps->killCamEntity
                  : CODOL_QA_ENTITY_NONE;
          int lookat =
              CODOL_ResolveClientKillCamLookAt((int)(cl - svs.clients), kce);
          placement.delta_time = ps->deltaTime;
          placement.killcam_entity = kce;
          placement.killcam_lookat_entity =
              lookat >= 0 && lookat < ENTITYNUM_WORLD ? lookat
                                                      : CODOL_QA_ENTITY_NONE;
        }
        /* shellshock (codol_qa_playerstate.h): the shock the server's pmove
         * slows the player for while pm_flags has 0x8000, named by QA's own
         * shellshock configstring slot */
        placement.shellshock_index = placement.shellshock_duration = 0;
        placement.shellshock_time = 0;
        placement.prone_time = CODOL_WeaponStateProneTime(ps);
        placement.melee_charge_yaw = ps->meleeChargeYaw;
        placement.melee_charge_dist =
            ps->meleeChargeDist > 0 ? (uint32_t)ps->meleeChargeDist : 0u;
        placement.melee_charge_time = ps->meleeChargeTime;
        if (ps->shellshockIndex > 0 &&
            ps->shellshockIndex < CODOL_SHELLSHOCK_SLOTS) {
          unsigned shock = 0;
          if (CODOL_QALookupSlot(CODOL_CS_SHELLSHOCKS +
                                     (unsigned)ps->shellshockIndex,
                                 4275, &shock) &&
              shock > 0 && shock < 16) {
            placement.shellshock_index = shock;
            placement.shellshock_time = ps->shellshockTime;
            placement.shellshock_duration =
                ps->shellshockDuration < 0 ? 0u
                : ps->shellshockDuration > 0xFFFF
                    ? 0xFFFFu
                    : (uint32_t)ps->shellshockDuration;
          } else if (ps->pm_flags & 0x8000) {
            static int shock_reported[CODOL_SHELLSHOCK_SLOTS];
            if (!shock_reported[ps->shellshockIndex]) {
              const char *shock_name = CODOL_GetConfigstring(
                  CODOL_ServerConfigstrings(),
                  CODOL_CS_SHELLSHOCKS + (unsigned)ps->shellshockIndex);
              shock_reported[ps->shellshockIndex] = 1;
              Com_Printf(CON_CHANNEL_SERVER,
                         "QA shellshock %d (\"%s\") has no QA slot; the client "
                         "cannot predict its slowdown\n",
                         ps->shellshockIndex, shock_name ? shock_name : "");
            }
          }
        }
        /* the ladder the server's pmove found, which QA's ladder move climbs
         * against */
        placement.ladder_vec[0] = placement.ladder_vec[1] =
            placement.ladder_vec[2] = 0.0f;
        if (isfinite(ps->vLadderVec[0]) && isfinite(ps->vLadderVec[1]) &&
            isfinite(ps->vLadderVec[2]))
          memcpy(placement.ladder_vec, ps->vLadderVec,
                 sizeof(placement.ladder_vec));
        /* first-person arms: the C1 model slot of ps->viewmodelIndex, in QA
         * model numbering */
        {
          int wire = ps->viewmodelIndex > 0
                         ? CODOL_ServerModelToWire((unsigned)ps->viewmodelIndex)
                         : 0;
          const char *arms =
              wire > 0 ? CODOL_GetConfigstring(CODOL_ServerConfigstrings(),
                                               CODOL_CS_MODELS + (unsigned)wire)
                       : NULL;
          unsigned qa_model = 0;
          int constant = 0;
          placement.viewmodel_index = 0;
          if (arms && arms[0] &&
              CODOL_QATranslateConfigstring(CODOL_CS_MODELS + (unsigned)wire,
                                            arms, &qa_model, &constant) &&
              qa_model > 2051 && qa_model < 2051 + 1024)
            placement.viewmodel_index = qa_model - 2051;
          /* no arms of our own (the C1 customised arms are not QA assets): the
           * fallback CoDOL first-person hands (codol_qaDefaultArms), published
           * in the gamestate */
          if (!placement.viewmodel_index &&
              (qa_model = CODOL_QADefaultArmsModel()) != 0) {
            placement.viewmodel_index = qa_model - 2051;
            arms = CODOL_QADefaultArmsName();
          }
          {
            static char last_arms[MAX_CLIENTS][64];
            static int logged[MAX_CLIENTS];
            int slot_num = (int)(cl - svs.clients);
            if (slot_num >= 0 && slot_num < MAX_CLIENTS &&
                (!logged[slot_num] ||
                 Q_stricmp(last_arms[slot_num], arms ? arms : ""))) {
              logged[slot_num] = 1;
              Q_strncpyz(last_arms[slot_num], arms ? arms : "",
                         sizeof(last_arms[slot_num]));
              Com_Printf(CON_CHANNEL_SERVER,
                         "QA arms: client %d viewmodelIndex %d wire %d \"%s\" "
                         "-> QA model %u%s\n",
                         slot_num, ps->viewmodelIndex, wire, arms ? arms : "",
                         placement.viewmodel_index,
                         constant ? " (net-const)" : "");
            }
          }
        }
        placement.move_speed_scale = isfinite(ps->moveSpeedScaleMultiplier)
                                         ? ps->moveSpeedScaleMultiplier
                                         : 1.0f;
        placement.velocity[0] = ps->velocity[0];
        placement.velocity[1] = ps->velocity[1];
        placement.velocity[2] = ps->velocity[2];
        placement.ground_entity =
            ps->groundEntityNum == ENTITYNUM_WORLD  ? CODOL_QA_ENTITY_WORLD
            : ps->groundEntityNum == ENTITYNUM_NONE ? CODOL_QA_ENTITY_NONE
                                                    : ps->groundEntityNum;
        /* the viewed player: the receiver, or the killer while a killcam
         * follows it */
        /* The viewed player: the receiver, or the killer a killcam replays. QA
         * hides the entity of ps clientNum, so naming the receiver during a
         * killcam hid the victim's own body while the killer fired at it. */
        placement.client_num = ps->clientNum >= 0 && ps->clientNum < MAX_CLIENTS
                                   ? (uint32_t)ps->clientNum
                                   : (uint32_t)(cl - svs.clients);
        placement.recipient_client_plus_one =
            (uint32_t)(cl - svs.clients) + 1u;
        placement.delta_angles[0] = ps->delta_angles[0];
        placement.delta_angles[1] = ps->delta_angles[1];
        placement.delta_angles[2] = ps->delta_angles[2];
        placement.pm_flags = (uint32_t)ps->pm_flags;
        placement.pm_time = ps->pm_time < -32768  ? -32768
                            : ps->pm_time > 32767 ? 32767
                                                  : ps->pm_time;
        /* C1 and QA share the IW4 pm_type order for the normal player types */
        placement.pm_type =
            ps->pm_type >= 0 && ps->pm_type < 256 ? (uint32_t)ps->pm_type : 0;
        /* health (0), dead yaw (1), max health (2), saturated to the i16 wire
         * slots */
        {
          int s;
          for (s = 0; s < 3; ++s)
            placement.stats[s] = ps->stats[s] < -32768  ? -32768
                                 : ps->stats[s] > 32767 ? 32767
                                                        : ps->stats[s];
          placement.stats[3] = 0;
          placement.stats_mask = 7;
          CODOL_DmzFillPlayerStats(ps->clientNum, ps, placement.stats,
                                   &placement.stats_mask);
          CODOL_SurvivalFillWalletStats(ps->clientNum, placement.stats,
                                        &placement.stats_mask);
        }
        /* held weapon, offhand and the inventory tail in QA numbering */
        {
          static codol_player_array_updates_t qa_arrays;
          /* Ladder / mantle: the C1 port holsters to weapon 0 (quick drop, then
           * a raise when the climb ends) because a C1 client plays that. QA's
           * own pmove never holsters on a ladder: PM_Weapon skips the weapon
           * code while pm_flags & 8 and CG hides the viewmodel (sub_55D440). A
           * mantle (pm_flags & 4) QA does holster itself (quick drop to weapon
           * 0, recording 17:20), so that stays as sent. Sent weapon 0, the QA
           * client read a switch to "nothing" and fought it with a 1150 ms
           * raise every snapshot (recording 2026-10-31 15:50). Publish the last
           * held gun, state ready. */
          unsigned held_engine = ps->weapon;
          int holstered = 0;
          if (ps->clientNum >= 0 && ps->clientNum < MAX_CLIENTS) {
            if (ps->weapon)
              qa_ps_last_gun[ps->clientNum] = (unsigned)ps->weapon;
            else if ((ps->pm_flags & 0x8u) && qa_ps_last_gun[ps->clientNum]) {
              held_engine = qa_ps_last_gun[ps->clientNum];
              holstered = 1;
            }
          }
          int w = CODOL_QAWeaponFromEngine(held_engine);
          int o = CODOL_QAWeaponFromEngine((unsigned)ps->offHandIndex);
          /* composed id (with the gun's parts): its assembly carries the gun
           * and hands */
          placement.weapon = w > 0 ? (uint32_t)CODOL_QAWeaponHeldIdFor(
                                         ps->clientNum, held_engine)
                                   : 0;
          {
            static int last_logged = -2;
            if (w <= 0 && ps->weapon && last_logged != (int)ps->weapon) {
              const struct WeaponDef *def = BG_GetWeaponDef((int)ps->weapon);
              last_logged = (int)ps->weapon;
              Com_Printf(CON_CHANNEL_SERVER,
                         "QA held weapon %u (%s) has no QA id"
                         "%c",
                         ps->weapon,
                         def && def->szInternalName ? def->szInternalName : "?",
                         10);
            }
          }
          placement.offhand = o > 0 ? (uint32_t)o : 0;
          /* offhand per button; only real offhand weapons, the client drops on
           * any other
           * ("94"/"95" in sub_427D90) */
          {
            unsigned slot, weapon;
            for (slot = 0; slot < 3; ++slot) {
              const struct WeaponDef *odef;
              int qa_off = 0;
              if (CODOL_WeaponStateOffhandSlot(ps, slot, &weapon) && weapon &&
                  (int)weapon < BG_GetNumWeapons() &&
                  (odef = BG_GetWeaponDef((int)weapon)) &&
                  odef->inventoryType == WEAPINVENTORY_OFFHAND &&
                  odef->offhandClass)
                qa_off = CODOL_319WeaponFromEngine(weapon);
              placement.offhand_slot[slot] = qa_off > 0 ? (uint32_t)qa_off : 0;
            }
          }
          {
            const codol_ps_ext_t *aext = CODOL_PlayerStateExtConst(ps);
            unsigned aslot;
            memset(placement.action_slot_type, 0,
                   sizeof(placement.action_slot_type));
            placement.radar_enabled = ps->radarEnabled ? 1u : 0u;
            /* the compass byte: enabled | blocked << 1 | spyplane << 2 |
             * satellite << 4 (types are 2 bits). Bit 1 is the counter-UAV
             * hard-jam the client's radar producer tests before anything else
             * (codol_qa_playerstate.h field 82); it was never written here, so
             * a counter-UAV blocked the team array without ever jamming the
             * enemy radar on the wire. The state is the CoDOL-only eFlags
             * carrier CODOL_PublishClientRadar set on this ps
             * (codol_radar_state.h). */
            placement.radar_packed = 0;
            if (aext) {
              unsigned spy = aext->radar_types.spyplane & 3u,
                       sat = aext->radar_types.satellite & 3u;
              unsigned blocked =
                  (ps->eFlags & CODOL_PS_EF_RADAR_BLOCKED) ? 1u : 0u;
              if (ps->radarEnabled || spy || sat || blocked)
                placement.radar_packed =
                    (uint8_t)((ps->radarEnabled ? 1u : 0u) | (blocked << 1) |
                              (spy << 2) | (sat << 4));
            }
            placement.link_camera_ent1 = placement.link_controls_ent1 =
                placement.link_camera_tag = 0;
            placement.link_other_flags = placement.link_pm_flags = 0;
            placement.link_weapon_ent1 = placement.link_flags = 0;
            placement.viewlocked_ent1 = placement.viewlocked_type = 0;
            placement.pm_flags_clear = 0;
            if (ps->viewlocked_entNum >= 0 &&
                ps->viewlocked_entNum < CODOL_QA_ENTITY_WORLD) {
              placement.viewlocked_ent1 = (uint32_t)ps->viewlocked_entNum + 1u;
              placement.viewlocked_type = (uint32_t)ps->viewlocked & 3u;
            }
            memset(placement.link_weapview_bits, 0,
                   sizeof(placement.link_weapview_bits));
            memset(placement.link_angle_bits, 0,
                   sizeof(placement.link_angle_bits));
            if (aext) {
              if ((aext->links.cameraFlags & 2u) &&
                  aext->links.cameraEntNum >= 0 &&
                  aext->links.cameraEntNum < CODOL_QA_ENTITY_WORLD) {
                placement.link_camera_ent1 =
                    (uint32_t)aext->links.cameraEntNum + 1u;
                placement.link_camera_tag =
                    (uint32_t)aext->links.cameraTagIndex & 63u;
                placement.link_other_flags = aext->links.cameraFlags & 0x82u;
              }
              if (aext->links.mode != 0 &&
                  CODOL_PlayerLinksValid(&aext->links)) {
                /* weapon-view / offset links (AC-130): the QA path's overlay,
                 * field by field */
                placement.link_flags = (aext->links.anglesLocked ? 1u : 0u) |
                                       (aext->links.offsetEnabled ? 2u : 0u) |
                                       (aext->links.mode == 2 ? 4u : 0u);
                if (aext->links.mode == 2 &&
                    aext->links.linkWeaponEntNum < CODOL_QA_ENTITY_WORLD)
                  placement.link_weapon_ent1 =
                      aext->links.linkWeaponEntNum + 1u;
                memcpy(placement.link_weapview_bits,
                       aext->links.weaponViewAngleBits,
                       sizeof(placement.link_weapview_bits));
                memcpy(placement.link_angle_bits, aext->links.linkAngleBits,
                       sizeof(placement.link_angle_bits));
              }
              if (aext->links.controlsEntNum >= 0 &&
                  aext->links.controlsEntNum < CODOL_QA_ENTITY_WORLD) {
                placement.link_controls_ent1 =
                    (uint32_t)aext->links.controlsEntNum + 1u;
                placement.link_pm_flags = 0x80000u;
                /* The 3.19 client treats pm flag 0x80000 as "remote control"
                 * (sub_5B2920 -> sub_5B2710): it stops sending the movement
                 * keys and view angles and sends only a few buttons and two
                 * mouse bytes, the way a guided missile is flown. A driven car
                 * (RC-XD) needs the normal keys and view yaw, so a vehicle goes
                 * out without the flag (codol_319VehicleRemotePm 1 sets it
                 * again). */
                {
                  static cvar_t *vehPm;
                  const gentity_t *ctl =
                      SV_GentityNum(aext->links.controlsEntNum);
                  if (!vehPm)
                    vehPm = Cvar_RegisterInt(
                        "codol_319VehicleRemotePm", 0, 0, 1, 0,
                        "3.19: publish the remote-control pm flag for a driven "
                        "vehicle too (client sends mouse bytes, no keys)");
                  if (ctl && ctl->s.eType == ET_VEHICLE && !vehPm->integer) {
                    placement.link_pm_flags = 0;
                    placement.pm_flags_clear = 0x80000u;
                  }
                }
              }
            }
            placement.killstreak_count = 0;
            memset(placement.killstreak_id, 0, sizeof(placement.killstreak_id));
            memset(placement.killstreak_target, 0,
                   sizeof(placement.killstreak_target));
            if (aext) {
              placement.killstreak_count = aext->killstreak_hud.count;
              memcpy(placement.killstreak_id, aext->killstreak_hud.id,
                     sizeof(placement.killstreak_id));
              memcpy(placement.killstreak_target, aext->killstreak_hud.target,
                     sizeof(placement.killstreak_target));
            }
            memset(placement.action_slot_weapon, 0,
                   sizeof(placement.action_slot_weapon));
            for (aslot = 0; aext && aslot < 5; ++aslot) {
              int w319 = 0;
              if (aext->action_slots.type[aslot] > 3)
                continue;
              if (aext->action_slots.type[aslot] == 1 &&
                  aext->action_slots.weapon[aslot])
                w319 = CODOL_319WeaponForClient(
                    ps->clientNum, aext->action_slots.weapon[aslot]);
              if (aext->action_slots.type[aslot] == 1 && w319 <= 0)
                continue; /* no 3.19 number: no slot */
              placement.action_slot_type[aslot] =
                  aext->action_slots.type[aslot];
              placement.action_slot_weapon[aslot] =
                  w319 > 0 ? (uint32_t)w319 : 0;
            }
          }
          /* 3.19.26.22 clients number weapons from their own fixed list
           * (codol_319_csmap.h): the held gun and the offhand go by name */
          {
            int w319 = CODOL_319WeaponForClient(ps->clientNum, held_engine);
            int o319 = CODOL_319WeaponFromEngine((unsigned)ps->offHandIndex);
            placement.weapon = w319 > 0 ? (uint32_t)w319 : 0;
            SV_319TraceWeapon(0, ps->clientNum, held_engine, w319);
            placement.offhand = o319 > 0 ? (uint32_t)o319 : 0;
            placement.knife_row = CODOL_ServerMeleeRow(
                ps->clientNum); /* field 112 = 3.19 ps+1012 */
            /* field 192 = 3.19 ps+1380 (0x564): 4-digit hologram kill counter
             * on "C" weapons. The script publishes the held weapon's kills this
             * life (spawn, kill and weapon_change), not the match total: "per
             * life", and per gun. */
            {
              const codol_ps_ext_t *kc_ext = CODOL_PlayerStateExtConst(ps);
              placement.kill_counter =
                  kc_ext ? kc_ext->killstreak_hud.weapon_kills : 0;
            }
            if (placement.kill_counter > 9999u)
              placement.kill_counter = 9999u;
          }
          /* Engine weaponstate is the IW3 enum (+ CoDOL 27 offhand
           * detonate, 28..30 dive); QA uses IW4's, which inserts DROPPING_ALT
           * at 5: states 5..26 move up one (2.6.9.7 capture: reload 8, sprint
           * loop 24). Sent raw, sprint 23/24 read as the wrong sprint phases
           * and the client hid the gun while running. */
          {
            int st = ps->weaponstate;
            placement.weaponstate = st >= 0 && st <= 4    ? (uint32_t)st
                                    : st >= 5 && st <= 26 ? (uint32_t)(st + 1)
                                    : st == 27            ? 22u
                                                          : 0u;
          }
#define QA_CLAMP16(v) ((v) < -32768 ? -32768 : (v) > 32767 ? 32767 : (v))
          placement.weap_flags =
              (uint32_t)ps->weapFlags & 0x2u; /* offhand in use, as QA's */
          placement.weapon_time = QA_CLAMP16(ps->weaponTime);
          placement.weapon_delay = QA_CLAMP16(ps->weaponDelay);
          placement.restrict_kick = QA_CLAMP16(ps->weaponRestrictKickTime);
          placement.shot_count = (uint32_t)ps->weaponShotCount & 7u;
          placement.pos_frac =
              isfinite(ps->fWeaponPosFrac) ? ps->fWeaponPosFrac : 0.0f;
#undef QA_CLAMP16
          /* Primary hand as the C1 path publishes it
           * (CODOL_OverlayEnginePrimaryWeapon: C1 +0x268 weapAnim, +0x26c time,
           * +0x270 delay, +0x274 restrict kick, +0x278 state, +0x27c fire
           * latch, +0x280 shot count). QA's weapon block is the same layout
           * four bytes higher, and QA keeps C1's animation and state numbering
           * (2.6.9.7 capture: reload 8, sprint 24, animations 13/25/26 with
           * 0x400). */
          {
            codol_player_fields_t pf;
            unsigned k;
            memset(&pf, 0, sizeof(pf));
            placement.weapon_anim = 0;
            placement.weapon_latch = 0;
            if (CODOL_OverlayEnginePrimaryWeapon(&pf, ps)) {
              for (k = 0; k < CODOL_PLAYER_FIELDS; ++k) {
                unsigned off = CODOL_PlayerField(k)->offset;
                uint32_t v = pf.field[k];
                switch (off) {
                case 0x268: placement.weapon_anim = v & 0x7FFu; break;
                case 0x26c: placement.weapon_time = (int32_t)(int16_t)v; break;
                case 0x270: placement.weapon_delay = (int32_t)(int16_t)v; break;
                case 0x274: placement.restrict_kick = (int32_t)(int16_t)v; break;
                case 0x278: placement.weaponstate = v & 63u; break;
                case 0x27c: placement.weapon_latch = v & 1u; break;
                case 0x280: placement.shot_count = v & 7u; break;
                default: break;
                }
              }
            } else {
              static int qa_primary_reported;
              if (qa_primary_reported++ < 5)
                Com_Printf(CON_CHANNEL_SERVER,
                           "QA weapon block: C1 primary overlay refused state "
                           "%d anim %x\n",
                           ps->weaponstate, (unsigned)ps->weapAnim);
            }
            /* The second hand of a dual-wielded gun, as the C1 path publishes
             * it (CODOL_OverlayEngineSecondaryWeapon: C1 +0x284.. = hand 0's
             * block + 28, QA 648..). Without it the QA client predicted the
             * left gun from nothing. */
            placement.dual_wield = 0;
            {
              static int last_dual[MAX_CLIENTS];
              int dual_now = CODOL_WeaponStateIsDualWielding(ps) ? 1 : 0;
              if ((unsigned)ps->clientNum < MAX_CLIENTS &&
                  last_dual[ps->clientNum] != dual_now + 1) {
                last_dual[ps->clientNum] = dual_now + 1;
                Com_Printf(CON_CHANNEL_SERVER,
                           "QA akimbo: client %d weapon %d dual wield %d\n",
                           ps->clientNum, ps->weapon, dual_now);
              }
            }
            if (!holstered && CODOL_WeaponStateIsDualWielding(ps)) {
              codol_weapon_hand_t hand;
              codol_engine_hand_t eh;
              codol_player_fields_t sf;
              memset(&sf, 0, sizeof(sf));
              if (CODOL_WeaponStateHand(ps, 1, &hand)) {
                eh.state = (unsigned)hand.state;
                eh.animation = (unsigned)hand.animation;
                eh.time = hand.time;
                eh.delay = hand.delay;
                eh.restrict_time = hand.restrict_time;
                eh.shot_count = hand.shot_count;
                eh.fresh_pull = hand.fresh_pull;
                if (CODOL_OverlayEngineSecondaryWeapon(&sf, 1, &eh)) {
                  placement.dual_wield = 1;
                  for (k = 0; k < CODOL_PLAYER_FIELDS; ++k) {
                    unsigned off = CODOL_PlayerField(k)->offset;
                    uint32_t v = sf.field[k];
                    switch (off) {
                    case 0x284: placement.hand1_anim = v & 0x7FFu; break;
                    case 0x288: placement.hand1_time = (int32_t)(int16_t)v; break;
                    case 0x28c: placement.hand1_delay = (int32_t)(int16_t)v; break;
                    case 0x290: placement.hand1_restrict = (int32_t)(int16_t)v; break;
                    case 0x294: placement.hand1_state = v & 63u; break;
                    case 0x298: placement.hand1_latch = v & 1u; break;
                    case 0x29c: placement.hand1_shot_count = v & 7u; break;
                    default: break;
                    }
                  }
                }
              }
            }
            /* Rechamber (state 7): QA's rechamber delay is the bolt time, or 1
             * when the gun has none (sub_422E80), so it reaches 0 early in the
             * pump, where the rechamber handler swallows it (bolt event, no
             * shot) while weaponTime runs and the per-weapon pump bit is set. A
             * delay that is still running when the pump ends is a committed
             * delayed shot instead (sub_424C70 tail -> sub_4290E0 -> sub_425250
             * a2): with the trigger held through the pump the client fired
             * while the server, like QA's own pin, held the gun at
             * weaponTime 1. So the delay is sent as QA has it after the bolt: 0
             * unless a bolt timer ends well inside the pump. */
            placement.weapon_anim_clip = NULL;
            if (held_engine && (int)held_engine < BG_GetNumWeapons()) {
              const struct WeaponDef *adef = BG_GetWeaponDef((int)held_engine);
              unsigned aslot = placement.weapon_anim & 0x1FFu;
              if (adef && aslot < 33)
                placement.weapon_anim_clip = adef->szXAnims[aslot];
              if (adef && CODOL_319TraceWeaponAnims()) {
                /* once per definition: its 33 clip names, to map the server's
                 * animation numbers */
                static const struct WeaponDef *listed[64];
                unsigned li, k;
                for (li = 0; li < 64 && listed[li] && listed[li] != adef;
                     ++li) {
                }
                if (li < 64 && !listed[li]) {
                  listed[li] = adef;
                  for (k = 0; k < 33; ++k)
                    Com_Printf(
                        CON_CHANNEL_SERVER, "3.19 server clip %s %u %s\n",
                        adef->szInternalName ? adef->szInternalName : "?", k,
                        adef->szXAnims[k] ? adef->szXAnims[k] : "-");
                }
              }
            }
            if (placement.weaponstate == 7 && placement.weapon_delay > 0 &&
                placement.weapon_delay + 50 > placement.weapon_time)
              placement.weapon_delay = 0;
            /* holstered for a ladder/mantle on the server: QA keeps the gun and
             * hides it from the movement flag alone, so no drop/raise state and
             * no timers */
            if (holstered) {
              placement.weaponstate = 0;
              placement.weapon_anim = 0;
              placement.weapon_time = placement.weapon_delay = 0;
            }
            /* Semi-auto / burst trigger: QA refuses another shot while ps+644
             * (shots this pull, our field 87) is nonzero and clears it on
             * release (sub_424C70 / sub_424830); the C1 server keeps that in
             * weapFlags 0x100 (armed on the press edge, consumed by the first
             * shot) and leaves weaponShotCount at 0 for a single-shot gun. Sent
             * as 0 every snapshot, the client re-fired while the trigger was
             * still held. */
            {
              const struct WeaponDef *hdef =
                  ps->weapon > 0 && ps->weapon < BG_GetNumWeapons()
                      ? BG_GetWeaponDef((int)ps->weapon)
                      : NULL;
              if (hdef && hdef->fireType != WEAPON_FIRETYPE_FULLAUTO &&
                  (cl->lastUsercmd.buttons & BUTTON_ATTACK) &&
                  !(ps->weapFlags & 0x100) && placement.shot_count == 0)
                placement.shot_count = 1;
            }
            /* Movement/mode/flags/aim as C1 publishes them: pm_flags (+0x0c,
             * ADS and sprint bits in CoDOL meaning, not raw IW3), pm_type
             * (+0x04), otherFlags
             * (+0x10), eFlags (+0xec), ADS fraction (+0x348), aim spread
             * (+0x34c), spread override (+0x354/+0x358). Each overlay is
             * atomic; a refused one leaves the raw value in place. */
            {
              codol_player_fields_t mf;
              int mode_ok, flags_ok, aim_ok, move_ok;
              memset(&mf, 0, sizeof(mf));
              move_ok = CODOL_OverlayEngineMovement(&mf, ps);
              mode_ok = CODOL_OverlayEnginePlayerMode(&mf, ps);
              flags_ok = CODOL_OverlayEnginePlayerFlags(&mf, ps);
              aim_ok = CODOL_OverlayEngineAim(&mf, ps);
              placement.eflags = 0;
              placement.aim_spread = 0.0f;
              placement.spread_override = placement.spread_override_state = 0;
              for (k = 0; k < CODOL_PLAYER_FIELDS; ++k) {
                unsigned off = CODOL_PlayerField(k)->offset;
                uint32_t v = mf.field[k];
                if (move_ok && off == 0x00c)
                  placement.pm_flags = v;
                else if (mode_ok && off == 0x004 && v < 256)
                  placement.pm_type = v;
                else if (mode_ok && off == 0x010 && v)
                  placement.other_flags = v;
                else if (flags_ok && off == 0x0ec)
                  placement.eflags = v & 0x3FFFFFFFu;
                else if (aim_ok && off == 0x348)
                  memcpy(&placement.pos_frac, &v, 4);
                else if (aim_ok && off == 0x34c)
                  memcpy(&placement.aim_spread, &v, 4);
                else if (aim_ok && off == 0x354)
                  placement.spread_override = v;
                else if (aim_ok && off == 0x358)
                  placement.spread_override_state = v;
                /* stance transition, view clamps and mantle (movement overlay)
                 */
                else if (move_ok && off == 0x160)
                  placement.view_height_lerp_time = (int32_t)v;
                else if (move_ok && off == 0x164)
                  placement.view_height_lerp_target = (int32_t)v;
                else if (move_ok && off == 0x168)
                  placement.view_height_lerp_down = v & 1u;
                else if (move_ok && off == 0x16c)
                  memcpy(&placement.view_clamp_base[0], &v, 4);
                else if (move_ok && off == 0x170)
                  memcpy(&placement.view_clamp_base[1], &v, 4);
                else if (move_ok && off == 0x174)
                  memcpy(&placement.view_clamp_range[0], &v, 4);
                else if (move_ok && off == 0x178)
                  memcpy(&placement.view_clamp_range[1], &v, 4);
                else if (move_ok && off == 0x1a0)
                  memcpy(&placement.prone_direction, &v, 4);
                else if (move_ok && off == 0x1a4)
                  memcpy(&placement.prone_direction_pitch, &v, 4);
                else if (move_ok && off == 0x1a8)
                  memcpy(&placement.prone_torso_pitch, &v, 4);
                else if (move_ok && off == 0x258)
                  memcpy(&placement.mantle_yaw, &v, 4);
                else if (move_ok && off == 0x25c)
                  placement.mantle_timer = (int32_t)v;
                else if (move_ok && off == 0x260)
                  placement.mantle_trans_index = v & 15u;
                else if (move_ok && off == 0x264)
                  placement.mantle_flags = v & 0xFFu;
              }
              if (!isfinite(placement.view_clamp_base[0]) ||
                  !isfinite(placement.view_clamp_base[1]) ||
                  !isfinite(placement.view_clamp_range[0]) ||
                  !isfinite(placement.view_clamp_range[1]))
                placement.view_clamp_base[0] = placement.view_clamp_base[1] =
                    placement.view_clamp_range[0] =
                        placement.view_clamp_range[1] = 0.0f;
              if (!isfinite(placement.mantle_yaw))
                placement.mantle_yaw = 0.0f;
              if (!isfinite(placement.prone_direction) ||
                  !isfinite(placement.prone_direction_pitch) ||
                  !isfinite(placement.prone_torso_pitch))
                placement.prone_direction = placement.prone_direction_pitch =
                    placement.prone_torso_pitch = 0.0f;
              {
                static int qa_overlay_reported;
                if ((!move_ok || !mode_ok || !flags_ok || !aim_ok) &&
                    qa_overlay_reported++ < 5)
                  Com_Printf(CON_CHANNEL_SERVER,
                             "QA player overlays: movement %d mode %d flags %d "
                             "aim %d\n",
                             move_ok, mode_ok, flags_ok, aim_ok);
              }
            }
          }
          /* leg/torso animation (QA numbering by name) and sprint state as C1
           * publishes them; QA keeps both blocks four bytes above C1's */
          {
            codol_player_fields_t af;
            unsigned k;
            memset(&af, 0, sizeof(af));
            if (CODOL_OverlayEnginePlayerAnimations(&af, ps) &&
                CODOL_OverlayEngineSprint(&af, ps)) {
              for (k = 0; k < CODOL_PLAYER_FIELDS; ++k) {
                unsigned off = CODOL_PlayerField(k)->offset;
                uint32_t v = af.field[k];
                switch (off) {
                case 0x0e4: placement.corpse_index = SV_QACorpseIndex(ps->clientNum, v & 7u); break;
                case 0x0c0: placement.legs_timer = v & 0xFFFFu; break;
                /* 3.19 clients number player animations their own way
                 * (CODOL_319PlayerAnim, as the entities): QA numbers here
                 * played pt_flinch_pistol_right for a pistol shot and
                 * pb_sprint_assault for the idle stance on the player's own
                 * body (third person, killcam) */
                case 0x0c4: placement.legs_anim = CODOL_319PlayerAnim(v); break;
                case 0x0c8: placement.torso_timer = v & 0xFFFFu; break;
                case 0x0cc: placement.torso_anim = CODOL_319PlayerAnim(v); break;
                case 0x238: placement.sprint_button_up = v & 1u; break;
                case 0x23c: placement.sprint_delay = v & 1u; break;
                case 0x240: placement.last_sprint_start = (int32_t)v; break;
                case 0x244: placement.last_sprint_end = (int32_t)v; break;
                case 0x248: placement.sprint_max_length = v & 0xFFFFu; break;
                default: break;
                }
              }
            } else {
              static int qa_anim_reported;
              if (qa_anim_reported++ < 5)
                Com_Printf(CON_CHANNEL_SERVER,
                           "QA player animation/sprint overlay refused (legs "
                           "%d torso %d)\n",
                           ps->legsAnim, ps->torsoAnim);
            }
            placement.movement_dir =
                ps->movementDir >= -128 && ps->movementDir <= 127
                    ? ps->movementDir
                    : 0;
            placement.bob_cycle = (uint32_t)ps->bobCycle & 0xFFu;
            /* hit-direction arrow: the engine's P_DamageFeedback values,
             * byte/7-bit narrowed */
            placement.damage_event = (uint32_t)ps->damageEvent & 0xFFu;
            placement.damage_yaw = (uint32_t)ps->damageYaw & 0xFFu;
            placement.damage_pitch = (uint32_t)ps->damagePitch & 0xFFu;
            placement.damage_count = (uint32_t)ps->damageCount & 0x7Fu;
            /* Mantle: as for the entity (SV_QABuildPlayerEntity), the server's
             * legs/torso stay on idle while a C1 client plays the mantle from
             * EF_MANTLE; the followed body in a QA killcam is built from this
             * playerState, so name the mantle animation here too. */
            if (ps->eFlags & 0x10000) {
              static unsigned ps_toggle[MAX_CLIENTS];
              int *ps_mantling = ps_mantle_reset;
              int c = ps->clientNum;
              const char *name = CODOL_MantleAnimName(ps);
              unsigned anim = !name ? 0 : CODOL_319PlayerAnimByName(name);
              if (anim && c >= 0 && c < MAX_CLIENTS) {
                if (!ps_mantling[c])
                  ps_toggle[c] ^= 0x400u;
                ps_mantling[c] = 1;
                placement.legs_anim = placement.torso_anim =
                    anim | ps_toggle[c];
              }
            } else {
              static int *mantle_reset = ps_mantle_reset;
              if (ps->clientNum >= 0 && ps->clientNum < MAX_CLIENTS)
                mantle_reset[ps->clientNum] = 0;
            }
          }
          /* playerState events (3.19 numbering) */
          {
            unsigned k;
            placement.event_sequence = (uint32_t)ps->eventSequence & 0xFFu;
            /* A viewer who does not predict this player state (following
             * another player, or in a killcam — including final killcam of
             * one's own kill) plays 1P fire / reload / switch events from here.
             * Verified in 3.19 CG_EntityEvent (0x532910): cases 54/55
             * (EV_SV_FIRE_WEAPON*) at 0x5338db require isPlayerView != 0 and
             * call CG_FireWeapon(..., isPlayerView=1) for 1P muzzle flash +
             * sound, whereas 3P entity events 41/42 at 0x533973 require
             * isPlayerView == 0 (no 1P muzzle flash). */
            placement.events319 = 0;
            {
              int is_killcam =
                  G_GetClientArchiveTime((int)(cl - svs.clients)) > 0;
              int killer_ent_override =
                  is_killcam && SV_QA_FLAG("codol_319KillcamKillerEntity");
              if ((ps->clientNum != (int)(cl - svs.clients) || is_killcam) &&
                  !killer_ent_override) {
                placement.events319 = 1;
                for (k = 0; k < 4; ++k) {
                  /* Retail CG_EntityEvent (0x532910) skips case 41/42
                   * (EV_FIRE_WEAPON*) when isPlayerView (a4) != 0; 1P
                   * playerState fire events must use EV_SV_FIRE_WEAPON*
                   * (54/55). */
                  int n = ps->events[k] == 26   ? 54
                          : ps->events[k] == 27 ? 55
                          : ps->events[k]
                              ? CODOL_319EventFromEngine(
                                    (unsigned)ps->events[k])
                              : 0;
                  uint32_t param = 0;
                  sv_319_event_client = ps->clientNum;
                  if (n > 0 &&
                      !SV_319EventParam((unsigned)n, (unsigned)ps->events[k],
                                        ps->clientNum, (int)(cl - svs.clients),
                                        (uint32_t)ps->eventParms[k], &param))
                    n = 0;
                  sv_319_event_client = -1;
                  placement.events[k] = n > 0 ? (uint32_t)n : 0;
                  placement.event_params[k] = n > 0 ? param : 0;
                }
              }
            }
          }
          placement.arrays =
              CODOL_QABuildPlayerArrays(ps, &qa_arrays) ? &qa_arrays : NULL;
        }
        /* HUD elements (hitmarker, timers, notifications): the C1 wire form of
         * ps->hud, renumbered to the QA material/localized slots */
        {
          static codol_hud_state_t qa_hud;
          static unsigned last_count[MAX_CLIENTS][2], last_missing[MAX_CLIENTS];
          static int last_ok[MAX_CLIENTS];
          int slot_num = (int)(cl - svs.clients);
          unsigned missing = 0;
          /* codol_qaHud 1 sends the HUD; off (or unset) writes the empty gate.
           * Live via rcon, so a bad element can be switched off without a
           * restart. */
          /* typed read: a +set/set cvar is a string cvar, whose ->integer is
           * the string pointer (cvar_t value union), never 0 */
          int hud_mode = SV_QA_FLAG("codol_qaHud");
          int ok = hud_mode && CODOL_CollectServerHud(&qa_hud, &ps->hud);
          if (ok) {
            objective_t high_obj[16];
            unsigned oi;
            memset(qa_hud.objectives, 0, sizeof(qa_hud.objectives));
            memset(high_obj, 0, sizeof(high_obj));
            CODOL_FillHighObjectives(ps->clientNum, high_obj);
            for (oi = 0; oi < CODOL_OBJECTIVE_SLOTS; ++oi) {
              const objective_t *o = oi < 16 ? &ps->objective[oi] : &high_obj[oi - 16];
              codol_objective_t *slot = &qa_hud.objectives[oi];
              if (o->state <= OBJST_EMPTY || o->state > 5)
                continue;
              slot->state = (uint32_t)o->state;
              memcpy(&slot->field[0], &o->origin[0], sizeof(uint32_t));
              memcpy(&slot->field[1], &o->origin[1], sizeof(uint32_t));
              memcpy(&slot->field[2], &o->origin[2], sizeof(uint32_t));
              {
                /* o->icon is a native IW3 CS_MATERIALS index (G_MaterialIndex);
                 * CODOL_QATranslateHud reads CODOL_CS_MATERIALS + field[3], so
                 * translate through the C1 material bank first (same as
                 * codol_sv_gameframe.c:503). Unmapped 0 falls back to 3.19's
                 * yellow concentric "objective" shader. */
                int wire_icon =
                    o->icon > 0 ? CODOL_ServerMaterialToWire((unsigned)o->icon)
                                : 0;
                slot->field[3] =
                    (wire_icon > 0 && wire_icon < CODOL_HUD_MATERIAL_SLOTS)
                        ? (uint32_t)wire_icon
                        : 0u;
              }
              /* 3.19 sub_4434C0 uses objective->origin only when entNum == 2047
               * (0x7ff); any other value tracks cg_entities[entNum]. */
              slot->field[4] =
                  (o->entNum >= 0 && o->entNum < ENTITYNUM_WORLD)
                      ? (uint32_t)o->entNum
                      : CODOL_OBJECTIVE_NO_ENTITY;
              slot->field[5] = (o->teamNum >= 0 && o->teamNum < 16) ? (uint32_t)o->teamNum : 0u;
            }
            ok = CODOL_QATranslateHud(&qa_hud, &missing);
          }
          /* codol_qaHud 2: material elements only (the hitmarker and other
           * shaders); the text/value/timer elements of the death screen
           * preceded a client EXE_CLIENT_TRANSMITERROR on 2026-10-30 and stay
           * out until understood. */
          if (ok && hud_mode == 2) {
            unsigned a, e, kept;
            for (a = 0; a < 2; ++a) {
              for (e = kept = 0; e < qa_hud.count[a]; ++e)
                if (qa_hud.elements[a][e].field[3] == 4)
                  qa_hud.elements[a][kept++] = qa_hud.elements[a][e];
              qa_hud.count[a] = kept;
            }
          }
          placement.hud = ok ? &qa_hud : NULL;
          if (slot_num >= 0 && slot_num < MAX_CLIENTS &&
              (last_ok[slot_num] != ok + 1 ||
               (ok && (last_count[slot_num][0] != qa_hud.count[0] ||
                       last_count[slot_num][1] != qa_hud.count[1] ||
                       last_missing[slot_num] != missing)))) {
            last_ok[slot_num] = ok + 1;
            last_count[slot_num][0] = ok ? qa_hud.count[0] : 0;
            last_count[slot_num][1] = ok ? qa_hud.count[1] : 0;
            last_missing[slot_num] = missing;
            if (ok) {
              unsigned a, e, f;
              Com_Printf(CON_CHANNEL_SERVER,
                         "QA hud: client %d archival %u current %u, %u "
                         "unplaced names\n",
                         slot_num, qa_hud.count[0], qa_hud.count[1], missing);
              /* every nonzero wire field, table index:value (3 type, 4
               * material, 0 color, 2/1 x/y, 6/5 width/height, 22 text, 33
               * label, 14 flags) */
              for (a = 0; a < 2; ++a)
                for (e = 0; e < qa_hud.count[a]; ++e) {
                  char line[600];
                  size_t len = 0;
                  for (f = 0; f < CODOL_HUD_FIELDS && len < sizeof(line) - 24;
                       ++f)
                    if (qa_hud.elements[a][e].field[f])
                      len += (size_t)Com_sprintf(
                          line + len, sizeof(line) - len, " %u:%x", f,
                          qa_hud.elements[a][e].field[f]);
                  line[len] = 0;
                  Com_Printf(CON_CHANNEL_SERVER, "QA hud %s %u:%s\n",
                             a ? "cur" : "arc", e, line);
                }
            } else if (hud_mode)
              Com_Printf(CON_CHANNEL_SERVER, "QA hud: client %d not sent: %s\n",
                         slot_num,
                         codol_player_failure ? codol_player_failure
                                              : "collect failed");
          }
        }
        {
          codol_qa_client_t clients[CODOL_QA_MAX_CLIENTS];
          const codol_qa_client_t *appearance = SV_QAAppearance();
          size_t nclients = 0;
          int slot;
          int max_cmd_seq = n ? (int)cmds[n - 1].seq : cl->reliableAcknowledge;
          for (slot = 0;
               slot < sv_maxclients->integer && slot < CODOL_QA_MAX_CLIENTS;
               ++slot) {
            const client_t *other = &svs.clients[slot];
            const clientState_t *cs;
            if (other->state < CS_CONNECTED)
              continue;
            if (other != cl &&
                !CODOL_PlayerNameDeliveredToClient(cl, (unsigned)slot,
                                                   max_cmd_seq))
              continue;
            cs = G_GetClientState(slot);
            if (!cs)
              continue;
            memset(&clients[nclients], 0, sizeof(clients[nclients]));
            clients[nclients].slot = (uint8_t)slot;
            clients[nclients].team = (uint8_t)((unsigned)cs->team & 7u);
            clients[nclients].battery_energy =
                CODOL_HostGetBatteryEnergy(other->gentity ? other->gentity->s.number : slot);
            /* The viewed player's abilities (perks), which QA copies into the
             * playerState it predicts with. Without them the client ran the
             * gun's reload, raise/drop, fire and sprint-out clocks at 1x while
             * the server ran them scaled: the server's shot came first (after a
             * sprint, after landing), the client never predicted it, and QA
             * plays the local player's shots only from its own prediction: a
             * kill with no sound and no muzzle flash. C1 masks are words 0..3
             * of QA's five; C1's 23 value slots are QA's slots 0..22 (both
             * mp/coAbilityModifiersTable.csv, column 2). */
            if (ps && slot == ps->clientNum) {
              codol_ps_ext_t ability_state;
              CODOL_PlayerStateExtFetch(&ability_state, ps);
              if (ability_state.abilities_known) {
                unsigned w;
                clients[nclients].abilities = 1;
                /* QA's table names ids 0..41 as C1's does and diverges from 42
                 * (C1 42 modMoveSpeedScale is QA's modExplosiveBullets, C1 52
                 * modFallDamageScale QA's modFriendlyRadarOnly; read from a
                 * running QA client 2026-11-16), so only ids 0..41 are
                 * forwarded: word 0 and the top ten bits of word 1. */
                /* codoMP_319 builds them from 3.19's own tables
                 * (codol_319Tables): every id and all six words are the
                 * client's, as the server's PM_Weapon block has them */
                for (w = 0;
                     w < CODOL_ABILITY_MASK_WORDS && w < CODOL_QA_ABILITY_MASKS;
                     ++w)
                  clients[nclients].ability_masks[w] =
                      ability_state.abilities.masks[w];
                for (w = 0;
                     w < CODOL_ABILITY_VALUES && w < CODOL_QA_ABILITY_VALUES;
                     ++w)
                  clients[nclients].ability_values[w] =
                      isfinite(ability_state.abilities.values[w])
                          ? ability_state.abilities.values[w]
                          : 0.0f;
                {
                  static uint32_t logged_masks[MAX_CLIENTS]
                                              [CODOL_ABILITY_MASK_WORDS];
                  if (slot < MAX_CLIENTS &&
                      memcmp(logged_masks[slot], ability_state.abilities.masks,
                             sizeof(logged_masks[slot]))) {
                    memcpy(logged_masks[slot], ability_state.abilities.masks,
                           sizeof(logged_masks[slot]));
                    Com_Printf(
                        CON_CHANNEL_SERVER,
                        "QA abilities: client %d masks %08x %08x %08x %08x "
                        "(reload %.2f recovery %.2f switch %.2f fire %.2f ads "
                        "%.2f)\n",
                        slot, ability_state.abilities.masks[0],
                        ability_state.abilities.masks[1],
                        ability_state.abilities.masks[2],
                        ability_state.abilities.masks[3],
                        ability_state.abilities.values[1],
                        ability_state.abilities.values[6],
                        ability_state.abilities.values[11],
                        ability_state.abilities.values[12],
                        ability_state.abilities.values[5]);
                  }
                }
              }
            }
            /* Refreshed once before this loop, only when the cvar changes.
             * Every client: the client's first-person arms and every
             * third-person body come from it (without it bots render
             * invisible). Use a complete outfit (body, boots, jacket, hands,
             * head); the bot-join crashes seen with jacket+hands only coincided
             * with ET_PLAYER entities written in the event-table layout. */
            {
              const codol_qa_client_t *look =
                  SV_QAPlayerAppearance(slot, appearance);
              if (look && look->appearance) {
                clients[nclients].appearance = 1;
                clients[nclients].char_type = look->char_type;
                clients[nclients].gender = look->gender;
                clients[nclients].skin = look->skin;
                memcpy(clients[nclients].look, look->look, sizeof(look->look));
              }
            }
            /* C1 FFA leaves players on TEAM_FREE (0); the 2.6.9.7 FFA server
             * publishes 2 (allies) for a playing client, and QA keeps a 0-team
             * player in the spectator/loadout flow. Publish 2 for a playing
             * free-team client. */
            /* Only the receiving client is published as 2: other free-team
             * players published as 2 too read as teammates (friendly minimap
             * blips, flipping to enemy whenever their session state left
             * "playing"). Every other playing free-team player is published as
             * 1, so FFA opponents are always enemies. */
            /* Dead is still a match participant: the bots die every few
             * seconds, and publishing 0 for SESS_STATE_DEAD (1) flipped their
             * blips and our own entry between team and spectator. Only
             * spectators (2) keep team 0. */
            /* Free-for-all ignores the team word entirely: scripts (the
             * killstreak handlers, the bot trainer) give FFA players
             * axis/allies, and a bot left on "allies" (2) read as the
             * receiver's teammate (a friendly tag). */
            /* Death and the killcam park a player in session state 2 too, with
             * team still 0: publishing that as 0 blanked the dead player's
             * entry in QA (team and appearance both read 0, so the killer's
             * arms in a killcam and our own after death fell back to the
             * default model). Only a real spectator (team 3) keeps team 0. */
            char gametype[16];
            if (!Q_stricmp(Cvar_VariableStringBuffer("g_gametype", gametype,
                                                     sizeof(gametype)),
                           "dm") &&
                other->gentity && other->gentity->client &&
                (other->gentity->client->sess.sessionState != 2 ||
                 cs->team != 3))
              clients[nclients].team = other == cl ? 2 : 1;
            else if (cs->team == 0 && other->gentity &&
                     other->gentity->client &&
                     other->gentity->client->sess.sessionState != 2)
              clients[nclients].team = other == cl ? 2 : 1;
            {
              static int last_team[MAX_CLIENTS] = {-1};
              if (last_team[slot] != cs->team) {
                last_team[slot] = cs->team;
                Com_Printf(CON_CHANNEL_SERVER,
                           "QA client entry: slot %d team %d (session state %d)"
                           "%c",
                           slot, cs->team,
                           other->gentity && other->gentity->client
                               ? other->gentity->client->sess.sessionState
                               : -1,
                           10);
              }
            }
            ++nclients;
          }
          {
            /* codoMP_319: the visible entities in 3.19's entityState, other
             * players' client entries in 3.19's client table, then the 3.19
             * message (codol_319_snapshot.h). Origins are encoded around
             * configstring 16 as the gamestate sent it. Full snapshots only for
             * now (deltaNum 0; the baseline frame 0x08 goes out empty). */
            static codol_319_entity_t ents319[CODOL_319_MAX_ENTITIES];
            size_t n319 = 0;
            static codol_319_actor_t actors319[32];
            static unsigned char actor_ok[CODOL_319_MAX_ENTITIES * 2 + 8];
            size_t na319 = 0;
            unsigned dbg_copied = 0, dbg_canon = 0, dbg_act_ents = 0,
                     dbg_act_sent = 0;
            static codol_319_animcmd_t
                anims319[CODOL_ACTOR_ANIM_SNAPSHOT_LIMIT];
            size_t nanim319 = 0;
            unsigned act_num[32], nact = 0, dbg_anim_in = 0, dbg_anim_drop = 0;
            int anim_prepared = 0;
            float center[3] = {0.0f, 0.0f, 0.0f};
            int have_center = 0;
            const cvar_t *mc = Cvar_FindVar("codol_qaMapCenter");
            const char *cs16 =
                (mc && mc->string && *mc->string)
                    ? mc->string
                    : CODOL_GetEffectiveConfigstring(
                          CODOL_ServerConfigstrings(),
                          CODOL_ServerInheritedConfigstrings(), 16);
            codol_319_snapshot_t snap;
            if (cs16 && *cs16 &&
                sscanf(cs16, "%f %f %f", &center[0], &center[1], &center[2]) ==
                    3) {
              snapshotEntityNumbers_t eNums;
              const clientSnapshot_t *frame =
                  &cl->frames[cl->netchan.outgoingSequence & PACKET_MASK];
              int archived =
                  G_GetClientArchiveTime((int)(cl - svs.clients)) > 0 &&
                  frame->num_entities > 0 && svsHeader.numSnapshotEntities > 0;
              int k, j, count;
              have_center = 1;
              memset(&eNums, 0, sizeof(eNums));
              if (!archived)
                SV_AddEntitiesVisibleFromPoint(ps->origin,
                                               (int)(cl - svs.clients), &eNums);
              count =
                  archived ? frame->num_entities : eNums.numSnapshotEntities;
              qa_viewed_client = ps->clientNum;
              {
                /* the AI the recipient sees: composition records (3.19 actor
                 * channel), captured when this snapshot was built. A capture
                 * that failed sends no actors, and then no actor entity either:
                 * the client composes an actor entity only from its record. */
                codol_actor_state_t canon[32];
                unsigned canon_n = 0, ai;
                memset(actor_ok, 0, sizeof(actor_ok));
                dbg_copied = (unsigned)CODOL_CopyClientSnapshotActors(
                    (unsigned)(cl - svs.clients),
                    (uint32_t)cl->netchan.outgoingSequence, canon, 32,
                    &canon_n);
                dbg_canon = canon_n;
                if (dbg_copied)
                  for (ai = 0; ai < canon_n && na319 < 32; ++ai) {
                    codol_319_actor_t rec;
                    if (!SV_319BuildActor(&canon[ai], &rec))
                      continue;
                    actors319[na319++] = rec;
                    if (rec.field[20] < sizeof(actor_ok))
                      actor_ok[rec.field[20]] = 1;
                  }
              }
              for (k = 0; k < count && n319 < CODOL_319_MAX_ENTITIES; ++k) {
                const entityState_t *es =
                    archived
                        ? &svsHeader
                               .snapshotEntities[(frame->first_entity + k) %
                                                 svsHeader.numSnapshotEntities]
                        : &SV_GentityNum(eNums.snapshotEntities[k])->s;
                codol_319_entity_t entry;
                if (es->number < 0 || es->number >= 2047)
                  continue;
                if (es->eType == ET_ACTOR)
                  ++dbg_act_ents;
                /* The receiver is drawn from its player state. A killcam's
                 * killer is sent for its events (body hidden): 3.19 plays
                 * killcam gunfire from the killer's entity events, not from
                 * replayed player-state events (left out, mid-match killcams
                 * went silent, 2026-11-18), so archived frames carry no
                 * player-state events (sv events319).
                 * codol_319KillcamKillerEntity 0 leaves the killer out. */
                if (es->eType == ET_PLAYER && es->number == ps->clientNum &&
                    (!archived || !SV_QA_FLAG("codol_319KillcamKillerEntity")))
                  continue;
                if (!SV_319BuildEntity(es, (unsigned)(cl - svs.clients), &entry,
                                       (uint32_t)svs.time, ps->clientNum,
                                       archived))
                  continue;
                if (entry.etype == 19 && !actor_ok[entry.number])
                  continue; /* no composition: not sent */
                if (entry.etype == 19) {
                  ++dbg_act_sent;
                  if (nact < 32)
                    act_num[nact++] = entry.number;
                }
                for (j = (int)n319;
                     j > 0 && ents319[j - 1].number > entry.number; --j)
                  ents319[j] = ents319[j - 1];
                ents319[j] = entry;
                ++n319;
              }
              {
                /* the journal's animation commands for the actors this snapshot
                 * carries (entity list as the PVS membership), translated
                 * to 3.19's animation numbers by name */
                static codol_animcmd_t cmds[CODOL_ACTOR_ANIM_SNAPSHOT_LIMIT];
                codol_entity_state_t fake[32];
                unsigned written = 0, fi;
                memset(fake, 0, sizeof(fake));
                for (fi = 0; fi < nact; ++fi) {
                  fake[fi].type = 18;
                  fake[fi].number = (uint16_t)act_num[fi];
                }
                if (dbg_copied &&
                    CODOL_ActorDeliveryPrepare(
                        (unsigned)(cl - svs.clients),
                        (uint32_t)cl->netchan.outgoingSequence,
                        (unsigned)svsHeader.clients[cl - svs.clients]
                            .messageAcknowledge,
                        fake, nact, cmds, CODOL_ACTOR_ANIM_SNAPSHOT_LIMIT,
                        &written)) {
                  anim_prepared = 1;
                  dbg_anim_in = written;
                  nanim319 = SV_319AnimCommands(cmds, written, ents319, n319,
                                                archived, anims319,
                                                CODOL_ACTOR_ANIM_SNAPSHOT_LIMIT,
                                                &dbg_anim_drop);
                } else if (dbg_copied && nact) {
                  static int last_fail[MAX_CLIENTS];
                  int fslot = (int)(cl - svs.clients);
                  if (svs.time - last_fail[fslot] > 3000) {
                    last_fail[fslot] = svs.time;
                    Com_Printf(CON_CHANNEL_SERVER,
                               "3.19 actors: animation delivery refused: %s\n",
                               codol_actor_delivery_failure
                                   ? codol_actor_delivery_failure
                                   : "unknown");
                  }
                }
              }
            }
            {
              /* codol_319TraceActors 1: one line per client every 3 s with what
               * actor delivery did */
              static int last_actor_report[MAX_CLIENTS];
              int aslot = (int)(cl - svs.clients);
              if (SV_QA_FLAG("codol_319TraceActors") &&
                  svs.time - last_actor_report[aslot] > 3000) {
                last_actor_report[aslot] = svs.time;
                Com_Printf(CON_CHANNEL_SERVER,
                           "3.19 actors: client %d: capture %s, %u captured, "
                           "%u composition(s) built, "
                           "%u actor entit%s in view, %u sent\n",
                           aslot, dbg_copied ? "ok" : "FAILED", dbg_canon,
                           (unsigned)na319, dbg_act_ents,
                           dbg_act_ents == 1 ? "y" : "ies", dbg_act_sent);
                Com_Printf(
                    CON_CHANNEL_SERVER,
                    "3.19 actors: animation commands: %u from the journal, %u "
                    "sent, %u dropped (no 3.19 animation of that name)\n",
                    dbg_anim_in, (unsigned)nanim319, dbg_anim_drop);
                if (!dbg_copied) {
                  unsigned cv = 0, cs = 0, cc = 0;
                  int we = -1, wc = CODOL_ActorCaptureWhy(&we);
                  CODOL_ActorCaptureState((unsigned)aslot, &cv, &cs, &cc);
                  Com_Printf(
                      CON_CHANNEL_SERVER,
                      "3.19 actors: why: capture valid %u seq %u (wanted %u) "
                      "count %u; last produce failure code %d entity %d\n",
                      cv, cs, (unsigned)cl->netchan.outgoingSequence, cc, wc,
                      we);
                }
              }
            }
            if (SV_QASnapFlags(cl) & 0x08)
              nclients = n319 = 0;
            memset(&snap, 0, sizeof(snap));
            snap.reliable_ack = (uint32_t)cl->lastClientCommand;
            snap.server_time = (uint32_t)svs.time;
            snap.snap_flags = SV_QASnapFlags(cl);
            snap.cmds = cmds;
            snap.ncmds = n;
            snap.ps = &placement;
            snap.clients = clients;
            snap.nclients = nclients;
            snap.center = have_center ? center : NULL;
            if (!have_center) {
              static int warned_feed;
              if (warned_feed != sv.checksumFeed) {
                warned_feed = sv.checksumFeed;
                Com_PrintWarning(
                    CON_CHANNEL_SERVER,
                    "3.19 snapshot: CS_MAP_CENTER (slot 16) is empty; sending "
                    "0 entities and 0 actors (mode missing setMapCenter?)\n");
              }
            }
            snap.entities = ents319;
            snap.actors = actors319;
            snap.nactors = have_center ? na319 : 0;
            snap.nentities = have_center ? n319 : 0;
            snap.anims = have_center ? anims319 : NULL;
            snap.nanims = have_center ? nanim319 : 0;
            {
              int zslot = (int)(cl - svs.clients);
              CODOL_HostGetZarenaSkills(zslot, snap.zarena_skills);
              CODOL_DmzFillGate12((int)placement.client_num, snap.dmz_gate12,
                                  &snap.dmz_gate12_mask);
              if (!snap.dmz_gate12_mask)
                CODOL_ZhuntFillGate12((int)placement.client_num, snap.dmz_gate12,
                                      &snap.dmz_gate12_mask);
              if (!snap.dmz_gate12_mask)
                CODOL_SurvivalFillGate12((int)placement.client_num, snap.dmz_gate12,
                                         &snap.dmz_gate12_mask);
            }
            {
              static const cvar_t *delta_cvar;
              int slot = (int)(cl - svs.clients);
              uint32_t seq = (uint32_t)cl->netchan.outgoingSequence;
              sv_319_delta_ring_t *ring = SV_319DeltaRing(slot);
              sv_319_delta_frame_t *dst = ring ? &ring->frames[seq & 31u] : NULL;
              int ok;
              if (!delta_cvar)
                delta_cvar = Cvar_FindVar("codol_qaDeltaEntities");
              if (dst) {
                dst->valid = 0;
                snap.cur_clients_out = dst->clients;
                snap.cur_client_mask_out = &dst->client_mask;
                snap.cur_glass_out = dst->glass;
                snap.cur_glass_count_out = &dst->nglass;
              }
              if (ring && delta_cvar && delta_cvar->integer > 0 &&
                  !(snap.snap_flags & 0x08) && have_center &&
                  snap.nactors == 0 && snap.nanims == 0 &&
                  cl->deltaMessage > 0 && seq > (uint32_t)cl->deltaMessage &&
                  (seq - (uint32_t)cl->deltaMessage) <= 28u) {
                const sv_319_delta_frame_t *old =
                    &ring->frames[(uint32_t)cl->deltaMessage & 31u];
                if (old->valid && old->seq == (uint32_t)cl->deltaMessage &&
                    old->challenge == cl->challenge &&
                    old->checksum_feed == sv.checksumFeed &&
                    old->snap_server_bit == svs.snapFlagServerBit &&
                    !(old->snap_flags & 0x08) && old->nactors == 0 &&
                    old->nanims == 0 &&
                    !SV_319DeltaHasEtypeChange(snap.entities, snap.nentities,
                                               old->ents, old->nents)) {
                  snap.delta_num = (uint8_t)(seq - (uint32_t)cl->deltaMessage);
                  snap.old = old->ents;
                  snap.old_n = old->nents;
                  snap.old_clients = old->clients;
                  snap.old_client_mask = old->client_mask;
                  snap.old_glass = old->nglass ? old->glass : NULL;
                  snap.old_glass_count = old->nglass;
                }
              }
              ok = CODOL_Write319Snapshot(msg, &snap);
              if (!ok && snap.delta_num) {
                /* Delta failed (e.g. unexpected field transition): fall back to
                 * a full snapshot cleanly rather than dropping the frame. */
                msg->cursize = 0;
                msg->bit = 0;
                msg->overflowed = qfalse;
                snap.delta_num = 0;
                snap.old = NULL;
                snap.old_n = 0;
                snap.old_clients = NULL;
                snap.old_client_mask = 0;
                snap.old_glass = NULL;
                snap.old_glass_count = 0;
                ok = CODOL_Write319Snapshot(msg, &snap);
              }
              if (ok && dst && !(snap.snap_flags & 0x08) &&
                  !CODOL_319EntitiesSkipped()) {
                int ents_ok = 1;
                if (snap.nentities > dst->ents_cap) {
                  uint16_t new_cap = snap.nentities < 128u
                                         ? 128u
                                         : (uint16_t)snap.nentities;
                  codol_319_entity_t *grown = (codol_319_entity_t *)realloc(
                      dst->ents, (size_t)new_cap * sizeof(codol_319_entity_t));
                  if (grown) {
                    dst->ents = grown;
                    dst->ents_cap = new_cap;
                  } else {
                    ents_ok = 0;
                  }
                }
                if (ents_ok) {
                  if (snap.nentities && snap.entities)
                    memcpy(dst->ents, snap.entities,
                           snap.nentities * sizeof(codol_319_entity_t));
                  dst->nents = (uint16_t)snap.nentities;
                  dst->seq = seq;
                  dst->challenge = cl->challenge;
                  dst->checksum_feed = sv.checksumFeed;
                  dst->snap_server_bit = svs.snapFlagServerBit;
                  dst->snap_flags = snap.snap_flags;
                  dst->nactors = (uint8_t)snap.nactors;
                  dst->nanims = (uint16_t)snap.nanims;
                  dst->valid = 1;
                }
              }
              if (ok && anim_prepared)
                CODOL_ActorAnimPublished(
                    (unsigned)(cl - svs.clients),
                    (uint32_t)cl->netchan.outgoingSequence);
              if (!ok) {
                static int last_report[MAX_CLIENTS];
                if (svs.time - last_report[slot] > 2000) {
                  last_report[slot] = svs.time;
                  Com_Printf(CON_CHANNEL_SERVER,
                             "3.19 snapshot for client %d not written: %s\n",
                             slot, CODOL_319SnapshotFailure());
                }
              } else if (CODOL_319EntitiesSkipped()) {
                static int last_skip;
                if (svs.time - last_skip > 5000) {
                  last_skip = svs.time;
                  Com_DPrintf(CON_CHANNEL_SERVER,
                              "3.19 snapshot: %u entities left out (%s)\n",
                              CODOL_319EntitiesSkipped(),
                              CODOL_319EntitiesFailure());
                }
              }
              return ok;
            }
          }
        }
      }
    }
    return CODOL_WriteQASnapshotMessageEx(msg, (uint32_t)cl->lastClientCommand,
                                          (uint32_t)svs.time,
                                          SV_QASnapFlags(cl), 1, cmds, n);
  }
  return CODOL_WriteQAKeepaliveMessage(msg, (uint32_t)cl->lastClientCommand);
}
#endif

/* Step 1 of the QA debugging plan: a QA snapshot that fails to write sends
 * nothing that frame, which the client shows as frozen or blinking players. Log
 * each failure (why, at most every two seconds per client), each entity left
 * out, and once a minute per client: snapshots sent and failed, entities left
 * out, the largest message and how many exceeded 1,154 bytes (the size at which
 * a QA message splits into network fragments). Returns ok unchanged. */
static int SV_QASnapshotStats(client_t *cl, int ok, const msg_t *msg) {
  /* read after the write: passed as a value, the size was taken before the call
   * ran */
  int size = msg->cursize;
  static struct {
    unsigned sent, failed, skipped, big, largest;
    int window, last_note;
  } stats[MAX_CLIENTS];
  int slot = (int)(cl - svs.clients);
  if (slot < 0 || slot >= MAX_CLIENTS || cl->state < CS_ACTIVE)
    return ok;
  if (!stats[slot].window)
    stats[slot].window = svs.time;
  if (!ok) {
    const char *why = CODOL_QASnapshotFailure();
    ++stats[slot].failed;
    if (svs.time - stats[slot].last_note >= 2000) {
      stats[slot].last_note = svs.time;
      Com_Printf(CON_CHANNEL_SERVER, "QA snapshot not sent to client %d: %s\n",
                 slot,
                 why && why[0]
                     ? why
                     : "no reason recorded (keepalive path or probe disabled)");
    }
  } else {
    ++stats[slot].sent;
    if (size > 1154)
      ++stats[slot].big;
    if ((unsigned)size > stats[slot].largest)
      stats[slot].largest = (unsigned)size;
  }
  if (svs.time - stats[slot].window >= 60000) {
    Com_Printf(CON_CHANNEL_SERVER,
               "QA snapshot stats client %d (60 s): sent %u, not sent %u, "
               "entities left out %u, "
               "largest %u bytes, over 1154 bytes %u\n",
               slot, stats[slot].sent, stats[slot].failed, stats[slot].skipped,
               stats[slot].largest, stats[slot].big);
    memset(&stats[slot], 0, sizeof(stats[slot]));
    stats[slot].window = svs.time;
  }
  return ok;
}

void SV_SendClientSnapshot(client_t *cl) {

  /* Opt-in QA gamestate probe must never transmit C1 snapshot/configstring
   * bodies. ACK+EOF maintains reliability without pretending to spawn. */
#ifdef CODOL_SERVER
  if (CODOL_QAGamestateProbeEnabled()) {
    static byte data[0x20000];
    msg_t keepalive;
    MSG_Init(&keepalive, data, sizeof(data));
    SV_SetServerStaticHeader();
    /* Player names, which SV_BeginClientSnapshot refreshes for C1 clients only:
     * with nothing but QA clients and bots the bank never held a name, so QA's
     * client info (name from configstring 1995+n) stayed empty: killfeed icons
     * without names, an empty scoreboard. */
    CODOL_RefreshServerPlayerNames();
    {
      /* temporary: where does the per-frame time go while a QA client is
       * connected */
      static unsigned slow_lines;
      unsigned t0 = Sys_Milliseconds();
      int ok = SV_WriteQAProbeMessage(&keepalive, cl);
      unsigned dt = Sys_Milliseconds() - t0;
      if (dt > 50 && slow_lines < 20) {
        ++slow_lines;
        Com_Printf(CON_CHANNEL_SERVER,
                   "QA snapshot build took %u ms (client %d state %d)\n", dt,
                   (int)(cl - svs.clients), cl->state);
      }
      if (!ok) {
        static unsigned fail_lines;
        if (fail_lines < 5) {
          ++fail_lines;
          Com_Printf(CON_CHANNEL_SERVER,
                     "QA snapshot write FAILED (client %d state %d)\n",
                     (int)(cl - svs.clients), cl->state);
        }
        goto qa_sent;
      }
    }
    {
      /* codol_qaDumpSnapshots <file>: the first messages as hex lines
       * (reliableAck + svc stream, before netchan/DTLS), for the research
       * decoder. */
      static int dumped;
      const cvar_t *dump = Cvar_FindVar("codol_qaDumpSnapshots");
      /* codol_qaDumpMore N (rcon): dump the next N messages too, e.g. once bots
       * are in */
      const cvar_t *more = Cvar_FindVar("codol_qaDumpMore");
      static int more_seen, more_left;
      int extra;
      if (more && Cvar_VariableIntegerValue("codol_qaDumpMore") != more_seen) {
        more_seen = Cvar_VariableIntegerValue("codol_qaDumpMore");
        more_left = more_seen > 0 ? more_seen : 0;
      }
      extra = more_left > 0 && cl->state >= CS_ACTIVE;
      if (extra)
        --more_left;
      if (dump && dump->string[0] && (dumped < 6 || extra) &&
          cl->state >= CS_PRIMED) {
        FILE *f = fopen(dump->string, "ab");
        if (f) {
          int k;
          for (k = 0; k < keepalive.cursize; ++k)
            fprintf(f, "%02x", keepalive.data[k]);
          fputc(10, f);
          fclose(f);
          ++dumped;
        }
      }
      SV_SendMessageToClient(&keepalive, cl);
    }
  qa_sent:
    SV_GetServerStaticHeader();
    return;
  }
#endif
  msg_t msg;

  SV_SetServerStaticHeader();

  SV_BeginClientSnapshot(cl, &msg);

  SV_WriteSnapshotToClient(cl, &msg);

  SV_EndClientSnapshot(cl, &msg);

  SV_GetServerStaticHeader();
}

void SV_BeginClientSnapshot(client_t *client, msg_t *msg) {
  static byte tempSnapshotMsgBuf[NETCHAN_UNSENTBUFFER_SIZE];

  MSG_Init(msg, tempSnapshotMsgBuf, sizeof(tempSnapshotMsgBuf));
#ifdef CODOL_SERVER
  CODOL_DiscardClientSnapshot((unsigned)(client - svsHeader.clients));
  if (!CODOL_RefreshServerAssetNames() || !CODOL_RefreshServerPlayerNames() ||
      !CODOL_RefreshServerWeaponMappings()) {
    msg->overflowed = qtrue;
    return;
  }
  {
    unsigned slot = (unsigned)(client - svsHeader.clients);
    uint32_t sequence = (uint32_t)client->netchan.outgoingSequence;
    if (slot < MAX_CLIENTS && client->state == CS_ACTIVE &&
        codol_snapshot_ready[slot] &&
        codol_snapshot_sequence[slot] == sequence) {
      static const char *reported_failure[MAX_CLIENTS];
      static int reported_time[MAX_CLIENTS];
      int built = CODOL_BuildGameplayFrame(
          slot, sequence, &client->frames[sequence & PACKET_MASK]);
      /* Printed for real (was developer-only), once per failure kind and
       * again every 10 s while it persists: a silent rejection hid a
       * 14 s snapshot blackout on the VPS. */
      if (!built && codol_frame_failure &&
          (reported_failure[slot] != codol_frame_failure ||
           svsHeader.time - reported_time[slot] >= 10000 ||
           svsHeader.time < reported_time[slot])) {
        reported_time[slot] = svsHeader.time;
        if (!strcmp(codol_frame_failure, "entity conversion"))
          Com_Printf(CON_CHANNEL_SERVER,
                     "CoDOL frame rejected for client %u: %s (entity %d type "
                     "%d, %s: %s)\n",
                     slot, codol_frame_failure, codol_entity_failure_number,
                     codol_entity_failure_type,
                     codol_entity_failure_stage ? codol_entity_failure_stage
                                                : "none",
                     codol_entity_seed_failure);
        else if (!strcmp(codol_frame_failure, "player or HUD conversion"))
          Com_Printf(CON_CHANNEL_SERVER,
                     "CoDOL frame rejected for client %u: %s (%s)\n", slot,
                     codol_frame_failure,
                     codol_player_failure ? codol_player_failure
                                          : "unknown step");
        else
          Com_Printf(CON_CHANNEL_SERVER,
                     "CoDOL frame rejected for client %u: %s\n", slot,
                     codol_frame_failure);
      }
      reported_failure[slot] = built ? NULL : codol_frame_failure;
    }
  }
#endif
  MSG_ClearLastReferencedEntity(msg);

  MSG_WriteLong(msg, client->lastClientCommand);

  if (client->state >= CS_CONNECTED || client->state == CS_ZOMBIE) {
    SV_UpdateServerCommandsToClient(client, msg);
  }
  if (client->state >= CS_CONNECTED && client->gamestateSent) {
    SV_UpdateConfigData(client, msg);
  }
}

void SV_EndClientSnapshot(client_t *client, msg_t *msg) {
#ifdef CODOL_SERVER
  unsigned slot = (unsigned)(client - svsHeader.clients);
  uint32_t sequence = client->netchan.outgoingSequence;
  qboolean recovered = qfalse;
#endif

  if (client->state != CS_ZOMBIE)
    SV_WriteDownloadToClient(client);

#ifdef CODOL_SERVER
  /* A delta's relative base was encoded for sequence. If another message
   * consumed it, recover reliable commands rather than send that delta under
   * a different packet number or commit it to the wrong history slot. */
  if (CODOL_ClientSnapshotPending(slot) &&
      (sequence != (uint32_t)client->netchan.outgoingSequence ||
       !CODOL_ClientSnapshotPrepared(slot, msg, sequence))) {
    codol_snapshot_failure =
        "pending snapshot sequence/preparation mismatch at end";
    msg->overflowed = qtrue;
  }
  if (!CODOL_ClientSnapshotPrepared(slot, msg, sequence))
#endif
    MSG_WriteByte(msg, SV_WIRE_EOF);

  if (msg->overflowed == qtrue) {
#ifdef CODOL_SERVER
    CODOL_DiscardClientSnapshot(slot);
    recovered = qtrue;
#endif
    int codolReport = 1;
#ifdef CODOL_SERVER
    /* Report once per distinct FAILURE SHAPE per client, digits masked
     * out of the comparison. MEASURED 2026-09-20: a zm match logged
     * 1,274 copies of one fault -- each differing only in an element
     * index and a sequence number -- plus 1,274 unacknowledged-command
     * dumps behind them, together burying every other line in the log.
     * The recovery below is unchanged and still runs every frame; only
     * the diagnostics are deduplicated.
     *
     * "overflowed" is also a misnomer on the CoDOL path: the flag is set
     * when snapshot PREPARATION refuses, so it can fire with cursize far
     * below maxsize (420 of 131072 in that match). Say which case it is
     * instead of implying a size problem. */
    {
      static char codolReportedShape[MAX_CLIENTS][256];
      static int codolReportedTime[MAX_CLIENTS], codolSilenced[MAX_CLIENTS];
      const char *codolWhy =
          codol_snapshot_failure ? codol_snapshot_failure : "engine writer";
      unsigned codolSlot = slot;
      char codolShape[256];
      unsigned csi = 0, cwi = 0;
      while (codolWhy[cwi] && csi + 1 < sizeof(codolShape)) {
        if (codolWhy[cwi] >= '0' && codolWhy[cwi] <= '9') {
          codolShape[csi++] = '#';
          while (codolWhy[cwi] >= '0' && codolWhy[cwi] <= '9')
            ++cwi;
        } else
          codolShape[csi++] = codolWhy[cwi++];
      }
      codolShape[csi] = 0;
      if (codolSlot < MAX_CLIENTS) {
        /* A new shape reports at once; a repeating one again every
         * 10 s with how many frames it cost meanwhile. Silencing it
         * for the life of the process hid a 14 s blackout. */
        codolReport = strncmp(codolReportedShape[codolSlot], codolShape,
                              sizeof(codolShape) - 1) != 0 ||
                      svsHeader.time - codolReportedTime[codolSlot] >= 10000 ||
                      svsHeader.time < codolReportedTime[codolSlot];
        if (codolReport) {
          if (codolSilenced[codolSlot])
            Com_PrintWarning(CON_CHANNEL_SERVER,
                             "CoDOL: %d more unprepared snapshot(s) for %s "
                             "since the last report\n",
                             codolSilenced[codolSlot], client->name);
          codolSilenced[codolSlot] = 0;
          codolReportedTime[codolSlot] = svsHeader.time;
          Q_strncpyz(codolReportedShape[codolSlot], codolShape,
                     sizeof(codolReportedShape[codolSlot]));
        } else
          ++codolSilenced[codolSlot];
      }
    }
#endif
    if (codolReport)
      Com_PrintWarning(
          CON_CHANNEL_SERVER,
          "WARNING: snapshot %s for %s, trying to recover (%s; cursize %d of "
          "%d) (repeats are counted and reported every 10 s)\n",
          msg->cursize >= msg->maxsize ? "overflowed" : "could not be prepared",
          client->name,
          codol_snapshot_failure ? codol_snapshot_failure : "engine writer",
          msg->cursize, msg->maxsize);

    if (client->state == CS_ACTIVE || client->state == CS_ZOMBIE) {
      if (codolReport)
        SV_ShowClientUnAckCommands(client);

      MSG_Clear(msg);
      MSG_WriteLong(msg, client->lastClientCommand);

      SV_UpdateServerCommandsToClientRecover(client, msg);

      MSG_WriteByte(msg, SV_WIRE_EOF);
    }
    if (msg->overflowed == qtrue) {
      Com_PrintWarning(CON_CHANNEL_SERVER,
                       "WARNING: client disconnected for msg overflow: %s\n",
                       client->name);
      NET_OutOfBandPrint(NS_SERVER, &client->netchan.remoteAddress,
                         "disconnect");
      SV_DropClient(client, "EXE_SERVERMESSAGEOVERFLOW");
    }
  }

#ifdef CODOL_SERVER
  {
    int packet = client->netchan.outgoingSequence;
    int wireAck = msg->cursize >= 4 ? (int)((uint32_t)msg->data[0] |
                                            ((uint32_t)msg->data[1] << 8) |
                                            ((uint32_t)msg->data[2] << 16) |
                                            ((uint32_t)msg->data[3] << 24))
                                    : -1;
    qboolean accepted = SV_SendMessageToClient(msg, client);
    SV_CodolTraceAckPublication(client, "snapshot", packet, wireAck, accepted,
                                recovered);
    CODOL_FinishClientSnapshot(slot, msg, sequence, accepted);
  }
#else
  SV_SendMessageToClient(msg, client);
#endif
}

// #if 0

/*
===============
SV_AddEntToSnapshot
===============
*/
static void SV_AddEntToSnapshot(int number, snapshotEntityNumbers_t *eNums) {

  // if we are full, silently discard entities
  if (eNums->numSnapshotEntities == MAX_SNAPSHOT_ENTITIES) {
    return;
  }

  eNums->snapshotEntities[eNums->numSnapshotEntities] = number;
  eNums->numSnapshotEntities++;
}

/*
===============
SV_AddEntitiesVisibleFromPoint
===============
*/
static void SV_AddCachedEntitiesVisibleFromPoint(
    int from_num_entities, int from_first_entity, float *origin,
    signed int clientNum, snapshotEntityNumbers_t *eNums) {
  int e, i, l;
  int clientcluster;
  int leafnum, boxleafnums;
  byte *clientpvs;
  byte *bitvector;
  float fogOpaqueDistSqrd;
  uint16_t clusternums[128];
  int lastLeaf;
  archivedEntity_t *aent;

  if (!CM_HasMap()) {
    return;
  }

  leafnum = CM_PointLeafnum(origin);
  clientcluster = CM_LeafCluster(leafnum);

  if (clientcluster < 0) {
    return;
  }

  clientpvs = CM_ClusterPVS(clientcluster);
  if (!clientpvs) {
    return;
  }

  fogOpaqueDistSqrd = G_GetFogOpaqueDistSqrd();

  if (fogOpaqueDistSqrd == 3.4028235e38) {
    fogOpaqueDistSqrd = 0.0;
  }

  int maxCachedSnapshotEntities = sizeof(svs.cachedSnapshotEntities) /
                                  sizeof(svs.cachedSnapshotEntities[0]);

#ifdef CODOL_SERVER
  /* QA plays the followed player's shots from its entity events, never from
   * playerState events, so a QA killcam needs the killer's own entity (QA hides
   * its model itself). */
  int keep_followed = CODOL_QAGamestateProbeEnabled();
#else
  int keep_followed = 0;
#endif

  for (e = 0; e < from_num_entities; e++) {

    aent = &svs.cachedSnapshotEntities[(e + from_first_entity) %
                                       maxCachedSnapshotEntities];
    if ((1 << (clientNum & 31)) & aent->r.clientMask[clientNum >> 5] ||
        (aent->s.number == clientNum && !keep_followed)) {
      continue;
    }

    if (aent->r.svFlags & 0x18) {
      SV_AddEntToSnapshot(e, eNums);
      continue;
    }

    boxleafnums =
        CM_BoxLeafnums(aent->r.absmin, aent->r.absmax, clusternums,
                       sizeof(clusternums) / sizeof(clusternums[0]), &lastLeaf);
    if (!boxleafnums) {
      /* Match SV_AddEntitiesVisibleFromPoint ("Different in CoD"): sky /
       * out-of-BSP entities (airstrike planes, killCamEnt, mid-air playfx)
       * have no BSP leaves and must stay visible in archived killcams too. */
      SV_AddEntToSnapshot(e, eNums);
      continue;
    }

    bitvector = clientpvs;

    for (i = 0; i < boxleafnums; i++) {
      l = CM_LeafCluster(clusternums[i]);
      if (bitvector[l >> 3] & (1 << (l & 7)) && l != -1) {
        break;
      }
    }

    if (i == boxleafnums) {
      continue;
    }

    if (!(fogOpaqueDistSqrd == 0.0 ||
          BoxDistSqrdExceeds(aent->r.absmin, aent->r.absmax, origin,
                             fogOpaqueDistSqrd) == qfalse)) {
      continue;
    }
    // add it
    SV_AddEntToSnapshot(e, eNums);
  }
}

/*
===============
SV_AddEntitiesVisibleFromPoint
===============
*/
static void SV_AddEntitiesVisibleFromPoint(float *origin, int clientNum,
                                           snapshotEntityNumbers_t *eNums) {
  int e, i;
  gentity_t *ent;
  svEntity_t *svEnt;
  int l;
  int clientcluster;
  int leafnum;
  byte *clientpvs;
  byte *bitvector;
  float fogOpaqueDistSqrd;

#ifdef CODOL_SERVER
  const cvar_t *noEntityCull = Cvar_FindVar("codol_noEntityCull");
#endif

  if (!CM_HasMap()) {
    return;
  }

  leafnum = CM_PointLeafnum(origin);
  clientcluster = CM_LeafCluster(leafnum);

  if (clientcluster < 0) {
    return;
  }

  clientpvs = CM_ClusterPVS(clientcluster);
  if (!clientpvs) {
    return;
  }

  fogOpaqueDistSqrd = G_GetFogOpaqueDistSqrd();

  if (fogOpaqueDistSqrd == 3.4028235e38) {
    fogOpaqueDistSqrd = 0.0;
  }

  for (e = 0; e < sv.num_entities; e++) {
    ent = SV_GentityNum(e);

    // never send entities that aren't linked in.
    // never send client's own entity, because it can
    // be regenerated from the playerstate
    if (!ent->r.linked || e == clientNum) {
      continue;
    }

    if (!ent->r.broadcastTime) {
      if (ent->r.svFlags & 1 ||
          (1 << (clientNum & 31)) & ent->r.clientMask[clientNum >> 5]) {
        continue;
      }

    } else {
      if (ent->r.broadcastTime < 0 || ent->r.broadcastTime >= svs.time) {
        SV_AddEntToSnapshot(e, eNums);
        continue;
      }
      ent->r.broadcastTime = 0;
    }

    if (ent->r.svFlags & 0x18) {
      SV_AddEntToSnapshot(e, eNums);
      continue;
    }
#ifdef CODOL_SERVER
    /* UAV / radar on a 3.19 client. The client's radar only draws an enemy
     * whose entity arrived in a snapshot in the last 500 ms (cgame sub_51A640
     * skips entries older than serverTime - 500), and the spyplane sweep reads
     * the same entity positions. The entity is otherwise only sent when it is
     * in the viewer's PVS, so a UAV changed nothing on screen. Send every live
     * enemy player to a viewer whose playerState has radarEnabled (the engine's
     * team radar || hasRadar); the renderer still culls what it cannot see.
     * Free-for-all: every other live player. */
    if (ent->s.eType == ET_PLAYER && e < MAX_CLIENTS && clientNum >= 0 &&
        clientNum < MAX_CLIENTS) {
      const playerState_t *vps = SV_GameClientNum(clientNum);
      if (vps && vps->radarEnabled) {
        const clientState_t *vcs = G_GetClientState(clientNum);
        const clientState_t *ecs = G_GetClientState(e);
        if (vcs && ecs && ecs->team != TEAM_SPECTATOR &&
            (ecs->team == TEAM_FREE || ecs->team != vcs->team)) {
          SV_AddEntToSnapshot(e, eNums);
          continue;
        }
      }
    }
    /* codol_noEntityCull 1: no PVS or fog cull, for checking whether entities
     * that blink in and out (Estate's foliage) are culled by the map's
     * visibility data rather than drawn wrongly */
    if (noEntityCull && noEntityCull->integer) {
      SV_AddEntToSnapshot(e, eNums);
      continue;
    }
#endif

    svEnt = SV_SvEntityForGentity(ent);

    bitvector = clientpvs;

    // check individual leafs
    if (!svEnt->numClusters) {
      // goto notVisible; Different in CoD
      SV_AddEntToSnapshot(e, eNums);
      continue;
    }

    l = 0;
    for (i = 0; i < svEnt->numClusters; i++) {
      l = svEnt->clusternums[i];
      if (bitvector[l >> 3] & (1 << (l & 7))) {
        break;
      }
    }

    // if we haven't found it to be visible,
    // check overflow clusters that coudln't be stored
    if (i == svEnt->numClusters) {
      if (svEnt->lastCluster) {
        for (; l <= svEnt->lastCluster; l++) {
          if (bitvector[l >> 3] & (1 << (l & 7))) {
            break;
          }
        }
        if (l == svEnt->lastCluster) {
          continue; // not visible
        }
      } else {
        continue;
      }
    }

    if (fogOpaqueDistSqrd != 0.0) {
      if (BoxDistSqrdExceeds(ent->r.absmin, ent->r.absmax, origin,
                             fogOpaqueDistSqrd)) {
        continue;
      }
    }
    // add it
    SV_AddEntToSnapshot(e, eNums);
  }
}

#ifdef CODOL_SERVER
/*
===============
CoDOL link parents

The visibility passes above cull every entity on its own, so a linked child
(a script model on linkTo; the published link lives in the entity-state
extension, wire +0xe8, low word = parent number + 1) could be sent while its
parent was culled by PVS or fog. C1 then prints "Entity #%i of type %i: parent
ent #%i not in snapshot." (0x4419a0) every frame and cannot place the child.
After the pass, every included child's parent is added too - regardless of
PVS, but only if it passes the filters that hide an entity from this client
outright (unlinked, SVF_NOCLIENT, clientMask/hide(), the client's own entity,
which C1 resolves from the predicted player). Parents of added parents follow.
The list is rebuilt in ascending entity order, without duplicates, as the
writer requires. A parent that still cannot be sent is handled per recipient
in the collector (CODOL_CollectServerEntitiesForClient), which publishes the
child unlinked for that frame.
===============
*/
static int SV_CodolLinkParent(const entityState_t *es) {
  unsigned info;
  float origin[3], angles[3];

  if (!CODOL_EntityStateLink(es, &info, origin, angles) || !(info & 65535u)) {
    return -1;
  }
  return (int)(info & 65535u) - 1;
}

static qboolean SV_CodolParentSendable(gentity_t *parent, int clientNum) {
  if (!parent->r.inuse || !parent->r.linked) {
    return qfalse;
  }
  if (parent->r.broadcastTime &&
      (parent->r.broadcastTime < 0 || parent->r.broadcastTime >= svs.time)) {
    return qtrue;
  }
  if (parent->r.svFlags & SVF_NOCLIENT ||
      (1 << (clientNum & 31)) & parent->r.clientMask[clientNum >> 5]) {
    return qfalse;
  }
  return qtrue;
}

static void SV_CodolAddLinkParents(int clientNum,
                                   snapshotEntityNumbers_t *eNums) {
  static byte present[MAX_GENTITIES];
  int i, e, parent, added = 0;

  Com_Memset(present, 0, sizeof(present));
  for (i = 0; i < eNums->numSnapshotEntities; i++) {
    present[eNums->snapshotEntities[i]] = 1;
  }
  // the list grows while it is walked, so an added parent's own parent is
  // visited too
  for (i = 0; i < eNums->numSnapshotEntities; i++) {
    parent = SV_CodolLinkParent(&SV_GentityNum(eNums->snapshotEntities[i])->s);
    if (parent < 0 || parent >= sv.num_entities || parent == clientNum ||
        present[parent]) {
      continue;
    }
    if (!SV_CodolParentSendable(SV_GentityNum(parent), clientNum)) {
      continue;
    }
    if (eNums->numSnapshotEntities == MAX_SNAPSHOT_ENTITIES) {
      break;
    }
    present[parent] = 1;
    eNums->snapshotEntities[eNums->numSnapshotEntities++] = parent;
    added = 1;
  }
  if (!added) {
    return;
  }
  eNums->numSnapshotEntities = 0;
  for (e = 0; e < MAX_GENTITIES; e++) {
    if (present[e]) {
      eNums->snapshotEntities[eNums->numSnapshotEntities++] = e;
    }
  }
}

/* Killcam projectile / look-at visibility (3.19 sub_540F20 / sub_548690):
 *   1. If killCamEntity disappears from even one archived snapshot while
 * tracked, 3.19 sets cg->killCamStoppedEntity (0x541448) and never tracks it
 * again. Force-include both killCamEntity and killCamLookAtEntity from
 * cachedSnap.
 *   2. Add cached entities visible from killCamEntity's archived origin so the
 *      impact area and nearby players stay visible after the projectile leaves
 *      the killer's PVS.
 * Preserves ascending cache-index order in eNums, deduplicated. */
static void SV_CodolAddKillcamCachedEntities(int from_num_entities,
                                             int from_first_entity,
                                             int followedClientNum,
                                             int killCamEntity,
                                             int killCamLookAtEntity,
                                             snapshotEntityNumbers_t *eNums) {
  static byte present[MAX_GENTITIES];
  int maxCachedSnapshotEntities = sizeof(svs.cachedSnapshotEntities) /
                                  sizeof(svs.cachedSnapshotEntities[0]);
  int kceSlot = -1, lookAtSlot = -1;
  int e, i, l, added = 0;

  if ((killCamEntity < 0 || killCamEntity >= ENTITYNUM_WORLD) &&
      (killCamLookAtEntity < 0 || killCamLookAtEntity >= ENTITYNUM_WORLD)) {
    return;
  }
  if (from_num_entities <= 0 || !eNums) {
    return;
  }

  Com_Memset(present, 0, sizeof(present));
  for (i = 0; i < eNums->numSnapshotEntities; i++) {
    int slot = eNums->snapshotEntities[i];
    if (slot >= 0 && slot < MAX_GENTITIES) {
      present[slot] = 1;
    }
  }

  for (e = 0; e < from_num_entities && e < MAX_GENTITIES; e++) {
    int num = svs.cachedSnapshotEntities[(e + from_first_entity) %
                                         maxCachedSnapshotEntities]
                  .s.number;
    if (num == killCamEntity && kceSlot < 0) {
      kceSlot = e;
    }
    if (num == killCamLookAtEntity && lookAtSlot < 0) {
      lookAtSlot = e;
    }
  }

  /* Force-include killCamEntity and killCamLookAtEntity first so they never
   * lose a slot to MAX_SNAPSHOT_ENTITIES pressure or PVS/fog culling. */
  if (kceSlot >= 0 && !present[kceSlot] &&
      eNums->numSnapshotEntities < MAX_SNAPSHOT_ENTITIES) {
    present[kceSlot] = 1;
    eNums->snapshotEntities[eNums->numSnapshotEntities++] = kceSlot;
    added = 1;
  }
  if (lookAtSlot >= 0 && !present[lookAtSlot] &&
      eNums->numSnapshotEntities < MAX_SNAPSHOT_ENTITIES) {
    present[lookAtSlot] = 1;
    eNums->snapshotEntities[eNums->numSnapshotEntities++] = lookAtSlot;
    added = 1;
  }

  if (kceSlot >= 0 && CM_HasMap() &&
      eNums->numSnapshotEntities < MAX_SNAPSHOT_ENTITIES) {
    archivedEntity_t *kceEnt =
        &svs.cachedSnapshotEntities[(kceSlot + from_first_entity) %
                                    maxCachedSnapshotEntities];
    vec3_t kceOrg;
    int leafnum, cluster;
    byte *pvs;

    kceOrg[0] = 0.5f * (kceEnt->r.absmin[0] + kceEnt->r.absmax[0]);
    kceOrg[1] = 0.5f * (kceEnt->r.absmin[1] + kceEnt->r.absmax[1]);
    kceOrg[2] = 0.5f * (kceEnt->r.absmin[2] + kceEnt->r.absmax[2]);
    if (kceOrg[0] == 0.0f && kceOrg[1] == 0.0f && kceOrg[2] == 0.0f) {
      VectorCopy(kceEnt->s.lerp.pos.trBase, kceOrg);
    }

    leafnum = CM_PointLeafnum(kceOrg);
    cluster = CM_LeafCluster(leafnum);
    pvs = (cluster >= 0) ? CM_ClusterPVS(cluster) : NULL;
    if (pvs) {
      int keep_followed = CODOL_QAGamestateProbeEnabled();
      uint16_t clusternums[128];
      int lastLeaf, boxleafnums;

      for (e = 0; e < from_num_entities && e < MAX_GENTITIES; e++) {
        archivedEntity_t *aent;
        if (present[e]) {
          continue;
        }
        if (eNums->numSnapshotEntities >= MAX_SNAPSHOT_ENTITIES) {
          break;
        }
        aent = &svs.cachedSnapshotEntities[(e + from_first_entity) %
                                           maxCachedSnapshotEntities];
        if ((1 << (followedClientNum & 31)) &
                aent->r.clientMask[followedClientNum >> 5] ||
            (aent->s.number == followedClientNum && !keep_followed)) {
          continue;
        }
        if (aent->r.svFlags & 0x18) {
          present[e] = 1;
          eNums->snapshotEntities[eNums->numSnapshotEntities++] = e;
          added = 1;
          continue;
        }
        boxleafnums = CM_BoxLeafnums(
            aent->r.absmin, aent->r.absmax, clusternums,
            sizeof(clusternums) / sizeof(clusternums[0]), &lastLeaf);
        if (!boxleafnums) {
          present[e] = 1;
          eNums->snapshotEntities[eNums->numSnapshotEntities++] = e;
          added = 1;
          continue;
        }
        for (i = 0; i < boxleafnums; i++) {
          l = CM_LeafCluster(clusternums[i]);
          if (l != -1 && (pvs[l >> 3] & (1 << (l & 7)))) {
            break;
          }
        }
        if (i == boxleafnums) {
          continue;
        }
        present[e] = 1;
        eNums->snapshotEntities[eNums->numSnapshotEntities++] = e;
        added = 1;
      }
    }
  }

  if (!added) {
    return;
  }

  eNums->numSnapshotEntities = 0;
  for (e = 0; e < from_num_entities && e < MAX_GENTITIES; e++) {
    if (present[e]) {
      eNums->snapshotEntities[eNums->numSnapshotEntities++] = e;
    }
  }
}

/* The archived (killcam / delayed) world: eNums holds indices into the cached
 * snapshot, whose entities are stored in ascending entity order. */
static void SV_CodolAddCachedLinkParents(int from_num_entities,
                                         int from_first_entity, int clientNum,
                                         snapshotEntityNumbers_t *eNums) {
  static short cacheIndex[MAX_GENTITIES];
  static byte present[MAX_GENTITIES];
  int maxCachedSnapshotEntities = sizeof(svs.cachedSnapshotEntities) /
                                  sizeof(svs.cachedSnapshotEntities[0]);
  archivedEntity_t *aent;
  int i, e, number, parent, added = 0;

  for (e = 0; e < MAX_GENTITIES; e++) {
    cacheIndex[e] = -1;
  }
  Com_Memset(present, 0, sizeof(present));
  for (e = 0; e < from_num_entities; e++) {
    number = svs.cachedSnapshotEntities[(e + from_first_entity) %
                                        maxCachedSnapshotEntities]
                 .s.number;
    if (number >= 0 && number < MAX_GENTITIES && cacheIndex[number] < 0) {
      cacheIndex[number] = (short)e;
    }
  }
  for (i = 0; i < eNums->numSnapshotEntities; i++) {
    present[eNums->snapshotEntities[i]] = 1;
  }
  for (i = 0; i < eNums->numSnapshotEntities; i++) {
    aent = &svs.cachedSnapshotEntities[(eNums->snapshotEntities[i] +
                                        from_first_entity) %
                                       maxCachedSnapshotEntities];
    parent = SV_CodolLinkParent(&aent->s);
    if (parent < 0 || parent >= MAX_GENTITIES || parent == clientNum ||
        cacheIndex[parent] < 0) {
      continue;
    }
    e = cacheIndex[parent];
    if (present[e]) {
      continue;
    }
    aent = &svs.cachedSnapshotEntities[(e + from_first_entity) %
                                       maxCachedSnapshotEntities];
    if (aent->r.svFlags & SVF_NOCLIENT ||
        (1 << (clientNum & 31)) & aent->r.clientMask[clientNum >> 5]) {
      continue;
    }
    if (eNums->numSnapshotEntities == MAX_SNAPSHOT_ENTITIES) {
      break;
    }
    present[e] = 1;
    eNums->snapshotEntities[eNums->numSnapshotEntities++] = e;
    added = 1;
  }
  if (!added) {
    return;
  }
  eNums->numSnapshotEntities = 0;
  for (e = 0; e < from_num_entities && e < MAX_GENTITIES; e++) {
    if (present[e]) {
      eNums->snapshotEntities[eNums->numSnapshotEntities++] = e;
    }
  }
}

/* Any archived player visible in the killcam keeps its linked world-weapon
 * mover(s) even if the hand box clipped a wall or PVS boundary. */
static void SV_CodolAddCachedWorldWeapons(int from_num_entities,
                                          int from_first_entity, int clientNum,
                                          snapshotEntityNumbers_t *eNums) {
  static byte present[MAX_GENTITIES];
  static byte parent_present[MAX_GENTITIES];
  int maxCachedSnapshotEntities = sizeof(svs.cachedSnapshotEntities) /
                                  sizeof(svs.cachedSnapshotEntities[0]);
  int i, e, added = 0;

  Com_Memset(present, 0, sizeof(present));
  Com_Memset(parent_present, 0, sizeof(parent_present));
  for (i = 0; i < eNums->numSnapshotEntities; i++) {
    int slot = eNums->snapshotEntities[i];
    if (slot >= 0 && slot < MAX_GENTITIES) {
      const archivedEntity_t *aent =
          &svs.cachedSnapshotEntities[(slot + from_first_entity) %
                                      maxCachedSnapshotEntities];
      present[slot] = 1;
      if (aent->s.number >= 0 && aent->s.number < MAX_GENTITIES) {
        parent_present[aent->s.number] = 1;
      }
    }
  }
  for (e = 0; e < from_num_entities && e < MAX_GENTITIES; e++) {
    const archivedEntity_t *aent;
    int parent;
    if (present[e]) {
      continue;
    }
    if (eNums->numSnapshotEntities >= MAX_SNAPSHOT_ENTITIES) {
      break;
    }
    aent = &svs.cachedSnapshotEntities[(e + from_first_entity) %
                                       maxCachedSnapshotEntities];
    if (aent->s.eType != ET_SCRIPTMOVER ||
        !aent->s.lerp.u.scriptMover.weaponIndex) {
      continue;
    }
    if (aent->r.svFlags & SVF_NOCLIENT ||
        (1 << (clientNum & 31)) & aent->r.clientMask[clientNum >> 5]) {
      continue;
    }
    parent = SV_CodolLinkParent(&aent->s);
    if (parent < 0 || parent >= MAX_GENTITIES || !parent_present[parent]) {
      continue;
    }
    present[e] = 1;
    eNums->snapshotEntities[eNums->numSnapshotEntities++] = e;
    added = 1;
  }
  if (!added) {
    return;
  }
  eNums->numSnapshotEntities = 0;
  for (e = 0; e < from_num_entities && e < MAX_GENTITIES; e++) {
    if (present[e]) {
      eNums->snapshotEntities[eNums->numSnapshotEntities++] = e;
    }
  }
}
#endif

static cachedSnapshot_t *SV_GetCachedSnapshot(int *pArchiveTime) {
  int frame;
  int archivedFrame;
  cachedSnapshot_t *cachedSnap;

  if (*pArchiveTime <= 0) {
    return 0;
  }

  frame =
      ((uint64_t)*pArchiveTime * (uint64_t)sv_fps->integer) / (uint64_t)1000;
  archivedFrame = svs.nextArchivedSnapshotFrames - frame;

  if (archivedFrame < svs.nextArchivedSnapshotFrames - NUM_ARCHIVED_FRAMES) {
    archivedFrame = svs.nextArchivedSnapshotFrames - NUM_ARCHIVED_FRAMES;
    *pArchiveTime =
        ((uint64_t)1000 *
         (uint64_t)(svs.nextArchivedSnapshotFrames -
                    (svs.nextArchivedSnapshotFrames - NUM_ARCHIVED_FRAMES))) /
        (uint64_t)sv_fps->integer;
  }

  if (archivedFrame < 0) {
    archivedFrame = 0;
    *pArchiveTime =
        ((uint64_t)1000 * (uint64_t)svs.nextArchivedSnapshotFrames) /
        (uint64_t)sv_fps->integer;
  }

  for (; archivedFrame < svs.nextArchivedSnapshotFrames; ++archivedFrame) {
    cachedSnap = SV_GetCachedSnapshotInternal(archivedFrame, 0, 1);

    if (cachedSnap) {
      return cachedSnap;
    }
  }
  *pArchiveTime = 0;
  return NULL;
}

/*
=============
SV_BuildClientSnapshot

Decides which entities are going to be visible to the client, and
copies off the playerstate and areabits.

This properly handles multiple recursive portals, but the render
currently doesn't.

For viewing through other player's eyes, clent can be something other than
client->gentity
=============
*/
static void SV_BuildClientSnapshot(client_t *client) {

  vec3_t org;
  clientSnapshot_t *frame;
  snapshotEntityNumbers_t entityNumbers;
  int i;
  archivedEntity_t *aent;
  gentity_t *ent;
  entityState_t *entState;
  cachedClient_t *cachedClient;
  clientState_t *clientStateSource;
  clientState_t *clientState;
  gentity_t *clent;
  int clientNum;
  playerState_t *ps;
  int archiveTime;
  cachedSnapshot_t *cachedSnap;
  client_t *snapClient;

  // this is the frame we are creating
  frame = &client->frames[client->netchan.outgoingSequence & PACKET_MASK];
#ifdef CODOL_SERVER
  CODOL_InvalidateClientSnapshotHud((unsigned)(client - svs.clients));
  CODOL_ClearClientNativeFrame((unsigned)(client - svs.clients));
  /* The actor capture belongs to the snapshot being built, so it is dropped
   * with the frame it would have described. */
  CODOL_InvalidateClientSnapshotActors((unsigned)(client - svs.clients));
  codol_snapshot_ready[client - svs.clients] = 0;
#endif

  // clear everything in this snapshot
  entityNumbers.numSnapshotEntities = 0;

  // show_bug.cgi?id=62
  frame->num_entities = 0;
  frame->num_clients = 0;

  clent = client->gentity;
  if (!clent || client->state == CS_ZOMBIE || sv.state < SS_GAME) {
    return;
  }

  frame->first_entity = svs.nextSnapshotEntities;
  frame->first_client = svs.nextSnapshotClients;

  clientNum = client - svs.clients;

  archiveTime = G_GetClientArchiveTime(clientNum);

  cachedSnap = SV_GetCachedSnapshot(&archiveTime);

  G_SetClientArchiveTime(clientNum, archiveTime);

  // grab the current playerState_t
  ps = SV_GameClientNum(clientNum);

  frame->ps = *ps;
#ifdef CODOL_SERVER
  /* The serialized copy carries the extension of the state it was copied
   * from, which for a following spectator is the archived state the
   * retained spectator path already applied to this client. */
  CODOL_PlayerStateExtCopy(&frame->ps, ps);
  /* Character viewmodels belong to the captured snapshot. Applying them to
   * the live state first made this path depend on pointer identity and let a
   * later live-state writer replace the pair before capture. The frame slot
   * and its extension are tracked storage, so apply the stored native arm /
   * hand pair after copying both halves. A spectator following another
   * player keeps the followed state exactly as the retained path supplied it.
   */
  CODOL_ApplyStoredClientViewmodels((unsigned)clientNum, &frame->ps);
  /* Resolve HUD while ps still identifies the live captured client copy.
   * The CoDOL writer must require the sequence-matched capture; failure
   * leaves it invalid instead of reusing another frame's HUD. */
  CODOL_CaptureClientSnapshotHud((unsigned)(client - svs.clients),
                                 (uint32_t)client->netchan.outgoingSequence,
                                 &ps->hud);
#endif

  // Update client num from other source here
  clientNum = frame->ps.clientNum;

  if (clientNum < 0 || clientNum >= MAX_GENTITIES) {
    Com_Error(ERR_DROP, "SV_BuildClientSnapshot(): bad gEnt");
  }

  // find the client's viewpoint
  VectorCopy(ps->origin, org);
  org[2] += ps->viewHeightCurrent;

  //----(SA)	added for 'lean'
  // need to account for lean, so areaportal doors draw properly
  AddLeanToPosition(org, ps->viewangles[1], ps->leanf, 16.0, 20.0);
  //----(SA)	end

  if (cachedSnap) {
    int snapTime = svs.time - cachedSnap->time;

    int maxCachedSnapshotEntities = sizeof(svs.cachedSnapshotEntities) /
                                    sizeof(svs.cachedSnapshotEntities[0]);

    SV_AddCachedEntitiesVisibleFromPoint(cachedSnap->num_entities,
                                         cachedSnap->first_entity, org,
                                         clientNum, &entityNumbers);
#ifdef CODOL_SERVER
    if (frame->ps.deltaTime != 0) {
      int viewer = (int)(client - svs.clients);
      int kce = (frame->ps.killCamEntity >= 0 &&
                 frame->ps.killCamEntity < ENTITYNUM_WORLD)
                    ? frame->ps.killCamEntity
                    : -1;
      int lookat = CODOL_ResolveClientKillCamLookAt(viewer, kce);
      SV_CodolAddKillcamCachedEntities(cachedSnap->num_entities,
                                       cachedSnap->first_entity, clientNum, kce,
                                       lookat, &entityNumbers);
    }
    SV_CodolAddCachedLinkParents(cachedSnap->num_entities,
                                 cachedSnap->first_entity, clientNum,
                                 &entityNumbers);
    SV_CodolAddCachedWorldWeapons(cachedSnap->num_entities,
                                  cachedSnap->first_entity, clientNum,
                                  &entityNumbers);
#endif

    for (i = 0; i < entityNumbers.numSnapshotEntities; ++i) {
      entState = &svs.snapshotEntities[svs.nextSnapshotEntities %
                                       svs.numSnapshotEntities];
      aent = &svs.cachedSnapshotEntities[(cachedSnap->first_entity +
                                          entityNumbers.snapshotEntities[i]) %
                                         maxCachedSnapshotEntities];

      *entState = aent->s;
#ifdef CODOL_SERVER
      /* The serialized ring slot carries the epoch of the archived
       * entity state it was copied from. */
      CODOL_EntityStateExtCopy(entState, &aent->s);
#endif

      if (entState->lerp.pos.trTime) {
        entState->lerp.pos.trTime += snapTime;
      }
      if (entState->lerp.apos.trTime) {
        entState->lerp.apos.trTime += snapTime;
      }
#ifdef CODOL_SERVER
      if (entState->eType == ET_MG42) {
        /* The captured turret's time2 word holds status bytes, not a
         * timestamp. Rebase the two interpolation stamps instead so
         * delayed playback preserves elapsed heat/spin time. */
        entState->lerp.u.turret.lastBarrelRotChangeTime =
            (int)((uint32_t)entState->lerp.u.turret.lastBarrelRotChangeTime +
                  (uint32_t)snapTime);
        entState->lerp.u.turret.lastHeatChangeTime =
            (int)((uint32_t)entState->lerp.u.turret.lastHeatChangeTime +
                  (uint32_t)snapTime);
      } else
#endif
          if (entState->time2) {
        entState->time2 += snapTime;
      }

      if (entState->eType == ET_MISSILE || entState->eType == ET_GENERAL ||
          entState->eType == ET_EVENTS + EV_CUSTOM_EXPLODE) {
        entState->lerp.u.anonymous.data[0] += snapTime;
      }
      svs.nextSnapshotEntities++;
      // this should never hit, map should always be restarted first in SV_Frame
      if (svs.nextSnapshotEntities >= 0x7FFFFFFE) {
        Com_Error(ERR_FATAL, "svs.nextSnapshotEntities wrapped");
      }

      frame->num_entities++;
    }

    int maxCachedClients = sizeof(svs.cachedSnapshotClients) /
                           sizeof(svs.cachedSnapshotClients[0]);

    for (i = 0; i < cachedSnap->num_clients; ++i) {
      cachedClient = &svs.cachedSnapshotClients[(i + cachedSnap->first_client) %
                                                maxCachedClients];
      clientState = &svs.snapshotClients[svs.nextSnapshotClients %
                                         svs.numSnapshotClients];
      *clientState = cachedClient->cs;
#ifdef CODOL_SERVER
      if (!CODOL_CaptureArchivedClientAbilities(svs.nextSnapshotClients,
                                                &cachedClient->cs))
        Com_Error(ERR_DROP, "CoDOL archived client ability capture failed");
#endif
      svs.nextSnapshotClients++;

      // this should never hit, map should always be restarted first in SV_Frame
      if (svs.nextSnapshotClients >= 0x7FFFFFFE) {
        Com_Error(ERR_FATAL, "svs.nextSnapshotClients wrapped");
      }
      frame->num_clients++;
    }
#ifdef CODOL_SERVER
    /* This recipient is being served an archived world: its actors are the
     * table archived with the same archived frame, never the live one. */
    CODOL_CaptureClientSnapshotActors(
        (unsigned)(client - svs.clients),
        (uint32_t)client->netchan.outgoingSequence, cachedSnap->archivedFrame,
        cachedSnap->time);
    /* The actor animation poses archived with that same frame, so a killcam
     * or late-joining recipient is bootstrapped from the captured pose. */
    CODOL_ActorDeliveryCapture((unsigned)(client - svs.clients),
                               (uint32_t)client->netchan.outgoingSequence,
                               cachedSnap->archivedFrame, cachedSnap->time);
    /* The archived entity/client ring and player extension are captured
     * above. Submit them to the same converter as a live snapshot; its
     * HUD/actor sequence checks still reject missing captures. */
    codol_snapshot_ready[client - svs.clients] = 1;
    codol_snapshot_sequence[client - svs.clients] =
        (uint32_t)client->netchan.outgoingSequence;
#endif
    return;
  }

  // add all the entities directly visible to the eye, which
  // may include portal entities that merge other viewpoints
  SV_AddEntitiesVisibleFromPoint(org, clientNum, &entityNumbers);
#ifdef CODOL_SERVER
  SV_CodolAddLinkParents(clientNum, &entityNumbers);
#endif

  // copy the entity states out
  for (i = 0; i < entityNumbers.numSnapshotEntities; i++) {
    ent = SV_GentityNum(entityNumbers.snapshotEntities[i]);
    entState = &svs.snapshotEntities[svs.nextSnapshotEntities %
                                     svs.numSnapshotEntities];
    *entState = ent->s;
#ifdef CODOL_SERVER
    CODOL_EntityStateExtCopy(entState, &ent->s);
#endif
    svs.nextSnapshotEntities++;
    // this should never hit, map should always be restarted first in SV_Frame
    if (svs.nextSnapshotEntities >= 0x7FFFFFFE) {
      Com_Error(ERR_FATAL, "svs.nextSnapshotEntities wrapped");
    }
    frame->num_entities++;
  }

  // copy the client states out
  for (snapClient = svs.clients, i = 0; i < sv_maxclients->integer;
       i++, snapClient++) {
    if (snapClient->state < CS_PRIMED ||
        (!snapClient->gamestateSent &&
         snapClient->netchan.remoteAddress.type != NA_BOT)) {
      continue;
    }

    clientStateSource = G_GetClientState(i);

    if (snapClient->undercover && i != clientNum) {
      continue; // skip send gamestate for undercover players
    }

    clientState =
        &svs.snapshotClients[svs.nextSnapshotClients % svs.numSnapshotClients];
    *clientState = *clientStateSource;
#ifdef CODOL_SERVER
    if (!CODOL_CapturePublishedClientAbilities(svs.nextSnapshotClients,
                                               (unsigned)i))
      Com_Error(ERR_DROP, "CoDOL client ability capture failed");
#endif

    svs.nextSnapshotClients++;
    // this should never hit, map should always be restarted first in SV_Frame
    if (svs.nextSnapshotClients >= 0x7FFFFFFE) {
      Com_Error(ERR_FATAL, "svs.nextSnapshotClients wrapped");
    }
    frame->num_clients++;
  }

#ifdef CODOL_SERVER
  /* Live world: produce the actor table now, while this snapshot's entity
   * states are the live ones it was built from. */
  CODOL_CaptureClientSnapshotActors((unsigned)(client - svs.clients),
                                    (uint32_t)client->netchan.outgoingSequence,
                                    -1, 0);
  /* svs.time, not svsHeader.time: SV_SendClientMessages builds every
   * client's snapshot BEFORE it calls SV_SetServerStaticHeader, so here
   * svsHeader.time is still the previous frame's time. The actor animation
   * journal was cut one frame behind the events G_RunFrame had just
   * appended at svs.time, the cut was refused ("older than the last
   * appended event"), and every snapshot to a recipient who could see a
   * dog was rejected as "actor animation delivery" until the match ended. */
  CODOL_ActorDeliveryCapture((unsigned)(client - svs.clients),
                             (uint32_t)client->netchan.outgoingSequence, -1,
                             (unsigned)svs.time);
  codol_snapshot_ready[client - svs.clients] = 1;
  codol_snapshot_sequence[client - svs.clients] =
      (uint32_t)client->netchan.outgoingSequence;
#endif
}
// #endif

/*
 =======================
 SV_SendClientMessages
 =======================
 */

void SV_SendClientMessages(void) {
  int i, freeBytes, index;
  msg_t msg;
  byte buf[0x20000];
  client_t *c;
  byte snapClients[MAX_CLIENTS];
  int numclients = 0; // NERVE - SMF - net debugging
  /*
  SV_SendClientMessagesA( );
  return;
   */
  sv.bpsTotalBytes = 0;  // NERVE - SMF - net debugging
  sv.ubpsTotalBytes = 0; // NERVE - SMF - net debugging

  // send a message to each connected client
  for (i = 0, c = svs.clients; i < sv_maxclients->integer; i++, c++) {
    if (!c->state || c->netchan.remoteAddress.type == NA_BOT) {
      snapClients[i] = 0;
      continue; // not connected
    }
    SV_CodolDebugGamestateTick(c);
#ifdef CODOL_SERVER
    /* match variables (bg_bounces, bg_weaponSwapStyle, r1_clientMod ...) reach
     * every active client, spawned or not: ClientEndFrame calls this only on
     * the playing path, so a player on the class screen or spectating got
     * nothing until it spawned (seen 2026-11-10) */
    if (c->state == CS_ACTIVE)
      CODOL_UpdateMovementDvars((unsigned)i);
#endif

#ifndef CODOL_SERVER
    ReliableMessagesFrame(c->reliablemsg.netstate, svs.time);

    SV_ReceiveReliableMessages(c);
#endif
    if (svs.time < c->nextSnapshotTime) {
      snapClients[i] = 0;
      continue; // not time yet
    }

    numclients++; // NERVE - SMF - net debugging

    // send additional message fragments if the last message
    // was too large to send at once
    if (c->netchan.unsentFragments) {
      c->nextSnapshotTime =
          svs.time + SV_RateMsec(c, c->netchan.unsentLength -
                                        c->netchan.unsentFragmentStart);
      SV_Netchan_TransmitNextFragment(c);
      snapClients[i] = 0;
      continue;
    }

    // generate a new message
    snapClients[i] = 1;

#ifdef CODOL_SERVER
    if (CODOL_QAGamestateProbeEnabled()) {
      /* updates held while the client loaded go out once it is in game; each is
       * translated to the QA namespace as it is queued (SV_AddServerCommand) */
      if (c->state == CS_ACTIVE)
        CODOL_PumpDeferredConfigstrings(c);
      /* The QA writer reads this sequence's frame for a killcam (the archived
       * world and archive time); without the build it only ever saw the live
       * one. */
      if (c->state == CS_ACTIVE)
        SV_BuildClientSnapshot(c);
      continue;
    }
    /* Configstring updates held while the client loaded the map. Until
     * they are all queued the client gets reliable commands only: a
     * snapshot must not name a weapon or model it has not registered. */
    if (c->state == CS_ACTIVE) {
      CODOL_PumpDeferredConfigstrings(c);
      if (CODOL_DeferredConfigstringsHoldSnapshot(c)) {
        snapClients[i] = 2;
        continue;
      }
    }
#endif
    if (c->state == CS_ACTIVE || c->state == CS_ZOMBIE)
      SV_BuildClientSnapshot(c);
  }

  SV_SetServerStaticHeader();

  for (i = 0, c = svs.clients; i < sv_maxclients->integer; i++, c++) {

    if (snapClients[i] == 0)
      continue;

#ifdef CODOL_SERVER
    if (CODOL_QAGamestateProbeEnabled()) {
      MSG_Init(&msg, buf, sizeof(buf));
      if (SV_QASnapshotStats(c, SV_WriteQAProbeMessage(&msg, c), &msg)) {
        /* codol_qaDumpSnapshots <file>: first messages as hex (reliableAck +
         * svc stream, pre-netchan/DTLS) for tools\decode_dump.py */
        static int dumped;
        const cvar_t *dump = Cvar_FindVar("codol_qaDumpSnapshots");
        /* codol_qaDumpMore N (rcon): also dump the next N live snapshots */
        const cvar_t *more = Cvar_FindVar("codol_qaDumpMore");
        static int more_seen, more_left;
        int extra;
        if (more &&
            Cvar_VariableIntegerValue("codol_qaDumpMore") != more_seen) {
          more_seen = Cvar_VariableIntegerValue("codol_qaDumpMore");
          more_left = more_seen > 0 ? more_seen : 0;
        }
        extra = more_left > 0 && c->state >= CS_ACTIVE;
        if (extra)
          --more_left;
        if (dump && dump->string[0] &&
            (extra || (dumped < 6 && c->state >= CS_ACTIVE &&
                       SV_GameClientNum((int)(c - svs.clients)) &&
                       SV_GameClientNum((int)(c - svs.clients))->weapon))) {
          FILE *f = fopen(dump->string, "ab");
          if (f) {
            int k;
            for (k = 0; k < msg.cursize; ++k)
              fprintf(f, "%02x", msg.data[k]);
            fputc(10, f);
            fclose(f);
            ++dumped;
          }
        }
        SV_SendMessageToClient(&msg, c);
      }
      /* Retail 3.19 (cod319_1649370_unpacked.exe: gvoiceInitialized /
       * AS_GVoice_*, 0 hits for cl_voice/sv_voice/VoicePacket) uses Tencent
       * GVoice rather than IW3/IW4 OOB "v" voice packets. Only send OOB voice
       * when the active build profile disables GVoice OR the server explicitly
       * opts into r1xo OOB voice relay (sv_r1xo_voice 1 + sv_voice 1). */
      if (!CODOL_ActiveBuildProfile()->uses_gvoice ||
          (sv_r1xo_voice && sv_r1xo_voice->boolean && sv_voice && sv_voice->boolean))
        SV_SendClientVoiceData(c);
      continue;
    }
#endif
    SV_BeginClientSnapshot(c, &msg);

    if ((c->state == CS_ACTIVE || c->state == CS_ZOMBIE) && snapClients[i] != 2)
      SV_WriteSnapshotToClient(c, &msg);

    SV_EndClientSnapshot(c, &msg);
    SV_SendClientVoiceData(c);
  }

  // NERVE - SMF - net debugging
  if (sv_showAverageBPS->integer && numclients > 0) {
    float ave = 0, uave = 0;

    for (i = 0; i < MAX_BPS_WINDOW - 1; i++) {
      sv.bpsWindow[i] = sv.bpsWindow[i + 1];
      ave += sv.bpsWindow[i];

      sv.ubpsWindow[i] = sv.ubpsWindow[i + 1];
      uave += sv.ubpsWindow[i];
    }

    sv.bpsWindow[MAX_BPS_WINDOW - 1] = sv.bpsTotalBytes;
    ave += sv.bpsTotalBytes;

    sv.ubpsWindow[MAX_BPS_WINDOW - 1] = sv.ubpsTotalBytes;
    uave += sv.ubpsTotalBytes;

    if (sv.bpsTotalBytes >= sv.bpsMaxBytes) {
      sv.bpsMaxBytes = sv.bpsTotalBytes;
    }

    if (sv.ubpsTotalBytes >= sv.ubpsMaxBytes) {
      sv.ubpsMaxBytes = sv.ubpsTotalBytes;
    }

    sv.bpsWindowSteps++;

    if (sv.bpsWindowSteps >= MAX_BPS_WINDOW) {
      float comp_ratio;

      sv.bpsWindowSteps = 0;

      ave = (ave / (float)MAX_BPS_WINDOW);
      uave = (uave / (float)MAX_BPS_WINDOW);

      comp_ratio = (1 - ave / uave) * 100.f;
      sv.ucompAve += comp_ratio;
      sv.ucompNum++;

      Com_DPrintf(CON_CHANNEL_SERVER,
                  "bpspc(%2.0f) bps(%2.0f) pk(%i) ubps(%2.0f) upk(%i) "
                  "cr(%2.2f) acr(%2.2f)\n",
                  ave / (float)numclients, ave, sv.bpsMaxBytes, uave,
                  sv.ubpsMaxBytes, comp_ratio, sv.ucompAve / sv.ucompNum);
    }
  }
  // -NERVE - SMF

  if (sv.state != SS_GAME) {
    SV_GetServerStaticHeader();
    return;
  }

  MSG_Init(&msg, buf, sizeof(buf));
  SV_ArchiveSnapshot(&msg);

  SV_GetServerStaticHeader();

  if (msg.overflowed == qtrue) {
    Com_DPrintf(
        CON_CHANNEL_SERVER,
        "SV_ArchiveSnapshot: ignoring snapshot because it overflowed.\n");
    return;
  }

  int maxArchivedSnapshotFrames = sizeof(svs.archivedSnapshotFrames) /
                                  sizeof(svs.archivedSnapshotFrames[0]);

  svs.archivedSnapshotFrames[svs.nextArchivedSnapshotFrames %
                             maxArchivedSnapshotFrames]
      .start = svs.nextArchivedSnapshotBuffer;
  svs.archivedSnapshotFrames[svs.nextArchivedSnapshotFrames %
                             maxArchivedSnapshotFrames]
      .size = msg.cursize;

  index = svs.nextArchivedSnapshotBuffer % ARCHIVEDSSBUF_SIZE;

  svs.nextArchivedSnapshotBuffer += msg.cursize;

  if (svs.nextArchivedSnapshotBuffer >= (signed int)0x7FFFFFFE) {
    Com_Error(0, "svs.nextArchivedSnapshotBuffer wrapped");
    return;
  }
  freeBytes = ARCHIVEDSSBUF_SIZE - index;

  if (msg.cursize > freeBytes) {
    memcpy(&svs.archivedSnapshotBuffer[index], msg.data, freeBytes);
    memcpy(svs.archivedSnapshotBuffer, &msg.data[freeBytes],
           msg.cursize - freeBytes);

  } else {
    memcpy(&svs.archivedSnapshotBuffer[index], msg.data, msg.cursize);
  }

  svs.nextArchivedSnapshotFrames++;

  if (svs.nextArchivedSnapshotFrames >= (signed int)0x7FFFFFFE) {
    Com_Error(0, "svs.nextArchivedSnapshotFrames wrapped");
  }
}

void __cdecl SV_GetClientPositionsFromCachedSnap(cachedSnapshot_t *cachedFrame,
                                                 vec3_t *pos, vec3_t *angles,
                                                 bool *success) {
  struct archivedEntity_s *cachedEnt;
  unsigned int i;
  int clientNum;

  for (i = 0; i < cachedFrame->num_entities; ++i) {
    assertx(cachedFrame->first_entity >= 0, "cachedFrame->first_entity = %i",
            cachedFrame->first_entity);

    cachedEnt = &svs.cachedSnapshotEntities[(i + cachedFrame->first_entity) %
                                            svs.numCachedSnapshotEntities];
    clientNum = cachedEnt->s.number;
    if (cachedEnt->s.number >= MAX_CLIENTS) {
      break;
    }
#ifdef CODOL_SERVER
    /* C1 corpses19..26 are inside IW3's old client-number reservation.
     * Rewind positions describe players, not every low-numbered entity. */
    if (clientNum < 0 || cachedEnt->s.eType != ET_PLAYER)
      continue;
#endif
    success[clientNum] = true;
    BG_EvaluateTrajectory(&cachedEnt->s.lerp.pos, cachedFrame->time,
                          pos[clientNum]);
    angles[clientNum][0] = 0.0;
    angles[clientNum][1] = cachedEnt->s.lerp.apos.trBase[1];
    angles[clientNum][2] = 0.0;
  }
}

bool __cdecl SV_GetClientPositionsAtTime(int gametime, vec3_t *pos,
                                         vec3_t *angles, bool *success) {
  vec3_t endPos[MAX_CLIENTS];
  int startOffset;
  int rewindDeltaTime;
  vec3_t startAngles[MAX_CLIENTS];
  bool foundStart;
  int endOffset;
  float progress;
  vec3_t startPos[MAX_CLIENTS];
  bool startSuccess[MAX_CLIENTS];
  bool endSuccess[MAX_CLIENTS];
  cachedSnapshot_t *frameStart;
  vec3_t endAngles[MAX_CLIENTS];
  bool foundEnd;
  int clientNum;
  cachedSnapshot_t *frameEnd;
  int snapOffset;

  rewindDeltaTime = svs.time - gametime;
  int frametime = 1000000 / sv_fps->integer; // in usec for accuracy
  int frameHistCount = (1000 * rewindDeltaTime) / frametime;
  startOffset = (frametime * (frameHistCount + 2)) / 1000;
  endOffset = (frametime * (frameHistCount + 1)) / 1000;
  frameStart = SV_GetCachedSnapshot(&startOffset);
  frameEnd = SV_GetCachedSnapshot(&endOffset);
  if (frameStart || frameEnd) {
    snapOffset = 1;
    while (frameEnd && frameEnd->time < gametime) {
      frameStart = frameEnd;
      endOffset = (frametime * (--snapOffset + frameHistCount)) / 1000;
      frameEnd = SV_GetCachedSnapshot(&endOffset);
    }
    if (frameEnd && snapOffset != 1) {
      Com_Printf(
          CON_CHANNEL_SERVER,
          "Adjusted frameEnd by %i snaps - Requested time=%d Got time=%d\n",
          1 - snapOffset, gametime, frameEnd->time);
    }
    snapOffset = 2;
    while (frameStart && frameStart->time > gametime) {
      frameStart = frameEnd;
      startOffset = (frametime * (++snapOffset + frameHistCount)) / 1000;
      frameStart = SV_GetCachedSnapshot(&startOffset);
    }
    if (frameStart && snapOffset != 2) {
      if (CODOL_TRACE_VERBOSE())
        Com_Printf(CON_CHANNEL_SERVER, "Adjusted frameStart by %i snaps\n",
                   snapOffset - 2);
    }
    foundStart = frameStart != 0;
    foundEnd = frameEnd != 0;

    memset(startSuccess, 0, sizeof(startSuccess));
    memset(endSuccess, 0, sizeof(endSuccess));

    if (frameStart) {
      assertx(frameStart->time <= gametime,
              "frameStart->time is %i for gametime %i", frameStart->time,
              gametime);

      SV_GetClientPositionsFromCachedSnap(frameStart, startPos, startAngles,
                                          startSuccess);
    }
    if (foundEnd) {
      assertx(frameEnd->time >= gametime,
              "frameEnd->time is %i for gametime %i", frameEnd->time, gametime);

      SV_GetClientPositionsFromCachedSnap(frameEnd, endPos, endAngles,
                                          endSuccess);
    }
    if (foundStart && foundEnd) {
      if (startOffset == endOffset) {
        progress = 0.0;
      } else {
        progress = (float)(gametime - frameStart->time) /
                   (float)(frameEnd->time - frameStart->time);
      }
      assert(progress >= 0);
      assert(progress <= 1);
    } else {
      progress = 0.0;
    }
    for (clientNum = 0; clientNum < MAX_CLIENTS; ++clientNum) {
      if (startSuccess[clientNum] && endSuccess[clientNum]) {
        assertx(frameStart->time <= gametime, "%i > %i", frameStart->time,
                gametime);
        assertx(frameEnd->time >= gametime, "%i < %i", frameEnd->time,
                gametime);

        success[clientNum] = true;
        Vec3Lerp(startPos[clientNum], endPos[clientNum], progress,
                 pos[clientNum]);
        Vec3Lerp(startAngles[clientNum], endAngles[clientNum], progress,
                 angles[clientNum]);

        assert(!IS_NAN(pos[clientNum][0]));
        assert(!IS_NAN(pos[clientNum][1]));
        assert(!IS_NAN(pos[clientNum][2]));

        assert(!IS_NAN(angles[clientNum][0]));
        assert(!IS_NAN(angles[clientNum][1]));
        assert(!IS_NAN(angles[clientNum][2]));
      } else if (startSuccess[clientNum]) {
        success[clientNum] = true;
        VectorCopy(startPos[clientNum], pos[clientNum]);
        VectorCopy(startAngles[clientNum], angles[clientNum]);

        assert(!IS_NAN(pos[clientNum][0]));
        assert(!IS_NAN(pos[clientNum][1]));
        assert(!IS_NAN(pos[clientNum][2]));

        assert(!IS_NAN(angles[clientNum][0]));
        assert(!IS_NAN(angles[clientNum][1]));
        assert(!IS_NAN(angles[clientNum][2]));

      } else if (endSuccess[clientNum]) {
        success[clientNum] = true;

        VectorCopy(endPos[clientNum], pos[clientNum]);
        VectorCopy(endAngles[clientNum], angles[clientNum]);

        assert(!IS_NAN(pos[clientNum][0]));
        assert(!IS_NAN(pos[clientNum][1]));
        assert(!IS_NAN(pos[clientNum][2]));

        assert(!IS_NAN(angles[clientNum][0]));
        assert(!IS_NAN(angles[clientNum][1]));
        assert(!IS_NAN(angles[clientNum][2]));
      }
    }
    return true;
  }
  Com_Printf(CON_CHANNEL_SERVER,
             "Failed to get a cached snapshot for antilag - offset is %i\n",
             rewindDeltaTime);
  return false;
}

clientState_t *G_GetClientStateLocal(int clientNum) {
  // assert(svsHeaderValid);

  return (clientState_t *)((byte *)svsHeader.firstClientState +
                           clientNum * svsHeader.clientSize);
}

int GetFollowPlayerStateLocal(int clientNum, playerState_t *ps) {
  unsigned int index;

  assert(svsHeaderValid);

  if (*(int *)((byte *)&svsHeader.firstPlayerState->otherFlags +
               clientNum * svsHeader.clientSize) &
      POF_PLAYER) {
    memcpy(ps,
           (byte *)svsHeader.firstPlayerState +
               clientNum * svsHeader.clientSize,
           sizeof(*ps));
    for (index = 0; index < 0x1F && ps->hud.current[index].type; ++index) {
      memset(&ps->hud.current[index], 0, sizeof(ps->hud.current[0]));
      assert(ps->hud.current[index].type == HE_TYPE_FREE);
    }
    /*
        while ( index < 0x1F )
        {
          assert(!memcmp( &ps->hud.current[index], &g_dummyHudCurrent, sizeof(
       g_dummyHudCurrent ) ));
          ++index;
        }
    */
    return 1;
  }
  memset(ps, 0, sizeof(*ps));
  return 0;
}

gentity_t *__cdecl SV_GentityNumLocal(int num) {
  assert(svsHeaderValid);
  return (gentity_t *)((char *)svsHeader.gentities +
                       num * svsHeader.gentitySize);
}

void MSG_TestDeltaAE(snapshotInfo_t *snapInfo, int time,
                     archivedEntity_t *baseline, archivedEntity_t *to,
                     int refent);
void MSG_TestDeltaPS(snapshotInfo_t *snapInfo, int time,
                     playerState_t *baseline, playerState_t *to);
void MSG_TestDeltaCS(snapshotInfo_t *snapInfo, int time,
                     clientState_t *baseline, clientState_t *to);

void SV_ArchiveSnapshot(msg_t *msg) {
#ifdef CODOL_SERVER
  /* An epoch record follows every entity. Emit the entity header even when
   * its native fields match baseline, so the reader has a record to pair it
   * with (and can observe an epoch change after an 8-bit counter wrap). */
  const enum DeltaFlags entityArchiveFlags = DELTA_FLAGS_FORCE;
#else
  const enum DeltaFlags entityArchiveFlags = 0;
#endif
  //  struct MatchState *matchState;
  clientState_t *cs2;
  clientState_t *cs3;
  clientState_t *lcs;
  cachedClient_t *cachedClient2;
  int e;
  client_t *client;
  int clientNum;
  snapshotInfo_t snapInfo = {0};
  archivedEntity_t *archEnt;
  int j;
  int x;
  cachedSnapshot_t *cachedSnap;
  gentity_t *gent;
  int n;
#ifndef NDEBUG
  int lastEntityNum;
#endif
  archivedEntity_t to;
  int i;
  playerState_t ps;
  //  struct MatchState *from;
  archivedEntity_t *baseline;
  cachedSnapshot_t *cachedFrame;
  cachedClient_t *cachedCl;

  //  assert(svsHeaderValid);
  assert(svsHeader.cachedSnapshotEntities);
  assert(svsHeader.cachedSnapshotClients);
  assert(svsHeader.archivedSnapshotBuffer);
  assert(svsHeader.cachedSnapshotFrames);

  //  assert(Sys_IsServerThread() || !sv.smp);

  snapInfo.archived = true;

  n = svsHeader.nextCachedSnapshotFrames - 512;
  if (svsHeader.nextCachedSnapshotFrames - 512 < 0) {
    n = 0;
  }
  CODOL_WIRE_MARKER(0xdeadbeef);
  svsHeader.archivedEntityCount = 0;
  for (i = svsHeader.nextCachedSnapshotFrames - 1; i >= n; --i) {
    cachedFrame = &svsHeader.cachedSnapshotFrames[i % 512];
    if (cachedFrame->archivedFrame >=
            svsHeader.nextArchivedSnapshotFrames - svsHeader.fps &&
        !cachedFrame->usesDelta) {
      if (cachedFrame->first_entity >=
              svsHeader.nextCachedSnapshotEntities -
                  svsHeader.numCachedSnapshotEntities &&
          cachedFrame->first_client >= svsHeader.nextCachedSnapshotClients -
                                           svsHeader.numCachedSnapshotClients) {
        MSG_WriteBit0(msg);

        CODOL_WIRE_MARKER(0xdeadbee0);

        MSG_WriteLong(msg, cachedFrame->archivedFrame);
        MSG_WriteLong(msg, svsHeader.time);
        //        MSG_WriteLong(msg, svsHeader.physicsTime);
        MSG_ClearLastReferencedEntity(msg);
        /*
                from =
           &svsHeader.cachedSnapshotMatchStates[cachedFrame->matchState %
           svsHeader.numCachedSnapshotMatchStates]; matchState =
           G_GetMatchStateLocal(); MSG_WriteDeltaMatchState(&snapInfo, msg,
           svsHeader.time, from, matchState);
                MSG_ClearLastReferencedEntity(msg);
                */
        cachedCl = 0;
        clientNum = 0;
        j = 0;
        // PIXBeginNamedEvent(3158271, "clients");
        while (clientNum < svsHeader.maxclients ||
               j < cachedFrame->num_clients) {
          if (clientNum >= svsHeader.maxclients ||
              svsHeader.clients[clientNum].state >= CS_PRIMED) {
            if (j < cachedFrame->num_clients) {
              cachedClient2 = &svsHeader.cachedSnapshotClients
                                   [(j + cachedFrame->first_client) %
                                    svsHeader.numCachedSnapshotClients];
              x = cachedClient2->cs.clientIndex;
            } else {
              cachedClient2 = 0;
              x = 9999;
            }
            snapInfo.clnum = clientNum;
            if (clientNum == x) {
              assert(cachedClient2);

              cs2 = G_GetClientStateLocal(clientNum);
              MSG_TestDeltaCS(&snapInfo, svsHeader.time, &cachedClient2->cs,
                              cs2);

              MSG_WriteDeltaClient(&snapInfo, msg, svsHeader.time,
                                   &cachedClient2->cs, cs2, 1);
#ifdef CODOL_SERVER
              CODOL_WriteArchivedClientAbilities(msg, clientNum, NULL);
#endif
              if (GetFollowPlayerStateLocal(clientNum, &ps)) {
                MSG_WriteBit1(msg);
                if (cachedClient2->playerStateExists) {

                  MSG_TestDeltaPS(&snapInfo, svsHeader.time, &cachedClient2->ps,
                                  &ps);

                  MSG_WriteDeltaPlayerstate(&snapInfo, msg, svsHeader.time,
                                            &cachedClient2->ps, &ps);
#ifdef CODOL_SERVER
                  /* The serialized state is this client's live one; its
                   * extension record uses the same baseline the playerState
                   * was delta'd against, so the reader restores the two
                   * halves together. */
                  CODOL_PlayerStateExtWriteClient(msg, clientNum,
                                                  &cachedClient2->ps);
#endif
                } else {
                  MSG_TestDeltaPS(&snapInfo, svsHeader.time, NULL, &ps);

                  MSG_WriteDeltaPlayerstate(&snapInfo, msg, svsHeader.time,
                                            NULL, &ps);
#ifdef CODOL_SERVER
                  CODOL_PlayerStateExtWriteClient(msg, clientNum, NULL);
#endif
                }
              } else {
                MSG_WriteBit0(msg);
              }
              ++j;
              ++clientNum;
            } else if (clientNum >= x) {
              if (clientNum > x) {
                ++j;
              }
            } else {
              cs3 = G_GetClientStateLocal(clientNum);

              MSG_TestDeltaCS(&snapInfo, svsHeader.time, NULL, cs3);

              MSG_WriteDeltaClient(&snapInfo, msg, svsHeader.time, NULL, cs3,
                                   1);
#ifdef CODOL_SERVER
              CODOL_WriteArchivedClientAbilities(msg, clientNum, NULL);
#endif
              if (GetFollowPlayerStateLocal(clientNum, &ps)) {
                MSG_WriteBit1(msg);

                MSG_TestDeltaPS(&snapInfo, svsHeader.time, NULL, &ps);

                MSG_WriteDeltaPlayerstate(&snapInfo, msg, svsHeader.time, NULL,
                                          &ps);
#ifdef CODOL_SERVER
                CODOL_PlayerStateExtWriteClient(msg, clientNum, NULL);
#endif
              } else {
                MSG_WriteBit0(msg);
              }
              ++clientNum;
            }
          } else {
            ++clientNum;
          }
        }
        /*
                if ( GetCurrentThreadId() == (_DWORD)g_DXDeviceThread && 0 ==
           dword_A8402BC )
                {
                  D3DPERF_EndEvent();
                }
        */
        MSG_WriteBit0(msg);
        MSG_ClearLastReferencedEntity(msg);

        CODOL_WIRE_MARKER(0xdeadbee9);
#ifndef NDEBUG
        lastEntityNum = -1;
#endif

        // PIXBeginNamedEvent(3158271, "entities");
        for (e = 0; e < svsHeader.num_entities; ++e) {
          gent = SV_GentityNumLocal(e);
          if (gent->r.linked) {
            assertx(gent->s.number == e,
                    "entnum: %d vs %d, eType: %d, origin: %f %f %f",
                    gent->s.number, e, gent->s.eType, gent->r.currentOrigin[0],
                    gent->r.currentOrigin[1], gent->r.currentOrigin[2]);

            if (gent->r.broadcastTime /*|| gent->s.clientLinkInfo.flags & 1*/
                || !(gent->r.svFlags & 1)
                /* && !(gent->r.svFlags & 0x80)*/
            ) {
              baseline = &svsHeader.svEntities[gent->s.number].baseline;
              assert(baseline);
              memcpy(&to.s, &gent->s, sizeof(entityState_t));
              to.r.svFlags = gent->r.svFlags;
              if (gent->r.broadcastTime) {
                to.r.svFlags |= 8u;
              }
              to.r.clientMask[0] = gent->r.clientMask[0];
              to.r.clientMask[1] = gent->r.clientMask[1];
              VectorCopy(gent->r.absmin, to.r.absmin);
              VectorCopy(gent->r.absmax, to.r.absmax);
              snapInfo.fromBaseline = 1;

#ifndef NDEBUG
              assertx(lastEntityNum != gent->s.number,
                      "lastEntityNum is %i, cur entnum is %i", lastEntityNum,
                      gent->s.number);
#endif
              CODOL_WIRE_MARKER(0xdeadbee7);

              MSG_TestDeltaAE(&snapInfo, svsHeader.time, baseline, &to,
                              msg->lastRefEntity);

              if (MSG_WriteDeltaArchivedEntity(&snapInfo, msg, svsHeader.time,
                                               baseline, &to,
                                               entityArchiveFlags)) {
                ++svsHeader.archivedEntityCount;
              }
#ifdef CODOL_SERVER
              /* The serialized state is the live entity; its epoch is written
               * beside it, absolute against the entity baseline. */
              CODOL_EntityStateExtWriteEntity(msg, (unsigned)gent->s.number,
                                              NULL);
#endif
              snapInfo.fromBaseline = 0;
#ifndef NDEBUG
              lastEntityNum = gent->s.number;
#endif
            }
          }
        }
        /*
        if ( GetCurrentThreadId() == (_DWORD)g_DXDeviceThread && 0 ==
        dword_A8402BC )
        {
          D3DPERF_EndEvent();
        }
        */
        goto skipDelta;
      }
      break;
    }
  }

  // PIXBeginNamedEvent(3158271, "write delta");
  MSG_WriteBit1(msg);
  CODOL_WIRE_MARKER(0xdeadbee1);
  MSG_WriteLong(msg, svsHeader.time);
  //  MSG_WriteLong(msg, svsHeader.physicsTime);
  MSG_ClearLastReferencedEntity(msg);
  cachedSnap =
      &svsHeader.cachedSnapshotFrames[svsHeader.nextCachedSnapshotFrames % 512];
  svsHeader.cachedSnapshotFrames[svsHeader.nextCachedSnapshotFrames % 512]
      .archivedFrame = svsHeader.nextArchivedSnapshotFrames;
  //  cachedSnap->matchState = svsHeader.nextCachedSnapshotMatchStates;
  cachedSnap->num_entities = 0;
  cachedSnap->first_entity = svsHeader.nextCachedSnapshotEntities;
  cachedSnap->num_clients = 0;
  cachedSnap->first_client = svsHeader.nextCachedSnapshotClients;
  cachedSnap->usesDelta = 0;
  cachedSnap->time = svsHeader.time;
  // cachedSnap->physicsTime = svsHeader.physicsTime;
  MSG_ClearLastReferencedEntity(msg);
  /*
    matchState =
    &svsHeader.cachedSnapshotMatchStates[svsHeader.nextCachedSnapshotMatchStates
                                                    %
    svsHeader.numCachedSnapshotMatchStates]; memcpy(matchState,
    G_GetMatchStateLocal(), sizeof(MatchState)); MSG_WriteDeltaMatchState(v1,
    &snapInfo, msg, svsHeader.time, 0, matchState); if (
    ++svsHeader.nextCachedSnapshotMatchStates >= 0x7FFFFFFE )
    {
      Com_Error(ERR_FATAL, "svsHeader.nextCachedSnapshotMatchStates wrapped");
    }
    MSG_ClearLastReferencedEntity(msg);
  */

  for (i = 0, client = svsHeader.clients; i < svsHeader.maxclients;
       ++i, ++client) {
    if (client->state >= CS_PRIMED) {
      cachedCl =
          &svsHeader.cachedSnapshotClients[svsHeader.nextCachedSnapshotClients %
                                           svsHeader.numCachedSnapshotClients];
      lcs = G_GetClientStateLocal(i);

      memcpy(&cachedCl->cs, lcs, sizeof(cachedCl->cs));

      MSG_TestDeltaCS(&snapInfo, svsHeader.time, NULL, &cachedCl->cs);

      MSG_WriteDeltaClient(&snapInfo, msg, svsHeader.time, 0, &cachedCl->cs, 1);
#ifdef CODOL_SERVER
      CODOL_WriteArchivedClientAbilities(msg, i, &cachedCl->cs);
#endif
      cachedCl->playerStateExists = GetFollowPlayerStateLocal(i, &cachedCl->ps);
#ifdef CODOL_SERVER
      /* The archive slot takes the magnitude armed on that client right now;
       * the weapFlags half already rode the playerState copy. */
      if (cachedCl->playerStateExists)
        CODOL_PlayerStateExtCopyFromClient(&cachedCl->ps, i);
      else
        CODOL_PlayerStateExtClear(&cachedCl->ps);
#endif
      if (cachedCl->playerStateExists) {
        MSG_WriteBit1(msg);

        MSG_TestDeltaPS(&snapInfo, svsHeader.time, NULL, &cachedCl->ps);

        MSG_WriteDeltaPlayerstate(&snapInfo, msg, svsHeader.time, NULL,
                                  &cachedCl->ps);
#ifdef CODOL_SERVER
        CODOL_PlayerStateExtWriteState(msg, &cachedCl->ps, NULL);
#endif
      } else {
        MSG_WriteBit0(msg);
      }
      if (++svsHeader.nextCachedSnapshotClients >= 0x7FFFFFFE) {
        Com_Error(ERR_FATAL, "svsHeader.nextCachedSnapshotClients wrapped");
      }
      ++cachedSnap->num_clients;
    }
  }

  MSG_WriteBit0(msg);

  CODOL_WIRE_MARKER(0xdeadbee9);

  MSG_ClearLastReferencedEntity(msg);
  for (e = 0; e < svsHeader.num_entities; ++e) {
    gent = SV_GentityNumLocal(e);
    if (gent->r.linked) {
      assertx(gent->s.number == e,
              "entnum: %d vs %d, eType: %d, origin: %f %f %f", gent->s.number,
              e, gent->s.eType, gent->r.currentOrigin[0],
              gent->r.currentOrigin[1], gent->r.currentOrigin[2]);

      if (gent->r.broadcastTime
          /* || gent->s.clientLinkInfo.flags & 1*/
          || !(gent->r.svFlags & 1)
          /*&& !(gent->r.svFlags & 0x80)*/) {
        baseline = &svsHeader.svEntities[gent->s.number].baseline;

        assert(baseline);

        archEnt =
            &svsHeader
                 .cachedSnapshotEntities[svsHeader.nextCachedSnapshotEntities %
                                         svsHeader.numCachedSnapshotEntities];
        memcpy(archEnt, gent, sizeof(svsHeader.cachedSnapshotEntities[0]));
#ifdef CODOL_SERVER
        CODOL_EntityStateExtCopy(&archEnt->s, &gent->s);
#endif
        archEnt->r.svFlags = gent->r.svFlags;
        if (gent->r.broadcastTime) {
          archEnt->r.svFlags |= 8u;
        }
        archEnt->r.clientMask[0] = gent->r.clientMask[0];
        archEnt->r.clientMask[1] = gent->r.clientMask[1];

        VectorCopy(gent->r.absmax, archEnt->r.absmax);
        VectorCopy(gent->r.absmin, archEnt->r.absmin);

        snapInfo.fromBaseline = 1;

        CODOL_WIRE_MARKER(0xdeadbee7);
        MSG_TestDeltaAE(&snapInfo, svsHeader.time, baseline, archEnt,
                        msg->lastRefEntity);

        MSG_WriteDeltaArchivedEntity(&snapInfo, msg, svsHeader.time, baseline,
                                     archEnt, entityArchiveFlags);
#ifdef CODOL_SERVER
        /* One record per archived entity, against the same baseline the
         * entity delta used - the entity baseline, which carries no epoch. */
        CODOL_EntityStateExtWrite(msg, &archEnt->s, NULL);
#endif
        ++svsHeader.archivedEntityCount;
        snapInfo.fromBaseline = 0;
        if (++svsHeader.nextCachedSnapshotEntities >= 0x7FFFFFFE) {
          Com_Error(ERR_FATAL, "svsHeader.nextCachedSnapshotEntities wrapped");
        }
        ++cachedSnap->num_entities;
      }
    }
  }

  if (++svsHeader.nextCachedSnapshotFrames >= 0x7FFFFFFE) {
    Com_Error(ERR_FATAL, "svsHeader.nextCachedSnapshotFrames wrapped");
  }
/*
  if ( GetCurrentThreadId() == (_DWORD)g_DXDeviceThread && 0 == dword_A8402BC )
  {
    D3DPERF_EndEvent();
  }
*/
skipDelta:
#ifdef CODOL_SERVER
  /* Both full and delta archives reach this point. Capture under the frame
   * being written, not only when a new full cached snapshot was allocated. */
  CODOL_ArchiveSnapshotActors(svsHeader.nextArchivedSnapshotFrames,
                              svsHeader.time);
  CODOL_ActorDeliveryArchive(svsHeader.nextArchivedSnapshotFrames,
                             svsHeader.time);
#endif
  CODOL_WIRE_MARKER(0xdeadbee7);

  MSG_WriteEntityIndex(&snapInfo, msg, ENTITYNUM_NONE, GENTITYNUM_BITS);
}

bool SV_FrameIsStillInArchivedSnapshotBuffer(const int frameStart) {
  int bufferStart;

  assert(frameStart >= 0);
  bufferStart = svs.nextArchivedSnapshotBuffer - ARCHIVEDSSBUF_SIZE;
  if (svs.nextArchivedSnapshotBuffer - ARCHIVEDSSBUF_SIZE >= 0) {
    return frameStart >= bufferStart &&
           frameStart < svs.nextArchivedSnapshotBuffer;
  }
  if (frameStart >= svs.nextArchivedSnapshotBuffer) {
    return frameStart >= bufferStart + 0x28000000;
  }
  return true;
}

cachedSnapshot_t *SV_GetCachedSnapshotInternal(int archivedFrame, int depth,
                                               bool expectedToSucceed) {
  int startIndex;
  archivedSnapshot_t *frame;
  signed int oldArchivedFrame;
  int newnum;
  int oldindex;
  signed int oldnum;
  msg_t msg;
  cachedSnapshot_t *cachedFrame;
  cachedClient_t *oldCachedClient;
  int partSize;
  int firstCachedSnapshotFrame;
  int i;
  cachedSnapshot_t *oldCachedFrame;
  cachedClient_t *cachedClient;

  frame = &svs.archivedSnapshotFrames[archivedFrame % NUM_ARCHIVED_FRAMES];
  assertx(frame->size, "(archivedFrame) = %i", archivedFrame);

  if (!SV_FrameIsStillInArchivedSnapshotBuffer(frame->start)) {
    if (expectedToSucceed && svs.nextArchivedSnapshotErrorTime < svs.time) {
      Com_Printf(CON_CHANNEL_SERVER,
                 "Failed to get archived snapshot for archived frame %i - "
                 "frame->start is too old - %i < %i - %i\n",
                 archivedFrame, frame->start, svs.nextArchivedSnapshotBuffer,
                 ARCHIVEDSSBUF_SIZE);
      svs.nextArchivedSnapshotErrorTime = svs.time + 1000;
    }
    return 0;
  }
  firstCachedSnapshotFrame = svs.nextCachedSnapshotFrames - 512;
  if (svs.nextCachedSnapshotFrames - 512 < 0) {
    firstCachedSnapshotFrame = 0;
  }
  for (i = svs.nextCachedSnapshotFrames - 1; i >= firstCachedSnapshotFrame;
       --i) {
    cachedFrame = &svs.cachedSnapshotFrames[i % 512];
    if (cachedFrame->archivedFrame == archivedFrame) {
      assertx(cachedFrame->first_entity >= 0,
              "(cachedFrame->first_entity) = %i", cachedFrame->first_entity);

      if (/* cachedFrame->matchState > depth + svs.nextCachedSnapshotMatchStates
        - svs.numCachedSnapshotMatchStates
        && */
          cachedFrame->first_entity > 160 * depth +
                                          svs.nextCachedSnapshotEntities -
                                          svs.numCachedSnapshotEntities &&
          cachedFrame->first_client > 32 * depth +
                                          svs.nextCachedSnapshotClients -
                                          svs.numCachedSnapshotClients) {
        return cachedFrame;
      }
      break;
    }
  }
  startIndex = frame->start % ARCHIVEDSSBUF_SIZE;
  partSize = ARCHIVEDSSBUF_SIZE - startIndex;
  if (frame->size > partSize) {
    MSG_InitReadOnlySplit(&msg, &svs.archivedSnapshotBuffer[startIndex],
                          partSize, &svs.archivedSnapshotBuffer[0],
                          frame->size - partSize);
  } else {
    MSG_InitReadOnly(&msg, &svs.archivedSnapshotBuffer[startIndex],
                     frame->size);
  }
  MSG_BeginReading(&msg);

  CODOL_READ_MARKER(&msg, 0xdeadbeef);

  if (MSG_ReadBit(&msg)) {
    assert(!msg.overflowed);
    CODOL_READ_MARKER(&msg, 0xdeadbee1);

    cachedFrame = &svs.cachedSnapshotFrames[svs.nextCachedSnapshotFrames % 512];
    cachedFrame->archivedFrame = archivedFrame;
    //   cachedFrame->matchState = svs.nextCachedSnapshotMatchStates;
    cachedFrame->num_entities = 0;
    cachedFrame->first_entity = svs.nextCachedSnapshotEntities;
    cachedFrame->num_clients = 0;
    cachedFrame->first_client = svs.nextCachedSnapshotClients;
    cachedFrame->usesDelta = 0;
    cachedFrame->time = MSG_ReadLong(&msg);
    //    cachedFrame->physicsTime = MSG_ReadLong(&msg);

    MSG_ClearLastReferencedEntity(&msg);
    /*
        MSG_ReadDeltaMatchState(&msg, cachedFrame->time, 0,
       &svs.cachedSnapshotMatchStates[svs.nextCachedSnapshotMatchStates %
       svs.numCachedSnapshotMatchStates]);

        ++svs.nextCachedSnapshotMatchStates;

        MSG_ClearLastReferencedEntity(&msg);
    */
    while (MSG_ReadBit(&msg)) {
      newnum = MSG_ReadEntityIndex(&msg, 6);
      if (msg.overflowed) {
        Com_Error(ERR_DROP, "SV_GetCachedSnapshot: end of message");
      }

      cachedClient = &svs.cachedSnapshotClients[svs.nextCachedSnapshotClients %
                                                svs.numCachedSnapshotClients];
      MSG_ReadDeltaClient(
          &msg, cachedFrame->time, 0,
          &svs.cachedSnapshotClients[svs.nextCachedSnapshotClients %
                                     svs.numCachedSnapshotClients]
               .cs,
          newnum);
#ifdef CODOL_SERVER
      CODOL_ReadArchivedClientAbilities(&msg, &cachedClient->cs);
#endif
      cachedClient->playerStateExists = MSG_ReadBit(&msg);
      if (cachedClient->playerStateExists) {
        MSG_ReadDeltaPlayerstate(0, &msg, cachedFrame->time, 0,
                                 &cachedClient->ps, 0);
#ifdef CODOL_SERVER
        /* Rebuilt from the archive stream, including the extension record
         * that was written next to this playerState. */
        CODOL_PlayerStateExtReadState(&msg, &cachedClient->ps, NULL);
#endif
      }
#ifdef CODOL_SERVER
      else {
        CODOL_PlayerStateExtClear(&cachedClient->ps);
      }
#endif

      assert(!svsHeaderValid);

      if (++svs.nextCachedSnapshotClients >= 0x7FFFFFFE) {
        Com_Error(ERR_FATAL, "svs.nextCachedSnapshotClients wrapped");
      }
      ++cachedFrame->num_clients;
    }

    CODOL_READ_MARKER(&msg, 0xdeadbee9);

    MSG_ClearLastReferencedEntity(&msg);

    while (1) {
      CODOL_READ_MARKER(&msg, 0xdeadbee7);

      newnum = MSG_ReadEntityIndex(&msg, GENTITYNUM_BITS);
      if (newnum == ENTITYNUM_NONE) {
        break;
      }
      if (msg.overflowed) {
        Com_Error(ERR_DROP, "SV_GetCachedSnapshot: end of message");
      }

      MSG_ReadDeltaArchivedEntity(
          &msg, cachedFrame->time, &sv.svEntities[newnum].baseline,
          &svs.cachedSnapshotEntities[svs.nextCachedSnapshotEntities %
                                      svs.numCachedSnapshotEntities],
          newnum);
#ifdef CODOL_SERVER
      CODOL_EntityStateExtRead(
          &msg,
          &svs.cachedSnapshotEntities[svs.nextCachedSnapshotEntities %
                                      svs.numCachedSnapshotEntities]
               .s,
          NULL);
#endif

      if (++svs.nextCachedSnapshotEntities >= 0x7FFFFFFE) {
        Com_Error(ERR_FATAL, "svs.nextCachedSnapshotEntities wrapped");
      }
      ++cachedFrame->num_entities;
    }
    if (++svs.nextCachedSnapshotFrames >= 0x7FFFFFFE) {
      Com_Error(ERR_FATAL, "svs.nextCachedSnapshotFrames wrapped");
    }
  } else {
    assert(!msg.overflowed);
    CODOL_READ_MARKER(&msg, 0xdeadbee0);

    oldArchivedFrame = MSG_ReadLong(&msg);
    if (oldArchivedFrame <
        svs.nextArchivedSnapshotFrames - NUM_ARCHIVED_FRAMES) {
      if (expectedToSucceed && svs.nextArchivedSnapshotErrorTime < svs.time) {
        Com_Printf(
            CON_CHANNEL_SERVER,
            "getting archive snapshot failed for time %i - oldArchiveFrame(%i) "
            "< svs.nextArchivedSnapshotFrames(%i) - NUM_ARCHIVED_FRAMES(%i)\n",
            archivedFrame, oldArchivedFrame, svs.nextArchivedSnapshotFrames,
            NUM_ARCHIVED_FRAMES);
        svs.nextArchivedSnapshotErrorTime = svs.time + 1000;
      }
      return 0;
    }
    frame = &svs.archivedSnapshotFrames[oldArchivedFrame % NUM_ARCHIVED_FRAMES];
    if (!SV_FrameIsStillInArchivedSnapshotBuffer(frame->start)) {
      if (expectedToSucceed && svs.nextArchivedSnapshotErrorTime < svs.time) {
        Com_Printf(
            CON_CHANNEL_SERVER,
            "getting archive snapshot failed for time %i - frame->start(%i) < "
            "svs.nextArchivedSnapshotBuffer(%i) - ARCHIVEDSSBUF_SIZE(%i)\n",
            archivedFrame, frame->start, svs.nextArchivedSnapshotBuffer,
            ARCHIVEDSSBUF_SIZE);
        svs.nextArchivedSnapshotErrorTime = svs.time + 1000;
      }
      return 0;
    }
    oldCachedFrame = SV_GetCachedSnapshotInternal(oldArchivedFrame, depth + 1,
                                                  expectedToSucceed);
    if (!oldCachedFrame) {
      if (expectedToSucceed && svs.nextArchivedSnapshotErrorTime < svs.time) {
        Com_Printf(CON_CHANNEL_SERVER,
                   "failed to get snapshot for time %i - it was delta'd off "
                   "time %i, and we couldn't get that snapshot\n",
                   archivedFrame, oldArchivedFrame);
        svs.nextArchivedSnapshotErrorTime = svs.time + 1000;
      }
      return 0;
    }

    assert(!oldCachedFrame->usesDelta);

    cachedFrame = &svs.cachedSnapshotFrames[svs.nextCachedSnapshotFrames % 512];
    cachedFrame->archivedFrame = archivedFrame;
    //    cachedFrame->matchState = svs.nextCachedSnapshotMatchStates;
    cachedFrame->num_entities = 0;
    cachedFrame->first_entity = svs.nextCachedSnapshotEntities;
    cachedFrame->num_clients = 0;
    cachedFrame->first_client = svs.nextCachedSnapshotClients;
    cachedFrame->usesDelta = 1;
    cachedFrame->time = MSG_ReadLong(&msg);
    //    cachedFrame->physicsTime = MSG_ReadLong(&msg);
    MSG_ClearLastReferencedEntity(&msg);
    /*
        MSG_ReadDeltaMatchState( &msg, cachedFrame->time,
          &svs.cachedSnapshotMatchStates[oldCachedFrame->matchState %
       svs.numCachedSnapshotMatchStates],
          &svs.cachedSnapshotMatchStates[svs.nextCachedSnapshotMatchStates %
       svs.numCachedSnapshotMatchStates]);

        ++svs.nextCachedSnapshotMatchStates;
    */
    MSG_ClearLastReferencedEntity(&msg);
    oldindex = 0;
    oldCachedClient = 0;
    if (oldCachedFrame->num_clients > 0) {
      oldCachedClient =
          &svs.cachedSnapshotClients[oldCachedFrame->first_client %
                                     svs.numCachedSnapshotClients];
      oldnum = oldCachedClient->cs.clientIndex;
    } else {
      oldnum = 99999;
    }
    while (MSG_ReadBit(&msg)) {
      newnum = MSG_ReadEntityIndex(&msg, 6);

      assert(newnum >= 0);

      if (msg.overflowed) {
        Com_Error(ERR_DROP, "SV_GetCachedSnapshot: end of message");
      }
      while (oldnum < newnum) {
        if (++oldindex < oldCachedFrame->num_clients) {
          oldCachedClient =
              &svs.cachedSnapshotClients[(oldindex +
                                          oldCachedFrame->first_client) %
                                         svs.numCachedSnapshotClients];
          oldnum = oldCachedClient->cs.clientIndex;
        } else {
          oldnum = 99999;
        }
      }
      if (oldnum == newnum) {
        cachedClient =
            &svs.cachedSnapshotClients[svs.nextCachedSnapshotClients %
                                       svs.numCachedSnapshotClients];
        assert(cachedClient != oldCachedClient);

        MSG_ReadDeltaClient(&msg, cachedFrame->time, &oldCachedClient->cs,
                            &cachedClient->cs, newnum);
#ifdef CODOL_SERVER
        CODOL_ReadArchivedClientAbilities(&msg, &cachedClient->cs);
#endif
        cachedClient->playerStateExists = MSG_ReadBit(&msg);
        if (cachedClient->playerStateExists) {
          if (oldCachedClient->playerStateExists) {
            MSG_ReadDeltaPlayerstate(0, &msg, cachedFrame->time,
                                     &oldCachedClient->ps, &cachedClient->ps,
                                     0);
#ifdef CODOL_SERVER
            /* Same baseline for both halves of the state. */
            CODOL_PlayerStateExtReadState(&msg, &cachedClient->ps,
                                          &oldCachedClient->ps);
#endif
          } else {
            MSG_ReadDeltaPlayerstate(0, &msg, cachedFrame->time, 0,
                                     &cachedClient->ps, 0);
#ifdef CODOL_SERVER
            CODOL_PlayerStateExtReadState(&msg, &cachedClient->ps, NULL);
#endif
          }
        }
#ifdef CODOL_SERVER
        else {
          CODOL_PlayerStateExtClear(&cachedClient->ps);
        }
#endif
        assert(!svsHeaderValid);
        if (++svs.nextCachedSnapshotClients >= 0x7FFFFFFE) {
          Com_Error(ERR_FATAL, "svs.nextCachedSnapshotClients wrapped");
        }
        ++cachedFrame->num_clients;
        if (++oldindex < oldCachedFrame->num_clients) {
          oldCachedClient =
              &svs.cachedSnapshotClients[(oldindex +
                                          oldCachedFrame->first_client) %
                                         svs.numCachedSnapshotClients];
          oldnum = oldCachedClient->cs.clientIndex;
        } else {
          oldnum = 99999;
        }
      } else {
        assert(oldnum > newnum);
        cachedClient =
            &svs.cachedSnapshotClients[svs.nextCachedSnapshotClients %
                                       svs.numCachedSnapshotClients];

        MSG_ReadDeltaClient(
            &msg, cachedFrame->time, 0,
            &svs.cachedSnapshotClients[svs.nextCachedSnapshotClients %
                                       svs.numCachedSnapshotClients]
                 .cs,
            newnum);
#ifdef CODOL_SERVER
        CODOL_ReadArchivedClientAbilities(&msg, &cachedClient->cs);
#endif
        cachedClient->playerStateExists = MSG_ReadBit(&msg);
        if (cachedClient->playerStateExists) {
          MSG_ReadDeltaPlayerstate(0, &msg, cachedFrame->time, 0,
                                   &cachedClient->ps, 0);
#ifdef CODOL_SERVER
          CODOL_PlayerStateExtReadState(&msg, &cachedClient->ps, NULL);
#endif
        }
#ifdef CODOL_SERVER
        else {
          CODOL_PlayerStateExtClear(&cachedClient->ps);
        }
#endif

        assert(!svsHeaderValid);

        if (++svs.nextCachedSnapshotClients >= 0x7FFFFFFE) {
          Com_Error(ERR_FATAL, "svs.nextCachedSnapshotClients wrapped");
        }
        ++cachedFrame->num_clients;
      }
    }

    CODOL_READ_MARKER(&msg, 0xdeadbee9);

    MSG_ClearLastReferencedEntity(&msg);

    while (1) {
      CODOL_READ_MARKER(&msg, 0xdeadbee7);

      newnum = MSG_ReadEntityIndex(&msg, GENTITYNUM_BITS);
      if (newnum == ENTITYNUM_NONE) {
        break;
      }
      if (msg.overflowed) {
        Com_Error(ERR_DROP, "SV_GetCachedSnapshot: end of message");
      }

      MSG_ReadDeltaArchivedEntity(
          &msg, cachedFrame->time, &sv.svEntities[newnum].baseline,
          &svs.cachedSnapshotEntities[svs.nextCachedSnapshotEntities %
                                      svs.numCachedSnapshotEntities],
          newnum);
#ifdef CODOL_SERVER
      CODOL_EntityStateExtRead(
          &msg,
          &svs.cachedSnapshotEntities[svs.nextCachedSnapshotEntities %
                                      svs.numCachedSnapshotEntities]
               .s,
          NULL);
#endif
      if (++svs.nextCachedSnapshotEntities >= 0x7FFFFFFE) {
        Com_Error(ERR_FATAL, "svs.nextCachedSnapshotEntities wrapped");
      }
      ++cachedFrame->num_entities;
    }
    if (++svs.nextCachedSnapshotFrames >= 0x7FFFFFFE) {
      Com_Error(ERR_FATAL, "svs.nextCachedSnapshotFrames wrapped");
    }
  }
  assertx(cachedFrame->num_entities < svs.numCachedSnapshotEntities,
          "(cachedFrame->num_entities) = %i", cachedFrame->num_entities);
  assertx(cachedFrame->num_clients < svs.numCachedSnapshotClients,
          "(cachedFrame->num_clients) = %i", cachedFrame->num_clients);
  //  assert(cachedFrame->matchState >= svs.nextCachedSnapshotMatchStates -
  //  svs.numCachedSnapshotMatchStates);
  assert(cachedFrame->first_entity >=
         svs.nextCachedSnapshotEntities - svs.numCachedSnapshotEntities);
  assert(cachedFrame->first_client >=
         svs.nextCachedSnapshotClients - svs.numCachedSnapshotClients);
  return cachedFrame;
}

int SV_GetCurrentClientInfo(int clientNum, playerState_t *ps,
                            clientState_t *cs) {
  assert(clientNum < sv_maxclients->integer);

  if (svs.clients[clientNum].state == CS_ACTIVE) {
    if (GetFollowPlayerState(clientNum, ps)) {
      memcpy(cs, G_GetClientState(clientNum), sizeof(clientState_t));
      return 1;
    }
  }
  return 0;
}

/* ext is the caller's half of the playerState bundle: it receives the CoDOL
 * extension belonging to the playerState this call delivers - the archived
 * one in the cached-snapshot arm, the live one in the current-info arm - so a
 * caller that copies the state onward can carry both halves explicitly.
 * Callers that only inspect the result pass NULL. */
int SV_GetArchivedClientInfo(int clientNum, int *pArchiveTime,
                             playerState_t *ps, clientState_t *cs,
                             float *origin, int *health, int *otherFlags,
                             codol_ps_ext_t *ext) {
  cachedSnapshot_t *cachedSnapshot;
  unsigned int i;
  int offsettime;
  cachedClient_t *cachedClient;
  playerState_t backupPs;

  assert(health);
  assert(otherFlags);

  cachedSnapshot = SV_GetCachedSnapshot(pArchiveTime);
#ifdef CODOL_SERVER
  /* No state delivered means no magnitude; every early return below keeps
   * this value. */
  CODOL_PlayerStateExtFetch(ext, NULL);
#endif
  if (cachedSnapshot) {
    assert(*pArchiveTime > 0);
    offsettime = svs.time - cachedSnapshot->time;
    cachedClient = 0;
    for (i = 0;; ++i) {
      if (i >= cachedSnapshot->num_clients) {
        return 0;
      }
      cachedClient =
          &svs.cachedSnapshotClients[(i + cachedSnapshot->first_client) %
                                     svs.numCachedSnapshotClients];
      if (cachedClient->cs.clientIndex == clientNum) {
        break;
      }
    }
    if (!cachedClient->playerStateExists) {
      return 0;
    }

    assert(cachedClient);
    assert(cachedClient->ps.otherFlags & POF_PLAYER);

    if (origin) {
      VectorCopy(cachedClient->ps.origin, origin);
    }
    if (cs) {
      Com_Memcpy(cs, &cachedClient->cs, sizeof(clientState_t));
    }
    *health = cachedClient->ps.stats[0];
    *otherFlags = cachedClient->ps.otherFlags;
    if (ps) {
      Com_Memcpy(ps, &cachedClient->ps, sizeof(playerState_t));
#ifdef CODOL_SERVER
      /* The archived magnitude that belongs to this archived playerState. */
      CODOL_PlayerStateExtFetch(ext, &cachedClient->ps);
#endif
      if (ps->commandTime) {
        ps->commandTime += offsettime;
      }
#ifndef CODOL_SERVER
      if (ps->pm_time) {
        ps->pm_time += offsettime;
      }
#else
      /* pm_time is a remaining duration, unlike commandTime/jumpTime.
       * Jump_ApplySlowdown seeds 1200 or JUMP_LAND_SLOWDOWN_TIME and
       * Jump_GetLandFactor consumes that duration. Preserve the archived
       * value; adding the playback delay extends the movement restriction. */
#endif
      if (ps->foliageSoundTime) {
        ps->foliageSoundTime += offsettime;
      }
      if (ps->jumpTime) {
        ps->jumpTime += offsettime;
      }
      if (ps->viewHeightLerpTime) {
        ps->viewHeightLerpTime += offsettime;
      }
      if (ps->shellshockTime) {
        ps->shellshockTime += offsettime;
      }
#ifdef CODOL_SERVER
      /* C1 PM_GetSprintLeft40f5c3..40f5e5 compares the captured sprint
       * start/end and subtracts the current command time. Move these clocks
       * with commandTime; leave the max-length duration and zero (never
       * sprinted) sentinel intact. Use wrapping arithmetic for time words. */
      if (ps->sprintState.lastSprintStart) {
        ps->sprintState.lastSprintStart =
            (int)((uint32_t)ps->sprintState.lastSprintStart +
                  (uint32_t)offsettime);
      }
      if (ps->sprintState.lastSprintEnd) {
        ps->sprintState.lastSprintEnd =
            (int)((uint32_t)ps->sprintState.lastSprintEnd +
                  (uint32_t)offsettime);
      }
#endif
      for (i = 0; i < 0x1F && ps->hud.archival[i].type; ++i) {
        if (ps->hud.archival[i].time) {
          ps->hud.archival[i].time += offsettime;
        }
        if (ps->hud.archival[i].fadeStartTime) {
          ps->hud.archival[i].fadeStartTime += offsettime;
          assertx(ps->hud.archival[i].fadeStartTime <= svs.time, "%i, %i",
                  ps->hud.archival[i].fadeStartTime, svs.time);
        }
        if (ps->hud.archival[i].scaleStartTime) {
          ps->hud.archival[i].scaleStartTime += offsettime;
        }
        if (ps->hud.archival[i].moveStartTime) {
          ps->hud.archival[i].moveStartTime += offsettime;
        }
      }
      ps->deltaTime += offsettime;
    }
    return 1;
  }
  if (!ps) {
    ps = &backupPs;
  }
  if (*pArchiveTime <= 0 && SV_GetCurrentClientInfo(clientNum, ps, cs)) {
#ifdef CODOL_SERVER
    /* Live follow: the state came straight from that client, so does the
     * magnitude. */
    CODOL_PlayerStateExtFetchFromClient(ext, clientNum);
#endif
    *health = ps->stats[0];
    *otherFlags = ps->otherFlags;
    if (origin) {
      VectorCopy(ps->origin, origin);
    }
    return 1;
  }
  return 0;
}

#if defined(CODOL_DEBUG_BUILD) && defined(CODOL_SERVER)
void CODOL_DebugDump319Snap_f(void) {
  const char *out_dir;
  char path[512], mapname[64];
  float center[3] = {0.0f, 0.0f, 0.0f};
  const cvar_t *mc = Cvar_FindVar("codol_qaMapCenter");
  const char *cs16;
  static uint8_t msg_buf[131072];
  static codol_319_entity_t ents319[CODOL_319_MAX_ENTITIES];
  static codol_319_actor_t actors319[32];
  static unsigned char actor_ok[CODOL_319_MAX_ENTITIES * 2 + 8];
  static codol_319_animcmd_t anims319[CODOL_ACTOR_ANIM_SNAPSHOT_LIMIT];
  codol_qa_client_t clients[CODOL_QA_MAX_CLIENTS];
  codol_qa_playerstate_t placement;
  snapshotEntityNumbers_t eNums;
  codol_319_snapshot_t snap;
  msg_t msg;
  vec3_t view_origin;
  int view_client = 0, have_ps = 0, have_center = 0, slot, k, j;
  size_t n319 = 0, na319 = 0, nanim319 = 0, nclients = 0;
  size_t bytes_base = 0, bytes_full = 0;
  FILE *f;

  if (Cmd_Argc() < 2) {
    Com_Printf(CON_CHANNEL_SERVER, "Usage: codol_dump_319_snap <out_dir>\n");
    return;
  }
  out_dir = Cmd_Argv(1);
  CODOL_RefreshServerMapConfigstrings();
  CODOL_RefreshServerAssetNames();
  cs16 = (mc && mc->string && *mc->string)
             ? mc->string
             : CODOL_GetEffectiveConfigstring(
                   CODOL_ServerConfigstrings(),
                   CODOL_ServerInheritedConfigstrings(), 16);
  if (cs16 && *cs16 &&
      sscanf(cs16, "%f %f %f", &center[0], &center[1], &center[2]) == 3) {
    have_center = 1;
  } else {
    Com_PrintWarning(
        CON_CHANNEL_SERVER,
        "codol_dump_319_snap: CS_MAP_CENTER (slot 16) is empty; emitting 0 "
        "entities and 0 actors (matching live SV_WriteQAProbeMessage -- mode "
        "missing setMapCenter?)\n");
  }
  VectorCopy(center, view_origin);
  memset(&placement, 0, sizeof(placement));

  /* Pick first active client/bot if available for live playerState + PVS origin
   */
  for (slot = 0; slot < sv_maxclients->integer && slot < CODOL_QA_MAX_CLIENTS;
       ++slot) {
    client_t *other = &svs.clients[slot];
    if (svsHeader.clients[slot].state < CS_ACTIVE)
      continue;
    if (!have_ps && other->gentity && other->gentity->client) {
      const playerState_t *ps = &other->gentity->client->ps;
      view_client = slot;
      VectorCopy(ps->origin, view_origin);
      placement.command_time = (uint32_t)ps->commandTime;
      placement.client_num = (uint32_t)ps->clientNum;
      VectorCopy(ps->origin, placement.origin);
      VectorCopy(ps->velocity, placement.velocity);
      placement.yaw = ps->viewangles[1];
      placement.pitch = ps->viewangles[0];
      placement.stats_mask = 0x7u;
      placement.stats[0] = (int16_t)ps->stats[0];
      placement.stats[1] = (int16_t)ps->stats[1];
      placement.stats[2] = (int16_t)ps->stats[2];
      CODOL_DmzFillPlayerStats(ps->clientNum, ps, placement.stats,
                               &placement.stats_mask);
      CODOL_SurvivalFillWalletStats(ps->clientNum, placement.stats,
                                    &placement.stats_mask);
      have_ps = 1;
    }
    memset(&clients[nclients], 0, sizeof(clients[nclients]));
    clients[nclients].slot = slot;
    clients[nclients].team =
        (other->gentity && other->gentity->client)
            ? (uint32_t)other->gentity->client->sess.cs.team
            : 1u;
    clients[nclients].char_type = 1;
    ++nclients;
  }

  if (have_center) {
    codol_actor_state_t canon[32];
    unsigned canon_n = 0, ai;
    memset(actor_ok, 0, sizeof(actor_ok));
    if (CODOL_ProduceActorStates(canon, 32, &canon_n)) {
      for (ai = 0; ai < canon_n && na319 < 32; ++ai) {
        codol_319_actor_t rec;
        if (!SV_319BuildActor(&canon[ai], &rec))
          continue;
        actors319[na319++] = rec;
        if (rec.field[20] < sizeof(actor_ok))
          actor_ok[rec.field[20]] = 1;
      }
    }
    memset(&eNums, 0, sizeof(eNums));
    SV_AddEntitiesVisibleFromPoint(view_origin, view_client, &eNums);
    qa_viewed_client = view_client;
    for (k = 0; k < eNums.numSnapshotEntities && n319 < CODOL_319_MAX_ENTITIES;
         ++k) {
      const entityState_t *es = &SV_GentityNum(eNums.snapshotEntities[k])->s;
      codol_319_entity_t entry;
      if (es->number < 0 || es->number >= 2047)
        continue;
      if (have_ps && es->eType == ET_PLAYER && es->number == view_client)
        continue;
      if (!SV_319BuildEntity(es, (unsigned)view_client, &entry,
                             (uint32_t)svs.time, view_client, 0))
        continue;
      if (entry.etype == 19 && !actor_ok[entry.number])
        continue; /* actor entity without composition record */
      for (j = (int)n319; j > 0 && ents319[j - 1].number > entry.number; --j)
        ents319[j] = ents319[j - 1];
      ents319[j] = entry;
      ++n319;
    }
  }

  /* 1. Baseline snapshot */
  memset(&msg, 0, sizeof(msg));
  msg.data = msg_buf;
  msg.maxsize = sizeof(msg_buf);
  memset(&snap, 0, sizeof(snap));
  snap.reliable_ack = 0;
  snap.server_time = (uint32_t)svs.time;
  snap.snap_flags = 8;
  if (!CODOL_Write319Snapshot(&msg, &snap)) {
    Com_Printf(CON_CHANNEL_SERVER, "codol_dump_319_snap: baseline failed: %s\n",
               CODOL_319SnapshotFailure());
    return;
  }
  bytes_base = (size_t)msg.cursize;
  snprintf(path, sizeof(path), "%s/live_baseline.bin", out_dir);
  f = fopen(path, "wb");
  if (f) {
    fwrite(msg.data, 1, bytes_base, f);
    fclose(f);
  }

  /* 2. Full live snapshot */
  memset(&msg, 0, sizeof(msg));
  msg.data = msg_buf;
  msg.maxsize = sizeof(msg_buf);
  memset(&snap, 0, sizeof(snap));
  snap.reliable_ack = 1;
  snap.server_time = (uint32_t)svs.time;
  snap.snap_flags = 0;
  snap.ps = have_ps ? &placement : NULL;
  snap.clients = clients;
  snap.nclients = nclients;
  snap.center = have_center ? center : NULL;
  snap.entities = have_center ? ents319 : NULL;
  snap.nentities = have_center ? n319 : 0;
  snap.actors = have_center ? actors319 : NULL;
  snap.nactors = have_center ? na319 : 0;
  snap.anims = have_center ? anims319 : NULL;
  snap.nanims = have_center ? nanim319 : 0;
  if (!CODOL_Write319Snapshot(&msg, &snap)) {
    Com_Printf(CON_CHANNEL_SERVER, "codol_dump_319_snap: full failed: %s\n",
               CODOL_319SnapshotFailure());
    return;
  }
  bytes_full = (size_t)msg.cursize;
  snprintf(path, sizeof(path), "%s/live_full.bin", out_dir);
  f = fopen(path, "wb");
  if (f) {
    fwrite(msg.data, 1, bytes_full, f);
    fclose(f);
  }

  Cvar_VariableStringBuffer("mapname", mapname, sizeof(mapname));
  snprintf(path, sizeof(path), "%s/live_meta.json", out_dir);
  f = fopen(path, "wb");
  if (f) {
    fprintf(f,
            "{\"map\":\"%s\",\"have_center\":%d,\"center\":[%.6f,%.6f,%.6f],"
            "\"server_time\":%u,\"nentities\":%u,\"nactors\":%u,\"nanims\":%u,"
            "\"nclients\":%u,\"bytes_baseline\":%u,\"bytes_full\":%u}\n",
            mapname, have_center, center[0], center[1], center[2],
            (unsigned)svs.time, (unsigned)n319, (unsigned)na319,
            (unsigned)nanim319, (unsigned)nclients, (unsigned)bytes_base,
            (unsigned)bytes_full);
    fclose(f);
  }
  Com_Printf(CON_CHANNEL_SERVER,
             "codol_dump_319_snap: wrote %s (map=%s have_center=%d ents=%u "
             "actors=%u clients=%u base=%uB full=%uB)\n",
             out_dir, mapname, have_center, (unsigned)n319, (unsigned)na319,
             (unsigned)nclients, (unsigned)bytes_base, (unsigned)bytes_full);
}
#endif
