// KX 3D gameplay and render extraction. All world-space geometry is created
// here, not by projecting a bitmap of the 2D game. Scene coordinates use Y up.
namespace world;
import std;
import src.domain.ecs;
import src.domain.spatial3d;
import genres.first;
import genres.middle;

let home_x=[-30,0,30,24,-24];
let home_z=[-10,-15,-10,12,12];
fn elevation(x:i64,z:i64) -> i64 {
    var level=0;
    for i in 5 {
        let dx=x-home_x[i]; let dz=z-home_z[i];
        level=max(level,30-(dx*dx+dz*dz));
    }
    level
}

fn islands(s:i64[20]&,h:i64,tap:i64) {
    s[1]=clamp(s[1]+first::axis(h),-38,38);
    s[2]=clamp(s[2]+first::axis(h>>2),-17,17);
    let floor=elevation(s[1],s[2]);
    if (tap&16)!=0 && s[8]==0 { s[8]=15; }
    s[7]=max(floor,s[7]+s[8]);
    s[8]=if s[7]==floor { 0 } else { s[8]-2 };
    let p=spatial3d::point(s[1],s[7],s[2]);
    for i in 5 {
        if spatial3d::inside(p,spatial3d::point(home_x[i],30,home_z[i]),spatial3d::point(2,10,2)) {
            s[3]|=1<<i;
        }
    }
    s[5]=first::count(s[3],5);
    if s[5]>=3 && spatial3d::inside(p,spatial3d::point(0,0,0),spatial3d::point(2,4,2)) { s[18]=1; }
}

fn platform(i:i64,offset:i64) -> spatial3d::Point {
    let rows=[0,-12,0,12,0,-12];
    spatial3d::point(i*40+(if i==3 { offset } else { 0 }),i*8,rows[i])
}

fn jumping(s:i64[20]&,h:i64,tap:i64) {
    s[7]=first::wave(s[0],16)-8;
    if s[0]==0 { s[4]=1; return; }
    let old=s[2];
    if (tap&16)!=0 && s[4]==1 { s[3]=11; }
    s[1]=clamp(s[1]+first::axis(h)*2,0,210);
    s[8]=clamp(s[8]+first::axis(h>>2),-36,36);
    s[2]+=s[3]; s[3]-=if s[3]>0 && (h&16)==0 { 2 } else { 1 };
    let p=spatial3d::point(s[1],s[2],s[8]);
    s[4]=0;
    for i in 6 {
        let tile=platform(i,s[7]);
        if spatial3d::landed(old,p,tile,14,9) {
            s[2]=tile.y; s[3]=0; s[4]=1; s[5]=i;
        }
    }
    if s[2]< -32 { s[18]=2; }
    if s[5]==5 { s[18]=1; }
}

let gates_x=[-120,120,0,140,-140,0,0];
let gates_y=[50,0,-80,70,0,80,0];
// Fly through a sequence of gates in X,Y,-Z. Brake to line up a difficult approach.
fn flying(s:i64[20]&,h:i64) {
    if s[0]==0 { s[6]=800; return; }
    s[1]=clamp(s[1]+first::axis(h)*10,-300,300);
    s[2]=clamp(s[2]-first::axis(h>>2)*10,-110,110);
    s[3]+=if (h&16)!=0 { 2 } else { 10 };
    s[6]--;
    let p=spatial3d::point(s[1],s[2],s[3]);
    let gate=spatial3d::point(gates_x[s[5]],gates_y[s[5]],400);
    if p.z>=400 {
        let dx=p.x-gate.x; let dy=p.y-gate.y;
        if spatial3d::inside(p,gate,spatial3d::point(40,40,10)) && dx*dx+dy*dy<=1600 {
            s[5]++; s[3]-=400;
            if s[5]==7 { s[18]=1; }
        } else { s[18]=2; }
    }
    if s[6]<=0 { s[18]=2; }
}

