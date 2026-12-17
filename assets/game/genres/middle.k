namespace middle;
import std;

// Shared controls. Discrete decisions use a rising edge; motion uses held bits.
fn ax(mask:i64) -> i64 { ((mask>>1)&1)-(mask&1) }
fn ay(mask:i64) -> i64 { ((mask>>3)&1)-((mask>>2)&1) }

fn cursor(pos:i64,w:i64,h:i64,tap:i64) -> i64 {
    max(0,min(w-1,pos%w+ax(tap)))+w*max(0,min(h-1,pos/w+ay(tap)))
}

// Draft three elemental cards, then play them in a chain. A discarded
// deck or a broken chain can always be rebuilt without restarting the clock.
fn deck(s:i64[20]&,tap:i64) {
    s[1]=(s[1]+ax(tap)+3)%3;
    if ay(tap)==1 {
        for i in 1..11 { if i!=6 { s[i]=0; } }
        return;
    }
    if (tap&16)==0 { return; }
    let slot=7+s[1];
    if s[2]<3 {
        s[7+s[2]]=(s[1]+s[2])%3+1;
        s[2]++;
        return;
    }
    let card=s[slot];
    if card==0 { return; }
    if s[3]>0 && card!=s[3]%3+1 {
        s[3]=0; s[5]=0;
        for i in 3 { s[7+i]=abs(s[7+i]); }
        s[10]=1;
        return;
    }
    if card<0 { return; }
    if s[3]>0 { s[5]++; }
    s[3]=card; s[slot]=-card; s[10]=0;
    if s[5]==2 { s[18]=1; }
}

fn strength(s:i64[20]&) -> i64 {
    var n=0;
    for i in 3 {
        let unit=s[7+i];
        if unit==0 { continue; }
        n+=if unit==1 {2} else {3};
        if unit==1 && i==0 { n+=3; }
        if i>0 && s[6+i]==unit { n+=2; }
    }
    n
}

fn battler(s:i64[20]&,tap:i64) {
    if s[4]>0 {
        s[4]--;
        if s[4]==0 {
            if s[10]>0 {
                s[5]++; s[3]+=3;
                if s[5]==3 { s[18]=1; }
            } else {
                s[6]--; s[3]++;
                if s[6]==0 { s[18]=2; }
            }
        }
        return;
    }
    s[1]=(s[1]+ax(tap)+3)%3;
    let i=7+s[1];
    if ay(tap)<0 {
        let cost=if s[i]==0 {2} else {3};
        if s[i]!=2 && s[3]>=cost { s[i]=if s[i]==0 {1} else {2}; s[3]-=cost; }
    }
    if ay(tap)>0 {
        let j=7+(s[1]+1)%3;
        let prev=s[i]; s[i]=s[j]; s[j]=prev;
    }
    if (tap&16)!=0 {
        s[10]=if strength(s)>=s[11+s[5]] { 1 } else { 0 };
        s[4]=38;
    }
}

// Each side has three independent lanes and two one-use roadblocks.
fn race(s:i64[20]&,tap:i64) {
    s[1]=(s[1]+ax(tap)+3)%3;
    let i=7+3*s[2]+s[1];
    let j=7+3*(1-s[2])+s[1];
    if (tap&16)!=0 && s[i]<6 {
        let blocked=(s[3+s[2]]>>s[1])&1;
        s[i]=min(6,s[i]+2-blocked);
        s[3+s[2]]-=blocked<<s[1];
    } else if ay(tap)<0 && s[13+s[2]]>0 && s[j]<6 && ((s[4-s[2]]>>s[1])&1)==0 {
        s[4-s[2]]+=1<<s[1]; s[13+s[2]]--;
    } else { return; }
    var home=0;
    for k in 3 { if s[7+3*s[2]+k]==6 { home++; } }
    s[5]=max(s[5],home);
    if home==3 { s[18]=1; return; }
    s[2]=1-s[2];
}

// The drill outpaces both downstream stations. A closed intake pauses
// mining, while a jam costs a batch of ore and needs a manual flush.
fn freight(s:i64[20]&,tap:i64) {
    if ax(tap)<0 { s[1]=1-s[1]; }
    if ax(tap)>0 { s[2]=1-s[2]; }
    if (tap&16)!=0 && s[7]>0 { s[3]=0; s[7]=0; s[1]=0; }
    if s[0]%20==0 && s[1]==1 && s[7]==0 {
        if s[3]==4 { s[7]=1; }
        else { s[3]++; }
    }
    if s[0]%32==0 && s[3]>0 && s[4]<4 && s[7]==0 { s[3]--; s[4]++; }
    if s[0]%44==0 && s[4]>0 && s[2]==1 {
        s[4]--; s[5]++;
        if s[5]==10 { s[18]=1; }
    }
}

