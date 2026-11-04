/*
===========================================================================
    Copyright (C) 2010-2013  Ninja and TheKelm
    Copyright (C) 1999-2005 Id Software, Inc.

    This file is part of IW4OL source code, a fork of CoD4x.

    IW4OL source code is free software: you can redistribute it and/or modify
    it under the terms of the GNU Affero General Public License as
    published by the Free Software Foundation, either version 3 of the
    License, or (at your option) any later version.

    IW4OL source code is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU Affero General Public License for more details.

    You should have received a copy of the GNU Affero General Public License
    along with this program.  If not, see <http://www.gnu.org/licenses/>
===========================================================================
*/


#ifndef __NETCHAN_H__
#define __NETCHAN_H__

#include "q_shared.h"
#include "sys_net.h"
#include "msg.h"


//#define	MAC_STATIC			// be fragmented into multiple packets

//#define TRUNCATE_LENGTH	64

//#define CL_DECODE_START 0
//#define SV_DECODE_START 12
//#define SV_ENCODE_START 4
//#define CL_ENCODE_START 9

#define NETCHAN_UNSENTBUFFER_SIZE 0x20000
#define NETCHAN_FRAGMENTBUFFER_SIZE 0x800

#define MAX_PACKETLEN           1400        // max size of a network packet
#define FRAGMENT_SIZE           ( MAX_PACKETLEN - 100 )


typedef struct{
	char command[MAX_STRING_CHARS];
	int cmdTime;
	int cmdType;
}reliableCommands_t;


typedef struct {
	// sequencing variables
	int			outgoingSequence;
	netsrc_t	sock;
	int			dropped;			// between last packet and previous
	int			incomingSequence;

	//Remote address
	netadr_t	remoteAddress;			// (0x10)
	unsigned short			qport;			// qport value to write when transmitting (0x24)
	unsigned short			upperqport;
	// incoming fragment assembly buffer
	int			fragmentSequence;
	int			fragmentLength;	
	byte		*fragmentBuffer; // Old: (0x30)
	int			fragmentBufferSize;

	// outgoing fragment buffer
	// we need to space out the sending of large fragmented messages
	qboolean	unsentFragments;
	int			unsentFragmentStart;
	int			unsentLength;
	byte		*unsentBuffer; //Old: (0x44)
	int			unsentBufferSize;
} netchan_t;

#ifdef __cplusplus
extern "C"{
#endif


void Netchan_Init( int port );
#ifdef CODOL_SERVER
/* Release QA fragment metadata when a channel is initialized/reused. */
void CODOL_NetchanResetFragments(netchan_t *chan);
qboolean CODOL_NetchanProcess(netchan_t *chan, msg_t *msg);
qboolean CODOL_NetchanTransmit(netchan_t *chan, int length, const byte *data);
/* Submission acceptance: true if sent or copied into the fragment queue, even
 * when its first UDP send failed. A pre-existing queue rejects a new message. */
qboolean CODOL_NetchanSubmit(netchan_t *chan, int length, const byte *data);
qboolean CODOL_NetchanTransmitNextFragment(netchan_t *chan);
#endif
void Netchan_Setup( netsrc_t sock, netchan_t *chan, netadr_t adr, unsigned int qport , byte* unsentBuffer, int unsentBufferSize, byte* fragmentBuffer, int fragmentBufferSize);
qboolean Netchan_Process( netchan_t *chan, msg_t *msg );
qboolean Netchan_TransmitNextFragment( netchan_t *chan );
qboolean Netchan_Transmit( netchan_t *chan, int length, const byte *data );
qboolean NET_GetLoopPacket (netsrc_t sock, netadr_t *net_from, msg_t *net_message);
void NET_SendLoopPacket (netsrc_t sock, int length, const void *data, netadr_t to);
__cdecl void QDECL NET_OutOfBandPrint( netsrc_t sock, netadr_t *adr, const char *format, ... );
void NET_OutOfBandData( netsrc_t sock, netadr_t *adr, byte *format, int len );
void QDECL NET_PrintData( int sock, const char *format, ... );
qboolean NET_SendData( int sock, msg_t* msg);
int NET_TcpReceiveData( int sock, msg_t* msg);
void NET_CookieInit();
int NET_CookieHash(netadr_t*);

#ifdef __cplusplus
}
#endif

#endif
