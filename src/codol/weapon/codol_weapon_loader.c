/* Native mounted 3.19/QA weapon loader; no serialized pointers reach the engine. */
#include "codol_weapon_native.h"
#include "codol_qa_weapon_native.h"
#include "codol_xmodel_native.h"
#include "codol_xanim_native.h"
#include "codol_effects_native.h"
#include "codol_sound_native.h"
#include <string.h>
/* WeaponDef +7b8 (role-keyed) is the projectile explosion effect. The retained
 * G_ExplodeMissile keeps a persistent smoke entity only when kind 5 has one,
 * so leaving it null silently drops smoke grenade persistence. Tabun is kind 5
 * with no effect. A missing effect degrades to null, like the muzzle flashes:
 * it is cosmetic. */
static const FxEffectDef *load_explosion_effect(const char *weapon,const codol_weapon_tail_t *tail)
{
    const FxEffectDef *effect=NULL; unsigned i;
    for(i=0;i<tail->count;++i) {
        const codol_weapon_dependency_t *entry=tail->entries+i;
        if(entry->offset!=0x7b8 || entry->kind!=CODOL_WEAPON_DEP_ASSET || !entry->name || !*entry->name) continue;
        if(CODOL_LoadEngineNativeEffect(entry->name,&effect)!=1 || !effect) {
            Com_PrintWarning(CON_CHANNEL_SYSTEM,
                "CoDOL weapon %s: explosion effect '%s' did not resolve in any mounted zone (%s)\n",
                weapon ? weapon : "?",entry->name,CODOL_NativeEffectFailureDetail());
            effect=NULL;
            /* A smoke grenade without an effect leaves no smoke at all (see above). A themed smoke whose own effect
             * is in no mounted zone (props/christmas_smoke_grenade) uses the standard grenade's, so it still smokes. */
            if(strstr(entry->name,"smoke") && CODOL_LoadEngineNativeEffect("props/american_smoke_grenade_mp",&effect)==1 && effect)
                Com_Printf(CON_CHANNEL_SYSTEM,"CoDOL weapon %s: using props/american_smoke_grenade_mp for '%s'\n",
                    weapon ? weapon : "?",entry->name);
            else
                effect=NULL;
        }
        break;
    }
    return effect;
}
/* Dependency tail of a mounted 3.19/QA weapon in role keys. */
int CODOL_LoadWeaponTail(const char *name,codol_weapon_tail_t *out)
{
    static codol_qa_mounted_weapon_t qa; static codol_qa_weapon_views_t views;
    int status;
    if(!name || !out) return -1;
    status=CODOL_LoadMountedQAWeapon(name,&qa);
    if(status<0) return -1;
    if(status==1) {
        if(!CODOL_QAWeaponViews(&qa,&views)) return -1;
        *out=views.tail; return 1;
    }
    return 0;
}
int CODOL_RegisterMountedWeaponKeys(codol_weapon_registry_t *registry,unsigned wire,const char *name)
{
    /* 3.19/QA definition: ammo/clip names from its views; the two registry bytes by the flag-byte map
     * (docs/qa_weapon_server_fields.tsv): C1 +bbc -> QA +d6a, C1 +560 (unlimited ammo) -> QA +6a0. */
    static codol_qa_mounted_weapon_t qa; static codol_qa_weapon_views_t views;
    int status;
    if(!registry || !name || !*name || name[0]=='*') return 0;
    status=CODOL_LoadMountedQAWeapon(name,&qa);
    if(status!=1) return 0;
    if(!CODOL_QAWeaponViews(&qa,&views) || !qa.strings[0] || strcmp(name,qa.strings[0])) return 0;
    return CODOL_RegisterWeaponKeys(registry,wire,name,views.ammo.ammo,views.ammo.clip,
        qa.asset.data[0xd6a],qa.asset.data[0x6a0],-1);
}

/* Last failure site of CODOL_LoadEngineWeaponCore, for the engine error path.
 * A pure module: no console output, only a retrievable reason. */
static int core_fail_line;
static int core_fail(int line) { core_fail_line=line; return -1; }
int CODOL_EngineWeaponCoreFailureLine(void) { return core_fail_line; }
/* QA/3.19 definition (QA/3.19 zone): native dependency resolution fed from the role-keyed
 * views of codol_qa_weapon_native.c. Cosmetic effects degrade to null. */
