"use strict";
/* ============================================================
   Coquí, the kid (#388). The drawing of the character sheet.
   This file is the REFERENCE: story #389 ports it line for line into coqui_pixel.
   Plain browser JS, loaded after historia/engine.js. It uses its Buf, RP and bay (and OUT, through outline()) and nothing else:
   no DOM but Buf, no randomness, no time, every number written out.
   Anchor: the sprite is 48 x 48, its anchor is the bottom centre, column 24 (as mkPersona's PX).
   Standing, the lowest outline pixel is on row 47. A jump lifts the body inside the buffer; its shadow is the scene's job.
   Sides: armL / legL / manoI are on the picture's left, armR / legR / manoD on its right, seen from the front.
   In vista "lado" he faces right: armL / legL are the far side (drawn first, darker), armR / legR the near side.
   The game flips the sprite to face left; nothing here draws a left-facing copy.
   ============================================================ */
const NINO={W:48,H:48,X:24,CARD:56,CARD_BOTTOM:52};

/* ---------- his five colour ramps ---------- */
const NINO_PIEL=["#8A5A38","#AE7A50","#CC9868","#E2B484","#F2CEA4"];   // kit.js PIEL.c
const NINO_PELO=["#2A1608","#44260E","#643A1A"];                       // kit.js PELO.castano
const NINO_CAMISA=RP.teal;       // the tee
const NINO_PANTALON=["#14244A","#1E3466","#2A4A8A","#3A62AA","#5A82C8"];   // the shorts, navy
const NINO_ZAPATO=RP.red[1];     // the shoes, with a 1 px white toe

/* ---------- small fixed colours ---------- */
const NINO_TINTA="#20140A",NINO_BOCA="#7A2A1A",NINO_DENTRO="#7A1C1C",NINO_LENGUA="#F06E84",NINO_MEJILLA="#E08A70",NINO_BLANCO="#F2F2F8",
  NINO_RAYA="#5A2C14",                                                  // the inner line between a limb or a thing and what is behind it
  NINO_ROJO=["#8A2A1C","#B84030","#D8604C","#EC8268","#F8A890"];        // the face after a hot pepper

/* ---------- poses. A pose is data: {vista, card?, solo?, frames:[frame]}.
   frame = {head:[dx,dy], tilt (px the hair leans), rot (-90: lying, hair to the left), giro (face shifted aside), look:[ex,ey],
     inclina (px: a bowed head, front view),
     face, ojos (replaces the face's eyes), torso:[neck x,y, hip x,y], armL/armR:[shoulder x,y, elbow x,y, hand x,y],
     legL/legR:[hip x,y, knee x,y, foot x,y], manos:[left kind,right kind], pies:[left,right] ("punta" = on tiptoe),
     detras:"L"/"R"/"LR" (arms behind the body),
     abraza:1 (arms over the things), delante:1 (legs towards us, over the body), sentado:1 (on a seat) or 2 (on the ground), extra:[[name,numbers...]]}
   Every joint is in buffer pixels. ---------- */
