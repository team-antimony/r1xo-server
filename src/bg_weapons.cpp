#include "bg_public.h"

const char *__cdecl BG_WeaponName(int weapon)
{
  /* CoDOL: a weapon number with no definition (a 3.19 id that reached an engine event unmapped) crashed the
   * server in Scr_PlayerKilled (2026-11-25); name it "none" instead. */
  const WeaponDef *def = BG_GetWeaponDef(weapon);
  return def && def->szInternalName ? def->szInternalName : "none";
}
