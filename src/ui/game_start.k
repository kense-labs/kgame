namespace kgame;
import kgpui;
import std;

// Miniatures share a 64 × 36 grid. Use the colors of Play2D and PlayFrontier
// and ordinary KGPUI decorations so they scroll and clip with their cards.
let game_sky=[
    [0x38c9bf,0x137b9c],[0x140f39,0x39245e],[0x91d5da,0xffeab4],
    [0x622b5c,0xffa45b],[0x519ec8,0xd5f2e6],
];

fn game_shape(u:kgpui::Elements&,box:i64,x:f32,y:f32,w:f32,h:f32,rgb:i64,round:bool=false,alpha:f32=1) {
    let el=kgpui::div(uid()).absolute().left(kgpui::percent(x/64)).top(kgpui::percent(y/36))
        .w(kgpui::percent(w/64)).h(kgpui::percent(h/36)).bg(c_rgba(rgb,alpha));
    let _=u.child(box,if round { el.rounded_full() } else if y+h==36 { el.rounded_b(8) } else { el });
}

// Merge adjacent pixels of the same color on each scanline.
fn game_sprite(u:kgpui::Elements&,box:i64,x:f32,y:f32,rows:const u8[:][:],colors:const i64[:],mirror:bool=false) {
    for j in rows.len {
        let line=rows[j];
        var i:i64=0;
        while i<line.len {
            let start=i;
            let ch=line[i];
            i++;
            while i<line.len && line[i]==ch { i++; }
            if ch=='.' { continue; }
            let left=if mirror { line.len-i } else { start };
            game_shape(u,box,x+left,y+j,i-start,1,colors[ch-'1']);
        }
    }
}

fn game_spark(u:kgpui::Elements&,box:i64,x:f32,y:f32,rgb:i64) {
    game_shape(u,box,x-2,y,5,1,rgb);
    game_shape(u,box,x,y-2,1,5,rgb);
}

fn game_sea(u:kgpui::Elements&,box:i64) {
    for i in 12 {
        game_shape(u,box,3+i*17%54,3+i*13%30,2+i%5,0.75,0xc7fffb,true,0.48);
    }
    game_shape(u,box,1,8,20,12,0xc3fff5,true,0.46);
    game_shape(u,box,3,9,16,9,0xffdb8c,true);
    game_shape(u,box,4,9,14,7,0xffe9a9,true);
    game_sprite(u,box,5,3,[
        "..222..33..",".333322333.","22..212..22","...32132...","..33.11.2..","..2...1....",
        "......11...",".......1...",".......1...","......11...",".....11....",
    ],[0x94643d,0x165b52,0x77bc48]);
    game_shape(u,box,12,25,25,2,0xd7ffff,true,0.58);
    game_shape(u,box,19,28,10,1,0xd7ffff,true,0.78);
    game_shape(u,box,23,25,20,3,0x005c70,true,0.72);
    game_sprite(u,box,22,7,[
        ".........333333.....",".........3333.......",".........4..........","........14..........",
        ".......114.2........","......1114.22.......","......1114.332......",".....11114.3332.....",
        "....111114.22222....","...1111114.222222...","..11111114.2222222..",".111111114.22222222.",
        ".........4..........","11111111111111111111",".333333333333333333.","..3333333333333333..",
        "...44444444444444...","....444444444444....",
    ],[0xfffbee,0xfff2bf,0xff704b,0x673f3a]);
    game_shape(u,box,46,8,14,14,0xfff59b,true,0.22);
    game_sprite(u,box,49,12,["11111111","21111112","12211221","11133111","11111111","22222222"],
        [0xfff4db,0xe3a653,0xdf5a35]);
    game_spark(u,box,57,8,0xfff9df);
}

