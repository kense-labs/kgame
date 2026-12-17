// One invocation advances a compact KX snapshot by up to four 50 ms ticks.
// Coordinates are 960 x 540 pixels in 2D, or integer world units in 3D.
// The native player renders each snapshot and supplies five held-button bits.
import genres.world;
import genres.first;
import genres.middle;
import genres.last;
import os;
import std;
import src.application.app;
import src.domain.ecs;
import src.domain.spatial;

let TIDE = 0;
let ORBIT = 1;
let SPROUT = 2;
let DUEL = 3;
let FRONTIER = 4;
let INPUT = 1;      // mode, buttons (left/right/up/down/action)
let ROUND = 2;      // goals collected, hearts remaining
let TIMER = 3;      // invulnerable ticks, jump grace ticks
let OBSTACLE = 4;   // 0 static terrain, 1 moving hazard
let POSE = 5;       // duel animation states of the player and rival
let TRAVEL = 6;     // frontier vertical speed and discovered landmark mask
let PLAYER = 1;
let RIVAL = 2;
let STEER = 101;
let CHECK = 102;
let FINISH = 5;

fn triangle(t:i64, width:i64) -> i64 {
    let phase=t%(2*width);
    if phase<width { phase } else { 2*width-phase }
}

fn target(mode:i64,score:i64) -> ecs::Value {
    let i=min(score,FINISH-1);
    if mode==SPROUT { return ecs::Value {205+158*i,390-75*i}; }
    if mode==ORBIT {
        let xs=[285,700,823,420,125];
        let ys=[265,114,434,411,92];
        return ecs::Value {xs[i],ys[i]};
    }
    let xs=[248,540,204,690,852];
    let ys=[430,310,96,96,408];
    ecs::Value {xs[i],ys[i]}
}

fn body(w:ecs::World&,x:i64,y:i64,rx:i64,ry:i64,hazard:bool=false) {
    let id=ecs::spawn(w);
    ecs::put(w,id,spatial::LOCAL,x,y);
    ecs::put(w,id,spatial::BODY,rx,ry);
    ecs::put(w,id,OBSTACLE,if hazard { 1 } else { 0 });
    if !hazard { ecs::put(w,id,spatial::STATIC,1); }
}

fn populate(w:ecs::World&,mode:i64) {
    if mode==DUEL {
        let rival=ecs::spawn(w);
        ecs::put(w,rival,spatial::BODY,34,65);
    } else if mode==FRONTIER {
        // Tall rock outcrops. KX sweeps the explorer's footprint in XZ.
        body(w,1670,2760,185,105);
        body(w,2490,2530,130,210);
        body(w,2070,1470,250,165);
        body(w,1270,2170,144,120);
        body(w,2820,1640,120,190);
        body(w,1220,2950,100,120);
        body(w,2840,3020,128,95);
        body(w,480,1760,142,184);
        body(w,3590,2360,148,216);
        body(w,2310,510,220,120);
    } else if mode==SPROUT {
        body(w,480,518,480,18);
        for i in FINISH { body(w,205+158*i,435-75*i,65,10); }
        body(w,0,410,13,12,true);
        body(w,0,260,13,12,true);
    } else if mode==ORBIT {
        for i in 4 { body(w,0,0,18,18,true); }
    } else {
        body(w,353,370,52,68);
        body(w,328,164,78,38);
        body(w,649,248,72,46);
        body(w,715,440,52,34);
        for i in 3 { body(w,0,0,15,15,true); }
    }
}

// Both fighters use KX transforms. One contact frame per swing can score,
// with a visible wind-up, a follow-through and recovery before the next.
let MAT = 435;
let REACH = 130;
let WINDUP = 1;
let STRIKE = 2;
let GUARD = 3;
let STAGGER = 4;
let BLOCK = 5;