fn near(p:i64,q:i64,w:i64) -> bool {
    abs(p/w-q/w)+abs(p%w-q%w)==1
}

// Four rows of six lots. Flood only roads reachable from a clinic;
// homes count once regardless of how many roads touch their lot.
fn city(s:i64[20]&,tap:i64) {
    s[1]=cursor(s[1],6,4,tap);
    if (tap&16)==0 { return; }
    var tiles=[0;24];
    for p in 24 { tiles[p]=(s[7+p/6]>>(2*(p%6)))&3; }
    let p=s[1];
    let next=(tiles[p]+1)%4;
    s[7+p/6]+=(next-tiles[p])*(1<<(2*(p%6)));
    tiles[p]=next;
    var reached=[false;24];
    s[2]=0; s[3]=0;
    for i in 24 {
        if tiles[i]==3 { reached[i]=true; s[2]++; }
        if tiles[i]==2 { s[3]++; }
    }
    for k in 24 {
        var changed=false;
        for i in 24 {
            if reached[i] || tiles[i]!=1 { continue; }
            for j in 24 {
                if reached[j] && near(i,j,6) { reached[i]=true; changed=true; break; }
            }
        }
        if !changed { break; }
    }
    s[5]=0;
    for i in 24 {
        if tiles[i]!=2 { continue; }
        for j in 24 {
            if tiles[j]==1 && reached[j] && near(i,j,6) { s[5]++; break; }
        }
    }
    if s[5]>=10 { s[18]=1; }
}

// A crop matures after one or two watered nights. Stored produce is
// spent once, in contract order. Unwatered plots simply stop growing.
fn farm(s:i64[20]&,tap:i64) {
    s[1]=(s[1]+ax(tap)+4)%4;
    if ay(tap)<0 { s[2]=1-s[2]; }
    let i=7+s[1];
    if (tap&16)!=0 {
        if s[i]==0 { s[i]=s[2]+1; }
        else if s[4+i]>=s[i] {
            s[14+s[i]]++; s[i]=0; s[4+i]=0;
            let a=[2,0,1]; let b=[0,2,1];
            if s[15]>=a[s[5]] && s[16]>=b[s[5]] {
                s[15]-=a[s[5]]; s[16]-=b[s[5]]; s[5]++;
                if s[5]==3 { s[18]=1; }
            }
        } else { s[4]|=1<<s[1]; }
    }
    if ay(tap)>0 {
        s[3]++;
        if s[3]>=7 { s[18]=2; return; }
        for j in 4 { if ((s[4]>>j)&1)>0 && s[j+11]<s[j+7] { s[j+11]++; } }
        s[4]=0;
    }
}

fn week(s:i64[20]&,tap:i64) {
    s[1]=(s[1]+ax(tap)+4)%4;
    if (tap&16)==0 { return; }
    s[10]=0;
    if s[1]==0 { s[2]-=2; s[3]+=2; }
    else if s[1]==1 { s[2]=min(8,s[2]+5); }
    else {
        let friend=s[1]+5;
        if s[3]<1 || s[friend]==4 { s[10]=1; return; }
        s[2]--; s[3]--; s[friend]++;
        if s[friend]==4 { s[5]++; }
    }
    s[4]++;
    if s[2]<=0 { s[18]=2; }
    else if s[4]==21 { s[18]=if s[5]==2 {1} else {2}; }
}

fn pet(s:i64[20]&,tap:i64) {
    s[3]=max(0,s[3]-1);
    if s[3]==0 && ax(tap)!=0 {
        let i=if ax(tap)<0 {1} else {2};
        s[i]+=4; s[3]=10; s[4]=i;
    }
    if s[0]%32==0 { s[1]-=2; s[2]-=if s[0]%64==0 {3} else {1}; }
    if min(s[1],s[2])<2 || max(s[1],s[2])>12 { s[18]=2; return; }
    s[5]=s[0]/160;
    if s[5]==3 { s[18]=1; }
}

