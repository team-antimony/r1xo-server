/* SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_QA_GAMESTATE_H
#define CODOL_QA_GAMESTATE_H
#include "codol_configstrings.h"
#include "codol_qa_entities.h"
#include "codol_qa_playerstate.h"
#include "msg.h"
#ifdef __cplusplus
extern "C" {
#endif
#pragma pack(push, 8)
/* Experimental QA gamestate acceptance probe, NOT gameplay compatibility.
 * Only these semantically identified dynamic slots are emitted: 0 serverinfo,
 * 2 cod, 3 serverId, 16 map center. No systeminfo (unverified QA contents),
 * inherited C1 constants, typed assets, numeric/packed values or baselines.
 * QA typed asset mapping AND snapshot mapping remain unsupported.
 * Strings are caller-owned; NULL map_center omits slot16. */
typedef struct {
    const char *map, *zone_type, *serverinfo, *server_id, *map_center;
    uint32_t command_sequence, client_number, checksum_feed;
} codol_qa_gamestate_t;
/* types_path must identify the exact initialized QA 7058-byte csTypes dump.
 * checksum is an explicit decimal uint32 string; empty means UNSET, not zero.
 * No automatic checksum or legacy fallback. Failed messages must be discarded.
 * Preserves the caller's interleaved byte/bit stream. */
int CODOL_WriteQAGamestateProbe(codol_msg_t *msg, const char *types_path,
    const char *checksum, const codol_qa_gamestate_t *state);
/* Engine adapter preserves any preceding svc and its current bit pool. */
int CODOL_WriteQAGamestateProbeMessage(msg_t *msg, const char *types_path,
    const char *checksum, const codol_qa_gamestate_t *state);
/* Acknowledgement plus svc_EOF only. This is NOT a populated/empty snapshot.
 * Requires a new, unsplit message; invalid input fails closed. */
int CODOL_WriteQAKeepaliveMessage(msg_t *msg, uint32_t reliable_ack);
/* Minimal QA snapshot (svc 0): a FULL snapshot (deltaNum 0) with an all-zero playerstate,
 * no actor animation commands, no actors, no entities, no clients and no glass, followed by
 * svc_EOF. Layout follows QA CL_ParseSnapshot 0x46D170 and is checked against the independent
 * decoder tests/qa_oracle/codol_snapshot.py. It carries no gameplay state. Requires a new, unsplit
 * message; invalid input fails closed. */
int CODOL_WriteQAEmptySnapshotMessage(msg_t *msg, uint32_t reliable_ack,
    uint32_t server_time, uint8_t snap_flags);
/* Same, optionally with client slot 0 present as an all-zero clients76 struct
 * (index 0, not removed, struct unchanged from the zero baseline). */
int CODOL_WriteQASnapshotMessage(msg_t *msg, uint32_t reliable_ack,
    uint32_t server_time, uint8_t snap_flags, int with_client0);
/* ---- full configstring bank ---------------------------------------------------------
 * The probe above sends only slots 0/2/3/16. A bank file supplies the rest of a
 * QA map's configstrings, one "index<TAB>value" line per non-empty slot. Values
 * are copied; the array is owned by the caller until released.
 * Rejected: a missing tab, a non-decimal or out-of-range index, an empty value
 * (absence is how empty slots are represented), a duplicate index, a value at or
 * over CODOL_CONFIGSTRING_VALUE_CHARS, or a typed slot that cannot hold a full
 * string (types[index] < 21 and != 19). Any rejection frees the whole bank and
 * returns -1, so a partial bank is never published. */
int CODOL_QALoadConfigstringBank(const char *path, char **values, size_t capacity,
                                 const uint8_t *types, size_t typecount);
void CODOL_QAReleaseConfigstringBank(char **values, size_t capacity);
#ifdef CODOL_SERVER
/* cvar codol_qaConfigstringsPath, or NULL when unset. */
const char *CODOL_QAConfigstringsPath(void);
#endif

/* ---- playerdata ('J') binary server commands ---------------------------------------
 * QA CL_BinCmd_PlayerStats 0x57BF70: payload 'J' then patches { u32 offset (LE), u8 len, bytes }
 * written into the client's 32 KB playerdata buffer; offset + len must stay below 0x7FFC.
 * A command travels in the reliable ring as text: 0x01 followed by the payload in hex. */
