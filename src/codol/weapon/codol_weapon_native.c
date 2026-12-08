#include "codol_weapon_native.h"
#include "codol_qa_weapon_native.h"
#include <math.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
/* Retained loader writes ADS reciprocals at 7f8/7fc; Bullet_Fire reads
 * damage ranges 808/80c. Arrays of pointers to accuracy-graph pairs contain
 * two pointers each, not four floats; preserve that distinction in ABI work. */
_Static_assert(offsetof(struct WeaponDef,fOOPosAnimLength)==0x7f8,"native ADS rate offsets");
_Static_assert(offsetof(struct WeaponDef,fMaxDamageRange)==0x808,"native maximum damage range offset");
_Static_assert(offsetof(struct WeaponDef,fMinDamageRange)==0x80c,"native minimum damage range offset");
_Static_assert(offsetof(struct WeaponDef,playerAnimType)==0x128,"native body animation type offset");
void CODOL_FreeNativeWeaponCore(codol_native_weapon_core_t *out)
{
    if(!out) return;
    CODOL_FreeNativeWeaponGraphs(&out->graphs);
    memset(out,0,sizeof(*out));
}
/* First failure site of the current core build; reset by the engine loader. */
static int wn_fail_line;
static int wn_fail(int line) { if(!wn_fail_line) wn_fail_line=line; return 0; }
int CODOL_NativeWeaponCoreFailureLine(void) { return wn_fail_line; }
void CODOL_ResetNativeWeaponCoreFailure(void) { wn_fail_line=0; }
static int bind_weapon_registration_strings(const codol_weapon_tail_t *tail,codol_native_weapon_core_t *out)
{
    static const unsigned offsets[]={0xb78,0xb88,0x9fc,0xa00,0xa24};
    const codol_weapon_dependency_t *entries[5]={0}; const char *names[5]; unsigned i,j;
    if(tail->count>64) return wn_fail(__LINE__);
    /* alpha0022/alt_weapons.py: C1 registrar 0x41f4b0 resolves +b78;
     * 0x41f510 separately resolves +b88. Serialized indices +b7c/+b8c
     * belong to the client registry and must never become native indices. */
    for(i=0;i<tail->count;++i) {
        const codol_weapon_dependency_t *entry=tail->entries+i;
        for(j=0;j<5;++j) if(entry->offset==offsets[j]) {
            if(entries[j]) return wn_fail(__LINE__);
            entries[j]=entry;
        }
    }
    for(i=0;i<5;++i) {
        if(!entries[i] || entries[i]->kind!=CODOL_WEAPON_DEP_STRING) return wn_fail(__LINE__);
        names[i]=entries[i]->name ? entries[i]->name : "";
    }
    /* Retained BG_GetWeaponIndexForName dereferences szAltWeaponName[0].
     * A resolved null string denotes no companion, so provide an empty string. */
    out->definition.szAltWeaponName=names[0]; out->partner_weapon_name=names[1];
    /* C1 G_RegisterWeapon 0x529abf/0x529aee reads +9fc/+a00, then
     * registers hints into +a04/+a08. Native G_RegisterWeapon has the same
     * string dereferences at +7dc/+7e0. Hint indices are runtime-owned. */
    out->definition.szUseHintString=names[2]; out->definition.dropHintString=names[3];
    /* C1 535c10 identifies itself through the GetWeaponScriptMods error at
     * c55b80. Its successful path reads +a24 at 535c88 and calls Scr_AddString.
     * Preserve this CoDOL extension separately from the native script field. */
    out->script_mods=names[4];
    return 1;
}
static void bind_resolved_weapon_models(const XModel *const models[11],struct WeaponDef *out);
/* QA/3.19 definitions: every scalar comes from CODOL_ApplyQANativeWeaponScalars (QA/3.19 offsets by meaning);
 * pointer roles use the shared binding helpers through views keyed by role (codol_qa_weapon_native.h). */
