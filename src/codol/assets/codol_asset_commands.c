/* Native archive console integration. SPDX-License-Identifier:
 * AGPL-3.0-or-later */
#ifdef CODOL_SERVER
#include "cmd.h"
#include "codol_319_csmap.h"
#include "codol_assets.h"
#include "codol_character_composition.h"
#include "codol_character_variant.h"
#include "codol_client_crypto.h"
#include "codol_iwd_crypto.h"
#include "codol_collision.h"
#include "codol_collision_native.h"
#include "codol_configstrings.h"
#include "codol_connect.h"
#include "codol_dynents.h"
#include "codol_effects.h"
#include "codol_effects_native.h"
#include "codol_load_blocks.h"
#include "codol_match_report.h"
#include "codol_material_native.h"
#include "codol_model_animation.h"
#include "codol_physics_native.h"
#include "codol_pmove_c1_breath.h"
#include "codol_profile.h"
#include "codol_profile_progress.h"
#include "codol_script_profile_vm.h"
#include "codol_sound_native.h"
#include "codol_stream_model.h"
#include "codol_structured_schema.h"
#include "codol_sv_weapons.h"
#include "codol_sway_phase.h"
#include "codol_weapon_compose.h"
#include "codol_weapon_native.h"
#include "codol_xanim_native.h"
#include "codol_xmodel_native.h"
#include "codol_zone_path.h"
#include "cvar.h"
#include "filesystem.h"
#include "qcommon.h"
#include "qcommon_io.h"
#include "qcommon_parsecmdline.h"
#include "server.h"
#include "v461/v461_ifs_cache.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* 3.19-only input audit (ROADMAP 0.7, item 1). Any 1.1.1.13 or QA 3.3.3.3
 * input that is still reached is reported the moment it is opened; with
 * codol_319OnlyStrict 1 the first hit is fatal, so a host that has finished
 * the migration can prove from the log that no legacy input was read. */
static unsigned legacy_input_count;
void CODOL_ReportLegacyInput(const char *kind, const char *path) {
  cvar_t *strict;
  ++legacy_input_count;
  Com_PrintWarning(CON_CHANNEL_SYSTEM, "CoDOL legacy input opened [%s]: %s\n",
                   kind, path && *path ? path : "<unset>");
  strict = Cvar_FindVar("codol_319OnlyStrict");
  if (strict && strict->integer)
    Com_Error(ERR_FATAL, "CoDOL 3.19-only: legacy input %s opened (%s)", kind,
              path && *path ? path : "<unset>");
}

/* Bounded source-graph audit; names borrow the mounted archives. */
static void audit_effect_graph(const char *root) {
  const char *names[64] = {root};
  unsigned count = 1, index, rows = 0;
  for (index = 0; index < count; ++index) {
    const codol_effect_source_t *source;
    unsigned i, j;
    int status = CODOL_LoadMountedEffectSource(names[index], &source);
    if (status != 1) {
      Com_Printf(CON_CHANNEL_SYSTEM, "    effect source %s: status %d\n",
                 names[index], status);
      continue;
    }
    for (i = 0; i < source->prefix.count; ++i) {
      const codol_effect_element_t *element = source->elements + i;
      unsigned type = element->record[176];
      if (++rows > 256) {
        Com_Printf(CON_CHANNEL_SYSTEM,
                   "    effect audit truncated at 256 elements\n");
        return;
      }
      Com_Printf(
          CON_CHANNEL_SYSTEM,
          "    effect %s element %u: type %u, visuals %u, extension %u bytes\n",
          names[index], i, type, element->visual_count,
          (unsigned)element->extension_size);
      for (j = 0; j < 3 + (type == 14 ? element->visual_count : 0); ++j) {
        const char *child =
            j < 3 ? element->effect_names[j] : element->visuals[j - 3].string;
        unsigned k;
        if (!child || !*child)
          continue;
        for (k = 0; k < count; ++k)
          if (!strcmp(names[k], child))
            break;
        if (k < count)
          continue;
        if (count == 64) {
          Com_Printf(CON_CHANNEL_SYSTEM,
                     "    effect audit truncated at 64 dependencies\n");
          return;
        }
        names[count++] = child;
      }
    }
  }
}

typedef struct {
  unsigned presets, maps, failed, geometries, brushes, types[8], other_types;
  unsigned native_ready, native_failed;
  unsigned models_ready, models_failed;
} model_physics_audit_t;
static void audit_model_physics(const char *name,
                                model_physics_audit_t *audit) {
  const codol_mounted_model_geometry_t *geometry;
  const XModel *native_model;
  if (CODOL_LoadEnginePhysicsXModel(name, &native_model) == 1)
    ++audit->models_ready;
  else
    ++audit->models_failed;
  if (CODOL_LoadMountedXModelGeometry(name, &geometry) != 1) {
    ++audit->failed;
    return;
  }
  if (geometry->bounds.physics_preset_reference)
    ++audit->presets;
  if (geometry->bounds.physics_map_reference) {
    codol_mounted_model_physics_t dependency;
    const codol_physics_map_t *map;
    unsigned i;
    ++audit->maps;
    if (CODOL_LoadMountedModelPhysics(name, 1, &dependency) != 1 ||
        CODOL_LoadMountedPhysicsMap(dependency.name, &map) != 1) {
      ++audit->failed;
      return;
    }
    {
      const PhysGeomList_t *native;
      if (CODOL_LoadEnginePhysicsMap(dependency.name, &native) == 1)
        ++audit->native_ready;
      else
        ++audit->native_failed;
    }
    audit->geometries += map->count;
    for (i = 0; i < map->count; ++i) {
      const uint8_t *r = map->geometries[i].record;
      uint32_t type = (uint32_t)r[4] | (uint32_t)r[5] << 8 |
                      (uint32_t)r[6] << 16 | (uint32_t)r[7] << 24;
      if (type < 8)
        ++audit->types[type];
      else
        ++audit->other_types;
      if (map->geometries[i].brush)
        ++audit->brushes;
    }
  }
}
static void CODOL_CheckCollision_f(void) {
  codol_collision_map_t map = {0};
  codol_native_brushes_t brushes = {0};
  codol_native_terrain_t terrain = {0};
  codol_native_leaves_t leaves = {0};
  int status;
  codol_native_collision_assets_t assets = {0};
  if (Cmd_Argc() != 2) {
    Com_Printf(CON_CHANNEL_SYSTEM,
               "Usage: codol_checkcollision <mounted map basename>\n");
    return;
  }
  status = CODOL_LoadEngineCollisionMap(Cmd_Argv(1), &map);
  Com_Printf(CON_CHANNEL_SYSTEM,
             "CoDOL collision check: %s status %d, %u/%u native models, %u "
             "unresolved materials (not installed)\n",
             Cmd_Argv(1), status,
             map.static_models.count - map.static_models.unresolved,
             map.static_models.count, map.materials.unresolved);
  if (status == 1) {
    unsigned triggers_ready = 0, triggers_failed = 0;
    for (unsigned i = 0; i < map.entities.model_count; ++i) {
      codol_trigger_model_t trigger = {0};
      if (CODOL_ReadTriggerModel(&map.entities, i, &trigger)) {
        ++triggers_ready;
        if (i == 0)
          Com_Printf(CON_CHANNEL_SYSTEM,
                     "CoDOL trigger ?0: %u hulls, contents %x, bounds (%g %g "
                     "%g)-(%g %g %g) (not installed)\n",
                     trigger.hull_count, (unsigned)trigger.contents,
                     trigger.mins[0], trigger.mins[1], trigger.mins[2],
                     trigger.maxs[0], trigger.maxs[1], trigger.maxs[2]);
      } else
        ++triggers_failed;
      CODOL_FreeTriggerModel(&trigger);
    }
    Com_Printf(CON_CHANNEL_SYSTEM,
               "CoDOL trigger geometry: %u ready, %u failed (not installed)\n",
               triggers_ready, triggers_failed);
    codol_native_clip_map_t native = {0};
    int complete = CODOL_BuildEngineClipMap(Cmd_Argv(1), &map, &native);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "CoDOL assembled native clipmap: status %d, %u/%u dynamic "
               "entities, %d leaves (not installed; all-visible policy)\n",
               complete, native.dynamics.count[0], native.dynamics.count[1],
               native.map.numLeafs);
    CODOL_FreeNativeClipMap(&native);
    int ready = CODOL_BuildNativeCollisionBrushes(&map.brushes, &map.brush_tree,
                                                  &brushes);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "CoDOL collision checksum: %08x (serialized clipmap)\n",
               map.checksum);
    int assets_ready = CODOL_BuildNativeCollisionAssets(
        &map.materials, &map.static_models, &assets);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "CoDOL native collision asset check: status %d, %u materials, "
               "%u static models\n",
               assets_ready, assets.material_count, assets.model_count);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "CoDOL native brush check: status %d, %u brushes, %u tree nodes "
               "including box hull\n",
               ready, brushes.brush_count, brushes.brush_node_count);
    ready = CODOL_BuildNativeCollisionTerrain(&map.terrain, &terrain);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "CoDOL native terrain check: status %d, %u triangles, %u "
               "partitions, %u AABB nodes\n",
               ready, terrain.triangle_count, terrain.partition_count,
               terrain.aabb_count);
    ready =
        CODOL_BuildNativeCollisionLeaves(&map.leaves, map.terrain.aabb_count,
                                         map.brush_tree.node_count, &leaves);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "CoDOL native leaf check: status %d, %u leaves, %u inline "
               "models, %u leaf surfaces (visibility pending)\n",
               ready, leaves.leaf_count, leaves.model_count,
               leaves.surface_count);
  }
  {
    codol_dynamic_entities_t entities = {0};
    int ready = CODOL_LoadMountedDynamicEntities(Cmd_Argv(1), &entities);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "CoDOL dynamic definition check: status %d, %u/%u entities "
               "(source staging)\n",
               ready, entities.count[0], entities.count[1]);
    if (ready == 1) {
      static const unsigned types[3] = {4, 30, 0};
      unsigned category, index, k, resolved[3] = {0}, missing = 0,
                                   native_presets = 0, preset_failures = 0;
      unsigned effect_models = 0, effect_materials = 0, effect_failures = 0;
      unsigned native_effects = 0, native_effect_failures = 0;
      model_physics_audit_t model_physics = {0};
      for (category = 0; category < 2; ++category)
        for (index = 0; index < entities.count[category]; ++index)
          for (k = 0; k < 3; ++k) {
            codol_dynamic_dependency_t dependency;
            int status = CODOL_LoadMountedDynamicDependency(
                Cmd_Argv(1), category, index, types[k], &dependency);
            if (status == 1)
              ++resolved[k];
            else if (status < 0)
              ++missing;
            if (status == 1 && types[k] == 4)
              audit_model_physics(dependency.name, &model_physics);
            if (status == 1 && types[k] == 0) {
              const struct PhysPreset *preset;
              if (CODOL_LoadEnginePhysicsPreset(dependency.name, &preset) == 1)
                ++native_presets;
              else
                ++preset_failures;
            }
            if (status == 1 && types[k] == 30) {
              const codol_effect_source_t *effect;
              unsigned element, visual;
              const FxEffectDef *native_effect = NULL;
              if (CODOL_LoadEngineNativeEffect(dependency.name,
                                               &native_effect) == 1)
                ++native_effects;
              else {
                ++native_effect_failures;
                Com_Printf(
                    CON_CHANNEL_SYSTEM,
                    "CoDOL failed native dynamic effect: %s (entity %u:%u)\n",
                    dependency.name, category, index);
              }
              if (CODOL_LoadMountedEffectSource(dependency.name, &effect) !=
                  1) {
                ++effect_failures;
                continue;
              }
              if (!native_effect) {
                for (element = 0; element < effect->prefix.count; ++element) {
                  const codol_effect_element_t *e = effect->elements + element;
                  Com_Printf(CON_CHANNEL_SYSTEM,
                             "  element %u: type %u, extension %u bytes, extra "
                             "name %s\n",
                             element, e->record[176],
                             (unsigned)e->extension_size,
                             e->extra_name ? e->extra_name : "(none)");
                }
              }
              for (element = 0; element < effect->prefix.count; ++element)
                for (visual = 0;
                     visual < effect->elements[element].visual_count;
                     ++visual) {
                  codol_effect_visual_source_t source;
                  int ready = CODOL_LoadMountedEffectVisual(
                      dependency.name, element, visual, &source);
                  if (ready < 0)
                    ++effect_failures;
                  else if (ready == 1) {
                    if (source.asset.type == 4) {
                      ++effect_models;
                      audit_model_physics(source.name, &model_physics);
                    } else
                      ++effect_materials;
                  }
                }
            }
          }
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "CoDOL dynamic dependencies: %u models, %u effects, %u "
                 "presets, %u unresolved (source definitions)\n",
                 resolved[0], resolved[1], resolved[2], missing);
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "CoDOL native dynamic presets: %u ready, %u failed (common "
                 "physics fields)\n",
                 native_presets, preset_failures);
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "CoDOL effect visuals: %u models, %u materials, %u failed "
                 "(source bindings)\n",
                 effect_models, effect_materials, effect_failures);
      Com_Printf(
          CON_CHANNEL_SYSTEM,
          "CoDOL native dynamic effects: %u ready, %u failed (not activated)\n",
          native_effects, native_effect_failures);
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "CoDOL dynamic/effect XModel physics audit: %u preset "
                 "references, %u collision-map references, %u failed reads\n",
                 model_physics.presets, model_physics.maps,
                 model_physics.failed);
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "CoDOL physics geometry audit: %u geometries, %u brushes; "
                 "types 0..7: %u %u %u %u %u %u %u %u, other %u\n",
                 model_physics.geometries, model_physics.brushes,
                 model_physics.types[0], model_physics.types[1],
                 model_physics.types[2], model_physics.types[3],
                 model_physics.types[4], model_physics.types[5],
                 model_physics.types[6], model_physics.types[7],
                 model_physics.other_types);
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "CoDOL native primitive physics maps: %u ready, %u failed "
                 "(not activated)\n",
                 model_physics.native_ready, model_physics.native_failed);
      Com_Printf(
          CON_CHANNEL_SYSTEM,
          "CoDOL native physics XModels: %u ready, %u failed (not activated)\n",
          model_physics.models_ready, model_physics.models_failed);
    }
    CODOL_FreeDynamicEntities(&entities);
  }
  CODOL_FreeNativeCollisionLeaves(&leaves);
  CODOL_FreeNativeCollisionAssets(&assets);
  CODOL_FreeNativeCollisionTerrain(&terrain);
  CODOL_FreeNativeCollisionBrushes(&brushes);
  CODOL_FreeCollisionMap(&map);
}
int CODOL_BuildZonePath(const char *name, char *out, size_t capacity) {
  cvar_t *directory = Cvar_FindVar("codol_zonePath");
  return CODOL_ZoneFilePath(
      fs_basepath->string, SEH_GetLanguageName(SEH_GetCurrentLanguage()),
      directory ? directory->string : NULL, name, out, capacity);
}
/* Mount a 3.19 zone straight from an ff_*.ifs member: read the stored .ff
 * bytes, decode the IWff0100 container with the client key, publish. No cache
 * file is written. `context` is the client key path. */
static int codol_open_ifs_zone(codol_zone_t *out, const char *name,
                               void *context) {
  const char *client_exe = (const char *)context;
  char ifs[128], member[256];
  uint8_t *image = NULL;
  size_t length = 0;
  int ok;
  if (!name || !client_exe || !*client_exe)
    return 0;
  if (!V461_IfsReadZoneImage(name, &image, &length))
    return 0;
  if (V461_IfsResolveZone(name, ifs, sizeof(ifs), member, sizeof(member)))
    Com_Printf(CON_CHANNEL_SYSTEM, "3.19 IIPS: %s.ff (%u bytes) from %s\n",
               name, (unsigned)length, ifs);
  ok = CODOL_OpenFastFileImage(out, image, length, client_exe);
  free(image);
  return ok;
}
static void codol_path_source(codol_zone_source_t *src, const char *path,
                              char *label, size_t label_sz) {
  memset(src, 0, sizeof(*src));
  src->path = path;
  snprintf(label, label_sz, "%s", path);
  src->label = label;
}
/* A built-in 3.19 zone from an .ifs archive, without extracting it. The key
 * path is only the opener's context: resolution works without it, so existence
 * and QA checks can ask before a mount supplies the key. */
static int codol_ifs_source(codol_zone_source_t *src, const char *name,
                            const char *client_exe, char *label,
                            size_t label_sz) {
  char ifs[128], member[256];
  if (!V461_IfsIsConfigured())
    return 0;
  if (!V461_IfsResolveZone(name, ifs, sizeof(ifs), member, sizeof(member)))
    return 0;
  memset(src, 0, sizeof(*src));
  src->name = name;
  src->open = codol_open_ifs_zone;
  src->context = (void *)client_exe;
  snprintf(label, label_sz, "IIPS:%s", ifs);
  src->label = label;
  return 1;
}
static int codol_safe_zone_name(const char *name) {
  return name && *name && !strpbrk(name, "/\\:") && !strstr(name, "..");
}
/* True when the run has the 3.19 IIPS archives but none of the loose 1.1.1.13
 * startup zones: the 3.19 build folds the patch_* zones into its base zones
 * and keeps common_gametype_* in the startup group, so callers that expect the
 * 1.1.1.13 spelling may fall back to what the 3.19 group already mounted. */