fn idle(s:i64[20]&,tap:i64) {
    if ax(tap)<0 { s[4]=1-s[4]; }
    if s[4]!=0 { return; }
    s[3]=(s[3]+1)%20;
    if (tap&16)!=0 { s[5]+=2*s[2]; }
    if ay(tap)<0 && s[5]>=10+5*s[1] { s[5]-=10+5*s[1]; s[1]++; }
    if ax(tap)>0 && s[5]>=40*s[2] { s[5]-=40*s[2]; s[2]*=2; }
    if s[3]==0 { s[5]+=s[1]*4*s[2]; }
    if s[5]>=1000 { s[18]=1; }
}

// Integration order matters: move, accelerate, then reflect with restitution 2/3.
fn bounce(s:i64[20]&,tap:i64) {
    if s[9]==0 {
        s[1]=min(12,max(4,s[1]+ax(tap)));
        s[2]=min(5,max(1,s[2]+ay(tap)));
        if (tap&16)!=0 { s[9]=1; s[7]=24; s[8]=0; s[5]=0; s[3]=0; s[4]=0; }
        return;
    }
    s[3]+=s[1]; s[4]+=s[7]; s[7]-=s[2];
    if s[4]<=0 {
        s[4]=0; s[7]=-s[7]*2/3; s[8]++;
        if abs(s[3]-s[10+s[5]])<=16 { s[5]++; }
        if s[5]==2 { s[18]=1; return; }
    }
    if s[8]>=3 || s[3]>780 {
        s[9]=0; s[6]--;
        if s[6]==0 { s[18]=2; }
    }
}

fn park(s:i64[20]&,held:i64) {
    s[2]=min(9,max(0,s[2]-ay(held)));
    if ay(held)==0 && s[0]%8==0 { s[2]=max(0,s[2]-1); }
    if s[2]>0 { s[1]+=ax(held)*(2+s[2]); }
    let old=s[3]; s[3]+=s[2];
    if s[1]<-170 || s[1]>170 { s[18]=2; return; }
    if s[5]<3 && old<210+230*s[5] && s[3]>=210+230*s[5] {
        if abs(s[1]-s[7+s[5]])>55 { s[18]=2; return; }
        s[5]++;
    }
    if s[3]>920 { s[18]=2; }
    if s[2]==0 && s[3]>=830 && s[3]<=920 && abs(s[1])<=42 { s[5]=4; s[18]=1; }
}

// Air brake costs no fuel but cannot reverse the ship. Rings must be
// traversed in sequence so a missed gate can be approached again.
fn flight(s:i64[20]&,held:i64) {
    if (held&16)!=0 { s[3]/=2; s[4]/=2; }
    else {
        s[3]=min(8,max(-8,s[3]+ax(held))); s[4]=min(8,max(-8,s[4]+ay(held)));
    }
    s[1]+=s[3]; s[2]+=s[4];
    if s[1]<55 || s[1]>905 { s[3]=-s[3]; }
    if s[2]<90 || s[2]>441 { s[4]=-s[4]; }
    let xs=[300,565,803,803,565,300,105]; let ys=[125,125,125,393,393,393,393];
    let dx=abs(s[1]-xs[s[5]]); let dy=abs(s[2]-ys[s[5]]);
    if dx<=30 && dy<=30 && dx*dx+dy*dy<=900 {
        s[5]++;
        if s[5]==7 { s[18]=1; return; }
    }
    s[6]-=if (held&15)==0 {1} else {2};
    if s[6]<=0 { s[18]=2; }
}

// ±100 ms at 20 Hz. A beat has exactly one judgement; spamming space
// early consumes that note instead of granting extra retries.
fn rhythm(s:i64[20]&,tap:i64) {
    if ay(tap)<0 { s[4]=1-s[4]; }
    if (tap&16)!=0 {
        let beat=(s[0]+6)/12;
        if beat>s[1] && beat<=32 {
            s[1]=beat;
            let error=s[0]-beat*12;
            if abs(error)<=2 { s[2]=2; s[5]++; s[3]++; }
            else { s[2]=if error<0 {1} else {3}; s[3]=0; }
            s[7]=s[0];
        }
    }
    if s[0]%12==4 && s[0]/12>s[1] {
        s[2]=4; s[3]=0; s[7]=s[0]; s[1]=s[0]/12;
    }
    if s[0]>=32*12+5 { s[18]=if s[5]>=24 {1} else {2}; }
}

