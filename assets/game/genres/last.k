namespace last;
import std;

// Each function owns its snapshot, including simulated opponents. No hidden
// random state: restarting with the same input reproduces the same round.
fn distance(v:i64) -> i64 { max(v,-v) }
fn sweep(t:i64, span:i64) -> i64 { span-distance(t%(span*2)-span) }
fn axis(keys:i64) -> i64 { ((keys>>1)&1)-(keys&1) }
fn vertical(keys:i64) -> i64 { axis(keys>>2) }

fn circuit(s:i64[20]&, x:i64, y:i64) {
    let gates=[140,-120,-170,100];
    s[2]=clamp(s[2]*9/10+2*x,-10,10);
    s[1]=clamp(s[1]+s[2],-300,300);
    s[3]+=2-y;
    if s[3]<100 { return; }
    s[3]-=100;
    if distance(s[1]-gates[s[5]%4])>68 { s[18]=2; return; }
    s[5]+=1;
    if s[5]==4 { s[7]=s[0]; }
    if s[5]==8 { s[8]=s[0]-s[7]; s[18]=1; }
}

// Tennis. The landing spot depends on the contact frame. An early hit
// pulls right, a late one goes left. The machine also has finite reach.
fn rally(s:i64[20]&, x:i64, hit:bool, online:bool, other:i64, volley:bool) {
    s[1]=clamp(s[1]+x*12,-280,280);
    if online { s[2]=clamp(s[2]+other*12,-280,280); }
    if s[8]==0 {
        s[3]+=1;
        if (s[5]+s[9])%2==0 {
            s[7]=s[1];
            if !hit { return; }
            s[4]=clamp(s[1]*2,-260,260);
            s[8]=1;
        } else {
            s[7]=s[2];
            if online {
                if !volley { return; }
                s[4]=clamp(s[2]*2,-260,260);
            } else {
                if s[3]<20 { return; }
                s[4]=if s[9]%2==0 { 144 } else { -144 };
            }
            s[8]=2;
        }
        s[3]=28;
        return;
    }
    s[7]+=(s[4]-s[7])/s[3];
    s[3]-=1;
    if s[8]==1 {
        if online {
            if volley && s[3]<=7 && distance(s[2]-s[7])<=62 {
                s[4]=clamp((s[3]-3)*80,-260,260);
                s[3]=28; s[8]=2;
            } else if s[3]==0 {
                s[5]+=1; s[8]=0;
                if s[5]==5 { s[18]=1; }
            }
            return;
        }
        s[2]+=clamp(s[4]-s[2],-5,5);
        if s[3]==0 {
            if distance(s[2]-s[4])<=40 {
                s[4]=if s[1]>0 { -144 } else { 144 };
                s[8]=2; s[3]=28;
            } else {
                s[5]+=1; s[8]=0;
                if s[5]==5 { s[18]=1; }
            }
        }
    } else if hit && s[3]<=7 && distance(s[1]-s[7])<=62 {
        s[4]=clamp((s[3]-3)*80,-260,260);
        s[3]=28; s[8]=1;
    } else if s[3]==0 {
        s[9]+=1; s[8]=0;
        if s[9]==5 { s[18]=2; }
    }
}

fn football(s:i64[20]&, x:i64, y:i64, kick:bool) {
    let px=[110,360,620,865];
    let py=[260,174,338];
    s[3]=190+sweep(s[0]*4,140); // keeper
    if s[4]>0 {
        let n=s[5]+1;
        let dest=if n<3 { py[n] } else { s[7] };
        s[1]+=(px[n]-s[1])/s[4];
        s[2]+=(dest-s[2])/s[4];
        s[4]-=1;
        if s[4]==0 {
            if n==3 && (distance(s[2]-260)>74 || distance(s[2]-s[3])<=24) {
                s[6]-=1; s[5]=0; s[1]=px[0]; s[2]=py[0];
                if s[6]==0 { s[18]=2; }
            } else {
                s[5]=n;
                if n==3 { s[18]=1; }
            }
        }
        return;
    }
    s[1]=clamp(s[1]+x*6,px[s[5]],px[s[5]]+170);
    s[2]=clamp(s[2]+y*6,122,398);
    if kick && s[1]>=px[s[5]]+84 { s[4]=10; s[7]=s[2]; }
}