static int codol_iips_only_install(void) {
  char probe[MAX_OSPATH];
  return V461_IfsIsConfigured() &&
         CODOL_BuildZonePath("code_post_gfx_default_mp", probe,
                             sizeof(probe)) &&
         !FS_FileExistsOSPath(probe);
}
/* 3.19 is the required installation. The 1.1.1.13-derived data (base zones,
 * scripts, IWDs, 319raw) supplements it and is never a substitute: without a
 * 3.19 client root there is no zone, model or usermap source to serve. The
 * client root is the directory the launchers pass as codol_319IipsPath; a
 * genuine install carries codoMP_client_shipRetail.exe and IIPS\IFS2.dll. */
static int codol_319_install_present(void) {
  const cvar_t *iips = Cvar_FindVar("codol_319IipsPath");
  char probe[MAX_OSPATH];
  int n;
  if (!iips || !iips->string[0])
    return 0;
  n = snprintf(probe, sizeof(probe), "%s/codoMP_client_shipRetail.exe",
               iips->string);
  if (n > 0 && (size_t)n < sizeof(probe) && FS_FileExistsOSPath(probe))
    return 1;
  n = snprintf(probe, sizeof(probe), "%s/IIPS/IFS2.dll", iips->string);
  return n > 0 && (size_t)n < sizeof(probe) && FS_FileExistsOSPath(probe);
}
int CODOL_LoadStartupArchives(void) {
  static const char *const names[] = {"code_post_gfx_default_mp",
                                      "code_post_gfx_mp",
                                      "patch_code_post_gfx_mp",
                                      "localized_code_post_gfx_mp",
                                      "patch_localized_code_post_gfx_mp",
                                      "common_mp",
                                      "patch_common_mp",
                                      "localized_common_mp",
                                      "patch_localized_common_mp"};
  char exe[MAX_OSPATH], storage[9][MAX_OSPATH];
  char labels[9][MAX_OSPATH];
  const char *paths[9], *key_path;
  codol_zone_source_t sources[9];
  cvar_t *client_exe;
  int iips_only;
  size_t i, failed = 0, ifs_zones = 0;
  unsigned asset = UINT32_MAX;
  Com_StartupVariable("codol_zonePath");
  Cvar_RegisterString("codol_zonePath", "", CVAR_INIT,
                      "CoDOL fastfile directory; empty uses "
                      "fs_basepath/client_shipRetail/<language>");
  Com_StartupVariable("codol_319OnlyStrict");
  Cvar_RegisterBool("codol_319OnlyStrict", qfalse, 0,
                    "Fail the run when any 1.1.1.13 or QA 3.3.3.3 input is "
                    "opened (3.19-only migration guard)");
  Com_StartupVariable("codol_profilePath");
  Cvar_RegisterString("codol_profilePath", "", 0,
                      "Directory holding the lobby's mpdata_s secure profiles "
                      "(per-uid, shared, seed); empty attaches nothing");
  /* The same directory carries the match result back to the lobby, so install
   * the server match-record delivery sink now that the path is registered. */
  CODOL_InstallMatchDataSink();
  client_exe = Cvar_FindVar("codol_clientExe");
  if (!CODOL_ResolveKeySource(client_exe ? client_exe->string : "",
                              fs_basepath->string, exe, sizeof(exe))) {
    if (!CODOL_DefaultClientKeyPath(fs_basepath->string, exe, sizeof(exe)))
      return 0;
  }
  key_path = exe;
  /* The IIPS resolver must be registered before the startup set is built:
   * codol_ifs_source() consults it for a startup name whose loose .ff is
   * absent. An install with no client_shipRetail keeps the same nine startup
   * zones in ff_*.ifs, so the mount no longer hard-requires the 1.1.1.13
   * client's base zones. */
  V461_IfsRegisterCvars();
  if (!codol_319_install_present()) {
    Com_PrintError(
        CON_CHANNEL_SYSTEM,
        "r1xo-server requires a Call of Duty: Online 3.19.26.22 install: "
        "codol_319IipsPath is unset or names no 3.19 client root "
        "(codoMP_client_shipRetail.exe / IIPS/IFS2.dll). The 1.1.1.13 "
        "compatibility data is a supplement, not a substitute. Start through "
        "the launcher with -GameDir <3.19 client>.\n");
    Com_Error(ERR_FATAL,
              "r1xo-server requires a Call of Duty: Online 3.19.26.22 install "
              "(see the log for codol_319IipsPath)");
    return 0;
  }
  /* IIPS-only install: none of the loose startup .ff files exist. The 3.19
   * build folds the patch_* zones into the base zones, so a name the 3.19
   * archives do not ship is optional there. With a 1.1.1.13 zone directory
   * present a missing name stays fatal, as before. */
  iips_only = codol_iips_only_install();
  {
    size_t count = 0;
    for (i = 0; i < 9; ++i) {
      if (!CODOL_BuildZonePath(names[i], storage[i], sizeof(storage[i])))
        return 0;
      if (FS_FileExistsOSPath(storage[i])) {
        CODOL_ReportLegacyInput("1.1.1.13 startup zone", storage[i]);
        codol_path_source(&sources[count], storage[i], labels[count],
                          sizeof(labels[count]));
        paths[count] = storage[i];
        ++count;
      } else if (codol_ifs_source(&sources[count], names[i], key_path,
                                  labels[count], sizeof(labels[count]))) {
        paths[count] = storage[i];
        ++ifs_zones;
        ++count;
      } else if (iips_only) {
        Com_PrintWarning(CON_CHANNEL_SYSTEM,
                         "CoDOL startup zone %s: no loose .ff and not in "
                         "IIPS; skipped\n",
                         names[i]);
      } else {
        /* Keep the path source so the failure names the .ff it looked for. */
        codol_path_source(&sources[count], storage[i], labels[count],
                          sizeof(labels[count]));
        paths[count] = storage[i];
        ++count;
      }
    }
    if (!CODOL_MountRuntimeZoneSources(sources, count, key_path, &failed,
                                       &asset)) {
      cvar_t *zone = Cvar_FindVar("codol_zonePath");
      /* Overwhelmingly this is a bare launch: the executable was started
       * without the launcher, so fs_basepath is the exe directory and the
       * language is the default instead of the installation's. Name both,
       * and the launcher, so the message diagnoses itself rather than
       * printing an absolute path nobody can place. */
      Com_PrintError(CON_CHANNEL_SYSTEM,
                     "CoDOL startup mount failed: %s (asset %u)\n",
                     paths[failed], asset);
      Com_PrintError(CON_CHANNEL_SYSTEM, "  fs_basepath    %s\n",
                     fs_basepath && fs_basepath->string ? fs_basepath->string
                                                        : "<unset>");
      Com_PrintError(CON_CHANNEL_SYSTEM, "  language       %s\n",
                     SEH_GetLanguageName(SEH_GetCurrentLanguage()));
      Com_PrintError(CON_CHANNEL_SYSTEM, "  codol_zonePath %s\n",
                     zone && *zone->string
                         ? zone->string
                         : "<empty; derived from "
                           "fs_basepath/client_shipRetail/<language>>");
      Com_PrintError(
          CON_CHANNEL_SYSTEM,
          "  The CoDOL zones live under the game installation, not beside "
          "this\n"
          "  executable. Start the server through bin/START-CODOL-SERVER.cmd, "
          "which\n"
          "  sets fs_basepath and the language, or pass them yourself.\n");
      return 0;
    }
    if (!count)
      Com_PrintWarning(CON_CHANNEL_SYSTEM,
                       "CoDOL startup archives: none resolved\n");
    else if (ifs_zones)
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "CoDOL startup archives mounted: %u (%u from IIPS, first: "
                 "%s)\n",
                 (unsigned)count, (unsigned)ifs_zones, paths[0]);
    else
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "CoDOL native startup archives mounted: %u (first: %s)\n",
                 (unsigned)count, paths[0]);
  }
  {
    /* QA 3.3.3.3 common zones at the lowest precedence (CODOL_MountQAArchives):
     * weapons only QA ships, such as csg12ss_mp, become loadable while
     * every 1.1.1.13 name resolves as before. Optional: a failure is reported
     * and the server continues without them. code_post_gfx_mp waits for
     * marketplacedata (asset type 45). */
    {
      /* codoMP_319: the 3.19.26.22 common zones first, so every 3.19 weapon
       * (1,221 of the client's 1,222 network weapons build) is defined
       * by 3.19's own data rather than a QA namesake or a stand-in. The
       * marketplace zones come first (lowest precedence within the group: a
       * later path wins), as in the client's own start-up order: 3.19 map zones
       * name models only they define (mp_cargoship's GfxWorld references
       * ",com_bunker_table", which common_marketplace_lite carries). The
       * localized zones carry the announcer and player voice aliases
       * (ab_1mc_use_moab ...): without them the sound-slot check in
       * codol_qa_csmap.c took every voice line for a missing alias and dropped
       * it (2026-11-20) */
      static const char *const v319_names[] = {"common_marketplace_lite",
                                               "common_marketplace_lite1",
                                               "common_mp",
                                               "common_gametype_mp",
                                               "localized_common_mp",
                                               "localized_common_gametype_mp"};
      enum { V319_ZONES = sizeof(v319_names) / sizeof(v319_names[0]) };
      char v319_storage[V319_ZONES][MAX_OSPATH];
      char v319_labels[V319_ZONES][192];
      codol_zone_source_t v319_sources[V319_ZONES];
      cvar_t *v319_dir;
      /* read from the command line before the first asset lookup
       * (codol_asset_registry.c prefers_319) */
      Com_StartupVariable("codol_319FirstTypes");
      Com_StartupVariable("codol_319ZonePath");
      v319_dir = Cvar_RegisterString(
          "codol_319ZonePath", "", CVAR_INIT,
          "3.19.26.22 fastfile directory (client_shipRetail/<language>); empty "
          "mounts no 3.19 zones");
      Com_StartupVariable("codol_319MapZonePath");
      Cvar_RegisterString("codol_319MapZonePath", "", CVAR_INIT,
                          "More 3.19.26.22 map zone directories (semicolon "
                          "list), searched after codol_319ZonePath");
      Com_StartupVariable("codol_usermapsPath");
      Cvar_RegisterString(
          "codol_usermapsPath", "", CVAR_INIT,
          "Usermaps roots (semicolon list): <root>/<map>/<map>.ff is the map's "
          "zone, found before any other");
      Com_StartupVariable("codol_319MapZones");
      Cvar_RegisterBool("codol_319MapZones", qtrue, 0,
                        "Load each map from its 3.19.26.22 zone when one is "
                        "found (0: the QA / 1.1.1.13 zone)");
      Com_StartupVariable("codol_319MarketplaceZones");
      Cvar_RegisterBool("codol_319MarketplaceZones", qtrue, CVAR_INIT,
                        "Mount 3.19's common_marketplace_lite(1) zones too "
                        "(models some 3.19 maps reference, e.g. mp_cargoship)");
      if ((v319_dir && *v319_dir->string) || V461_IfsIsConfigured()) {
        cvar_t *market = Cvar_FindVar("codol_319MarketplaceZones");
        size_t v_failed = 0, first = (market && !market->boolean) ? 2 : 0;
        unsigned v_asset = UINT32_MAX;
        size_t v_count = 0;
        int n, any_ifs = 0;
        for (i = first; i < V319_ZONES; ++i) {
          int ok = 0;
          if (v319_dir && *v319_dir->string) {
            n = snprintf(v319_storage[v_count], sizeof(v319_storage[v_count]),
                         "%s/%s.ff", v319_dir->string, v319_names[i]);
            if (n > 0 && (size_t)n < sizeof(v319_storage[v_count]) &&
                FS_FileExistsOSPath(v319_storage[v_count])) {
              codol_path_source(&v319_sources[v_count], v319_storage[v_count],
                                v319_labels[v_count],
                                sizeof(v319_labels[v_count]));
              ok = 1;
            }
          }
          if (!ok && codol_ifs_source(&v319_sources[v_count], v319_names[i],
                                      key_path, v319_labels[v_count],
                                      sizeof(v319_labels[v_count]))) {
            ok = 1;
            any_ifs = 1;
          }
          if (!ok)
            break;
          ++v_count;
        }
        if (i == V319_ZONES &&
            CODOL_Mount319ZoneSources(v319_sources, v_count, key_path,
                                      &v_failed, &v_asset))
          Com_Printf(CON_CHANNEL_SYSTEM,
                     "CoDOL 3.19 archives mounted (before QA): %u from %s\n",
                     (unsigned)v_count,
                     any_ifs ? "IIPS archives (in memory)" : v319_dir->string);
        else
          Com_PrintWarning(CON_CHANNEL_SYSTEM,
                           "CoDOL 3.19 archive mount failed: %s (asset %u); "
                           "continuing without them\n",
                           i == V319_ZONES && v_failed < v_count
                               ? v319_sources[v_failed].label
                               : (i < V319_ZONES ? v319_names[i] : "?"),
                           v_asset);
      }
    }
    static const char *const qa_names[] = {"common_mp", "localized_common_mp",
                                           "common_gametype_mp",
                                           "localized_common_gametype_mp"};
    char qa_storage[4][MAX_OSPATH];
    const char *qa_paths[4];
    cvar_t *qa_dir;
    Com_StartupVariable("codol_qaZonePath");
    qa_dir = Cvar_RegisterString(
        "codol_qaZonePath", "", CVAR_INIT,
        "QA 3.3.3.3 fastfile directory (client_shipRetail/<language>); empty "
        "mounts no QA zones");
    if (qa_dir && *qa_dir->string) {
      size_t qa_failed = 0;
      unsigned qa_asset = UINT32_MAX;
      int n;
      for (i = 0; i < 4; ++i) {
        n = snprintf(qa_storage[i], sizeof(qa_storage[i]), "%s/%s.ff",
                     qa_dir->string, qa_names[i]);
        if (n < 0 || (size_t)n >= sizeof(qa_storage[i]))
          break;
        qa_paths[i] = qa_storage[i];
      }
      if (i == 4 &&
          CODOL_MountQAArchives(qa_paths, 4, key_path, &qa_failed, &qa_asset)) {
        size_t q;
        for (q = 0; q < 4; ++q)
          CODOL_ReportLegacyInput("QA 3.3.3.3 common zone", qa_paths[q]);
        Com_Printf(CON_CHANNEL_SYSTEM,
                   "CoDOL QA archives mounted (lowest precedence): 4 from %s\n",
                   qa_dir->string);
      } else {
        Com_PrintWarning(CON_CHANNEL_SYSTEM,
                         "CoDOL QA archive mount failed: %s (asset %u); "
                         "continuing without QA zones\n",
                         i == 4 ? qa_paths[qa_failed] : qa_dir->string,
                         qa_asset);
      }
    }
  }
  if (legacy_input_count)
    Com_PrintWarning(CON_CHANNEL_SYSTEM,
                     "CoDOL 3.19-only input audit: %u legacy input(s) opened\n",
                     legacy_input_count);
  else
    Com_Printf(CON_CHANNEL_SYSTEM,
               "CoDOL 3.19-only input audit: no 1.1.1.13/QA zone opened at "
               "startup\n");
  return 1;
}

/* The group-1 archives currently mounted, so an unchanged match can reuse
 * them. Remounting re-opens, decrypts and replays every zone, so a map_restart
 * or a reload of the same map, which cannot need different zone content, takes
 * the fast path below instead. */
static char mounted_map[MAX_QPATH];
static char mounted_session[MAX_QPATH];
static char mounted_zone[16];
void CODOL_ForgetMountedMapArchives(void) {
  mounted_map[0] = 0;
  mounted_session[0] = 0;
  mounted_zone[0] = 0;
}

/* Native weapon table tail, so the teardown below can assert that no live
 * WeaponDef points into the generation it is about to free.
 *
 * MEASURED: SV_SpawnServer calls SV_ShutdownGameProgs before it reaches the
 * mount, G_ShutdownGame calls Com_FreeWeaponInfoMemory (_g_main_mp.asm:1555),
 * and BG_ShutdownWeaponDefFiles ends by storing 0 into bg_lastParsedWeaponIndex
 * (_bg_weapons.asm, BG_ShutdownWeaponDefFiles_20). So the table is empty at
 * mount time and releasing composed definitions there is safe. The check keeps
 * it that way: if that ordering ever changes, this reports it and keeps the
 * old generation alive rather than handing the engine freed definitions. */
