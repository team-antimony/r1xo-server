/* Native mounted weapon composition; no serialized pointers reach the engine. */
#include "codol_weapon_native.h"
#include "codol_qa_weapon_native.h"
#include "codol_xmodel_native.h"
#include "codol_xanim_native.h"
#include "codol_effects_native.h"
#include "codol_sound_native.h"
#include <string.h>
/* Resolve an adjusted asset name through its native provider. The old source
 * bytes may be absent after a rename, so the name and slot type are authoritative. */
static int load_image_effect(const char *name,const FxEffectDef **out)
{
    if(!name) { *out=NULL; return 1; }
    return *name && CODOL_LoadEngineNativeEffect(name,out)==1 && *out;
}
/* C1 WeaponDef +7b8 is the projectile explosion effect. The retained
 * G_ExplodeMissile keeps a persistent smoke entity only when kind 5 has one
 * (C1 52ef3b..52ef4f makes the same test), so leaving it null silently drops
 * smoke grenade persistence. Tabun is kind 5 with no effect, as in C1. A
 * missing effect degrades to null, like the muzzle flashes: it is cosmetic. */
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
int CODOL_LoadEngineWeaponCoreFromImage(const codol_weapon_source_image_t *image,
    codol_weapon_hide_tag_handles_t *owned_tags,codol_weapon_sound_bindings_t *owned_sounds,
    codol_native_weapon_core_t *out)
{
    codol_weapon_animations_t animations; codol_weapon_effects_t effects;
    codol_weapon_visuals_t visuals; codol_weapon_tail_t tail;
    codol_weapon_sounds_t sound_names; codol_weapon_hide_tags_t tag_names;
    codol_weapon_sound_bindings_t sounds; codol_weapon_hide_tag_handles_t tags={{0}};
    codol_native_weapon_core_t result={0};
    const XModel *models[11]={0},*projectile=NULL;
    const struct XAnimParts *parts[144]={0};
    const FxEffectDef *flashes[2]={0},*ejection[4]={0};
    unsigned i,j,projectile_slots=0;
    if(!image || !owned_tags || !owned_sounds || !out ||
       CODOL_WeaponSourceAnimations(image,&animations)!=1 ||
       CODOL_WeaponSourceEffects(image,&effects)!=1 ||
       CODOL_WeaponSourceVisuals(image,&visuals)!=1 ||
       CODOL_WeaponSourceTail(image,&tail)!=1 ||
       CODOL_WeaponSourceSounds(image,&sound_names)!=1 ||
       CODOL_WeaponSourceHideTags(image,&tag_names)!=1) return -1;
    for(i=0;i<11;++i) {
        codol_weapon_model_t model; int status=CODOL_WeaponSourceModel(image,i,&model);
        if(status<0 || (status==1 &&
           (CODOL_LoadEnginePhysicsXModel(model.name,models+i)!=1 || !models[i]))) return -1;
    }
    for(i=0;i<144;++i) if(animations.names[i] && *animations.names[i])
        if(CODOL_LoadEngineNativeXAnim(animations.names[i],parts+i)!=1 || !parts[i]) return -1;
    for(i=0;i<2;++i) if(!load_image_effect(effects.names[i],flashes+i)) return -1;
    for(i=0;i<tail.count;++i) if(tail.entries[i].offset==0x7b0) {
        const codol_weapon_dependency_t *entry=tail.entries+i;
        if(++projectile_slots!=1 || entry->kind!=CODOL_WEAPON_DEP_ASSET || entry->asset.type!=4) return -1;
        if(entry->name && (!*entry->name ||
           CODOL_LoadEnginePhysicsXModel(entry->name,&projectile)!=1 || !projectile)) return -1;
    }
    if(projectile_slots!=1) return -1;
    for(i=0;i<4;++i) {
        const codol_weapon_dependency_t *entry=NULL;
        for(j=0;j<14;++j) if(visuals.entries[j].offset==0x440+4*i) {
            if(entry) return -1;
            entry=visuals.entries+j;
        }
        if(!entry || entry->kind!=CODOL_WEAPON_DEP_ASSET || entry->asset.type!=30 ||
           !load_image_effect(entry->name,ejection+i)) return -1;
    }
    if(CODOL_BuildNativeWeaponSoundBindings(&sound_names,&tail,&sounds)!=1 ||
       CODOL_AcquireEngineWeaponHideTags(&tag_names,&tags)!=1) return -1;
    if(!CODOL_BuildNativeWeaponCoreFromImage(image,models,&tags,&result) ||
       !CODOL_ApplyNativeWeaponSounds(&sounds,&result.definition)) {
        CODOL_FreeNativeWeaponCore(&result);
        CODOL_ReleaseEngineWeaponHideTags(&tags); return -1;
    }
    result.definition.projectileModel=(XModel *)projectile;
    result.definition.projExplosionEffect=(struct FxEffectDef *)load_explosion_effect(NULL,&tail);
    result.definition.viewFlashEffect=(FxEffectDef *)flashes[0];
    result.definition.worldFlashEffect=(FxEffectDef *)flashes[1];
    result.definition.viewShellEjectEffect=(FxEffectDef *)ejection[0];
    result.definition.worldShellEjectEffect=(FxEffectDef *)ejection[1];
    result.definition.viewLastShotEjectEffect=(FxEffectDef *)ejection[2];
    result.definition.worldLastShotEjectEffect=(FxEffectDef *)ejection[3];
    memcpy(result.animation_parts,parts,sizeof(parts));
    /* No pointer into the temporary bindings may escape. */
    if(result.definition.bounceSound) result.definition.bounceSound=owned_sounds->arrays[0];
    CODOL_FreeNativeWeaponCore(out);
    CODOL_ReleaseEngineWeaponHideTags(owned_tags);
    *owned_tags=tags; *owned_sounds=sounds; *out=result; return 1;
}
/* Dependency tail of a mounted weapon in 1.1.1.13 role keys, QA definitions included (their views carry it). */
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
    return CODOL_LoadMountedWeaponTail(name,out);
}
int CODOL_RegisterMountedWeaponKeys(codol_weapon_registry_t *registry,unsigned wire,const char *name)
{
    codol_mounted_weapon_t source; codol_weapon_ammo_names_t names;
    {
        /* QA definition: ammo/clip names from its views; the two registry bytes by the flag-byte map
         * (docs/qa_weapon_server_fields.tsv): C1 +bbc -> QA +d6a, C1 +560 (unlimited ammo) -> QA +6a0. */
        static codol_qa_mounted_weapon_t qa; static codol_qa_weapon_views_t views;
        int status=registry && name && *name && name[0]!='*' ? CODOL_LoadMountedQAWeapon(name,&qa) : 0;
        if(status<0) return 0;
        if(status==1) {
            if(!CODOL_QAWeaponViews(&qa,&views) || !qa.strings[0] || strcmp(name,qa.strings[0])) return 0;
            return CODOL_RegisterWeaponKeys(registry,wire,name,views.ammo.ammo,views.ammo.clip,
                qa.asset.data[0xd6a],qa.asset.data[0x6a0],-1);
        }
    }
    if(!registry || !name || !*name || name[0]=='*' ||
       CODOL_LoadMountedWeapon(name,&source)!=1 || !source.asset.data || source.asset.size<0xbfc ||
       !source.strings[0] || strcmp(name,source.strings[0]) ||
       CODOL_LoadMountedWeaponAmmoNames(name,&names)!=1) return 0;
    return CODOL_RegisterWeaponKeys(registry,wire,name,names.ammo,names.clip,
        source.asset.data[0xbbc],source.asset.data[0x560],-1);
}