fn duel_steer(w:ecs::World&,keys:i64,dx:i64) {
    let p=ecs::get(w,PLAYER,spatial::LOCAL);
    let q=ecs::get(w,RIVAL,spatial::LOCAL);
    let gap=q.x-p.x;
    let prev=ecs::get(w,0,POSE);
    var timer=ecs::get(w,0,TIMER);
    timer.x=max(0,timer.x-1);
    timer.y=max(0,timer.y-1);
    let stunned=prev.x==STAGGER && timer.x>=3;
    let dazed=prev.y==STAGGER && timer.y>=4;
    let guarding=(keys&8)!=0 && p.y==MAT && timer.x<10 && !stunned;
    let defend=timer.y==0 && gap<155 && w.tick%64>=48;
    if !guarding && (keys&16)!=0 && timer.x==0 { timer.x=15; }
    if !defend && gap<=116 && timer.y==0 { timer.y=24; }
    let player_pose=if stunned { STAGGER } else if guarding { GUARD } else if timer.x>12 { WINDUP }
        else if timer.x>=10 { STRIKE } else { 0 };
    let rival_pose=if dazed { STAGGER } else if defend { GUARD } else if timer.y>17 { WINDUP }
        else if timer.y>=15 { STRIKE } else { 0 };
    let vx=if stunned { 0 } else if guarding { dx*2 } else if timer.x>=10 { dx*5 } else { dx*9 };
    let jump=(keys&4)!=0 && p.y==MAT && !guarding && !stunned;
    let vy=if jump { -24 } else { ecs::get(w,PLAYER,spatial::VELOCITY).y+2 };
    let chase=if dazed || defend || timer.y>=15 { 0 } else if gap>104 { -6 }
        else if gap<80 { 3 } else { 0 };
    ecs::put(w,PLAYER,spatial::VELOCITY,vx,vy);
    ecs::put(w,RIVAL,spatial::VELOCITY,chase,0);
    ecs::put(w,0,POSE,player_pose,rival_pose);
    ecs::put(w,0,TIMER,timer.x,timer.y);
}

fn duel_contact(w:ecs::World&) {
    var p=ecs::get(w,PLAYER,spatial::LOCAL);
    var q=ecs::get(w,RIVAL,spatial::LOCAL);
    let v=ecs::get(w,PLAYER,spatial::VELOCITY);
    let separation=ecs::get(w,PLAYER,spatial::BODY).x+ecs::get(w,RIVAL,spatial::BODY).x;
    q.x=clamp(q.x,60+separation,900);
    p.x=clamp(p.x,60,q.x-separation);
    if p.y>=MAT {
        p.y=MAT;
        ecs::put(w,PLAYER,spatial::VELOCITY,v.x,0);
    }
    var timer=ecs::get(w,0,TIMER);
    var pose=ecs::get(w,0,POSE);
    var score=ecs::get(w,0,ROUND);
    if q.x-p.x<=REACH && MAT-p.y<86 {
        if timer.x==12 {
            if pose.y==GUARD {
                pose.y=BLOCK;
                p.x=max(60,p.x-15);
            } else {
                score.x++;
                pose.y=STAGGER;
                timer.y=8;
                q.x=min(900,q.x+42);
            }
        } else if timer.y==17 {
            if pose.x==GUARD {
                pose.x=BLOCK;
                q.x=min(900,q.x+15);
            } else {
                score.y--;
                pose.x=STAGGER;
                timer.x=6;
                p.x=max(60,p.x-42);
            }
        }
    }
    ecs::put(w,PLAYER,spatial::LOCAL,p.x,p.y);
    ecs::put(w,RIVAL,spatial::LOCAL,q.x,q.y);
    ecs::put(w,0,TIMER,timer.x,timer.y);
    ecs::put(w,0,POSE,pose.x,pose.y);
    ecs::put(w,0,ROUND,score.x,score.y);
}

fn ground(x:i64,z:i64) -> i64 {
    triangle(x,1024)/8+triangle(z,1024)/10+triangle(x+z,512)/12
}

fn landmark(i:i64) -> ecs::Value {
    let xs=[2048,896,3200,3200,896];
    let zs=[2112,960,960,3200,3200];
    ecs::Value {xs[i],zs[i]}
}

fn distance2(p:ecs::Value,q:ecs::Value) -> i64 {
    let x=p.x-q.x;
    let z=p.y-q.y;
    x*x+z*z
}

