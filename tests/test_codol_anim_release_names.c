/* SPDX-License-Identifier: AGPL-3.0-or-later */
#include "q_shared.h"
#include "codol_model_animation.h"
#include "xassets/xanims.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

_Alignas(unsigned) unsigned char gScrAnimPub[0x420];
_Alignas(unsigned) unsigned char gScrAnimGlob[0x210];
static union {
    XAnim_s alignment;
    unsigned char bytes[sizeof(XAnim_s)+2*sizeof(XAnimEntry)];
} storage;
static XAnim_s *tree;
static const char *tree_name="zombie";
static int body_id=7779;

XAnim_s *Scr_GetAnims(unsigned index) { assert(index==1); return tree; }
unsigned GetVariableName(unsigned index) { assert(index==7); return 7; }
const char *SL_ConvertToString(unsigned index) { assert(index==7); return tree_name; }
const char *XAnimGetAnimDebugName(XAnim_s *anims,unsigned index)
{ return anims->debugAnimNames[index]; }
int CODOL_319AnimId(const char *name) { assert(!strcmp(name,"body")); return body_id; }
void Q_strncpyz(char *out,const char *text,int capacity)
{ assert(capacity>0); snprintf(out,(size_t)capacity,"%s",text); }

int main(void)
{
    unsigned count=1;
    uint16_t variable=7;
    XAnimParts parts={0};
    const char *debug_names[]={"root","debug_body","debug_clip"};
    tree=(XAnim_s *)storage.bytes;
    tree->size=3;
    tree->entries[1].numAnims=1;
    parts.name="walk_clip";
    tree->entries[2].u.parts=&parts;
    memcpy(gScrAnimPub+0x40c+sizeof(unsigned),&count,sizeof(count));
    memcpy(gScrAnimGlob+8+2*(CODOL_MODEL_ANIM_SERVER_REALM*CODOL_MODEL_ANIM_TREES+1),&variable,sizeof(variable));
    CODOL_SnapshotServerAnimTreeNames();
    assert(!tree->debugAnimNames && !tree->debugName);
    assert(!strcmp(CODOL_ServerAnimNameByAnims(tree,1),"body"));
    assert(!strcmp(CODOL_ServerAnimNameByAnims(tree,2),"walk_clip"));
    assert(!CODOL_ServerAnimNameByAnims(tree,3));
    body_id=0;
    assert(!CODOL_ServerAnimNameByAnims(tree,1));
    body_id=7779;
    tree_name="dog"; CODOL_SnapshotServerAnimTreeNames();
    assert(!CODOL_ServerAnimNameByAnims(tree,1));
    tree_name="zombie_dog"; CODOL_SnapshotServerAnimTreeNames();
    assert(!CODOL_ServerAnimNameByAnims(tree,1));
    tree_name="zombie"; CODOL_SnapshotServerAnimTreeNames();
    tree->debugAnimNames=debug_names;
    assert(!strcmp(CODOL_ServerAnimNameByAnims(tree,1),"debug_body"));
    puts("PASS: release actor body root without debug names, leaf clips, dog exclusions, missing NCS name and debug builds");
    return 0;
}
