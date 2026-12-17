namespace first;
import std;

fn axis(b:i64) -> i64 { ((b>>1)&1)-(b&1) }
fn wrap(x:i64,b:i64,n:i64) -> i64 { (x+axis(b)+n)%n }
fn wave(t:i64,n:i64) -> i64 { min(t%(2*n),2*n-t%(2*n)) }
fn count(mask:i64,n:i64) -> i64 {
    var v=0;
    for i in n { v+=(mask>>i)&1; }
    v
}

// The red wind-up resolves every 48 frames. Counters require a close parry.
fn fight(s:i64[20]&,h:i64,b:i64) {
    s[1]=clamp(s[1]+axis(h)*9,0,240);
    s[2]=s[0]%48;
    if s[2]==0 { s[3]=0; }
    if s[2]==30 && s[1]>=160 {
        if (h&8)!=0 { s[3]=1; }
        else { s[6]--; s[1]=80; }
    }
    if s[3]==1 && s[1]>=160 && (b&16)!=0 {
        s[3]=2; s[4]++;
        if s[4]==3 { s[5]++; s[4]=0; s[6]=3; s[1]=0; }
    }
    if s[6]<=0 { s[18]=2; }
    if s[5]==2 { s[18]=1; }
}

fn islands(s:i64[20]&,h:i64) {
    let xs=[-30,0,30,24,-24];
    let ys=[-10,-15,-10,12,12];
    s[1]=clamp(s[1]+axis(h),-38,38);
    s[2]=clamp(s[2]+axis(h>>2),-17,17);
    for i in 5 {
        let x=s[1]-xs[i];
        let y=s[2]-ys[i];
        if x*x+y*y<=9 { s[3]=s[3]|(1<<i); }
    }
    s[5]=count(s[3],5);
    if s[5]>=3 && s[1]*s[1]+s[2]*s[2]<=9 { s[18]=1; }
}

fn shop(s:i64[20]&,b:i64) {
    if s[0]==0 { s[1]=3; s[6]=10; }
    s[1]=clamp(s[1]+axis(b),1,6);
    if (b&4)!=0 && s[6]>=2 { s[6]-=2; s[2]++; }
    s[4]=max(0,6+s[3]%2-s[1]);
    if (b&16)!=0 {
        s[7]=min(s[2],s[4]); s[2]-=s[7]; s[5]+=s[7];
        s[6]+=s[1]*s[7]; s[3]++;
        if s[3]==5 { s[18]=if s[5]>=10 && s[6]>=10 { 1 } else { 2 }; }
    }
}

// A deterministic three-card draw. Charge, combo and life of the hand are guest state.
fn cards(s:i64[20]&,b:i64) {
    if s[0]==0 { s[2]=1; s[6]=3; }
    if (b&8)!=0 {
        if s[2]>=6 { s[18]=2; return; }
        s[2]++; s[3]=0; s[4]=0; s[6]=3; s[1]=0; s[7]=0;
    }
    s[1]=wrap(s[1],b,3);
    for i in 3 {
        let kind=(s[2]+2+i*(1+s[2]%2))%3;
        s[10+i]=kind;
        s[13+i]=if kind==2 { 2 } else { 1 };
    }
    let i=s[1];
    let card=s[10+i];
    s[16]=s[13+i]+(if s[4]>0 && s[4]%3==card { 2 } else { 0 });
    if (b&16)!=0 && ((s[3]>>i)&1)==0 && s[6]>=s[13+i] {
        s[7]=s[16]; s[8]=s[0]; s[9]=i; s[5]+=s[7];
        s[4]=card+1; s[3]=s[3]|(1<<i); s[6]-=s[13+i];
        if s[5]>=10 { s[18]=1; }
        else if s[2]==6 {
            var can_play=false;
            for j in 3 { if ((s[3]>>j)&1)==0 && s[6]>=s[13+j] { can_play=true; } }
            if !can_play { s[18]=2; }
        }
    }
}

fn forts(s:i64[20]&,b:i64) {
    s[1]=wrap(s[1],b,2);
    if (b&12)!=0 { s[2]=1-s[2]; }
    if (b&16)==0 { return; }
    s[7+s[2]*2+s[1]]+=2; s[3]++;
    if s[3]%2==0 { s[7+s[4]%4]--; s[4]++; }
    s[5]=0;
    for i in 4 { if s[7+i]>0 { s[5]++; } }
    if s[4]==6 { s[18]=if s[5]>=3 { 1 } else { 2 }; }
}

