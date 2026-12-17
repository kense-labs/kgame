// kgame extension to KX. Integer right-handed world, Y up, camera faces -Z.
// Dimensions are full extents. Component numbers are private to the view world.
namespace spatial3d;
import std;
import src.domain.ecs;

let MODEL = 22;
let XZ = 23;
let Y_ROT = 24;
let WIDTH_DEPTH = 25;
let HEIGHT_TAG = 26;

struct Point { x:i64, y:i64, z:i64 }
fn point(x:i64,y:i64,z:i64) -> Point { Point {x:x,y:y,z:z} }

fn inside(p:Point,center:Point,half:Point) -> bool {
    abs(p.x-center.x)<=half.x && abs(p.y-center.y)<=half.y && abs(p.z-center.z)<=half.z
}

// A finite ray through an axis-aligned target plane. Integer products
// avoid division and rounding at the edges, even for negative directions.
fn ray_target(origin:Point,aim:Point,center:Point,radius:i64) -> bool {
    let reach=origin.z-aim.z;
    let depth=origin.z-center.z;
    if reach<=0 || depth<=0 || depth>reach { return false; }
    let dx=(origin.x-center.x)*reach+(aim.x-origin.x)*depth;
    let dy=(origin.y-center.y)*reach+(aim.y-origin.y)*depth;
    return dx*dx+dy*dy<=radius*radius*reach*reach;
}

// From a position above a platform, detect even a crossing between two ticks.
fn landed(old_y:i64,p:Point,center:Point,w:i64,d:i64) -> bool {
    old_y>=center.y && p.y<=center.y && inside(point(p.x,center.y,p.z),center,point(w,0,d))
}

fn mesh(w:ecs::World&,model:i64,paint:i64,x:i64,y:i64,z:i64,
        width:i64,height:i64,depth:i64,yaw:i64=0,tag:i64=0) {
    let id=ecs::spawn(w);
    assert(id<=192);
    ecs::put(w,id,MODEL,model,paint);
    ecs::put(w,id,XZ,x,z);
    ecs::put(w,id,Y_ROT,y,yaw);
    ecs::put(w,id,WIDTH_DEPTH,width,depth);
    ecs::put(w,id,HEIGHT_TAG,height,tag);
}

fn encode(w:const ecs::World&,out:u8[>..]&) {
    var id=0;
    while true {
        id=ecs::query(w,id,ecs::bit(MODEL));
        if id==0 { break; }
        let shape=ecs::get(w,id,MODEL);
        let p=ecs::get(w,id,XZ);
        let r=ecs::get(w,id,Y_ROT);
        let a=ecs::get(w,id,WIDTH_DEPTH);
        let b=ecs::get(w,id,HEIGHT_TAG);
        if id>1 { out.push(','); }
        format(out,"[",shape.x,",",shape.y,",",p.x,",",r.x,",",p.y,",",a.x,",",b.x,",",a.y,",",r.y,",",b.y,"]");
    }
}
