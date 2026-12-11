/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* Build profile for r1xo-server. Exactly one of the two is active.
 *
 *   R1_PROFILE_DEDICATED  community dedicated server (default): rcon, master
 *                         registration, console input and cheat tools stay.
 *   R1_PROFILE_WORKER     launcher-spawned private-match worker: master
 *                         registration and console input are compiled out.
 *                         rcon stays: the local backend drives the worker with
 *                         it (quit, map, map_restart) using a random per-match
 *                         password on loopback, until a managed control
 *                         channel replaces it.
 *
 * Select with `make PROFILE=worker` (objects go to a separate obj dir). */
#ifndef R1_PROFILE_H
#define R1_PROFILE_H

#if defined(R1_PROFILE_WORKER) && defined(R1_PROFILE_DEDICATED)
#error "r1_profile.h: R1_PROFILE_WORKER and R1_PROFILE_DEDICATED are mutually exclusive"
#endif
#if !defined(R1_PROFILE_WORKER) && !defined(R1_PROFILE_DEDICATED)
#define R1_PROFILE_DEDICATED 1
#endif

#ifdef R1_PROFILE_WORKER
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