// Five moving-target challenges. Each ten-second run consists of five
// two-second windows with one attempt each. Tie goes to sudden death.
fn party(s:i64[20]&,tap:i64,online:bool) {
    let turn=(s[0]-1)/200;
    let round=turn/2;
    let t=(s[0]-1)%200;
    s[1]=(turn+round)%2; s[2]=round+1;
    let phase=(t%40)*(2+round%4)%40;
    s[3]=if phase<=20 {phase} else {40-phase};
    s[4]=4+(round*7+t/40*5)%13;
    if t%40==0 { s[9]=0; }
    let button=if online && s[1]==1 { 512 } else { 16 };
    if (tap&button)!=0 && s[9]==0 {
        if abs(s[3]-s[4])<=2 { s[9]=1; s[7+s[1]]++; }
        else { s[9]=2; }
    }
    if s[0]%400==0 {
        s[5]=round+1;
        if s[5]>=5 && s[7]!=s[8] {
            s[18]=if online && s[8]>s[7] { 2 } else { 1 };
        }
    }
}

fn random(s:i64[20]&,limit:i64) -> i64 {
    s[17]=(s[17]*17+43)%1531;
    s[17]%limit
}

fn store_gems(s:i64[20]&,tiles:i64[25]&) {
    for y in 5 {
        var n=0;
        for x in 5 { n=n*5+tiles[5*y+4-x]; }
        s[7+y]=n;
    }
}

// All matches of a wave are scored simultaneously, including T-junctions.
fn wave(s:i64[20]&,tiles:i64[25]&) -> i64 {
    var destroy=[false;25];
    for i in 25 {
        if i%5<=2 && tiles[i]==tiles[i+1] && tiles[i]==tiles[i+2] {
            destroy[i]=true; destroy[i+1]=true; destroy[i+2]=true;
        }
        if i<15 && tiles[i]==tiles[i+5] && tiles[i]==tiles[i+10] {
            destroy[i]=true; destroy[i+5]=true; destroy[i+10]=true;
        }
    }
    var total=0;
    for x in 5 {
        var dest=20+x;
        for y in 5 {
            let src=20+x-5*y;
            if !destroy[src] { tiles[dest]=tiles[src]; dest-=5; }
            else { total++; }
        }
        while dest>=0 { tiles[dest]=random(s,4)+1; dest-=5; }
    }
    total
}

fn jewels(s:i64[20]&,tap:i64) {
    if s[4]>0 {
        s[4]--;
        if s[4]>0 { return; }
    } else {
        s[1]=cursor(s[1],5,5,tap);
        if (tap&16)==0 { return; }
        if s[2]==s[1]+1 { s[2]=0; return; }
        if s[2]==0 || !near(s[1],s[2]-1,5) { s[2]=s[1]+1; return; }
    }
    var tiles=[0;25];
    for y in 5 {
        var n=s[7+y];
        for x in 5 { tiles[5*y+x]=n%5; n/=5; }
    }
    let swapped=s[2]>0;
    if swapped {
        let temp=tiles[s[1]]; tiles[s[1]]=tiles[s[2]-1]; tiles[s[2]-1]=temp;
        s[2]=0; s[12]=0;
    }
    let points=wave(s,tiles);
    if points>0 {
        if swapped { s[3]++; }
        s[12]++; s[5]+=points;
        store_gems(s,tiles);
        s[4]=6;
    } else if swapped { s[12]=-1; }
    else if s[5]>=30 { s[18]=1; }
    else if s[3]>=10 { s[18]=2; }
}

fn pack(s:i64[20]&,tiles:i64[16]&) {
    for i in 4 {
        var row=0;
        for j in 4 { row=row*8+tiles[4*i+3-j]; }
        s[7+i]=row;
    }
}