#define CODOL_QA_PLAYERDATA_LIMIT 0x7FFC
#define CODOL_QA_BINCMD_PAYLOAD_MAX 440
#define CODOL_QA_BINCMD_TEXT_MAX (1 + 2 * CODOL_QA_BINCMD_PAYLOAD_MAX + 1)
typedef struct {
    uint32_t seq;
    uint16_t len;
    uint8_t data[CODOL_QA_BINCMD_PAYLOAD_MAX];
    /* non-NULL: an ordinary text server command (svc 1: u32 seq, NUL-terminated string)
     * borrowed from the reliable ring for the duration of the write; data/len unused */
    const char *text;
} codol_qa_bincmd_t;
/* Patch commands covering every non-zero byte below the limit. Returns 1 and sets *count, or
 * 0 when max command texts are not enough. */
int CODOL_QAPlayerDataCommands(const uint8_t *blob, size_t size,
    char (*out)[CODOL_QA_BINCMD_TEXT_MAX], size_t max, size_t *count);
/* Payload length of a command text built above, or 0 if text is not one. */
size_t CODOL_QADecodeBinaryCommand(const char *text, uint8_t *out, size_t cap);

/* QA scoreboard. QA ignores C1's 'b' reply; its rows (cg+0xBC860, stride 92) are rebuilt by
 * sub_57B760 from the playerdata buffer, which CL_BinCmd_PlayerStats calls after every 'J'.
 * The row values live in aarScoreboard[client] of QA's mp/playerdata.def (19 entries of 198
 * bytes from byte 67; offsets from the def's offset table, data/qa_playerdata_schema.json).
 * Team, rank, name, clan and isMe are filled from the client's own player info. */
typedef struct {
    int slot;   /* client number 0..18: the aarScoreboard index */
    int score, ping, deaths, kills, assists, headshots, objectives, skill;
} codol_qa_score_row_t;
/* 'J' commands patching every row's numbers, the two team scores and the score limit.
 * Returns 1 and sets *count, or 0 when max command texts are not enough. */
int CODOL_QAScoreboardCommands(const codol_qa_score_row_t *rows, size_t nrows,
    int team1, int team2, int scorelimit,
    char (*out)[CODOL_QA_BINCMD_TEXT_MAX], size_t max, size_t *count);
/* Snapshot message with binary server commands (svc 2) in front of the snapshot. */
int CODOL_WriteQASnapshotMessageEx(msg_t *msg, uint32_t reliable_ack,
    uint32_t server_time, uint8_t snap_flags, int with_client0,
    const codol_qa_bincmd_t *cmds, size_t ncmds);

/* Same, plus the placement playerState (time/origin/view/height/speed/gravity).
 * A NULL ps keeps the all-zero baseline of the probe above. No weapon, ammo,
 * perk, event, HUD, objective or actor state is implied. */
int CODOL_WriteQASnapshotMessagePs(msg_t *msg, uint32_t reliable_ack,
    uint32_t server_time, uint8_t snap_flags, int with_client0,
    const codol_qa_bincmd_t *cmds, size_t ncmds,
    const codol_qa_playerstate_t *ps);

/* Same, plus one client entry carrying the local client's team (QA client
 * field 23, offset 4, width 3). client_slot < 0 omits the entry entirely.
 * Nothing else in the 76-field client struct is written, so name/model/rank
 * remain absent rather than being invented. */
int CODOL_WriteQASnapshotMessageGame(msg_t *msg, uint32_t reliable_ack,
    uint32_t server_time, uint8_t snap_flags, const codol_qa_playerstate_t *ps,
    int client_slot, unsigned client_team,
    const codol_qa_bincmd_t *cmds, size_t ncmds);

/* One entry per client, ascending slot, each carrying only field 23 (team).
 * Other client fields remain absent; name/model/rank are not invented. */
