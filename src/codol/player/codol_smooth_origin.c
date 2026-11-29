/* Even per-snapshot movement for human players (sv_smoothClients, default 1). 2026-11-26.
 *
 * A human client's commands reach the server at its packet rate (about 30 a second), the server runs 20 frames a
 * second, so a frame executes two commands, then one, then two: measured on 28962 with codol_traceSnapOrigin, the
 * command time advanced 66, 33, 66, 33 ms per frame and the origin sent in each snapshot moved 14, 7, 14, 7 units.
 * Every other client interpolates those as equal 50 ms steps: the player sped up and slowed down ten times a second,
 * which read as sliding left and right under a smooth walk animation (and hits missed where the body was drawn).
 * Bots run one 50 ms command per frame and are not touched.
 *
 * After G_RunFrame, before the snapshots are built, each human player's sent origin (s.lerp.pos.trBase) is replaced
 * by its position at a steady time: server time minus the player's average command lag. That position is
 * interpolated between the player's recorded (command time, origin) samples, so the player is not shown further
 * ahead than before; past the newest sample it extrapolates along the velocity for at most 50 ms. A teleport (a jump
 * of 128 units), death or a gap of a second starts over from the plain origin. Game logic keeps using ps /
 * r.currentOrigin; only the value the snapshot sends changes, and G_ClientEndFrame writes it again every frame.
 *
 * Exact, not integral: BG_PlayerStateToEntityState truncates the sent origin to whole units (cvttss2si), which at
 * walking speed added up to a unit of sideways and along-track noise per snapshot (bots measured 1-1.5 units median
 * off a straight 0.4 s path). Every player, bots too, is sent its exact position; the origin field carries floats. */
#include "server.h"
#include "g_shared.h"
#include "cvar.h"
#include <math.h>
#include <string.h>
#include "codol_smooth_origin.h"

#define SMOOTH_SAMPLES 8
#define SMOOTH_MAX_EXTRAPOLATE 50
#define SMOOTH_TELEPORT 128.0f

typedef struct {
    int time[SMOOTH_SAMPLES];
    float origin[SMOOTH_SAMPLES][3];
    int count, head;          /* head = index of the newest sample */
    float lag;                /* average svs.time - commandTime, ms */
    int lastServerTime;
} smooth_t;

static smooth_t smooth[MAX_CLIENTS];

static void smooth_reset(smooth_t *s)
{
    memset(s, 0, sizeof(*s));
}

static float dist3(const float *a, const float *b)
{
    float d0 = a[0] - b[0], d1 = a[1] - b[1], d2 = a[2] - b[2];
    return (float)sqrt(d0 * d0 + d1 * d1 + d2 * d2);
}

void CODOL_SmoothClientOrigins(int serverTime)
{
    static cvar_t *enabled;
    int i;
    if (!enabled)
        enabled = Cvar_RegisterBool("sv_smoothClients", qtrue, 0,
                                    "send human players' positions at an even time step (their packets arrive at "
                                    "another rate than the server's frames); 0 sends the raw last-command position");
    if (!enabled || !enabled->boolean || sv.state != SS_GAME) {
        for (i = 0; i < MAX_CLIENTS; ++i)
            smooth[i].count = 0;
        return;
    }
    for (i = 0; i < sv_maxclients->integer && i < MAX_CLIENTS; ++i) {
        client_t *cl = &svs.clients[i];
        smooth_t *s = &smooth[i];
        gentity_t *ent;
        const playerState_t *ps;
        float target, out[3], lagNow;
        int t, k, newest, prev, idx;
        if (cl->state != CS_ACTIVE) {
            s->count = 0;
            continue;
        }
        if (cl->netchan.remoteAddress.type == NA_BOT) {
            /* one 50 ms command a frame already: only the exact position instead of the truncated one */
            ent = SV_GentityNum(i);
            if (ent && ent->client && ent->health > 0)
                memcpy(ent->s.lerp.pos.trBase, ent->client->ps.origin, sizeof(float) * 3);
            s->count = 0;
            continue;
        }
        ent = SV_GentityNum(i);
        if (!ent || !ent->client || ent->health <= 0) {
            s->count = 0;
            continue;
        }
        ps = &ent->client->ps;
        if (serverTime - s->lastServerTime > 1000)
            smooth_reset(s);
        s->lastServerTime = serverTime;
        /* record a new sample when the command time moved */
        if (!s->count || ps->commandTime != s->time[s->head]) {
            if (s->count && (ps->commandTime < s->time[s->head] ||
                             dist3(ps->origin, s->origin[s->head]) > SMOOTH_TELEPORT))
                smooth_reset(s); /* respawn, teleport, a clock step back */
            s->head = s->count ? (s->head + 1) % SMOOTH_SAMPLES : 0;
            s->time[s->head] = ps->commandTime;
            memcpy(s->origin[s->head], ps->origin, sizeof(float) * 3);
            if (s->count < SMOOTH_SAMPLES)
                s->count++;
        }
        lagNow = (float)(serverTime - ps->commandTime);
        if (lagNow < 0)
            lagNow = 0;
        s->lag = s->count <= 1 || s->lag <= 0 ? lagNow : s->lag * 0.9f + lagNow * 0.1f;
        if (s->count < 2)
            continue; /* the engine's own value stands */
        target = (float)serverTime - s->lag;
        newest = s->head;
        if (target >= (float)s->time[newest]) {
            float dt = target - (float)s->time[newest];
            if (dt > SMOOTH_MAX_EXTRAPOLATE)
                dt = SMOOTH_MAX_EXTRAPOLATE;
            for (k = 0; k < 3; ++k)
                out[k] = s->origin[newest][k] + ps->velocity[k] * dt * 0.001f;
            if (ps->groundEntityNum == ENTITYNUM_NONE)
                out[2] = s->origin[newest][2]; /* in the air: no vertical guess */
        } else {
            /* find the two samples around the target time, newest first */
            idx = newest;
            t = 0;
            for (k = 1; k < s->count; ++k) {
                prev = (newest - k + SMOOTH_SAMPLES) % SMOOTH_SAMPLES;
                if ((float)s->time[prev] <= target) {
                    float span = (float)(s->time[idx] - s->time[prev]);
                    float f = span > 0 ? (target - (float)s->time[prev]) / span : 1.0f;
                    int j;
                    for (j = 0; j < 3; ++j)
                        out[j] = s->origin[prev][j] + (s->origin[idx][j] - s->origin[prev][j]) * f;
                    t = 1;
                    break;
                }
                idx = prev;
            }
            if (!t) /* older than every sample: the oldest */
                memcpy(out, s->origin[idx], sizeof(out));
        }
        ent->s.lerp.pos.trBase[0] = out[0];
        ent->s.lerp.pos.trBase[1] = out[1];
        ent->s.lerp.pos.trBase[2] = out[2];
    }
}