// A quarter-turn table keeps walking deterministic across guest CPUs.
fn stride(angle:i64) -> i64 {
    let dx=[0,2,3,5,6,8,9,10,11,12,13,14,15,15,16,16,16];
    let step=dx[triangle(angle,16)];
    if angle%64>=32 { -step } else { step }
}

fn explore(w:ecs::World&,keys:i64,dx:i64,dy:i64) {
    let old=ecs::get(w,0,TIMER);
    let p=ecs::get(w,PLAYER,spatial::LOCAL);
    let angle=(old.x+64+dx)%64;
    let travel=ecs::get(w,0,TRAVEL);
    let jump=(keys&16)!=0 && old.y==ground(p.x,p.y);
    let vy=if jump { 20 } else { travel.x-3 };
    ecs::put(w,PLAYER,spatial::VELOCITY,-dy*stride(angle),dy*stride(angle+16));
    ecs::put(w,0,TIMER,angle,old.y);
    ecs::put(w,0,TRAVEL,vy,travel.y);
}

fn discover(w:ecs::World&) {
    let pos=ecs::get(w,PLAYER,spatial::LOCAL);
    let p=ecs::Value {clamp(pos.x,40,4056),clamp(pos.y,40,4056)};
    let old=ecs::get(w,0,TIMER);
    let floor=ground(p.x,p.y);
    var travel=ecs::get(w,0,TRAVEL);
    let height=max(floor,old.y+travel.x);
    if height==floor { travel.x=0; }
    var score=ecs::get(w,0,ROUND);
    for i in FINISH {
        if (travel.y&(1<<i))==0 && distance2(p,landmark(i))<=95*95 {
            travel.y=travel.y|(1<<i);
            score.x++;
        }
    }
    ecs::put(w,PLAYER,spatial::LOCAL,p.x,p.y);
    ecs::put(w,0,TIMER,old.x,height);
    ecs::put(w,0,TRAVEL,travel.x,travel.y);
    ecs::put(w,0,ROUND,score.x,score.y);
}

fn move_hazards(w:ecs::World&,mode:i64) {
    if mode==DUEL || mode==FRONTIER { return; }
    var n=0;
    for id in 2..w.entities.len {
        if ecs::get(w,id,OBSTACLE).x==0 { continue; }
        let t=w.tick;
        if mode==TIDE {
            ecs::put(w,id,spatial::LOCAL,142+310*n,80+triangle(t*(4+n)+91*n,390));
        } else if mode==ORBIT {
            ecs::put(w,id,spatial::LOCAL,110+n*218+triangle(t*2+n*45,82),52+triangle(t*(5+n)+n*153,436));
        } else {
            ecs::put(w,id,spatial::LOCAL,300+316*n+triangle(t*3+45*n,126),410-150*n);
        }
        n++;
    }
}

fn steer(w:ecs::World&) {
    let input=ecs::get(w,0,INPUT);
    let mode=input.x;
    let keys=input.y;
    move_hazards(w,mode);
    let dx=((keys>>1)&1)-(keys&1);
    let dy=((keys>>3)&1)-((keys>>2)&1);
    if mode==DUEL { duel_steer(w,keys,dx); return; }
    if mode==FRONTIER { explore(w,keys,dx,dy); return; }
    let action=(keys&16)!=0;
    var v=ecs::get(w,PLAYER,spatial::VELOCITY);
    if mode==SPROUT {
        v.x=dx*9;
        let jump=ecs::get(w,0,TIMER).y>0 && (action || (keys&4)!=0);
        v.y=if jump { -22 } else { min(20,v.y+2) };
        // One-way ledges allow the character to pass through from below.
        let feet=ecs::get(w,PLAYER,spatial::LOCAL).y+15;
        for id in 2..w.entities.len {
            if ecs::get(w,id,OBSTACLE).x!=0 { continue; }
            let top=ecs::get(w,id,spatial::LOCAL).y-ecs::get(w,id,spatial::BODY).y;
            if v.y>0 && feet<=top { ecs::put(w,id,spatial::STATIC,1); }
            else { ecs::remove(w,id,spatial::STATIC); }
        }
    } else if mode==ORBIT {
        let drag=if action { 2 } else { 9 };
        v.x=clamp(v.x*drag/10+dx*3,-15,15);
        v.y=clamp(v.y*drag/10+dy*3,-15,15);
    } else {
        let speed=if action { 14 } else { 10 };
        let step=if dx!=0 && dy!=0 { speed*7/10 } else { speed };
        v.x=dx*step;
        v.y=dy*step;
    }
    ecs::put(w,PLAYER,spatial::VELOCITY,v.x,v.y);
}