fn game_orbit(u:kgpui::Elements&,box:i64) {
    for i in 23 {
        game_shape(u,box,3+i*23%59,2+i*13%32,1,1,0xfff5dc,false,if i%3==0 { 1 } else { 0.56 });
    }
    game_shape(u,box,31,1,31,31,0xd286f7,true,0.12);
    game_shape(u,box,37,5,19,19,0x83477c,true);
    game_shape(u,box,37,5,19,16,0xee897f,true);
    game_shape(u,box,39,6,14,8,0xffda9f,true);
    game_shape(u,box,41,11,14,2,0xfab282,true);
    game_shape(u,box,28,17,34,2,0xffdbba,true);
    game_shape(u,box,32,20,27,1,0xf8988d,true);
    game_spark(u,box,10,7,0xfff5dc);
    game_spark(u,box,54,29,0x91f5ff);
    game_shape(u,box,3,20,14,2,0x74dfff,true,0.52);
    game_sprite(u,box,7,13,[
        ".....22...............",".....222..............","......2222............","......222222..........",
        "......21111111........",".......111111111......","...33..11144411111....","..333331144334111111..",
        "3333333114433411111111","..333331114441111111..","...33..11111111111....","......2111111111......",
        "......22222222........","......222222..........",".....22222............",".....222..............",
    ],[0xfffae6,0xff7e6c,0x92faff,0x315691]);
}

fn game_sprout(u:kgpui::Elements&,box:i64) {
    game_shape(u,box,39,2,13,13,0xfffccf,true);
    game_shape(u,box,4,6,17,2,0xffffef,true,0.72);
    game_shape(u,box,8,4,7,4,0xffffef,true,0.72);
    for i in 5 {
        game_shape(u,box,1+i*11,18-i%2*5,18,18,if i%2==0 { 0x85c3a1 } else { 0xaed4b5 },true);
    }
    game_shape(u,box,0,26,64,10,0x59a587);
    for i in 2 {
        let x=if i==0 { 7 } else { 39 };
        let y=if i==0 { 26 } else { 18 };
        let w=if i==0 { 25 } else { 20 };
        game_shape(u,box,x,y,w,6,0x604934,true);
        game_shape(u,box,x,y,w,5,0xa96f44,true);
        game_shape(u,box,x-1,y-1,w+2,2,0x44763c,true);
        game_shape(u,box,x-1,y-2,w+2,2,0xc9e96c,true);
    }
    game_sprite(u,box,14,8,[
        "........2222","1111...22222","11111.2222..","..111122....",".....1......","....3333....",
        "..33333333..",".3333333333.","333433334333","333433334333","355333333553","333334433333",
        ".3333333333.","..33333333..","...44..44...","..444..444..",
    ],[0x467c31,0x82bc35,0xfff4bc,0x393629,0xffa273]);
    game_shape(u,box,45,10,8,4,0xfff9ec,true);
    game_shape(u,box,47,8,4,8,0xfff9ec,true);
    game_shape(u,box,47.5,10.5,3,3,0xf9a52e,true);
    game_spark(u,box,33,12,0xfff9ec);
}

fn game_duel(u:kgpui::Elements&,box:i64) {
    game_shape(u,box,19,3,26,26,0xffb849,true,0.25);
    game_shape(u,box,22,6,20,20,0xfff6ce,true);
    game_shape(u,box,8,11,21,1,0xffe8b5,true,0.78);
    game_shape(u,box,35,15,26,1,0xffe8b5,true,0.68);
    for i in 2 {
        let x=if i==0 { 8 } else { 55 };
        game_shape(u,box,x-1,7,2,22,0x56294a);
        for j in 3 {
            game_shape(u,box,x-3-j,11+j*5,6+2*j,5,0x743553);
            game_shape(u,box,x-5-j,11+j*5,10+2*j,2,0x43213e);
            game_shape(u,box,x-2-j,13+j*5,4+2*j,1,0xff9652);
        }
    }
    game_shape(u,box,0,28,64,8,0x291733);
    game_shape(u,box,0,28,64,1,0xffbc62);
    game_shape(u,box,5,31,54,1,0x743553);
    let fighter=[
        "......1...1....","......11111....",".....1222221...",".....1211111...",".....1222221...",
        "222...11111....","..22222222..33.",".....113112222.","....2113311....","....221112.....",
        ".....111111....","....111..111...","....11....11...","...22.....22...","..111.....111..",
    ];
    game_sprite(u,box,13,13,fighter,[0x1c1530,0x21c7cf,0x9cffee]);
    game_sprite(u,box,36,13,fighter,[0x1c1530,0xfa5340,0xffe084],true);
}