extern unsigned int bg_lastParsedWeaponIndex;
/* src/sv_main.c owns these; the asset layer installs itself into them. */
extern void SV_SetCoDOLCategoryTeardown(void (*fn)(const char *previous,
                                                   const char *next));
extern void SV_SetCoDOLSessionMapInstaller(void (*fn)(const char *session_map));

/* Everything that must stop referring to the outgoing asset category before
 * its archives can be released.
 *
 * MEASURED caches that borrow from the mounted archives and are NOT keyed by
 * mounted generation, i.e. would otherwise answer a coop/zm match out of the
 * retired mp zones:
 *   - weapon sound bindings (codol_sound_native.c:238, keyed by weapon NAME,
 *     holding snd_alias_list_t* into an archive's sound cache)
 *   - composed weapon cores and their base definitions
 *     (codol_weapon_compose.c; CODOL_RetireComposedWeapons only unlinks them)
 *   - the model-animation bank and client anim trees (codol_model_animation.c,
 *     built from animlist rawfiles owned by an archive)
 *   - script profile definitions (borrow archive names and offset maps)
 *   - the loose-file CSV overlay cache (keyed by script root + name, and the
 *     script root is chosen from the asset category)
 * and finally the retired archives themselves, which nothing else ever frees.
 *
 * from_type is only used for the log line; it may be NULL. */
void CODOL_UnloadCategoryAssets(const char *from_type) {
  unsigned freed;
  /* Order matters: every borrower first, providers last. */
  CODOL_ResetNativeWeaponSounds();
  CODOL_ResetModelAnimations();
  CODOL_ResetScriptProfiles();
  CODOL_ResetReferenceStringTables();
  /* Both of these are keyed by a raw WeaponDef pointer into the composed
   * cores released below, and nothing else clears them. A recycled address
   * in the next category would false-match and serve the previous
   * category's sway curve / scope flag -- copied scalars, so a wrong value
   * rather than a crash, which is why it would go unnoticed. */
  CODOL_SwayPhaseResetDefs();
  CODOL_ResetBreathScopeCache();
  CODOL_ForgetMountedMapArchives();
  if (bg_lastParsedWeaponIndex) {
    /* Not reachable through SV_SpawnServer; see the note on the extern. */
    Com_PrintWarning(CON_CHANNEL_SYSTEM,
                     "CoDOL category unload (%s): %u native weapon definitions "
                     "are still registered; "
                     "keeping the retired archives resident rather than "
                     "freeing definitions the engine holds\n",
                     from_type ? from_type : "?", bg_lastParsedWeaponIndex + 1);
    return;
  }
  CODOL_ResetComposedWeapons();
  freed = CODOL_ReleaseRetiredArchives();
  Com_Printf(CON_CHANNEL_SYSTEM,
             "CoDOL category assets unloaded (%s): %u retired archives freed\n",
             from_type ? from_type : "?", freed);
  CODOL_HeapCheck("after category asset unload");
}

/* SV_SetCoDOLCategoryTeardown entry point: SV_SpawnServer calls this BEFORE the
 * new category's archives are mounted, which is the shape the user asked for --
 * the mp zones and scripts go away, then the coop/zm ones arrive, instead of
 * both being resident at once. Retire the live group-1 set first so the unload
 * has something to release; group 0 (code_post_gfx_mp, common_mp and their
 * localized/patch siblings) is deliberately untouched, see below. */
void CODOL_UnloadGametypeAssets(const char *previous_category,
                                const char *next_category) {
  unsigned retired = CODOL_RetireRuntimeArchiveGroup(1);
  Com_Printf(CON_CHANNEL_SYSTEM,
             "CoDOL gametype assets: %s -> %s, retiring %u mounted archives\n",
             previous_category ? previous_category : "?",
             next_category ? next_category : "?", retired);
  CODOL_UnloadCategoryAssets(previous_category);
}

/* The playlist/session spelling of the map for this match, installed by
 * SV_SpawnServer through SV_SetCoDOLSessionMapInstaller just before the mount.
 *
 * A co-op match has two spellings and the lobby sends both: `map` is the LEVEL
 * zone the client loads last and that goes on the wire (mp_killhouse_sh), and
 * codol_sessionMap is the playlist zone (coop_training_mp_killhouse_sh). For mp
 * and zm the two are identical and this stays empty. */
static char session_map_name[MAX_QPATH];
static int valid_zone_basename(const char *name) {
  size_t i;
  if (!name || !*name || strlen(name) >= MAX_QPATH)
    return 0;
  for (i = 0; name[i]; ++i)
    if ((name[i] < 'a' || name[i] > 'z') && (name[i] < '0' || name[i] > '9') &&
        name[i] != '_')
      return 0;
  return 1;
}
void CODOL_SetSessionMapName(const char *session_map) {
  if (!session_map || !*session_map) {
    session_map_name[0] = 0;
    return;
  }
  if (!valid_zone_basename(session_map)) {
    Com_PrintWarning(
        CON_CHANNEL_SYSTEM,
        "CoDOL session map '%s' is not a zone basename; ignoring it\n",
        session_map);
    session_map_name[0] = 0;
    return;
  }
  Q_strncpyz(session_map_name, session_map, sizeof(session_map_name));
}
const char *CODOL_SessionMapName(void) { return session_map_name; }

/* The asset category a map name PROVES, or NULL when it proves nothing.
 *
 * C1 0x612850 derives the category from a case-insensitive prefix test -- "zm"
 * (two characters), then "coop" (four), everything else "mp" -- and applies it
 * to the map/gametype it was handed (reproduced in
 * alpha0022/zone_crc.py:381-405). Only the first two arms are evidence. A co-op
 * match has TWO map spellings: the playlist spelling
 * coop_training_mp_killhouse_sh and the LEVEL zone mp_killhouse_sh that the
 * client actually loads, and the lobby sends the base spelling. So an mp_* name
 * is genuinely ambiguous between "mp" and "coop" and this returns NULL for it
 * -- treating that NULL as "mp" is what made every co-op match refuse to mount.
 */
const char *CODOL_ZoneTypeForMap(const char *map) {
  if (!map || !*map)
    return NULL;
  if (!Q_stricmpn(map, "zm", 2))
    return "zm";
  if (!Q_stricmpn(map, "coop", 4))
    return "coop";
  return NULL;
}

/* A map zone path: the QA 3.3.3.3 directory (codol_qaZonePath) for every map QA
 * ships, else the 1.1.1.13 install. The QA client draws, traces and breaks
 * glass on its own zone of a map; ten maps both builds ship (mp_afghan,
 * mp_crash_tropical, mp_nuked, ...) number brush models and glass differently
 * in their 1.1.1.13 zone, so the server loads the same zone the client does.
 * codol_c1MapZones 1 keeps the 1.1.1.13 zone of a map both ship, as before. */
/* codoMP_319: a map zone source from the 3.19.26.22 client's own files first --
 * codol_319ZonePath (its client_shipRetail/<language>), then each directory of
 * codol_319MapZonePath (semicolon list), then the ff_*.ifs archive in memory
 * (mp_hardhat_sh and every other zone 3.19 keeps only inside IIPS). The client
 * predicts and traces against its own clipMap, inline (brush) model numbering
 * included, so the server has to load that same zone; QA's zone of a map both
 * ship numbers brush models differently (mp_terminal_cls). codol_319MapZones 0
 * goes back to the QA / 1.1.1.13 choice below. */
static int map_zone_source_319(const char *name, const char *client_exe,
                               codol_zone_source_t *src, char *path,
                               size_t path_sz, char *label, size_t label_sz) {
  static const char *const vars[] = {"codol_319ZonePath",
                                     "codol_319MapZonePath"};
  cvar_t *enabled = Cvar_FindVar("codol_319MapZones");
  size_t v;
  if (!codol_safe_zone_name(name))
    return 0;
  /* usermaps: codol_usermapsPath (semicolon list of roots) holds one folder per
   * map, <root>/<map>/<map>.ff, the layout r1-mod's client reads from its own
   * usermaps folder. Looked at before everything else, so a ported map is found
   * whatever codol_319MapZones says, and one named like a game map replaces it
   * (as on the client). */
  {
    cvar_t *roots = Cvar_FindVar("codol_usermapsPath");
    const char *s = roots ? roots->string : NULL;
    while (s && *s) {
      const char *end = strchr(s, ';');
      size_t len = end ? (size_t)(end - s) : strlen(s);
      if (len) {
        int n =
            snprintf(path, path_sz, "%.*s/%s/%s.ff", (int)len, s, name, name);
        if (n > 0 && (size_t)n < path_sz && FS_FileExistsOSPath(path)) {
          codol_path_source(src, path, label, label_sz);
          return 1;
        }
      }
      s = end ? end + 1 : NULL;
    }
  }
  if (enabled && !enabled->boolean)
    return 0;
  for (v = 0; v < 2; ++v) {
    cvar_t *dirs = Cvar_FindVar(vars[v]);
    const char *s = dirs ? dirs->string : NULL;
    while (s && *s) {
      const char *end = strchr(s, ';');
      size_t len = end ? (size_t)(end - s) : strlen(s);
      if (len) {
        int n = snprintf(path, path_sz, "%.*s/%s.ff", (int)len, s, name);
        if (n > 0 && (size_t)n < path_sz && FS_FileExistsOSPath(path)) {
          codol_path_source(src, path, label, label_sz);
          return 1;
        }
      }
      s = end ? end + 1 : NULL;
    }
  }
  return codol_ifs_source(src, name, client_exe, label, label_sz);
}
/* Full map-zone choice: 3.19 (usermaps, loose dirs, or IIPS) first, then the QA
 * directory for a map only QA ships, else the 1.1.1.13 path. */
static int map_zone_source(const char *name, const char *client_exe,
                           codol_zone_source_t *src, char *path, size_t path_sz,
                           char *label, size_t label_sz) {
  cvar_t *qa = Cvar_FindVar("codol_qaZonePath");
  cvar_t *c1_first = Cvar_FindVar("codol_c1MapZones");
  char c1[MAX_OSPATH];
  int n;
  if (!codol_safe_zone_name(name))
    return 0;
  if (map_zone_source_319(name, client_exe, src, path, path_sz, label,
                          label_sz))
    return 1;
  if (!CODOL_BuildZonePath(name, c1, sizeof(c1)))
    return 0;
  if (qa && *qa->string &&
      !(c1_first && c1_first->integer && FS_FileExistsOSPath(c1))) {
    n = snprintf(path, path_sz, "%s/%s.ff", qa->string, name);
    if (n > 0 && (size_t)n < path_sz && FS_FileExistsOSPath(path)) {
      CODOL_ReportLegacyInput("QA 3.3.3.3 map zone", path);
      codol_path_source(src, path, label, label_sz);
      return 1;
    }
  }
  n = snprintf(path, path_sz, "%s", c1);
  if (n < 0 || (size_t)n >= path_sz)
    return 0;
  if (FS_FileExistsOSPath(path))
    CODOL_ReportLegacyInput("1.1.1.13 map zone", path);
  codol_path_source(src, path, label, label_sz);
  return 1;
}
/* A map zone path for callers that need a loose file. IIPS-only zones have no
 * such path: CODOL_MapZoneExists reports them, the mount reads them in memory.
 */
int CODOL_BuildMapZonePath(const char *name, char *out, size_t capacity) {
  codol_zone_source_t src;
  char label[192];
  if (!name || !*name || !out)
    return 0;
  if (map_zone_source(name, "", &src, out, capacity, label, sizeof(label)) &&
      !src.open)
    return 1;
  return CODOL_BuildZonePath(name, out, capacity);
}
/* 1 when the zone is mountable: a loose path exists or IIPS resolves it. */
int CODOL_MapZoneExists(const char *name) {
  codol_zone_source_t src;
  char path[MAX_OSPATH], label[192];
  if (!name || !*name)
    return 0;
  if (!map_zone_source(name, "", &src, path, sizeof(path), label,
                       sizeof(label)))
    return 0;
  return src.open ? 1 : FS_FileExistsOSPath(src.path);
}
/* 1 when the map zone comes from the QA directory rather than 3.19 or the
 * 1.1.1.13 install: the server's collision is then the QA client's own,
 * inline-model (brush model) numbering included. */
