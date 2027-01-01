/* Native engine ownership for converted model bone strings. */
#include "codol_collision.h"
#include "codol_collision_native.h"
#include "codol_dynent_runtime.h"
#include "codol_effects_native.h"
#include "codol_physics_native.h"
#include "codol_provenance.h"
#include "codol_stream_model.h"
#include "codol_sv_state.h"
#include "codol_xanim_native.h"
#include "codol_xmodel.h"
#include "codol_xmodel_native.h"
#include "cscr_stringlist.h"
#include "filesystem.h"
#include "q_shared.h"
#include "v461/v461_ifs_cache.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static codol_native_clip_map_t installed_clip;
static codol_collision_map_t installed_source;
int CODOL_TriggerClipHandle(unsigned index) {
  return index < installed_clip.trigger_model_count
             ? (int)(installed_clip.trigger_model_base + index)
             : -1;
}

void CODOL_ShutdownEngineClipMap(void) {
  CODOL_DynEntRuntimeShutdown();
  CODOL_FreeNativeClipMap(&installed_clip);
  CODOL_FreeCollisionMap(&installed_source);
}

/* 3.19.26.22 streams model geometry from main\models\<name> inside its lf_*.ifs
 * archives, encrypted with the IIPS file cipher (AES-192-CTR per 0x8000-byte
 * chunk, then zlib). Prefer loose decoded files in codol_319ModelPath when
 * present; otherwise decode lf_*.ifs in memory, with no cache file. 0 when
 * absent. */
static int load_319_stream_model(const char *name, codol_stream_model_t *out) {
  cvar_t *models = Cvar_RegisterString(
      "codol_319ModelPath", "", 0,
      "3.19.26.22 streamed model directory (main\\models\\<name>, decoded); "
      "empty decodes lf_*.ifs in memory");
  char path[MAX_OSPATH];
  uint8_t *data = NULL;
  size_t size = 0;
  int status;
  if (CODOL_Without("CODOL_WITHOUT_STREAM", "319"))
    return 0;
  if (*models->string) {
    FILE *f;
    long length;
    Com_sprintf(path, sizeof(path), "%s/%s", models->string, name);
    if ((f = fopen(path, "rb"))) {
      CODOL_Provenance("stream", 0, name, 461, path, "319");
      if (fseek(f, 0, SEEK_END) || (length = ftell(f)) < 0 ||
          length > 64 * 1024 * 1024 || fseek(f, 0, SEEK_SET) ||
          !(data = malloc((size_t)length + 1))) {
        fclose(f);
        return -1;
      }
      status = fread(data, 1, (size_t)length, f) == (size_t)length &&
                       CODOL_ReadStreamModel(data, (size_t)length, out)
                   ? 1
                   : -1;
      fclose(f);
      free(data);
      return status;
    }
  }
  if (!V461_IfsReadModelImage(name, &data, &size))
    return 0;
  CODOL_Provenance("stream", 0, name, 461, "IIPS lf_*.ifs", "319");
  status = CODOL_ReadStreamModel(data, size, out) ? 1 : -1;
  free(data);
  return status;
}
static int load_stream_model(void *context, const char *name,
                             codol_stream_model_t *out) {
  static cvar_t *audit;
  if (!audit)
    audit = Cvar_RegisterBool("codol_319StreamAudit", qfalse, 0,
                              "Log every streamed-model lookup and its source");

  char path[MAX_QPATH];
  void *data = NULL;
  int length, status;
  (void)context;
  /* Streamed surface assets are basenames under models/, as in C1 0x4c9f20. */
  if (!name || !*name || strchr(name, '/') || strchr(name, '\\') ||
      strchr(name, ':') || !strcmp(name, ".") || !strcmp(name, "..") ||
      strlen(name) + 8 > sizeof(path))
    return -1;
  snprintf(path, sizeof(path), "models/%s", name);
  length = CODOL_Without("CODOL_WITHOUT_STREAM", "iwd")
               ? -1
               : FS_ReadFile(path, &data);
  if (length >= 0) {
    CODOL_Provenance("stream", 0, name, 334, "fs_basepath iwd", "iwd");
    if (audit && audit->integer)
      Com_Printf(CON_CHANNEL_SYSTEM, "CoDOL stream model %s: iwd\n", name);
  }
  /* 3.19 streamed geometry (mp_raid's mp_vehicle_hummv, ...). */
  if (length < 0) {
    int status319 = load_319_stream_model(name, out);
    if (audit && audit->integer)
      Com_Printf(CON_CHANNEL_SYSTEM, "CoDOL stream model %s: %s\n", name,
                 status319 == 1 ? "319" : "MISSING");
    return status319;
  }
  status = CODOL_ReadStreamModel(data, (size_t)length, out) ? 1 : -1;
  if (data)
    FS_FreeFile(data);
  return status;
}
void CODOL_InitEngineStreamModels(void) {
  CODOL_SetStreamModelLoader(load_stream_model, NULL);
}

