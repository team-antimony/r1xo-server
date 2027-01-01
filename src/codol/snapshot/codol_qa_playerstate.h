/* QA 3.3.3.3 playerState field writer (snapshot section).
 *
 * Field indices, offsets, encodings and hints come from the initialized QA
 * table export r1-mod data/server/qa_ps_fields.json (235 rows), cross-checked
 * against qa_netfields_aligned.json and the independent decoder
 * tests/qa_oracle/codol_snapshot.py.
 *
 * Only the fields a client needs to be PLACED are written. Everything else is
 * left absent (zero baseline), so this is a spawn/placement frame, not parity:
 * no weapons, ammo, perks, event, HUD, objective or actor state.
 *
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_QA_PLAYERSTATE_H
#define CODOL_QA_PLAYERSTATE_H
#include "codol_msg.h"
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
/* one layout for every unit: sv_snapshot.c includes this under the engine headers' pack(1) */
#pragma pack(push, 8)

#define CODOL_QA_ENTITY_WORLD 2046
#define CODOL_QA_ENTITY_NONE 2047

/* QA playerState indices written, in ascending order:
 *   0 commandTime (-97), 8/11/10 origin x/y/z (-88), 14/13/16 velocity x/y/z (-88),
 *   18 yaw (-87), 19 pitch (-87), 34 viewHeightCurrent (-88), 38 viewHeightTarget (-8),
 *   47 groundEntityNum (11), 59 clientNum (8), 60 speed (16), 63 gravity (16), 83 pm_type (8),
 *   and the entity references 57, 61, 68, 78, 136, 137, 168, 170, 195 as 2047 (none): a zero there
 *   names entity 0. The hint-2 fields below the last index follow the list, zero. */