// Sight and target share a world-space depth plane. The shot originates
// from the camera and may hit only the active color and the visible target.
fn range_shot(s:i64[20]&,h:i64,tap:i64) {
    s[1]=clamp(s[1]+first::axis(h)*15,-310,310);
    s[2]=(s[2]+3+first::axis(tap>>2))%3;
    s[3]=first::wave(s[0]*5+263*s[5],540)-270;
    s[4]=(s[5]*2+1)%3;
    s[7]=max(0,s[7]-1);
    s[8]= -155+42*(s[5]%5);
    if (tap&16)!=0 && s[7]==0 {
        s[7]=4;
        let eye=spatial3d::point(0,160,640);
        let aim=spatial3d::point(s[1],255-94*s[2],s[8]);
        let target=spatial3d::point(s[3],255-94*s[4],s[8]);
        if spatial3d::ray_target(eye,aim,target,38) {
            s[5]++;
            if s[5]==10 { s[18]=1; }
        } else { s[6]--; if s[6]==0 { s[18]=2; } }
    }
}

let shoulder_x=[-160,240,0,-240,160];
let shoulder_y=[100,180,140,200,80];
fn shoulder_shot(s:i64[20]&,h:i64,tap:i64) {
    if s[0]==0 { s[2]=180; }
    s[1]=clamp(s[1]+8*first::axis(h),-300,300);
    s[2]=clamp(s[2]+5*first::axis(h>>2),100,280);
    s[7]=max(0,s[7]-1);
    if (tap&16)!=0 {
        let i=s[5];
        let z= -155+42*i;
        let muzzle=spatial3d::point(s[1]-34,96,184);
        let aim=spatial3d::point(s[1],320-s[2],z);
        let beacon=spatial3d::point(shoulder_x[i],shoulder_y[i],z);
        s[7]=5;
        if spatial3d::ray_target(muzzle,aim,beacon,28) {
            s[5]++;
            if s[5]==5 { s[18]=1; }
        } else { s[6]--; if s[6]==0 { s[18]=2; } }
    }
}

fn simulate(g:i64,s:i64[20]&,h:i64,tap:i64) -> bool {
    if g==1 { islands(s,h,tap); }
    else if g==9 { jumping(s,h,tap); }
    else if g==31 { flying(s,h); }
    else if g==48 { range_shot(s,h,tap); }
    else if g==49 { shoulder_shot(s,h,tap); }
    else { return false; }
    true
}

let FLOOR=0;
let TILE=1;
let BLUE=2;
let MINT=3;
let GOLD=4;
let RED=5;
let ICE=6;
let LILAC=7;
let GRASS=8;
let SEA=9;
let WOOD=10;
let PINK=11;
let DARK=12;
let BOX=0;
let BALL=1;
let DISC=2;
let PEAK=3;
let GEM=4;
let PAWN=5;
let TREE=6;
let HOOP=7;
let WING=8;
let CAR=9;
let CASTLE=10;
let CARD=11;
let RING=12;
let BOAT=13;
let HOUSE=14;
let CRATE=15;
let BEACON=16;
fn put(w:ecs::World&,model:i64,tint:i64,x:i64,y:i64,z:i64,size:i64,tag:i64=0) {
    spatial3d::mesh(w,model,tint,x,y+size/2,z,size,size,size,0,tag);
}
fn slab(w:ecs::World&,tint:i64,x:i64,top:i64,z:i64,width:i64,depth:i64,height:i64=12) {
    spatial3d::mesh(w,BOX,tint,x,top-height/2,z,width,height,depth);
}
fn select(w:ecs::World&,x:i64,z:i64,size:i64,color:i64=GOLD) {
    spatial3d::mesh(w,RING,color,x,9,z,size,8,size);
}
fn bit(value:i64,i:i64) -> bool { ((value>>i)&1)==1 }
fn color(i:i64) -> i64 { 2+abs(i)%6 }
fn actor(w:ecs::World&,x:i64,z:i64,tint:i64=MINT) { put(w,PAWN,tint,x,4,z,56); }
fn row(w:ecs::World&,n:i64,cursor:i64,z:i64,step:i64) {
    for i in n { slab(w,if i==cursor { GOLD } else { TILE },(2*i-n+1)*step/2,4,z,step-8,100); }
}

