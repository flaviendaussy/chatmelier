"""Écrit un déplacement pour la caméra virtuelle : une main devant le faux rayon (2 m × 2 m). Étapes : (secondes, x cm, y cm, distance cm, lacet°, tangage°)."""
import struct,math,random,sys,json,os
C=(-0.807,0.320,5.316); N=(-0.5,0.0,-0.8660254); D=(-0.8660254,0.0,0.5)
def var(v):
    o=b''
    while True:
        c=v&127; v>>=7
        if v: o+=bytes([c|128])
        else: return o+bytes([c])
def msg(delai,typ,vals):
    f=struct.pack('<%df'%len(vals),*vals); cible=b'\x0a'+var(len(f))+f
    ev=b'\x08'+var(typ)+b'\x1a'+var(len(cible))+cible
    r=b'\x08'+var(int(delai*1e9))+b'\x92\x03'+var(len(ev))+ev
    return struct.pack('>I',len(r))+r
def ecrire(chemin,etapes,hz=20,tremble=0.25,graine=3):
    random.seed(graine); out=open(os.path.expanduser('~/Android/Sdk/emulator/resources/macros/Reset_position'),'rb').read()
    pas=1/hz; prec=etapes[0]; bx=by=ba=bb=0.0; premier=True
    for e in etapes:
        n=max(1,int(e[0]*hz))
        for i in range(n):
            u=(i+1)/n; u=u*u*(3-2*u)
            x,y,d,la,ta=[prec[k]+(e[k]-prec[k])*u for k in range(1,6)]
            bx=bx*.9+random.gauss(0,.05); by=by*.9+random.gauss(0,.05); ba=ba*.88+random.gauss(0,tremble*.4); bb=bb*.88+random.gauss(0,tremble*.4)
            x,y,la,ta=x+bx,y+by,la+ba,ta+bb
            p=[C[k]+N[k]*d/100+D[k]*x/100+(y/100 if k==1 else 0) for k in range(3)]
            out+=msg(0 if premier else pas,0,p)+msg(0,1,[ta,-150-la,0.0]); premier=False
        prec=e
    open(chemin,'wb').write(out); print(chemin,round(sum(e[0] for e in etapes),1),'s')
if __name__=='__main__': ecrire(sys.argv[1],json.loads(sys.argv[2]))
