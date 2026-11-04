/* Offline harness: write a QA entity list that may contain ET_PLAYER entries, print the hex.
 * Usage: players.exe cx cy cz n, then n lines: number etype x y z pitch yaw clientnum ground eflags */
#include "codol_qa_entities.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv)
{
    static unsigned char buffer[8192];
    codol_qa_entity_t list[CODOL_QA_MAX_ENTITIES];
    float center[3];
    unsigned n, i;
    codol_msg_t msg;

    if (argc != 5) return 4;
    center[0] = (float)atof(argv[1]);
    center[1] = (float)atof(argv[2]);
    center[2] = (float)atof(argv[3]);
    n = (unsigned)atoi(argv[4]);
    if (n > CODOL_QA_MAX_ENTITIES) return 4;
    memset(list, 0, sizeof(list));
    for (i = 0; i < n; ++i) {
        if (scanf("%u %u %f %f %f %f %f %u %d %u", &list[i].number, &list[i].etype,
                  &list[i].origin[0], &list[i].origin[1], &list[i].origin[2],
                  &list[i].pitch, &list[i].yaw, &list[i].client_num, &list[i].ground_entity,
                  &list[i].eflags) != 10)
            return 5;
    }
    CODOL_MsgWriteInit(&msg, buffer, sizeof(buffer));
    if (!CODOL_WriteQAEntities(&msg, center, list, n)) {
        puts("FAIL");
        return 0;
    }
    for (i = 0; i < (unsigned)msg.size; ++i) printf("%02x", buffer[i]);
    printf("\n");
    return 0;
}
