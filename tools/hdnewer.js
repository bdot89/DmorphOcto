// hdnewer: old creatures HD's pack left alone although Blizzard (or HD itself) has a newer body for the same animal (1 Jan 2027).
// old model -> { from: 'dm:' DMorph's conversion | 'hd:' HD's body, as <old>_zhd | use: an HD model in place,
//   scale: measured so old and new stand equally tall, skins: old skin -> [body, second picture, colours of another old skin, more red-green / blue-yellow] }
// '_S123' = Blizzard's own skin; '~_S123' = that skin in the colours of the old one (hdskins.js recolour).
// Left out on purpose, the newer one is another creature: gargoyle, snake (hooded cobra), fel reaver, gnomebot, riding silithid
// (loses its harness), Ragnaros (cannot dive), slime, worm, crawler, two-headed ogres, Onyxia, Nefarian.
const dh = (b, h) => [b, h];
module.exports = {
  'dragonhawk\\dragonhawk': { from: 'dm:dragonhawk2\\dragonhawk2', scale: 0.78, skins: { dragonhawkskin: '_S6119030', dragonhawkskin01: '~_S6119030', dragonhawkskin02: '~_S6119030', dragonhawkskin03: '~_S6119030', dragonhawkskin04: '~_S6119028', dragonhawkskin05: '~_S6119030', dragonhawkskin06: '~_S6119027', dragonhawkskin07: '_S6119027', dragonhawksunreavermount: '~_S6119029' } },
  'dragonhawk\\dragonhawkmount': { from: 'dm:dragonhawk2mount\\dragonhawk2mount', tag: '_m', scale: 0.75, skins: {
    dragonhawkskin: dh('_S7090837', '_S7090840'), dragonhawkskin01: dh('~_S7090837', '_S7090840'), dragonhawkskin02: dh('~_S7090837', '_S7090840'), dragonhawkskin03: dh('~_S7112303', '_S7112300'), dragonhawkskin04: dh('~_S7112299', '_S7112302'), dragonhawkskin05: dh('~_S7112303', '_S7112300'),
    dragonhawkskin06: dh('~_S7090835', '_S7090838'), dragonhawkskin07: dh('_S7090835', '_S7090838'), dragonhawksunreavermount: dh('~_S7090836', '_S7090839'), dragonhawkskinsaddle: dh('~_S7090837', '_S7090840'), dragonhawkskin01saddle: dh('~_S7090837', '_S7090840'), dragonhawkskin02saddle: dh('~_S7090837', '_S7090840'),
    dragonhawkskin03saddle: dh('~_S7112303', '_S7112300'), dragonhawkskin04saddle: dh('~_S7112299', '_S7112302'), dragonhawkskin05saddle: dh('~_S7112303', '_S7112300'), dragonhawkskin06saddle: dh('~_S7112301', '_S7112307'), dragonhawkskin07saddle: dh('~_S7090836', '_S7090839') } },
  'warpstalker\\warpstalker': { from: 'dm:warpstalker2\\warpstalker2', scale: 1.15, skins: { warpstalkermountbc_teal: '_S3885206', warpstalkerskinblack: '~_S3885206', warpstalkerskinblue: '~_S3885206', warpstalkerskingreen: '~_S3885206', warpstalkerskinred: '~_S3885206', warpstalkerskinturquiose: '_S3885206', warpstalkerskinwhite: '~_S3885206' } },
  'arcanegolem\\arcanegolem': { from: 'dm:arcanegolem2\\arcanegolem2', scale: 0.65, skins: { ag_model_mesh_black: '~_S7299786', ag_model_mesh_frost: '~_S7299786', ag_model_mesh_broken: '~_S7299785', ag_model_mesh_broken2: '~_S7299785', ag_model_mesh_arcanedefense: '~_S7299786' } },
  'flyingnerubian\\flyingnerubian': { from: 'dm:flyingnerubian2\\flyingnerubian2', scale: 0.82, skins: { flyingnerubianblue: '_S5162536', flyingnerubiangreen: '~_S5162540', flyingnerubiangrey: '~_S5162540', flyingnerubianred: '~_S5162540', flyingnerubianyellow: '~_S5162540' } },
  'snowman\\snowman': { from: 'dm:snowman2\\snowman2', scale: 1, skins: { '': '_S7442682', snowman01: '_S7442682' } },
  'facelessone\\facelessone': { from: 'dm:facelessone2\\facelessone2_p1', stem: 'facelessone2', scale: 1, skins: { facelessoneskinpurple: ['_S1907936', '_S1907928'], facelessoneskinred: ['_S1907937', '_S1929187'], facelessoneskingreen: ['_S1907935', '_S1907928'], facelessoneskinblue: ['~_S1907934', '_S1929185', undefined, [-25, 25]] } },
  'eagle\\eagle': { from: 'dm:eagle2\\eagle2', scale: 1.06, skins: { eagle: '_S1101622', browneagle: '_S1101620', eagleraven: '~_S7464542' } },
  'fleshbeast\\fleshbeast': { from: 'dm:fleshbeast2\\fleshbeast2', scale: 0.96, skins: { fleshbeast: '~_S2991776', fleshbeastalbino: '~_S2991777', fleshbeastblack: '_S2991777' } },
  'sporebat\\sporebat': { from: 'dm:sporebat3\\sporebat3', scale: 0.5, skins: { sporebatblue: ['_S6240540', '_S6240535'], sporebatgreen: ['_S6240541', '_S6240537'], sporebatyellow: ['_S6240543', '_S6240539'] } },
  'tripod\\tripod': { from: 'dm:tripod2\\tripod2', scale: 1.22, skins: { tripod: ['_S7117324', '_S7117323'], tripodblack: ['~_S7117326', '_S7117325'], tripodgreen: ['~_S7117324', '_S7117323'] } },
  'illidan\\illidan': { from: 'dm:illidan2\\illidan2', scale: 1, skins: { illidan: ['_S1248150', '_S1248141'] } },
  'pitlord\\pitlord': { from: 'dm:pitlord2\\pitlord2', scale: 1, skins: { pitlord_mat_a: '_S1418497' } },
  'cenarius\\cenarius': { from: 'dm:cenarius2\\cenarius2', scale: 0.87, skins: { cenariusbody: '' } },
  'phoenix\\phoenix': { from: 'dm:phoenix2\\phoenix2', scale: 1.5, skins: { phoenix_skin01: ['~_S3998598', '_S3998600'] } },
  'raven\\raven': { from: 'dm:raven2\\raven2', scale: 0.4, skins: { ravenblack: '_S1733734' } },
  'skunk\\skunk': { from: 'dm:skunk2\\skunk2', scale: 0.22, skins: { skunk: '_S4866705' } },
  'frostsabre\\frostsabre': { from: 'hd:nightsaber\\nightsaber', stem: '', scale: 0.97, skins: { tigerskinblackgem: 'nightsaberblack', tigerskindiamond: '~nightsaberwhite', tigerskinjade: '~nightsaberblack', tigerskinruby: '~nightsaberblack', tigerskinsaphire: '~nightsaberblack', tigerskinturquoise: '~nightsaberwhite' } },
  'frostsabre\\sabrecub': { use: 'tiger\\tiger', scale: 1, names: { ridingtigerskinwhitenosaddle: 'tigerskinwhite', lynxskinred: 'lynxskinred_zhd', lionessskingold: 'lionessskingold', tigerskinblackspotted: 'tigerskinblackspotted', tigerskinblackstriped: 'tigerskinblackstriped', tigerskingreen: 'tigerskingreen', ridingtigerskinblacknosaddle: 'tigerskinblack', ridingtigerskinbrownnosaddle: 'tigerskinbrown', ridingtigerskindarknosaddle: 'tigerskindark',
    ridingtigerskingoldnosaddle: 'ridingtigerskingoldnosaddle_zhd', ridingtigerskinicenosaddle: 'tigerskinice', ridingtigerskinnostripewhitenosaddle: 'tigerskinnostripewhite', ridingtigerskinrednosaddle: 'tigerskinred', ridingtigerskinsnownosaddle: 'tigerskinsnow', ridingtigerskinyellownosaddle: 'tigerskinyellow' },
    paint: { 'tiger\\lynxskinred': ['lionessskingold', '..\\frostsabre\\lynxskinred'], 'tiger\\ridingtigerskingoldnosaddle': ['lionessskingold', '..\\frostsabre\\ridingtigerskingoldnosaddle'] } },
  'bear\\polarbearcub': { use: 'bear\\bear', scale: 1, names: { polarbearcubskin: 'bearskinwhite' } },
  // the pets with a top hat and a cane: both moved over from the old model, each to the nearest bone, and the dance with them
  'murloc\\babymurloc': { from: 'dm:babymurloc3\\babymurloc3', scale: 1, hat: { part: 2, pieces: [[0.5, 9], [-9, 0.5]], skin: 'tophat' }, moves: [69], skins: { murlocbabyblue: '~_S3492078', murlocbabygreen: ['~_S3492078', undefined, undefined, [-45, 0]], murlocbabyorange: '~_S3492078', murlocbabypink: '~_S3492078', murlocbabypurple: '~_S3492078', murlocbabywhite: '~_S3492078' } },
  // its model and skins are in none of the server's archives: these four looks were a blank
  'krakken\\krakken': { from: 'dm:krakken2\\krakken2', scale: 1, skins: { krakkenskin: '_S1551366', krakkenskinblack: '_S1551364', krakkenskingreen: '_S1551367', krakkenskinred: ['~_S1551366', undefined, '..\\warpstalker\\warpstalkerskinred'] } },
};
