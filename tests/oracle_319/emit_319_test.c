/* Standalone 32-bit C harness that invokes the real CODOL_Write319Snapshot
 * encoder across baseline, full, 155-actor-anim, and delta scenarios and
 * writes raw wire payloads to disk for verification by oracle_319.py.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_319_snapshot.h"
#include "codol_319_entities.h"
#include "codol_qa_playerstate.h"
#include "codol_player_arrays.h"
#include "codol_glass_world.h"
#include "codol_319_csmap.h"
#include "cvar.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Minimal stubs for standalone link */
static cvar_t stub_actor_anims_cvar;

cvar_t *Cvar_FindVar(const char *var_name)
{
    if (var_name && strcmp(var_name, "codol_319ActorAnims") == 0) {
        stub_actor_anims_cvar.name = "codol_319ActorAnims";
        stub_actor_anims_cvar.integer = 1;
        return &stub_actor_anims_cvar;
    }
    return NULL;
}

static int g_stub_glass_active = 0;
int CODOL_GlassWorldEnsureMap(void) { return g_stub_glass_active; }
int CODOL_GlassWorldCapture(codol_glass_wire_piece_t *out, unsigned max, unsigned *count)
{
    if (!g_stub_glass_active || !out || max < 16) {
        if (count) *count = 0;
        return 0;
    }
    memset(out, 0, 16 * sizeof(*out));
    out[7].state = 2;
    out[7].direction = 42;
    out[7].impact_x = 12;
    out[7].impact_y = 34;
    if (count) *count = 16;
    return 1;
}
int CODOL_319SendWeaponAnims(void) { return 1; }
int CODOL_319TraceWeaponAnims(void) { return 0; }
void CODOL_319Trace(const char *fmt, ...) { (void)fmt; }
const char *CODOL_319ArmsName(void) { return "none"; }
int CODOL_319ArmsModel(void) { return 0; }
const char *CODOL_319WeaponName(unsigned w) { (void)w; return NULL; }
int CODOL_319AnimSlot(const char *w, const char *c) { (void)w; (void)c; return -1; }
static unsigned g_stub_cli_alt = 0;
int CODOL_319ComposedFirst(void) { return 1224; }
const char *CODOL_319ComposedText(unsigned i)
{
    if (i == (1367u - 1224u)) return "*scarsslava_mp";
    return "";
}
unsigned CODOL_319ServerAltToClient(int client, unsigned server_alt)
{
    (void)client;
    return (server_alt == 1368u) ? g_stub_cli_alt : 0u;
}

void CODOL_319CharacterLook(int slot, unsigned *op, uint32_t mask[12], int *gender)
{
    (void)slot;
    if (op) *op = 1001u;
    if (mask) { memset(mask, 0, 12 * sizeof(uint32_t)); mask[0] = 0x5u; }
    if (gender) *gender = 0;
}

unsigned CODOL_ClientActionSlotHelp(unsigned slot)
{
    return (slot == 0) ? 4u : 0u;
}

int CODOL_319ClientCard(int slot, unsigned v[CODOL_319_CARD_VALUES])
{
    if (slot != 0) return 0;
    v[0] = 55; v[1] = 3; v[2] = 12; v[3] = 24; v[4] = 8; v[5] = 4; v[6] = 2;
    return 1;
}

unsigned CODOL_PlayerWorldWeaponEntity(unsigned slot, unsigned hand)
{
    if (slot == 0 && hand == 0) return 100u;
    return 0u;
}

static uint32_t f2u(float f)
{
    uint32_t u;
    memcpy(&u, &f, 4);
    return u;
}

static void write_file(const char *dir, const char *name, const void *buf, size_t len)
{
    char path[512];
    FILE *f;
    snprintf(path, sizeof(path), "%s/%s", dir, name);
    f = fopen(path, "wb");
    if (!f) { fprintf(stderr, "cannot open %s\n", path); exit(1); }
    fwrite(buf, 1, len, f);
    fclose(f);
}

static void set_ent_field(codol_319_entity_t *e, unsigned offset, uint32_t val)
{
    int idx = CODOL_319EntityFieldAt(e->etype, offset);
    if (idx < 0) {
        fprintf(stderr, "missing field offset %u for etype %u\n", offset, e->etype);
        exit(1);
    }
    e->field[idx] = val;
}