fn game_frontier(u:kgpui::Elements&,box:i64) {
    game_shape(u,box,41,4,10,10,0xfffee6,true);
    game_shape(u,box,5,6,15,2,0xfffee6,true,0.76);
    game_shape(u,box,35,9,18,2,0xfffee6,true,0.72);
    for i in 3 {
        let x=if i==0 { 33 } else if i==1 { 19 } else { 49 };
        let y=if i==0 { 6 } else if i==1 { 10 } else { 12 };
        for j in 9 {
            let col=if j<3 { 0xe3f1f2 } else if i==0 { 0x567699 } else { 0x407286 };
            game_shape(u,box,x-j*1.6,y+j*2,2+j*3.2,2,col);
        }
    }
    game_shape(u,box,0,21,64,15,0x4ababb);
    game_shape(u,box,2,20,48,9,0x578657,true);
    game_shape(u,box,0,25,64,11,0x97be54);
    game_shape(u,box,32,30,30,6,0xb9cb64,true);
    game_shape(u,box,45,3,1,15,0xffe87b);
    game_shape(u,box,41,10,9,9,0xffe87b,true,0.35);
    game_spark(u,box,45,14,0xfffabe);
    game_sprite(u,box,39,16,[
        ".....111.....",".22222222222.","1111111111111","..11.....11..","..11.....11..","..11.....11..",
        "..11.....11..","..11.....11..","..33.....33..",".3333...3333.",
    ],[0xf2d79b,0x238b7e,0x997248]);
    for x in [5,13,55] {
        let y=if x==13 { 14 } else { 17 };
        game_shape(u,box,x+3,y+5,2,8,0x895442);
        for j in 3 { game_shape(u,box,x+2-j,y+j*3,4+2*j,4,if j==0 { 0x49a170 } else { 0x146555 }); }
    }
    game_sprite(u,box,25,21,[
        "..3333..",".111111.",".111111.",".122221.",".133331.","11444411","11433411",".144441.",".111111.","..4..4..","..4..4..",
    ],[0xef4430,0xffae34,0xffcf5e,0x653834]);
}

