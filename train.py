import numpy as np, json
rng=np.random.default_rng(7)
def gen(n):
    X=[];y=[]
    for _ in range(n):
        r=rng.random()
        if r<0.5:   # normal, incl. batch payments
            oct_=int(np.clip(round(rng.normal(4,1.3)),0,6)); burst=int(min(5,1+rng.poisson(1.0))); new=int(rng.random()<0.5); lab=0
        elif r<0.8: # drain: much larger than usual, 2+ transfers close together, new recipient
            oct_=int(np.clip(round(rng.normal(9,1.5)),7,12)); burst=int(rng.integers(2,9)); new=int(rng.random()<0.9); lab=1
        else:       # spray: normal-sized but long burst
            oct_=int(np.clip(round(rng.normal(4,1.3)),0,6)); burst=int(rng.integers(7,9)); new=int(rng.random()<0.8); lab=1
        X.append([oct_,burst,new]); y.append(lab)
    return np.array(X,float),np.array(y,float)
X,y=gen(20000); Xt,yt=gen(5000)
mu=np.array([4,2,0.5]);sd=np.array([3,2,0.5])
H=4
W1=rng.normal(0,.5,(3,H));b1=np.zeros(H);W2=rng.normal(0,.5,H);b2=0.
def fwd(X):
    Z=(X-mu)/sd@W1+b1;A=np.maximum(Z,0);return Z,A,A@W2+b2
lr=0.05
for ep in range(3000):
    Z,A,o=fwd(X);p=1/(1+np.exp(-o));g=(p-y)/len(y)
    gW2=A.T@g;gb2=g.sum();gA=np.outer(g,W2)*(Z>0)
    gW1=((X-mu)/sd).T@gA;gb1=gA.sum(0)
    W1-=lr*20*gW1;b1-=lr*20*gb1;W2-=lr*20*gW2;b2-=lr*20*gb2
_,_,o=fwd(Xt);print('float acc',((o>0)==yt).mean())
# fold normalisation into W1,b1 then quantise: ints with scale S
Wf=W1/sd[:,None]; bf=b1-(mu/sd)@W1
S=8
for S in (4,8,16,32):
    q=lambda a:np.round(a*S).astype(int)
    w1=q(Wf);b1q=q(bf);w2=q(W2);b2q=int(round(b2*S*S))
    # hidden = relu(x@w1 + b1q) (scale S); out = h@w2 + b2q (scale S*S)
    def qf(X):
        h=np.maximum(X.astype(int)@w1+b1q,0);return h@w2+b2q
    acc=((qf(Xt)>0)==yt).mean();print('S',S,'quant acc',acc)
    if S==8: best=(w1,b1q,w2,b2q,acc)
w1,b1q,w2,b2q,acc=best
json.dump({'w1':w1.tolist(),'b1':b1q.tolist(),'w2':w2.tolist(),'b2':b2q,'acc':acc},open('weights.json','w'))
print(open('weights.json').read())