// Model placement uses the simulation's own cells and timers. Positive tags
// are numeric labels (one-based). Negative tags identify selectable objects.
fn dawn(w:ecs::World&,g:i64,s:const i64[20]&) {
    let a=s[1]; let b=s[2];
    if g==0 || g==10 {
        spatial3d::mesh(w,DISC,WOOD,0,-12,0,710,24,430);
        for i in 8 { put(w,BEACON,if i%2==0 { GOLD } else { RED },i*95-330,0,-153,74); }
        let x=if g==0 { a*2-300 } else { -112+max(0,10-b)*9 };
        let danger=if g==0 { b>=18 && b<30 } else { s[0]%40>=26 };
        let counter=g==0 && s[3]==1;
        put(w,PAWN,if (s[19]&8)>0 { BLUE } else { MINT },x,0,0,112);
        put(w,PAWN,if counter { MINT } else { RED },if g==0 { 238 } else { 104 },0,0,116);
        if danger || counter { select(w,if g==0 { 238 } else { 104 },0,164,if counter { MINT } else { RED }); }
    } else if g==1 {
        slab(w,SEA,0,-7,0,2700,1900,28);
        for j in 26 {
            let x=(j*327)%1550-770;
            let z=(j*887)%734-367;
            slab(w,2,x,-5,z,22+first::wave(s[0]+j*7,21),4,3);
        }
        for i in 14 {
            let x=(i-7)*150;
            put(w,PEAK,GRASS,x,-42,-544-i%3*63,180+i%5*29);
        }
        for i in 5 {
            let x=home_x[i]*14; let z=home_z[i]*14;
            spatial3d::mesh(w,DISC,GRASS,x,6,z,144,30,144);
            put(w,BEACON,if bit(s[3],i) { MINT } else { GOLD },x,21,z-43,82);
            put(w,TREE,GRASS,x+46,18,z+9,46);
        }
        select(w,0,0,92,ICE);
        put(w,HOUSE,ICE,-74,0,0,63);
        put(w,BOAT,MINT,a*14,s[7]+6,b*14,66);
    } else if g==2 {
        slab(w,WOOD,0,32,0,680,220,58);
        for i in 3 { put(w,HOUSE,color(i),i*210-210,0,-130,140); }
        for i in min(10,b) { put(w,CRATE,GOLD,(i%5)*69-173,32,49-i/5*69,60); }
        put(w,BEACON,MINT,240,32,0,106,a+1);
    } else if g==3 || g==20 {
        for i in 3 {
            let spent=if g==3 { bit(s[3],i) } else { s[7+i]<0 };
            let n=if g==3 { s[10+i] } else if b<3 { (i+b)%3 } else { abs(s[7+i])-1 };
            let t=if spent { TILE } else if n==0 { GOLD } else if n==1 { LILAC } else { MINT };
            let y=if a==i { 31 } else { 6 };
            spatial3d::mesh(w,CARD,t,(i-1)*243,y,0,198,11,259,0,-1-i);
        }
        if g==3 { spatial3d::mesh(w,BOX,BLUE,0,6,197,203,12,51,0,-4); }
        for i in 3 { put(w,GEM,if i<s[6] { MINT } else { TILE },(i-1)*41,9,-194,31); }
    } else if g==4 {
        for i in 4 {
            let x=i%2*280-140; let z=i/2*174-87;
            slab(w,if i==a+b*2 { GOLD } else { GRASS },x,2,z,264,155);
            put(w,CASTLE,if s[7+i]>0 { MINT } else { RED },x,2,z,90,abs(s[7+i])+1);
        }
    } else if g==5 || g==14 {
        let n=if g==5 { 2 } else { 3 };
        put(w,CASTLE,LILAC,0,0,-135,134,s[5]+1);
        row(w,n,a,65,164);
        for i in n { put(w,if i==0 { PAWN } else { GEM },color(i+1),(2*i-n+1)*82,6,65,81); }
    } else if g==6 || g==7 {
        if g==6 {
            for i in 45 { put(w,DISC,if i%5==0 { BLUE } else { TILE },i*16-352,2,0,13); }
            put(w,BALL,MINT,a*16-352,16,0,49);
            put(w,GEM,GOLD,s[4]*16-352,30,0,65);
        } else {
            row(w,7,a,0,104);
            for i in 7 { put(w,BEACON,if bit(b,i) { MINT } else { DARK },i*104-312,4,0,90); }
        }
    } else if g==8 || g==9 {
        if g==8 {
            for i in 11 {
                if i!=2 && i!=8 {
                    let z=if i%2==0 { 15 } else { -15 };
                    slab(w,if i==5 && b==0 { RED } else { WOOD },i*70-350,0,z,66,116,30);
                    if i==3 || i==9 { put(w,GEM,GOLD,i*70-350,4,z,32); }
                }
            }
            actor(w,a*70-350,0);
        } else {
            for i in 6 {
                let p=platform(i,s[7]);
                slab(w,if i==s[5] { MINT } else { BLUE },(p.x-100)*4,p.y*3,p.z*7,112,126,25);
            }
            put(w,PAWN,GOLD,(a-100)*4,b*3,s[8]*7,52);
            put(w,BEACON,RED,440,120,-84,57);
            spatial3d::mesh(w,DISC,DARK,(a-100)*4,3*s[5]*8+2,s[8]*7,38,2,32);
        }
    } else if g==11 {
        for j in 4 {
            row(w,3,if j==0 { a } else if j==1 && s[19]>=1024 { s[3] } else { -1 },(j*2-3)*53,130);
            for i in 3 {
                let done=if j==0 { bit(b,i) } else if j==1 && s[19]>=1024 { bit(s[4],i) } else { s[6+j]>i };
                put(w,CRATE,if done { MINT } else { WOOD },(i-1)*130,4,(j*2-3)*53,65);
            }
            actor(w,-260,(j*2-3)*53,color(j));
        }
    } else if g==12 || g==18 {
        for j in 3 {
            for i in 7 {
                let x=(i-3)*105; let z=(j-1)*115;
                if g==12 {
                    slab(w,SEA,x,-2,z,102,112);
                    if bit(s[7+j],i) { spatial3d::mesh(w,BOX,WOOD,x,0,z,104,12,51,if bit(s[10+j],i) {90} else {0}); }
                    if a==i && b==j { select(w,x,z,93); }
                } else { slab(w,if i==j+2 { ICE } else { TILE },x,2,z,102,112); }
            }
            if g==18 { actor(w,(s[7+j]-3)*105,(s[10+j]-1)*115,if j==a { GOLD } else { BLUE }); }
        }
    } else if g==13 {
        put(w,TREE,GRASS,-215,0,0,170,a+1); put(w,TREE,WOOD,215,0,0,165,b+1);
        put(w,if s[3]==1 { HOUSE } else { PAWN },GOLD,0,0,0,136);
        for i in max(0,s[6]) { put(w,GEM,RED,i*44-242,12,151,32); }
    } else if g==15 {
        actor(w,(a-36)*10,b*12);
        for i in 2 { slab(w,RED,i*280-140,3,s[3+i]*12,110,151); }
        put(w,GEM,GOLD,if s[5]>0 { -354 } else { 354 },3,0,54);
    } else if g==16 || g==19 {
        let n=if g==16 { 7 } else { 5 };
        row(w,n,a,0,110);
        for i in n {
            let x=(2*i-n+1)*55;
            if g==16 { put(w,if bit(s[3],i) { HOUSE } else { TREE },if bit(b,i) { MINT } else { GRASS },x,4,0,76); }
            else if s[7+i]!=0 { put(w,CASTLE,if s[7+i]>0 { GOLD } else { BLUE },x,4,0,83,abs(s[7+i])+1); }
        }
        if g==19 && s[3]>0 { actor(w,s[3]*7-275,124,RED); }
    } else if g==17 {
        row(w,2,a,0,260);
        for i in 2 {
            put(w,CASTLE,color(i),i*260-130,8,0,110,s[7+i]+1);
            put(w,GEM,color(i),i*260-130,0,133,68,s[9+i]+1);
        }
    }
}