int CODOL_BuildNativeQAWeaponCore(const codol_qa_weapon_views_t *views,const XModel *const models[11],
    const codol_weapon_hide_tag_handles_t *tags,codol_native_weapon_core_t *out)
{
    codol_native_weapon_core_t result={0}; codol_qa_weapon_extras_t ext; struct WeaponDef *d=&result.definition;
    const uint8_t *qa; unsigned i;
    if(!views || !models || !tags || !out || !views->source.asset.data ||
       views->source.asset.size<CODOL_QA_WEAPON_SIZE || !views->source.strings[0] || !*views->source.strings[0])
        return wn_fail(__LINE__);
    qa=views->source.asset.data;
    if(!CODOL_ApplyQANativeWeaponScalars(qa,views->source.asset.size,d,&ext)) return wn_fail(__LINE__);
    /* QA's leading strings: +0 internal name, +4 the localized display string (SF_WEAPON_*_NAME), +8 the
     * internal name again; 1.1.1.13 keeps its display string at +8. */
    d->szInternalName=views->source.strings[0];
    d->szDisplayName=views->source.strings[1] ? views->source.strings[1] : "";
    if(!bind_weapon_registration_strings(&views->tail,&result) ||
       !CODOL_ApplyNativeWeaponAnimationNames(&views->animations,d) ||
       !CODOL_ApplyNativeWeaponAmmoNames(&views->ammo,views->source.strings[0],d) ||
       !CODOL_BindNativeWeaponGraphs(&views->tail,d,&result.graphs)) {
        CODOL_FreeNativeWeaponCore(&result); return wn_fail(__LINE__);
    }
    bind_resolved_weapon_models(models,d);
    result.qa_source=1;
    result.qa_damage_curve=ext.damage_curve;
    memcpy(result.qa_animation_names,views->qa_animation_names,sizeof(result.qa_animation_names));
    /* QA's melee class (12) has no 1.1.1.13 class name; the class query reports none for it. */
    result.source_weapon_class=ext.qa_class;
    result.bomb.type=ext.qa_type; result.bomb.guidance=(uint32_t)d->guidedMissileType;
    memcpy(&result.bomb.lifetime,qa+0x904,4); memcpy(&result.bomb.acceleration,qa+0x908,4);
    memcpy(&result.bomb.curvature,qa+0x90c,4); memcpy(&result.bomb.destabilization,qa+0xbe4,4);
    memcpy(&result.bomb.destabilization_distance,qa+0xbec,4);
    result.timings=ext.timings; result.bounce=ext.bounce;
    result.shield_damage_multiplier=ext.shield_damage_multiplier;
    memcpy(result.zoom_fov,ext.zoom_fov,sizeof(result.zoom_fov));
    result.inherits_perks=ext.inherits_perks; result.lock_warning_gate=ext.lock_warning_gate;
    result.dual_wield=ext.dual_wield; result.riot_shield=ext.qa_type==3; result.ads_reload=ext.ads_reload;
    result.dual_mag=ext.dual_mag; result.detonate_trigger=ext.detonate_trigger; result.hold_pin=ext.hold_pin;
    result.requires_ground=ext.requires_ground; result.offhand_cancel=ext.offhand_cancel;
    result.unlimited_ammo=qa[0x6a0]!=0;
    result.thermal_scope=ext.thermal_scope; result.hpbt=ext.hpbt; result.gps=ext.gps; result.id_lock=ext.id_lock;
    /* Missile stickiness: QA +0x928 is C1's +0x7c8 mode (1 all: crossbow_mp and its explosive bolt; 5 flesh: the
     * ballistic knife blade; 0 frag and the non-explosive crossbow) and byte +0xd8d C1's +0xbde stick-to-player
     * (set on those same sticky weapons, clear on frag). The silencer byte is not identified yet; it stays zero. */
    {
        uint32_t mode=(uint32_t)qa[0x928]|(uint32_t)qa[0x929]<<8|(uint32_t)qa[0x92a]<<16|(uint32_t)qa[0x92b]<<24;
        if(mode<=CODOL_STICK_FLESH && qa[0xd8d]<=1) {
            result.missile_stickiness.mode=(codol_missile_stickiness_mode_t)mode;
            result.missile_stickiness.stick_to_player_or_actor=qa[0xd8d];
        }
    }
    /* QA +0xd30 rides in the tail under C1's +0xb84 key, a string slot the 1.1.1.13 engine never reads */
    for(i=0;i<views->tail.count;++i)
        if(views->tail.entries[i].offset==0xb84 && views->tail.entries[i].kind==CODOL_WEAPON_DEP_STRING &&
           views->tail.entries[i].name && *views->tail.entries[i].name)
            result.qa_bolt_weapon=views->tail.entries[i].name;
    result.animations=views->animations; result.hide_tags=*tags;
    memcpy(result.source_models,models,sizeof(result.source_models));
    for(i=0;i<4;++i) result.source_strings[i]=views->source.strings[i];
    CODOL_FreeNativeWeaponCore(out); *out=result; return 1;
}
void CODOL_FreeNativeWeaponGraphs(codol_native_weapon_graphs_t *owner)
{
    unsigned i;
    if(!owner) return;
    for(i=0;i<4;++i) free(owner->points[i]);
    memset(owner,0,sizeof(*owner));
}
int CODOL_BindNativeWeaponGraphs(const codol_weapon_tail_t *source,struct WeaponDef *out,codol_native_weapon_graphs_t *owner)
{
    static const unsigned offsets[]={0x9a0,0x9a4,0x9a8,0x9ac,0xbb4,0xbb8};
    const codol_weapon_dependency_t *entries[6]={0};
    codol_native_weapon_graphs_t result={0}; unsigned i,j,k;
    if(!source || !out || !owner || source->count>64) return wn_fail(__LINE__);
    for(i=0;i<source->count;++i) for(j=0;j<6;++j) if(source->entries[i].offset==offsets[j]) {
        if(entries[j]) return wn_fail(__LINE__);
        entries[j]=source->entries+i;
    }
    for(i=0;i<6;++i) if(!entries[i] || entries[i]->kind!=(i<2 ? CODOL_WEAPON_DEP_STRING : CODOL_WEAPON_DEP_POINTS)) return wn_fail(__LINE__);
    for(i=0;i<4;++i) {
        const codol_weapon_dependency_t *entry=entries[i+2];
        if(entry->point_count>65535 || (entry->point_count && !entry->points)) goto fail;
        if(!entry->point_count) continue;
        result.points[i]=malloc((size_t)entry->point_count*sizeof(*result.points[i]));
        if(!result.points[i]) goto fail;
        for(j=0;j<entry->point_count;++j) for(k=0;k<2;++k) {
            const uint8_t *p=entry->points+8*j+4*k;
            uint32_t bits=(uint32_t)p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24;
            float value; memcpy(&value,&bits,4); if(!isfinite(value)) goto fail;
            result.points[i][j][k]=value;
        }
    }
    for(i=0;i<2;++i) {
        out->accuracyGraphName[i]=entries[i]->name;
        out->accuracyGraphKnots[i]=result.points[i];
        out->originalAccuracyGraphKnots[i]=result.points[i+2];
        out->accuracyGraphKnotCount[i]=(int)entries[i+2]->point_count;
        out->originalAccuracyGraphKnotCount[i]=(int)entries[i+4]->point_count;
    }
    CODOL_FreeNativeWeaponGraphs(owner); *owner=result; return 1;
fail:
    CODOL_FreeNativeWeaponGraphs(&result); return wn_fail(__LINE__);
}
int CODOL_ApplyNativeWeaponAnimationNames(const codol_weapon_animations_t *source,struct WeaponDef *out)
{
    /* C1 dispatcher 0x47be58 maps animation IDs to NAME slots based at +0x7c.
     * Roles follow the measured state transitions in alpha0022 weapon_fsm.py.
     * Native slots come from IW3 weaponDefFields, szXAnims at +0x50.
     * CoDOL alternate/dual/dive names remain in the complete source view. */
    static const unsigned char slots[][2]={
        {1,1},{2,2},             /* idle, empty idle */
        {3,3},{4,4},{5,5},       /* fire, hold fire, last shot */
        {34,28},{35,29},         /* ADS fire and ADS last shot */
        {6,6},{36,30},           /* hip and ADS rechamber */
        {7,7},{8,8},             /* melee and melee charge; C1 0x47b9dd/0x47b9f0 */
        {9,9},{11,10},{14,12},   /* reload, empty reload, reload end */
        {13,11},{16,14},{19,16}, /* reload start, first raise, alternate raise */
        {31,25},                /* detonate: anim 32 -> slot 31 at 0x47bc1a */
        {18,15},{15,13},{20,17}, /* drop, raise, alternate drop */
        {22,19},{21,18},         /* quick drop, quick raise */
        {24,21},{23,20},         /* empty drop, empty raise */
        {25,22},{26,23},{27,24}  /* sprint in, loop, out */
    };
    unsigned i;
    if (!source || !out) return wn_fail(__LINE__);
    for (i=0;i<sizeof(slots)/sizeof(slots[0]);++i)
        out->szXAnims[slots[i][1]]=source->names[slots[i][0]];
    return 1;
}
static void bind_resolved_weapon_models(const XModel *const models[11],struct WeaponDef *out)
{
    unsigned i;
    /* C1 hand fallback 0x47d268; indexed view read 0x47c994; indexed world
     * reads 0x45c90b/0x5357db. G_RegisterWeapon 0x529b1d..0x529b78
     * iterates TWO world models; +24/+30/+38 are registered separately.
     * Replay's eleven consecutive pointers are not one world-model array. */
    out->handXModel=(XModel *)models[0];
    memset(out->gunXModel,0,sizeof(out->gunXModel));
    memset(out->worldModel,0,sizeof(out->worldModel));
    for (i=0;i<2;++i) out->gunXModel[i]=(XModel *)models[1+i];
    for (i=0;i<2;++i) out->worldModel[i]=(XModel *)models[3+i];
    /* alpha0022/docs/weapon_fix.md's measured model roles: +24 magazine,
     * +2c view knife, +30 world knife. Additional references stay in core. */
    out->worldClipModel=(XModel *)models[5];
    out->knifeModel=(XModel *)models[7];
    out->worldKnifeModel=(XModel *)models[8];
}
int CODOL_ApplyNativeWeaponAmmoNames(const codol_weapon_ammo_names_t *source,const char *internal_name,struct WeaponDef *out)
{
    if(!source || !internal_name || !*internal_name || !out) return wn_fail(__LINE__);
    out->szAmmoName=source->ammo && *source->ammo ? source->ammo : internal_name;
    out->szClipName=source->clip && *source->clip ? source->clip : internal_name;
    /* C1 0x41f310 compares +0x57c, leaving the shared-cap index -1 for an
     * empty name. Registration itself remains the engine's responsibility. */
    out->szSharedAmmoCapName=source->shared_cap ? source->shared_cap : "";
    return 1;
}
