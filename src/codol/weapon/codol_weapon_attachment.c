/* CoDOL C1 weaponattach overrides (retired on 3.19; clean no-op entrypoints
 * retained for external callers such as codol_loadout_fastmag.c).
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_weapon_attachment.h"
#include <string.h>

int CODOL_ReadWeaponAttachment(const char *name,codol_weapon_attachment_t *out)
{
    (void)name; (void)out;
    return 0;
}

void CODOL_FreeWeaponAttachment(codol_weapon_attachment_t *attachment)
{
    if(attachment) memset(attachment,0,sizeof(*attachment));
}

int CODOL_BeginWeaponSourceImage(const char *name,codol_weapon_source_image_t *out)
{
    (void)name; (void)out;
    return 0;
}

void CODOL_FreeWeaponSourceImage(codol_weapon_source_image_t *image)
{
    if(image) memset(image,0,sizeof(*image));
}

int CODOL_ApplyWeaponAttachments(codol_weapon_source_image_t *image,
    const codol_weapon_attachment_t *const *attachments,unsigned count)
{
    (void)image; (void)attachments; (void)count;
    return 0;
}

int CODOL_WeaponSourceName(const codol_weapon_source_image_t *image,unsigned offset,const char **out)
{
    (void)image; (void)offset; (void)out;
    return 0;
}