static int load_projectile_model(const codol_mounted_weapon_t *source,
    const codol_weapon_tail_t *tail,const XModel **out)
{
    const codol_weapon_dependency_t *entry=NULL;
    const uint8_t *p; unsigned i; int present;
    if(!source->asset.data || source->asset.size<0xbfc || tail->count>64) return 0;
    for(i=0;i<tail->count;++i) if(tail->entries[i].offset==0x7b0) {
        if(entry) return 0;
        entry=tail->entries+i;
    }
    if(!entry || entry->kind!=CODOL_WEAPON_DEP_ASSET) return 0;
    p=source->asset.data+0x7b0; present=!!(p[0]|p[1]|p[2]|p[3]);
    if(!present) return !entry->name && !entry->asset.data && !entry->asset.size;
    if(!entry->name || !*entry->name || entry->asset.type!=4 ||
       !entry->asset.data || !entry->asset.size) return 0;
    /* alpha0022/docs/projectiles_fix.md: C1 missile renderer 443c0f
     * reads def+7b0. Retained G_RegisterWeapon uses projectileModel +584. */
    return CODOL_LoadEnginePhysicsXModel(entry->name,out)==1 && *out;
}

/* Last failure site of CODOL_LoadEngineWeaponCore, for the engine error path.
 * A pure module: no console output, only a retrievable reason. */