// Eight scanlines per genre. Only the selected preview and visible studio
// panels expand these into shapes. No offscreen renderer or bitmap cache.
let genre_emblems=[
    [0x3c,0x7e,0xfe,0xfb,0xff,0x7e,0x3c,0x3c], // glove
    [0x00,0x1c,0x36,0x63,0x22,0x1c,0x08,0x7f], // beacon
    [0x7e,0x7e,0xff,0xaa,0x7e,0x52,0x52,0xff], // shop
    [0x7e,0x42,0x5a,0x7e,0x5a,0x42,0x7e,0x00], // hand
    [0x81,0xc3,0xe7,0x7e,0x3c,0x18,0x3c,0x66], // swords
    [0x18,0x3c,0x7e,0xe7,0x81,0x66,0x3c,0x18], // crystal
    [0x18,0x18,0xff,0x7e,0x3c,0x7e,0x66,0x42], // star
    [0x18,0x18,0x7e,0x76,0xf7,0x7e,0x66,0x66], // puzzle
    [0x06,0x0e,0x1c,0x38,0x70,0xb0,0x68,0xc0], // blade
    [0x0c,0x0c,0x1d,0x7e,0x18,0x30,0x03,0xf3], // leap
    [0x0c,0x18,0x38,0x7e,0x1c,0x18,0x30,0x20], // bolt
    [0x18,0x18,0x66,0x66,0x18,0xbd,0xff,0x66], // party
    [0x18,0x66,0x81,0x99,0x99,0x99,0x66,0x18], // block
    [0x08,0x18,0x5c,0x7e,0xf6,0xe7,0x66,0x3c], // campfire
    [0x3c,0x7e,0xff,0x99,0x99,0x7e,0x24,0x3c], // dungeon
    [0x00,0x3c,0x42,0x99,0x99,0x42,0x3c,0x00], // sight
    [0x00,0x81,0x99,0xdb,0xff,0x7e,0x00,0x7e], // crown
    [0x30,0x38,0x3c,0x3e,0x3f,0x38,0x0c,0x06], // command
    [0x3c,0x7e,0x66,0x7e,0x3c,0x18,0x7e,0xff], // pawn
    [0xdb,0xff,0x7e,0x3c,0x34,0x3c,0x66,0xe7], // keep
    [0x7c,0x44,0x45,0x55,0x45,0x7d,0x01,0x7f], // deck
    [0x18,0x18,0xff,0x81,0xa5,0x81,0xbd,0x7e], // bot
    [0x7e,0xff,0xdb,0xff,0xff,0xdb,0xff,0x7e], // die
    [0x00,0xfc,0x84,0x87,0xfd,0xff,0x42,0x00], // freight
    [0x18,0x38,0x2b,0xef,0xab,0xfb,0xae,0xff], // city
    [0x00,0x07,0x6e,0x78,0x18,0x08,0x18,0x7e], // seed
    [0x00,0x66,0xff,0xff,0xff,0x7e,0x3c,0x18], // heart
    [0x42,0xe7,0xbd,0x99,0xff,0x7e,0x66,0x00], // pet
    [0x3c,0x42,0x99,0xb9,0x9d,0x99,0x42,0x3c], // coin
    [0x18,0x3c,0x3c,0x18,0x00,0x24,0x18,0x7e], // bounce
    [0x00,0x3c,0x66,0x7e,0xff,0xbd,0xff,0x66], // car
    [0x18,0x18,0x3c,0x7e,0xff,0x18,0x3c,0x66], // wings
    [0x1f,0x1f,0x11,0x11,0x17,0x77,0x70,0x00], // note
    [0x91,0x42,0x18,0x3c,0x18,0x42,0x90,0x01], // confetti
    [0x18,0x3c,0x18,0x00,0x66,0xff,0x66,0x00], // trio
    [0x00,0x18,0x18,0x7e,0x7e,0x18,0x18,0x00], // merge
    [0xff,0xc3,0xa5,0x99,0x99,0xa5,0xc3,0xff], // crate
    [0xff,0x81,0xbd,0xa5,0xad,0xa1,0xbf,0x80], // maze
    [0x18,0x3c,0x66,0x66,0x7e,0x66,0x66,0x00], // letter
    [0x06,0x06,0x78,0x1f,0x38,0xf8,0x0e,0x02], // runner
    [0xaa,0xd5,0xaa,0xd5,0x80,0x80,0x80,0x80], // flag
    [0x7e,0xdb,0xdb,0x7e,0x3c,0x18,0x18,0x7e], // trophy
    [0x3c,0x66,0xff,0xdb,0xdb,0x66,0x66,0x3c], // ball
    [0x3c,0x5a,0xbd,0xff,0xbd,0xbd,0x5a,0x3c], // hoops
    [0x00,0x66,0x99,0x99,0x99,0x99,0xe7,0x18], // book
    [0x7e,0xff,0x81,0xff,0xff,0x7e,0x30,0x20], // dialog
    [0x3c,0x7e,0xff,0x99,0xff,0xff,0xff,0xa5], // ghost
    [0x38,0x44,0x82,0x82,0x44,0x3a,0x06,0x03], // lens
    [0x18,0x3c,0x42,0xdb,0xdb,0x42,0x3c,0x18], // scope
    [0x60,0x61,0x0f,0x7e,0xfc,0x6c,0x6c,0xe6], // ranger
    [0x42,0x99,0x00,0x42,0x18,0x3c,0x7e,0xdb], // barrage
    [0x00,0x66,0xff,0xbb,0xd5,0xff,0x66,0x00], // gamepad
    [0x18,0x7e,0xff,0xc3,0x66,0x3c,0x18,0x00], // arena
    [0x3c,0x7e,0xff,0xff,0x5a,0x24,0x18,0x18], // parachute
    [0x00,0x66,0x66,0x00,0x66,0xff,0xbd,0x24], // duo
    [0x70,0xd8,0x88,0xf8,0x1c,0x0e,0x07,0x02], // key
    [0x18,0x7e,0xff,0xbd,0xff,0x7e,0x3c,0x00], // fruit
    [0x00,0x7e,0xff,0x99,0x99,0xe7,0x42,0x00], // visor
    [0xe7,0x81,0x18,0x3c,0x3c,0x18,0x81,0xe7], // anchors
    [0xf0,0xff,0x8f,0xf3,0x8f,0x80,0x80,0x80], // capture
];
let genre_ink=[
    [0xa75566,0x391938,0xffd28d],[0x2b977b,0x102f44,0x91f5cd],
    [0x427acc,0x202049,0x88e4ff],[0x734fad,0x241841,0xffc2a3],
    [0xb76d48,0x48323e,0xffec92],[0x357891,0x1d274b,0x97f5fb],
    [0x9a548e,0x301e49,0xffcce1],[0x65984b,0x113b40,0xe2fc94],
];
fn game_scene_tint(mode:i64) -> i64 {
    let genre=game_mode_genre(mode);
    if genre>=0 { return genre_ink[genre%genre_ink.len][0]; }
    if mode<0 || mode>=game_sky.len { return 0x238b7e; }
    game_sky[mode][0]
}