// Each tile merges at most once per swipe. A full board is still playable
// if a neighboring pair can be combined.
fn merge(s:i64[20]&,tap:i64) {
    let dx=ax(tap); let dy=ay(tap);
    if dx==0 && dy==0 { return; }
    var tiles=[0;16];
    for i in 16 { tiles[i]=(s[7+i/4]>>(3*(i%4)))&7; }
    let step=if dx!=0 {-dx} else {-4*dy};
    var changed=false;
    for i in 4 {
        let start=if dx!=0 { i*4+(if dx>0 {3} else {0}) } else { i+(if dy>0 {12} else {0}) };
        var line=[0;4]; var end=0; var locked=false;
        for j in 4 {
            let value=tiles[start+j*step];
            if value==0 { continue; }
            if end>0 && !locked && line[end-1]==value {
                line[end-1]++; locked=true;
                s[5]=max(s[5],value+1);
            } else { line[end]=value; end++; locked=false; }
        }
        for j in 4 {
            let index=start+j*step;
            if tiles[index]!=line[j] { changed=true; }
            tiles[index]=line[j];
        }
    }
    if !changed { return; }
    s[1]++;
    var spaces=[0;16]; var count=0;
    for i in 16 {
        if tiles[i]==0 { spaces[count]=i; count++; }
    }
    let spawned=spaces[random(s,count)];
    tiles[spawned]=if s[1]%4==0 {2} else {1};
    s[2]=spawned;
    pack(s,tiles);
    if s[5]>=6 { s[18]=1; return; }
    if count==1 {
        for i in 16 {
            if i%4<3 && tiles[i]==tiles[i+1] { return; }
            if i<12 && tiles[i]==tiles[i+4] { return; }
        }
        s[18]=2;
    }
}

fn crate_at(s:i64[20]&,p:i64) -> i64 {
    for i in 2..5 { if s[i]==p { return i; } }
    0
}

fn floor_cell(p:i64) -> bool {
    p>=7 && p<42 && p%7>0 && p%7<6 && p!=17 && p!=10
}

// Three bits per reversible move. Each word stores the direction and
// whether a crate moved. The rolling journal holds 50 consecutive undos.
fn boxes(s:i64[20]&,tap:i64) {
    let steps=[-1,1,-7,7];
    if (tap&16)!=0 {
        if s[7]==0 { return; }
        s[7]--;
        let index=8+s[7]/5;
        let n=s[index]%8; let d=steps[n%4]; s[index]/=8;
        if n>=4 { s[crate_at(s,s[1]+d)]=s[1]; }
        s[1]-=d;
    } else {
        if (tap&15)==0 { return; }
        var n=0;
        for i in 4 { if ((tap>>i)&1)!=0 { n=i; break; } }
        let d=steps[n]; let dest=s[1]+d;
        if !floor_cell(dest) { return; }
        let crate=crate_at(s,dest);
        if crate!=0 {
            if !floor_cell(dest+d) || crate_at(s,dest+d)>0 { return; }
            s[crate]=dest+d; n+=4;
        }
        s[1]=dest;
        if s[7]==50 {
            for j in 8..17 { s[j]=s[j+1]; }
            s[17]=0; s[7]=45;
        }
        let index=8+s[7]/5;
        s[index]=8*s[index]+n; s[7]++;
    }
    s[5]=0;
    for i in 2..5 { if s[i]==8 || s[i]==12 || s[i]==38 { s[5]++; } }
    if s[5]==3 { s[18]=1; }
}

fn passage(s:i64[20]&,p:i64) {
    s[7+p/13]|=1<<(p%13);
}

fn open_cell(s:i64[20]&,p:i64) -> bool {
    p>=0 && p<117 && ((s[7+p/13]>>(p%13))&1)>0
}

// Seeded depth-first carving plus a shortcut. Store the actual floor mask,
// so the renderer does not need its own maze generator.
fn carve(s:i64[20]&) {
    let delta=[-1,1,-13,13];
    var stack=[0;24];
    stack[0]=14; passage(s,14); s[1]=14;
    var top=1;
    while top>0 {
        let here=stack[top-1];
        var options=[0;4]; var n=0;
        for i in 4 {
            if (i==0 && here%13<=1) || (i==1 && here%13>=11) { continue; }
            let p=here+2*delta[i];
            if p>0 && p<117 && !open_cell(s,p) { options[n]=delta[i]; n++; }
        }
        if n==0 { top--; }
        else {
            let d=options[random(s,n)];
            passage(s,here+d); passage(s,here+2*d);
            stack[top]=here+2*d; top++;
        }
    }
    for i in 1..12 {
        let p=52+i;
        if i%2==1 && !open_cell(s,p) { passage(s,p); break; }
    }
}

