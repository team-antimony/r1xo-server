#ifndef CODOL_DYNENT_RUNTIME_H
#define CODOL_DYNENT_RUNTIME_H
#ifdef __cplusplus
extern "C" {
#endif

struct trace_s;

/* Server-owned runtime state for the clipmap's dynamic entities. The
 * definitions and native collision map come from cm.dynEntDefList after
 * CODOL_InstallEngineClipMap; this module owns only the mutable health,
 * active flags and world-space bounds derived from them. */
int CODOL_DynEntRuntimeInit(void);
void CODOL_DynEntRuntimeShutdown(void);

/* Closest active dynamic model/brush against the swept trace box. Called by
 * SV_Trace after static-world and entity traces; only replaces a farther hit.
 */
void CODOL_DynEntTrace(struct trace_s *trace, const float *start,
                       const float *end, const float *mins, const float *maxs,
                       int contentmask);

/* Bullet damage for a trace that hit TRACE_HITTYPE_DYNENT_MODEL/BRUSH.
 * Returns 1 when a runtime entity consumed the damage. */
int CODOL_DynEntBulletDamage(const struct trace_s *trace, int damage);

/* Splash damage over active dynamic entities. Returns the number damaged. */
int CODOL_DynEntRadiusDamage(const float *origin, void *attacker,
                             float maxDamage, float minDamage, float radius,
                             void *ignore, int mod);

#ifdef __cplusplus
}
#endif
#endif