typedef struct {
    uint32_t command_time;
    float origin[3];        /* x, y, z (QA indices 8, 11, 10) */
    float velocity[3];      /* x, y, z (14, 13, 16) */
    float yaw, pitch;       /* degrees (18, 19) */
    float view_height;      /* 34 */
    int32_t view_height_target;  /* 38, -8 encoded */
    uint32_t speed, gravity;     /* 60, 63, 16-bit encoded */
    int32_t ground_entity;       /* 47, already in QA numbering (2046 world, 2047 none) */
    uint32_t client_num, pm_type;    /* 59, 83 */
    /* Killcam (QA sub_51B3F0 / 3.19 sub_540F20): the client enters its killcam state when deltaTime
     * (142, 3.19 ps+0xC48) becomes nonzero and leaves it at zero; killCamEntity (136, ps+0xC4C) is the
     * grenade, rocket or placed explosive the camera follows, and killCamLookAtEntity (137, ps+0xC50)
     * is the victim entity the projectile camera aims toward (3.19 sub_548690 -> sub_547C00 / sub_5473B0).
     * Both use QA/3.19 entity numbering (2047 none). */
    int32_t delta_time;
    int32_t killcam_entity;
    int32_t killcam_lookat_entity;
    /* Location selection overlay (QA field 143 ps+564, 3.19 field 143 ps+0x27c, 8 bits, hint 0):
     * bits 0..1 selector (1..3 -> 3.19 CS 2564+sel), bits 2..6 radius (0..31), bit 7 directional.
     * Verified in retail 3.19 DMZ demos (value 9 during prematch drop-zone selection, 0 at t0)
     * and client sub_441B20 / sub_5B22D0. */
    uint32_t location_selection_info;
    /* view = usercmd angles + delta_angles on both ends; without them the client and
     * server disagree on which way is forward and the server's corrections fight
     * prediction. Degrees, QA indices 70, 45, 191 (code -100). */
    float delta_angles[3];
    uint32_t pm_flags;               /* 20, 32 bits */
    uint32_t other_flags;            /* 54, 28 bits: POF_PLAYER 0x1000 while alive, 0x2000 spectating */
    uint32_t viewmodel_index;        /* 56, 10 bits: arms model, QA configstring 2051+n (0 none) */
    int32_t pm_time;                 /* 52, -16 */
    /* QA weapon ids (net-const slot - 5443): 39 weapCommon.weapon (832, 10 bits),
     * 40 offhand (836, 10), 9 weapState[0].weapon (620, 11); 17 weaponstate (636, 6). */
    uint32_t weapon, offhand, weaponstate;
    /* QA ps = C1 ps + 4 through the weapon block (C1 0x268.. -> QA 620..): 9 weapAnim (620, 11 bits,
     * C1 animation numbering incl. the 0x400 restart toggle), 121 fire latch (640, 1 bit). Field 9
     * was written with the weapon id, which the client played as the viewmodel animation. */
    uint32_t weapon_anim, weapon_latch;
    /* 3.19.26.22 clients: the clip the server's own definition plays for weapon_anim (WeaponDef szXAnims), so the
     * writer can send 3.19's slot of the same clip (codol_319_csmap.h CODOL_319AnimSlot) */
    const char *weapon_anim_clip;
    /* codoMP_319 with bg_weaponDispatch 0 (3.19 PM_Weapon): the client's 3.19 playerState block (3.19's own PM_Weapon ran on it);
     * the weapon fields go out from it as they are, NULL otherwise */
    const unsigned char *weap319;
    uint32_t weap_flags;   /* QA weapFlags (ps+840): only 0x2, offhand in use, is published */
    /* From the C1 aim/flag overlays (C1 offset -> QA offset): 28 eFlags (C1 0xec -> 240, -98),
     * 6 aimSpreadScale (C1 0x34c -> 848, float), 192/193 spreadOverride / its state (C1
     * 0x354/0x358 -> 856/860, 6/2 bits). pm_flags/pm_type/otherFlags above also take the C1
     * translation, not the raw IW3 words. */
    uint32_t eflags;
    float aim_spread;
    uint32_t spread_override, spread_override_state;
    /* playerState events: 1 eventSequence (244, -75: xor byte), 21..24 events[4] (248..272, -94:
     * QA event byte + g_typeParamBits[event]-bit parameter); QA event numbers, 0 = empty slot. */
    uint32_t event_sequence;
    uint32_t events[4], event_params[4];
    /* codoMP_319: events[] hold 3.19 event numbers / parameters and go out (3.19 g_typeParamBits widths). Set only
     * for a viewer who does not predict this player state (spectating, killcam): the player's own client predicts its
     * events, so they stay out for it. */
    uint32_t events319;   /* 32-bit: this struct is built under pack(1) in sv_snapshot.c and read with default packing (a uint8_t here shifted every later field, crash 2026-11-18) */
    /* use hint (67 cursorHint, 78 its entity, 80 cursorHintString): 0 = none sent, -1 = no custom string */
    uint32_t cursor_hint, cursor_hint_ent;
    int32_t cursor_hint_string;
    /* weapState[0] timers the client's weapon code reads every frame: 3 weaponTime (-16),
     * 44 weaponDelay (-16), 87 weaponShotCount (3 bits), 189 weaponRestrictKickTime (-16);
     * 41 weapCommon.fWeaponPosFrac (ADS fraction, float) */
    int32_t weapon_time, weapon_delay, restrict_kick;
    uint32_t shot_count;
    float pos_frac;
    /* A dual-wielded gun (QA akimbo): 106 the akimbo flag (ps+864) and weapState[1], the second hand, in the
     * same numbering as hand 0 (51 anim, 62 state, 107 delay, 140 shot count, 162 time, 163 latch, 190
     * restrict kick). Nothing of it is sent while dual_wield is 0. */
    uint32_t dual_wield;
    uint32_t hand1_anim, hand1_state, hand1_latch, hand1_shot_count;
    int32_t hand1_time, hand1_delay, hand1_restrict;
    /* 58 moveSpeedScaleMultiplier (ps+600, width 0): the client's pmove speed scale (sub_416AA0)
     * multiplies by it, so absent (0.0) the predicted player cannot move. */
    float move_speed_scale;
    /* Player animation (QA ps = C1 ps + 4 here too): 31 legsTimer (196, 16 bits), 7 legsAnim (200,
     * 11), 5 torsoTimer (204, 16), 27 torsoAnim (208, 11), anims in QA numbering with the 0x400
     * restart bit; 15 movementDir (236, -8). The killcam's third-person body is built from the
     * followed playerState; without these it stood in the bind pose. */
    uint32_t legs_timer, legs_anim, torso_timer, torso_anim;
    int32_t movement_dir;
    /* 12 bobCycle (ps+24, 8 bits, hint 3; C1 keeps it at ps+8): the phase of the view and viewmodel bob.
     * The client's pmove advances it from the snapshot value, so unsent every snapshot restarted it at 0
     * and the view hardly bobbed while the gun stepped. */
    uint32_t bob_cycle;
    /* 84 corpseIndex (232, 3 bits; C1 +0xe4): the death camera (sub_51C770, pm_type >= 8) sits on
     * corpse entity 19 + this index. Unsent it was 0: the camera went to whichever body was in
     * corpse slot 0, usually somewhere else on the map. 8 = none. The server keeps the corpse-info
     * slot instead; sv_snapshot.c sends the body's entity slot (SV_QACorpseIndex). */
    uint32_t corpse_index;
    /* Shellshock: 105 shellshockIndex (ps+1452, 4 bits, QA shellshock configstring slot 4275+n),
     * 103 shellshockTime (ps+1456, time), 104 shellshockDuration (ps+1460, 16 bits, hint 2).
     * While pm_flags has 0x8000, QA PM_CmdScale (0x416AA0) slows the move to 0.4 when that slot's
     * shock has bg_shock_movement, as the server's pmove does. Unsent, the client looked at slot 0,
     * predicted full speed while the server moved the player at 0.4, and every snapshot pulled it
     * back: a crawl and a jitter for the length of a flash, concussion or explosion shock. */
    uint32_t shellshock_index, shellshock_duration;
    int32_t shellshock_time;
    /* 97 (ps+428, time): when the prone request last ran. QA's hand gate (0x425250) holds fire
     * for 500 ms of it while the view still lowers; unsent (0) the client's own stamp was wiped by
     * the next snapshot, so it and the server disagreed on the shot. */
    int32_t prone_time;
    /* Knife lunge (QA ps+1192..1200): 149 meleeChargeYaw (code -100), 150 meleeChargeDist (8 bits), 148
     * meleeChargeTime (time code, the lunge's remaining ms). QA's PM_MeleeCharge (0x41CA20) starts the lunge
     * from these while pm_flags has 0x10000; unsent they were 0 in every snapshot, so the client restarted
     * a zero-length lunge each time while the server carried the player the whole distance: a jerk, a lunge
     * too far or fast, and a melee the client had not drawn (2026-11-16). */
    float melee_charge_yaw;
    uint32_t melee_charge_dist;
    int32_t melee_charge_time;
    /* sprintState (C1 0x238.. -> QA 572..): 101 sprintButtonUpRequired, 93 sprintDelay (hint-2,
     * 1 bit), 35/36 lastSprintStart/End (times), 43 sprintStartMaxLength (588, 16 bits). The client
     * predicts sprint (and the sprint weapon states) from these; absent, each snapshot restarted
     * its prediction from "never sprinted". */
    uint32_t sprint_button_up, sprint_delay, sprint_max_length;
    int32_t last_sprint_start, last_sprint_end;
    /* Offhands: QA PM_Weapon_CheckForOffHand (sub_427D90) raises the weapon in ps+816/820/824
     * (fields 109/110/111, one per offhand button; each must be an offhand weapon or the client
     * drops with "94"/"95") and writes the active one to ps+812 (field 53, 10 bits). QA ids. */
    uint32_t offhand_slot[3];
    /* 3.19 action slots (3.19 ps +1600..1616 types, 2 bits; +1620..1636 weapon numbers, 11 bits): what setActionSlot
     * set, the weapon as the 3.19 client numbers it. Without them a reward is not in the client's HUD and its slot key
     * has nothing to read. */
    uint8_t action_slot_type[5];
    /* The killstreak HUD (setKillstreak / setKillstreakID / setKillstreakTarget): the kill count (field 88, 8 bits),
     * the five slots' killstreak table row (126..130, 8 bits) and kills needed (131..135, 5 bits). 3.19 draws the
     * action-slot icons and progress from these; the weapon in a slot alone only gives an empty highlight. */
    /* Script-owned camera and controls links (cameraLinkTo / controlsLinkTo, as the Predator, AC-130 and RC-XD use
     * them): the linked entity numbers plus one (0 = none), the camera's registered tag, and the otherFlags / pmFlags
     * bits C1 sets with them (camera 0x2 and 0x80, controls pm 0x80000). Field 168 / 169 / 170 = remote eyes entity,
     * its tag, remote control entity. Without them the client never enters the missile view. */
    uint32_t link_camera_ent1, link_controls_ent1, link_camera_tag, link_other_flags, link_pm_flags;
    /* Weapon-view link (playerLinkWeaponViewToDelta, as the AC-130 uses it): the linked entity plus one (0 = none), the
     * link flags (bit 0 angles locked, 1 offset, 2 weapon-view mode; field 154) and the float words of the view angles
     * taken at link time (fields 155, 156, 166) and of the link reference (164, 153, 165), as the QA path publishes
     * them (codol_player_links_wire.c). Unsent, the 3.19 client kept the view at the player's own position. */
    uint32_t link_weapon_ent1, link_flags, link_weapview_bits[3], link_angle_bits[3];
    /* View locked to an entity (a remote-driven vehicle: C1 ps.viewlocked / viewlocked_entNum, fields 72 and 61; the entity
     * plus one, 0 = none). Sent as none, the 3.19 client kept the camera on the player. */
    uint32_t viewlocked_ent1, viewlocked_type;
    uint32_t pm_flags_clear;   /* pm_flags bits left out of the wire word (3.19: the remote-control bit of a driven vehicle) */
    /* ps->radarEnabled: the engine's level.teamHasRadar[team] || the player's hasRadar (UAV, radar). 3.19 hint-2
     * field 98, a 1-bit field the writer sent as 0 for every client: the Ember Forge server's field table has exactly
     * one radar field, radarEnabled, a hint-2 bit, and 98 is the one hint-2 bit nothing else claims. */
    uint8_t radar_enabled;
    /* 3.19 field 82 (ps+608, wire code -101): the radar byte the client's compass producer reads (cgame 0x5172A0):
     * bit 0 enabled, bit 1 blocked, bits 2-3 spyplane type, bits 4-5 satellite type. The writer sent it as 0 for every
     * client ("changed" bit 0), so no UAV ever swept. Wire form: 1 changed bit, then 6 value bits (writer 0x676E00). */
    uint8_t radar_packed;
    uint16_t killstreak_count;
    uint8_t killstreak_id[5], killstreak_target[5];
    uint32_t action_slot_weapon[5];
    /* Stance transition (QA offsets = C1's here): 92 viewHeightLerpTime (352, 32 bits), 81
     * viewHeightLerpTarget (356, -8), 89 viewHeightLerpDown (360, hint-2 bit). The client lerps the
     * eye between stances from these; absent, every snapshot restarted the lerp (shake, then snap). */
    int32_t view_height_lerp_time, view_height_lerp_target;
    uint32_t view_height_lerp_down;
    /* 90/91 viewAngleClampBase, 120/119 viewAngleClampRange (364..376, float words) */
    float view_clamp_base[2], view_clamp_range[2];
    /* mantleState (C1 0x258.. -> QA 604..): 115 yaw (float word), 108 timer (32), 113 transIndex
     * (4), 99 flags (8). The client's mantle move turns the view toward mantleState.yaw; absent, it
     * turned toward yaw 0 and back. */
    /* Prone orientation (QA offsets = C1's): 94 proneDirection (416), 96 proneDirectionPitch (420),
     * 95 proneTorsoPitch (424), float words. The client's prone move (sub_418F80/sub_41BE00) tests
     * the ground along proneDirection; absent (0) it tested toward yaw 0 and locked the crawl. */
    float prone_direction, prone_direction_pitch, prone_torso_pitch;
    /* vLadderVec (QA ps+176/180/184: fields 161, 177, 188, float words): the ladder's facing, which
     * the client's ladder move (sub_41C200) climbs against and caps the view around. Absent (0) it
     * steered the view off the ladder for the whole climb. */
    float ladder_vec[3];
    /* Directional damage indicator (QA table: 66 damageEvent 8 bits, 55 damageYaw 8, 73 damagePitch 8,
     * 74 damageCount 7), set by the engine's P_DamageFeedback. The client draws the hit arrow from these. */
    uint32_t damage_event, damage_yaw, damage_pitch, damage_count;
    float mantle_yaw;
    int32_t mantle_timer;
    uint32_t mantle_trans_index, mantle_flags;
    /* Snapshot "predicted" bit. 1: the client reads the hint-3 fields (origin, velocity) absolute
     * and keeps them. 0: it replaces origin/velocity with its own saved prediction for commandTime
     * (MSG_ReadDeltaPlayerstate 0x5A4230), so the server's placement is ignored. */
    unsigned predicted;
    /* When set, replaces the stats fields above and fills the clip / equipped-weapon /
     * reserve sections (same bit layout as C1, keys and ids in QA numbering). */
    const struct codol_player_array_updates_s *arrays;
    /* HUD elements (section after the objectives gate), already in QA numbering: material in the
     * QA "mat" range (cs 4355+n), label/text in "loc" (952+n). NULL writes the empty gate. */
    const struct codol_hud_state_s *hud;
    /* stats section after the field list (3.19 sub_671D80: gate, 17-bit mask,
     * bits 0..2 i16, bit 3 u8, bits 4..16 i16):
     *   0 = health, 1 = dead yaw, 2 = max health,
     *   4 = DMZ armor (0..200),
     *   9..12 = DMZ reserve ammo (pstsmg, shotgun, arlmg, sniper),
     *   15..16 = DMZ weapon slot 1 / slot 2 row index in mp/dmzLoot.csv.
     * stats_mask 0 writes the empty gate. */
    unsigned stats_mask;
    int32_t stats[17];
    /* field 112 (3.19 ps+1012): the 1-based mp/coKnifeStatsTable.csv row of the combat knife, 0 = the gun's own;
     * 3.19 takes the gun-melee knife model, range and timing from it (CODOL_ServerMeleeRow) */
    uint32_t knife_row;
    /* field 192 (3.19 ps+1380 = 0x564, 17 bits): kill counter hologram value on "C" weapons
     * (weaponDef+0xF12; cgame sub_54B3F0 0x5585ab -> sub_53BA60 displays 4 digits clamped to 9999). */
    uint32_t kill_counter;
    /* Receiving viewer client index + 1 (0 = default to client_num). Used to
     * map per-client composed alt-fire slots during killcam / spectating. */
    uint32_t recipient_client_plus_one;
} codol_qa_playerstate_t;

/* Writes deltaPlayerState bit, predicted bit, the changed-field count and the
 * gap-coded native 3.19.26.22 field list (table 0xDA8520, 246 fields, mode 4)
 * into an existing snapshot body. Fails closed on a malformed message or an
 * unrepresentable value; no bytes are committed. */
int R1XO_Write319PlayerStateFields(codol_msg_t *msg, const codol_qa_playerstate_t *ps);

/* Legacy forwarding alias retained for existing wire tests. */
int CODOL_WriteQAPlayerStateFields(codol_msg_t *msg, const codol_qa_playerstate_t *ps);

/* Retail 3.19.26.22 playerState netfield table count (0xDA8520). */
#define R1XO_319_PLAYERSTATE_FIELDS 246
#define CODOL_QA_PLAYERSTATE_FIELDS 235

#ifdef __cplusplus
}
#endif
#pragma pack(pop)
#endif