static int load_qa_core(const char *name,const codol_qa_mounted_weapon_t *source,codol_native_weapon_core_t *out)
{
    static codol_qa_weapon_views_t views;
    const codol_weapon_hide_tag_handles_t *tags=NULL;
    const codol_weapon_sound_bindings_t *sounds=NULL;
    const XModel *models[11]={0},*projectile=NULL;
    const FxEffectDef *flashes[2]={0},*ejection[4]={0};
    const struct XAnimParts *parts[144]={0};
    static const codol_weapon_hide_tag_handles_t no_tags;
    unsigned i,j;
    int stand_in_world=0;
    if(!CODOL_QAWeaponViews(source,&views)) return core_fail(__LINE__);
    /* Models and animations resolve by name, so names mounted zones define (tag_origin, the knives) use
     * those. A QA-only model or animation the native builders cannot read yet degrades to null with a warning: the
     * client renders the weapon from its own definition, and gameplay reads only the definition's scalars.
     * A missing model stands in as tag_origin (what plain gun definitions carry): G_GivePlayerWeapon
     * refuses a gun whose gunXModel is null, which left a QA-only crossbow secondary unowned. */
    for(i=1;i<11;++i) if(views.models[i].name &&
        (CODOL_LoadEnginePhysicsXModel(views.models[i].name,&models[i])!=1 || !models[i])) {
        if(CODOL_LoadEnginePhysicsXModel("tag_origin",&models[i])!=1) models[i]=NULL;
        if(i==3) stand_in_world=1;
        Com_PrintWarning(CON_CHANNEL_SYSTEM,"CoDOL QA weapon %s: model slot %u '%s' not loaded; %s\n",
            name,i,views.models[i].name,models[i] ? "using tag_origin" : "left empty");
    }
    for(i=0;i<144;++i) if(views.animations.names[i] && *views.animations.names[i] &&
        (CODOL_LoadEngineNativeXAnim(views.animations.names[i],&parts[i])!=1 || !parts[i])) {
        Com_PrintWarning(CON_CHANNEL_SYSTEM,"CoDOL QA weapon %s: animation '%s' not loaded; left empty\n",
            name,views.animations.names[i]);
        parts[i]=NULL;
    }
    if(CODOL_LoadEngineWeaponHideTags(name,&tags)!=1) return core_fail(__LINE__);
    /* GetWeaponHideTags names parts of the real world model; on the tag_origin stand-in script HidePart throws
     * (_weapons.gsc stow_on_back), which ended the weapon_change watcher. The client hides its own parts. */
    if(stand_in_world) tags=&no_tags;
    /* A QA-only projectile model (crossbow bolt) degrades the same way: G_RegisterWeapon skips a null +0x584
     * and the client draws the missile from its own definition. */
    for(i=0;i<views.tail.count;++i) if(views.tail.entries[i].offset==0x7b0 && views.tail.entries[i].name &&
        (CODOL_LoadEnginePhysicsXModel(views.tail.entries[i].name,&projectile)!=1 || !projectile)) {
        Com_PrintWarning(CON_CHANNEL_SYSTEM,"CoDOL QA weapon %s: projectile model '%s' not loaded; left empty\n",
            name,views.tail.entries[i].name);
        projectile=NULL;
    }
    for(i=0;i<2;++i) if(views.effects.names[i] &&
        (CODOL_LoadEngineNativeEffect(views.effects.names[i],&flashes[i])!=1 || !flashes[i])) {
        Com_PrintWarning(CON_CHANNEL_SYSTEM,"CoDOL weapon %s: %s muzzle flash '%s' did not resolve (%s)\n",
            name,i ? "world" : "view",views.effects.names[i],CODOL_NativeEffectFailureDetail());
        flashes[i]=NULL;
    }
    for(i=0;i<4;++i) for(j=0;j<14;++j) if(views.visuals.entries[j].offset==0x440+4*i && views.visuals.entries[j].name &&
        (CODOL_LoadEngineNativeEffect(views.visuals.entries[j].name,&ejection[i])!=1 || !ejection[i])) {
        Com_PrintWarning(CON_CHANNEL_SYSTEM,"CoDOL weapon %s: shell eject '%s' did not resolve\n",
            name,views.visuals.entries[j].name);
        ejection[i]=NULL;
    }
    if(CODOL_LoadEngineWeaponSounds(name,&views.sounds,&views.tail,&sounds)!=1 || !sounds) return core_fail(__LINE__);
    if(!CODOL_BuildNativeQAWeaponCore(&views,models,tags,out)) return core_fail(__LINE__);
    out->definition.projectileModel=(XModel *)projectile;
    out->definition.projExplosionEffect=(struct FxEffectDef *)load_explosion_effect(name,&views.tail);
    out->definition.viewFlashEffect=(FxEffectDef *)flashes[0];
    out->definition.worldFlashEffect=(FxEffectDef *)flashes[1];
    out->definition.viewShellEjectEffect=(FxEffectDef *)ejection[0];
    out->definition.worldShellEjectEffect=(FxEffectDef *)ejection[1];
    out->definition.viewLastShotEjectEffect=(FxEffectDef *)ejection[2];
    out->definition.worldLastShotEjectEffect=(FxEffectDef *)ejection[3];
    if(!CODOL_ApplyNativeWeaponSounds(sounds,&out->definition)) {
        CODOL_FreeNativeWeaponCore(out); return core_fail(__LINE__);
    }
    memcpy(out->animation_parts,parts,sizeof(parts)); return 1;
}
int CODOL_LoadEngineWeaponCore(const char *name,codol_native_weapon_core_t *out)
{
    static codol_qa_mounted_weapon_t qa_source;
    int qa_status;
    CODOL_ResetNativeWeaponCoreFailure();
    if(!name || !*name || !out) return core_fail(__LINE__);
    qa_status=CODOL_LoadMountedQAWeapon(name,&qa_source);
    if(qa_status<0) return core_fail(__LINE__);
    if(qa_status==1) return load_qa_core(name,&qa_source,out);
    return 0;
}