fn hoops(s:i64[20]&, hold:bool) {
    let rims=[650,750,550,700,600];
    if s[2]==0 {
        if hold { s[1]=min(30,s[1]+1); return; }
        if s[1]==0 { return; }
        s[2]=1;
    }
    let t=s[2];
    s[3]=150+t*s[1];
    s[4]=370-32*t+t*t;
    // Only score on the downward rim crossing, not while ascending.
    if t==25 && distance(s[3]-rims[s[7]])<=28 {
        s[5]+=1; s[8]=1;
    }
    if t<32 { s[2]+=1; return; }
    s[7]+=1;
    if s[5]>=3 { s[18]=1; }
    else if s[7]==5 { s[18]=2; }
    s[1]=0; s[2]=0; s[8]=0;
}

fn ferry(s:i64[20]&, select:i64, accept:bool) {
    if select!=0 { s[1]=if select<0 { 0 } else { 1 }; }
    if !accept { return; }
    if s[5]==0 { s[2]=1-s[1]; }     // rescue the keeper
    if s[5]==1 { s[3]=s[1]; }       // carry the lantern
    if s[5]==2 {
        let home=(s[1]==0 && s[2]==1) || (s[1]==1 && s[3]==1);
        s[18]=if home { 1 } else { 2 };
    }
    s[5]+=1; s[4]=s[1]; s[1]=0;
}

fn portrait(s:i64[20]&, select:i64, accept:bool) {
    if select!=0 { s[1]=if select<0 { 0 } else { 1 }; }
    if !accept { return; }
    if s[5]==0 { s[2]=s[1]; s[3]=s[1]; }
    else {
        if s[1]==0 { s[2]+=1; }
        s[18]=if s[2]==2 { 1 } else { 2 };
    }
    s[5]+=1; s[1]=0;
}

// A patrol crosses the darkened hall; only nearby clues are illuminated.
fn lantern(s:i64[20]&, x:i64, y:i64) {
    let cx=[134,826,826];
    let cy=[130,130,392];
    s[1]=clamp(s[1]+x*7,94,866);
    s[2]=clamp(s[2]+y*7,106,418);
    s[3]=160+sweep(4*s[0],640);
    s[4]=260+sweep(s[0],52)-26;
    let d=distance(s[1]-s[3])+distance(s[2]-s[4]);
    s[17]=if d<135 && s[7]==0 && s[10]==0 { 1 } else { 0 };
    s[7]=if d<135 { 1 } else { 0 };
    if d<39 { s[18]=2; return; }
    for i in 3 {
        if (s[8]&(1<<i))==0 && distance(s[1]-cx[i])+distance(s[2]-cy[i])<44 {
            s[8]|=1<<i; s[5]+=1;
        }
    }
    if s[5]==3 && distance(s[1]-134)+distance(s[2]-392)<48 { s[18]=1; }
}

fn casebook(s:i64[20]&, x:i64, y:i64, link:bool) {
    s[1]=(s[1]+x+3)%3;
    s[2]=(s[2]+y+3)%3;
    if !link { return; }
    if s[5]==2 {
        if s[1]==2 { s[18]=1; return; }
        s[6]-=1;
    } else {
        let solutions=[2,0,-1];
        if solutions[s[1]]!=s[2] { s[6]-=1; }
        else if (s[3]&(1<<s[1]))==0 { s[3]|=1<<s[1]; s[5]+=1; }
    }
    if s[6]==0 { s[18]=2; }
}

fn scope(s:i64[20]&, x:i64, y:i64, fire:bool) {
    s[1]=clamp(s[1]+x*15,-310,310);
    if y!=0 { s[2]=(s[2]+3+y)%3; }
    s[3]=sweep(s[0]*5+263*s[5],540)-270;
    s[4]=(s[5]*2+1)%3;
    s[7]=max(0,s[7]-1);
    if fire && s[7]==0 {
        s[7]=4;
        if distance(s[3]-s[1])<=38 && s[2]==s[4] {
            s[5]+=1;
            if s[5]==10 { s[18]=1; }
        } else { s[6]-=1; if s[6]==0 { s[18]=2; } }
    }
}