const NINO_POSES=(()=>{
  const FR={head:[0,0],tilt:0,rot:0,giro:0,look:[0,0],face:"normal",torso:[24,29,24,37],
    armL:[19,30,16.5,33.5,16,37],armR:[29,30,31.5,33.5,32,37],legL:[21.2,37,21,40.5,21,44.5],legR:[26.8,37,27,40.5,27,44.5],
    manos:["puno","puno"],pies:["plano","plano"],detras:"",delante:0,sentado:0,extra:[]};
  const LA=Object.assign({},FR,{torso:[24.5,29,23.5,37],armL:[24.5,30.5,25.5,34,27,37],armR:[23.5,30.5,22.5,34,23,37.5],
    legL:[24,37,24.5,40.5,25,44.5],legR:[23,37,23,40.5,22.5,44.5]});
  const f=o=>Object.assign({},FR,o),l=o=>Object.assign({},LA,o);
  const frente=(...frames)=>({vista:"frente",frames}),lado=(...frames)=>({vista:"lado",frames}),P={};

  /* ----- story poses: the frog's states today ----- */
  P.reposo=frente(f({}),f({ojos:"cerrados"}),f({face:"abierta"}));
  P.brinco=frente(
    f({head:[0,2],torso:[24,31,24,39],face:"sonrisa",armL:[19,32,15.5,35,14.5,38],armR:[29,32,32.5,35,33.5,38],legL:[21,39,17,41.5,20.5,44.5],legR:[27,39,31,41.5,27.5,44.5]}),
    f({head:[0,-3],torso:[24,26,24,34],face:"sonrisa",armL:[19,27,14.5,29,11.5,27],armR:[29,27,33.5,29,36.5,27],legL:[21.2,34,20.5,37.5,20.5,41.5],legR:[26.8,34,27.5,37.5,27.5,41.5]}));
  P.agachado=frente(f({head:[0,8],torso:[24,36,24,41],look:[0,-1],armL:[19,37,13,38.5,16.5,40.5],armR:[29,37,35,38.5,31.5,40.5],
    legL:[21,42,15.5,41,17.5,45],legR:[27,42,32.5,41,30.5,45],delante:1,sentado:1}));
  P.lleva=frente(f({armR:[29,30,34,33,35.5,36]}));
  P.carga=frente(f({armL:[19,30,14.5,35,19,35.5],armR:[29,30,33.5,35,29,35.5]}));
  P.sobre_cabeza=frente(f({head:[0,2],torso:[24,31,24,38],armL:[19,32,11,26,15,13],armR:[29,32,37,26,33,13],
    legL:[21.2,38,20.5,41,20.5,44.5],legR:[26.8,38,27.5,41,27.5,44.5],manos:["ancha","ancha"]}));
  P.piensa=frente(f({look:[1,-1],tilt:1,armR:[29,30,34,35.5,28,28],armL:[19,30,17,35,23,36],manos:["puno","ancha"]}));
  P.espalda={vista:"espalda",frames:[f({})]};
  P.sentado=frente(f({head:[0,2],torso:[24,31,24,39],armL:[19,32,14.5,34.5,16.5,38.5],armR:[29,32,33.5,34.5,31.5,38.5],
    legL:[21,40,19.6,42.4,20,45],legR:[27,40,28.4,42.4,28,45],delante:1,sentado:1}));
  P.sentado_lado=lado(l({head:[-4,2],torso:[20.5,31,19.5,39],armL:[21,32.5,25,35,30,32.5],armR:[19.5,32.5,23,35.5,28.5,34],
    legL:[20,39,29,38,32.5,43],legR:[20,40,30,40.5,34,45]}));
  P.boca_arriba=lado(l({head:[-12,19],rot:-90,torso:[22,41,29,42.5],armL:[23.5,40,23,35,21.5,30.5],armR:[26.5,40.5,30.5,36.5,32,31],
    legL:[29,42,33,35.5,36,44],legR:[30,43,37,38.5,41,44.5],extra:[["panza",26,40,4.5,3.6]],manos:["palma","palma"]}));
  P.tapa_ojos=frente(f({armL:[19,30,13,31,20.5,22],armR:[29,30,35,31,27.5,22],manos:["palma","palma"]}));
  P.picante=frente(
    f({face:"rojo",armR:[29,30,37,31,35,25],manos:["puno","palma"],extra:[["trazos",39,19,1]]}),
    f({face:"rojo",armR:[29,30,36,32,33,26],manos:["puno","palma"],extra:[["trazos",39,21,1]]}));
  P.jalado=lado(l({head:[2,2],torso:[26,31,21,37],face:"asombro",armR:[26,32,31.5,32,38,31.5],armL:[25,32,19,32.5,14,30],
    legL:[20.5,37,24,41,28,44],legR:[21.5,37,28,40,33,43.5],extra:[["correa",39,31.5,45,35],["polvo",17,44.5]]}));
  P.cuenta=frente(...[1,2,3,4,5].map(n=>f({armR:[29,30,36,32,38,24],manos:["puno","dedos"+n]})));
  P.cabeza={vista:"frente",solo:"cabeza",frames:[f({head:[0,19]}),f({head:[0,19],face:"abierta"}),f({head:[0,20],ojos:"feliz"}),f({head:[0,19],giro:-2}),f({head:[0,19],giro:2})]};

  /* ----- word poses: each also makes a card ----- */
  P.camina=lado(
    l({armR:[23.5,30.5,20,33.5,17,36],armL:[25,30.5,29.5,32.5,32.5,34.5],legL:[23,37,19.5,40.5,15.5,43.5],legR:[24,37,27.5,40.5,30.5,44.5]}),
    l({head:[0,-1],torso:[24.5,28,23.5,36],armR:[23.5,29.5,23.5,33,25,36.5],armL:[25,29.5,24.5,33,23,36],legL:[23,36,27,39,20.5,41.5],legR:[24,36,24,40,23.5,44.5]}),
    l({armR:[24,30.5,28.5,32.5,31.5,34.5],armL:[23.5,30.5,20,33.5,17,36],legL:[24,37,27.5,40.5,30.5,44.5],legR:[23,37,19.5,40.5,15.5,43.5]}),
    l({head:[0,-1],torso:[24.5,28,23.5,36],armR:[24,29.5,24.5,33,23,36],armL:[23.5,29.5,23.5,33,25,36.5],legL:[24,36,24,40,23.5,44.5],legR:[23,36,27,39,19.5,41.5]}));
  P.corre=lado(
    l({head:[1,-1],torso:[25.5,28,23.5,35],armL:[26,30,31.5,32.5,35,28],armR:[24.5,30,18.5,29,16,33],legL:[22.5,35,17.5,40.5,11,38.5],legR:[24.5,35,32,36,32.5,42.5]}),
    l({head:[1,-2],torso:[25.5,27,23.5,34],armL:[26,29,29,33,33,31],armR:[24.5,29,21,32,23,35],legL:[22.5,34,29,36,27.5,41],legR:[24.5,34,25,39,20.5,43.5]}),
    l({head:[1,-1],torso:[25.5,28,23.5,35],armR:[25,30,30.5,32.5,34,28],armL:[25,30,19,29,16.5,33],legR:[23.5,35,18.5,40.5,12,38.5],legL:[24.5,35,32,36,32.5,42.5]}),
    l({head:[1,-2],torso:[25.5,27,23.5,34],armR:[25,29,28,33,32,31],armL:[25,29,21,32,23,35],legR:[23.5,34,29,36,27.5,41],legL:[24.5,34,25,39,20.5,43.5]}));
  P.rapido=lado(l({head:[5,1],torso:[27.5,29.5,23.5,36.5],face:"sonrisa",armL:[27.5,31,20.5,29.5,13.5,28],armR:[26.5,32.5,20,33,13.5,33.5],
    legL:[22.5,36,16,39,10,36],legR:[24.5,36,31.5,37.5,35.5,41],extra:[["lineas_vel",2,17,8],["polvo",13,44]]}));
  P.despacio=lado(l({head:[0,-1],torso:[24,28,23.5,36],look:[0,1],armR:[23,30,17,29.5,11,26.5],armL:[25,30,31,30,37,27],
    legL:[23,36,22.5,40,21.5,43],legR:[24,36,32,34.5,33,40.5],pies:["punta","plano"]}));
  P.espera=frente(f({armR:[29,30,35,34,36.5,28.5],manos:["puno","alto"],legL:[21.2,37,20,40.5,19.5,44.5],legR:[26.8,37,28,40.5,28.5,44.5]}));
  P.si=frente(
    f({head:[0,1],ojos:"feliz",face:"sonrisa",armL:[19,30,16.5,35,22,37],armR:[29,30,31.5,35,26,37],detras:"LR",
      legL:[22,37,22,40.5,22,44.5],legR:[26,37,26,40.5,26,44.5],extra:[["ticks_v",8]]}),
    f({face:"sonrisa",armL:[19,30,16.5,35,22,37],armR:[29,30,31.5,35,26,37],detras:"LR",legL:[22,37,22,40.5,22,44.5],legR:[26,37,26,40.5,26,44.5]}));
  P.no=frente(
    f({giro:-1,face:"ceno",armL:[19,30,13,33.5,10,38],armR:[29,30,35,33.5,38,38],legL:[21.2,37,19.5,40.5,18.5,44.5],legR:[26.8,37,28.5,40.5,29.5,44.5],extra:[["ticks_h",19]]}),
    f({face:"ceno",armL:[19,30,13,33.5,10,38],armR:[29,30,35,33.5,38,38],legL:[21.2,37,19.5,40.5,18.5,44.5],legR:[26.8,37,28.5,40.5,29.5,44.5],extra:[["ticks_h",19]]}),
    f({giro:1,face:"ceno",armL:[19,30,13,33.5,10,38],armR:[29,30,35,33.5,38,38],legL:[21.2,37,19.5,40.5,18.5,44.5],legR:[26.8,37,28.5,40.5,29.5,44.5],extra:[["ticks_h",19]]}));
  P.da=lado(l({head:[-3,0],torso:[21.5,29,21,37],face:"sonrisa",armL:[22,29.5,28,29.5,35,29],armR:[21,31.5,27,33.5,34,33],
    legL:[21.5,37,23.5,40.5,26,44.5],legR:[20.5,37,18.5,40.5,17,44.5],manos:["puno","puno"],extra:[["caja",34,26,9,8]]}));
  P.coge=lado(l({head:[8,8],torso:[30,35,19,37],look:[0,1],armL:[28,34,22,30,16,27],armR:[29,36,32,40,34,42.5],
    legL:[18,37,21,41,19,44.5],legR:[20,38,26,40.5,24,44.5],manos:["puno","palma_abajo"],extra:[["pelota",39,43,3.6]]}));
  P.dame=frente(f({head:[0,1],torso:[24,30,24,37],face:"sonrisa",armL:[19,31,12.5,36,18,37],armR:[29,31,35.5,36,30,37],manos:["puno","puno"],
    legL:[21,37,19,40.5,18,44.5],legR:[27,37,29,40.5,30,44.5],extra:[["manos_dar",24,37]]}));
  P.come=frente(f({face:"abierta",armR:[29,30,36,30.5,33,25.5],armL:[19,30,16,34,16,37.5],extra:[["pan",30,24]]}));
  P.bebe=frente(f({head:[0,-1],tilt:-1,ojos:"cerrados",armR:[29,30,37,29,34,24.5],armL:[19,30,12,33.5,18,36.5],extra:[["taza_inclinada",24,24]]}));
  P.sienta=frente(f({head:[0,0],torso:[24,29,24,36],face:"sonrisa",armL:[19,30,14,33.5,17,37.5],armR:[29,30,34,33.5,31,37.5],
    legL:[21,37,17,38.5,18,44.5],legR:[27,37,31,38.5,30,44.5],manos:["ancha","ancha"],delante:1,sentado:1,extra:[["banco",8,39,32,8]]}));
  P.senala=lado(l({head:[-4,0],torso:[20.5,29,20,37],armR:[21,30.5,28,30.5,36,30],armL:[20,30.5,18,34,19,37],
    legL:[20.5,37,22,40.5,23,44.5],legR:[19.5,37,18,40.5,17,44.5],manos:["puno","dedo"]}));
  P.hola=frente(f({face:"sonrisa",tilt:-1,armR:[29,30,36,28,37.5,20],manos:["puno","palma"],extra:[["ticks_ola",40,15,1]]}));
  P.mira=lado(l({head:[1,1],torso:[25,30,20,37],armR:[24.5,31.5,38,27,35,17.5],armL:[23,31,18,34,15,36.5],
    legL:[19.5,37,17.5,40.5,16,44.5],legR:[20.5,37,24,40.5,25,44.5],manos:["puno","plana"]}));
  P.escucha=frente(f({head:[-3,1],tilt:2,look:[1,-1],torso:[22,29,22,37],armL:[17,30,14.5,33.5,15,37],armR:[27,30,34,32,31.5,22],
    legL:[19.2,37,19,40.5,19,44.5],legR:[24.8,37,25,40.5,25,44.5],manos:["puno","oreja"],extra:[["ondas",38,21]]}));
  P.salta=frente(f({head:[0,-6],torso:[24,23,24,30],face:"sonrisa",armL:[19,24,13,20,8.5,12],armR:[29,24,35,20,39.5,12],
    legL:[21,30,14.5,30.5,17,35.5],legR:[27,30,33.5,30.5,31,35.5],manos:["palma","palma"],delante:1,extra:[["impulso",24,40]]}));
  P.baila=frente(f({head:[-3,0],tilt:-2,face:"sonrisa",torso:[21.5,29,19.5,37],armR:[26.5,30,34,26,34,15],armL:[16.5,30,9,33,15,36.5],
    legL:[17,37,17.5,40.5,18,44.5],legR:[22.5,37,30,39,38,39.5],pies:["plano","punta"]}));
  P.canta=frente(f({head:[0,-1],look:[0,-1],face:"bostezo",ojos:"feliz",armL:[19,30,12,30,7,25],armR:[29,30,33,35,25.5,33],
    manos:["cuenco","ancha"],extra:[["nota",38,11]]}));
  P.duerme=lado(l({head:[-11,15],rot:-90,ojos:"cerrados",torso:[20,40,29,41.5],armL:[22,40,23,43,18,44],armR:[22,39.5,27,42,21,42],
    legL:[29,41,36,37.5,40,43],legR:[29,42,37,40,42,44],extra:[["almohada",12,43.5,9.5,3.5]]}));
  P.despierta=frente(f({head:[0,7],torso:[24,36,24,42],face:"bostezo",armL:[19,37,11,32,10.5,21],armR:[29,37,37,32,37.5,21],
    legL:[20.5,42.5,15,43,12.5,45],legR:[27.5,42.5,33,43,35.5,45],manos:["palma","palma"],delante:1,sentado:2}));
  P.levanta=lado(l({head:[0,-2],torso:[23.5,27,23,35],armL:[23,28.5,18.5,30.5,14,29.5],armR:[24,28.5,29,31,33.5,29.5],
    legL:[22,35.5,18.8,37.5,15.5,39.5],legR:[24,35.5,28,39.5,29.5,44.5],manos:["plana","plana"],extra:[["colchon",2,42,22,5],["almohada",7.5,41.5,5,2.8]]}));
  P.sube=lado(l({head:[-1,-1],torso:[23.5,28,21,36],armL:[23.5,29.5,29.5,30,35.5,26],armR:[23,30.5,27.5,34,33.5,31.5],
    legL:[20.5,36,19,40,17,44.5],legR:[22,36,30,33.5,31,37.5],extra:[["escalon",27,39,18,8]]}));
  P.baja=lado(l({head:[-2,-5],torso:[23,24,20.5,32],look:[0,1],armL:[22.5,25.5,16.5,27,10.5,25],armR:[22,27,16.5,31,10,32],
    legL:[20,32,25,34,18,37.5],legR:[22,32,28,37.5,32,43.5],pies:["plano","punta"],extra:[["escalon",3,39,20,8]]}));
  P.cansado=frente(f({head:[0,4],torso:[24,32,24,39],face:"cansado",armL:[18.5,33.5,15.5,38,15,43.5],armR:[29.5,33.5,32.5,38,33,43.5],
    legL:[21,39,19,42,19.5,45],legR:[27,39,29,42,28.5,45],extra:[["gota",35,14]]}));
  P.contento=frente(f({ojos:"feliz",face:"risa",armL:[19,30,12,32.5,12,22],armR:[29,30,36,32.5,36,22],manos:["fuerte","fuerte"],
    legL:[21.2,37,19.5,40.5,19,44.5],legR:[26.8,37,28.5,40.5,29,44.5],extra:[["brillo",7,11],["brillo",41,11]]}));
  P.triste=frente(f({head:[0,5],torso:[24,32,24,38],face:"triste",look:[0,1],armL:[19.5,33,18,38,23,41],armR:[28.5,33,30,38,25,41],
    legL:[22,38,22.5,41,21.5,44.5],legR:[26,38,25.5,41,26.5,44.5],extra:[["gota",19,28]]}));
  P.hambre=frente(f({face:"abierta",look:[0,-1],armL:[19,30,11.5,33,20,35.5],armR:[29,30,36.5,33,28,35.5],manos:["ancha","ancha"],
    legL:[21.2,37,20,40.5,20,44.5],legR:[26.8,37,28,40.5,28,44.5],extra:[["rugido",5,38],["rugido",35,38]]}));
  P.sed=frente(f({head:[0,1],tilt:2,face:"lengua",look:[0,1],torso:[24,31,24,38],armR:[29,32,35,35,27,30.5],armL:[19,32,17,37,17,42],
    legL:[21.2,38,20.5,41,20.5,44.5],legR:[26.8,38,27.5,41,27.5,44.5],manos:["puno","ancha"],extra:[["gota",37,13]]}));
  P.lleno=lado(l({head:[-7,-1],ojos:"cerrados",torso:[17,28,21.5,37],armL:[18,30,24,28.5,30,29],armR:[16.5,30.5,15.5,37.5,27,40],
    legL:[20.5,38,20,41,18.5,44.5],legR:[22.5,38,24.5,41,25,44.5],manos:["puno","cuenco"],extra:[["panza",27.5,34,9.5,6.5],["mano_lejos",30,28.8]]}));
  P.frio=frente(f({head:[0,2],torso:[24,31,24,38],face:"frio",armL:[19.5,32,17,37,29,33.5],armR:[28.5,32,31,38,19,35.5],
    legL:[22,38,23,41,20,44.5],legR:[26,38,25,41,28,44.5],extra:[["temblor",11,28],["temblor",36,28],["temblor",13,14],["temblor",34,14]]}));
  P.lee=frente(f({head:[0,2],look:[0,1],torso:[24,30,24,37],armL:[19,31,15.5,38,14,35],armR:[29,31,32.5,38,34,35],
    legL:[22.5,37,22.5,40.5,22.5,44.5],legR:[25.5,37,25.5,40.5,25.5,44.5],extra:[["libro",24,29]]}));
  P.escribe=lado(l({head:[2,4],torso:[26,33,21,39],look:[0,1],armL:[26,34,28,39,35,38.5],armR:[24.5,34.5,25,40,31.5,33.5],
    legL:[20.5,39,27,40,24,44.5],legR:[21,39.5,28,41.5,27,45],extra:[["papel",34,28,10,11],["lapiz",31,34,37,30]]}));
  P.lava=frente(f({head:[0,1],look:[0,1],face:"sonrisa",armL:[19,31,14,36,22.5,36.5],armR:[29,31,34,36,25.5,36.5],
    manos:["puno","puno"],extra:[["burbujas",11,39,3.5,36,30,3,39,41,2.8]]}));
  P.habla=frente(
    f({face:"abierta",armR:[29,30,34,35,40,31.5],manos:["puno","cuenco"],extra:[["trazos",33,19,1]]}),
    f({face:"normal",armR:[29,30,34,35,39.5,33],manos:["puno","cuenco"]}));
  P.ven=lado(l({head:[3,1],torso:[26,29.5,23,37],face:"sonrisa",armL:[25.5,31,21,34,19.5,37.5],armR:[26.5,31,33,34.5,39.5,31],
    legL:[22.5,37,20.5,40.5,18.5,44.5],legR:[23.5,37,26,40.5,27,44.5],manos:["puno","llama"],extra:[["vuelve",33,36]]}));
  P.vamos=lado(l({head:[2,0],torso:[26,29,23,37],face:"sonrisa",armR:[26,30,32,26.5,37.5,20],armL:[25,30.5,19,32,14,35.5],
    legL:[22,37,17,40,12,43],legR:[24,37,31,39,33,44.5],manos:["puno","dedo"]}));
  P.cuidado=frente(f({head:[0,-1],face:"asombro",armL:[19,29,9.5,29,9,19],armR:[29,29,38.5,29,39,19],manos:["alto","alto"],
    legL:[21.2,37,18,40.5,15.5,44.5],legR:[26.8,37,30,40.5,32.5,44.5],extra:[["alarma",24,7]]}));
  P.tira=lado(l({head:[2,1],torso:[25,30,22,37],armR:[22.5,30.5,14.5,26,13,16],armL:[26,31,32,32,38,29],detras:"R",
    legL:[21,37,16.5,40.5,13,44],legR:[23,37,30,39.5,32,44.5],extra:[["pelota",11,12,3.6]]}));
  P.recibe=frente(f({head:[-5,2],look:[1,-1],face:"asombro",torso:[19,31,19,38],armL:[15,31.5,22,36.5,29.5,31],armR:[23,31.5,32,32.5,37.5,26],
    legL:[16,38,14,41,13,44.5],legR:[22,38,25,41,26,44.5],manos:["cuenco","cuenco"],extra:[["pelota",36,17.5,4.2],["caida",40,12]]}));
  P.pone=lado(l({head:[5,6],torso:[28,34,19,38],look:[0,1],armL:[27,34,31,36,35,37],armR:[27,36,30,39,34,39],
    abraza:1,legL:[18,38,25,40,21,44.5],legR:[19,39,27,42,23,45],extra:[["caja",34,33,11,9],["arcos",42,21,1],["arcos",42,26,1]]}));
  P.quita=lado(l({head:[-7,1],tilt:-1,torso:[18,30,23,37],face:"sonrisa",armL:[19,31,25,33,30,31],armR:[18,32,22,36,28,34],
    legL:[22.5,37,29,40,32,44.5],legR:[23.5,37,32,38.5,37,44],extra:[["tela",28,30,45,38]]}));
  P.aguanta=frente(f({abraza:1,head:[0,0],ojos:"cerrados",face:"ceno",armL:[19,30,9,33,17,40],armR:[29,30,39,33,31,40],
    legL:[21,38,15,40.5,17,44.5],legR:[27,38,33,40.5,31,44.5],extra:[["caja",14,27,20,13]],manos:["ancha","ancha"]}));
  P.descansa=lado(l({head:[-8,7],tilt:-1,ojos:"feliz",face:"sonrisa",torso:[17,35.5,22.5,43],armL:[16,34,5,29,11,25],armR:[17,36,6,38,9,30],
    legL:[22,42,31,42,41.5,44.5],legR:[23,43.5,31,44,39.5,41]}));
  P.yo=frente(f({head:[0,1],armR:[29,30,36.5,37.5,30.5,33.5],manos:["puno","al_pecho"]}));
  P.tu=frente(f({head:[-3,1],torso:[21,30,21,37],armL:[16,31,13.5,34,13,37.5],armR:[26,31,31.5,34.5,35.5,29.5],
    legL:[18.2,37,18,40.5,18,44.5],legR:[23.8,37,24,40.5,24,44.5],manos:["puno","hacia_ti"],extra:[["rafaga",35,29]]}));
  P.gracias=frente(f({head:[0,5],inclina:1,torso:[24,32,24,39],ojos:"feliz",armL:[18.5,33.5,17,38,16,43],armR:[29,33.5,34.5,38,26.5,35.5],
    legL:[22,39,22,41.5,22,44.5],legR:[26,39,26,41.5,26,44.5],manos:["puno","plana"]}));
  P.por_favor=frente(f({head:[0,0],tilt:2,face:"suplica",armL:[19.5,31,17,37,23,31],armR:[28.5,31,31,37,25,31],
    legL:[22.5,37,22.5,40.5,22.5,44.5],legR:[25.5,37,25.5,40.5,25.5,44.5],manos:["junta","junta"]}));
  P.para=frente(f({armL:[19,30.5,15,35,14.5,32],armR:[29,30.5,33,35,33.5,32],manos:["alto","alto"],
    legL:[20.5,37,17,40.5,15,44.5],legR:[27.5,37,31,40.5,33,44.5],extra:[["derrape",7,44,-1],["derrape",40,44,1]]}));
  P.quieto=frente(f({ojos:"grandes",face:"labios",armL:[19,30,17.5,34,17.5,38.5],armR:[29,30,30.5,34,30.5,38.5],
    legL:[22.5,37,22.5,40.5,22.5,44.5],legR:[25.5,37,25.5,40.5,25.5,44.5],extra:[["hielo",24,26]]}));
  P.saca=lado(l({head:[-6,1],torso:[18.5,30,18,37],look:[0,1],armL:[19,31.5,23.5,36,29,34.5],armR:[18,31.5,26,33,34,29.5],
    legL:[17.5,37,16,40.5,14.5,44.5],legR:[19,37,21,40.5,22,44.5],manos:["puno","cuenco"],
    extra:[["caja_abierta",29,34,13,9],["pelota",35.5,25,3.8],["mano_lejos",29.5,34.5],["arcos",35,15,-1],["arcos",35,9,-1]]}));
  P.adelante=frente(f({head:[2,0],giro:2,face:"sonrisa",torso:[25,29,23,37],armL:[20,30,17,34,16.5,38.5],armR:[29.5,30.5,34,35,41.5,34.5],
    legL:[20.2,37,19.5,40.5,19,44.5],legR:[25.8,37,28,40.5,30,44.5],manos:["puno","ofrece"]}));
  P.momento=frente(f({face:"cejas",armR:[29,30,36.5,31.5,36,24],armL:[19,30,15,35,12,37.5],manos:["boca_abajo","dedo"]}));
  P.ya=frente(f({ojos:"guino",face:"sonrisa",armL:[19,30,12,33.5,18,36.5],armR:[29,30,35.5,36,37.5,32],manos:["puno","pulgar"]}));
  P.otra=frente(f({abraza:1,head:[0,2],face:"risa",torso:[24,30,24,37],armL:[19,31,12.5,35.5,16.5,34.5],armR:[29,31,35.5,35.5,31.5,34.5],
    manos:["ancha","ancha"],extra:[["pelota",24,34,5.2],["otra_vez",20,2]]}));
  P.nomas=frente(f({giro:-1,face:"ceno",armL:[19,30,16,38.5,33,28],armR:[29,30,32,38.5,15,28],manos:["palma","palma"],extra:[["aspa",29.5,37,19,30.5]],
    legL:[21.2,37,20.5,40.5,20,44.5],legR:[26.8,37,27.5,40.5,28,44.5]}));
  return P;
})();
const NINO_ALIAS={comer:"come",tomar:"bebe",dormir:"duerme",acuesta:"duerme",saluda:"hola",ver:"mira",ir:"vamos"};
const NINO_PALABRAS=["camina","corre","rapido","despacio","espera","si","no","da","coge","dame","come","bebe","sienta","senala","hola","mira","escucha","salta","baila","canta","duerme","despierta","levanta","sube","baja",
  "cansado","contento","triste","hambre","sed","lleno","frio","lee","escribe","lava","habla","ven","vamos","cuidado","tira","recibe","pone","quita","aguanta","descansa","yo","tu","gracias","por_favor",
  "para","quieto","saca","adelante","momento","ya","otra","nomas"];