fn settle(w:ecs::World&) {
    let mode=ecs::get(w,0,INPUT).x;
    if mode==DUEL { duel_contact(w); return; }
    if mode==FRONTIER { discover(w); return; }
    let p=ecs::get(w,PLAYER,spatial::LOCAL);
    let here=ecs::Value {clamp(p.x,24,936),clamp(p.y,26,514)};
    ecs::put(w,PLAYER,spatial::LOCAL,here.x,here.y);
    let v=ecs::get(w,PLAYER,spatial::VELOCITY);
    ecs::put(w,PLAYER,spatial::VELOCITY,if p.x==here.x { v.x } else { 0 },if p.y==here.y { v.y } else { 0 });
    var timer=ecs::get(w,0,TIMER);
    timer.x=max(0,timer.x-1);
    timer.y=if v.y<0 { 0 } else { max(0,timer.y-1) };
    for m in w.messages {
        if m.topic==spatial::CONTACT && m.entity==PLAYER && m.data.y>0 { timer.y=2; }
    }
    var round=ecs::get(w,0,ROUND);
    for id in 2..w.entities.len {
        if timer.x!=0 || ecs::get(w,id,OBSTACLE).x==0 { continue; }
        if spatial::overlaps(here,ecs::Value {11,12},ecs::get(w,id,spatial::LOCAL),ecs::get(w,id,spatial::BODY)) {
            round.y--;
            timer.x=34;
        }
    }
    if round.y>0 && spatial::overlaps(here,ecs::Value {15,15},target(mode,round.x),ecs::Value {17,17}) {
        round.x++;
    }
    ecs::put(w,0,TIMER,timer.x,timer.y);
    ecs::put(w,0,ROUND,round.x,round.y);
}

fn system_tick(key:i64,w:ecs::World&,view:ecs::World&) {
    if key==STEER { steer(w); }
    else if key==spatial::INTEGRATE { spatial::integrate(w); }
    else if key==CHECK { settle(w); }
    else if key==spatial::PROPAGATE { spatial::propagate(w); }
}

fn install(a:app::App&) {
    app::add(a,app::FIXED_PRE_UPDATE,STEER);
    app::add(a,app::FIXED_UPDATE,spatial::INTEGRATE);
    app::add(a,app::FIXED_POST_UPDATE,CHECK);
    app::add(a,app::POST_UPDATE,spatial::PROPAGATE);
}

fn result(w:const ecs::World&,limit:i64) -> i64 {
    let score=ecs::get(w,0,ROUND);
    if score.x>=FINISH { return 1; }
    if score.y<=0 || w.tick>=limit { return 2; }
    0
}