fn shoulder(s:i64[20]&, x:i64, y:i64, fire:bool) {
    let bx=[-160,240,0,-240,160];
    let by=[220,140,180,120,240];
    s[1]=clamp(s[1]+8*x,-300,300);
    s[2]=clamp(s[2]+5*y,100,280);
    s[7]=max(0,s[7]-1);
    if fire {
        s[7]=5;
        if distance(s[1]-bx[s[5]])<=23 && distance(s[2]-by[s[5]])<=23 {
            s[5]+=1;
            if s[5]==5 { s[18]=1; }
        } else { s[6]-=1; if s[6]==0 { s[18]=2; } }
    }
}

// Six moving curtains in three waves. Stars pass through their safe
// openings. The final wave leaves less time to switch lanes.
fn curtains(s:i64[20]&, x:i64, y:i64) {
    let gaps=[-180,0,180,60,-180,60];
    s[1]=clamp(s[1]+x*10,-270,270);
    s[2]=clamp(s[2]+y*6,230,416);
    let i=s[3];
    let phase=s[4];
    let speed=6+i/2*2;
    let row=84+phase*speed;
    let center=gaps[i]+(i/2)*(phase%8-4);
    if s[7]==0 && distance(row-s[2])<=13 {
        if distance(s[1]-center)>46 { s[18]=2; return; }
        if distance(s[1]-center)<=27 { s[5]+=1; }
        s[7]=1;
    }
    if row>434 {
        if i==5 { s[18]=if s[5]>=5 { 1 } else { 2 }; }
        else { s[3]+=1; s[4]=0; s[7]=0; }
    } else { s[4]+=1; }
}

fn rail(s:i64[20]&, x:i64, y:i64, fire:bool) {
    let positions=[-160,60,220,-40,-230,170,-100,240];
    let signs=[-1,1,-1,-1,1,1,-1,1];
    s[1]=clamp(s[1]+x*10,-300,300);
    if y!=0 { s[2]=y; }
    s[3]=if fire && x!=0 { 1 } else { 0 };
    if s[3]==1 && s[2]==signs[s[5]] && distance(s[1]-positions[s[5]])<=20 {
        s[5]+=1;
        if s[5]==8 { s[18]=1; }
    }
}

// Three contested lanes. Squads add sustained pressure for several seconds;
// the other side rotates its reserves, counterattacking on the marked lane.
fn lanes(s:i64[20]&, y:i64, deploy:bool, online:bool, other:i64, defend:bool) {
    s[1]=(s[1]+3+y)%3;
    s[2]=min(40,s[2]+1);
    if deploy && s[2]>=20 {
        s[7+s[1]]+=4; s[2]-=20;
    }
    if online {
        if s[0]==1 { s[3]=1; s[4]=40; }
        s[3]=(s[3]+3+other)%3;
        s[4]=min(40,s[4]+1);
        if defend && s[4]>=20 { s[13+s[3]]+=4; s[4]-=20; }
    } else { s[3]=(s[0]/60)%3; }
    if s[0]%20!=0 { return; }
    for i in 3 {
        let pressure=if i==s[3] { 6 } else { 2 };
        let attack=if online { s[13+i] } else { pressure };
        s[10+i]=clamp(s[10+i]+s[7+i]-attack,0,100);
        s[7+i]=max(0,s[7+i]-1);
        if online { s[13+i]=max(0,s[13+i]-1); }
        else if s[10+i]==0 { s[18]=2; return; }
    }
    s[5]=max(s[10],max(s[11],s[12]));
    if online && min(s[10],min(s[11],s[12]))==0 {
        // Both bases can fall on the same tick. Continue for the middle lane.
        if s[5]==100 {
            for i in 3 {
                if s[10+i]==0 || s[10+i]==100 { s[10+i]=50; s[7+i]=0; s[13+i]=0; }
            }
            s[5]=max(s[10],max(s[11],s[12]));
        } else { s[18]=2; }
        return;
    }
    if s[5]==100 { s[18]=1; }
}

