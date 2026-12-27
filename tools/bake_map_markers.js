// Repères de la carte du continent (EW-068), dessinés avec les fonctions de la maquette en double définition.
// À lancer dans la page de la maquette, qui fournit Poppins : la fonction rend l'image en base64 (PNG).
// Résultat : empire/features/world_map/continent/reperes.webp ; les cases sont décrites dans world_map_view.gd.
async function reperes(){
  await document.fonts.load('600 15px Poppins');
  const D=2,CW=132,CH=112,OX=66,OY=60,COLS=4;
  const c=document.createElement('canvas');c.width=CW*COLS*D;c.height=(CH*3+28)*D;
  const g=c.getContext('2d');g.scale(D,D);
  const ell=(x,y,rx,ry,fill,stroke,lw)=>{g.beginPath();g.ellipse(x,y,rx,ry,0,0,7);if(fill){g.fillStyle=fill;g.fill();}if(stroke){g.strokeStyle=stroke;g.lineWidth=lw;g.stroke();}};
  const pole=(x,y,h)=>{g.lineCap='round';g.strokeStyle='#2b2118';g.lineWidth=4;g.beginPath();g.moveTo(x,y);g.lineTo(x,y-h);g.stroke();};
  const cloth=(x,y,h)=>{g.beginPath();g.moveTo(x+1,y-h);g.lineTo(x+h*.62,y-h*.8);g.lineTo(x+1,y-h*.56);g.closePath();};
  const flag=(x,y,col,h)=>{pole(x,y,h);cloth(x,y,h);g.fillStyle=col;g.fill();g.lineWidth=2;g.stroke();};
  const pill=(x,y,txt,bg,fg)=>{
    g.font='600 15px Poppins,sans-serif';const w=Math.max(22,g.measureText(txt).width+12);
    g.beginPath();g.roundRect(x-w/2,y-11,w,22,8);g.fillStyle=bg;g.fill();g.lineWidth=2;g.strokeStyle='#0a1226';g.stroke();
    g.fillStyle=fg||'#fff';g.textAlign='center';g.textBaseline='middle';g.fillText(txt,x,y+1);};
  const land=()=>{ell(0,4,36,20,'#d9b779','#fff',3);ell(0,4,25,13,'#c9a262');};
  const open=(ring,col)=>{ell(2,10,37,20,'rgba(6,12,22,.28)');land();
    g.lineCap='round';g.setLineDash([9,7]);ell(0,4,45,27,null,'#0a1226',5);ell(0,4,45,27,null,ring,2.5);g.setLineDash([]);flag(-4,6,col,40);};
  const cells=[
    ()=>open('#fff','#4fbf3f'),                                                                 // 0 libre
    ()=>open('#d9a8ff','#b45cff'),                                                              // 1 enchère
    ()=>{g.globalAlpha=.62;ell(0,4,26,14,'#8b8f86','#e9edf2',2);flag(-3,6,'#8d98a5',26);g.globalAlpha=1;},  // 2 niveau requis
    ()=>{ell(0,6,56,30,'rgba(255,201,60,.32)','#4a3400',7);ell(0,6,56,30,null,'#ffc93c',4);},   // 3 à toi : socle
    ()=>{ell(0,6,36,20,'#d9b779','#fff',3);ell(0,6,25,13,'#c9a262');},                          // 4 terrain nu
    ()=>{flag(34,-8,'#ffc93c',46);pill(0,38,'À toi','#ffc93c','#2b2118');},                     // 5 à toi : drapeau
    ()=>ell(3,12,38,15,'rgba(6,12,22,.3)'),                                                     // 6 occupée : ombre
    ()=>{cloth(28,-6,30);g.fillStyle='#fff';g.fill();},                                         // 7 occupée : drapeau, à teinter
    ()=>{pole(28,-6,30);cloth(28,-6,30);g.lineWidth=2;g.stroke();},                             // 8 occupée : mât et contour
    ()=>{ell(0,4,56,33,null,'#0a1226',7);ell(0,4,56,33,null,'#ffd687',3.5);},                   // 9 survol, sélection
  ];
  cells.forEach((draw,i)=>{g.save();g.translate((i%COLS)*CW+OX,Math.floor(i/COLS)*CH+OY);draw();g.restore();});
  const colors=['#ffc93c','#b45cff','#3fa0ff','#2fd1b0','#8edb4b','#f29a3c','#e2553f','#a9876a','#8d98a5'];
  [...'SABCDEFGH'].forEach((r,i)=>pill(14+i*28,CH*3+14,r,colors[i]));                           // rangs
  return c.toDataURL('image/png').split(',')[1];
}