fn labyrinth(s:i64[20]&,held:i64,tap:i64) {
    s[3]=max(s[3]-1,0);
    if s[3]>0 && (tap&15)==0 { return; }
    let d=if ax(held)!=0 { ax(held) } else { ay(held)*13 };
    if d==0 || !open_cell(s,s[1]+d) { return; }
    s[1]+=d; s[3]=4;
    if s[1]==24 { s[5]=1; }
    if s[1]==92 && s[5]==1 { s[5]=2; s[18]=1; }
}

// Letter rack S T A R E. Base-six indices encode STAR, EAST, RATE, TEAR, SEAT.
fn spell(s:i64[20]&,tap:i64) {
    s[1]=(s[1]+ax(tap)+5)%5;
    if ay(tap)>0 { s[2]=0; s[3]=0; s[4]=0; s[8]=0; }
    if (tap&16)==0 { return; }
    if s[3]==4 { s[2]=0; s[3]=0; s[4]=0; s[8]=0; }
    if ((s[4]>>s[1])&1)!=0 { return; }
    s[2]=6*s[2]+s[1]+1; s[3]++; s[4]|=1<<s[1];
    if s[3]==4 {
        let words=[310,1196,989,634,416];
        s[8]=2;
        for i in 5 {
            if words[i]==s[2] {
                if ((s[7]>>i)&1)==0 {
                    s[7]|=1<<i; s[5]++; s[8]=1;
                } else { s[8]=3; }
            }
        }
        if s[5]==5 { s[18]=1; }
    }
}

fn sprint(s:i64[20]&,tap:i64) {
    if (tap&20)!=0 && s[2]==0 { s[3]=18; }
    s[2]=max(0,s[2]+s[3]); s[3]=max(-18,s[3]-2);
    s[4]=10+s[5]/60;
    s[1]+=s[4]; s[5]=s[1]/10;
    for i in 10 {
        let x=420+i*475;
        if i%2==0 {
            if abs(s[1]-x)<=39 && s[2]<49 { s[18]=2; }
        } else {
            if abs(s[1]-x)<=59 && s[2]==0 { s[18]=2; }
        }
    }
    if s[5]>=500 { s[18]=1; }
}

fn tick(g:i64,s:i64[20]&,held:i64,tap:i64) {
    if s[0]==0 {
        if g==21 { s[3]=6; s[11]=6; s[12]=10; s[13]=13; }
        if g==22 { s[13]=2; s[14]=2; }
        if g==26 { s[2]=6; s[3]=2; }
        if g==27 { s[1]=8; s[2]=8; }
        if g==28 { s[2]=1; }
        if g==29 { s[1]=6; s[2]=3; s[10]=225; s[11]=378; }
        if g==31 { s[1]=105; s[2]=393; s[6]=800; }
        if g==34 {
            s[17]=11;
            var tiles=[0;25];
            for i in 25 { tiles[i]=random(s,4)+1; }
            for i in 20 { if wave(s,tiles)==0 { break; } }
            store_gems(s,tiles);
        }
        if g==35 { s[17]=42; s[5]=1; s[7]=1; s[8]=8; }
        if g==36 { s[1]=37; s[2]=15; s[3]=19; s[4]=31; }
        if g==37 { s[17]=29; carve(s); }
        if g==30 { s[7]=-90; s[8]=90; s[9]=-90; }
        return;
    }
    if g==20 { deck(s,tap); }
    if g==21 { battler(s,tap); }
    if g==22 {
        // Filter the edges before taking a turn. A held button on the
        // inactive controller must not carry over into a new move.
        let visitor=(held&1024)!=0 && s[2]==1;
        race(s,if visitor { (tap>>5)&31 } else { tap&31 });
        if visitor && s[18]==1 { s[18]=2; }
    }
    if g==23 { freight(s,tap); }
    if g==24 { city(s,tap); }
    if g==25 { farm(s,tap); }
    if g==26 { week(s,tap); }
    if g==27 { pet(s,tap); }
    if g==28 { idle(s,tap); }
    if g==29 { bounce(s,tap); }
    if g==30 { park(s,held); }
    if g==31 { flight(s,held); }
    if g==32 { rhythm(s,tap); }
    if g==33 { party(s,tap,(held&1024)!=0); }
    if g==34 { jewels(s,tap); }
    if g==35 { merge(s,tap); }
    if g==36 { boxes(s,tap); }
    if g==37 { labyrinth(s,held,tap); }
    if g==38 { spell(s,tap); }
    if g==39 { sprint(s,tap); }
}
