/* Functions the generated 3.19 PM_Weapon code (codol_319_pmweapon_gen.c) calls outside its call tree, with the
 * client's prototypes (Hex-Rays, calling conventions dropped). Defined in codol_319_pmweapon_glue.c.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_319_PMWEAPON_EXT_H
#define CODOL_319_PMWEAPON_EXT_H
#include "codol_319_idadefs.h"

int r319_sub_49CF30(int a1, char *Source, int a3);                   /* asset lookup by type and name */
double r319_sub_4E83C0(float a1);                                     /* floorf */
int r319_sub_660C90(unsigned __int16 a1);                             /* marketplace item record by id */
double r319_sub_7642F0(float a1, float a2, float a3, float a4);       /* angle / value approach */
double r319_sub_764710(float *a1, float *a2);                         /* Vec3NormalizeTo, returns length */
double r319_sub_764AA0(float *a1);                                    /* vectoyaw-style angle of a vector */
float *r319_sub_764E00(float *a1, float *a2, float a3);               /* rotate a 2D vector by degrees */
int r319_sub_7679D0(void *a1, int a2);                                /* SSE matrix helper */
int r319_sub_76B350(_DWORD *a1, int ArgList, int a3);                 /* indexed list lookup */
int r319_sub_7745E0(int a1, unsigned __int8 *a2, int a3);             /* strncmp-like */
int r319_sub_774900(char *Buffer, signed int BufferCount, char *Format, ...); /* Com_sprintf */
BOOL r319_sub_775AD0(int a1);                                         /* gametype is coop / zm */
DWORD r319_sub_77FFB0(void);                                          /* Sys_Milliseconds */
int r319_sub_788010(int a1, int a2, int a3);                          /* XAnim: notetrack / child lookup */
double r319_sub_7880B0(int a1, int a2);                               /* XAnim: length of an animation */
float *r319_sub_788450(int a1, int a2, float *a3, float *a4, float a5); /* XAnim: delta / position */
double r319_sub_789E20(int a1, int a2, int a3, double a4);            /* XAnim: notetrack time */
signed int r319_sub_B73F40(signed int *state);                        /* Park-Miller random */
void *r319_sub_B73FC0(void *state);                                   /* random state seed */
/* codol_movement_dvars.c: bg_legacyAnims (MW2 weapon behaviour; the generated code asks it at the switch back) */
int CODOL_LegacyAnimsMode(void);      /* bg_legacyAnims: rebolt by reload (4237C0) */
int CODOL_LegacyDoubleTapMode(void);  /* bg_legacyDoubleTap: the switch back (425EE0) */
int CODOL_319SwitchQuickClass(int weapon, int pistol319); /* codol_319_iw4_timings.c: the pistol test of 423CF0 */

#endif