#define CODOL_QA_MAX_CLIENTS 32
/* room for CoD Online 3.19 (6 masks, 36 values); the QA writer sends its own 5 / 30 */
#define CODOL_QA_ABILITY_MASKS 6
#define CODOL_QA_ABILITY_VALUES 36
#define CODOL_QA_ABILITY_MASKS_QA 5
#define CODOL_QA_ABILITY_VALUES_QA 30
typedef struct {
    uint8_t slot;   /* client number 0..31 */
    uint8_t team;   /* 3-bit team value */
    /* Character appearance (QA CG 0x51BC80 -> clientinfo +908/+924, read by the viewmodel
     * update 0x5593E0 for the first-person arms). When `appearance` is set the entry also
     * carries client fields 16/18/19 (+292 type, 4 bits, must be > 0; +300 gender, 1;
     * +304 skin, 2: wht yel blk cau, QA off_CE4880) and the 21 packed item fields
     * (CODOL_QAPackAppearance). 0x40C980 picks each part's variant by gender, the faction at
     * +296 (field 17, tf sc zm, not sent: tf) and the skin. */
    uint8_t appearance;
    uint8_t char_type, gender, skin;
    uint16_t look[21];
    /* Ability modifiers (perks). QA CG (0x525940) copies them from the entry whose slot is the
     * playerState's clientNum into ps+0x4CC.. (masks: client fields 2..6, offsets 136..152,
     * id -> word id>>5, bit 0x80000000>>(id&31), as C1) and ps+0x4E0.. (30 values: fields 7..15
     * then 55..75, offsets 156..272; slot = mp/coAbilityModifiersTable.csv column 2, the same
     * slot as C1's for every C1 value). QA's pmove runs the weapon clock with them (sub_4249C0:
     * reload, raise/drop, fire states; sub_428490: sprint-out), as the server does. */
    uint8_t abilities;
    uint32_t ability_masks[CODOL_QA_ABILITY_MASKS];
    float ability_values[CODOL_QA_ABILITY_VALUES];
} codol_qa_client_t;
/* Strict decimal "type gender skin [key0..key10]"; omitted keys are empty.
 * Rejects invalid ranges, signs and trailing tokens. Preserves slot/team and
 * leaves the entire output unchanged on failure. */
int CODOL_QAParseAppearance(const char *spec, codol_qa_client_t *client);
/* The appearance of a QA operator ("cha_..." marketplace item), implemented in codol_qa_loadout.c. */
int CODOL_QAOperatorAppearance(const char *operator_name, codol_qa_client_t *out);
/* Pack 11 item keys (0 = slot empty) into the 21 client fields QA unpacks in sub_40CBD0:
 * the fields form one LSB-first bitstream of widths 10x7, 6x6, 10x4, 6x4 in the order of
 * offsets 24,28,32,20,36,40,44,68,72,76,84,64,80,48,52,56,60,88,92,96,100; it carries, per
 * slot, a presence bit then key-1 in the slot's width (7,4,8,8,6,7,8,5,0,8,0).
 * Returns 0 when a key does not fit its slot. */
int CODOL_QAPackAppearance(const uint16_t keys[11], uint16_t look[21]);
int CODOL_WriteQASnapshotMessageClients(msg_t *msg, uint32_t reliable_ack,
    uint32_t server_time, uint8_t snap_flags, const codol_qa_playerstate_t *ps,
    const codol_qa_client_t *clients, size_t nclients,
    const codol_qa_bincmd_t *cmds, size_t ncmds);

/* Why the last QA snapshot body was not written (empty after a success). */
const char *CODOL_QASnapshotFailure(void);
/* Full scene: placement playerState, client team entries and an ET_GENERAL
 * entity list. `map_center` is configstring 16 (the client's origin decode
 * reference) and is required when `entities` is non-empty. */
int CODOL_WriteQASnapshotMessageScene(msg_t *msg, uint32_t reliable_ack,
    uint32_t server_time, uint8_t snap_flags, const codol_qa_playerstate_t *ps,
    const codol_qa_client_t *clients, size_t nclients,
    const float map_center[3], const codol_qa_entity_t *entities, size_t nentities,
    const codol_qa_bincmd_t *cmds, size_t ncmds);
/* The same scene as a delta from the snapshot `delta_num` messages back: `old_entities` is the entity list that
 * snapshot carried, and the client entries must be that snapshot's. Returns 0 when it cannot be written as a
 * delta (msg->overflowed is set; clear it and send the full scene). counts: entities carried over, changed, new,
 * removed. */
int CODOL_WriteQASnapshotMessageSceneDelta(msg_t *msg, uint32_t reliable_ack,
    uint32_t server_time, uint8_t snap_flags, const codol_qa_playerstate_t *ps,
    const codol_qa_client_t *clients, size_t nclients,
    const float map_center[3], const codol_qa_entity_t *entities, size_t nentities,
    const codol_qa_bincmd_t *cmds, size_t ncmds,
    uint8_t delta_num, const codol_qa_entity_t *old_entities, size_t old_n, unsigned counts[4]);
#ifdef CODOL_SERVER
int CODOL_QAGamestateProbeEnabled(void);
/* Also requires cvar codol_qaSnapshotProbe 1: send the empty QA snapshot instead of ACK+EOF
 * once the client has been sent its gamestate. */
int CODOL_QASnapshotProbeEnabled(void);
#endif
#pragma pack(pop)
#ifdef __cplusplus
}
#endif
#endif