fn quest(s:i64[20]&,b:i64) {
    if s[0]==0 { s[5]=1; }
    s[1]=wrap(s[1],b,2);
    if s[5]==3 {
        if (s[3]&b)!=0 { s[18]=1; }
    } else if s[5]==2 && s[3]==0 {
        s[3]=b&12;
    } else if (b&16)!=0 {
        if s[1]==1 { s[6]--; s[2]+=2; }
        else { s[6]=min(3,s[6]+1); s[2]++; }
        if s[6]<=0 { s[18]=2; }
        if s[2]>=3 { s[2]-=3; s[5]++; }
    }
}

fn stars(s:i64[20]&,b:i64) {
    let marks=[16,36,22,6,32,14,39,9,19,35];
    if s[0]==0 { s[1]=5; s[2]=1; s[4]=marks[0]; return; }
    if (b&16)!=0 { s[2]= -s[2]; }
    s[1]+=s[2];
    if s[1]==0 || s[1]==44 { s[2]= -s[2]; s[3]=0; }
    if s[1]==s[4] {
        s[3]++;
        if s[3]==5 { s[5]++; s[3]=0; }
        if s[5]==2 { s[18]=1; return; }
        s[4]=marks[s[5]*5+s[3]];
    }
}

fn lamp(i:i64) -> i64 { ((7<<i)>>1)&127 }
fn circuit(s:i64[20]&,b:i64) {
    if s[0]==0 || (b&4)!=0 { s[2]=127^lamp(0)^lamp(3)^lamp(6); s[3]=0; }
    s[1]=wrap(s[1],b,7);
    if (b&8)!=0 && s[3]>0 { s[3]--; s[2]=s[2]^lamp(s[7+s[3]]); }
    if (b&16)!=0 {
        s[2]=s[2]^lamp(s[1]); s[7+s[3]]=s[1]; s[3]++;
    }
    s[5]=count(s[2],7);
    if s[5]==7 { s[18]=1; }
    else if s[3]==8 { s[18]=2; }
}

fn ruins(s:i64[20]&,b:i64) {
    if (b&16)!=0 && s[1]==5 { s[2]=1; }
    if (b&4)!=0 && s[1]==1 { s[1]=3; }
    else if (b&8)!=0 && s[1]==7 { s[1]=9; }
    else if (b&2)!=0 {
        if s[1]==1 || s[1]==7 { s[6]--; }
        else if s[1]!=5 || s[2]==1 { s[1]++; }
    }
    s[5]=if s[1]>=9 { 2 } else if s[1]>=3 { 1 } else { 0 };
    if s[1]>=10 { s[18]=1; }
    if s[6]<=0 { s[18]=2; }
}

fn platforms(s:i64[20]&,h:i64,b:i64) {
    s[7]=wave(s[0],16)-8;
    if s[0]==0 { s[4]=1; return; }
    let old=s[2];
    if (b&16)!=0 && s[4]==1 { s[3]=if (h&4)!=0 { 14 } else { 11 }; s[4]=0; }
    s[1]=clamp(s[1]+axis(h)*2,0,210);
    s[2]+=s[3]; s[3]-=if s[3]>0 && (h&16)==0 { 2 } else { 1 };
    s[4]=0;
    for i in 6 {
        let x=i*40+(if i==3 { s[7] } else { 0 });
        let y=i*8;
        if old>=y && s[2]<=y && abs(s[1]-x)<=14 {
            s[2]=y; s[3]=0; s[4]=1; s[5]=i;
        }
    }
    if s[2]< -32 { s[18]=2; }
    if s[5]==5 { s[18]=1; }
}

fn blades(s:i64[20]&,h:i64,b:i64) {
    if s[0]==0 { s[1]=5; s[3]=2; s[4]=12; }
    if s[1]<=0 {
        if (b&3)==0 { return; }
        if (b&1)!=0 { s[3]+=2; } else { s[4]-=4; }
        s[1]=5+s[5]*3;
    }
    s[2]=max(0,s[2]-1);
    if s[0]%40==36 && (h&8)==0 { s[6]--; }
    if (h&16)!=0 && s[2]==0 && (h&8)==0 {
        s[1]-=s[3]; s[2]=s[4];
        if s[1]<=0 { s[5]++; }
    }
    if s[6]<=0 { s[18]=2; }
    else if s[5]==3 { s[18]=1; }
}