fn genre_art(u:kgpui::Elements&,box:i64,genre:i64,three:bool) {
    if genre<0 || genre>=genre_emblems.len { return; }
    let ink=genre_ink[genre%genre_ink.len];
    game_shape(u,box,12,-6,40,40,ink[2],true,0.09);
    game_shape(u,box,16,1,32,32,ink[2],true,0.14);
    game_shape(u,box,17,30,30,3,ink[1],true,0.62);
    game_spark(u,box,9,8+genre%10,ink[2]);
    game_spark(u,box,54,22-genre%11,0xfff3d6);
    for j in 9 {
        game_shape(u,box,(4+genre*7+j*17)%62,3+(j*13+genre*3)%28,1,1,ink[2],false,0.72);
    }
    if genre==3 {
        for i in 3 {
            let x=10+15*i;
            let y=if i==1 { 5 } else { 10 };
            game_shape(u,box,x+1,y+2,13,19,ink[1]);
            game_shape(u,box,x,y,13,19,0xffebc0);
            game_shape(u,box,x+1,y+1,11,17,if i==0 { 0xdc8148 } else if i==1 { 0x6841a6 } else { 0x207c9d });
            if i<2 {
                game_shape(u,box,x+3,y+6,7,7,0xffedab,true);
                if i==1 { game_shape(u,box,x+5,y+5,6,6,0x6841a6,true); }
                else { game_spark(u,box,x+6,y+9,0xffffff); }
            } else {
                for j in 3 { game_shape(u,box,x+2+j,y+7+2*j,7,1,0xafffff); }
            }
        }
        return;
    }
    for layer in 2 {
        let offset=if layer==0 && three { 2 } else { 0 };
        for y in 8 {
            let bits=genre_emblems[genre][y];
            var x=0;
            while x<8 {
                if (bits&(128>>x))==0 { x++; continue; }
                let start=x;
                while x<8 && (bits&(128>>x))!=0 { x++; }
                let color=if layer==0 { ink[1] } else if y<4 { 0xfff8e5 } else { ink[2] };
                game_shape(u,box,20+3*start+offset,5+3*y+2*(1-layer),3*(x-start),3,color);
            }
        }
    }
}

fn game_scene(ui:kgpui::Elements&,parent:i64,base:i64,width:f32,height:f32) {
    if base<0 || base>=game_mode_count() || width<=0 || height<=0 { return; }
    let genre=game_mode_genre(base);
    let shade=if genre<0 { game_sky[base][1] } else { genre_ink[genre%genre_ink.len][1] };
    let _=ui.container(parent,kgpui::div(uid()).w(width).h(height).flex_shrink_0().rounded(8).overflow_hidden()
        .bg(kgpui::linear_gradient(180,c_rgb(game_scene_tint(base)),c_rgb(shade)))) { u,box =>
        if genre>=0 { genre_art(u,box,genre,game_mode_three(base)); }
        else if base==0 { game_sea(u,box); }
        else if base==1 { game_orbit(u,box); }
        else if base==2 { game_sprout(u,box); }
        else if base==3 { game_duel(u,box); }
        else { game_frontier(u,box); }
    };
}
