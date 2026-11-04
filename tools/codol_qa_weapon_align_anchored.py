"""Anchored alignment of QA 3.3.3.3 weapon fields (0xE28 struct) to 1.1.1.13 ones (0xBFC).

Anchors are the exact pointer-field correspondences from the two weapon stream tables (codol_load_blocks.c:
replay_weapon vs replay_weapon_qa). Between two anchors QA is modelled as 1.1.1.13 plus inserted words: the shift
may only grow, and the cut positions maximise value agreement across the guns both builds ship (37 pairs from QA
common_mp.ff and 1.1.1.13 common_gametype_mp.ff). Agreement is not a correctness score: QA rebalanced many values.
Fields inside a gap (inferred cut) still need confirming from QA client code that reads them.

Usage: uv run --with numpy python -I tools/codol_qa_weapon_align_anchored.py <qa common_mp.zone> <c1 common_gametype_mp.zone>
Output: c1_offset<TAB>qa_offset<TAB>anchor|align. Reviewed output: docs/qa_weapon_field_map.tsv.
"""
import sys

import numpy as np
from codol_qa_weapon_align import weapons
if len(sys.argv) != 3:
    raise SystemExit(__doc__)
qa = {name: data for name, data in weapons(sys.argv[1], 0xE28) if name.startswith('SF_WEAPON_')}
pairs = [(name, data, qa['SF_WEAPON_%s_NAME' % name.upper()]) for name, data in weapons(sys.argv[2], 0xBFC)
         if 'SF_WEAPON_%s_NAME' % name.upper() in qa]
C=np.array([np.frombuffer(c,dtype='<u4') for _,c,_ in pairs]); Q=np.array([np.frombuffer(q,dtype='<u4') for _,_,q in pairs])
def informative(v):
    blk=v>>28; return ~((v==0)|(v==0xffffffff)|((blk>=1)&(blk<=7)&((v&0x0fffffff)<0x800000)))
INF=informative(C)
def score(o,d):
    q=o+d
    if q<0 or q+4>0xE28: return -1e9
    eq=Q[:,q//4]==C[:,o//4]
    return 3*(eq&INF[:,o//4]).sum()+eq.sum()
anchors=[(0x000,0x000,4),(0x010,0x010,1),(0x364,0x4a4,53),(0x438,0x578,2),(0x440,0x580,4),(0x450,0x590,2),(0x52c,0x66c,6),(0x548,0x688,1),(0x550,0x690,1),
 (0x564,0x6b4,1),(0x56c,0x6bc,1),(0x57c,0x6cc,1),(0x684,0x7dc,4),(0x758,0x8b0,1),(0x7b0,0x910,1),(0x7b8,0x918,2),(0x7c0,0x920,2),
 (0x8cc,0xa38,2),(0x8ec,0xa58,1),(0x8f0,0xa5c,1),(0x9a0,0xb24,4),(0x9fc,0xb80,2),(0xa20,0xba4,2),(0xaa0,0xc44,2),(0xaa8,0xc4c,1),
 (0xac4,0xc6c,3),(0xadc,0xc84,9),(0xb00,0xca8,2),(0xb48,0xcf0,6),(0xb78,0xd20,1),(0xb84,0xd30,2),(0xb90,0xd3c,3),(0xbb0,0xd5c,1),(0xbb4,0xd60,2)]
# Semantic anchors: QA offsets of named fields from the client weapon-timing dump that drove the server's QA
# timings live (r1-mod's data/qa_weapon_times.tsv header), paired with the 1.1.1.13 offsets codol_weapon_native.c
# reads for the same WeaponDef field. iAltRaiseTime (QA 1888 by that dump, C1 0xB80) contradicts insert-only
# order and is left out.
semantic=[(0x350,0x48c,'fireType'),(0x59c,0x6f0,'iFireDelay'),(0x5a0,0x6f4,'iMeleeDelay'),(0x5a4,0x6f8,'meleeChargeDelay'),
 (0x5ac,0x700,'iRechamberTime'),(0x5b4,0x708,'iRechamberBoltTime'),(0x5c0,0x714,'iMeleeTime'),(0x5c4,0x718,'meleeChargeTime'),
 (0x5c8,0x71c,'iReloadTime'),(0x5d4,0x728,'iReloadEmptyTime'),(0x5dc,0x730,'iReloadAddTime'),(0x5ec,0x740,'iReloadStartTime'),
 (0x5f0,0x744,'iReloadStartAddTime'),(0x5f4,0x748,'iReloadEndTime'),(0x5f8,0x74c,'iDropTime'),(0x5fc,0x750,'iRaiseTime'),
 (0x600,0x754,'iAltDropTime'),(0x604,0x758,'quickDropTime'),(0x608,0x75c,'quickRaiseTime'),(0x610,0x764,'iEmptyRaiseTime'),
 (0x614,0x768,'iEmptyDropTime'),(0xb68,0xd10,'iFireTime'),(0xba0,0xd4c,'iFirstRaiseTime')]
anchors=anchors+[(c,q,1) for c,q,_ in semantic]
amap={}
for c,q,n in anchors:
    for k in range(n): amap[c+4*k]=q+4*k
pointer_blocks=[(0x10,0x3c),(0x7c,0x2bc)]
M={o:('anchor',q) for o,q in amap.items()}
keys=sorted(amap)
spans=[]
for i in range(len(keys)-1):
    a,b=keys[i],keys[i+1]
    if b-a>4: spans.append((a+4,b-4,amap[a]-a,amap[b]-b))
spans.append((keys[-1]+4,0xBF8,amap[keys[-1]]-keys[-1],None))
for a,b,dl,dr in spans:
    offs=[o for o in range(a,b+1,4) if not any(x<=o<y for x,y in pointer_blocks)]
    if not offs: continue
    hi=dr if dr is not None else dl+0x7c
    cands=list(range(dl,hi+1,4)) if hi>=dl else [dl]
    n=len(cands)
    dp=np.full((len(offs),n),-np.inf); bk=np.zeros((len(offs),n),int)
    for j,d in enumerate(cands): dp[0,j]=score(offs[0],d)
    for i in range(1,len(offs)):
        best=-np.inf;bj=0
        for j,d in enumerate(cands):
            if dp[i-1,j]>best: best=dp[i-1,j]; bj=j
            dp[i,j]=best+score(offs[i],d); bk[i,j]=bj
    j=int(np.argmax(dp[-1]))
    path=[0]*len(offs)
    for i in range(len(offs)-1,-1,-1): path[i]=cands[j]; j=bk[i,j]
    for o,d in zip(offs,path): M[o]=('align',o+d)
match=tot=im=it=0
for o,(k,q) in M.items():
    col=C[:,o//4]; eq=(Q[:,q//4]==col); match+=eq.sum(); tot+=len(eq); nt=INF[:,o//4]; im+=(eq&nt).sum(); it+=nt.sum()
print('# mapped words',len(M),'all agree %.1f%%, informative agree %.1f%%'%(100*match/tot,100*im/it))
cuts=[]; prev=None
for o in sorted(M): print('%#05x	%#05x	%s' % (o, M[o][1], M[o][0]))
for o in sorted(M):
    d=M[o][1]-o
    if d!=prev: cuts.append((o,d)); prev=d
print('# shift changes:', ' '.join('%#x:%+#x'%c for c in cuts))