static int core_fail_line;
static int core_fail(int line) { core_fail_line=line; return -1; }
int CODOL_EngineWeaponCoreFailureLine(void) { return core_fail_line; }
/* QA 3.3.3.3 definition (QA zone): the same native dependency resolution as below, fed from the role-keyed
 * views of codol_qa_weapon_native.c. Cosmetic effects degrade to null as for 1.1.1.13 weapons. */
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
    /* Models and animations resolve by name, so names the 1.1.1.13 zones also define (tag_origin, the knives) use
     * those. A QA-only model or animation the native builders cannot read yet degrades to null with a warning: the
     * QA client renders the weapon from its own definition, and gameplay reads only the definition's scalars.
     * A missing model stands in as tag_origin (what QA's own plain gun definitions carry): G_GivePlayerWeapon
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
     * (_weapons.gsc stow_on_back), which ended the weapon_change watcher. The QA client hides its own parts. */
    if(stand_in_world) tags=&no_tags;
    /* A QA-only projectile model (crossbow bolt) degrades the same way: G_RegisterWeapon skips a null +0x584
     * and the QA client draws the missile from its own definition. */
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
    qa_status=name && out ? CODOL_LoadMountedQAWeapon(name,&qa_source) : -1;
    if(qa_status<0) return core_fail(__LINE__);
    if(qa_status==1) return load_qa_core(name,&qa_source,out);
    codol_mounted_weapon_t source;
    codol_weapon_animations_t animations;
    codol_weapon_ammo_names_t ammo;
    codol_weapon_tail_t tail;
    const codol_weapon_hide_tag_handles_t *tags=NULL;
    const XModel *models[11]={0}; unsigned i; int status;
    const XModel *projectile=NULL;
    codol_weapon_effects_t effects;
    const FxEffectDef *flashes[2]={0};
    codol_weapon_visuals_t visuals;
    const FxEffectDef *ejection[4]={0};
    codol_weapon_sounds_t sound_names;
    const codol_weapon_sound_bindings_t *sounds=NULL;
    const struct XAnimParts *parts[144]={0};
    if(!name || !*name || !out) return core_fail(__LINE__);
    status=CODOL_LoadMountedWeapon(name,&source); if(status!=1) return status<0 ? core_fail(__LINE__) : status;
    if(CODOL_LoadMountedWeaponAnimations(name,&animations)!=1 ||
       CODOL_LoadMountedWeaponAmmoNames(name,&ammo)!=1 ||
       CODOL_LoadMountedWeaponTail(name,&tail)!=1) return core_fail(__LINE__);
    for(i=0;i<11;++i) {
        codol_weapon_model_t model;
        status=CODOL_LoadMountedWeaponModel(name,i,&model);
        if(status<0) return core_fail(__LINE__);
        if(status==1 && CODOL_LoadEnginePhysicsXModel(model.name,&models[i])!=1) return core_fail(__LINE__);
    }
    for(i=0;i<144;++i) if(animations.names[i] && *animations.names[i]) {
        if(CODOL_LoadEngineNativeXAnim(animations.names[i],&parts[i])!=1 || !parts[i]) return core_fail(__LINE__);
    }
    /* Animation-name slot 7 is the melee (knife) viewmodel xanim, slot 8 the
     * melee charge, proved by the
     * shipped weaponattach records -- three of them write a literally *_melee
     * name to def+0x098. C1's name getter 0x45c500 returns def[0x7c+4*index]
     * raw and substitutes nothing, so an empty slot plays no animation, while
     * def+0x590 still lets the weapon melee and deal damage.
     *
     * MEASURED 2026-09-20: 22 of the 40 weapons the zm roster hands out ship
     * with that slot empty, among them coltanaconda_zm (".44 Magnum") and
     * m14ebr_zm -- the reported bug. It is a gap in the shipped definitions,
     * and the server has no channel to close it: no zone a zm match mounts
     * carries a weaponattach asset, so C1's composed-name override path is
     * unavailable. Name it once per weapon rather than leaving it to be
     * rediscovered from a player report, for the same reason d6b75caa names
     * the unresolvable muzzle flash below. */
    if(source.asset.size>=0xbfc) {
        const uint8_t *melee=source.asset.data+0x590;
        unsigned damage=(unsigned)melee[0]|(unsigned)melee[1]<<8|
                        (unsigned)melee[2]<<16|(unsigned)melee[3]<<24;
        if(damage && damage<=0x7fffffffu && (!animations.names[7] || !*animations.names[7]))
            Com_PrintWarning(CON_CHANNEL_SYSTEM,
                "CoDOL weapon %s: melee damage %u but animation slot 7 is empty; "
                "C1 plays no melee animation for it (shipped definition gap)\n",
                name,damage);
    }
    if(CODOL_LoadEngineWeaponHideTags(name,&tags)!=1) return core_fail(__LINE__);
    if(!load_projectile_model(&source,&tail,&projectile)) return core_fail(__LINE__);
    if(CODOL_LoadMountedWeaponEffects(name,&effects)!=1) return core_fail(__LINE__);
    for(i=0;i<2;++i) {
        const uint8_t *p=source.asset.data+0x35c+4*i;
        int present=!!(p[0]|p[1]|p[2]|p[3]);
        if(present!=!!effects.names[i] || (effects.names[i] && !*effects.names[i])) return core_fail(__LINE__);
        /* An unresolvable muzzle flash DEGRADES; it does not kill the server.
         * MEASURED 2026-09-20: the first zm boot to publish a full 131-slot
         * weapon window died here on m1911_zm -- "invalid or unsupported
         * data", with a line number and nothing else to go on.
         *
         * NULL is already a legal value for both of these fields: it is what
         * they hold when the definition declares no flash at all (the
         * `present` test above), and they are assigned straight into
         * definition.viewFlashEffect / worldFlashEffect. It also matches how
         * the rest of this server treats a missing dependency -- an absent
         * xmodel becomes 'void', an absent xanim becomes the null animation,
         * both with a warning -- and it matches C1, which does not refuse to
         * start a map over a cosmetic effect.
         *
         * The warning NAMES the weapon and the effect, because the bare line
         * number cost a boot cycle to interpret. If the named effect turns
         * out to ship in a mounted zone after all, that is a resolver bug
         * rather than missing content, and this is what will reveal it. */
        if(present && (CODOL_LoadEngineNativeEffect(effects.names[i],&flashes[i])!=1 || !flashes[i])) {
            Com_PrintWarning(CON_CHANNEL_SYSTEM,
                "CoDOL weapon %s: %s muzzle flash '%s' did not resolve in any mounted zone (%s); "
                "loading the weapon without it\n",
                name, i ? "world" : "view", effects.names[i],CODOL_NativeEffectFailureDetail());
            flashes[i]=NULL;
        }
    }
    if(CODOL_LoadMountedWeaponVisuals(name,&visuals)!=1) return core_fail(__LINE__);
    for(i=0;i<4;++i) {
        const codol_weapon_dependency_t *entry=NULL; unsigned j;
        const uint8_t *p=source.asset.data+0x440+4*i;
        int present=!!(p[0]|p[1]|p[2]|p[3]);
        for(j=0;j<14;++j) if(visuals.entries[j].offset==0x440+4*i) {
            if(entry) return core_fail(__LINE__);
            entry=visuals.entries+j;
        }
        if(!entry || entry->kind!=CODOL_WEAPON_DEP_ASSET) return core_fail(__LINE__);
        if(!present) {
            if(entry->name || entry->asset.data || entry->asset.size) return core_fail(__LINE__);
        } else if(!entry->name || !*entry->name || entry->asset.type!=30 ||
            !entry->asset.data || !entry->asset.size) return core_fail(__LINE__);
        else if(CODOL_LoadEngineNativeEffect(entry->name,&ejection[i])!=1 || !ejection[i]) {
            /* Shell ejection is cosmetic, like the muzzle flash above: degrade with a named warning instead of
             * killing the map. MEASURED 2026-11-18 on codoMP_319 zm (3.19 zones mounted above 1.1.1.13's):
             * coltanaconda_zm stopped here with only a line number. */
            Com_PrintWarning(CON_CHANNEL_SYSTEM,
                "CoDOL weapon %s: shell eject effect %u '%s' did not resolve in any mounted zone (%s); "
                "loading the weapon without it\n",name,i,entry->name,CODOL_NativeEffectFailureDetail());
            ejection[i]=NULL;
        }
    }
    /* Every sound name the definition carries becomes a native alias list
     * before the core is replaced. Names no mounted archive defines stay null;
     * a malformed alias, curve or loaded sound fails the whole weapon. */
    if(CODOL_LoadMountedWeaponSounds(name,&sound_names)!=1) return core_fail(__LINE__);
    if(CODOL_LoadEngineWeaponSounds(name,&sound_names,&tail,&sounds)!=1 || !sounds) return core_fail(__LINE__);
    if(!CODOL_BuildNativeWeaponCore(&source,models,&animations,&ammo,&tail,tags,out)) return core_fail(__LINE__);
    out->definition.projectileModel=(XModel *)projectile;
    out->definition.projExplosionEffect=(struct FxEffectDef *)load_explosion_effect(name,&tail);
    /* C1 leading dependency slots +35c/+360 are view/world muzzle flashes.
     * All dependency loads finish before replacing the caller's core. */
    out->definition.viewFlashEffect=(FxEffectDef *)flashes[0];
    out->definition.worldFlashEffect=(FxEffectDef *)flashes[1];
    /* C1 brass selection 4819d0..481a08: last-shot pair then ordinary pair,
     * each selected by the local-view predicate, matching IW3 brass code. */
    out->definition.viewShellEjectEffect=(FxEffectDef *)ejection[0];
    out->definition.worldShellEjectEffect=(FxEffectDef *)ejection[1];
    out->definition.viewLastShotEjectEffect=(FxEffectDef *)ejection[2];
    out->definition.worldLastShotEjectEffect=(FxEffectDef *)ejection[3];
    /* Established slot roles only; the bindings keep the CoDOL-only akimbo,
     * loop-end and rolling-surface sounds for later gameplay work. */
    if(!CODOL_ApplyNativeWeaponSounds(sounds,&out->definition)) {
        CODOL_FreeNativeWeaponCore(out); return core_fail(__LINE__);
    }
    memcpy(out->animation_parts,parts,sizeof(parts)); return 1;
}
