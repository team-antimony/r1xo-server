/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* Build profile for r1xo-server. Exactly one of the three is active.
 *
 *   R1_PROFILE_DEDICATED  community dedicated server (default): rcon, master
 *                         registration, console input and cheat tools stay.
 *   R1_PROFILE_WORKER     launcher-spawned private-match worker: master
 *                         registration and console input are compiled out.
 *                         rcon stays: the local backend drives the worker with
 *                         it (quit, map, map_restart) using a random per-match
 *                         password on loopback, until a managed control
 *                         channel replaces it.
 *   R1_PROFILE_LISTEN     in-process 32-bit listen-server DLL (r1-listen.dll)
 *                         loaded inside the 3.19 client: master registration
 *                         and console input are compiled out; process-exit and
 *                         global crash-handler hooks are isolated so errors
 *                         never terminate the host game process.
 *
 * Select with `make PROFILE=worker` or `make PROFILE=listen` (each profile
 * uses its own obj dir). */
#ifndef R1_PROFILE_H
#define R1_PROFILE_H

#if (defined(R1_PROFILE_WORKER) + defined(R1_PROFILE_DEDICATED) + defined(R1_PROFILE_LISTEN)) > 1
#error "r1_profile.h: R1_PROFILE_DEDICATED, R1_PROFILE_WORKER, and R1_PROFILE_LISTEN are mutually exclusive"
#endif
#if !defined(R1_PROFILE_WORKER) && !defined(R1_PROFILE_DEDICATED) && !defined(R1_PROFILE_LISTEN)
#define R1_PROFILE_DEDICATED 1
#endif

#if defined(R1_PROFILE_LISTEN)
#define R1_PROFILE_NAME "listen"
#define R1_HAVE_RCON 1
#define R1_HAVE_MASTER 0
#define R1_HAVE_CONSOLE_INPUT 0
#elif defined(R1_PROFILE_WORKER)
#define R1_PROFILE_NAME "worker"
#define R1_HAVE_RCON 1
#define R1_HAVE_MASTER 0
#define R1_HAVE_CONSOLE_INPUT 0
#else
#define R1_PROFILE_NAME "dedicated"
#define R1_HAVE_RCON 1
#define R1_HAVE_MASTER 1
#define R1_HAVE_CONSOLE_INPUT 1
#endif

/* "true"/"false" literal for a 0/1 feature macro. */
#define R1_JSON_BOOL_0 "false"
#define R1_JSON_BOOL_1 "true"
#define R1_JSON_BOOL_(x) R1_JSON_BOOL_##x
#define R1_JSON_BOOL(x) R1_JSON_BOOL_(x)

#endif