fn output(w:const ecs::World&,mode:i64,limit:i64) {
    let p=ecs::get(w,PLAYER,spatial::GLOBAL);
    let v=ecs::get(w,PLAYER,spatial::VELOCITY);
    let s=ecs::get(w,0,ROUND);
    let t=ecs::get(w,0,TIMER);
    var goal=target(mode,s.x);
    var out:u8[>..]=[];
    format(out,"{\"state\":[",w.tick,",",p.x,",",p.y,",",v.x,",",v.y,",",s.x,",",s.y,",",t.x,",",t.y);
    if mode==DUEL {
        let pose=ecs::get(w,0,POSE);
        goal=ecs::get(w,RIVAL,spatial::GLOBAL);
        format(out,",",goal.x,",",pose.x,",",pose.y,",",ecs::get(w,RIVAL,spatial::VELOCITY).x);
    } else if mode==FRONTIER {
        let travel=ecs::get(w,0,TRAVEL);
        format(out,",",travel.x,",",travel.y);
        goal=p;
        var nearest=4096*4096*2;
        for i in FINISH {
            let q=landmark(i);
            let d=distance2(p,q);
            if (travel.y&(1<<i))==0 && d<nearest { nearest=d; goal=q; }
        }
    }
    format(out,"],\"goal\":[",goal.x,",",goal.y,"],\"end\":",result(w,limit),",\"objects\":[");
    for id in 2..w.entities.len {
        if mode==DUEL { break; }
        if id>2 { out.push(','); }
        let q=ecs::get(w,id,spatial::GLOBAL);
        let r=ecs::get(w,id,spatial::BODY);
        format(out,"[",ecs::get(w,id,OBSTACLE).x,",",q.x,",",q.y,",",r.x,",",r.y,"]");
    }
    if mode==FRONTIER {
        let visited=ecs::get(w,0,TRAVEL).y;
        for i in FINISH {
            let q=landmark(i);
            if w.entities.len>2 || i>0 { out.push(','); }
            format(out,"[2,",q.x,",",q.y,",95,",(visited>>i)&1,"]");
        }
    }
    out.append("]}\n");
    write_stdout(out);
}

fn decode(s:const u8[:],values:i64[>..]&) {
    assert(s.len<256);
    var n=0;
    var sign=1;
    var digits=0;
    for i in 0..s.len+1 {
        if i==s.len || s[i]==',' {
            assert(digits>0);
            values.push(n*sign);
            n=0;
            sign=1;
            digits=0;
        } else if s[i]=='-' && digits==0 && sign==1 {
            sign= -1;
        } else {
            assert(s[i]>='0' && s[i]<='9' && digits<6);
            n=n*10+s[i]-48;
            digits++;
        }
    }
}

// Catalog snapshots store 10 pairs on the KX world resource entity.
// All simulations advance in fixed 50 ms steps, including replay and audits.
fn catalog_install(a:app::App&) { app::add(a,app::FIXED_UPDATE,STEER); }
fn catalog_state(w:const ecs::World&,s:i64[20]&) {
    for i in 10 {
        let pair=ecs::get(w,0,10+i);
        s[i*2]=pair.x; s[i*2+1]=pair.y;
    }
}
fn store_catalog(w:ecs::World&,s:const i64[20]&) {
    for i in 10 { ecs::put(w,0,10+i,s[i*2],s[i*2+1]); }
}
fn catalog_tick(key:i64,w:ecs::World&,view:ecs::World&) {
    var s:i64[20]=[0;20];
    catalog_state(w,s);
    let input=ecs::get(w,0,INPUT);
    let g=input.x;
    let h=input.y;
    let tap=h&(2047^s[19]);
    s[0]++;
    if ecs::get(w,0,TIMER).y==1 && world::simulate(g,s,h,tap) {}
    else if g<20 { first::tick(g,s,h,tap); }
    else if g<40 { middle::tick(g,s,h,tap); }
    else { last::tick(g,s,h,tap); }
    s[19]=h;
    if s[18]==0 && s[0]>=ecs::get(w,0,TIMER).x { s[18]=2; }
    store_catalog(w,s);
}
fn catalog(data:const i64[:]) {
    assert(data[0]<125 && data[1]>0 && data[1]<=12000);
    let g=(data[0]-5)/2;
    let depth=(data[0]-5)%2;
    let multi=g==11 || g==22 || g==33 || g==41 || g==52 || g==53 || g==54 || g==59;
    let buttons=data[2];
    assert((buttons>=0 && buttons<32) || (multi && buttons>=1024 && buttons<2048));
    assert(data[3]>=0 && data[3]<=4);
    assert(data.len==4 || data.len==24);
    var s:i64[20]=[0;20];
    var w=ecs::World {..};
    var view=ecs::World {..};
    var schedule=app::App {fixed_ms:50,..};
    assert(app::plugin(schedule,1,catalog_install) && app::compile_schedule(schedule));
    if data.len==4 {
        s[0]= -1; s[6]=3;
        ecs::put(w,0,TIMER,data[1],depth);
        ecs::put(w,0,INPUT,g,0);
        store_catalog(w,s);
        catalog_tick(STEER,w,view);
    } else {
        for i in 20 { s[i]=data[4+i]; }
        store_catalog(w,s);
        w.tick=s[0];
    }
    ecs::put(w,0,TIMER,data[1],depth);
    ecs::put(w,0,INPUT,g,data[2]);
    app::frame(schedule,w,view,0,catalog_tick);
    for i in data[3] {
        if ecs::get(w,0,19).x!=0 { break; }
        app::frame(schedule,w,view,50,catalog_tick);
    }
    catalog_state(w,s);
    var out:u8[>..]=[];
    out.append("{\"state\":[");
    for i in 20 {
        if i>0 { out.push(','); }
        format(out,s[i]);
    }
    format(out,"],\"end\":",s[18],",\"goal\":[0,0],\"objects\":[");
    if depth==1 { world::extract(view,g,s,out); }
    out.append("]}\n");
    write_stdout(out);
}

