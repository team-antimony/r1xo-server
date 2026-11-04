/* Regression harness: real engine types and codol_netchan.c/codol_wire.c.
 * Only message byte primitives and the external QA mode query are stubbed.
 * Run: python tests/test_codol_qa_netchan.py
 */
#include "netchan.h"
#include "codol_wire.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int qa = 1;
int CODOL_DtlsQa(void) { return qa; }
static byte sent[8][1400]; static int sent_len[8], sends;
qboolean NET_SendPacket(netsrc_t sock, int n, const void *p, netadr_t *to) { (void)sock; (void)to; if(sends>=8 || n>1400) abort(); memcpy(sent[sends],p,n); sent_len[sends++]=n; return qtrue; }
static int failures;
#define CHECK(x) do { if (!(x)) { fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x); ++failures; } } while(0)
void MSG_Init(msg_t *m, byte *p, int n) { memset(m,0,sizeof(*m)); m->data=p; m->maxsize=n; }
void MSG_BeginReading(msg_t *m) { m->readcount=0; m->bit=0; m->overflowed=0; }
int MSG_ReadByte(msg_t *m) { if(m->readcount>=m->cursize) { m->overflowed=1; return -1; } return m->data[m->readcount++]; }
int MSG_ReadShort(msg_t *m) { unsigned a=MSG_ReadByte(m), b=MSG_ReadByte(m); return (short)(a|(b<<8)); }
int MSG_ReadLong(msg_t *m) { unsigned a=MSG_ReadByte(m),b=MSG_ReadByte(m),c=MSG_ReadByte(m),d=MSG_ReadByte(m); return (int)(a|(b<<8)|(c<<16)|(d<<24)); }
void MSG_WriteData(msg_t *m,const void *p,int n) { if(n<0 || m->cursize+n>m->maxsize) { m->overflowed=1; return; } memcpy(m->data+m->cursize,p,n); m->cursize+=n; }
void MSG_WriteLong(msg_t *m,int v) { byte p[4]={(byte)v,(byte)(v>>8),(byte)(v>>16),(byte)(v>>24)}; MSG_WriteData(m,p,4); }
/* Actual SV_PacketEvent qport-read seam is extracted by the runner. */
#include "test_codol_qa_netchan_event.inc"
static int unhex(byte *p,const char *s) { int n=0; unsigned v; while(*s) { if(sscanf(s,"%2x",&v)!=1) abort(); p[n++]=(byte)v; s+=2; } return n; }
static void setup(netchan_t *ch,byte *frags,int n) { CODOL_NetchanResetFragments(ch); memset(ch,0,sizeof(*ch)); memset(frags,0,n); ch->sock=NS_SERVER; ch->fragmentBuffer=frags; ch->fragmentBufferSize=n; }
static void capture(void) {
    byte packet[4096], storage[4096]; netchan_t ch; msg_t m; int n,ok,head,sid,ack,reliable;
    n=unhex(packet,"01000000000000000000000000d4070606066b6772656e626772676269686306040606066b6772656e62677267626968630606");
    CHECK(n==51); setup(&ch,storage,sizeof(storage)); MSG_Init(&m,packet,sizeof(packet)); m.cursize=n;
    ok=CODOL_NetchanProcess(&ch,&m); head=m.readcount;
    sid=MSG_ReadByte(&m); ack=MSG_ReadLong(&m); reliable=MSG_ReadLong(&m);
    printf("capture: accepted=%d header=%d serverId=%d messageAck=%d reliableAck=%d body=%d first=%02x\n",ok,head,sid,ack,reliable,m.readcount,packet[m.readcount]);
    CHECK(ok); CHECK(head==4); CHECK(sid==0); CHECK(ack==0); CHECK(reliable==0); CHECK(m.readcount==13); CHECK(packet[m.readcount]==0xd4);
}
static void event_header(void) {
    byte p[6]={1,0,0,0,0x34,0x12}; msg_t m; unsigned q;
    MSG_Init(&m,p,sizeof(p)); m.cursize=sizeof(p); m.readcount=4;
    qa=1; q=event_qport(&m); CHECK(q==0); CHECK(m.readcount==4);
    MSG_BeginReading(&m); m.readcount=4; qa=0;
    q=event_qport(&m); CHECK(q==0x1234); CHECK(m.readcount==6);
    qa=1;
}
static void fragments(void) {
    /* Literal QA record-4 header/prefix from qconsole.prev.log: the remaining
     * payload is padded, not claimed as a complete captured datagram. */
    byte p[4096], storage[4096], first[1154]; netchan_t ch; msg_t m;
    int prefix,ok;
    setup(&ch,storage,sizeof(storage)); qa=1;
    prefix=unhex(p,"0400008000018204820400000000000000000094070606066b6772656e626772676269686306040606066b6772656e62677267626968630622050606066b6772");
    memset(p+prefix,0x5a,1164-prefix); memcpy(first,p+10,1154);
    MSG_Init(&m,p,sizeof(p)); m.cursize=1164;
    CHECK(!CODOL_NetchanProcess(&ch,&m)); CHECK(ch.incomingSequence==0);
    /* Literal next-fragment header, shortened deterministic test payload. */
    unhex(p,"04000080010182040300"); p[10]=0xa1;p[11]=0xb2;p[12]=0xc3;
    MSG_Init(&m,p,sizeof(p));m.cursize=13;
    ok=CODOL_NetchanProcess(&ch,&m);
    printf("QA fragments: accepted=%d readcount=%d cursize=%d incoming=%d\n",ok,m.readcount,m.cursize,ch.incomingSequence);
    CHECK(ok); CHECK(m.readcount==4); CHECK(m.cursize==1161); CHECK(ch.incomingSequence==4);
    if(ok) { CHECK(!memcmp(p+4,first,1154)); CHECK(p[1158]==0xa1); CHECK(p[1160]==0xc3); }
}
static void transmit(void) {
    byte payload[1157], queue[4096], storage[4096]; netchan_t ch;
    memset(payload,0x6a,sizeof(payload)); setup(&ch,storage,sizeof(storage));
    ch.outgoingSequence=4; ch.unsentBuffer=queue; ch.unsentBufferSize=sizeof(queue);
    qa=1; sends=0; CHECK(CODOL_NetchanSubmit(&ch,sizeof(payload),payload));
    printf("QA transmit: packets=%d firstLen=%d stride=%02x%02x\n",sends,sent_len[0],sent[0][7],sent[0][6]);
    CHECK(sends==2); CHECK(sent_len[0]==1164); CHECK(sent_len[1]==13);
    CHECK(!memcmp(sent[0],"\x04\x00\x00\x80\x00\x01\x82\x04\x82\x04",10));
    CHECK(!memcmp(sent[1],"\x04\x00\x00\x80\x01\x01\x82\x04\x03\x00",10));
    CHECK(ch.outgoingSequence==5); CHECK(!ch.unsentFragments);
    setup(&ch,storage,sizeof(storage)); ch.sock=NS_CLIENT; ch.qport=0x1234;
    ch.outgoingSequence=1; ch.unsentBuffer=queue; ch.unsentBufferSize=sizeof(queue);
    sends=0; CHECK(CODOL_NetchanSubmit(&ch,3,payload)); CHECK(sent_len[0]==7); CHECK(sent[0][4]==0x6a);
    qa=0; sends=0; CHECK(CODOL_NetchanSubmit(&ch,3,payload)); CHECK(sent_len[0]==9); CHECK(sent[0][4]==0x34); CHECK(sent[0][5]==0x12);
    qa=1;
}
static int deliver(netchan_t *ch, msg_t *m, byte *p, int n, int cap) {
    MSG_Init(m,p,cap); m->cursize=n; return CODOL_NetchanProcess(ch,m);
}
static void rejection_and_legacy(void) {
    byte p[4096], storage[4096], before[4096]; netchan_t ch; msg_t m;
    unsigned stride; int mode,n;
    for(mode=0;mode<=1;++mode) {
        qa=mode; stride=qa?1154:1162; setup(&ch,storage,sizeof(storage));
        /* Whole packet, independently written: legacy qport, then nine zeros. */
        n=unhex(p,qa?"01000000000000000000000000d4":"010000003412000000000000000000d4");
        CHECK(deliver(&ch,&m,p,n,sizeof(p))); CHECK(m.readcount==(qa?4:6));
        CHECK(MSG_ReadByte(&m)==0); CHECK(MSG_ReadLong(&m)==0); CHECK(MSG_ReadLong(&m)==0); CHECK(MSG_ReadByte(&m)==0xd4);
        CHECK(!deliver(&ch,&m,p,n,sizeof(p))); CHECK(ch.incomingSequence==1);
        /* ACK-only, stale, reserved force-ACK whole packet and short header. */
        unhex(p,"020000200000"); CHECK(!deliver(&ch,&m,p,6,sizeof(p))); CHECK(ch.incomingSequence==1);
        unhex(p,"020000400000"); CHECK(!deliver(&ch,&m,p,6,sizeof(p))); CHECK(ch.incomingSequence==1);
        CHECK(!deliver(&ch,&m,p,3,sizeof(p))); CHECK(ch.incomingSequence==1);
        /* Receive last fragment first, then identical duplicate, then first. */
        memset(p,0,sizeof(p)); p[0]=3;p[3]=0x80;
        n=qa?4:6; p[n]=1;p[n+1]=1;p[n+2]=(byte)stride;p[n+3]=(byte)(stride>>8);p[n+4]=3;
        memcpy(p+n+6,"end",3); n+=9;
        CHECK(!deliver(&ch,&m,p,n,sizeof(p))); memcpy(before,storage,sizeof(storage));
        CHECK(!deliver(&ch,&m,p,n,sizeof(p))); CHECK(!memcmp(before,storage,sizeof(storage)));
        p[n-1]^=1; CHECK(!deliver(&ch,&m,p,n,sizeof(p))); CHECK(!memcmp(before,storage,sizeof(storage)));p[n-1]^=1;
        /* Wrong profile stride must be rejected without altering assembly. */
        p[(qa?4:6)+2]^=8; CHECK(!deliver(&ch,&m,p,n,sizeof(p))); CHECK(!memcmp(before,storage,sizeof(storage)));
        memset(p,0,sizeof(p));p[0]=3;p[3]=0x80;n=qa?4:6;
        p[n]=0;p[n+1]=1;p[n+2]=(byte)stride;p[n+3]=(byte)(stride>>8);p[n+4]=(byte)stride;p[n+5]=(byte)(stride>>8);
        memset(p+n+6,0x51,stride);
        CHECK(!deliver(&ch,&m,p,n+6+stride-1,sizeof(p))); CHECK(!memcmp(before,storage,sizeof(storage)));
        CHECK(deliver(&ch,&m,p,n+6+stride,sizeof(p))); CHECK(m.readcount==4); CHECK(m.cursize==(int)stride+7);
        CHECK(!memcmp(p+4+stride,"end",3));CHECK(ch.incomingSequence==3);
        CHECK(!deliver(&ch,&m,p,m.cursize,sizeof(p)));CHECK(ch.incomingSequence==3);
    }
    qa=1; puts("QA/legacy: whole, replay, ACK, truncation, reordered/duplicate/conflicting fragments and profile rejection PASS");
}
static void legacy_wire_golden(void) {
    byte body[2324], p[1400], out[2324]; codol_fragments_t state={0}; size_t n;
    memset(body,0x78,sizeof(body));
    n=CODOL_WritePacket(p,sizeof(p),42,-1,body,sizeof(body),0);
    CHECK(n==1172); CHECK(!memcmp(p,"\x2a\x00\x00\x80\x00\x01\x8a\x04\x8a\x04",10));
    CHECK(CODOL_ReadFragment(&state,out,sizeof(out),0x8000002a,p+4,n-4)==CODOL_WIRE_WAIT);
    n=CODOL_WritePacket(p,sizeof(p),42,-1,body,sizeof(body),1);
    CHECK(n==1172); CHECK(!memcmp(p,"\x2a\x00\x00\x80\x01\x01\x8a\x04\x8a\x04",10));
    CHECK(CODOL_ReadFragment(&state,out,sizeof(out),0x8000002a,p+4,n-4)==CODOL_WIRE_COMPLETE); CHECK(!memcmp(body,out,sizeof(body)));
    CHECK(!CODOL_WritePacket(p,sizeof(p),42,-1,body,sizeof(body),2));
    CHECK(CODOL_WritePacket(p,sizeof(p),42,-1,body,1161,0)==1165);
    CHECK(CODOL_WritePacket(p,sizeof(p),42,-1,body,1162,0)==1172);
    CHECK(CODOL_WritePacketStride(p,sizeof(p),42,-1,body,1153,0,1154)==1157);
    CHECK(CODOL_WritePacketStride(p,sizeof(p),42,-1,body,1154,0,1154)==1164);
    CHECK(!CODOL_WritePacketStride(p,sizeof(p),42,-1,body,1,0,0));
    CHECK(!CODOL_WritePacketStride(p,sizeof(p),42,-1,body,147713,0,1154));
    puts("Legacy wire golden stride 8a04 and QA 8204 boundaries PASS");
}
static void current_engine_capacity_limit(void) {
    /* Captured record 6/7 lengths 1164/903 imply payloads 1154/893.
     * Bodies here are synthetic; retain the engine's actual 0x800 storage. */
    byte p[4096], storage[NETCHAN_FRAGMENTBUFFER_SIZE]; netchan_t ch; msg_t m;
    qa=1; setup(&ch,storage,sizeof(storage));
    unhex(p,"05000080000182048204"); memset(p+10,0x51,1154);
    CHECK(!deliver(&ch,&m,p,1164,sizeof(p)));
    unhex(p,"05000080010182047d03"); memset(p+10,0x52,893);
    CHECK(deliver(&ch,&m,p,903,sizeof(p))); CHECK(ch.incomingSequence==5);
    CHECK(m.readcount==4); CHECK(m.cursize==2051);
    CHECK(p[4]==0x51); CHECK(p[4+1153]==0x51);
    CHECK(p[4+1154]==0x52); CHECK(p[2050]==0x52);
    printf("QA engine fragment storage=%u captured body=%u => must accept without consuming payload capacity for metadata\n",
           (unsigned)sizeof(storage),1154u+893u);
}
int main(void) { capture(); event_header(); fragments(); transmit(); rejection_and_legacy(); legacy_wire_golden(); current_engine_capacity_limit(); return failures ? 1 : 0; }