int main(int argc, char **argv)
{
    const char *out_dir = argc > 1 ? argv[1] : ".";
    static uint8_t buf[65536];
    msg_t msg;
    codol_319_snapshot_t snap;
    float center[3] = { 12.6501f, 460.6f, -14.0f }; /* mp_nuked center */
    codol_qa_playerstate_t ps;
    codol_player_array_updates_t arrays;
    codol_hud_state_t hud;
    codol_qa_client_t clients[2];
    codol_319_actor_t actors[4];
    codol_319_entity_t ents1[4], ents2[4];
    codol_319_animcmd_t anims[155];
    codol_qa_bincmd_t cmds[1];
    unsigned i;

    /* 1. Baseline empty snapshot (snap_flags = 8) */
    memset(&msg, 0, sizeof(msg));
    msg.data = buf; msg.maxsize = sizeof(buf);
    memset(&snap, 0, sizeof(snap));
    snap.reliable_ack = 1;
    snap.server_time = 10000;
    snap.snap_flags = 8;
    if (!CODOL_Write319Snapshot(&msg, &snap)) {
        fprintf(stderr, "baseline failed: %s\n", CODOL_319SnapshotFailure());
        return 1;
    }
    write_file(out_dir, "baseline.bin", msg.data, (size_t)msg.cursize);

    /* Common PS + arrays + HUD */
    memset(&ps, 0, sizeof(ps));
    ps.command_time = 10050;
    ps.client_num = 0;
    ps.origin[0] = 100.5f; ps.origin[1] = 500.25f; ps.origin[2] = 16.0f;
    ps.velocity[0] = 190.0f; ps.velocity[1] = -20.0f; ps.velocity[2] = 0.0f;
    ps.yaw = 90.0f; ps.pitch = -5.0f;
    ps.stats_mask = 0x7u;
    ps.stats[0] = 100; ps.stats[1] = 0; ps.stats[2] = 100;
    memset(&arrays, 0, sizeof(arrays));
    arrays.clip_mask = 1u;
    arrays.clip_index[0] = 42;
    arrays.clip_presence[0] = 1u;
    arrays.clip_ammo[0][0] = 30;
    arrays.weapons_mask = 1u;
    arrays.weapon_index_mask = 1u;
    arrays.weapon_index[0] = 42;
    arrays.weapon_flags[0] = 0x1u;
    arrays.reserve_mask = 1u;
    arrays.reserve_type[0] = 42;
    arrays.reserve_ammo[0] = 120;
    ps.arrays = &arrays;
    memset(&hud, 0, sizeof(hud));
    hud.count[1] = 1;
    hud.elements[1][0].field[3] = 4; /* image -> +1 = 5 in 3.19 */
    hud.elements[1][0].field[1] = f2u(240.0f);
    hud.elements[1][0].field[2] = f2u(320.0f);
    /* Objective 0: care package icon 271 (compass_objpoint_ammo_friendly) with no entity (2047) */
    hud.objectives[0].state = 1;
    hud.objectives[0].field[0] = f2u(128.0f);
    hud.objectives[0].field[1] = f2u(512.0f);
    hud.objectives[0].field[2] = f2u(24.0f);
    hud.objectives[0].field[3] = 271u;
    hud.objectives[0].field[4] = 2047u;
    ps.hud = &hud;

    /* Clients */
    memset(clients, 0, sizeof(clients));
    clients[0].slot = 0; clients[0].team = 1; clients[0].char_type = 1;
    clients[0].abilities = 1;
    clients[0].ability_values[0] = 1.5f;
    clients[0].ability_values[1] = 1.5f;
    clients[0].ability_values[2] = 0.5f;
    clients[1].slot = 3; clients[1].team = 2; clients[1].char_type = 1;

    /* Actors (exercise FFA team=0 + owner=0, axis team=1 + owner=5, default allies + unowned, FFA team=0 + owner=3) */
    {
        static const uint32_t teams[4] = { 0u, 1u, 2u, 0u };
        static const uint32_t owners[4] = { 0u, 5u, 0xFFFFFFFFu, 3u };
        for (i = 0; i < 4; ++i) {
            actors[i].number = i;
            memcpy(actors[i].field, CODOL_319ActorDefault(), sizeof(actors[i].field));
            actors[i].field[8] = 0x200u + i;
            actors[i].field[20] = 10u + i;
            actors[i].field[21] = teams[i];
            actors[i].field[22] = owners[i];
        }
    }

    /* Entities */
    memset(ents1, 0, sizeof(ents1));
    ents1[0].number = 0; ents1[0].etype = 1; ents1[0].server_time = 10100;
    set_ent_field(&ents1[0], 24, f2u(100.0f));
    set_ent_field(&ents1[0], 28, f2u(500.0f));
    set_ent_field(&ents1[0], 32, f2u(16.0f));
    set_ent_field(&ents1[0], CODOL_319_ES_WEAPON, 42u);

    ents1[1].number = 10; ents1[1].etype = 16; ents1[1].server_time = 10100; /* actor entity */
    set_ent_field(&ents1[1], 24, f2u(200.0f));
    set_ent_field(&ents1[1], 28, f2u(520.0f));
    set_ent_field(&ents1[1], 32, f2u(0.0f));

    ents1[2].number = 100; ents1[2].etype = 6; ents1[2].server_time = 10100; /* script_mover world gun */
    set_ent_field(&ents1[2], 24, f2u(102.0f));
    set_ent_field(&ents1[2], 28, f2u(500.0f));
    set_ent_field(&ents1[2], 32, f2u(56.0f));
    set_ent_field(&ents1[2], 104, 42u);
    set_ent_field(&ents1[2], 236, 1u | (253u << 16));

    ents1[3].number = 200; ents1[3].etype = CODOL_319_ET_EVENTS + 2; ents1[3].server_time = 10100;
    set_ent_field(&ents1[3], 24, f2u(110.0f));
    set_ent_field(&ents1[3], 28, f2u(510.0f));
    set_ent_field(&ents1[3], 32, f2u(16.0f));
    set_ent_field(&ents1[3], CODOL_319_ES_EVENT_PARM, 5u);

    memset(cmds, 0, sizeof(cmds));
    cmds[0].seq = 1;
    cmds[0].text = "c \"hello 319\"";

    /* 2. Full basic snapshot */
    memset(&msg, 0, sizeof(msg));
    msg.data = buf; msg.maxsize = sizeof(buf);
    memset(&snap, 0, sizeof(snap));
    snap.reliable_ack = 2;
    snap.server_time = 10100;
    snap.snap_flags = 0;
    snap.cmds = cmds; snap.ncmds = 1;
    snap.ps = &ps;
    snap.clients = clients; snap.nclients = 2;
    snap.center = center;
    snap.entities = ents1; snap.nentities = 4;
    snap.actors = actors; snap.nactors = 4;
    if (!CODOL_Write319Snapshot(&msg, &snap)) {
        fprintf(stderr, "full_basic failed: %s\n", CODOL_319SnapshotFailure());
        return 1;
    }
    write_file(out_dir, "full_basic.bin", msg.data, (size_t)msg.cursize);

    /* 3. Full snapshot with 155 actor animation commands (all 6 types!) */
    for (i = 0; i < 155; ++i) {
        memset(&anims[i], 0, sizeof(anims[i]));
        anims[i].type = (uint8_t)((i % 6u) + 1u);
        anims[i].entity = (uint16_t)(10u + (i % 4u));
        anims[i].time = (i % 5u == 0) ? (10150u - 400u) : (10150u - (i % 200u));
        anims[i].id = (uint16_t)(1u + (i % 80u));
        anims[i].id2 = (uint16_t)(1u + ((i + 7u) % 80u));
        anims[i].arg2 = (anims[i].type >= 3 && anims[i].type <= 5) ? (uint8_t)(i % 4u) : 0u;
        anims[i].goal_weight = (i % 3u == 0) ? 1.0f : ((i % 3u == 1) ? 0.5f : 2.25f);
        anims[i].playback_rate = (i % 4u == 0) ? 1.0f : ((i % 4u == 1) ? 1.5f : 3.0f);
        anims[i].blend = (i % 5u == 0) ? 0.2f : ((i % 5u == 1) ? 0.1f : ((i % 5u == 2) ? 0.4f : 0.9f));
        anims[i].fraction = (float)(i % 31u) / 31.0f;
    }
    memset(&msg, 0, sizeof(msg));
    msg.data = buf; msg.maxsize = sizeof(buf);
    snap.reliable_ack = 3;
    snap.server_time = 10150;
    static codol_319_client_wire_t old_clients_wire[32], cur_clients_wire[32];
    uint32_t old_client_mask = 0, cur_client_mask = 0;
    snap.cmds = NULL; snap.ncmds = 0;
    snap.anims = anims; snap.nanims = 155;
    snap.cur_clients_out = old_clients_wire;
    snap.cur_client_mask_out = &old_client_mask;
    if (!CODOL_Write319Snapshot(&msg, &snap)) {
        fprintf(stderr, "full_anims_155 failed: %s\n", CODOL_319SnapshotFailure());
        return 1;
    }
    write_file(out_dir, "full_anims_155.bin", msg.data, (size_t)msg.cursize);

    /* 4. Delta snapshot (delta_num = 1 against full_anims_155) */
    memcpy(ents2, ents1, sizeof(ents1));
    ents2[0].server_time = 10200;
    set_ent_field(&ents2[0], 24, f2u(115.0f));
    set_ent_field(&ents2[0], 28, f2u(505.0f));
    /* remove entity 200 (ents1[3]) by sending only 3 entities */
    memset(&msg, 0, sizeof(msg));
    msg.data = buf; msg.maxsize = sizeof(buf);
    memset(&snap, 0, sizeof(snap));
    snap.reliable_ack = 4;
    snap.server_time = 10200;
    snap.delta_num = 1;
    snap.ps = &ps;
    snap.center = center;
    snap.entities = ents2; snap.nentities = 3;
    snap.old = ents1; snap.old_n = 4;
    snap.actors = actors; snap.nactors = 4;
    if (!CODOL_Write319Snapshot(&msg, &snap)) {
        fprintf(stderr, "delta_1 failed: %s\n", CODOL_319SnapshotFailure());
        return 1;
    }
    write_file(out_dir, "delta_1.bin", msg.data, (size_t)msg.cursize);

    /* 4b. Delta snapshot with client delta (slot 0 team 1->2, ability floats 1.5->+0.0 / 1.5->2.25 / 0.5->-0.0,
     * slot 3 removed, slot 5 added) + real sparse glass right after clients */
    {
        codol_qa_client_t clients2[2];
        uint32_t neg_zero_bits = 0x80000000u;
        float neg_zero = 0.0f;
        memcpy(&neg_zero, &neg_zero_bits, 4);
        memset(clients2, 0, sizeof(clients2));
        clients2[0] = clients[0];
        clients2[0].team = 2;
        clients2[0].ability_values[0] = 0.0f;
        clients2[0].ability_values[1] = 2.25f;
        clients2[0].ability_values[2] = neg_zero;
        clients2[1].slot = 5;
        clients2[1].team = 1;
        clients2[1].char_type = 1;
        g_stub_glass_active = 1;
        memset(&msg, 0, sizeof(msg));
        msg.data = buf; msg.maxsize = sizeof(buf);
        memset(&snap, 0, sizeof(snap));
        snap.reliable_ack = 5;
        snap.server_time = 10233;
        snap.delta_num = 2;
        snap.ps = &ps;
        snap.center = center;
        snap.entities = ents2; snap.nentities = 3;
        snap.old = ents1; snap.old_n = 4;
        snap.clients = clients2; snap.nclients = 2;
        snap.old_clients = old_clients_wire;
        snap.old_client_mask = old_client_mask;
        snap.cur_clients_out = cur_clients_wire;
        snap.cur_client_mask_out = &cur_client_mask;
        snap.actors = actors; snap.nactors = 4;
        if (!CODOL_Write319Snapshot(&msg, &snap)) {
            fprintf(stderr, "delta_clients failed: %s\n", CODOL_319SnapshotFailure());
            return 1;
        }
        g_stub_glass_active = 0;
        if (CODOL_319EntitiesSkipped() != 0) {
            fprintf(stderr, "delta_clients unexpected skipped=%u\n", CODOL_319EntitiesSkipped());
            return 1;
        }
        write_file(out_dir, "delta_clients.bin", msg.data, (size_t)msg.cursize);
    }

    /* 5. Composed alt-fire snapshot matrix: unrecorded parent-valid (!ct[0]),
     * remapped Match 2+ client_alt (fields 39 & 40), and orphan empty slot. */
    {
        static uint8_t weap319_buf[0x4000];
        uint32_t w_val, w2_val;
        int32_t k0, k1, c0, c1, r0;
        memset(&ps, 0, sizeof(ps));
        memset(weap319_buf, 0, sizeof(weap319_buf));
        ps.command_time = 10250;
        ps.client_num = 0;
        ps.weapon = 1367u;
        w_val = 1368u;
        w2_val = 1367u;
        k0 = 1367;
        k1 = 1368;
        c0 = 30;
        c1 = 1367;
        r0 = 180;
        memcpy(weap319_buf + 756, &k0, 4);
        memcpy(weap319_buf + 760, &k1, 4);
        weap319_buf[816] = 1;
        memcpy(weap319_buf + 1016, &w_val, 4);
        memcpy(weap319_buf + 1020, &w2_val, 4);
        memcpy(weap319_buf + 1052, &k0, 4);
        memcpy(weap319_buf + 1056, &r0, 4);
        memcpy(weap319_buf + 1172, &c1, 4);
        memcpy(weap319_buf + 1176, &c0, 4);
        ps.weap319 = weap319_buf;
        ps.arrays = &arrays;
        memset(&arrays, 0, sizeof(arrays));

        /* 5a. cli_alt == 0, parent 1367 valid -> preserves 1368 in weapons[1] */
        g_stub_cli_alt = 0u;
        memset(&msg, 0, sizeof(msg));
        msg.data = buf; msg.maxsize = sizeof(buf);
        memset(&snap, 0, sizeof(snap));
        snap.reliable_ack = 5;
        snap.server_time = 10250;
        snap.ps = &ps;
        snap.center = center;
        if (!CODOL_Write319Snapshot(&msg, &snap)) {
            fprintf(stderr, "composed_alt_same failed: %s\n", CODOL_319SnapshotFailure());
            return 1;
        }
        write_file(out_dir, "composed_alt_same.bin", msg.data, (size_t)msg.cursize);

        /* 5b. cli_alt == 1412, field 39 & field 40 both 1368 -> translated to 1412 */
        g_stub_cli_alt = 1412u;
        w2_val = 1368u;
        memcpy(weap319_buf + 1020, &w2_val, 4);
        memset(&msg, 0, sizeof(msg));
        msg.data = buf; msg.maxsize = sizeof(buf);
        snap.reliable_ack = 6;
        snap.server_time = 10300;
        if (!CODOL_Write319Snapshot(&msg, &snap)) {
            fprintf(stderr, "composed_alt_remap failed: %s\n", CODOL_319SnapshotFailure());
            return 1;
        }
        write_file(out_dir, "composed_alt_remap.bin", msg.data, (size_t)msg.cursize);

        /* 5c. orphan !ct[0] slot 1370 with empty parent 1369 -> omitted */
        g_stub_cli_alt = 0u;
        ps.weapon = 42u;
        w_val = 42u; w2_val = 0u;
        k0 = 42; k1 = 1370;
        memcpy(weap319_buf + 756, &k0, 4);
        memcpy(weap319_buf + 760, &k1, 4);
        memcpy(weap319_buf + 1016, &w_val, 4);
        memcpy(weap319_buf + 1020, &w2_val, 4);
        memset(&msg, 0, sizeof(msg));
        msg.data = buf; msg.maxsize = sizeof(buf);
        snap.reliable_ack = 7;
        snap.server_time = 10350;
        if (!CODOL_Write319Snapshot(&msg, &snap)) {
            fprintf(stderr, "composed_alt_orphan failed: %s\n", CODOL_319SnapshotFailure());
            return 1;
        }
        write_file(out_dir, "composed_alt_orphan.bin", msg.data, (size_t)msg.cursize);
    }

    /* 6. Zarena 7-slot skill wire block (pre-objective gate 1 @ ps+14560..14615) */
    memset(&msg, 0, sizeof(msg));
    msg.data = buf; msg.maxsize = sizeof(buf);
    memset(&snap, 0, sizeof(snap));
    snap.reliable_ack = 8;
    snap.server_time = 10400;
    snap.ps = &ps;
    snap.center = center;
    snap.zarena_skills[0] = 101;
    snap.zarena_skills[2] = 204;
    snap.zarena_skills[6] = 307;
    if (!CODOL_Write319Snapshot(&msg, &snap)) {
        fprintf(stderr, "zarena_skills failed: %s\n", CODOL_319SnapshotFailure());
        return 1;
    }
    write_file(out_dir, "zarena_skills.bin", msg.data, (size_t)msg.cursize);

    /* 7. Actor entity carrying 18-bit packed EV_PLAY_FX_ON_TAG (113) +
     * EV_STOP_FX_ON_TAG (115): bits 0..8 = fx319 (22), bits 9..16 = bone (47). */
    {
        codol_319_entity_t fx_ent;
        uint32_t packed = (22u & 0x1FFu) | ((47u & 0xFFu) << 9);
        memset(&fx_ent, 0, sizeof(fx_ent));
        fx_ent.number = 50;
        fx_ent.etype = 19; /* actor */
        fx_ent.server_time = 10450;
        set_ent_field(&fx_ent, 24, f2u(120.0f));
        set_ent_field(&fx_ent, 28, f2u(510.0f));
        set_ent_field(&fx_ent, 32, f2u(64.0f));
        set_ent_field(&fx_ent, 180, 2u); /* eventSequence */
        set_ent_field(&fx_ent, CODOL_319_ES_EVENT0, 113u);
        fx_ent.event_param[0] = packed;
        set_ent_field(&fx_ent, CODOL_319_ES_EVENT0 + 8, 115u);
        fx_ent.event_param[1] = packed;
        memset(&msg, 0, sizeof(msg));
        msg.data = buf; msg.maxsize = sizeof(buf);
        memset(&snap, 0, sizeof(snap));
        snap.reliable_ack = 9;
        snap.server_time = 10450;
        snap.ps = &ps;
        snap.center = center;
        snap.entities = &fx_ent; snap.nentities = 1;
        if (!CODOL_Write319Snapshot(&msg, &snap)) {
            fprintf(stderr, "fx_on_tag failed: %s\n", CODOL_319SnapshotFailure());
            return 1;
        }
        write_file(out_dir, "fx_on_tag.bin", msg.data, (size_t)msg.cursize);
    }

    /* 8. Actor corpse (eType 21): full + delta exercising +88 (slot|tree<<8|body<<16),
     * TR_RAGDOLL (10) at +12/+48, and codec -56 attachment pairs at +108/+112. */
    {
        codol_319_entity_t corpse_full, corpse_delta;
        memset(&corpse_full, 0, sizeof(corpse_full));
        corpse_full.number = 51;
        corpse_full.etype = 21;
        corpse_full.server_time = 10500;
        set_ent_field(&corpse_full, 12, 10u);  /* pos.trType = TR_RAGDOLL */
        set_ent_field(&corpse_full, 48, 10u);  /* apos.trType = TR_RAGDOLL */
        set_ent_field(&corpse_full, 24, f2u(135.0f));
        set_ent_field(&corpse_full, 28, f2u(505.0f));
        set_ent_field(&corpse_full, 32, f2u(16.0f));
        set_ent_field(&corpse_full, 88, 3u | (2u << 8) | (412u << 16));
        set_ent_field(&corpse_full, 108, 517u | (621u << 16));
        set_ent_field(&corpse_full, 112, 703u | (0u << 16));
        memset(&msg, 0, sizeof(msg));
        msg.data = buf; msg.maxsize = sizeof(buf);
        memset(&snap, 0, sizeof(snap));
        snap.reliable_ack = 10;
        snap.server_time = 10500;
        snap.ps = &ps;
        snap.center = center;
        snap.entities = &corpse_full; snap.nentities = 1;
        if (!CODOL_Write319Snapshot(&msg, &snap)) {
            fprintf(stderr, "actor_corpse failed: %s\n", CODOL_319SnapshotFailure());
            return 1;
        }
        write_file(out_dir, "actor_corpse.bin", msg.data, (size_t)msg.cursize);

        corpse_delta = corpse_full;
        corpse_delta.server_time = 10550;
        set_ent_field(&corpse_delta, 108, 517u | (644u << 16)); /* hi changed, lo unchanged */
        set_ent_field(&corpse_delta, 112, 0u | (719u << 16));   /* lo cleared, hi set */
        memset(&msg, 0, sizeof(msg));
        msg.data = buf; msg.maxsize = sizeof(buf);
        memset(&snap, 0, sizeof(snap));
        snap.reliable_ack = 11;
        snap.server_time = 10550;
        snap.delta_num = 1;
        snap.ps = &ps;
        snap.center = center;
        snap.entities = &corpse_delta; snap.nentities = 1;
        snap.old = &corpse_full; snap.old_n = 1;
        if (!CODOL_Write319Snapshot(&msg, &snap)) {
            fprintf(stderr, "actor_corpse_delta failed: %s\n", CODOL_319SnapshotFailure());
            return 1;
        }
        write_file(out_dir, "actor_corpse_delta.bin", msg.data, (size_t)msg.cursize);
    }

    /* 9. Direct native 3.19 playerState fields: 62-slot hand0/hand1 weapAnim,
     * float->fangle meleeChargeYaw (+1388), all 5 action slots, kill_counter (192),
     * spread_override (193/194), high 3.19 fields (219/231/241/245), and hint2 (82/104/106). */
    {
        static uint8_t wbuf[0x4000];
        codol_qa_playerstate_t nps;
        uint32_t anim0 = 55u | (3u << 10), anim1 = 61u | (2u << 10);
        uint32_t f241 = 17u, f245 = 999u, mtime = 10600u, mdist = 64u;
        float myaw = 90.0f;
        memset(&nps, 0, sizeof(nps));
        memset(wbuf, 0, sizeof(wbuf));
        nps.command_time = 10600;
        nps.client_num = 2;
        nps.predicted = 1;
        nps.ground_entity = CODOL_QA_ENTITY_WORLD;
        nps.move_speed_scale = 1.0f;
        nps.other_flags = 0x1000u;
        nps.weapon = 42u;
        nps.kill_counter = 1337u;
        nps.spread_override = 19u;
        nps.spread_override_state = 2u;
        nps.radar_packed = 0x25u;
        nps.shellshock_duration = 1500u;
        nps.action_slot_type[0] = 1; nps.action_slot_weapon[0] = 101;
        nps.action_slot_type[1] = 2; nps.action_slot_weapon[1] = 202;
        nps.action_slot_type[2] = 3; nps.action_slot_weapon[2] = 303;
        nps.action_slot_type[3] = 1; nps.action_slot_weapon[3] = 404;
        nps.action_slot_type[4] = 2; nps.action_slot_weapon[4] = 505;
        memcpy(wbuf + 700, &anim0, 4);
        memcpy(wbuf + 728, &anim1, 4);
        memcpy(wbuf + 1016, &nps.weapon, 4);
        wbuf[1048] = 1;
        memcpy(wbuf + 1352, &f241, 4);
        memcpy(wbuf + 1356, &f245, 4);
        memcpy(wbuf + 1388, &myaw, 4);
        memcpy(wbuf + 1392, &mdist, 4);
        memcpy(wbuf + 1396, &mtime, 4);
        nps.weap319 = wbuf;
        memset(&msg, 0, sizeof(msg));
        msg.data = buf; msg.maxsize = sizeof(buf);
        memset(&snap, 0, sizeof(snap));
        snap.reliable_ack = 12;
        snap.server_time = 10600;
        snap.ps = &nps;
        snap.center = center;
        if (!CODOL_Write319Snapshot(&msg, &snap)) {
            fprintf(stderr, "native_ps_319 failed: %s\n", CODOL_319SnapshotFailure());
            return 1;
        }
        write_file(out_dir, "native_ps_319.bin", msg.data, (size_t)msg.cursize);
    }

    printf("emit_319_test: emitted 12 snapshots cleanly\n");
    return 0;
}