fn guild(s:i64[20]&,b:i64,online:bool) {
    s[1]=wrap(s[1],b,3);
    if (b&16)!=0 { s[2]=s[2]|(1<<s[1]); }
    for i in 3 { s[7+i]=min(3,s[0]/(22+i*9)); }
    if online {
        // The visiting player owns the miner slot. Only real deposits count.
        s[3]=wrap(s[3],b>>5,3);
        if (b&512)!=0 { s[4]|=1<<s[3]; }
        s[7]=count(s[4],3);
    }
    s[5]=count(s[2],3)+s[7]+s[8]+s[9];
    if s[5]==12 { s[18]=1; }
}

fn bridge(s:i64[20]&,h:i64,b:i64) {
    if s[0]==0 { s[2]=1; }
    s[1]=wrap(s[1],b,7);
    if (b&16)!=0 {
        let bit=1<<s[1];
        let row=7+s[2];
        if (h&8)!=0 {
            if (s[row]&bit)!=0 { s[row]=s[row]^bit; s[3]--; s[row+3]=s[row+3]&(127^bit); }
        } else if (s[row]&bit)!=0 { s[row+3]=s[row+3]^bit; }
        else if s[3]<10 { s[row]=s[row]|bit; s[3]++; }
    } else { s[2]=wrap(s[2],b>>2,3); }
    s[5]=0;
    for i in 7 {
        if ((s[8]>>i)&1)==0 || ((s[11]>>i)&1)!=0 { break; }
        s[5]++;
    }
    if s[5]==7 { s[18]=1; }
}

fn shelter(s:i64[20]&,b:i64) {
    if s[0]==0 { s[6]=10; return; }
    s[4]=max(0,s[4]-1);
    if s[4]==0 && (b&3)!=0 {
        if (b&1)!=0 { s[1]++; } else { s[2]++; }
        s[4]=12;
    }
    if (b&4)!=0 && s[2]>=3 && s[3]==0 { s[3]=1; s[2]-=3; }
    if (b&16)!=0 && s[1]>0 { s[6]=min(12,s[6]+5); s[1]--; }
    if s[0]%40==0 { s[6]--; }
    if s[0]%200==0 { s[5]++; if s[3]==0 { s[6]-=5; } }
    if s[6]<=0 { s[18]=2; }
    else if s[5]>=3 { s[18]=if s[3]==1 { 1 } else { 2 }; }
}

fn tower(s:i64[20]&,b:i64) {
    if s[0]==0 { s[6]=9; s[2]=1; s[7]=17; }
    if s[4]==1 {
        s[1]=wrap(s[1],b,3);
        if (b&16)==0 { return; }
        if s[1]==0 { s[2]++; }
        else if s[1]==1 { s[6]+=4; }
        else { s[3]+=2; }
        s[4]=0; s[7]=(s[7]*37+11)%101;
    } else if (b&16)!=0 {
        s[6]-=max(1,s[8]-s[2]-s[3]); s[3]=0;
        if s[6]<=0 { s[18]=2; }
        else { s[5]++; s[4]=1; if s[5]==5 { s[18]=1; } }
    }
    s[8]=3+s[5]+s[7]%3;
}

fn sneak(s:i64[20]&,h:i64) {
    s[1]=clamp(s[1]+axis(h),0,72);
    s[2]=clamp(s[2]+axis(h>>2),-13,13);
    s[3]=wave(s[0]/2,22)-11;
    s[4]=wave(s[0]/2+21,22)-11;
    if (abs(s[1]-22)<=5 && abs(s[2]-s[3])<=6) || (abs(s[1]-50)<=5 && abs(s[2]-s[4])<=6) {
        s[7]+=8;
    } else { s[7]=max(0,s[7]-1); }
    if s[1]>=70 && abs(s[2])<3 { s[5]=1; }
    if s[7]>=100 { s[18]=2; }
    else if s[5]==1 && s[1]<=2 { s[5]=2; s[18]=1; }
}

