/* Offline writer harness for the QA placement playerState snapshot.
 * Reads one placement record per line and prints the complete snapshot hex. */
#include "codol_qa_gamestate.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv)
{
    unsigned time, speed, gravity;
    float x, y, z, yaw, pitch, height;
    int target;
    static unsigned char buffer[16384];
    msg_t msg;
    codol_qa_client_t clients[CODOL_QA_MAX_CLIENTS] = {{0}};
    codol_qa_entity_t ents[CODOL_QA_MAX_ENTITIES];
    size_t nclients = 0, nents = 0;
    float center[3] = {0.0f, 0.0f, 0.0f};
    int scene = 0;
    int arg;

    /* Scene form: cx cy cz nents, then nents stdin lines, then placement lines. */
    if (argc == 6 && !strcmp(argv[1], "scene")) {
        scene = 1;
        center[0] = (float)atof(argv[2]);
        center[1] = (float)atof(argv[3]);
        center[2] = (float)atof(argv[4]);
        nents = (size_t)atoi(argv[5]);
        if (nents > CODOL_QA_MAX_ENTITIES) return 4;
        for (arg = 0; (size_t)arg < nents; ++arg) {
            unsigned number, etype;
            if (scanf("%u %u %f %f %f", &number, &etype, &ents[arg].origin[0],
                      &ents[arg].origin[1], &ents[arg].origin[2]) != 5)
                return 5;
            ents[arg].number = number;
            ents[arg].etype = etype;
        }
        clients[nclients].slot = 0;
        clients[nclients].team = 2;
        ++nclients;
    } else {
        if ((argc - 1) % 2) return 4;
        for (arg = 1; arg + 1 < argc; arg += 2) {
            if (nclients >= CODOL_QA_MAX_CLIENTS) return 4;
            clients[nclients].slot = (uint8_t)atoi(argv[arg]);
            clients[nclients].team = (uint8_t)strtoul(argv[arg + 1], NULL, 10);
            ++nclients;
        }
    }
    while (scanf("%u %f %f %f %f %f %f %d %u %u",
                 &time, &x, &y, &z, &yaw, &pitch, &height,
                 &target, &speed, &gravity) == 10) {
        codol_qa_playerstate_t ps;
        unsigned i;
        memset(&msg, 0, sizeof(msg));
        msg.data = (byte *)buffer;
        msg.maxsize = (int)sizeof(buffer);
        memset(&ps, 0, sizeof(ps));
        ps.move_speed_scale = 1.0f; ps.predicted = 1; ps.other_flags = 0x1000;
        ps.command_time = time;
        ps.origin[0] = x; ps.origin[1] = y; ps.origin[2] = z;
        ps.yaw = yaw; ps.pitch = pitch;
        ps.view_height = height;
        ps.view_height_target = target;
        ps.speed = speed; ps.gravity = gravity;
        ps.bob_cycle = (time * 7u) & 0xFFu;   /* zero for some vectors: then the field is not sent */
        int ok = scene ?
            CODOL_WriteQASnapshotMessageScene(&msg, 0, time, 8, &ps, clients, nclients,
                                              nents ? center : NULL, ents, nents, NULL, 0) :
            !nclients ?
            CODOL_WriteQASnapshotMessagePs(&msg, 0, time, 8, 0, NULL, 0, &ps) :
            CODOL_WriteQASnapshotMessageClients(&msg, 0, time, 8, &ps, clients,
                                                nclients, NULL, 0);
        if (!ok) {
            puts("FAIL");
            continue;
        }
        for (i = 0; i < (unsigned)msg.cursize; ++i) printf("%02x", buffer[i]);
        printf(" bit=%d\n", msg.bit);
    }
    return 0;
}