int CODOL_MapZoneIsQA(const char *name) {
  codol_zone_source_t src;
  char c1[MAX_OSPATH], path[MAX_OSPATH], label[192];
  if (!name || !*name || !CODOL_BuildZonePath(name, c1, sizeof(c1)))
    return 0;
  if (!map_zone_source(name, "", &src, path, sizeof(path), label,
                       sizeof(label)))
    return 0;
  return !src.open && strcmp(src.path, c1) != 0;
}
int CODOL_LoadMapArchivesEx(const char *map, const char *session_map,
                            const char *zone_type) {
  char names[6][MAX_QPATH], paths[16][MAX_OSPATH], patch[MAX_QPATH],
      exe[MAX_OSPATH], labels[16][192];
  char previous_zone[16];
  codol_zone_source_t sources[16];
  const char *level, *session, *key_path, *proven;
  cvar_t *client_exe;
  size_t roots, count = 0, i, failed = 0;
  unsigned asset = UINT32_MAX;
  int n, category_changed;
  if (!map || !*map || !zone_type ||
      (strcmp(zone_type, "mp") && strcmp(zone_type, "coop") &&
       strcmp(zone_type, "zm")))
    return 0;
  if (session_map && !*session_map)
    session_map = NULL;
  level = map;
  session = session_map;
  /* Accept either spelling in `map`. The lobby sends the base/level spelling
   * (match_server_control.plan() forwards selection["map"]), but a caller
   * that has only the playlist spelling must still work: the level zone is
   * the tail from the underscore that ends the co-op mode token. */
  if (!strncmp(map, "coop_", 5)) {
    const char *tail = strchr(map + 5, '_');
    if (!tail || !tail[1])
      return 0;
    if (!session)
      session = map;
    level = tail + 1;
  }
  if (session && !strcmp(session, level))
    session = NULL;
  /* Refuse only a contradiction the names can actually prove. The category
   * carrier (fs_game -> codol_zoneType) is the authority; the map name is a
   * cross-check, not a source. A zm_* level is only ever a zm match, a coop_*
   * playlist entry is only ever a coop match, and every shipped zm level is
   * spelled zm_* -- but mp_killhouse_sh is a legitimate co-op level, so
   * "mp_* therefore mp" is NOT a proof and must not refuse. */
  proven = CODOL_ZoneTypeForMap(level);
  if (!proven)
    proven = CODOL_ZoneTypeForMap(session);
  if (proven ? strcmp(proven, zone_type) != 0 : !strcmp(zone_type, "zm")) {
    Com_PrintError(CON_CHANNEL_SYSTEM,
                   "CoDOL map archives: level '%s' (session '%s') is a '%s' "
                   "match but the category "
                   "carrier says '%s'; mounting common_gametype_%s for it "
                   "would give the client the "
                   "wrong zones and fs_crc. Set the category from fs_game (or "
                   "codol_zoneType) to "
                   "match the map before the spawn.\n",
                   level, session ? session : "-", proven ? proven : "mp",
                   zone_type, zone_type);
    return 0;
  }
  if (*mounted_map && !strcmp(mounted_map, level) &&
      !strcmp(mounted_zone, zone_type) &&
      !strcmp(mounted_session, session ? session : "")) {
    unsigned live = CODOL_MountedArchiveCount(1);
    if (live) {
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "CoDOL native map archives reused: %u (%s, %s)\n", live, level,
                 zone_type);
      return 1;
    }
  }
  n = snprintf(names[0], sizeof(names[0]), "common_gametype_%s", zone_type);
  if (n < 0 || (size_t)n >= sizeof(names[0]))
    return 0;
  n = snprintf(names[1], sizeof(names[1]), "localized_common_gametype_%s",
               zone_type);
  if (n < 0 || (size_t)n >= sizeof(names[1]))
    return 0;
  n = snprintf(names[2], sizeof(names[2]), "%s", level);
  if (n < 0 || (size_t)n >= sizeof(names[2]))
    return 0;
  roots = 3;
  /* MEASURED (dw-capture.log:2232, the client's own ClientLoadTime line):
   *   "2005 common_mp| 1324 common_gametype_coop| 1720
   * coop_training_mp_killhouse_sh| 4956 mp_killhouse_sh|NONE" A co-op match
   * loads BOTH the session zone and the level zone, and
   * coop_training_mp_killhouse_sh.ff is 41,861,397 bytes carrying 44 weapon
   * assets of its own (docs/zone_assets/ALL_weapon.txt), so it is mission
   * content, not the 24,853-byte loadscreen stub its _load sibling is. */
  if (session) {
    n = snprintf(names[3], sizeof(names[3]), "%s", session);
    if (n < 0 || (size_t)n >= sizeof(names[3]))
      return 0;
    roots = 4;
  }
  client_exe = Cvar_FindVar("codol_clientExe");
  if (!CODOL_ResolveKeySource(client_exe ? client_exe->string : "",
                              fs_basepath->string, exe, sizeof(exe))) {
    if (!CODOL_DefaultClientKeyPath(fs_basepath->string, exe, sizeof(exe)))
      return 0;
  }
  key_path = exe;
  for (i = 0; i < roots; ++i) {
    /* the gametype zones (0, 1) come from 1.1.1.13 when present; for non-mp
     * (zm/coop) on 3.19, 3.19's own common_gametype_<category> below can supply
     * them when the 1.1.1.13 copy is absent. */
    if (i < 2) {
      if (!CODOL_BuildZonePath(names[i], paths[count], sizeof(paths[count])))
        return 0;
      if (FS_FileExistsOSPath(paths[count]) || !codol_iips_only_install()) {
        if (FS_FileExistsOSPath(paths[count]))
          CODOL_ReportLegacyInput("1.1.1.13 gametype zone", paths[count]);
        codol_path_source(&sources[count], paths[count], labels[count],
                          sizeof(labels[count]));
        ++count;
      } else if (!codol_ifs_source(&sources[count], names[i], key_path,
                                   labels[count], sizeof(labels[count]))) {
        /* Not in the 3.19 archives either: keep the fatal path source. */
        codol_path_source(&sources[count], paths[count], labels[count],
                          sizeof(labels[count]));
        ++count;
      }
      /* Otherwise the 3.19 startup group already mounted this gametype zone
       * from IIPS; adding the loose path would only fail. */
    } else {
      if (!map_zone_source(names[i], key_path, &sources[count], paths[count],
                           sizeof(paths[count]), labels[count],
                           sizeof(labels[count])))
        return 0;
      ++count;
    }
    n = snprintf(patch, sizeof(patch), "patch_%s", names[i]);
    if (n < 0 || (size_t)n >= sizeof(patch))
      return 0;
    if (i < 2) {
      if (!CODOL_BuildZonePath(patch, paths[count], sizeof(paths[count])))
        return 0;
      if (FS_FileExistsOSPath(paths[count])) {
        CODOL_ReportLegacyInput("1.1.1.13 gametype patch zone", paths[count]);
        codol_path_source(&sources[count], paths[count], labels[count],
                          sizeof(labels[count]));
        ++count;
      }
    } else if (map_zone_source(patch, key_path, &sources[count], paths[count],
                               sizeof(paths[count]), labels[count],
                               sizeof(labels[count])) &&
               !(CODOL_MapZoneIsQA(names[i]) && !CODOL_MapZoneIsQA(patch)) &&
               (sources[count].open ||
                FS_FileExistsOSPath(sources[count].path)))
      ++count;
    /* codoMP_319, coop / zm: the 3.19 client loads ITS
     * common_gametype_<category> (3.19 sub_49E600), which 3.19 keeps inside its
     * .ifs archives (ff_dlc1_common: common_gametype_zm). Mount it after
     * the 1.1.1.13 zone, so a name both ship resolves to 3.19's data (a later
     * path wins) and 1.1.1.13-only names the category's scripts use still load.
     * mp keeps its start-up 3.19 common_gametype_mp unchanged. */
    if (i < 2 && strcmp(zone_type, "mp") &&
        map_zone_source_319(names[i], key_path, &sources[count], paths[count],
                            sizeof(paths[count]), labels[count],
                            sizeof(labels[count])))
      ++count;
  }
  /* MEASURED 2026-12-02: a coop_survival_* session's addon_map_ents names
   * models (fullbody_juggernaut_c_blk, ...) that none of common_gametype_coop,
   * common_mp, the level zone or the session zone carries; the survival content
   * zone common_gametype_survival.ff (ff_init_common_gametype_survival_V72.ifs,
   * 62,284,053 bytes, 2543 assets: 137 models, 1511 xanims, 9 stringtables)
   * does. Mount it beside the coop set for survival sessions, which are a
   * coop-family category (the zone name is not a zone type). */
  if (session && !Q_stricmpn(session, "coop_survival", 13)) {
    static const char *const survival_zones[2] = {
        "common_gametype_survival", "localized_common_gametype_survival"};
    unsigned z;
    for (z = 0; z < 2; ++z)
      if (map_zone_source_319(survival_zones[z], key_path, &sources[count],
                              paths[count], sizeof(paths[count]), labels[count],
                              sizeof(labels[count])))
        ++count;
  }
  /* Captured before the mount: CODOL_ReplaceRuntimeZoneSources moves the old
   * group aside, it does not free it, and it cannot fail after that point
   * (every zone is opened and replayed first). */
  Q_strncpyz(previous_zone, mounted_zone, sizeof(previous_zone));
  category_changed = *previous_zone && strcmp(previous_zone, zone_type) != 0;
  if (!CODOL_ReplaceRuntimeZoneSources(sources, count, key_path, 1, &failed,
                                       &asset)) {
    Com_PrintError(
        CON_CHANNEL_SYSTEM, "CoDOL map mount failed: %s (asset %u)\n",
        count && failed < count ? sources[failed].label : "<no zones>", asset);
    return 0;
  }
  /* A same-category map change keeps the previous behaviour exactly: nothing
   * extra runs and the reuse fast path above is untouched. A category change
   * is the handoff the client makes too, and it must leave nothing of the old
   * category resident or reachable. */
  if (category_changed)
    CODOL_UnloadCategoryAssets(previous_zone);
  CODOL_319SelectCategoryTables(
      zone_type, level); /* the 3.19 client numbers by the zones it loads */
  CODOL_HeapCheck("after map archive mount");
  Q_strncpyz(mounted_map, level, sizeof(mounted_map));
  Q_strncpyz(mounted_session, session ? session : "", sizeof(mounted_session));
  Q_strncpyz(mounted_zone, zone_type, sizeof(mounted_zone));
  Com_Printf(CON_CHANNEL_SYSTEM,
             "CoDOL native map archives mounted: %u (%s%s%s, %s)\n",
             (unsigned)count, level, session ? " + " : "",
             session ? session : "", zone_type);
  return 1;
}
int CODOL_LoadMapArchives(const char *map, const char *zone_type) {
  /* A session zone is a coop-match concept only (playlist zone beside the
   * mp_* level zone).  Do not let a session map set by an earlier match leak
   * into an mp/zm mount. */
  return CODOL_LoadMapArchivesEx(map,
                                 session_map_name[0] && zone_type &&
                                         !strcmp(zone_type, "coop")
                                     ? session_map_name
                                     : NULL,
                                 zone_type);
}

static void CODOL_LoadZones_f(void) {
  int count = Cmd_Argc(), i;
  const char **paths;
  const char *exe;
  size_t failed;
  unsigned asset;
  if (count < 3) {
    Com_Printf(CON_CHANNEL_SYSTEM,
               "codol_loadzones <C1.exe|- for inflated zones> <base archive> "
               "... <patch archive>\n");
    return;
  }
  paths = calloc((size_t)count - 2, sizeof(*paths));
  if (!paths) {
    Com_PrintError(CON_CHANNEL_SYSTEM, "CoDOL archive set allocation failed\n");
    return;
  }
  for (i = 2; i < count; ++i)
    paths[i - 2] = Cmd_Argv(i);
  exe = Cmd_Argv(1);
  if (!strcmp(exe, "-"))
    exe = NULL;
  if (CODOL_MountRuntimeArchives(paths, (size_t)count - 2, exe, &failed,
                                 &asset))
    Com_Printf(CON_CHANNEL_SYSTEM,
               "CoDOL archive set mounted with loader blocks: %i archives\n",
               count - 2);
  else if (asset == UINT32_MAX)
    Com_PrintError(CON_CHANNEL_SYSTEM,
                   "CoDOL archive set unchanged; initialization failed: %s\n",
                   paths[failed]);
  else
    Com_PrintError(CON_CHANNEL_SYSTEM,
                   "CoDOL archive set unchanged; failed: %s, asset %u\n",
                   paths[failed], asset);
  free(paths);
}

static void CODOL_LoadZone_f(void) {
  int count = Cmd_Argc();
  const char *path;
  unsigned asset;
  if (count != 2 && count != 3) {
    Com_Printf(CON_CHANNEL_SYSTEM,
               "codol_loadzone <inflated.zone> OR <file.ff> <C1.exe>\n");
    return;
  }
  path = Cmd_Argv(1);
  if (CODOL_MountRuntimeArchives(&path, 1, count == 3 ? Cmd_Argv(2) : NULL,
                                 NULL, &asset))
    Com_Printf(CON_CHANNEL_SYSTEM,
               "CoDOL archive mounted with loader blocks: %s\n", path);
  else if (asset == UINT32_MAX)
    Com_PrintError(CON_CHANNEL_SYSTEM,
                   "CoDOL archive initialization failed: %s\n", path);
  else
    Com_PrintError(CON_CHANNEL_SYSTEM,
                   "CoDOL archive failed validation: %s, asset %u\n", path,
                   asset);
}