fn extract(w:ecs::World&,g:i64,s:const i64[20]&,out:u8[>..]&) {
    ecs::reset(w);
    if g!=1 && g!=9 && g!=31 { slab(w,FLOOR,0,-4,0,920,512,44); }
    if g<21 { dawn(w,g,s); }
    else if g<=40 { day(w,g,s); }
    else { dusk(w,g,s); }
    spatial3d::encode(w,out);
}

fn day(w:ecs::World&,g:i64,s:const i64[20]&) {
    let a=s[1]; let b=s[2];
    if g==21 {
        row(w,3,a,74,184);
        for i in 3 {
            if s[7+i]>0 { put(w,PAWN,if s[7+i]==1 { BLUE } else { GOLD },(i-1)*184,4,74-min(12,s[4])*6,86); }
            put(w,PAWN,RED,(i-1)*184,0,-135,83);
        }
    } else if g==22 {
        for i in 3 {
            let z=(i-1)*135;
            slab(w,if a==i { GOLD } else { TILE },0,0,z,690,117);
            for j in 2 {
                let x=s[7+3*j+i]*100-300;
                let lane=z+28*(2*j-1);
                put(w,BOAT,if j==0 { BLUE } else { RED },x,2,lane,64);
                if bit(s[3+j],i) { put(w,BALL,RED,x+50,2,lane,23); }
                if a==i && b==j { select(w,x,lane,60,ICE); }
            }
        }
    } else if g==23 {
        for i in 2 {
            let x=(2*i-1)*170;
            put(w,CASTLE,if s[7]==1 { RED } else if s[1+i]==1 { MINT } else { TILE },x,0,-51,171);
            for j in s[3+i] { put(w,CRATE,GOLD,x-96+j*64,0,110,58); }
        }
    } else if g==24 {
        for i in 24 {
            let x=(i%6*2-5)*56; let z=(i/6*2-3)*51;
            let tile=(s[7+i/6]>>(2*(i%6)))&3;
            slab(w,if i==a { GOLD } else if tile==1 { ICE } else { GRASS },x,2,z,108,97);
            if tile>1 { put(w,if tile==2 { HOUSE } else { CASTLE },if tile==2 { LILAC } else { RED },x,2,z,73); }
        }
    } else if g==25 {
        for i in 4 {
            let x=(2*i-3)*90;
            slab(w,if i==a { GOLD } else if bit(s[4],i) { BLUE } else { WOOD },x,0,0,162,217,44);
            if s[7+i]>0 { put(w,TREE,if s[7+i]==1 { GRASS } else { RED },x,1,0,58+s[11+i]*34); }
        }
    } else if g==26 {
        row(w,4,a,0,176);
        for i in 4 { put(w,if i<2 { HOUSE } else { PAWN },color(i),i*176-264,4,0,102,if i>=2 { s[5+i]+1 } else { 0 }); }
    } else if g==27 {
        put(w,PAWN,PINK,0,0,0,165);
        for i in 2 {
            let k=s[1+i];
            for j in k { put(w,DISC,if k<4 || k>10 { RED } else { color(i) },i*420-210,j*12,0,12); }
            put(w,GEM,color(i),i*420-210,12*k,0,56,k+1);
        }
    } else if g==28 {
        put(w,CASTLE,if s[4]==0 { GOLD } else { TILE },0,0,0,160,b+1);
        for i in min(10,a) { put(w,PAWN,BLUE,(i%5)*76-152,0,115+i/5*65,60); }
    } else if g==29 {
        for i in 2 { select(w,s[10+i]-355,0,57,if i<s[5] { MINT } else { GOLD }); }
        put(w,BALL,RED,s[3]-355,s[4],0,39);
    } else if g==30 || g==40 {
        slab(w,TILE,0,2,0,if g==30 { 396 } else { 680 },626);
        for j in 9 {
            let z=(if g==30 { s[3]%100 } else { 3*s[3]%100 })+224-100*j;
            let edge=if g==30 { 192 } else { 336 };
            for side in 2 {
                let sign=side*2-1;
                slab(w,ICE,edge*sign,5,z,9,55,4);
                put(w,TREE,GRASS,(edge+42)*sign,0,z,76);
            }
        }
        let gates=[140,-120,-170,100];
        let distance=if g==30 { 210+230*s[5]-s[3] } else { (100-s[3])*3 };
        let x=if g==30 { if s[5]<3 { s[7+s[5]] } else { 0 } } else { gates[s[5]%4] };
        if g==30 { slab(w,MINT,0,5,145+s[3]-875,84,90); }
        if g==40 || s[5]<3 {
            for i in 2 { put(w,BEACON,GOLD,x+(i*2-1)*(if g==30 { 66 } else { 79 }),4,145-distance,67); }
        }
        put(w,CAR,MINT,a,3,145,72);
    } else if g==31 {
        let k=min(6,s[5]);
        for i in 3 {
            if k+i<7 {
                spatial3d::mesh(w,HOOP,if i==0 { GOLD } else { BLUE },gates_x[k+i],gates_y[k+i],s[3]-400*(i+1),110,110,10);
            }
        }
        put(w,WING,MINT,a,b-22,0,44);
        for j in 18 { put(w,PEAK,BLUE,(j%2*2-1)*(210+37*(j%4)),-330,130-j/2*185+s[3]%185,100+j%5*24); }
    } else if g==32 {
        slab(w,TILE,0,1,0,772,116);
        select(w,-255,0,94);
        for i in 6 {
            if i+s[0]/12<=32 && i+s[0]/12>s[1] {
                put(w,BALL,if i==0 { GOLD } else { MINT },(i*12-s[0]%12)*11-255,5,0,46);
            }
        }
    } else if g==33 {
        slab(w,MINT,s[4]*32-320,3,0,90,94);
        put(w,BALL,if a==0 { GOLD } else { RED },s[3]*32-320,4,0,64);
    } else if g==34 || g==35 {
        let n=if g==34 { 5 } else { 4 };
        for j in n {
            var code=s[7+j];
            for i in n {
                let x=(i*2-n+1)*51; let z=(j*2-n+1)*43;
                let v=if n==5 { code%5 } else { code%8 };
                code/=if n==5 { 5 } else { 8 };
                let selected=g==34 && a==i+j*n;
                let marked=g==34 && b==i+j*n+1;
                slab(w,if marked { ICE } else if selected { GOLD } else { TILE },x,2,z,96,81);
                if v>0 { put(w,if g==34 { GEM } else { BOX },color(v),x,3,z,57,if g==34 { 0 } else { 1+(1<<v) }); }
            }
        }
    } else if g==36 || g==37 {
        let n=if g==36 { 7 } else { 13 };
        let size=if g==36 { 61 } else { 46 };
        let cells=if g==36 { 49 } else { 117 };
        for i in cells {
            let x=(i%n-n/2)*size; let z=(i/n-cells/n/2)*size;
            let open=if g==36 { middle::floor_cell(i) } else { bit(s[7+i/13],i%13) };
            if !open { slab(w,TILE,x,41,z,size-2,size-2,49); }
            else {
                if g==36 && (i==8 || i==12 || i==38) { slab(w,GOLD,x,3,z,56,56); }
                if g==36 && (i==b || i==s[3] || i==s[4]) { put(w,CRATE,WOOD,x,5,z,43); }
                if g==37 && ((i==24 && s[5]==0) || i==92) { put(w,GEM,GOLD,x,2,z,36); }
                if i==a { put(w,PAWN,MINT,x,3,z,size-3); }
            }
        }
    } else if g==38 {
        row(w,5,a,0,130);
        for i in 5 { put(w,BOX,if bit(s[4],i) { TILE } else { BLUE },i*130-260,4,0,84,-10-i); }
    } else if g==39 {
        slab(w,TILE,0,0,0,182,820);
        for i in 10 {
            let z=180+a-420-i*475;
            if z>=-680 && z<=320 {
                if i%2==0 { slab(w,RED,0,49,z,171,78,49); }
                else { slab(w,DARK,0,2,z,183,118); }
            }
        }
        put(w,PAWN,MINT,0,b,180,48);
    }
}