const NINO_CAPAS=["barro","espuma","mojado","toalla"];
const NINO_CARAS=["normal","sonrisa","abierta","ojos_cerrados","ceno","triste","bostezo","lengua","asombro","cansado","agrio","rojo","suplica","frio","risa","labios","cejas"];

/* ---------- drawing helpers ---------- */
// paste layer t over b; where t covers something already drawn, a line of colour c is left round it (not within r of the point q)
function ninoPegar(b,t,c,q,r){if(c){const a=[];for(let y=0;y<b.h;y++)for(let x=0;x<b.w;x++)if(b.has(x,y)&&!t.has(x,y)&&(t.has(x-1,y)||t.has(x+1,y)||t.has(x,y-1)||t.has(x,y+1))){
      if(q&&(x+.5-q[0])*(x+.5-q[0])+(y+.5-q[1])*(y+.5-q[1])<r*r)continue;a.push(x,y);}
    for(let i=0;i<a.length;i+=2)b.px(a[i],a[i+1],c);}
  for(let i=0;i<t.d.length;i+=4)if(t.d[i+3]){b.d[i]=t.d[i];b.d[i+1]=t.d[i+1];b.d[i+2]=t.d[i+2];b.d[i+3]=255;}}
const ninoCapa=()=>new Buf(NINO.W,NINO.H);
const ninoTrazo=(b,x0,y0,x1,y1,c)=>{b.line(x0,y0,x1,y1,c);b.line(x0+1,y0,x1+1,y1,c);};   // a mark 2 px wide, so its outline stays clean
const ninoPuntos=(b,pts,c)=>{for(let i=0;i<pts.length;i+=2)b.px(pts[i],pts[i+1],c);};