static void CODOL_CheckConstants_f(void) {
  const codol_engine_table_t *table = NULL;
  unsigned i;
  int status;
  if (Cmd_Argc() != 2) {
    Com_Printf(CON_CHANNEL_SYSTEM,
               "Usage: codol_checkconstants <table name>\n");
    return;
  }
  status = CODOL_LoadEngineStringTable(Cmd_Argv(1), &table);
  Com_Printf(CON_CHANNEL_SYSTEM,
             "CoDOL constant table: %d, %d rows, %d columns\n", status,
             table ? table->rowCount : 0, table ? table->columnCount : 0);
  if (status == 1 && table->columnCount == 2) {
    codol_configstrings_t inherited = {0}, overrides = {0};
    int ready = CODOL_ImportConstantConfigstrings(
        &inherited, (size_t)table->rowCount, table->values);
    int white =
        ready ? CODOL_RegisterHudMaterial(&overrides, &inherited, "white") : -1;
    Com_Printf(
        CON_CHANNEL_SYSTEM,
        "  inherited bank: %d, %u entries; white material %d, %u overrides\n",
        ready, inherited.count, white, overrides.count);
    CODOL_ClearConfigstrings(&overrides);
    CODOL_ClearConfigstrings(&inherited);
    for (i = 0; i < (unsigned)table->rowCount && i < 8; ++i)
      Com_Printf(CON_CHANNEL_SYSTEM, "  constant row: '%s' = '%s'\n",
                 table->values[2 * i] ? table->values[2 * i] : "<null>",
                 table->values[2 * i + 1] ? table->values[2 * i + 1]
                                          : "<null>");
  }
}
static void CODOL_CheckXAnim_f(void) {
  unsigned bones = 0;
  int status;
  if (Cmd_Argc() != 2) {
    Com_Printf(CON_CHANNEL_SYSTEM, "Usage: codol_checkxanim <name>\n");
    return;
  }
  status = CODOL_CheckEngineXAnim(Cmd_Argv(1), &bones);
  Com_Printf(CON_CHANNEL_SYSTEM,
             "CoDOL animation evaluation: %s, status %d, %u bones, %u finite "
             "samples (identity map; no client-pose comparison)\n",
             Cmd_Argv(1), status, bones, status == 1 ? 5u : 0u);
}
static void CODOL_CheckModel_f(void) {
  const codol_mounted_model_skeleton_t *skeleton = NULL;
  const codol_mounted_model_geometry_t *geometry = NULL;
  const codol_xmodel_materials_t *slots = NULL;
  codol_native_model_mesh_t mesh = {0};
  codol_native_model_core_t core = {0};
  const XModel *model = NULL;
  if (Cmd_Argc() != 2) {
    Com_Printf(CON_CHANNEL_SYSTEM, "Usage: codol_checkmodel <name>\n");
    return;
  }
  const char *name = Cmd_Argv(1);
  int sk = CODOL_LoadMountedXModelSkeleton(name, &skeleton);
  int ge = CODOL_LoadMountedXModelGeometry(name, &geometry);
  int ma = CODOL_LoadMountedModelMaterials(name, &slots);
  int me = CODOL_LoadNativeModelMesh(name, &mesh);
  int co = CODOL_LoadNativeModelCore(name, &core);
  int ready = CODOL_LoadEnginePhysicsXModel(name, &model);
  Com_Printf(CON_CHANNEL_SYSTEM,
             "CoDOL model %s: skeleton %d, geometry %d, materials %d, mesh %d, "
             "core %d, complete %d\n",
             name, sk, ge, ma, me, co, ready);
  /* Bone names are what gettagorigin/linkto/playfxontag resolve against; a
   * script tag that is not here is a fatal script error on this model. */
  if (sk == 1) {
    Com_Printf(CON_CHANNEL_SYSTEM, "  bones: %u (%u unresolved)\n",
               skeleton->bone_names.count, skeleton->bone_names.unresolved);
    for (unsigned i = 0; i < skeleton->bone_names.count; ++i)
      Com_Printf(CON_CHANNEL_SYSTEM, "  bone %u: %s\n", i,
                 skeleton->bone_names.names[i].text
                     ? skeleton->bone_names.names[i].text
                     : "<unresolved>");
  }
  if (ma == 1)
    for (unsigned i = 0; i < slots->count; ++i) {
      codol_mounted_model_material_t source = {0};
      const Material_t *material = NULL;
      int found = CODOL_LoadMountedModelMaterialSource(name, i, &source);
      int native =
          found == 1 ? CODOL_LoadEngineMaterial(source.name, &material) : 0;
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  material %u: source %d, %s, native %d\n", i, found,
                 found == 1 ? source.name : "<missing>", native);
    }
  if (co == 1)
    for (unsigned i = 0; i < 2; ++i) {
      codol_mounted_model_physics_t dependency = {0};
      const struct PhysPreset *preset = NULL;
      const PhysGeomList_t *map = NULL;
      unsigned ref =
          i ? core.physics_map_reference : core.physics_preset_reference;
      int found = ref ? CODOL_LoadMountedModelPhysics(name, i, &dependency) : 0;
      int native =
          found == 1
              ? (i ? CODOL_LoadEnginePhysicsMap(dependency.name, &map)
                   : CODOL_LoadEnginePhysicsPreset(dependency.name, &preset))
              : 0;
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  physics %u: reference %x, source %d, %s, native %d\n", i,
                 ref, found, found == 1 ? dependency.name : "<none>", native);
      if (i && found == 1 && native != 1) {
        const codol_physics_map_t *source = NULL;
        int decoded = CODOL_LoadMountedPhysicsMap(dependency.name, &source);
        Com_Printf(CON_CHANNEL_SYSTEM, "    physics map decode: %d\n", decoded);
        if (decoded == 1)
          for (unsigned g = 0; g < source->count; ++g) {
            const codol_physics_geometry_t *shape = source->geometries + g;
            unsigned type = (unsigned)shape->record[4] |
                            (unsigned)shape->record[5] << 8 |
                            (unsigned)shape->record[6] << 16 |
                            (unsigned)shape->record[7] << 24;
            Com_Printf(CON_CHANNEL_SYSTEM,
                       "    geometry %u: type %u, brush %d, %u sides, %u "
                       "adjacency bytes\n",
                       g, type, shape->brush != NULL, shape->side_count,
                       shape->adjacency_size);
          }
      }
    }
  CODOL_FreeNativeModelCore(&core);
  CODOL_FreeNativeModelMesh(&mesh);
}
static void CODOL_CheckWeapon_f(void) {
  codol_mounted_weapon_t weapon = {0};
  int status;
  unsigned i;
  if (Cmd_Argc() == 3 && !strcmp(Cmd_Argv(2), "deps")) {
    /* codol_checkweapon <QA weapon> deps: every named dependency with its QA
     * offset */
    static codol_qa_mounted_weapon_t qa;
    if (CODOL_LoadMountedQAWeapon(Cmd_Argv(1), &qa) != 1) {
      Com_Printf(CON_CHANNEL_SYSTEM, "not a mounted QA weapon\n");
      return;
    }
    for (i = 0; i < 4; ++i)
      if (qa.strings[i])
        Com_Printf(CON_CHANNEL_SYSTEM, "  string %u: %s\n", i, qa.strings[i]);
    for (i = 0; i < qa.count; ++i)
      if (qa.entries[i].name && *qa.entries[i].name)
        Com_Printf(CON_CHANNEL_SYSTEM, "  +%#x kind %u: %s\n",
                   qa.entries[i].offset, qa.entries[i].kind,
                   qa.entries[i].name);
    return;
  }
  if (Cmd_Argc() == 4 && !strcmp(Cmd_Argv(2), "diff")) {
    /* codol_checkweapon <QA weapon> diff <QA weapon>: dwords below 0x100 in
     * both that differ (enums, flags) */
    static codol_qa_mounted_weapon_t a, b;
    if (CODOL_LoadMountedQAWeapon(Cmd_Argv(1), &a) != 1 ||
        CODOL_LoadMountedQAWeapon(Cmd_Argv(3), &b) != 1) {
      Com_Printf(CON_CHANNEL_SYSTEM, "not mounted QA weapons\n");
      return;
    }
    for (i = 0; i + 4 <= CODOL_QA_WEAPON_SIZE_BYTES; i += 4) {
      const uint8_t *p = a.asset.data + i, *q = b.asset.data + i;
      unsigned x = p[0] | p[1] << 8 | p[2] << 16 | (unsigned)p[3] << 24,
               y = q[0] | q[1] << 8 | q[2] << 16 | (unsigned)q[3] << 24;
      if (x != y && x < 0x100 && y < 0x100)
        Com_Printf(CON_CHANNEL_SYSTEM, "  +%#x: %u %u\n", i, x, y);
    }
    for (i = 0xd40; i < CODOL_QA_WEAPON_SIZE_BYTES; ++i) /* the flag bytes */
      if (a.asset.data[i] != b.asset.data[i] && a.asset.data[i] < 2 &&
          b.asset.data[i] < 2)
        Com_Printf(CON_CHANNEL_SYSTEM, "  byte +%#x: %u %u\n", i,
                   a.asset.data[i], b.asset.data[i]);
    return;
  }
  if (Cmd_Argc() != 2) {
    Com_Printf(CON_CHANNEL_SYSTEM,
               "Usage: codol_checkweapon <name> [deps | diff <name>]\n");
    return;
  }
  {
    /* A definition from a mounted QA 3.3.3.3 zone takes the QA path; the checks
     * below read 1.1.1.13 offsets. */
    static codol_qa_mounted_weapon_t qa;
    static codol_native_weapon_core_t core;
    int qa_status = CODOL_LoadMountedQAWeapon(Cmd_Argv(1), &qa);
    if (qa_status != 0) {
      const struct WeaponDef *d = &core.definition;
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "CoDOL QA weapon source: %s, status %d, %u dependency slots "
                 "(fail +%#x)\n",
                 Cmd_Argv(1), qa_status, qa.count,
                 CODOL_MountedQAWeaponFailureOffset());
      if (qa_status != 1)
        return;
      memset(&core, 0, sizeof(core));
      status = CODOL_LoadEngineWeaponCore(Cmd_Argv(1), &core);
      Com_Printf(
          CON_CHANNEL_SYSTEM,
          "CoDOL QA weapon core: status %d (loader line %d, core line %d)\n",
          status, CODOL_EngineWeaponCoreFailureLine(),
          CODOL_NativeWeaponCoreFailureLine());
      if (status != 1)
        return;
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  %s (%s): type %d class %d fire %d clip %d max %d shots %d "
                 "fireTime %d alt %s\n",
                 d->szInternalName, d->szDisplayName, d->weapType, d->weapClass,
                 d->fireType, d->iClipSize, d->iMaxAmmo, d->shotCount,
                 d->iFireTime, d->szAltWeaponName ? d->szAltWeaponName : "");
      Com_Printf(
          CON_CHANNEL_SYSTEM,
          "  models gun %s world %s; flash %s; curve %u points %d..%d over "
          "%g..%g\n",
          d->gunXModel[0] ? "ok" : "-", d->worldModel[0] ? "ok" : "-",
          d->viewFlashEffect ? "ok" : "-", core.qa_damage_curve.count,
          core.qa_damage_curve.damage[0],
          core.qa_damage_curve.damage[core.qa_damage_curve.count
                                          ? core.qa_damage_curve.count - 1
                                          : 0],
          core.qa_damage_curve.range[0],
          core.qa_damage_curve
              .range[core.qa_damage_curve.count ? core.qa_damage_curve.count - 1
                                                : 0]);
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  projectile: explosion %d impactExplode %d fuse %d timed %d "
                 "speed %d up %d "
                 "fwd %d life %g accel %g radius %d..%d damage %d..%d guidance "
                 "%d explosionFx %s\n",
                 (int)d->projExplosion, d->bProjImpactExplode, d->fuseTime,
                 d->timedDetonation, d->iProjectileSpeed, d->iProjectileSpeedUp,
                 d->iProjectileSpeedForward, d->projLifetime,
                 d->timeToAccelerate, d->iExplosionRadiusMin,
                 d->iExplosionRadius, d->iExplosionOuterDamage,
                 d->iExplosionInnerDamage, (int)d->guidedMissileType,
                 d->projExplosionEffect ? "ok" : "-");
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  stickiness %d to players %d; stuck bolt becomes %s\n",
                 (int)core.missile_stickiness.mode,
                 core.missile_stickiness.stick_to_player_or_actor,
                 core.qa_bolt_weapon ? core.qa_bolt_weapon : "-");
      CODOL_FreeNativeWeaponCore(&core);
      return;
    }
  }
  status = CODOL_LoadMountedWeapon(Cmd_Argv(1), &weapon);
  Com_Printf(
      CON_CHANNEL_SYSTEM,
      "CoDOL weapon source: %s, status %d, %u bytes (not a native WeaponDef)\n",
      Cmd_Argv(1), status, (unsigned)weapon.asset.size);
  if (status == 1)
    for (i = 0; i < 4; ++i)
      Com_Printf(CON_CHANNEL_SYSTEM, "  header string %u: %s\n", i,
                 weapon.strings[i] ? weapon.strings[i] : "<null>");
  /* C1 rocket spawn 530e9d compares WeaponDef +0x8e0 (guidedMissileType). */
  if (status == 1 && weapon.asset.size >= 0x8e4) {
    uint32_t guided;
    memcpy(&guided, weapon.asset.data + 0x8e0, sizeof(guided));
    Com_Printf(CON_CHANNEL_SYSTEM, "  source guidedMissileType (+0x8e0): %u\n",
               (unsigned)guided);
  }
  if (status == 1) {
    struct WeaponDef native = {0};
    codol_weapon_timing_extensions_t extra = {0};
    codol_weapon_hide_tags_t hide_tags = {0};
    unsigned hide_count = 0;
    int hide_status = CODOL_LoadMountedWeaponHideTags(Cmd_Argv(1), &hide_tags);
    for (i = 0; i < 32; ++i)
      if (hide_tags.names[i])
        ++hide_count;
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  source hide tags: %d, %u populated of 32 (archive strings)\n",
               hide_status, hide_count);
    codol_weapon_visuals_t visuals = {0};
    unsigned visual_count = 0;
    int visual_status = CODOL_LoadMountedWeaponVisuals(Cmd_Argv(1), &visuals);
    if (visual_status == 1)
      for (i = 0; i < 14; ++i)
        if (visuals.entries[i].asset.data)
          ++visual_count;
    Com_Printf(
        CON_CHANNEL_SYSTEM,
        "  weapon middle visuals: %d, %u populated of 14, next byte %u\n",
        visual_status, visual_count, (unsigned)visuals.dependency_offset);
    codol_weapon_tail_t tail = {0};
    int tail_status = CODOL_LoadMountedWeaponTail(Cmd_Argv(1), &tail);
    codol_native_weapon_graphs_t graphs = {0};
    int graph_status = tail_status == 1 &&
                       CODOL_BindNativeWeaponGraphs(&tail, &native, &graphs);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  native accuracy graphs: %d, active %d/%d, original %d/%d\n",
               graph_status, native.accuracyGraphKnotCount[0],
               native.accuracyGraphKnotCount[1],
               native.originalAccuracyGraphKnotCount[0],
               native.originalAccuracyGraphKnotCount[1]);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  weapon tail: %d, %u fields, final offset %u/%u\n",
               tail_status, tail.count, (unsigned)tail.dependency_offset,
               (unsigned)weapon.asset.size);
    codol_weapon_animations_t animations = {0};
    unsigned populated = 0, empty = 0;
    int animation_status =
        CODOL_LoadMountedWeaponAnimations(Cmd_Argv(1), &animations);
    if (animation_status == 1)
      for (i = 0; i < 144; ++i) {
        if (animations.names[i] && *animations.names[i])
          ++populated;
        else if (animations.names[i])
          ++empty;
      }
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  animation names: status %d, %u populated, %u empty, next "
               "dependency byte %u (source slots)\n",
               animation_status, populated, empty,
               (unsigned)animations.dependency_offset);
    if (animation_status == 1) {
      unsigned resolved = 0, missing = 0, invalid = 0, bound = 0,
               constructed = 0;
      for (i = 0; i < 144; ++i)
        if (animations.names[i] && *animations.names[i]) {
          codol_mounted_xanim_t animation;
          int found = CODOL_LoadMountedXAnim(animations.names[i], &animation);
          if (found == 1)
            ++resolved;
          else if (found == 0)
            ++missing;
          else
            ++invalid;
          if (found == 1) {
            const codol_xanim_handles_t *handles;
            if (CODOL_LoadEngineXAnimHandles(animations.names[i], &handles) ==
                1) {
              codol_native_xanim_t native = {0};
              ++bound;
              if (CODOL_BuildNativeXAnim(&animation, handles, &native))
                ++constructed;
              CODOL_FreeNativeXAnim(&native);
            }
          }
        }
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  animation source assets: %u resolved, %u missing, %u "
                 "invalid (not native XAnimParts)\n",
                 resolved, missing, invalid);
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  animation script-string bindings: %u ready\n", bound);
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  native animation payloads: %u constructed (not published "
                 "or evaluated)\n",
                 constructed);
    }
    if (animation_status == 1 &&
        CODOL_ApplyNativeWeaponAnimationNames(&animations, &native))
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  shared animation roles mapped: 19; drop %s, raise %s "
                 "(names only, not activated)\n",
                 native.szXAnims[15] ? native.szXAnims[15] : "<null>",
                 native.szXAnims[13] ? native.szXAnims[13] : "<null>");
    const XModel *bindings[11] = {0};
    codol_weapon_effects_t effects = {0};
    unsigned source_effects = 0, native_effects = 0;
    int effect_status = CODOL_LoadMountedWeaponEffects(Cmd_Argv(1), &effects);
    if (effect_status == 1)
      for (i = 0; i < 2; ++i)
        if (effects.names[i]) {
          const FxEffectDef *effect;
          int ready;
          ++source_effects;
          ready = CODOL_LoadEngineNativeEffect(effects.names[i], &effect);
          if (ready == 1)
            ++native_effects;
          Com_Printf(CON_CHANNEL_SYSTEM,
                     "  leading effect slot %u: %s, native status %d\n", i,
                     effects.names[i], ready);
          if (ready != 1)
            audit_effect_graph(effects.names[i]);
        }
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  leading effects: status %d, %u source, %u native; next "
               "dependency byte %u (not activated)\n",
               effect_status, source_effects, native_effects,
               (unsigned)effects.dependency_offset);
    unsigned models = 0, native_models = 0, failed = 0;
    codol_weapon_sounds_t sounds = {0};
    unsigned sound_count = 0;
    int sound_status = CODOL_LoadMountedWeaponSounds(Cmd_Argv(1), &sounds);
    if (sound_status == 1)
      for (i = 0; i < 53; ++i)
        if (sounds.names[i] && *sounds.names[i])
          ++sound_count;
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  leading sound names: status %d, %u populated; next "
               "dependency byte %u (not native aliases)\n",
               sound_status, sound_count, (unsigned)sounds.dependency_offset);
    if (sound_status == 1) {
      unsigned array, counts[2] = {0};
      for (array = 0; array < 2; ++array)
        for (i = 0; i < 31; ++i)
          if (sounds.arrays[array][i] && *sounds.arrays[array][i])
            ++counts[array];
      Com_Printf(CON_CHANNEL_SYSTEM, "  sound arrays: %u/%u populated names\n",
                 counts[0], counts[1]);
    }
    for (i = 0; i < 11; ++i) {
      codol_weapon_model_t model;
      const XModel *native_model;
      int found = CODOL_LoadMountedWeaponModel(Cmd_Argv(1), i, &model);
      if (found == 1) {
        ++models;
        Com_Printf(CON_CHANNEL_SYSTEM, "  leading model slot %u: %s\n", i,
                   model.name);
        if (CODOL_LoadEnginePhysicsXModel(model.name, &native_model) == 1) {
          ++native_models;
          bindings[i] = native_model;
        } else
          ++failed;
      } else if (found < 0)
        ++failed;
    }
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  leading model slots: %u source, %u native, %u failed; native "
               "role binding %d (not activated)\n",
               models, native_models, failed,
               !failed &&
                   CODOL_BindNativeWeaponModels(&weapon, bindings, &native));
    int ready = CODOL_ApplyNativeWeaponTimings(&weapon, &native, &extra);
    int ammo = CODOL_ApplyNativeWeaponAmmo(&weapon, &native);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  native reload schedule: %d, segmented %d, add %d, start "
               "duration/add %d/%d; extra add/empty/empty-alt %d/%d/%d\n",
               ready && ammo, native.bSegmentedReload, native.iReloadAddTime,
               native.iReloadStartTime, native.iReloadStartAddTime,
               extra.reload_add_variant, extra.reload_empty_add,
               extra.reload_empty_add_variant);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  native reload transfer caps: %d, ordinary/start %d/%d\n",
               ammo, native.iReloadAmmoAdd, native.iReloadStartAdd);
    int melee = CODOL_ApplyNativeWeaponMelee(&weapon, &native);
    int damage = CODOL_ApplyNativeWeaponDamage(&weapon, &native);
    int firemode = CODOL_ApplyNativeWeaponFireMode(&weapon, &native);
    int ads = CODOL_ApplyNativeWeaponAds(&weapon, &native);
    int movement = CODOL_ApplyNativeWeaponMovement(&weapon, &native);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  native movement scales: %d, hip/ADS/sprint %.9g/%.9g/%.9g\n",
               movement, native.moveSpeedScale, native.adsMoveSpeedScale,
               native.sprintDurationScale);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  native ADS fields: %d, enabled/rechamber %d/%d, in/out rates "
               "%.9g/%.9g per ms\n",
               ads, native.aimDownSight, native.bRechamberWhileAds,
               native.fOOPosAnimLength[0], native.fOOPosAnimLength[1]);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  native firing mode: %d, type %d, rechamber %d (base "
               "definition only)\n",
               firemode, (int)native.fireType, native.bBoltAction);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  native damage fields: %d, base/min %d/%d, player %d/%d, "
               "falloff %g/%g (base definition only)\n",
               damage, native.damage, native.minDamage, native.playerDamage,
               native.minPlayerDamage, native.fMaxDamageRange,
               native.fMinDamageRange);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  native melee fields: %d, damage %d, delay/time %d/%d, charge "
               "delay/time %d/%d (base definition only)\n",
               melee, native.iMeleeDamage, native.iMeleeDelay,
               native.iMeleeTime, native.meleeChargeDelay,
               native.meleeChargeTime);
    codol_weapon_ammo_names_t ammo_names = {0};
    int ammo_name_status =
        CODOL_LoadMountedWeaponAmmoNames(Cmd_Argv(1), &ammo_names);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  ammo names: status %d; ammo '%s', clip '%s', shared cap "
               "'%s'; next dependency byte %u (indices unregistered)\n",
               ammo_name_status, ammo_names.ammo ? ammo_names.ammo : "<null>",
               ammo_names.clip ? ammo_names.clip : "<null>",
               ammo_names.shared_cap ? ammo_names.shared_cap : "<null>",
               (unsigned)ammo_names.dependency_offset);
    if (ammo_name_status == 1 && CODOL_ApplyNativeWeaponAmmoNames(
                                     &ammo_names, weapon.strings[0], &native))
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  native ammo/clip keys: '%s' / '%s' (not registered)\n",
                 native.szAmmoName, native.szClipName);
    int spread = CODOL_ApplyNativeWeaponSpread(&weapon, &native);
    codol_native_weapon_core_t core = {0};
    int core_status = CODOL_LoadEngineWeaponCore(Cmd_Argv(1), &core);
    if (core_status == 1)
      Com_Printf(
          CON_CHANNEL_SYSTEM,
          "  native sprint in/out: %d/%d ms; retained dive in/out: %d/%d ms\n",
          core.definition.sprintInTime, core.definition.sprintOutTime,
          core.timings.dive_in, core.timings.dive_out);
    if (core_status == 1)
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  native recoil: reduced bullets ADS/hip %d/%d, gun pitch "
                 "ADS %g/%g hip %g/%g\n",
                 core.definition.adsGunKickReducedKickBullets,
                 core.definition.hipGunKickReducedKickBullets,
                 core.definition.fAdsGunKickPitchMin,
                 core.definition.fAdsGunKickPitchMax,
                 core.definition.fHipGunKickPitchMin,
                 core.definition.fHipGunKickPitchMax);
    if (core_status == 1)
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  native starting ammo/first raise: %d / %d ms\n",
                 core.definition.iStartAmmo, core.definition.iFirstRaiseTime);
    if (core_status == 1)
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  native shared ammo cap/clip-only: %d / %d (indices "
                 "unregistered)\n",
                 core.definition.iSharedAmmoCap, core.definition.bClipOnly);
    if (core_status == 1)
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  native hit-location multipliers: head %g, upper torso %g, "
                 "gun %g; retained shield %g\n",
                 core.definition.locationDamageMultipliers[2],
                 core.definition.locationDamageMultipliers[4],
                 core.definition.locationDamageMultipliers[18],
                 core.shield_damage_multiplier);
    if (core_status == 1)
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  native weapon penetration/offhand: %d/%d\n",
                 (int)core.definition.penetrateType,
                 (int)core.definition.offhandClass);
    if (core_status == 1)
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  native weapon type/inventory/class: %d/%d/%d\n",
                 (int)core.definition.weapType,
                 (int)core.definition.inventoryType,
                 (int)core.definition.weapClass);
    unsigned core_anims = 0;
    if (core_status == 1)
      for (i = 0; i < 144; ++i)
        if (core.animation_parts[i])
          ++core_anims;
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  composed native weapon core: %d (registration and remaining "
               "fields pending)\n",
               core_status);
    Com_Printf(
        CON_CHANNEL_SYSTEM,
        "  composed weapon native animations: %u populated slots of 144\n",
        core_anims);
    if (core_status == 1)
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  composed weapon muzzle flashes: view %s, world %s\n",
                 core.definition.viewFlashEffect
                     ? core.definition.viewFlashEffect->name
                     : "<null>",
                 core.definition.worldFlashEffect
                     ? core.definition.worldFlashEffect->name
                     : "<null>");
    if (core_status == 1)
      Com_Printf(
          CON_CHANNEL_SYSTEM,
          "  composed weapon brass effects: %s / %s; last shot %s / %s\n",
          core.definition.viewShellEjectEffect
              ? core.definition.viewShellEjectEffect->name
              : "<null>",
          core.definition.worldShellEjectEffect
              ? core.definition.worldShellEjectEffect->name
              : "<null>",
          core.definition.viewLastShotEjectEffect
              ? core.definition.viewLastShotEjectEffect->name
              : "<null>",
          core.definition.worldLastShotEjectEffect
              ? core.definition.worldLastShotEjectEffect->name
              : "<null>");
    CODOL_FreeNativeWeaponCore(&core);
    Com_Printf(
        CON_CHANNEL_SYSTEM,
        "  native spread fields: %d; standing %g/%g, ADS %g (not activated)\n",
        spread, native.fHipSpreadStandMin, native.hipSpreadStandMax,
        native.fAdsSpread);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  native ammo fields: %d; maximum %d, clip %d, shots %d, fire "
               "time %d (indices unregistered)\n",
               ammo, native.iMaxAmmo, native.iClipSize, native.shotCount,
               native.iFireTime);
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  native timing fields: %d; reload %d/%d, rechamber %d, "
               "drop/raise %d/%d; variants %d/%d/%d (not activated)\n",
               ready, native.iReloadTime, native.iReloadEmptyTime,
               native.iRechamberTime, native.iDropTime, native.iRaiseTime,
               extra.rechamber_variant, extra.reload_variant,
               extra.reload_empty_variant);
    CODOL_FreeNativeWeaponGraphs(&graphs);
  }
}
/* codol_dumplocalize [file]: every mounted LocalizeEntry as KEY<TAB>text, the
 * text as the zone's raw GBK bytes with \\ \t \n \r escaped, in mount order
 * (the first line for a name is the text C1 shows). Written under fs_homepath,
 * default codol_localize.tsv. tools/codol_english/make_table.py reads it as
 * sources/native_localize.tsv: the native loader resolves the zones'
 * de-duplicated name references exactly, where the Python zone reader only
 * guesses them, and its guesses had paired most announcer subtitle names
 * (SUBTITLE_*_1MC_*) with another line's text. */