fn ring(s:i64[20]&, x:i64, y:i64, online:bool, other:i64) {
    s[1]=clamp(s[1]+x*4,-180,180);
    s[2]=clamp(s[2]+y*4,-168,168);
    s[3]=min(s[0]/5,80);
    s[4]=max(20,168-s[0]/3);
    s[7]=sweep(s[0]*3,320)-160;
    if online && (s[8]&16)==0 {
        if s[0]==1 { s[14]=88; s[15]=84; }
        s[14]=clamp(s[14]+axis(other)*4,-180,180);
        s[15]=clamp(s[15]+vertical(other)*4,-168,168);
        let away=s[14]-s[3];
        if away*away+s[15]*s[15]>s[4]*s[4] || (distance(s[14]-s[7])<20 && distance(s[15])<13) {
            s[8]|=16; s[5]+=1;
        }
    }
    let dx=s[1]-s[3];
    if dx*dx+s[2]*s[2]>s[4]*s[4] || (distance(s[1]-s[7])<20 && distance(s[2])<13) {
        if online { s[8]|=32; }
        s[18]=2; return;
    }
    // Online the bots are spectators in the race between the two players.
    // Evaluate both collisions above before declaring a winner. Bits 4+5
    // together denote a draw, independent of host/visitor update order.
    if online && (s[8]&16)!=0 { s[18]=1; return; }
    let rx=[-112,86,78,-44,24];
    let ry=[68,72,-42,-47,34];
    for i in 5 {
        if online && i==4 { break; }
        let offset=sweep(s[0]+i*9,32)-16;
        let a=rx[i]+offset;
        s[9+i]=s[3]+a;
        if (s[8]&(1<<i))==0 && a*a+ry[i]*ry[i]>s[4]*s[4] {
            s[8]|=1<<i; s[5]+=1;
        }
    }
    if s[5]==5 { s[18]=1; }
}

fn freight(s:i64[20]&, x:i64, y:i64) {
    let a=[-200,172,-84];
    let b=[84,-92,40];
    s[1]=clamp(s[1]+4*x,-240,240);
    s[2]=clamp(s[2]+4*y,-116,116);
    // One operator must keep the switch pressed while the other aligns
    // the hoist. Operator roles alternate with each delivery.
    let first=distance(s[1]-a[s[5]])<=16;
    let second=distance(s[2]-b[s[5]])<=12;
    if first && second && s[4]==1 {
        s[3]+=1;
        if s[3]==24 {
            s[5]+=1; s[3]=0; s[4]=0;
            if s[5]==3 { s[18]=1; }
        }
    } else if (first && !second && s[5]!=1) || (second && !first && s[5]==1) {
        s[4]=1; s[3]=0;
    } else { s[4]=0; s[3]=0; }
}

fn rooms(s:i64[20]&, x:i64, y:i64, use:bool) {
    let digits=[3,1,4];
    if s[5]==3 && s[4]==0 && s[1]==2 && s[2]>=6 {
        if y!=0 { s[3]=(s[3]+5-y)%5; }
        if use {
            if s[3]==digits[s[7]] {
                s[7]+=1;
                if s[7]==3 { s[4]=1; }
            } else { s[7]=0; s[6]-=1; if s[6]==0 { s[18]=2; } }
        }
    } else if use && s[2]==3 && (s[8]&(1<<s[1]))==0 {
        s[8]|=1<<s[1]; s[5]+=1;
    }
    let tile=clamp(s[1]*7+s[2]+x,0,20);
    s[1]=tile/7; s[2]=tile%7;
    if tile==0 && s[4]==1 { s[18]=1; }
}

fn sort_count(s:i64[20]&, x:i64, pick:bool) {
    let counts=[3,1,4,2,1,2,4,3,2,4];
    if s[3]>0 {
        s[3]-=1;
        if s[3]==0 {
            s[2]+=1;
            if s[2]==10 { s[18]=if s[5]>=8 { 1 } else { 2 }; }
        }
        return;
    }
    s[1]=(s[1]+4+x)%4;
    if pick {
        s[4]=counts[s[2]];
        if s[1]+1==s[4] { s[5]+=1; s[3]=8; }
        else { s[3]=24; }
    }
}

fn gaze(s:i64[20]&, x:i64, y:i64, select:bool) {
    let tx=[-180,210,-120,0,240];
    let ty=[90,-90,-60,120,60];
    s[1]=clamp(s[1]+6*x,-300,300);
    s[2]=clamp(s[2]+6*y,-144,144);
    let dx=s[1]-tx[s[5]];
    let dy=s[2]-ty[s[5]];
    if dx*dx+dy*dy<900 { s[3]=min(12,s[3]+1); }
    else { s[3]=0; }
    if s[3]==12 && select {
        s[5]+=1; s[3]=0;
        if s[5]==5 { s[18]=1; }
    }
}