fn dusk(w:ecs::World&,g:i64,s:const i64[20]&) {
    let a=s[1]; let b=s[2]; let score=s[5]; let online=s[19]>=1024;
    if g==41 {
        slab(w,GRASS,0,0,0,668,437);
        slab(w,ICE,0,21,0,666,5,20);
        for i in 2 { slab(w,if i==0 { MINT } else { RED },s[i+1],28,186-372*i,120,20,27); }
        let t=if s[8]==0 { 28 } else { s[3] };
        let far=s[8]==2 || (s[8]==0 && (score+s[9])%2!=0);
        put(w,BALL,GOLD,s[7],23+t*(28-t)/4,(if far { -1 } else { 1 })*(t-14)*13,31);
    } else if g==42 {
        slab(w,GRASS,0,0,0,840,332);
        for i in 3 { actor(w,i*255-370,if i==0 {0} else if i==1 {-86} else {78},BLUE); }
        actor(w,385,s[3]-260,RED); put(w,BALL,ICE,a-480,24,b-260,32);
    } else if g==43 {
        let rims=[650,750,550,700,600];
        let x=rims[min(4,s[7])]-480;
        slab(w,ICE,x+51,242,0,8,144,100);
        spatial3d::mesh(w,RING,RED,x,175,0,70,8,70);
        put(w,BALL,GOLD,if b==0 { -330 } else { s[3]-480 },if b==0 { 0 } else { 370-s[4] },0,28);
    } else if g==44 || g==45 {
        row(w,2,a,31,230);
        if g==44 {
            put(w,BOAT,BLUE,-115,4,31,121);
            put(w,BEACON,GOLD,115,4,31,116);
        } else {
            put(w,PAWN,PINK,-115,4,31,115);
            put(w,PAWN,LILAC,115,4,31,115);
        }
    } else if g==46 {
        let x=[-346,346,346]; let z=[-130,-130,132];
        for i in 3 { if !bit(s[8],i) { put(w,BEACON,GOLD,x[i],1,z[i],55); } }
        select(w,-346,132,87); actor(w,s[3]-480,s[4]-260,RED); actor(w,a-480,b-260);
    } else if g==47 {
        for i in 3 {
            let x=(i-1)*197;
            put(w,CRATE,if bit(s[3],i) { MINT } else { WOOD },x,0,-91,84,i+1);
            put(w,PAWN,color(i),x,0,91,88,i+1);
        }
        select(w,(a-1)*197,-91,136);
        select(w,(b-1)*197,91,136);
    } else if g==48 || g==49 || g==57 {
        let tx=[-180,210,-120,0,240]; let ty=[90,-90,-60,120,60];
        let i=min(4,score);
        let cx=if g==48 { s[3] } else if g==49 { shoulder_x[i] } else { tx[i] };
        let cy=if g==48 { 255-94*s[4] } else if g==49 { shoulder_y[i] } else { 176-ty[i] };
        let aim=if g==48 { 255-94*b } else if g==49 { 320-b } else { 176-b };
        let depth=if g==48 { s[8] } else { -155+42*(score%5) };
        put(w,GEM,if g==48 { color(s[4]+1) } else { RED },cx,cy-28,depth,56);
        if g==48 {
            for j in 3 { slab(w,TILE,0,255-94*j,-223,720,14,5); }
            for j in 7 { slab(w,BLUE,(j-3)*105,1,0,3,490,5); }
        }
        spatial3d::mesh(w,HOOP,if s[7]>0 { ICE } else if g==48 { color(b+1) } else { MINT },a,aim,depth+6,72,72,6);
        if g==49 {
            spatial3d::mesh(w,PAWN,BLUE,a-84,65,184,130,130,130,180);
            if s[7]>0 { put(w,BALL,GOLD,a-34,88,184,16); }
        }
        for j in 11 { put(w,PEAK,TILE,j*80-400,0,-215,66+j%3*16); }
    } else if g==50 {
        let gaps=[-180,0,180,60,-180,60];
        let speed=6+s[3]/2*2; let t=s[4];
        let center=gaps[s[3]]+(s[3]/2)*(t%8-4);
        for i in 25 {
            if abs(i*25-300-center)>46 { put(w,BALL,RED,i*25-300,10,84+t*speed-260,22); }
        }
        put(w,WING,MINT,a,0,b-260,54);
    } else if g==51 {
        let x=[-160,60,220,-40,-230,170,-100,240];
        let signs=[-1,1,-1,-1,1,1,-1,1];
        slab(w,BLUE,0,2,0,666,28);
        put(w,GEM,RED,x[min(score,7)],0,signs[min(score,7)]*153,59);
        actor(w,a,0); put(w,BALL,GOLD,a,31,b*77,24);
    } else if g==52 {
        for i in 3 {
            let z=(i-1)*130;
            slab(w,TILE,0,0,z,656,109);
            slab(w,BLUE,s[10+i]*3-300,3,z,max(1,6*s[10+i]),87);
            put(w,CASTLE,if i==a { GOLD } else { MINT },-344,0,z,78);
            put(w,CASTLE,if i==s[3] { GOLD } else { RED },344,0,z,78);
            put(w,PAWN,MINT,(s[10+i]-50)*6,4,z,61,s[7+i]+1);
        }
    } else if g==53 {
        let ry=[68,72,-42,-47,34];
        select(w,s[3],0,s[4]*2,BLUE);
        if !bit(s[8],5) { put(w,PAWN,MINT,a,4,b,39); }
        for i in 5 {
            if bit(s[8],i) { continue; }
            if online && i==4 { put(w,PAWN,RED,s[14],4,s[15],39); }
            else { put(w,PAWN,LILAC,s[9+i],4,ry[i],32); }
        }
        put(w,GEM,RED,s[7],0,0,38);
    } else if g==54 {
        let x=[-200,172,-84]; let z=[84,-92,40];
        select(w,x[min(score,2)],z[min(score,2)],54);
        slab(w,BLUE,a,6,0,21,360);
        slab(w,RED,0,9,b,578,16);
        put(w,CRATE,if s[4]==1 { MINT } else { WOOD },a,14,b,49);
    } else if g==55 {
        let code=[3,1,4];
        for i in 3 {
            let z=(i-1)*128;
            row(w,7,if i==a { b } else { -1 },z,100);
            put(w,GEM,if bit(s[8],i) { MINT } else { GOLD },0,7,z,58,if bit(s[8],i) { code[i]+1 } else { 0 });
        }
        put(w,CASTLE,if s[4]==1 { MINT } else { RED },300,5,128,76,s[3]+1);
    } else if g==56 {
        let counts=[3,1,4,2,1,2,4,3,2,4];
        row(w,4,a,105,159);
        for i in 4 { put(w,BOX,color(i),i*159-239,4,105,73,i+2); }
        let n=counts[min(b,9)];
        for i in n { put(w,GEM,GOLD,(2*i-n+1)*61,10,-86,88); }
    } else if g==58 {
        row(w,6,a,0,121);
        for i in 6 {
            let done=if i%2==0 { bit(b,i/2) } else { bit(s[3],i/2) };
            put(w,if i%2==0 { BEACON } else { GEM },if done { MINT } else { GOLD },(2*i-5)*60,5,0,79);
        }
    } else if g==59 {
        for i in 3 {
            let x=(i-1)*210;
            let land=s[7+i];
            spatial3d::mesh(w,DISC,GRASS,x,0,0,181,35,181);
            put(w,CASTLE,if land==1 { BLUE } else if land==2 { RED } else { ICE },x,18,0,128);
        }
        actor(w,(a-1)*210,143,BLUE);
        actor(w,(s[4]-1)*210,-143,RED);
    }
}