static unsigned acquire_bone_string(void *context, const char *name) {
  (void)context;
  return SL_GetString(name, 0);
}
static void release_bone_string(void *context, unsigned handle) {
  (void)context;
  SL_RemoveRefToString(handle);
}
int CODOL_EngineStringHandleIs(unsigned handle, const char *name) {
  const char *text;
  if (!handle || handle > UINT16_MAX || !name)
    return 0;
  text = SL_ConvertToString(handle);
  return text && !strcmp(text, name);
}
int CODOL_LoadEngineModelBoneHandles(const char *name, const uint16_t **handles,
                                     unsigned *count) {
  return CODOL_BindMountedModelBoneHandles(
      name, acquire_bone_string, release_bone_string, NULL, handles, count);
}
int CODOL_LoadEngineXAnimHandles(const char *name,
                                 const codol_xanim_handles_t **out) {
  return CODOL_BindMountedXAnimHandles(name, acquire_bone_string,
                                       release_bone_string, NULL, out);
}
int CODOL_LoadEngineWeaponHideTags(
    const char *name, const codol_weapon_hide_tag_handles_t **out) {
  return CODOL_BindMountedWeaponHideTags(name, acquire_bone_string,
                                         release_bone_string, NULL, out);
}
void CODOL_ReleaseEngineWeaponHideTags(codol_weapon_hide_tag_handles_t *owned) {
  unsigned i;
  if (!owned)
    return;
  for (i = 0; i < 32; ++i)
    if (owned->tags[i])
      release_bone_string(NULL, owned->tags[i]);
  memset(owned, 0, sizeof(*owned));
}
int CODOL_AcquireEngineWeaponHideTags(const codol_weapon_hide_tags_t *source,
                                      codol_weapon_hide_tag_handles_t *out) {
  codol_weapon_hide_tag_handles_t result = {{0}};
  unsigned i, handle;
  if (!source || !out)
    return -1;
  for (i = 0; i < 32; ++i)
    if (source->names[i] && !*source->names[i])
      return -1;
  for (i = 0; i < 32; ++i) {
    if (!source->names[i])
      continue;
    handle = acquire_bone_string(NULL, source->names[i]);
    if (!handle || handle > UINT16_MAX) {
      if (handle)
        release_bone_string(NULL, handle);
      CODOL_ReleaseEngineWeaponHideTags(&result);
      return -1;
    }
    result.tags[i] = (uint16_t)handle;
  }
  CODOL_ReleaseEngineWeaponHideTags(out);
  *out = result;
  return 1;
}
int CODOL_LoadEngineNativeXAnim(const char *name,
                                const struct XAnimParts **out) {
  return CODOL_LoadMountedNativeXAnim(name, acquire_bone_string,
                                      release_bone_string, NULL, out);
}
int CODOL_LoadNativeModelCore(const char *name,
                              codol_native_model_core_t *out) {
  const codol_mounted_model_skeleton_t *skeleton;
  const codol_mounted_model_geometry_t *geometry;
  const uint16_t *handles;
  unsigned count;
  int status;
  if (!out)
    return -1;
  status = CODOL_LoadMountedXModelSkeleton(name, &skeleton);
  if (status != 1)
    return status;
  status = CODOL_LoadMountedXModelGeometry(name, &geometry);
  if (status != 1)
    return status;
  status = CODOL_LoadEngineModelBoneHandles(name, &handles, &count);
  if (status != 1)
    return status;
  return CODOL_BuildNativeModelCore(skeleton, geometry, handles, count, out)
             ? 1
             : -1;
}
int CODOL_LoadEngineCollisionXModel(const char *name, const XModel **out) {
  return CODOL_LoadMountedCollisionXModel(name, acquire_bone_string,
                                          release_bone_string, NULL, out);
}
int CODOL_LoadEnginePhysicsXModel(const char *name, const XModel **out) {
  return CODOL_LoadMountedPhysicsXModel(name, acquire_bone_string,
                                        release_bone_string, NULL, out);
}
static const XModel *load_effect_model(void *context, const char *name) {
  const XModel *model;
  (void)context;
  return CODOL_LoadEnginePhysicsXModel(name, &model) == 1 ? model : NULL;
}
int CODOL_LoadEngineNativeEffect(const char *name, const FxEffectDef **out) {
  return CODOL_LoadMountedNativeEffect(name, load_effect_model, NULL, out);
}
static void *load_collision_model(void *context, const char *name) {
  const XModel *model;
  int status;
  (void)context;
  status = CODOL_LoadEngineCollisionXModel(name, &model);
  /* A 3.19 static model whose geometry is streamed from the client's encrypted
   * loose files (mp_streamline's wea_baseballbat_baseballbat_str): the server
   * cannot read it yet, so the prop stands in as void (no collision) instead of
   * failing the whole clip map. */
  if (status < 0 &&
      strstr(CODOL_NativeModelMeshFailure(), "streamed surfaces") &&
      CODOL_LoadEngineCollisionXModel("void", &model) == 1) {
    Com_PrintWarning(CON_CHANNEL_SERVER,
                     "CoDOL collision model %s: 3.19 streamed geometry not "
                     "readable; void (no collision)\n",
                     name);
    return (void *)model;
  }
  /* 0: a model no mounted zone defines (a CoD4 map's static props from CoD4's
   * common_mp, e.g. mp_citystreets' prop_flag_opfor): void, no collision, as
   * above */
  if (status == 0 && CODOL_LoadEngineCollisionXModel("void", &model) == 1) {
    Com_PrintWarning(CON_CHANNEL_SERVER,
                     "CoDOL collision model %s is defined in no mounted zone; "
                     "void (no collision)\n",
                     name);
    return (void *)model;
  }
  if (status != 1)
    Com_Printf(CON_CHANNEL_SERVER, "CoDOL collision model %s failed: %d\n",
               name, status);
  return status == 1 ? (void *)model : NULL;
}
int CODOL_LoadEngineCollisionMap(const char *name, codol_collision_map_t *out) {
  return CODOL_LoadMountedCollisionModels(name, load_collision_model, NULL,
                                          out);
}
int CODOL_BuildEngineClipMap(const char *name,
                             const codol_collision_map_t *source,
                             codol_native_clip_map_t *out) {
  codol_dynamic_entities_t dynamic = {0};
  codol_dynamic_binding_t *bindings[2] = {0};
  const codol_dynamic_binding_t *views[2];
  unsigned category, i;
  int status, result = -1;
  if (!name || !source || !out)
    return -1;
  status = CODOL_LoadMountedDynamicEntities(name, &dynamic);
  if (status != 1) {
    Com_Printf(CON_CHANNEL_SERVER,
               "CoDOL collision %s: dynamic decode failed (%d)\n", name,
               status);
    return status;
  }
  for (category = 0; category < 2; ++category) {
    if (dynamic.count[category]) {
      bindings[category] =
          calloc(dynamic.count[category], sizeof(*bindings[category]));
      if (!bindings[category])
        goto done;
    }
    for (i = 0; i < dynamic.count[category]; ++i) {
      const codol_dynamic_entity_t *entity = dynamic.entities[category] + i;
      codol_dynamic_binding_t *binding = bindings[category] + i;
      codol_dynamic_dependency_t dependency;
      memset(&dependency, 0, sizeof(dependency));
      if (entity->model_reference) {
        const XModel *model;
        int found = CODOL_LoadMountedDynamicDependency(name, category, i, 4,
                                                       &dependency);
        /* 0 with a name: a model no mounted zone defines (a CoD4 map's props
         * from CoD4's common_mp, e.g. mp_citystreets' com_cinderblock). The
         * prop keeps its slot (the client indexes dynamic entities) and stands
         * in as void, as unreadable 3.19 streamed props do: no collision on the
         * server. */
        if (found == 0 && dependency.name &&
            CODOL_LoadEnginePhysicsXModel("void", &model) == 1) {
          Com_PrintWarning(CON_CHANNEL_SERVER,
                           "CoDOL collision %s: dynamic %u/%u model %s is "
                           "defined in no mounted zone; "
                           "void (no collision)\n",
                           name, category, i, dependency.name);
        } else if (found != 1 || CODOL_LoadEnginePhysicsXModel(dependency.name,
                                                               &model) != 1) {
          Com_Printf(CON_CHANNEL_SERVER,
                     "CoDOL collision %s: dynamic %u/%u model %s failed\n",
                     name, category, i, dependency.name);
          goto done;
        }
        binding->model = (XModel *)model;
      }
      if (entity->effect_reference) {
        const FxEffectDef *effect = NULL;
        /* The destroy effect is cosmetic on a dedicated server: clients
         * play it from their own zone, and the server keeps only the
         * entity's collision. An effect the native decoder cannot build
         * (MEASURED 2026-09-26: props/sack_coffee on mp_underpass) must
         * not stop the whole map from loading -- degrade to no effect,
         * as weapon muzzle flashes do, and say which. The dependency
         * reference itself is still required to be well formed. */
        int found = CODOL_LoadMountedDynamicDependency(name, category, i, 30,
                                                       &dependency);
        /* 0 with a name: well formed, but defined in no mounted zone */
        if (found != 1 && !(found == 0 && dependency.name)) {
          Com_Printf(
              CON_CHANNEL_SERVER,
              "CoDOL collision %s: dynamic %u/%u effect reference unreadable\n",
              name, category, i);
          goto done;
        }
        if (found != 1 ||
            CODOL_LoadEngineNativeEffect(dependency.name, &effect) != 1 ||
            !effect) {
          Com_PrintWarning(CON_CHANNEL_SERVER,
                           "CoDOL collision %s: dynamic %u/%u destroy effect "
                           "%s could not be built; "
                           "keeping the entity without it\n",
                           name, category, i, dependency.name);
          effect = NULL;
        }
        binding->effect = (FxEffectDef *)effect;
      }
      if (entity->preset_reference) {
        const struct PhysPreset *preset = NULL;
        int found = CODOL_LoadMountedDynamicDependency(name, category, i, 0,
                                                       &dependency);
        /* a preset no mounted zone defines gets a named stub, as the client
         * falls back to its default */
        if (found == 0 && dependency.name)
          preset = CODOL_MissingPhysicsPreset(name, dependency.name);
        else if (found != 1 ||
                 CODOL_LoadEnginePhysicsPreset(dependency.name, &preset) != 1)
          preset = NULL;
        if (!preset) {
          Com_Printf(CON_CHANNEL_SERVER,
                     "CoDOL collision %s: dynamic %u/%u preset %s failed\n",
                     name, category, i, dependency.name);
          goto done;
        }
        binding->preset = (struct PhysPreset *)preset;
      }
    }
  }
  views[0] = bindings[0];
  views[1] = bindings[1];
  result = CODOL_BuildUnculledNativeClipMap(source, &dynamic, views, name, out)
               ? 1
               : -1;
  if (result != 1)
    Com_Printf(CON_CHANNEL_SERVER,
               "CoDOL collision %s: resolved clipmap conversion failed at %s\n",
               name, CODOL_NativeClipMapFailure());
done:
  free(bindings[0]);
  free(bindings[1]);
  CODOL_FreeDynamicEntities(&dynamic);
  return result;
}
int CODOL_InstallEngineClipMap(const char *path) {
  static const char prefix[] = "maps/mp/", suffix[] = ".d3dbsp";
  char name[MAX_QPATH], *owned_name;
  size_t length, base_length;
  codol_collision_map_t source = {0};
  codol_native_clip_map_t native = {0};
  if (!path)
    return -1;
  length = strlen(path);
  if (length <= sizeof(prefix) - 1 + sizeof(suffix) - 1 ||
      strncmp(path, prefix, sizeof(prefix) - 1) ||
      strcmp(path + length - (sizeof(suffix) - 1), suffix))
    return -1;
  base_length = length - (sizeof(prefix) - 1) - (sizeof(suffix) - 1);
  if (base_length >= sizeof(name))
    return -1;
  memcpy(name, path + sizeof(prefix) - 1, base_length);
  name[base_length] = 0;
  if (strchr(name, '/') || strchr(name, '\\') || strchr(name, ':'))
    return -1;
  {
    int status = CODOL_LoadEngineCollisionMap(name, &source);
    if (status != 1) {
      Com_Printf(CON_CHANNEL_SERVER,
                 "CoDOL collision %s: source decode failed (%d)\n", name,
                 status);
      goto fail;
    }
    /* A coop match has two spellings: `name` is the base mp_* level zone
     * that carries the world, and the session/playlist spelling names the
     * coop zone, whose ONLY asset is an addon_map_ents carrying the Spec
     * Ops entities.
     * Overlay it before the clipmap is assembled, so the merged trigger
     * arrays reach CODOL_AppendNativeTriggers as one contiguous range. */
    const char *session = CODOL_SessionMapName();
    char auto_addon[128];
    const char *addon_name = NULL;
    int addon_required = 0;
    if (session && *session && strcmp(session, name)) {
      addon_name = session;
      addon_required = 1;
    } else {
      const char *zone = CODOL_ServerZoneType();
      if (zone && (!Q_stricmp(zone, "zarena") || !Q_stricmp(zone, "zhunt") ||
                   !Q_stricmp(zone, "dmz") || !Q_stricmp(zone, "td"))) {
        int n = snprintf(auto_addon, sizeof(auto_addon), "%s_addon_%s", zone,
                         name);
        if (n > 0 && (size_t)n < sizeof(auto_addon))
          addon_name = auto_addon;
      }
    }
    if (addon_name && *addon_name) {
      codol_map_entities_t addon = {0}, merged = {0};
      status = CODOL_LoadMountedAddonMapEntities(addon_name, &addon);
      if (status < 0) {
        if (addon_required) {
          Com_PrintError(CON_CHANNEL_SERVER,
                         "CoDOL collision %s: addon entities maps/mp/%s.mapents "
                         "are present but unreadable\n",
                         name, addon_name);
          goto fail;
        }
        Com_PrintWarning(CON_CHANNEL_SERVER,
                         "CoDOL collision %s: auto addon maps/mp/%s.mapents "
                         "could not be parsed; continuing with base entities\n",
                         name, addon_name);
      } else if (status == 0) {
        if (addon_required) {
          Com_PrintWarning(
              CON_CHANNEL_SERVER,
              "CoDOL collision %s: no addon_map_ents maps/mp/%s.mapents in any "
              "mounted zone; "
              "this match will only see the base multiplayer entities\n",
              name, addon_name);
        }
      } else {
        unsigned base_models = source.entities.model_count;
        size_t base_text = source.entities.text_size;
        if (!CODOL_MergeMapEntities(&source.entities, &addon, &merged)) {
          CODOL_FreeMapEntities(&addon);
          if (addon_required) {
            Com_PrintError(CON_CHANNEL_SERVER,
                           "CoDOL collision %s: addon entities "
                           "maps/mp/%s.mapents could not be composed\n",
                           name, addon_name);
            goto fail;
          }
          Com_PrintWarning(CON_CHANNEL_SERVER,
                           "CoDOL collision %s: auto addon maps/mp/%s.mapents "
                           "could not be composed; continuing with base "
                           "entities\n",
                           name, addon_name);
        } else {
          int merge_ok = 1;
          if (addon.addon_submodel_count > source.leaves.submodel_count) {
            unsigned base_submodels = source.leaves.submodel_count;
            if (!CODOL_MergeAddonSubmodels(&source, &addon)) {
              CODOL_FreeMapEntities(&merged);
              CODOL_FreeMapEntities(&addon);
              if (addon_required) {
                Com_PrintError(CON_CHANNEL_SERVER,
                               "CoDOL collision %s: addon brush models from "
                               "maps/mp/%s.mapents could not be merged\n",
                               name, addon_name);
                goto fail;
              }
              Com_PrintWarning(CON_CHANNEL_SERVER,
                               "CoDOL collision %s: auto addon brush models "
                               "from maps/mp/%s.mapents could not be merged; "
                               "continuing with base entities\n",
                               name, addon_name);
              merge_ok = 0;
            } else {
              Com_Printf(CON_CHANNEL_SERVER,
                         "CoDOL collision %s: addon %s brush models merged "
                         "(%u -> %u)\n",
                         name, addon_name, base_submodels,
                         source.leaves.submodel_count);
            }
          }
          if (merge_ok) {
            Com_Printf(CON_CHANNEL_SERVER,
                       "CoDOL collision %s: addon %s overlaid, entity text %u "
                       "-> %u bytes, trigger models %u + %u = %u\n",
                       name, addon_name, (unsigned)base_text,
                       (unsigned)merged.text_size, base_models,
                       addon.model_count, merged.model_count);
            CODOL_FreeMapEntities(&addon);
            CODOL_FreeMapEntities(&source.entities);
            source.entities = merged;
          }
        }
      }
    }
    status = CODOL_BuildEngineClipMap(name, &source, &native);
    if (status != 1) {
      Com_Printf(CON_CHANNEL_SERVER,
                 "CoDOL collision %s: native assembly failed (%d)\n", name,
                 status);
      goto fail;
    }
  }
  owned_name = malloc(length + 1);
  if (!owned_name)
    goto fail;
  memcpy(owned_name, path, length + 1);
  free((void *)native.map.name);
  native.map.name = owned_name;
  native.map.mapEnts->name = owned_name;
  CODOL_ShutdownEngineClipMap();
  installed_source = source;
  installed_clip = native;
  cm = installed_clip.map;
  if (!CODOL_DynEntRuntimeInit()) {
    Com_PrintError(CON_CHANNEL_SERVER,
                   "CoDOL collision %s: dynamic entity runtime could not be "
                   "initialized; dynamic entities stay non-colliding\n",
                   name);
  }
  /* CM_LoadMap initializes trace-thread data and marks cm in use next. */
  return 1;
fail:
  CODOL_FreeNativeClipMap(&native);
  CODOL_FreeCollisionMap(&source);
  return -1;
}