// Tabletop AR simulation. Anchors and scans stay in table coordinates when
// tracking is lost. Reacquire the reference marker before collecting.
fn anchors(s:i64[20]&, x:i64, y:i64, scan:bool) {
    s[1]=(s[1]+6+x)%6;
    if y<0 { s[4]=1; }
    if s[4]==1 {
        if y>0 && s[1]==0 { s[4]=0; }
        return;
    }
    if !scan { return; }
    let bit=1<<(s[1]/2);
    if s[1]%2==0 {
        if s[2]==7-bit { s[4]=1; }
        s[2]|=bit;
    } else if (s[2]&bit)!=0 && (s[3]&bit)==0 {
        s[3]|=bit; s[5]+=1;
        if s[5]==3 { s[18]=1; }
    }
}

fn territory(s:i64[20]&, x:i64, occupy:bool, online:bool, other:i64, claim:bool) {
    s[1]=(s[1]+3+x)%3;
    if occupy && s[2]==0 && s[7+s[1]]!=1 {
        s[7+s[1]]=1; s[2]=1;
    }
    if online {
        s[4]=(s[4]+3+other)%3;
        if claim && s[2]==2 && s[7+s[4]]!=2 {
            s[7+s[4]]=2; s[2]=3;
        }
    }
    if s[0]%20!=0 { return; }
    let turn=s[0]/20;
    if turn%2==0 {
        if !online { s[7+s[4]]=2; s[4]=(s[4]+1)%3; }
        s[2]=0;
    } else { s[2]=2; }
    for i in 3 {
        if s[7+i]==1 { s[5]+=1; }
        if s[7+i]==2 { s[3]+=1; }
    }
    if s[5]>=30 { s[18]=1; s[5]=30; }
    else if s[3]>=30 { s[18]=2; }
}

fn tick(g:i64,s:i64[20]&,held:i64,tap:i64) {
    if s[0]==0 {
        if g==42 { s[1]=110; s[2]=260; s[3]=190; }
        if g==46 { s[1]=134; s[2]=392; s[3]=160; s[4]=234; }
        if g==48 { s[3]=-270; s[4]=1; }
        if g==49 { s[2]=180; }
        if g==50 { s[2]=342; }
        if g==51 { s[2]=-1; }
        if g==52 { s[1]=1; s[2]=40; s[5]=50; s[10]=50; s[11]=50; s[12]=50; }
        if g==53 {
            s[1]=-88; s[2]=-84; s[4]=168; s[7]=-160;
            let rx=[-112,86,78,-44,24];
            for i in 5 { s[9+i]=rx[i]+sweep(i*9,32)-16; }
        }
        if g==59 { s[4]=1; }
        return;
    }
    let x=axis(held);
    let y=vertical(held);
    let mx=axis(tap);
    let my=vertical(tap);
    let press=(tap&16)!=0;
    let online=(held&1024)!=0;
    let other=held>>5;
    let guest=(tap&512)!=0;
    if g==40 { circuit(s,x,y); }
    if g==41 { rally(s,x,press,online,axis(other),guest); }
    if g==42 { football(s,x,y,press); }
    if g==43 { hoops(s,(held&16)!=0); }
    if g==44 { ferry(s,mx,press); }
    if g==45 { portrait(s,mx,press); }
    if g==46 {
        if press { s[10]=1-s[10]; }
        lantern(s,x,y);
    }
    if g==47 { casebook(s,mx,my,press); }
    if g==48 { scope(s,x,my,press); }
    if g==49 { shoulder(s,x,y,press); }
    if g==50 { curtains(s,x,y); }
    if g==51 { rail(s,x,y,(held&16)!=0); }
    if g==52 { lanes(s,my,press,online,vertical(tap>>5),guest); }
    if g==53 { ring(s,x,y,online,other); }
    if g==54 {
        let crane=if online { vertical(other) } else { y };
        freight(s,x,crane);
    }
    if g==55 { rooms(s,mx,my,press); }
    if g==56 { sort_count(s,mx,press); }
    if g==57 { gaze(s,x,y,press); }
    if g==58 { anchors(s,mx,my,press); }
    if g==59 { territory(s,mx,press,online,axis(tap>>5),guest); }
}