/* ---------- hands. (x,y) is the hand; (ux,uy) the way the forearm points; lado -1 left, 1 right ---------- */
function ninoPuno(b,tipo,x,y,ux,uy,lado,S){const X=Math.round(x),Y=Math.round(y),m=S[S.length-2];
  if(tipo==="palma"||tipo.indexOf("dedos")===0){const n=tipo==="palma"?5:+tipo.slice(5),largo=tipo==="palma"?3:5;
    b.ell(X+.5,Y+1,3.6,2.6,S);for(let i=0;i<4;i++){const fx=lado>0?X-3+i*2:X+3-i*2;if(i<n)b.rect(fx,Y-largo,1,largo+1,S[S.length-1]);else b.px(fx,Y,S[1]);}
    if(n>=5){b.px(X-lado*4,Y+1,m);b.px(X-lado*5,Y,m);b.px(X-lado*5,Y-1,m);}}
  else if(tipo==="alto"){b.ell(X+.5,Y+.8,4.2,3.6,S);for(let i=0;i<4;i++)b.rect(X-4+i*2+(i>1?1:0),Y-5+(i===0||i===3?1:0),i===1||i===2?2:1,5,S[S.length-1]);b.rect(X+1,Y-5,1,5,S[1]);b.px(X-lado*5,Y+1,m);b.px(X-lado*5,Y,m);b.px(X-lado*6,Y-1,m);}
  else if(tipo==="dedo"){b.ell(x,y,2.3,2.3,S);b.cap(x+ux,y+uy-.6,x+ux*5.5,y+uy*5.5-.6,.9,[m]);}
  else if(tipo==="cuenco"){b.ell(x,y+.6,3.6,2.2,S);b.rect(X-2,Y-1,5,1,S[1]);b.px(X-3,Y-2,m);b.px(X+3,Y-2,m);}
  else if(tipo==="plana"){b.ell(x,y,4.4,1.5,S);b.rect(X-2,Y+1,6,1,S[1]);}
  else if(tipo==="palma_abajo"){b.ell(x,y,2.4,2.2,S);b.px(X-1,Y+2,m);b.px(X+1,Y+2,m);b.px(X+3,Y+1,m);}
  else if(tipo==="oreja"){b.ell(x,y,2.4,3.4,S);b.rect(X-2,Y-1,1,3,S[0]);b.px(X-1,Y-4,m);}
  else if(tipo==="ancha"){b.ell(x,y,2.9,2.3,S);b.px(X-1,Y+1,S[1]);b.px(X+1,Y+1,S[1]);}
  else if(tipo==="junta"){b.cap(x,y-3,x,y+1,1.7,S);b.rect(X,Y-3,1,5,S[0]);}
  else if(tipo==="llama"){b.ell(x,y+.8,3.8,1.8,S);b.rect(X-2,Y,4,1,S[4]);b.cap(x+3,y,x+3.4,y-2.6,1.1,[m]);b.cap(x+3.4,y-2.6,x+1,y-3.4,1,[m]);}   // palm up, the fingers curled back towards him
  else if(tipo==="hacia_ti"){b.ell(x,y,3,3,[S[1],S[2],S[2]]);b.rect(X-1,Y-1,2,2,S[4]);b.rect(X-2,Y+1,1,2,S[0]);b.rect(X+1,Y+1,1,2,S[0]);}                               // a hand coming at us: bigger, the fingertip a light dot in its middle
  else if(tipo==="al_pecho"){b.ell(x,y+.5,2.3,2.4,S);b.rect(X-7,Y-1,6,2,S[S.length-1]);b.rect(X-7,Y,2,1,m);b.px(X-1,Y+1,S[0]);b.px(X+1,Y+1,S[0]);}   // the index finger, straight onto the middle of his chest
  else if(tipo==="fuerte"){b.ell(x,y,3,2.9,S);b.rect(X-2,Y-2,1,2,S[1]);b.rect(X,Y-2,1,2,S[1]);b.rect(X-(lado>0?2:1),Y+1,3,1,S[0]);}   // a closed fist: knuckles and the thumb across
  else if(tipo==="pulgar"){b.ell(x,y,3,2.9,S);b.rect(X-2,Y-6,2,3,S[3]);b.rect(X-2,Y-3,2,1,S[3]);b.rect(X-1,Y-1,4,1,S[0]);b.rect(X-1,Y+1,4,1,S[0]);}   // thumb up: a 2 x 3 thumb above a closed fist, the curled fingers across
  else if(tipo==="ofrece"){b.ell(x,y+.8,4.2,1.9,S);b.rect(X-3,Y,6,1,S[S.length-1]);b.rect(X-lado*3-1,Y-2,2,2,m);}   // a flat open palm, up: light on top, the thumb standing at the wrist
  else if(tipo==="boca_abajo"){b.ell(x,y,4.6,1.6,S);b.rect(X-2,Y-1,5,1,m);b.rect(X+lado*5,Y,1,2,S[1]);}   // a flat hand, palm down: knuckles on top, the fingertips dipped
  else b.ell(x,y,2.1,2.1,S);}

/* ---------- limbs ---------- */
function ninoBrazo(b,a,tipo,lado,lejos,mojado){const R=mojado?[NINO_CAMISA[0],NINO_CAMISA[1],NINO_CAMISA[1],NINO_CAMISA[2]]:lejos?NINO_CAMISA.slice(0,3):NINO_CAMISA.slice(1),S=lejos?NINO_PIEL.slice(0,3).concat([NINO_PIEL[2]]):NINO_PIEL;
  const t=ninoCapa(),sx=a[0],sy=a[1],ex=a[2],ey=a[3],hx=a[4],hy=a[5],d=Math.hypot(hx-ex,hy-ey)||1;
  t.cap(ex,ey,hx,hy,1.6,S);t.cap(sx,sy,ex,ey,1.9,R);
  ninoPuno(t,tipo,hx,hy,(hx-ex)/d,(hy-ey)/d,lado,S);ninoPegar(b,t,NINO_RAYA,[sx,sy],3);}
function ninoPierna(b,p,tipo,lado,vista,lejos){const S=lejos?NINO_PIEL.slice(0,3):NINO_PIEL.slice(0,4),A=lejos?NINO_PANTALON.slice(0,2):NINO_PANTALON.slice(1,4),Z=lejos?RP.red[0]:NINO_ZAPATO;
  const t=ninoCapa(),hx=p[0],hy=p[1],kx=p[2],ky=p[3],fx=p[4],fy=p[5];
  t.cap(hx,hy,kx,ky,1.9,S);t.cap(kx,ky,fx,fy,1.9,S);t.cap(hx,hy,hx+(kx-hx)*.55,hy+(ky-hy)*.55,2.3,A);
  const X=Math.round(fx),Y=Math.round(fy);
  if(tipo==="punta"){t.ell(fx+(vista==="lado"?.8:0),fy+.3,1.9,2.4,[Z]);t.px(X+(vista==="lado"?1:0),Y+2,NINO_BLANCO);}
  else if(vista==="lado"){t.ell(fx+1.2,fy+.6,3.2,1.8,[Z]);t.px(X+3,Y,NINO_BLANCO);}
  else{t.ell(fx+lado*.6,fy+.5,3.1,1.8,[Z]);t.px(lado<0?X-2:X+1,Y+1,NINO_BLANCO);}
  ninoPegar(b,t,NINO_RAYA,[hx,hy],2.6);}