fn realms(s:i64[20]&,b:i64) {
    if s[0]==0 { s[1]=3; s[2]=8; s[5]=1; s[6]=5; }
    s[1]=wrap(s[1],b,7);
    let bit=1<<s[1];
    if (b&4)!=0 && (s[2]&bit)!=0 && (s[3]&bit)==0 {
        s[3]=s[3]|bit; s[6]+=4; s[4]++;
    } else if (b&16)!=0 && (s[2]&bit)==0 && (s[2]&((bit<<1)|(bit>>1)))!=0 {
        s[2]=s[2]|bit; s[5]++; s[6]-=2+s[1]%2; s[4]++;
    }
    if s[6]<0 { s[18]=2; }
    else if s[5]==5 { s[18]=1; }
    else if s[4]>=10 { s[18]=2; }
}

fn mines(s:i64[20]&,b:i64) {
    if s[0]==0 { s[7]=1; s[8]=1; s[9]=4; s[10]=4; return; }
    s[1]=wrap(s[1],b,2);
    for i in 2 {
        if s[11+i]>0 { s[11+i]--; if s[11+i]==0 { s[7+i]++; } }
        if s[0]%20==0 { s[9+i]+=s[7+i]; }
    }
    let i=s[1];
    if (b&4)!=0 && s[9+i]>=2 && s[11+i]==0 {
        s[11+i]=40; s[9+i]-=2;
    }
    if (b&16)!=0 && s[9]>=12 && s[10]>=12 {
        s[9]-=12; s[10]-=12; s[5]++;
        if s[5]==3 { s[18]=1; }
    }
}

fn squad(s:i64[20]&,b:i64) {
    if s[0]==0 { s[2]=3; s[3]=1; s[11]=1; s[12]=2; }
    let i=s[1];
    let x=clamp(s[7+i]+axis(b),0,6);
    let y=clamp(s[10+i]+axis(b>>2),0,2);
    let cost=if x==2+y { 2 } else { 1 };
    if s[7+i]<6 && (b&15)!=0 && cost<=s[2] {
        s[7+i]=x; s[10+i]=y; s[2]-=cost;
        if x==6 { s[5]++; s[2]=0; }
    }
    if s[2]==0 || (b&16)!=0 {
        s[2]=3; s[1]=(s[1]+1)%3;
        if s[1]==0 { s[3]++; }
    }
    if s[5]==3 { s[18]=1; } else if s[3]>5 { s[18]=2; }
}

fn defense(s:i64[20]&,b:i64) {
    if s[0]==0 { s[2]=3; }
    s[1]=wrap(s[1],b,5);
    let i=s[1]+7;
    if s[3]==0 {
        if s[2]>0 && (b&4)!=0 && s[i]>=0 { s[i]++; s[2]--; }
        if s[2]>0 && (b&8)!=0 && s[i]==0 { s[i]= -1; s[2]--; }
        if (b&16)!=0 { s[3]=1; s[4]=8+6*s[5]; }
        return;
    }
    let lane=min(4,s[3]/16);
    if s[7+lane]>0 && (s[3]-1)%4==0 { s[4]-=s[7+lane]; }
    if s[7+lane]<0 { s[12]=48; }
    if s[12]>0 { s[12]--; }
    if s[12]==0 || s[0]%2==0 { s[3]++; }
    if s[3]>=80 || s[4]<=0 {
        if s[4]>0 { s[6]--; }
        s[5]++; s[2]+=2; s[3]=0;
        if s[6]<=0 { s[18]=2; } else if s[5]>=5 { s[18]=1; }
    }
}

fn tick(g:i64,s:i64[20]&,h:i64,b:i64) {
    if g==0 { fight(s,h,b); }
    else if g==1 { islands(s,h); }
    else if g==2 { shop(s,b); }
    else if g==3 { cards(s,b); }
    else if g==4 { forts(s,b); }
    else if g==5 { quest(s,b); }
    else if g==6 { stars(s,b); }
    else if g==7 { circuit(s,b); }
    else if g==8 { ruins(s,b); }
    else if g==9 { platforms(s,h,b); }
    else if g==10 { blades(s,h,b); }
    else if g==11 { guild(s,b,(h&1024)!=0); }
    else if g==12 { bridge(s,h,b); }
    else if g==13 { shelter(s,b); }
    else if g==14 { tower(s,b); }
    else if g==15 { sneak(s,h); }
    else if g==16 { realms(s,b); }
    else if g==17 { mines(s,b); }
    else if g==18 { squad(s,b); }
    else { defense(s,b); }
}
