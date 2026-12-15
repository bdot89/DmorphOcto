// data-src, data-crop="x,y,w,h" (source px), data-full="W,H" (source size): fills the tile with that crop
document.querySelectorAll('.tile[data-src]').forEach(function(t){
  if(!t.dataset.full){t.style.backgroundImage='url("'+t.dataset.src+'")';t.style.backgroundSize='cover';t.style.backgroundPosition=t.dataset.pos||'center';return;}
  var c=(t.dataset.crop||'').split(',').map(Number), f=t.dataset.full.split(',').map(Number);
  if(!t.dataset.crop){c=[0,0,f[0],f[1]];}
  var W=t.clientWidth,H=t.clientHeight, s=Math.max(W/c[2],H/c[3]);
  var ox=c[0]*s-(W-c[2]*s)/2, oy=c[1]*s-(H-c[3]*s)/2;
  t.style.backgroundImage='url("'+t.dataset.src+'")';
  t.style.backgroundSize=(f[0]*s)+'px '+(f[1]*s)+'px';
  t.style.backgroundPosition=(-ox)+'px '+(-oy)+'px';
});