/* ---------- the face. g = shift aside, (ex,ey) = where the eyes look ---------- */
function ninoRostro(b,expr,ojos,g,ex,ey){const L=21+g,R=26+g,Y=20,ojo=(x)=>b.px(x+ex,Y+ey,NINO_TINTA);
  const o=ojos||({ojos_cerrados:"feliz",bostezo:"cerrados",asombro:"grandes",suplica:"grandes",cansado:"medio",agrio:"apretados",rojo:"grandes",frio:"apretados"})[expr]||"puntos";
  if(o==="cerrados"){b.rect(L-1,Y,3,1,NINO_TINTA);b.rect(R-1,Y,3,1,NINO_TINTA);}
  else if(o==="feliz"){b.rect(L-1,Y-1,3,1,NINO_TINTA);b.rect(R-1,Y-1,3,1,NINO_TINTA);ninoPuntos(b,[L-2,Y,R+2,Y],NINO_TINTA);b.px(L-1,Y,NINO_PIEL[3]);b.px(R+1,Y,NINO_PIEL[3]);}
  else if(o==="grandes"){b.rect(L-1,Y-1,3,3,"#FFFFFF");b.rect(R-1,Y-1,3,3,"#FFFFFF");b.rect(L+(ex>0?1:0),Y+(ey<0?-1:0),expr==="suplica"?2:1,2,NINO_TINTA);b.rect(R-(expr==="suplica"?1:0)+(ex>0?1:0),Y+(ey<0?-1:0),expr==="suplica"?2:1,2,NINO_TINTA);}
  else if(o==="medio"){b.rect(L-1,Y-1,3,1,NINO_PIEL[0]);b.rect(R-1,Y-1,3,1,NINO_PIEL[0]);b.rect(L-1,Y,3,1,NINO_PIEL[0]);b.rect(R-1,Y,3,1,NINO_PIEL[0]);b.rect(L,Y+1,2,1,NINO_TINTA);b.rect(R-1,Y+1,2,1,NINO_TINTA);}
  else if(o==="apretados"){ninoPuntos(b,[L-1,Y-1,L,Y,L+1,Y,L-1,Y+1,R+1,Y-1,R,Y,R-1,Y,R+1,Y+1],NINO_TINTA);}
  else if(o==="guino"){ninoPuntos(b,[L-2,Y,L-1,Y-1,L,Y-1,L+1,Y-1,L+2,Y],NINO_TINTA);b.rect(R+ex,Y-1+ey,1,2,NINO_TINTA);}   // a wink: one eye shut, one open
  else{ojo(L);ojo(R);}
  b.px(20+g,22,NINO_MEJILLA);b.px(27+g,22,NINO_MEJILLA);
  const sonrie=()=>{b.rect(22+g,24,4,1,NINO_BOCA);b.px(21+g,23,NINO_BOCA);b.px(26+g,23,NINO_BOCA);};
  const mohin=()=>{b.rect(22+g,24,4,1,NINO_BOCA);b.px(21+g,25,NINO_BOCA);b.px(26+g,25,NINO_BOCA);};
  if(expr==="abierta")b.rect(23+g,24,3,2,NINO_DENTRO);
  else if(expr==="sonrisa"){b.px(21+g,23,NINO_BOCA);b.px(26+g,23,NINO_BOCA);b.rect(22+g,23,4,1,"#FFFFFF");b.rect(22+g,24,4,1,NINO_DENTRO);b.rect(23+g,25,2,1,NINO_DENTRO);b.px(21+g,24,NINO_BOCA);b.px(26+g,24,NINO_BOCA);}
  else if(expr==="ceno"){ninoPuntos(b,[L-1,17,L,18,L+1,18,L+2,19,R+1,17,R,18,R-1,18,R-2,19],NINO_TINTA);mohin();}
  else if(expr==="triste"){ninoPuntos(b,[L-1,19,L,18,L+1,18,L+2,17,R+1,19,R,18,R-1,18,R-2,17],NINO_TINTA);mohin();}
  else if(expr==="bostezo"){b.rect(22+g,23,4,3,NINO_DENTRO);b.rect(23+g,22,2,1,NINO_DENTRO);b.rect(23+g,26,2,1,NINO_DENTRO);b.rect(23+g,25,2,1,NINO_LENGUA);}
  else if(expr==="lengua"){b.rect(22+g,23,5,1,NINO_DENTRO);b.rect(22+g,24,5,4,NINO_DENTRO);b.rect(23+g,24,3,3,NINO_LENGUA);b.rect(24+g,24,1,2,"#B83A58");}
  else if(expr==="asombro"){b.rect(23+g,23,2,3,NINO_DENTRO);}
  else if(expr==="cansado"){b.rect(23+g,24,3,1,NINO_BOCA);b.px(22+g,25,NINO_BOCA);}
  else if(expr==="agrio"){b.rect(23+g,23,2,2,NINO_DENTRO);ninoPuntos(b,[22+g,25,25+g,25,22+g,22,25+g,22],NINO_BOCA);}
  else if(expr==="rojo"){b.rect(22+g,23,4,3,NINO_DENTRO);b.rect(23+g,25,2,1,NINO_LENGUA);b.rect(20+g,22,2,1,RP.red[2]);b.rect(26+g,22,2,1,RP.red[2]);}
  else if(expr==="frio"){b.rect(22+g,23,4,2,"#FFFFFF");b.rect(22+g,25,4,1,NINO_BOCA);b.px(23+g,24,NINO_BOCA);b.px(25+g,23,NINO_BOCA);}
  else if(expr==="suplica"){b.rect(23+g,24,2,1,NINO_BOCA);b.px(22+g,23,NINO_BOCA);}
  else if(expr==="labios"){b.rect(22+g,24,4,1,NINO_BOCA);}
  else if(expr==="cejas"){b.rect(L-1,16,8,4,NINO_PIEL[3]);ninoPuntos(b,[L-1,18,L,17,L+1,17,R,17,R+1,17,R+2,18],NINO_TINTA);b.rect(23+g,24,2,1,NINO_BOCA);}   // the curls drawn back to show the raised brows
  else if(expr==="risa"){b.px(20+g,23,NINO_BOCA);b.px(27+g,23,NINO_BOCA);b.rect(21+g,23,6,1,"#FFFFFF");b.rect(21+g,24,6,1,NINO_DENTRO);b.rect(22+g,25,4,1,NINO_DENTRO);b.rect(23+g,25,2,1,NINO_LENGUA);b.rect(23+g,26,2,1,NINO_DENTRO);}
  else sonrie();}
// the same face in profile: one eye
function ninoPerfil(b,expr,ojos,ex,ey){const x=28,o=ojos||({ojos_cerrados:"feliz",bostezo:"cerrados",asombro:"grandes",cansado:"cerrados"})[expr]||"puntos";
  if(o==="cerrados")b.rect(x-1,20,3,1,NINO_TINTA);else if(o==="feliz")ninoPuntos(b,[x-1,20,x,19,x+1,20],NINO_TINTA);
  else if(o==="grandes"){b.rect(x-1,19,3,3,"#FFFFFF");b.rect(x,19+(ey>0?1:0),1,2,NINO_TINTA);}else b.rect(x+ex,20+ey,1,2,NINO_TINTA);
  b.px(26,22,NINO_MEJILLA);
  if(expr==="abierta"||expr==="bostezo"||expr==="asombro")b.rect(28,23,2,3,NINO_DENTRO);
  else if(expr==="sonrisa"){b.px(27,23,NINO_BOCA);b.rect(28,24,3,1,"#FFFFFF");b.rect(28,25,2,1,NINO_DENTRO);}
  else{b.rect(28,24,2,1,NINO_BOCA);b.px(27,23,NINO_BOCA);}}

/* ---------- the head, drawn on its own at its standing place (face centre 24, 20.4) ---------- */
const NINO_RIZOS={frente:[[18.4,16.6,2.4],[20.1,13.5,2.3],[24,13.3,2.4],[27.9,13.5,2.3],[29.6,16.6,2.4]],
  lado:[[18.4,20.4,2.3],[17.9,17,2.5],[19.6,14.1,2.4],[23.7,13.3,2.4],[27.7,14.2,2.2]],
  espalda:[[18.4,16.6,2.4],[20.1,13.5,2.3],[24,13.3,2.4],[27.9,13.5,2.3],[29.6,16.6,2.4],[19.2,21.8,2.5],[22.6,23,2.5],[26,23,2.5],[29,21.6,2.4]]};
function ninoCabeza(vista,fr,expr,ojos){const t=ninoCapa(),P=NINO_PELO,rojo=expr==="rojo",S=rojo?NINO_ROJO:NINO_PIEL;
  const rizos=()=>{for(const r of NINO_RIZOS[vista]){const c=ninoCapa();c.ell(r[0],r[1],r[2],r[2],P);ninoPegar(t,c,P[0],[24,17],5.2);}};
  if(vista==="espalda"){t.ell(17.8,21.4,1.5,2,NINO_PIEL.slice(1,4));t.ell(30.2,21.4,1.5,2,NINO_PIEL.slice(1,4));t.ell(24,18.8,6.8,6.6,P);rizos();}
  else if(vista==="lado"){t.ell(22.4,17.6,6.2,5.8,P);t.ell(24.8,20.4,5.8,6.4,S);t.px(31,21,S[3]);t.px(31,22,S[2]);t.ell(23.2,15.4,6.2,2.6,P);t.ell(21,18.6,3.4,4.4,P);rizos();
    t.ell(22.8,21.4,1.4,1.7,[S[1]]);t.px(22,21,S[3]);ninoPerfil(t,expr,ojos,fr.look[0],fr.look[1]);}
  else{const k=fr.inclina||0;t.ell(24,17,6.9,5,P);t.ell(24,20.4,6,6.4,S);t.ell(24,15.2+k,6.2+k*.4,2.2+k,P);rizos();   // bowed: more crown, the face k px lower in the head
    const r=ninoCapa();ninoRostro(r,expr,ojos,fr.giro,fr.look[0],fr.look[1]);
    for(let y=0;y+k<r.h;y++)for(let x=0;x<r.w;x++)if(r.has(x,y)){const i=(y*r.w+x)*4,j=((y+k)*t.w+x)*4;t.d[j]=r.d[i];t.d[j+1]=r.d[i+1];t.d[j+2]=r.d[i+2];t.d[j+3]=255;}}
  return t;}
