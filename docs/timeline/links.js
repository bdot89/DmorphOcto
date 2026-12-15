(function(){var h=document.querySelector('.hub').getBoundingClientRect(),cx=h.left+h.width/2,cy=h.top+h.height/2;
var s='<svg class="links" xmlns="http://www.w3.org/2000/svg">';
document.querySelectorAll('.card').forEach(function(c){var r=c.getBoundingClientRect(),col=getComputedStyle(c).getPropertyValue('--c').trim();
var x,y,mx,my; if(r.right<h.left){x=r.right;y=Math.min(Math.max(cy,r.top+60),r.bottom-60);}else if(r.left>h.right){x=r.left;y=Math.min(Math.max(cy,r.top+60),r.bottom-60);}else{x=r.left+r.width/2;y=r.bottom<h.top?r.bottom:r.top;}
var sx=x<cx-300?h.left+30:(x>cx+300?h.right-30:cx), sy=Math.abs(x-cx)<300?(y<cy?h.top:h.bottom):cy;
s+='<path d="M'+sx+' '+sy+' C '+((sx+x)/2)+' '+sy+', '+((sx+x)/2)+' '+y+', '+x+' '+y+'" stroke="'+col+'" stroke-width="5" fill="none" stroke-dasharray="2 10" stroke-linecap="round" opacity=".9"/><circle cx="'+x+'" cy="'+y+'" r="9" fill="'+col+'"/>';});
document.body.insertAdjacentHTML('afterbegin',s+'</svg>');})();
