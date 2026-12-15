// Fills each .tile with a crop of a picture.
//   data-s="190136"          the user's 15 Dec 2026 screenshot WoWScrnShot_121526_190136_0.png (2560 x 1600)
//   data-src="path"          any other picture, with data-full="W,H"
//   data-crop="x,y,w,h"      the part to show, in source pixels (cover-fit, centred); default the whole picture
var SHOTS = 'file:///C:/Games/OctoWoW/Screenshots/WoWScrnShot_121526_';
document.querySelectorAll('.tile').forEach(function (t) {
  var src = t.dataset.s ? SHOTS + t.dataset.s + '_0.png' : t.dataset.src;
  if (!src) return;
  var f = (t.dataset.full || '2560,1600').split(',').map(Number);
  var c = t.dataset.crop ? t.dataset.crop.split(',').map(Number) : [0, 0, f[0], f[1]];
  var W = t.clientWidth, H = t.clientHeight, s = Math.max(W / c[2], H / c[3]);
  var ox = c[0] * s - (W - c[2] * s) / 2, oy = c[1] * s - (H - c[3] * s) / 2;
  t.style.backgroundImage = 'url("' + src + '")';
  t.style.backgroundSize = (f[0] * s) + 'px ' + (f[1] * s) + 'px';
  t.style.backgroundPosition = (-ox) + 'px ' + (-oy) + 'px';
});