// move the head to its place; tilt leans the hair aside, rot -90 lays it down with the hair to the left
function ninoColoca(t,fr){const u=ninoCapa(),dx=fr.head[0],dy=fr.head[1];
  for(let y=0;y<u.h;y++)for(let x=0;x<u.w;x++){let sx,sy;
    if(fr.rot===-90){const ax=x-dx+.5-24,ay=y-dy+.5-20;sx=Math.floor(24-ay);sy=Math.floor(20+ax);}
    else{sy=y-dy;sx=x-dx-Math.floor(fr.tilt*(26-sy)/12+.5);}
    if(!t.has(sx,sy))continue;const i=(sy*t.w+sx)*4,j=(y*u.w+x)*4;u.d[j]=t.d[i];u.d[j+1]=t.d[i+1];u.d[j+2]=t.d[i+2];u.d[j+3]=255;}
  return u;}

/* ---------- things and marks, drawn by name. Pixels only: never a letter or a word ---------- */
const NINO_FONDO={almohada:1,escalon:1,banco:1,colchon:1};
function ninoCosa(b,e){const n=e[0],x=e[1],y=e[2],B="#FFFFFF",Am=RP.yel[3],Az="#7CC0FF",W=RP.wood;
  if(n==="libro"){b.rect(x-10,y+1,20,10,RP.blue[0]);b.rect(x-9,y,8,9,"#FBF0D2");b.rect(x+1,y,8,9,"#FFFBEA");b.rect(x-1,y+1,2,10,RP.blue[2]);
    for(let j=2;j<8;j+=2){b.rect(x-7,y+j,5,1,"#B89A6A");b.rect(x+2,y+j,5,1,"#B89A6A");}}
  else if(n==="taza"){const k=e[3]||0;for(let j=0;j<7;j++){const s=k?Math.floor(j*.6):0;b.rect(x+s,y+j,6,1,j===0?RP.red[1]:j<3?RP.red[3]:"#F2F2F8");}b.px(x+(k?9:6),y+3,RP.red[2]);b.px(x+(k?10:7),y+4,RP.red[2]);b.px(x+(k?9:6),y+5,RP.red[2]);}
  else if(n==="pan"){b.ell(x+1,y+.5,4.4,2.8,RP.orng.slice(1));b.px(x-1,y-1,RP.cream[3]);b.px(x+1,y-1,RP.cream[3]);b.px(x+3,y-1,RP.cream[3]);}
  else if(n==="pelota"){const r=e[3]||3.5;b.ell(x,y,r,r,RP.red);b.px(x-2,y-2,B);b.px(x-1,y-2,B);b.rect(x-2,y+1,5,1,Am);}
  else if(n==="lapiz"){b.cap(x,y,e[3],e[4],1.1,[RP.yel[2]]);b.px(x,y,NINO_TINTA);b.px(e[3],e[4],RP.red[3]);}
  else if(n==="papel"){const w=e[3],h=e[4];b.rect(x,y,w,h,"#FFFFFF");for(let j=2;j<h-2;j+=3)for(let i=2;i<w-2;i++)if((i+j)%4!==0)b.px(x+i,y+j+(i&1),"#9494A6");}
  else if(n==="caja"){const w=e[3],h=e[4],M=RP.purp;b.rect(x,y,w,h,M[2]);b.rect(x,y,w,2,M[4]);b.rect(x,y+h-2,w,2,M[1]);b.rect(x+(w>>1)-1,y,3,h,Am);b.rect(x,y+(h>>1),w,1,RP.yel[2]);b.px(x+(w>>1)-2,y-1,Am);b.px(x+(w>>1)+2,y-1,Am);}
  else if(n==="almohada"){b.ell(x,y,e[3],e[4],["#8AA8D0","#B4CCEA","#D6E6F8","#FFFFFF"]);}
  else if(n==="burbujas"){for(let i=1;i+2<e.length;i+=3){const cx=e[i],cy=e[i+1],r=e[i+2];b.ell(cx,cy,r,r,["#A2D3FF"]);if(r>2.2)b.ell(cx,cy,r-1.2,r-1.2,["#E8F6FF"]);b.px(cx-1,cy-1,B);}}
  else if(n==="nota"){b.rect(x+2,y,2,7,Am);b.rect(x+4,y+1,1,2,Am);b.px(x+5,y+3,Am);b.ell(x+1.5,y+7,2.4,1.8,[Am]);}
  else if(n==="gota"){b.px(x,y,Az);b.rect(x-1,y+1,3,2,Az);b.rect(x-1,y+3,3,1,RP.blue[2]);b.px(x-1,y+1,B);}
  else if(n==="lineas_vel"){const w=e[3];b.rect(x+1,y,w,2,B);b.rect(x,y+8,w,2,B);b.rect(x+2,y+17,w-2,2,B);}
  else if(n==="ticks_v"){[[13,x+4],[16,x],[31,x],[34,x+4]].forEach(p=>b.rect(p[0],p[1],2,4,Am));}
  else if(n==="ticks_h"){[[10,x-4,4],[8,x+1,5],[10,x+6,4]].forEach(p=>{b.rect(p[0]-3,p[1],p[2],2,Am);b.rect(51-p[0]-p[2],p[1],p[2],2,Am);});}
  else if(n==="ticks_ola"){const d=e[3]?1:-1;ninoTrazo(b,x,y,x+2*d,y-2,B);ninoTrazo(b,x+2*d,y+3,x+4*d,y+3,B);ninoTrazo(b,x,y+7,x+2*d,y+9,B);}
  else if(n==="trazos"){const d=e[3];ninoTrazo(b,x,y,x+2*d,y-2,B);ninoTrazo(b,x+2*d,y+4,x+4*d,y+4,B);ninoTrazo(b,x,y+9,x+2*d,y+11,B);}
  else if(n==="brillo"){b.rect(x,y-3,1,7,Am);b.rect(x-3,y,7,1,Am);b.rect(x-1,y-1,3,3,Am);b.px(x,y,B);}
  else if(n==="temblor"){for(let j=0;j<11;j++){const s=[0,1,2,1][j%4];b.rect(x+s,y+j,2,1,"#D0EAFF");}}
  else if(n==="polvo"){b.ell(x,y,2.3,2,[RP.stone[3]]);b.ell(x-6,y-1,1.6,1.5,[RP.stone[4]]);b.ell(x-3,y-6,1.2,1.2,[RP.stone[4]]);}
  else if(n==="escalon"){const w=e[3],h=e[4];b.rect(x,y,w,h,RP.stone[2]);b.rect(x,y,w,2,RP.stone[4]);b.rect(x,y+h-1,w,1,RP.stone[0]);for(let i=5;i<w;i+=7)b.rect(x+i,y+3,1,h-4,RP.stone[1]);}
  else if(n==="banco"){const w=e[3],h=e[4];for(const lx of [x+1,x+w-4]){b.rect(lx,y+3,3,h-3,W[2]);b.rect(lx+2,y+3,1,h-3,W[1]);}b.rect(x,y,w,3,W[3]);b.rect(x,y,w,1,W[4]);b.rect(x,y+2,w,1,W[1]);}
  else if(n==="tela"){const x1=e[3],y1=e[4];for(let i=0;i<=x1-x;i++){const t=i/(x1-x),yy=y+(y1-y)*t+Math.floor(Math.sin(i*.6)*1.6+.5),h=2+Math.floor(t*5+.5);b.rect(x+i,yy,1,h,i%6<3?RP.blue[3]:RP.blue[2]);}}
  else if(n==="ondas"){b.rect(x,y-1,1,4,B);b.rect(x+1,y-3,1,2,B);b.rect(x+1,y+3,1,2,B);b.rect(x+5,y-3,1,8,B);b.rect(x+6,y-5,1,2,B);b.rect(x+7,y-6,1,1,B);b.rect(x+6,y+5,1,2,B);b.rect(x+7,y+7,1,1,B);}
  else if(n==="rugido"){for(let i=0;i<8;i++){const s=[0,1,2,2,1,0,0,1][i];b.rect(x+i,y-s,1,2,B);}}
  else if(n==="correa"){b.line(x,y,e[3],e[4],W[3]);}
  else if(n==="impulso"){[[-8,0,5],[0,0,6],[8,0,5]].forEach(p=>b.rect(x+p[0],y+p[1],1,p[2],B));}
  else if(n==="colchon"){const w=e[3],h=e[4],C=RP.cream;b.rect(x,y,w,h,C[2]);b.rect(x,y,w,1,C[4]);b.rect(x,y+h-1,w,1,C[0]);for(let i=3;i<w-1;i+=4)b.rect(x+i,y+1,1,h-2,RP.orng[3]);}   // a flat mattress on the ground
  else if(n==="vuelve"){const p=[x+10,y-1,x+9,y+2,x+6,y+4,x,y+3];for(let i=0;i+3<p.length;i+=2)ninoTrazo(b,p[i],p[i+1],p[i+2],p[i+3],B);
    ninoTrazo(b,x,y+3,x+2,y+1,B);ninoTrazo(b,x,y+3,x+2,y+5,B);}   // an arrow curving from the hand back to his body
  else if(n==="mano_lejos"){b.ell(x,y,2.9,2.3,NINO_PIEL.slice(0,4));b.px(x-1,y+1,NINO_PIEL[0]);b.px(x+1,y+1,NINO_PIEL[0]);}   // the far hand alone, round the front of the belly
  else if(n==="rafaga"){b.rect(x-1,y-9,2,4,B);ninoTrazo(b,x+4,y-4,x+7,y-7,B);b.rect(x+6,y-1,4,2,B);}   // three strokes bursting from a fingertip
  else if(n==="alarma"){const Y=RP.yel[3];ninoTrazo(b,x-1,y-5,x-1,y-2,Y);ninoTrazo(b,x-9,y-3,x-6,y,Y);ninoTrazo(b,x+7,y-3,x+4,y,Y);}
  else if(n==="manos_dar"){const S=NINO_PIEL;for(const d of [-1,1]){const t=ninoCapa(),cx=x+d*4.2;t.ell(cx,y,4,3,S.slice(2));t.ell(cx-d*.3,y-.3,2.5,1.5,[S[1]]);
      for(let k=-1;k<=1;k++)t.rect(Math.round(cx+k*2-.5),y+2,1,3,S[4]);t.cap(cx+d*3,y-1,cx+d*5.5,y-3.5,1,[S[3]]);ninoPegar(b,t,NINO_RAYA);}}
  else if(n==="caida"){ninoTrazo(b,x,y,x+2,y-2,B);ninoTrazo(b,x+2,y+4,x+4,y+4,B);ninoTrazo(b,x-4,y-3,x-4,y-5,B);}
  else if(n==="derrape"){const d=e[3];b.ell(x+.5,y+1,2.3,1.9,[RP.stone[3]]);b.ell(x+.5+3.5*d,y-2.5,1.8,1.7,[RP.stone[4]]);}   // two puffs thrown up by a skid, away to the side d
  else if(n==="hielo"){for(const d of [-1,1]){b.rect(x-1+d*12,y+2,2,6,B);b.rect(x-1+d*16,y+6,2,6,B);}}   // two straight lines each side: not moving
  else if(n==="caja_abierta"){const w=e[3],h=e[4],M=RP.purp;b.rect(x,y,w,h,M[2]);b.rect(x,y+h-2,w,2,M[1]);b.rect(x+(w>>1)-1,y+3,3,h-3,Am);b.rect(x,y,w,3,M[4]);b.rect(x+1,y+1,w-2,2,M[0]);}   // no lid, no bow: dark inside
  else if(n==="arcos"){const d=e[3];for(let i=-3;i<=3;i++){const s=[0,0,0,1,2][Math.abs(i)+1];b.rect(x+i,y+(d<0?s:2-s),1,2,B);}}   // a short motion arc: d -1 points up, 1 points down
  else if(n==="otra_vez"){["..###....",".#...#...","#.....#..","#...#####","#....###.","#.....#..",".#.......","..####..."]
    .forEach((r,j)=>{for(let i=0;i<r.length;i++)if(r[i]==="#")b.px(x+i,y+j,Am);});}   // "again": an open ring, a 3 px arrowhead at its open end
  else if(n==="aspa"){b.cap(x,y,e[3],e[4],2.2,[OUT]);b.cap(x,y,e[3],e[4],1.3,NINO_PIEL.slice(2));}   // the top forearm of a cross, edged so the X reads
  else if(n==="taza_inclinada"){const C={W:"#FFFFFF",a:RP.blue[2],c:RP.blue[3],d:RP.blue[0]};
    [".....ddd...","....aaadd..","...caaaadd.","WWcccaaaad.",".WWccaaaa..","..WWcaaa.d.","...WWaa.d.d","....WW..dd."].forEach((r,j)=>{for(let i=0;i<r.length;i++)if(r[i]!==".")b.px(x+i-1,y+j-4,C[r[i]]);});}}

