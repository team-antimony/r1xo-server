/* SPDX-License-Identifier: AGPL-3.0-or-later */
#include "scr_vm_functions.h"
#include "scr_vm.h"
#include "server.h"
#include "g_shared.h"
#include <assert.h>
#include <float.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

level_locals_t level;
static float args[17], direction[3];
static int argc, errors, publications;
static char payload[512];

int Scr_GetNumParam(void) { return argc; }
float Scr_GetFloat(unsigned index) { assert(index<(unsigned)argc); return args[index]; }
void Scr_GetVector(unsigned index,float *out)
{ assert(index==10); memcpy(out,direction,sizeof(direction)); }
void Scr_Error(const char *message) { assert(message && *message); ++errors; }
void Cvar_SetColor(cvar_t *var,float r,float g,float b,float a)
{ (void)var; (void)r; (void)g; (void)b; (void)a; }
void Cvar_SetFloat(cvar_t *var,float value) { (void)var; (void)value; }
void Cvar_SetBool(cvar_t *var,qboolean value) { (void)var; (void)value; }
void Cvar_SetVec3(cvar_t *var,float x,float y,float z)
{ (void)var; (void)x; (void)y; (void)z; }
void SV_SetConfigstring(int index,const char *value)
{
    assert(index==9 && strlen(value)<sizeof(payload));
    strcpy(payload,value); ++publications;
}

static unsigned tokens(char parts[20][64])
{
    const char *p=payload;
    unsigned count=0;
    while(*p) {
        const char *start;
        size_t length;
        while(*p==' ') ++p;
        if(!*p) break;
        start=p;
        while(*p && *p!=' ') ++p;
        length=(size_t)(p-start);
        assert(count<20 && length<64);
        memcpy(parts[count],start,length);
        parts[count++][length]=0;
    }
    return count;
}

static void check_form(int form)
{
    char part[20][64];
    unsigned count,sky;
    int before=publications;
    argc=form;
    args[5]=form==6 ? 0.25f : 0.45f;
    args[6]=0.25f;
    args[7]=0.501961f; args[8]=0.25f; args[9]=1.0f;
    args[11]=30; args[12]=0; args[13]=1;
    args[14]=0.460938f; args[15]=44.5397f; args[16]=86.3625f;
    if(form==10) {
        args[7]=args[14]; args[8]=args[15]; args[9]=args[16];
    }
    CODOL_Scr_SetExponentialFog();
    assert(publications==before+1 && !errors);
    count=tokens(part);
    assert(count==(form==17 ? 20u : form==14 ? 17u : form==10 ? 11u : 8u));
    assert(fabs(atof(part[0])-510.545)<0.001);
    assert(fabs(atof(part[1])-0.6931471824645996/5560.9)<0.000000001);
    /* Retail 0x60ed00 uses atoi for RGB, not atof. */
    assert(atoi(part[2])==167 && atoi(part[3])==197 && atoi(part[4])==219);
    assert(fabs(atof(part[5])-(form==6 ? 1.0 : 0.45))<0.000001);
    assert(atoi(part[6])==250);
    assert(atoi(part[7])==(form==14 || form==17));
    if(form==14 || form==17) {
        assert(atoi(part[8])==128 && atoi(part[9])==63 && atoi(part[10])==255);
        assert(atof(part[11])==0 && atof(part[12])==0 && atof(part[13])==1);
        assert(atof(part[14])==30 && atof(part[15])==0 && atof(part[16])==1);
    }
    if(form==10 || form==17) {
        sky=form==17 ? 17 : 8;
        assert(fabs(atof(part[sky])-0.460938)<0.000001);
        assert(fabs(atof(part[sky+1])-44.5397)<0.0001);
        assert(fabs(atof(part[sky+2])-86.3625)<0.0001);
    }
    assert(level.fFogOpaqueDist==FLT_MAX && level.fFogOpaqueDistSqrd==FLT_MAX);
}

int main(void)
{
    const int forms[]={6,7,10,14,17};
    args[0]=510.545f; args[1]=5560.9f;
    args[2]=0.654902f; args[3]=0.77255f; args[4]=0.858824f;
    direction[2]=1;
    for(unsigned i=0;i<sizeof(forms)/sizeof(*forms);++i) check_form(forms[i]);
    {
        char part[20][64];
        argc=7; args[2]=0; args[3]=0.5f; args[4]=1;
        args[5]=1; args[6]=0;
        CODOL_Scr_SetExponentialFog(); tokens(part);
        assert(atoi(part[2])==0 && atoi(part[3])==127 && atoi(part[4])==255);
        assert(atoi(part[6])==0);
    }
    {
        int before=publications;
        argc=8; CODOL_Scr_SetExponentialFog();
        argc=7; args[1]=0; CODOL_Scr_SetExponentialFog();
        args[1]=1; args[5]=2; CODOL_Scr_SetExponentialFog();
        args[5]=1; args[6]=-1; CODOL_Scr_SetExponentialFog();
        args[6]=0; argc=10; args[7]=2; CODOL_Scr_SetExponentialFog();
        assert(errors==5 && publications==before);
    }
    puts("PASS: 6/7/10/14/17-argument fog, byte RGB, sun/sky fields, reversed fades, timing, invalid inputs");
    return 0;
}
