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
#include "codol_script_dmz.h"
#include <math.h>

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
