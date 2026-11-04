/* codol_qasend <client> <command...>: queue one reliable server command for a client, through the
 * same path (and QA rewrite) as the game's own, e.g. "codol_qasend 0 p 23" plays local sound slot 23.
 * Test aid for QA client behavior that otherwise needs gameplay to trigger.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "q_shared.h"
#include "qcommon.h"
#include "qcommon_io.h"
#include "cmd.h"
#include "server.h"
#include "codol_qa_inventory.h"
#include "codol_weapon_bits.h"
#include "codol_weapon_slots.h"
#include "codol_sv_weapons.h"
#include "bg_public.h"
#include "xassets/weapondef.h"
#include <stdlib.h>
#include <string.h>

static void CODOL_QASend_f(void)
{
    char text[MAX_STRING_CHARS];
    size_t len = 0;
    int n, i;
    if (Cmd_Argc() < 3) {
        Com_Printf(CON_CHANNEL_DONT_FILTER, "usage: codol_qasend <client> <command...>\n");
        return;
    }
    n = atoi(Cmd_Argv(1));
    if (n < 0 || n >= sv_maxclients->integer || svs.clients[n].state < CS_CONNECTED) {
        Com_Printf(CON_CHANNEL_DONT_FILTER, "codol_qasend: no client %d\n", n);
        return;
    }
    text[0] = 0;
    for (i = 2; i < Cmd_Argc() && len + 2 < sizeof(text); ++i) {
        if (i > 2) text[len++] = ' ';
        Q_strncpyz(text + len, Cmd_Argv(i), sizeof(text) - len);
        len = strlen(text);
    }
    SV_SendServerCommand(&svs.clients[n], "%s", text);
    Com_Printf(CON_CHANNEL_DONT_FILTER, "codol_qasend %d: %s\n", n, text);
}

/* codol_qadumpinv <client>: the held weapon and every owned weapon with what the QA client is sent for it
 * (held id, plain QA id) and the ammo/clip pools and counts behind it. */
static void CODOL_QADumpInventory_f(void)
{
    const playerState_t *ps;
    int n, weapon, count;
    if (Cmd_Argc() != 2) { Com_Printf(CON_CHANNEL_DONT_FILTER, "usage: codol_qadumpinv <client>\n"); return; }
    n = atoi(Cmd_Argv(1));
    if (n < 0 || n >= sv_maxclients->integer || svs.clients[n].state < CS_ACTIVE || !(ps = SV_GameClientNum(n))) {
        Com_Printf(CON_CHANNEL_DONT_FILTER, "codol_qadumpinv: no active client %d\n", n);
        return;
    }
    count = BG_GetNumWeapons();
    Com_Printf(CON_CHANNEL_DONT_FILTER, "client %d: weapon %d state %d time %d pm_type %d health %d\n", n, ps->weapon,
               ps->weaponstate, ps->weaponTime, ps->pm_type, ps->stats[0]);
    for (weapon = 1; weapon < count && weapon < CODOL_WEAPON_SLOTS; ++weapon) {
        const struct WeaponDef *d;
        if (!CODOL_WeaponBitsOwned(ps, (unsigned)weapon) || !(d = BG_GetWeaponDef(weapon))) continue;
        Com_Printf(CON_CHANNEL_DONT_FILTER,
                   "  %3d %-28s qa %d held %d | ammoIdx %d = %d clipIdx %d = %d | clip %d max %d start %d type %d inv %d\n",
                   weapon, d->szInternalName ? d->szInternalName : "?", CODOL_QAWeaponFromEngine((unsigned)weapon),
                   CODOL_QAWeaponHeldId((unsigned)weapon), d->iAmmoIndex,
                   d->iAmmoIndex >= 0 && d->iAmmoIndex < 128 ? ps->ammo[d->iAmmoIndex] : -999, d->iClipIndex,
                   d->iClipIndex >= 0 && d->iClipIndex < 128 ? ps->ammoclip[d->iClipIndex] : -999, d->iClipSize,
                   d->iMaxAmmo, d->iStartAmmo, d->weapType, d->inventoryType);
    }
}

/* codol_qapublish <weapon>: publish a plain weapon definition the way a class loadout does
 * (CODOL_PublishStockWeapon) and print the wire slot or why it failed. */
static void CODOL_QAPublish_f(void)
{
    unsigned slot = 0;
    int result;
    if (Cmd_Argc() != 2) { Com_Printf(CON_CHANNEL_DONT_FILTER, "usage: codol_qapublish <weapon>\n"); return; }
    result = CODOL_PublishStockWeapon(Cmd_Argv(1), &slot);
    if (result == 1)
        Com_Printf(CON_CHANNEL_DONT_FILTER, "codol_qapublish: %s is wire slot %u\n", Cmd_Argv(1), slot);
    else
        Com_Printf(CON_CHANNEL_DONT_FILTER, "codol_qapublish: %s\n", CODOL_ServerWeaponRegistryError());
}

void CODOL_RegisterQADebugCommands(void)
{
    Cmd_AddCommand("codol_qapublish", CODOL_QAPublish_f);
    Cmd_AddCommand("codol_qasend", CODOL_QASend_f);
    Cmd_AddCommand("codol_qadumpinv", CODOL_QADumpInventory_f);
}