/* ---------- overlays on a front pose ---------- */
function ninoEncima(b,capa,fr){const T=fr.torso,hx=24+fr.head[0],hy=fr.head[1];
  if(capa==="barro"){[[T[0]-3,T[1]+4,2.4],[T[2]+2,T[3]-2,2],[hx+3.5,23+hy,1.6],[fr.legL[4],fr.legL[5]-2,1.8],[fr.legR[2],fr.legR[3],1.6],[T[0]+4,T[1]+2,1.2]].forEach((m,i)=>{b.ell(m[0],m[1],m[2],m[2]*.8,[RP.wood[1]]);b.px(m[0]+m[2],m[1]-1+(i&1)*2,RP.wood[0]);b.px(m[0]-1,m[1],RP.wood[2]);});}
  else if(capa==="espuma"){const t=ninoCapa();[[hx-5,13+hy,3],[hx-1,10+hy,3.6],[hx+4,12+hy,3.2],[hx+1,14+hy,2.4]].forEach(m=>t.ell(m[0],m[1],m[2],m[2],["#B4CCEA","#D6E6F8","#F0F7FF","#FFFFFF"]));ninoPegar(b,t,"#8AA8D0");}
  else if(capa==="mojado"){[[hx-8,17+hy],[hx+8,20+hy],[T[0]-8,T[1]+5],[hx+3,22+hy]].forEach(m=>ninoCosa(b,["gota",Math.round(m[0]),Math.round(m[1])]));}
  else if(capa==="toalla"){const t=ninoCapa(),x=T[0],y=T[1],C=["#8AA8D0","#D6E6F8","#FFFFFF"];t.cap(x-6,y+1.5,x+6,y+1.5,2.4,C);t.cap(x-6,y+2,x-6.5,y+10,2.2,C);t.cap(x+6,y+2,x+6.5,y+10,2.2,C);
    for(const s of [-8,5])t.rect(Math.round(x+s),y+8,4,1,RP.red[3]);ninoPegar(b,t,NINO_RAYA);}}

/* ---------- one frame ---------- */
function ninoDibuja(pose,f,o){o=o||{};const P=NINO_POSES[pose]||NINO_POSES[NINO_ALIAS[pose]],n=P.frames.length,fr=P.frames[((f%n)+n)%n],v=P.vista,b=ninoCapa();
  const expr=o.open&&["abierta","bostezo","rojo","asombro","lengua","risa"].indexOf(fr.face)<0?"abierta":fr.face,ojos=o.blink?"cerrados":fr.ojos,mojado=o.capa==="mojado",T=fr.torso;
  const cabeza=()=>ninoPegar(b,ninoColoca(ninoCabeza(v,fr,expr,ojos),fr),NINO_RAYA);
  if(P.solo){cabeza();b.outline();return b;}
  for(const e of fr.extra)if(NINO_FONDO[e[0]])ninoCosa(b,e);
  const brazo=(k,lejos)=>ninoBrazo(b,k==="L"?fr.armL:fr.armR,fr.manos[k==="L"?0:1],k==="L"?-1:1,lejos,mojado);
  const pierna=(k,lejos)=>ninoPierna(b,k==="L"?fr.legL:fr.legR,fr.pies[k==="L"?0:1],k==="L"?-1:1,v,lejos);
  const R=mojado?[NINO_CAMISA[0],NINO_CAMISA[1],NINO_CAMISA[1],NINO_CAMISA[2]]:NINO_CAMISA,A=NINO_PANTALON.slice(1,4),lad=v==="lado";
  const cadera=()=>{const t=ninoCapa();t.ell(T[2],T[3]+(fr.sentado===2?0:1),lad?4:fr.sentado===1?6.4:5.4,fr.sentado===2||lad?2.5:2.8,A);ninoPegar(b,t,fr.sentado===1?NINO_RAYA:null);};
  const tronco=()=>{const t=ninoCapa();
    if(lad)t.cap(T[0],T[1]+3.4,T[2],T[3]-2.6,4.2,R);
    else if(Math.abs(T[0]-T[2])>2)t.cap(T[0],T[1]+4,T[2],T[3]-3,5.2,R);
    else{t.ell((T[0]+T[2])/2,(T[1]+T[3])/2+.4,5.9,(T[3]-T[1])/2+1.8,R);const bajo=Math.round(T[3]);
      for(let y=bajo+1;y<t.h;y++)for(let x=0;x<t.w;x++)t.d[(y*t.w+x)*4+3]=0;for(let x=0;x<t.w;x++)if(t.has(x,bajo))t.px(x,bajo,R[1]);}
    ninoPegar(b,t,null);
    for(const e of fr.extra)if(e[0]==="panza"){const p=ninoCapa();p.ell(e[1],e[2],e[3],e[4],R);ninoPegar(b,p,NINO_CAMISA[0]);p.px(e[1],e[2]+1,NINO_CAMISA[0]);b.rect(e[1]-1,e[2]+1,2,1,NINO_CAMISA[0]);}
    const cx=Math.round(T[0]),cy=Math.round(T[1]);b.rect(cx-(lad?1:2),cy-3,lad?3:4,3,NINO_PIEL[1]);
    if(v!=="espalda"){b.rect(cx-(lad?1:2),cy,lad?3:4,1,NINO_CAMISA[0]);b.px(cx-(lad?2:3),cy-1,NINO_CAMISA[0]);b.px(cx+(lad?2:2),cy-1,NINO_CAMISA[0]);}};
  if(lad){
    brazo("L",1);pierna("L",1);if(fr.detras.indexOf("R")>=0)brazo("R",0);
    tronco();cadera();pierna("R",0);cabeza();
    if(fr.detras.indexOf("R")<0)brazo("R",0);}
  else{
    for(const k of ["L","R"])if(fr.detras.indexOf(k)>=0)brazo(k,0);
    if(!fr.delante){pierna("L",0);pierna("R",0);}
    if(fr.sentado!==1)cadera();tronco();cabeza();
    if(fr.delante){pierna("L",0);pierna("R",0);}
    if(fr.sentado===1)cadera();
    if(fr.sentado===1)for(const p of [fr.legL,fr.legR]){const t=ninoCapa();t.ell(p[2],p[3]-.8,3.3,2.2,A);t.ell(p[2],p[3]+1.4,2.2,1.6,NINO_PIEL.slice(1,4));ninoPegar(b,t,NINO_RAYA);}
    if(!fr.abraza)for(const k of ["L","R"])if(fr.detras.indexOf(k)<0)brazo(k,0);}
  for(const e of fr.extra)if(!NINO_FONDO[e[0]]&&e[0]!=="panza"){const t=ninoCapa();ninoCosa(t,e);ninoPegar(b,t,NINO_RAYA);}
  if(fr.abraza){brazo("L",0);brazo("R",0);}                                             // his arms go round the thing he holds
  if(o.lleva){const t=ninoCapa(),a=ninoAnchors(pose,f),dos=pose==="carga",arriba=pose==="sobre_cabeza";
    const x=arriba?a.cabeza[0]:dos?(a.manoI[0]+a.manoD[0])/2:a.manoD[0]+2,y=arriba?a.cabeza[1]-4:dos?a.manoD[1]-4:a.manoD[1];
    ninoCosa(t,ninoLleva(o.lleva,Math.round(x),Math.round(y),dos||arriba));ninoPegar(b,t,NINO_RAYA);
    if(dos){ninoPuno(b,"ancha",a.manoI[0],a.manoI[1]+1,0,1,-1,NINO_PIEL);ninoPuno(b,"ancha",a.manoD[0],a.manoD[1]+1,0,1,1,NINO_PIEL);}}
  if(o.capa)ninoEncima(b,o.capa,fr);
  b.outline();return b;}