fn main() {
    let argv=args();
    assert(argv.len==2);
    var data:i64[>..]=[];
    decode(argv[1],data);
    // mode, time limit, input mask, steps, optional prior state
    assert(data.len>=4);
    let mode=data[0];
    if mode>=5 { catalog(data); return; }
    let limit=data[1];
    let fields=if mode==DUEL { 17 } else if mode==FRONTIER { 15 } else { 13 };
    assert(data.len==4 || data.len==fields);
    assert(mode>=0 && mode<=FRONTIER && limit>0 && data[2]>=0 && data[2]<32 && data[3]>=0 && data[3]<=4);
    var w=ecs::World {..};
    var view=ecs::World {..};
    var schedule=app::App {fixed_ms:50,..};
    assert(app::plugin(schedule,1,install) && app::compile_schedule(schedule));
    let player=ecs::spawn(w);
    ecs::put(w,0,INPUT,mode,data[2]);
    ecs::put(w,player,spatial::BODY,14,15);
    populate(w,mode);
    if mode==DUEL {
        ecs::put(w,player,spatial::BODY,34,65);
        ecs::put(w,RIVAL,spatial::LOCAL,if data.len==4 { 700 } else { data[13] },MAT);
        ecs::put(w,RIVAL,spatial::VELOCITY,if data.len==4 { 0 } else { data[16] },0);
        if data.len==4 { ecs::put(w,0,POSE,0,0); }
        else { ecs::put(w,0,POSE,data[14],data[15]); }
    } else if mode==FRONTIER {
        ecs::put(w,player,spatial::BODY,30,30);
        if data.len==4 { ecs::put(w,0,TRAVEL,0,0); }
        else { ecs::put(w,0,TRAVEL,data[13],data[14]); }
    }
    if data.len==4 {
        ecs::put(w,player,spatial::VELOCITY,0,0);
        ecs::put(w,0,ROUND,0,if mode==DUEL { 5 } else { 3 });
        if mode==DUEL {
            ecs::put(w,player,spatial::LOCAL,260,MAT);
            ecs::put(w,0,TIMER,0,0);
        } else if mode==FRONTIER {
            ecs::put(w,player,spatial::LOCAL,2048,3200);
            ecs::put(w,0,TIMER,0,ground(2048,3200));
        } else {
            ecs::put(w,player,spatial::LOCAL,80,if mode==SPROUT { 485 } else if mode==TIDE { 430 } else { 265 });
            ecs::put(w,0,TIMER,0,2);
        }
    } else {
        w.tick=data[4];
        ecs::put(w,player,spatial::LOCAL,data[5],data[6]);
        ecs::put(w,player,spatial::VELOCITY,data[7],data[8]);
        ecs::put(w,0,ROUND,data[9],data[10]);
        ecs::put(w,0,TIMER,data[11],data[12]);
    }
    move_hazards(w,mode);
    app::frame(schedule,w,view,0,system_tick);
    for i in data[3] {
        if result(w,limit)!=0 { break; }
        app::frame(schedule,w,view,50,system_tick);
    }
    output(w,mode,limit);
}