typedef struct {
  fileHandle_t file;
  int written;
  int failed;
} localize_dump_t;
static int CODOL_DumpLocalizeLine(void *context, const char *name,
                                  const char *value) {
  localize_dump_t *dump = (localize_dump_t *)context;
  char line[4096];
  size_t n = 0;
  const char *c;
  for (c = name; *c && n < sizeof(line) - 8; ++c)
    line[n++] = *c;
  line[n++] = '\t';
  for (c = value; *c && n < sizeof(line) - 8; ++c) {
    char e = *c == '\\'   ? '\\'
             : *c == '\t' ? 't'
             : *c == '\n' ? 'n'
             : *c == '\r' ? 'r'
                          : 0;
    if (e) {
      line[n++] = '\\';
      line[n++] = e;
    } else
      line[n++] = *c;
  }
  if (*c) {
    dump->failed = 1;
    return 0;
  }
  line[n++] = '\n';
  if (FS_Write(line, (int)n, dump->file) != (int)n) {
    dump->failed = 1;
    return 0;
  }
  ++dump->written;
  return 1;
}
/* codol_dumprawfile <name> <file>: a mounted rawfile (scripts, tables) written
 * out as stored */
static void CODOL_DumpRawFile_f(void) {
  const codol_engine_rawfile_t *raw = NULL;
  FILE *f;
  int status;
  if (Cmd_Argc() != 3) {
    Com_Printf(CON_CHANNEL_SYSTEM, "Usage: codol_dumprawfile <name> <file>\n");
    return;
  }
  status = CODOL_LoadEngineRawFile(Cmd_Argv(1), &raw);
  if (status != 1 || !raw || !raw->buffer || raw->len < 0) {
    Com_Printf(CON_CHANNEL_SYSTEM,
               "codol_dumprawfile: '%s' did not resolve (%d)\n", Cmd_Argv(1),
               status);
    return;
  }
  if (!(f = fopen(Cmd_Argv(2), "wb"))) {
    Com_Printf(CON_CHANNEL_SYSTEM, "codol_dumprawfile: cannot write %s\n",
               Cmd_Argv(2));
    return;
  }
  fwrite(raw->buffer, 1, (size_t)raw->len, f);
  fclose(f);
  Com_Printf(CON_CHANNEL_SYSTEM, "codol_dumprawfile: %s, %d bytes -> %s\n",
             Cmd_Argv(1), raw->len, Cmd_Argv(2));
}
static void CODOL_DumpLocalize_f(void) {
  const char *file = Cmd_Argc() > 1 ? Cmd_Argv(1) : "codol_localize.tsv";
  localize_dump_t dump = {0};
  const char *c;
  int visited;
  for (c = file; *c; ++c)
    if (!((*c >= 'a' && *c <= 'z') || (*c >= 'A' && *c <= 'Z') ||
          (*c >= '0' && *c <= '9') || *c == '_' || *c == '-' || *c == '.'))
      break;
  if (!*file || *c || file[0] == '.') {
    Com_Printf(CON_CHANNEL_SYSTEM,
               "usage: codol_dumplocalize [file name under fs_homepath]\n");
    return;
  }
  dump.file = FS_SV_FOpenFileWrite(file);
  if (!dump.file) {
    Com_Printf(CON_CHANNEL_SYSTEM, "codol_dumplocalize: cannot write %s\n",
               file);
    return;
  }
  visited = CODOL_EnumerateMountedLocalize(CODOL_DumpLocalizeLine, &dump);
  FS_FCloseFile(dump.file);
  if (visited < 0 || dump.failed)
    Com_Printf(CON_CHANNEL_SYSTEM,
               "codol_dumplocalize: stopped after %d entries (write failed or "
               "text too long)\n",
               dump.written);
  else
    Com_Printf(CON_CHANNEL_SYSTEM,
               "codol_dumplocalize: %d localize entries written to %s\n",
               dump.written, file);
}
static void CODOL_CheckWeaponRegistry_f(void) {
  const codol_weapon_registry_t *registry;
  unsigned count = 0;
  int ammo, clip;
  if (!CODOL_RefreshServerWeaponRegistry()) {
    Com_Printf(CON_CHANNEL_SYSTEM, "CoDOL weapon registry unavailable: %s\n",
               CODOL_ServerWeaponRegistryError());
    return;
  }
  registry = CODOL_ServerWeaponRegistry();
  while (CODOL_GetWeaponKeys(registry, count, &ammo, &clip))
    ++count;
  Com_Printf(CON_CHANNEL_SYSTEM,
             "CoDOL weapon registry ready: %u definitions from "
             "published/inherited names\n",
             count);
  Com_Printf(CON_CHANNEL_SYSTEM, "CoDOL native weapon mapping: %s\n",
             CODOL_RefreshServerWeaponMappings()
                 ? "ready"
                 : "unresolved native definitions");
}
static void CODOL_CheckStructured_f(void) {
  codol_structured_schema_t schema = {0};
  unsigned i, j, k;
  int status = CODOL_LoadMountedStructuredSchema(Cmd_Argv(1), &schema);
  Com_Printf(CON_CHANNEL_SYSTEM, "CoDOL structured schema status %d\n", status);
  if (status == 1)
    for (i = 0; i < schema.count; ++i) {
      const codol_structured_definition_t *d = schema.definitions + i;
      Com_Printf(CON_CHANNEL_SYSTEM, "  %s version %u size %u structs %u\n",
                 schema.name, d->version, (unsigned)d->layout.record_size,
                 d->struct_count);
      if (Cmd_Argc() > 2) {
        codol_structured_path_t path[32];
        codol_structured_field_t field;
        int count = Cmd_Argc() - 2, valid = count <= 32, n;
        for (n = 0; valid && n < count; ++n) {
          const char *arg = Cmd_Argv(n + 2);
          path[n] = (codol_structured_path_t){arg, 0};
          if (arg[0] == '#') {
            const char *digit = arg + 1;
            uint64_t index = 0;
            if (!*digit)
              valid = 0;
            for (; valid && *digit; ++digit) {
              if (*digit < '0' || *digit > '9') {
                valid = 0;
                break;
              }
              index = index * 10 + (unsigned)(*digit - '0');
              if (index > INT32_MAX)
                valid = 0;
            }
            path[n] = (codol_structured_path_t){NULL, (int32_t)index};
          }
        }
        if (valid &&
            CODOL_ResolveStructuredField(d, path, (size_t)count, &field))
          Com_Printf(CON_CHANNEL_SYSTEM,
                     "  resolved type %u/%u logical %u mapped %u\n",
                     field.type.kind, field.type.index, field.logical_index,
                     field.mapped_address);
        else
          Com_Printf(CON_CHANNEL_SYSTEM, "  structured path rejected\n");
        continue;
      }
      for (j = 0; j < d->struct_count; ++j)
        for (k = 0; k < d->structs[j].count; ++k) {
          const codol_structured_property_t *p = d->structs[j].properties + k;
          Com_Printf(CON_CHANNEL_SYSTEM,
                     "  struct %u field %s type %u/%u logical %u\n", j, p->name,
                     p->type.kind, p->type.index, p->logical_index);
        }
    }
  CODOL_FreeStructuredSchema(&schema);
}
static void CODOL_CheckProfile_f(void) {
  codol_structured_schema_t schema = {0};
  codol_structured_path_t path;
  const char *digit = Cmd_Argv(1);
  unsigned client = 0;
  uint32_t value;
  if (Cmd_Argc() != 4 || !*digit) {
    Com_Printf(
        CON_CHANNEL_SYSTEM,
        "usage: codol_checkprofile <client> <schema> <root scalar field>\n");
    return;
  }
  for (; *digit; ++digit) {
    if (*digit < '0' || *digit > '9' || client > 3) {
      Com_Printf(CON_CHANNEL_SYSTEM, "invalid profile client\n");
      return;
    }
    client = client * 10 + (unsigned)(*digit - '0');
  }
  if (client >= 32) {
    Com_Printf(CON_CHANNEL_SYSTEM, "invalid profile client\n");
    return;
  }
  path = (codol_structured_path_t){Cmd_Argv(3), 0};
  if (CODOL_LoadMountedStructuredSchema(Cmd_Argv(2), &schema) == 1 &&
      CODOL_ClientProfileScalar(client, &schema, &path, 1, &value))
    Com_Printf(CON_CHANNEL_SYSTEM, "CoDOL profile client %u field %s bits %u\n",
               client, path.name, value);
  else
    Com_Printf(CON_CHANNEL_SYSTEM, "CoDOL profile query rejected\n");
  CODOL_FreeStructuredSchema(&schema);
}
/* Explicit operator-selected storage record. This diagnostic does not bind a
 * connection's claimed XUID to an account or expose profile data to GSC. */