// a thing he holds, centred on (x,y); big = held with both hands or on his head
function ninoLleva(n,x,y,big){
  if(n==="caja")return big?["caja",x-7,y-3,14,8]:["caja",x-3,y-2,7,6];
  if(n==="libro")return ["libro",x,y-4];if(n==="taza")return ["taza",x-3,y-3,0];if(n==="pan")return ["pan",x-1,y];
  if(n==="papel")return ["papel",x-4,y-5,8,9];if(n==="lapiz")return ["lapiz",x-1,y+3,x+4,y-4];return ["pelota",x,y,big?5:3.4];}
function mkNino(pose,f,o){return ninoDibuja(pose,f||0,o).done();}

/* ---------- where a scene draws held things, hats, scarves, cameras and lanterns ---------- */
function ninoAnchors(pose,f){const P=NINO_POSES[pose]||NINO_POSES[NINO_ALIAS[pose]],n=P.frames.length,fr=P.frames[(((f||0)%n)+n)%n],dx=fr.head[0],dy=fr.head[1],R=Math.round;
  const cabeza=fr.rot===-90?[15+dx,20+dy]:[24+dx+Math.floor(fr.tilt*15/12+.5),11+dy],cuello=fr.rot===-90?[31+dx,20+dy]:[24+dx,27+dy];
  if(P.solo)return {manoD:cuello,manoI:cuello,cabeza,cuello};
  return {manoD:[R(fr.armR[4]),R(fr.armR[5])],manoI:[R(fr.armL[4]),R(fr.armL[5])],cabeza,cuello};}

/* ---------- the card: the same drawing, 1:1 on 56 x 56, centred, its lowest pixel on row 52 ---------- */
function ninoCaja(b){let x0=b.w,y0=b.h,x1=-1,y1=-1;for(let y=0;y<b.h;y++)for(let x=0;x<b.w;x++)if(b.has(x,y)){x0=Math.min(x0,x);y0=Math.min(y0,y);x1=Math.max(x1,x);y1=Math.max(y1,y);}return [x0,y0,x1,y1];}
function mkNinoCard(word){const w=NINO_ALIAS[word]||word,s=ninoDibuja(w,NINO_POSES[w].card||0),q=ninoCaja(s),b=new Buf(NINO.CARD,NINO.CARD);
  const dx=Math.floor((NINO.CARD-(q[2]-q[0]+1))/2)-q[0],dy=NINO.CARD_BOTTOM-q[3];
  for(let y=0;y<s.h;y++)for(let x=0;x<s.w;x++)if(s.has(x,y)){const i=(y*s.w+x)*4,X=x+dx,Y=y+dy;if(X<0||Y<0||X>=b.w||Y>=b.h)continue;const j=(Y*b.w+X)*4;b.d[j]=s.d[i];b.d[j+1]=s.d[i+1];b.d[j+2]=s.d[i+2];b.d[j+3]=255;}
  return b.done();}

/* ---------- close-ups, drawn at their own size ---------- */
function mkNinoCara(expr){const W=112,b=new Buf(W,W),S=NINO_PIEL,P=NINO_PELO,R=NINO_CAMISA,capa=()=>new Buf(W,W),pon=(fn,c)=>{const t=capa();fn(t);ninoPegar(b,t,c);};
  b.ell(56,46,38,33,P);
  b.ell(56,118,42,24,R);b.ell(56,96,19,9,[R[1]]);b.rect(45,86,22,12,S[1]);b.ell(56,96,11,4,[S[1]]);
  pon(t=>{t.ell(23,66,7,9,S);t.ell(89,66,7,9,S);},NINO_RAYA);b.ell(23,67,3,4,[S[1]]);b.ell(89,67,3,4,[S[1]]);
  pon(t=>t.ell(56,62,33,35,S),NINO_RAYA);
  b.ell(56,35,33,14,P);
  for(const r of [[26,40,13],[37,24,14],[56,19,15],[76,24,14],[87,40,13]]){pon(t=>t.ell(r[0],r[1],r[2],r[2],P),P[0]);
    for(let a=0;a<18;a++){const q=2.5+a*.2;b.rect(r[0]+Math.cos(q)*r[2]*.55,r[1]+Math.sin(q)*r[2]*.55,2,2,P[2]);}}
  const ceja=(x,k)=>{for(let i=-7;i<=7;i++)b.rect(x+i,50+Math.floor(i*i/26+.5)+k,1,2,P[1]);};
  ceja(42,0);ceja(70,0);
  const arco=(x,y,rx,h,c,g)=>{for(let i=-rx;i<=rx;i++)b.rect(x+i,y+Math.floor(h*(1-i*i/(rx*rx))+.5),1,g,c);};
  for(const x of [42,70]){
    if(expr==="ojos_cerrados")arco(x,64,6,-5,NINO_TINTA,3);
    else{pon(t=>t.ell(x,62,6,7,["#FFFFFF"]),NINO_TINTA);b.ell(x+(x<56?1:-1),63,4,5,[NINO_TINTA]);b.rect(x-1,59,2,3,"#FFFFFF");b.px(x+2,66,"#FFFFFF");}}
  b.ell(56,73,3.6,2.6,[S[1]]);b.ell(55,71.5,2.2,1.6,[S[3]]);
  for(const x of [33,79])for(let j=-4;j<=4;j++)for(let i=-6;i<=6;i++)if(i*i/36+j*j/16<=1&&bay(x+i,75+j)<.55)b.px(x+i,75+j,NINO_MEJILLA);
  if(expr==="abierta"){pon(t=>t.ell(56,85,8,7.5,[NINO_DENTRO]),NINO_BOCA);b.rect(52,79,9,2,"#FFFFFF");b.ell(56,89.5,5,2.6,[NINO_LENGUA]);}
  else if(expr==="sonrisa"){const t=capa();for(let y=80;y<=92;y++)for(let x=42;x<=70;x++){const nx=(x+.5-56)/13,ny=(y+.5-80)/11;if(nx*nx+ny*ny<=1)t.px(x,y,y<83?"#FFFFFF":NINO_DENTRO);}t.ell(56,88,6,2.4,[NINO_LENGUA]);ninoPegar(b,t,NINO_BOCA);}
  else{arco(56,82,11,5,NINO_BOCA,2);b.rect(43,80,2,3,NINO_BOCA);b.rect(68,80,2,3,NINO_BOCA);}
  return b.outline().done();}
function mkNinoMano(kind){const W=96,b=new Buf(W,W),S=NINO_PIEL,capa=()=>new Buf(W,W),pon=(fn,c)=>{const t=capa();fn(t);ninoPegar(b,t,c===undefined?NINO_RAYA:c);};
  const L=S.slice(1),dedo=(pts,r)=>pon(t=>{for(let i=0;i+3<pts.length;i+=2)t.cap(pts[i],pts[i+1],pts[i+2],pts[i+3],r,L);});
  const raya=(x0,y0,x1,y1)=>{b.line(x0,y0,x1,y1,S[1]);};
  if(kind==="moneda"){
    b.cap(2,86,26,72,12,L);
    dedo([44,68,66,72,78,66],6.5);dedo([46,60,70,63,83,55],6.5);
    pon(t=>t.ell(40,64,22,15,L),null);
    pon(t=>{t.ell(63,34,12,12,RP.yel);},OUT);b.ell(63,34,8,8,[RP.yel[1]]);b.ell(63,34,6.6,6.6,RP.yel.slice(1));b.rect(58,29,3,2,"#FFFFFF");b.rect(57,31,2,2,"#FFFFFF");
    dedo([50,55,70,52,76,41],6.5);dedo([28,60,34,40,50,31],7.5);
    b.ell(52,30.5,3.4,2.6,[S[4]]);b.ell(76,41,3,3,[S[4]]);raya(30,66,46,60);raya(34,72,52,70);raya(33,44,39,47);}
  else{
    b.cap(48,98,48,76,13,L);
    dedo([35,56,28,34,24,22],6);dedo([44,50,42,26,41,12],6.2);dedo([56,50,58,26,59,13],6.2);dedo([65,56,72,38,77,28],5.4);
    dedo([36,72,20,62,10,50],7);
    pon(t=>{t.ell(50,65,22,18,[S[2],S[3],S[3],S[4]]);},null);
    for(const p of [[36,51],[45,47],[56,47],[65,52]])b.rect(p[0]-3,p[1],7,1,S[1]);
    raya(34,60,48,64);raya(48,64,64,58);raya(34,66,42,72);raya(42,72,46,80);raya(44,69,60,67);
    [[24,22],[41,12],[59,13],[77,28],[10,50]].forEach(p=>b.ell(p[0],p[1],3,3,[S[4]]));}
  return b.outline().done();}
