/* CoDOL DMZ script entity methods. The 3.19 client draws its safe-zone disc
 * from EV_COMPASS_DISC_COLOR / EV_COMPASS_DISC_RADIUS / EV_COMPASS_DISC_DELETE
 * on an entity whose wire field +132 names the entity whose origin is the
 * circle centre. The anchors are model-less script models kept in every
 * snapshot through svFlags bit 8 (the same broadcast bit PlaySound uses).
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "scr_vm_functions.h"
#include "server.h"
#include "g_public.h"
#include "codol_events.h"
#include "codol_configstrings.h"
#include "codol_sv_state.h"
#include "codol_script_dmz.h"
#include <math.h>
#include <stdio.h>
#include <string.h>

extern void __cdecl G_AddEvent(gentity_t *ent, int event, int eventParm);

static gentity_t *dmz_entity(scr_entref_t ref)
{
    if(ref.classnum || ref.entnum<0 || ref.entnum>=MAX_GENTITIES) {
        Scr_ObjectError("Not an entity");
        return NULL;
    }
    return &g_entities[ref.entnum];
}

void CODOL_Scr_DmzSetBroadcast(scr_entref_t ref)
{
    gentity_t *ent=dmz_entity(ref);
    if(!ent) return;
    /* SV_AddEntitiesVisibleFromPoint and the cached (killcam) collector send
     * any entity with svFlags & 0x18 to every client; bit 8 is the bit the
     * retained PlaySound temp-entity producer uses. Clearing NOCLIENT is
     * required because it is tested before the broadcast bit. */
    ent->r.svFlags=(byte)((ent->r.svFlags|0x08)&~SVF_NOCLIENT);
    if(!ent->r.linked) SV_LinkEntity(ent);
}

static void dmz_publish_compass_target(gentity_t *ent)
{
    /* The event consumer reads the anchor's own entity number from wire
     * field +132 as the disc centre. sv_snapshot.c copies this field onto the
     * wire state when any of the three DMZ compass events is queued. */
    ent->s.otherEntityNum=ent->s.number;
}

void CODOL_Scr_DmzSetCompassDisc(scr_entref_t ref)
{
    gentity_t *ent=dmz_entity(ref);
    int type,units;
    float radius;
    if(!ent) return;
    if(Scr_GetNumParam()!=2) {
        Scr_Error("Usage: codol_dmzsetcompassdisc( <type>, <radius> )");
        return;
    }
    type=Scr_GetInt(0);
    radius=Scr_GetFloat(1);
    if(type<0) type=0;
    if(type>15) type=15;
    if(!isfinite(radius) || radius<=0.0f) units=0;
    else {
        double q=(double)radius/16.0;
        units=(int)(q+0.5);
        if(units<0) units=0;
        if(units>4095) units=4095;
    }
    dmz_publish_compass_target(ent);
    G_AddEvent(ent,CODOL_EV_COMPASS_DISC_COLOR,type);
    G_AddEvent(ent,CODOL_EV_COMPASS_DISC_RADIUS,units);
}

void CODOL_Scr_DmzClearCompassDisc(scr_entref_t ref)
{
    gentity_t *ent=dmz_entity(ref);
    if(!ent) return;
    dmz_publish_compass_target(ent);
    G_AddEvent(ent,CODOL_EV_COMPASS_DISC_DELETE,0);
}

void CODOL_Scr_DmzSetSunLight(void)
{
    unsigned argc = Scr_GetNumParam();
    char value[160];
    int len = 0;
    codol_configstrings_t *bank = CODOL_ServerConfigstrings();
    const char *old;
    int i;

    if (argc == 0) {
        value[0] = '\0';
    } else if (argc == 3) {
        float r = Scr_GetFloat(0), g = Scr_GetFloat(1), b = Scr_GetFloat(2);
        if (!isfinite(r) || !isfinite(g) || !isfinite(b)) {
            Scr_Error("codol_dmzsetsunlight RGB must be finite");
            return;
        }
        len = snprintf(value, sizeof(value), "%g %g %g", (double)r, (double)g, (double)b);
    } else if (argc == 7) {
        float r0 = Scr_GetFloat(0), g0 = Scr_GetFloat(1), b0 = Scr_GetFloat(2);
        float r1 = Scr_GetFloat(3), g1 = Scr_GetFloat(4), b1 = Scr_GetFloat(5);
        float sec = Scr_GetFloat(6);
        int dur_ms, start_ms, end_ms;
        if (!isfinite(r0) || !isfinite(g0) || !isfinite(b0) ||
            !isfinite(r1) || !isfinite(g1) || !isfinite(b1) ||
            !isfinite(sec) || sec < 0.0f) {
            Scr_Error("codol_dmzsetsunlight arguments must be finite with duration >= 0");
            return;
        }
        dur_ms = (int)((double)sec * 1000.0 + 0.5);
        start_ms = level.time;
        end_ms = start_ms + dur_ms;
        len = snprintf(value, sizeof(value), "%g %g %g %g %g %g %d %d",
                       (double)r0, (double)g0, (double)b0,
                       (double)r1, (double)g1, (double)b1,
                       start_ms, end_ms);
    } else {
        Scr_Error("Usage: codol_dmzsetsunlight([r, g, b[, r1, g1, b1, durationSec]])");
        return;
    }

    if (len < 0 || (size_t)len >= sizeof(value)) {
        Scr_Error("codol_dmzsetsunlight payload too long");
        return;
    }
    if (!bank) return;
    old = CODOL_GetConfigstring(bank, CODOL_CS_SUN_LIGHT);
    if (old && !strcmp(old, value)) return;
    if (!CODOL_SetConfigstring(bank, CODOL_CS_SUN_LIGHT, value)) {
        Scr_Error("Could not store sun light configstring");
        return;
    }
    if (!sv_maxclients) return;
    for (i = 0; i < sv_maxclients->integer; ++i) {
        if (svs.clients[i].state >= CS_PRIMED && svs.clients[i].gamestateSent)
            SV_SendServerCommandNoLoss(&svs.clients[i], "d %u %s", CODOL_CS_SUN_LIGHT, value);
    }
}

void CODOL_Scr_DmzSetGasTint(scr_entref_t ref)
{
    unsigned argc = Scr_GetNumParam();
    int active, dur_ms = 3000;
    char cmd[32];

    if (ref.classnum || ref.entnum >= MAX_CLIENTS ||
        (int)ref.entnum >= level.maxclients || !g_entities[ref.entnum].client) {
        Scr_ObjectError("codol_dmzsetgastint requires a player entity");
        return;
    }
    if (argc < 1 || argc > 2) {
        Scr_Error("Usage: <player> codol_dmzsetgastint( <active>[, <durationMs>] )");
        return;
    }
    active = Scr_GetInt(0) ? 1 : 0;
    if (argc == 2) {
        dur_ms = Scr_GetInt(1);
        if (dur_ms < 0) dur_ms = 0;
    }
    snprintf(cmd, sizeof(cmd), "T %d %d", active, dur_ms);
    SV_GameSendServerCommand((int)ref.entnum, 1, cmd);
}