static void CODOL_CheckChallenge_f(void) {
  codol_structured_schema_t schema = {0};
  const codol_engine_table_t *table = NULL;
  uint64_t uid = 0;
  const char *p;
  uint8_t *profile;
  int stage, status;
  if (Cmd_Argc() != 4 || !*(p = Cmd_Argv(2))) {
    Com_Printf(CON_CHANNEL_SYSTEM, "usage: codol_checkchallenge <profile "
                                   "directory> <decimal uid> <challenge>\n");
    return;
  }
  for (; *p; ++p) {
    unsigned digit = (unsigned char)*p - '0';
    if (digit > 9 || uid > (UINT64_MAX - digit) / 10) {
      Com_Printf(CON_CHANNEL_SYSTEM, "invalid profile uid\n");
      return;
    }
    uid = uid * 10 + digit;
  }
  profile = malloc(32768);
  if (!profile)
    return;
  status = CODOL_ReadSecureProfile(Cmd_Argv(1), uid, 1, NULL, profile, 32768);
  if (status == 1 &&
      CODOL_LoadMountedStructuredSchema("mp/playersecuredata.def", &schema) ==
          1 &&
      CODOL_LoadEngineStringTable("mp/allChallengesTable.csv", &table) == 1 &&
      CODOL_ProfileChallengeState(profile, 32768, &schema, table, Cmd_Argv(3),
                                  &stage))
    Com_Printf(CON_CHANNEL_SYSTEM, "CoDOL stored challenge %s IW4 stage %d\n",
               Cmd_Argv(3), stage);
  else
    Com_Printf(CON_CHANNEL_SYSTEM,
               "CoDOL stored challenge query rejected (storage %d)\n", status);
  CODOL_FreeStructuredSchema(&schema);
  free(profile);
}
static void CODOL_CheckExperience_f(void) {
  codol_structured_schema_t schema = {0};
  const codol_engine_table_t *table = NULL;
  uint8_t *profile;
  int stored_rank, total, rank, status;
  if (Cmd_Argc() != 2) {
    Com_Printf(CON_CHANNEL_SYSTEM, "usage: codol_checkexperience <profile "
                                   "directory containing mpdata_s>\n");
    return;
  }
  profile = malloc(32768);
  if (!profile)
    return;
  status = CODOL_ReadSecureProfile(Cmd_Argv(1), 0, 0, NULL, profile, 32768);
  if (status == 1 &&
      CODOL_LoadMountedStructuredSchema("mp/playersecuredata.def", &schema) ==
          1 &&
      CODOL_LoadEngineStringTable("mp/rankTable.csv", &table) == 1 &&
      CODOL_ProfileExperience(profile, 32768, &schema, table, &stored_rank,
                              &total) &&
      CODOL_RankForExperience(table, total, &rank))
    Com_Printf(CON_CHANNEL_SYSTEM,
               "CoDOL stored rank %d total XP %d experience rank %d\n",
               stored_rank, total, rank);
  else
    Com_Printf(CON_CHANNEL_SYSTEM,
               "CoDOL stored experience query rejected (storage %d)\n", status);
  CODOL_FreeStructuredSchema(&schema);
  free(profile);
}
static void CODOL_CheckUnlock_f(void) {
  codol_structured_schema_t schema = {0};
  const codol_engine_table_t *unlocks = NULL, *ranks = NULL, *challenges = NULL;
  uint8_t *profile;
  int status, unlocked;
  cvar_t *root;
  if (Cmd_Argc() != 3) {
    Com_Printf(
        CON_CHANNEL_SYSTEM,
        "usage: codol_checkunlock <directory containing mpdata_s> <item>\n");
    return;
  }
  profile = malloc(32768);
  if (!profile)
    return;
  status = CODOL_ReadSecureProfile(Cmd_Argv(1), 0, 0, NULL, profile, 32768);
  if (status != 1 || CODOL_LoadMountedStructuredSchema(
                         "mp/playersecuredata.def", &schema) != 1)
    goto reject;
  status = CODOL_LoadEngineStringTable("mp/unlocktable.csv", &unlocks);
  root = Cvar_FindVar("codol_scriptPath");
  if (!status && root)
    status = CODOL_LoadReferenceStringTable(root->string, "mp/unlocktable.csv",
                                            &unlocks);
  if (status != 1 ||
      CODOL_LoadEngineStringTable("mp/rankTable.csv", &ranks) != 1 ||
      CODOL_LoadEngineStringTable("mp/allChallengesTable.csv", &challenges) !=
          1 ||
      !CODOL_ProfileItemUnlocked(profile, 32768, &schema, unlocks, ranks,
                                 challenges, Cmd_Argv(2), &unlocked))
    goto reject;
  Com_Printf(CON_CHANNEL_SYSTEM, "CoDOL stored item %s unlocked %d\n",
             Cmd_Argv(2), unlocked);
  goto done;
reject:
  Com_Printf(CON_CHANNEL_SYSTEM, "CoDOL stored unlock query rejected\n");
done:
  CODOL_FreeStructuredSchema(&schema);
  free(profile);
}
static void CODOL_BindProfile_f(void) {
  const char *p;
  unsigned client = 0;
  uint64_t uid = 0;
  uint8_t *profile;
  codol_structured_schema_t schema = {0};
  int ok = 0;
  if (Cmd_Argc() != 4 || !*(p = Cmd_Argv(1)))
    goto usage;
  for (; *p; ++p) {
    if (*p < '0' || *p > '9' || client > 3)
      goto usage;
    client = client * 10 + (*p - '0');
  }
  if (client >= 32 || svs.clients[client].state < CS_CONNECTED)
    goto usage;
  p = Cmd_Argv(3);
  if (!*p)
    goto usage;
  for (; *p; ++p) {
    unsigned d = (unsigned char)*p - '0';
    if (d > 9 || uid > (UINT64_MAX - d) / 10)
      goto usage;
    uid = uid * 10 + d;
  }
  if (!uid)
    goto usage;
  profile = malloc(32768);
  if (!profile)
    return;
  if (CODOL_ReadSecureProfile(Cmd_Argv(2), uid, 1, NULL, profile, 32768) == 1 &&
      CODOL_LoadMountedStructuredSchema("mp/playersecuredata.def", &schema) ==
          1)
    ok = CODOL_AttachClientSecureProfile(client, uid, profile, 32768, &schema);
  if (ok)
    CODOL_LoadClientProgress(client, uid);
  /* As the connect-time bind does (CODOL_AutoBindClientSecureProfile): the
   * bound profile is what this slot arrives with, so the match report owes
   * the lobby whatever the scripts add on top. Without the row a test client
   * bound here could earn progress that no report ever carried. */
  if (ok)
    CODOL_MatchReportClientAttached(client, uid);
  CODOL_FreeStructuredSchema(&schema);
  free(profile);
  Com_Printf(CON_CHANNEL_SYSTEM, "CoDOL secure profile binding client %u: %s\n",
             client, ok ? "ready" : "rejected");
  return;
usage:
  Com_Printf(CON_CHANNEL_SYSTEM,
             "usage: codol_bindprofile <connected client 0..31> <profile "
             "directory> <nonzero decimal uid>\n");
}
static void CODOL_CheckCharacterVariant_f(void) {
  const codol_engine_table_t *table = NULL;
  const char *value = NULL, *gender, *faction;
  unsigned g, f, row = 0;
  int status;
  if (Cmd_Argc() != 7)
    goto usage;
  gender = Cmd_Argv(3);
  faction = Cmd_Argv(4);
  if (!strcmp(gender, "m"))
    g = 0;
  else if (!strcmp(gender, "f"))
    g = 1;
  else
    goto usage;
  if (!strcmp(faction, "tf"))
    f = 0;
  else if (!strcmp(faction, "sc"))
    f = 1;
  else if (!strcmp(faction, "zm"))
    f = 2;
  else
    goto usage;
  status = CODOL_LoadEngineStringTable(Cmd_Argv(1), &table);
  if (status != 1) {
    Com_Printf(CON_CHANNEL_SYSTEM, "CoDOL character table unavailable (%d)\n",
               status);
    return;
  }
  status = CODOL_CharacterVariant(table, Cmd_Argv(2), "model", g, f,
                                  Cmd_Argv(5), Cmd_Argv(6), &row, &value);
  if (status == 1)
    Com_Printf(CON_CHANNEL_SYSTEM,
               "CoDOL character variant %s: row %u model %s\n", Cmd_Argv(2),
               row, value);
  else
    Com_Printf(CON_CHANNEL_SYSTEM, "CoDOL character variant %s: %s\n",
               Cmd_Argv(2), status ? "invalid" : "absent");
  return;
usage:
  Com_Printf(CON_CHANNEL_SYSTEM, "usage: codol_checkcharvariant <table> <item> "
                                 "<m|f> <tf|sc|zm> <camo> <skin>\n");
}
static void CODOL_CheckCharacter_f(void) {
  codol_structured_schema_t schema = {0};
  const codol_structured_definition_t *def = NULL;
  codol_character_composition_t result;
  codol_structured_field_t field;
  codol_structured_path_t path[] = {
      {"characterClasses", 0}, {NULL, 0}, {"slots", 0}, {NULL, 4}};
  uint8_t *profile = NULL;
  char *end;
  unsigned long id;
  unsigned i, g;
  int ready = 0;
  const char *faction, *gender;
  if (Cmd_Argc() != 6)
    goto usage;
  faction = Cmd_Argv(2);
  gender = Cmd_Argv(3);
  if (strcmp(faction, "tf") && strcmp(faction, "sc") && strcmp(faction, "zm"))
    goto usage;
  if (!strcmp(gender, "m"))
    g = 0;
  else if (!strcmp(gender, "f"))
    g = 1;
  else
    goto usage;
  if (strlen(Cmd_Argv(4)) != 3)
    goto usage;
  id = strtoul(Cmd_Argv(1), &end, 10);
  if (!*Cmd_Argv(1) || *end || !id || id > 32767)
    goto usage;
  if (CODOL_LoadMountedStructuredSchema("mp/playerdata.def", &schema) != 1)
    goto done;
  for (i = 0; i < schema.count; ++i)
    if (schema.definitions[i].version == 220 &&
        schema.definitions[i].checksum == 0xe4fd5218)
      def = &schema.definitions[i];
  if (!def || !CODOL_ResolveStructuredField(def, path, 4, &field) ||
      field.type.kind != 9)
    goto done;
  profile = calloc(32768, 1);
  if (!profile)
    goto done;
  for (i = 0; i < 4; ++i) {
    profile[4 + i] = (uint8_t)(def->version >> (8 * i));
    profile[8 + i] = (uint8_t)(def->checksum >> (8 * i));
  }
  if (!CODOL_StructuredWriteScalar(&def->layout, 9, field.logical_index,
                                   profile + 4, 32764, (uint32_t)id))
    goto done;
  ready = CODOL_ComposeProfileCharacter(profile, 32768, &schema, faction, g,
                                        Cmd_Argv(4), Cmd_Argv(5), 0, &result);
  if (ready)
    for (i = 0; i < 18; ++i)
      Com_Printf(
          CON_CHANNEL_SYSTEM, "CoDOL composed slot %u item %u model %s\n", i,
          result.items[i], result.models[i] ? result.models[i] : "<none>");
done:
  Com_Printf(CON_CHANNEL_SYSTEM,
             "CoDOL synthetic character %lu faction %s name resolution %s\n",
             id, faction, ready ? "complete" : "rejected");
  free(profile);
  CODOL_FreeStructuredSchema(&schema);
  return;
usage:
  Com_Printf(CON_CHANNEL_SYSTEM,
             "usage: codol_checkcharacter <head item ID> <tf|sc|zm> <m|f> "
             "<camo> <skin> (synthetic profile; rig selector 0; names only)\n");
}
/* Explicit operator-only A/B probe, never a map-start override. These are
 * C1 renderer registration values versus the captured team lobby values. */
static void CODOL_ShadowCompare_f(void) {
  char *end;
  long client;
  const char *mode;
  if (Cmd_Argc() != 3) {
    Com_Printf(CON_CHANNEL_SERVER,
               "usage: codol_shadowcompare <client> <defaults|lobby>\n");
    return;
  }
  client = strtol(Cmd_Argv(1), &end, 10);
  mode = Cmd_Argv(2);
  if (!*Cmd_Argv(1) || *end || client < 0 || client >= sv_maxclients->integer ||
      svs.clients[client].state != CS_ACTIVE ||
      svs.clients[client].netchan.remoteAddress.type == NA_BOT ||
      (strcmp(mode, "defaults") && strcmp(mode, "lobby")))
    return;
  SV_GameSendServerCommand((int)client, 1,
                           !strcmp(mode, "defaults") ? "s 1611 \"1.5\""
                                                     : "s 1611 \"2\"");
  SV_GameSendServerCommand((int)client, 1,
                           !strcmp(mode, "defaults") ? "s 1612 \"4\""
                                                     : "s 1612 \"0.125\"");
  Com_Printf(
      CON_CHANNEL_SERVER,
      "CoDOL shadow comparison client %ld: %s (temporary client dvars)\n",
      client, mode);
}

/* Serialized CoDOL WeaponDef offsets whose value both sides of prediction
 * consume, with the C1 reader that proves the role. PMOVE marks the ones the
 * movement/bob integrators read every frame: if the server's copy of one of
 * these differs from the client's bg_weaponDefs entry, the two pmoves diverge
 * and the snapshot's forced-origin group (which also republishes ps->bobCycle)
 * yanks the view. Keep this list in step with src/codol/weapon/
 * codol_weapon_native.c, which is what actually converts these bytes. */
static const struct {
  unsigned offset;
  unsigned pmove;
  const char *name;
} codol_weapondef_offsets[] = {
    {0x670, 1,
     "moveSpeedScale (PM_CmdScale 0x41023f; bobCycle divisor 0x413734)"},
    {0x674, 1,
     "adsMoveSpeedScale (PM_CmdScale 0x410266; bobCycle divisor 0x413749)"},
    {0x678, 1, "sprintDurationScale (BG_GetMaxSprintTime 0x40e9e6)"},
    {0x694, 1,
     "overlayReticle (BG_CanHoldBreath 0x421f00; scope-bob gate 0x424d90)"},
    {0x6ec, 0, "adsSwayMaxAngle"},
    {0x6f0, 0, "hipSwayMaxAngle"},
    {0x6f4, 0, "adsSwaySpeed"},
    {0x6f8, 0, "hipSwaySpeed"},
    {0x6fc, 0, "swayCrouchScale"},
    {0x700, 0, "swayProneScale"},
    {0x714, 0, "adsSteadySwayDelay (BG_GetAdsSteadySwayAngle 0x422e20)"},
    {0x944, 0, "zoomFov level 0 (view 0x4716ea)"},
    {0x948, 1,
     "zoomFov level 1 (PM_UpdateVariableZoom 0x4184e2; non-zero = variable "
     "zoom)"},
    {0x94c, 1, "zoomFov level 2 (PM_UpdateVariableZoom 0x4184e2)"},
    {0x718, 0, "adsSteadySwayRamp (BG_GetAdsSteadySwayAngle 0x422e20)"},
    {0xa28, 0, "adsInRate per ms (0x418798)"},
    {0xa2c, 0, "adsOutRate per ms (0x4187af)"},
    {0xbc3, 0, "crosshairColourGate"},
    {0xbc8, 1, "aimDownSight (0x418655)"},
    {0xbc9, 0, "bRechamberWhileAds (0x4186e1)"},
    {0xbcf, 0, "adsFireOnly (0x4186fb)"}};
static const char *codol_weapondef_offset_name(unsigned offset,
                                               unsigned *pmove) {
  unsigned k;
  if (pmove)
    *pmove = 0;
  for (k = 0;
       k < sizeof codol_weapondef_offsets / sizeof *codol_weapondef_offsets;
       ++k)
    if (codol_weapondef_offsets[k].offset == offset) {
      if (pmove)
        *pmove = codol_weapondef_offsets[k].pmove;
      return codol_weapondef_offsets[k].name;
    }
  return "";
}
/* Every type-43 attachment override C1 will apply to one base weapon.
 * C1 BG_BuildCustomWeaponDef 0x00421590 copies the base definition
 * (rep movsd 0x004216c4, 0xbfc bytes) and then, for each attachment named in
 * the "*a <base> <flag> [<item> <variant>]*" configstring, resolves
 * bg_attachIdx[base<<8 | item] (0x00421833) and applies that definition's
 * count (+4) entries of {offset, type, value} (+8) through 0x004208e0:
 * kinds >= 0x10 other than 0x27 are a straight dword store to
 * weaponDef + offset (0x0042098d/0x00420990); lower kinds parse the string
 * value; 0x27 appends a hide tag. The offsets are CoDOL WeaponDef offsets and
 * belong to the shipped attachment asset, not to anything this server emits -
 * this command exists so the composed definition the CLIENT builds can be
 * predicted from the server's own mounted zone images. */
static void CODOL_CheckAttachments_f(void) {
  const char *weapon;
  unsigned item, printed = 0, rows = 0, pmove = 0;
  if (Cmd_Argc() < 2) {
    Com_Printf(
        CON_CHANNEL_SERVER,
        "Usage: codol_checkattachments <base weapon> [item index ...]\n");
    return;
  }
  weapon = Cmd_Argv(1);
  for (item = 0; item < 256; ++item) {
    codol_mounted_weapon_attachment_t attachment;
    const char *asset = NULL;
    unsigned entry, selected = Cmd_Argc() > 2 ? 0u : 1u, argument;
    for (argument = 2; argument < (unsigned)Cmd_Argc(); ++argument)
      if ((unsigned)atoi(Cmd_Argv((int)argument)) == item)
        selected = 1;
    if (!selected)
      continue;
    if (CODOL_ComposedAttachmentAssetName(weapon, item, &asset) != 1 || !asset)
      continue;
    ++rows;
    if (CODOL_LoadMountedWeaponAttachment(asset, &attachment) != 1) {
      Com_Printf(CON_CHANNEL_SERVER, "  item %3u -> %s: NOT MOUNTED\n", item,
                 asset);
      continue;
    }
    Com_Printf(CON_CHANNEL_SERVER, "  item %3u -> %s (%u overrides)\n", item,
               asset, attachment.count);
    for (entry = 0; entry < attachment.count; ++entry) {
      uint32_t offset, type, value;
      float number;
      unsigned is_pmove;
      const char *label;
      memcpy(&offset, attachment.entries + 12u * entry, 4);
      memcpy(&type, attachment.entries + 12u * entry + 4u, 4);
      memcpy(&value, attachment.entries + 12u * entry + 8u, 4);
      memcpy(&number, &value, 4);
      label = codol_weapondef_offset_name(offset, &is_pmove);
      if (is_pmove)
        ++pmove;
      Com_Printf(CON_CHANNEL_SERVER,
                 "      +0x%03x type %2u value %u (0x%08x, %.4f) %s%s%s\n",
                 offset, type, value, value, number,
                 attachment.texts && attachment.texts[entry]
                     ? attachment.texts[entry]
                     : "",
                 label, is_pmove ? "  <== PMOVE INPUT" : "");
      ++printed;
    }
    CODOL_FreeMountedWeaponAttachment(&attachment);
  }
  Com_Printf(CON_CHANNEL_SERVER,
             "CoDOL attachments for %s: %u legal rows, %u override entries, %u "
             "of them pmove inputs\n",
             weapon, rows, printed, pmove);
}

/* What BG_GetWeaponDef(ps->weapon) actually hands this server's pmove, for one
 * base or composed weapon name, beside the serialized bytes it was converted
 * from. The client runs the same two functions over its own bg_weaponDefs
 * entry, so this is the server half of the comparison tools/codol_bob_probe.py
 * takes from the live C1 process. */
static void CODOL_CheckPmoveWeapon_f(void) {
  const struct WeaponDef *def = NULL, *base = NULL;
  const codol_composed_weapon_t *record = NULL;
  codol_mounted_weapon_t mounted;
  const char *name, *base_name;
  unsigned k;
  int composed, status;
  if (Cmd_Argc() < 2) {
    Com_Printf(
        CON_CHANNEL_SERVER,
        "Usage: codol_checkpmovedef <weapon name>            (e.g. "
        "cheytac_mp)\n"
        "       codol_checkpmovedef \"*a 11 11 69 20 ...\"     (a composed "
        "name)\n"
        "Prints the +0x670/+0x674/+0x678/+0x694 this server's PM_CmdScale and\n"
        "ps->bobCycle divisor consume, and the mounted image they came "
        "from.\n");
    return;
  }
  name = Cmd_Argv(1);
  composed = name[0] == '*';
  status = composed ? CODOL_LoadComposedWeapon(name, &def)
                    : CODOL_LoadMountedNativeWeapon(
                          name, CODOL_LoadEngineWeaponCore, &def);
  if (status != 1 || !def) {
    Com_Printf(CON_CHANNEL_SERVER,
               "codol_checkpmovedef: '%s' did not resolve (%d) %s\n", name,
               status, composed ? CODOL_ComposedWeaponError() : "");
    return;
  }
  base = def;
  if (composed && CODOL_ComposedWeaponBaseDefinition(def, &base) == 1 && base) {
    int adjusted = 0;
    CODOL_ComposedWeaponAdjusted(def, &adjusted);
    CODOL_ComposedWeaponRecord(def, &record);
    Com_Printf(
        CON_CHANNEL_SERVER,
        "composed '%s' over base '%s', attachment overrides applied: %s\n",
        def->szInternalName ? def->szInternalName : "?",
        base->szInternalName ? base->szInternalName : "?",
        adjusted ? "yes" : "NO");
  } else
    base = def;
  {
    /* Akimbo evidence: C1 dual wields a weapon whose definition byte
     * +0xbd5 is set (0x419d51); a rof_akimbo pair's weaponattach asset
     * (akimbo_de, akimbo_usp, ...) is what sets it on a composed pistol.
     * The client draws the second gun itself from that same definition. */
    int dual = 0;
    const char *world = NULL, *view = NULL;
    if (!CODOL_GetNativeWeaponDualWield(def, &dual))
      dual = -1;
    if (composed)
      CODOL_ComposedWeaponBaseArt(def, &world, &view);
    Com_Printf(
        CON_CHANNEL_SERVER,
        "  dual wield (+0xbd5) %d  recipe world model %s  view model %s\n",
        dual, world ? world : "-", view ? view : "-");
    /* The native effect bindings the definition carries (null = none or
     * unresolved; the loader warns once for the latter). */
    Com_Printf(CON_CHANNEL_SERVER,
               "  bound effects: explosion %s  view flash %s  world flash %s\n",
               def->projExplosionEffect && def->projExplosionEffect->name
                   ? def->projExplosionEffect->name
                   : "-",
               def->viewFlashEffect && def->viewFlashEffect->name
                   ? def->viewFlashEffect->name
                   : "-",
               def->worldFlashEffect && def->worldFlashEffect->name
                   ? def->worldFlashEffect->name
                   : "-");
  }
  /* The converted definition: exactly what BG_GetWeaponDef hands pmove. */
  Com_Printf(CON_CHANNEL_SERVER,
             "  converted WeaponDef: moveSpeedScale %.9g  adsMoveSpeedScale "
             "%.9g  sprintDurationScale %.9g  aimDownSight %d\n",
             def->moveSpeedScale, def->adsMoveSpeedScale,
             def->sprintDurationScale, def->aimDownSight);
  {
    /* The composed zoom FOVs the variable-zoom step cycles through. */
    float fov[3];
    if (CODOL_GetNativeWeaponZoomFov(def, fov))
      Com_Printf(CON_CHANNEL_SERVER,
                 "  composed zoomFov (+0x944..+0x94c): %.9g %.9g %.9g\n",
                 fov[0], fov[1], fov[2]);
    else
      Com_Printf(CON_CHANNEL_SERVER, "  composed zoomFov: no native core\n");
  }
  /* The serialized base image those came from, straight out of the archive
   * find_dependency_definition selected. A composed name's own image is the
   * base image with this name's attachment entries applied, so the two lines
   * differ exactly by the overrides codol_checkattachments lists. */
  base_name = base && base->szInternalName ? base->szInternalName : name;
  if (CODOL_LoadMountedWeapon(base_name, &mounted) == 1 && mounted.asset.data &&
      mounted.asset.size >= 0xbfcu) {
    Com_Printf(CON_CHANNEL_SERVER, "  mounted image of '%s' (%u bytes):\n",
               base_name, (unsigned)mounted.asset.size);
    for (k = 0;
         k < sizeof codol_weapondef_offsets / sizeof *codol_weapondef_offsets;
         ++k) {
      unsigned offset = codol_weapondef_offsets[k].offset;
      uint32_t word;
      float number;
      if (offset + 4u > mounted.asset.size)
        continue;
      memcpy(&word, mounted.asset.data + offset, 4);
      memcpy(&number, &word, 4);
      Com_Printf(CON_CHANNEL_SERVER,
                 "    +0x%03x = %.9g (u32 %u, byte %u) %s%s\n", offset, number,
                 word, mounted.asset.data[offset],
                 codol_weapondef_offsets[k].name,
                 codol_weapondef_offsets[k].pmove ? "  <== PMOVE INPUT" : "");
    }
  } else
    Com_Printf(CON_CHANNEL_SERVER, "  mounted image of '%s': NOT READABLE\n",
               base_name);
  if (record) {
    unsigned a;
    Com_Printf(CON_CHANNEL_SERVER, "  attachment items (%u):", record->count);
    for (a = 0; a < record->count && a < CODOL_COMPOSED_ATTACHMENTS; ++a) {
      const char *item = NULL, *asset = NULL;
      CODOL_ComposedAttachmentItemName(record->items[a], &item);
      CODOL_ComposedAttachmentAssetName(base_name, record->items[a], &asset);
      Com_Printf(CON_CHANNEL_SERVER, " %u(%s->%s)", record->items[a],
                 item ? item : "?", asset ? asset : "none");
    }
    Com_Printf(CON_CHANNEL_SERVER,
               "\n  run `codol_checkattachments %s` for every override entry\n",
               base_name);
  }
}

/* codol_trace x y z x2 y2 z2 [mask]: a standing player's capsule (30 x 30 x 70)
 * traced from one point to the other through the world and its entities, as the
 * server's movement sees it (default mask 0x2810011, C1's MASK_PLAYERSOLID).
 * For checking a converted map's collision at a spot a player reports (walked
 * through a wall, fell through a floor). */
static void CODOL_Trace_f(void) {
  vec3_t start, end, hit;
  vec3_t mins = {-15.0f, -15.0f, 0.0f}, maxs = {15.0f, 15.0f, 70.0f};
  trace_t tr;
  int i, mask = 0x2810011;
  if (Cmd_Argc() < 7) {
    Com_Printf(
        CON_CHANNEL_SYSTEM,
        "Usage: codol_trace x y z x2 y2 z2 [mask] [half-width; 0 = a point]\n");
    return;
  }
  if (Cmd_Argc() > 8) {
    float w = (float)atof(Cmd_Argv(8));
    mins[0] = mins[1] = -w;
    maxs[0] = maxs[1] = w;
    mins[2] = w > 0 ? 0.0f : 0.0f;
    maxs[2] = w > 0 ? 70.0f : 0.0f;
  }
  for (i = 0; i < 3; ++i) {
    start[i] = (float)atof(Cmd_Argv(1 + i));
    end[i] = (float)atof(Cmd_Argv(4 + i));
  }
  if (Cmd_Argc() > 7)
    mask = (int)strtoul(Cmd_Argv(7), NULL, 0);
  memset(&tr, 0, sizeof(tr));
  G_TraceCapsule(&tr, start, mins, maxs, end, 1023, mask);
  for (i = 0; i < 3; ++i)
    hit[i] = start[i] + tr.fraction * (end[i] - start[i]);
  Com_Printf(CON_CHANNEL_SYSTEM,
             "codol_trace: fraction %.3f at (%.1f %.1f %.1f) normal (%.2f %.2f "
             "%.2f) startsolid %d allsolid %d sflags %#x cflags %#x "
             "hittype %d id %u material %s\n",
             tr.fraction, hit[0], hit[1], hit[2], tr.normal[0], tr.normal[1],
             tr.normal[2], tr.startsolid, tr.allsolid, tr.sflags, tr.cflags,
             (int)tr.hitType, tr.hitId, tr.material ? tr.material : "-");
}

/* codol_leafbrushes x y z [brush]: the collision leaf of a point and every
 * brush its leaf-brush tree reaches (count > 0: a brush list; count < 0: node +
 * 1 holds the brushes across the split, then both children), as the server
 * loaded them. */
#include "cm_local.h"
static void CODOL_LeafBrushes_f(void) {
  vec3_t p;
  int leaf, i, want = -1, found = 0, total = 0;
  unsigned stack[512], top = 0, visited = 0;
  static unsigned char seen[65536];
  if (Cmd_Argc() < 4) {
    Com_Printf(CON_CHANNEL_SYSTEM, "Usage: codol_leafbrushes x y z [brush]\n");
    return;
  }
  for (i = 0; i < 3; ++i)
    p[i] = (float)atof(Cmd_Argv(1 + i));
  if (Cmd_Argc() > 4)
    want = atoi(Cmd_Argv(4));
  leaf = CM_PointLeafnum(p);
  if (leaf < 0 || (unsigned)leaf >= cm.numLeafs) {
    Com_Printf(CON_CHANNEL_SYSTEM, "codol_leafbrushes: leaf %d out of range\n",
               leaf);
    return;
  }
  memset(seen, 0, sizeof(seen));
  stack[top++] = (unsigned)cm.leafs[leaf].leafBrushNode;
  while (top && visited < 100000) {
    unsigned k = stack[--top];
    const cLeafBrushNode_t *n;
    ++visited;
    if (k >= cm.leafbrushNodesCount)
      continue;
    n = cm.leafbrushNodes + k;
    if (n->leafBrushCount > 0) {
      int q;
      for (q = 0; q < n->leafBrushCount; ++q) {
        unsigned b = n->data.leaf.brushes[q];
        if (!seen[b]) {
          seen[b] = 1;
          ++total;
          if ((int)b == want)
            found = 1;
        }
      }
      continue;
    }
    if (n->leafBrushCount < 0 && top < 510)
      stack[top++] = k + 1;
    if (n->data.children.childOffset[0] && top < 510)
      stack[top++] = k + n->data.children.childOffset[0];
    if (n->data.children.childOffset[1] && top < 510)
      stack[top++] = k + n->data.children.childOffset[1];
  }
  Com_Printf(CON_CHANNEL_SYSTEM,
             "codol_leafbrushes: leaf %d brushContents %#x leafBrushNode %d: "
             "%d brushes reachable (%u nodes)%s\n",
             leaf, cm.leafs[leaf].brushContents, cm.leafs[leaf].leafBrushNode,
             total, visited,
             want < 0 ? ""
                      : (found ? ", the given brush among them"
                               : ", NOT the given brush"));
  if (want >= 0 && want < (int)cm.numBrushes)
    Com_Printf(CON_CHANNEL_SYSTEM,
               "  brush %d: contents %#x numsides %u mins (%.0f %.0f %.0f) "
               "maxs (%.0f %.0f %.0f)\n",
               want, cm.brushes[want].contents,
               (unsigned)cm.brushes[want].numsides, cm.brushes[want].mins[0],
               cm.brushes[want].mins[1], cm.brushes[want].mins[2],
               cm.brushes[want].maxs[0], cm.brushes[want].maxs[1],
               cm.brushes[want].maxs[2]);
  Com_Printf(CON_CHANNEL_SYSTEM, "  CM_PointContents: %#x\n",
             CM_PointContents(p, 0));
  {
    unsigned k = (unsigned)cm.leafs[leaf].leafBrushNode, n;
    for (n = 0; n < 8 && k < cm.leafbrushNodesCount; ++n, ++k) {
      const cLeafBrushNode_t *nd = cm.leafbrushNodes + k;
      Com_Printf(CON_CHANNEL_SYSTEM,
                 "  node %u: axis %u count %d contents %#x dist %g range %g "
                 "child %u %u\n",
                 k, nd->axis, nd->leafBrushCount, nd->contents,
                 nd->data.children.dist, nd->data.children.range,
                 nd->data.children.childOffset[0],
                 nd->data.children.childOffset[1]);
    }
  }
}

void CODOL_MatchStatus_f(void);
void CODOL_InitAssetCommands(void) {
  Cmd_AddCommand("codol_trace", CODOL_Trace_f);
  Cmd_AddCommand("codol_leafbrushes", CODOL_LeafBrushes_f);
  /* Installed rather than called by name, the same way the weapon resolvers
   * are: SV_SpawnServer owns the call sites and this translation unit owns
   * the behaviour. Without these the server still runs, it just keeps the
   * previous category's zones resident and never learns the coop playlist
   * spelling -- sv_main warns in both cases. */
  SV_SetCoDOLCategoryTeardown(CODOL_UnloadGametypeAssets);
  SV_SetCoDOLSessionMapInstaller(CODOL_SetSessionMapName);
  Cmd_AddCommand("codol_shadowcompare", CODOL_ShadowCompare_f);
  CODOL_InitEngineStreamModels();
  Cmd_AddCommand("codol_checkstructured", CODOL_CheckStructured_f);
  Cmd_AddCommand("codol_checkprofile", CODOL_CheckProfile_f);
  Cmd_AddCommand("codol_checkchallenge", CODOL_CheckChallenge_f);
  Cmd_AddCommand("codol_checkexperience", CODOL_CheckExperience_f);
  Cmd_AddCommand("codol_checkunlock", CODOL_CheckUnlock_f);
  Cmd_AddCommand("codol_bindprofile", CODOL_BindProfile_f);
  Cmd_AddCommand("codol_loadzone", CODOL_LoadZone_f);
  Cmd_AddCommand("codol_loadzones", CODOL_LoadZones_f);
  Cmd_AddCommand("codol_checkcollision", CODOL_CheckCollision_f);
  Cmd_AddCommand("codol_checkweapon", CODOL_CheckWeapon_f);
  Cmd_AddCommand("codol_checkattachments", CODOL_CheckAttachments_f);
  Cmd_AddCommand("codol_checkpmovedef", CODOL_CheckPmoveWeapon_f);
  Cmd_AddCommand("codol_checkweaponregistry", CODOL_CheckWeaponRegistry_f);
  Cmd_AddCommand("codol_dumplocalize", CODOL_DumpLocalize_f);
  Cmd_AddCommand("codol_dumprawfile", CODOL_DumpRawFile_f);
  Cmd_AddCommand("codol_checkxanim", CODOL_CheckXAnim_f);
  Cmd_AddCommand("codol_checkmodel", CODOL_CheckModel_f);
  Cmd_AddCommand("codol_checkconstants", CODOL_CheckConstants_f);
  /* One-line match state the lobby polls to place players
   * (codol_match_status.c). */
  Cmd_AddCommand("sh1x_status", CODOL_MatchStatus_f);
  Cmd_AddCommand("codol_checkcharvariant", CODOL_CheckCharacterVariant_f);
  Cmd_AddCommand("codol_checkcharacter", CODOL_CheckCharacter_f);
  {
    extern void CODOL_RegisterHitProbe(void);
    CODOL_RegisterHitProbe();
  }
  {
    extern void CODOL_RegisterQADebugCommands(void);
    CODOL_RegisterQADebugCommands();
  }
  {
    extern void CODOL_WorldGunProbe_f(void);
    Cmd_AddCommand("codol_worldgunprobe", CODOL_WorldGunProbe_f);
  }
  {
    extern void CODOL_RegisterLimitCommands(void);
    CODOL_RegisterLimitCommands();
  }
}
#endif

/* Automatic secure-profile attachment at connect. The lobby (dw-capture.py)
 * serves mp/playersecuredata (mpdata_s) per uid from its resources directory:
 * mpdata_s.<uid> when the player uploaded one, else the shared mpdata_s, else
 * the seed mpdata_s.ranklevel31.proposed. CODOL_ReadSecureProfile walks that
 * same chain, so the server can attach the profile the client is playing with
 * from the same directory (codol_profilePath), keyed by the initial connect
 * identity, which survives map resets and cannot change with userinfo. Scripts
 * read secure fields through getPlayerData from the first player-connect
 * callback. */
int CODOL_AutoBindClientSecureProfile(unsigned client, const char *userinfo) {
  cvar_t *directory = Cvar_FindVar("codol_profilePath");
  uint64_t uid = CODOL_ClientConnectIdentity(client);
  uint8_t *profile;
  codol_structured_schema_t schema = {0};
  int ok = 0, status = 0, carried, synthesized = 0;
  (void)userinfo; /* Mutable C1 updates may omit or replace xuid. */
  if (client >= 32 || !uid)
    return 0;
  profile = malloc(32768);
  if (!profile)
    return 0;
  /* Still connected across a map change: keep playing with the profile this
   * client holds rather than the lobby file, which lags the match just
   * reported (see CODOL_CarryClientSecureProfile). */
  carried = CODOL_TakeCarriedSecureProfile(client, uid, profile, 32768);
  if (carried)
    status = 1;
  else if (directory && *directory->string)
    status = CODOL_ReadSecureProfile(directory->string, uid, uid != 0,
                                     "mpdata_s.ranklevel31.proposed", profile,
                                     32768);
  if (CODOL_LoadMountedStructuredSchema("mp/playersecuredata.def", &schema) ==
      1) {
    if (status == 0 &&
        CODOL_SynthesizeDefaultProfile(&schema, profile, 32768)) {
      status = 1;
      synthesized = 1;
    }
    if (status == 1)
      ok =
          CODOL_AttachClientSecureProfile(client, uid, profile, 32768, &schema);
  }
  if (ok)
    CODOL_LoadClientProgress(client, uid);
  /* The attached profile is the XP this player arrives with; whatever
   * _rank.gsc commits on top of it this match is what the lobby is owed. */
  if (ok)
    CODOL_MatchReportClientAttached(client, uid);
  CODOL_FreeStructuredSchema(&schema);
  free(profile);
  Com_Printf(CON_CHANNEL_SERVER,
             "CoDOL secure profile for client %u (uid %llu): %s\n", client,
             (unsigned long long)uid,
             ok ? (carried       ? "attached (carried across map change)"
                   : synthesized ? "synthesized default (no lobby file)"
                                 : "attached from lobby file")
             : status == 0 ? "no mpdata_s and schema unavailable"
             : status < 0  ? "unreadable or invalid"
                           : "schema/attach rejected");
  return ok;
}
