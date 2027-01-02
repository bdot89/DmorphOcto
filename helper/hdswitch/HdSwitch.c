/*
 * From OctoWoW HD Switch 1.2.7 by Mustafa Yaman (https://github.com/fmustafayaman/OctoWoW-HD-Switch), MIT License, see
 * LICENSE beside this file. Changed for DmorphHelper (1 Jan 2027, HDS_IN_HELPER): starts from DmorphHelper, knows packs by
 * name (../PackNames.h), 256 archives instead of 64, never makes the skin smaller than DMorph's, hides VanillaHelpers'
 * skin-size file when DMorph already doubled the skin, no update check over the internet.
 *
 * HDToggle - OctoWoW (WoW 1.12.1 build 5875) HD paketlerini oyun içinden aç/kapat.
 *
 * Kapalı bir paket (Data\patch-X.mpq) arşiv listesinden çıkarılmaz; yalnızca
 * orijinal oyunda da bulunan dosyalarda alttaki (orijinal) sürüm verilir.
 * Sadece o pakette olan dosyalar (paketin kendi DBC'lerinin gösterdiği yeni
 * dokular, modeller) yine paketten okunur, böylece hiçbir şey eksik kalmaz.
 *
 * Kancalar:
 *  - Storm'un arşiv arama çekirdeği (0x6549A0): hArchive == 0 (genel arama)
 *    çağrılarında, dosyanın asıl sahibi kapalı bir paketse istek bir alttaki
 *    açık arşive yönlendirilir.
 *  - LoadScriptFunctions çağrı noktası (0x48FE9C): her arayüz yüklemesinde
 *    (giriş ve /reload) HDPack_* Lua fonksiyonları kaydedilir.
 *
 * Ayarlar DLL'in yanındaki HDToggle.ini dosyasında tutulur (off=BD gibi), böylece
 * oyun açılışından itibaren (giriş ekranı dahil) geçerlidir.
 */
#include <windows.h>
#include <tlhelp32.h>
#ifndef HDS_IN_HELPER
#include <wininet.h>
#endif
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdarg.h>
#include <string.h>

#include "../PackNames.h"
#define MAX_ARCHIVES 256   /* DmorphHelper lets the game open that many; 64 cut off the original archives at the end */
#ifdef HDS_IN_HELPER
#define HDS_FILE "DmorphHelper_HDSwitch"
#else
#define HDS_FILE "HDToggle"
#endif
static int g_minScale;     /* skin size DMorph set (1 = 512): never smaller, whatever packs are on */
#define HDT_VERSION "1.2.7"

/* --- WoW.exe 1.12.1 (5875) adresleri ---------------------------------- */
#define ADDR_STORM_SEARCH    0x006549A0u /* fastcall(arşiv|0, ad, 5 yığın arg), ret 0x14 */
#define ADDR_ARCHIVE_HEAD    0x00C53FE0u /* açık arşiv listesi, önceliğe göre azalan */
#define ADDR_ARCHIVE_LOCK    0x00C54008u /* liste kilidi (CRITICAL_SECTION) */
#define ADDR_LOADSCRIPT_CALL 0x0048FE9Cu /* call LoadScriptFunctions (0x490250) */
#define ADDR_LOADSCRIPT      0x00490250u
#define ADDR_REGISTER_FUNC   0x00704120u /* fastcall(ad, fonk) */

#define ADDR_SFILE_OPEN      0x00656690u /* stdcall SFileOpenFileEx(arşiv, ad, kapsam, &h) */
#define ADDR_SFILE_SIZE      0x006553C0u /* stdcall SFileGetFileSize(h, &yüksek) */
#define ADDR_SFILE_CLOSE     0x00653900u /* stdcall SFileCloseFile(h) */

#define ADDR_LUA_GETTOP      0x006F3070u
#define ADDR_LUA_TONUMBER    0x006F3620u
#define ADDR_LUA_TOSTRING    0x006F3690u
#define ADDR_LUA_PUSHNIL     0x006F37F0u
#define ADDR_LUA_PUSHNUMBER  0x006F3810u
#define ADDR_LUA_PUSHSTRING  0x006F3890u
#define ADDR_LUA_PUSHBOOLEAN 0x006F39F0u

/* Storm arşiv yapısı */
#define ARC_NEXT  0x004 /* sonraki arşiv; alt bit 1 ise liste sonu */
#define ARC_NAME  0x03C /* char[260] tam yol */
#define ARC_PRIO  0x148 /* öncelik */

/* CTexture (Texture.cpp, HTEXTURE, 0x15C bayt) ve global doku listesi */
#define ADDR_TEX_LIST_HEAD   0x00905828u /* ilk doku; alt bit 1 ise liste sonu */
#define ADDR_TEX_LIST_LINK   0x00905820u /* bağlantı ofseti: sonraki = *(doku + ofset + 4) */
#define ADDR_TEX_PROCESS     0x0044A560u /* thiscall(doku): yüklenen BLP'yi işler, GxTex kurar */
#define ADDR_GXTEX_RELEASE   0x00448670u /* fastcall(gxTex): havuza iade eder / yok eder */
#define ADDR_SFILE2_OPEN     0x006477C0u /* stdcall(0, ad, bayrak, &h) - WoW SFile (gevşek dosya + MPQ) */
#define ADDR_SFILE2_SIZE     0x006487F0u /* stdcall(h, &yüksek) */
#define ADDR_SFILE2_READ     0x00648460u /* stdcall(h, tampon, boyut, &okunan, 0, 0) */
#define ADDR_SFILE2_CLOSE    0x00648730u /* stdcall(h) */
#define TEX_NAME   0x00C /* char[260]: SFile'a verilen ad */
#define TEX_FLAGS  0x110 /* bit0: alfa yok, bit1: açma bayrağı */
#define TEX_ASYNC  0x138 /* yükleme nesnesi (+4: dosya içeriği); yüklenirken dolu */
#define TEX_GX     0x140 /* CGxTex* */
#define TEX_GXFLAG 0x150 /* GxTex bayrakları; 0x40 BLP'ye göre eklenir */
#define TEX_BITS   0x120 /* çözülmüş görüntü (bellekte tutulan dokularda) */
#define TEX_FORMAT 0x118
#define TEX_W      0x144
#define TEX_H      0x148
#define ADDR_TEX_DECODE_IMAGE 0x00449840u /* thiscall(doku): yüklenen BLP'yi belleğe çözer */
#define ADDR_TEX_FREE_IMAGE   0x0044B110u /* fastcall(görüntü, biçim, genişlik, yükseklik) */

/* CGxTex (CGxDevice.cpp, 0x54 bayt) ve aygıt */
#define ADDR_GX_DEVICE       0x00C0ED38u /* CGxDevice* */
#define ADDR_GXDEV_TEXSIZE   0x00594CE0u /* thiscall(aygıt, tex, -1, -1): dokunun bellek boyutu */
#define ADDR_GXDEV_TEXDIRTY  0x00594B90u /* thiscall(aygıt, tex, &bölge, hemen): kirli işaretle */
#define GXDEV_TEXMEM   0x088 /* toplam doku belleği sayacı */
#define GXDEV_TEXSTUB  0x3A68 /* yeniden oluşturulacak dokulara konan yer tutucu D3D doku */
#define GXTEX_DIRTY    0x00  /* bayt: güncellenecek */
#define GXTEX_RECREATE 0x01  /* bayt: D3D dokusu yeniden oluşturulacak */
#define GXTEX_FLAGSDIRTY 0x02
#define GXTEX_RECT     0x04  /* {sol, üst, alt, sağ} güncelleme bölgesi */
#define GXTEX_W1A      0x1A  /* iki kelime, -1 */
#define GXTEX_DESC     0x24  /* genişlik, yükseklik, derinlik, hedef, biçim, veri biçimi, bayrak (7 dword) */
#define GXTEX_D3D      0x48  /* IDirect3DBaseTexture9* */
#define GXTEX_USERARG  0x40  /* geri çağırma argümanı (BLP dokularında CTexture*) */
#define GXTEX_USERFUNC 0x44  /* geri çağırma */
#define ADDR_TEX_BLP_CALLBACK 0x00448840u /* UpdateBlpTextureAsync: dosyadan akan BLP dokuları */

/* CM2Cache (M2Cache.cpp): statik global, ad -> CM2Shared hash tablosu.
 * CM2Shared: +0 referans, +4 önbellek, +0x20 ad (uzantısız, 260 bayt), +0x124
 * zincirde kendini gösteren yuvanın adresi, +0x128 sonraki, +0x12C ad hash'i
 * (zincir buna göre sıralı). Arama (0x706A50) dosyayı önce açar, sonra kovada
 * hash'i ve adı karşılaştırır. Release referans sıfıra inince zincirdeki modeli
 * LRU listesine koyar; oyunun temizleyicisi (0x706870) 30 sn sonra bekleyen
 * okumayı iptal edip siler. Zincirde OLMAYAN model ise hemen, okuma iptal
 * edilmeden silinir: okuma bitince silinmiş nesneye yazılır (0x71CD18 çökmesi).
 * Bu yüzden eskiyen model zincirden çıkarılmaz; adının başına hiçbir aramanın
 * eşleşemeyeceği bir işaret konur, gerisi oyunun kendi yaşam döngüsüdür. */
#define ADDR_M2CACHE_BUCKETS 0x00CEEFC4u /* 0xCEEFB0 + 0x14 */
#define M2CACHE_NBUCKETS     1021
#define M2S_NAME 0x020
#define M2S_NAMELEN 0x104
#define M2S_PREV 0x124
#define M2S_NEXT 0x128
#define M2_STALE_MARK '\x01'
/* Önbelleğin LRU listesi (0x706870 temizleyicisinin okuduğu alanlar): referansı sıfıra
 * inen model listenin sonuna eklenir; temizleyici her dünya karesinde (0x707490 ->
 * 0x70749C) baştan, 30 sn'yi doldurmuş olanları siler: LRU'dan çıkar, bekleyen okumayı
 * iptal eder (0x4439B0) ve dosyasını kapatır, yıkıcı (0x71D330) zincirden de çıkarır,
 * SMemFree. Eskimiş modeller hiçbir aramayla yeniden kullanılamaz; 30 sn beklemeleri
 * yalnızca eski ve yeni seçimin modellerini bellekte birlikte tutar (aç/kapat başına
 * yüzlerce MB). Bu yüzden eskimiş olanlar, aynı adımlarla, bir sonraki karede silinir. */
#define M2CACHE_LRU_HEAD     0x0C
#define M2CACHE_LRU_TAILSLOT 0x10
#define M2S_ASYNC    0x0C
#define M2S_LRU_SLOT 0x14 /* listede kendini gösteren yuvanın adresi */
#define M2S_LRU_NEXT 0x18
#define ADDR_M2CACHE_CLEAN       0x00706870u /* thiscall(önbellek) */
#define ADDR_M2CACHE_CLEAN_CALL  0x0070749Cu
#define ADDR_ASYNC_CANCEL        0x004439B0u /* thiscall(okuma) */
#define ADDR_M2SHARED_DTOR       0x0071D330u /* thiscall(model) */
static int g_staleFreed; /* hemen silinen eskimiş modeller (toplam) */
static volatile LONG g_staleUntil; /* son işaretlemeden 60 sn sonrası: o zamana dek her karede bakılır */

/* Nesne yöneticisi ve karakterler (CGUnit_C) */
#define ADDR_OBJMGR        0x00B41414u /* ClntObjMgr*: +0xAC ilk nesne, +0xA4 bağlantı ofseti */
#define OBJMGR_FIRST       0xAC
#define OBJMGR_LINK        0xA4
#define OBJ_DESC           0x08  /* tanım alanları; +8 tip maskesi */
#define TYPEMASK_UNIT      0x08  /* oyuncular da dahil */
#define UNIT_DISPLAYREC    0xB34 /* saklanan CreatureDisplayInfo kaydı */
#define UNIT_COMPONENT     0xD30 /* CCharacterComponent* (yeniden kurmada 0x476000 ile bırakılır) */
#define UNIT_DESC_DISPLAYID 0x1F4 /* tanım alanlarında görünüm kimliği (0x60AE10) */
#define ADDR_WORLDFRAME    0x00B4B2BCu /* CGWorldFrame* */
#define WORLDFRAME_CAMERA  0x65B8      /* kamera (0x4818F0) */
#define CAMERA_TARGET      0x88        /* izlenen nesnenin GUID'i (0x60ACDE) */
#define CDI_RECORD_SIZE    0x30  /* 12 alan (0x542E90 satır boyutu denetimi) */
#define ADDR_UNIT_REBUILD  0x0060ABE0u /* thiscall(unit): görünüm değişince modeli baştan kurar */
#define TYPEMASK_GAMEOBJECT 0x20
#define OBJ_MODEL          0xD8  /* CGObject_C: CM2Model* */
#define OBJ_VT_MODELNAME   (0x28 / 4) /* thiscall(obj, 0) -> model dosya adı */
#define ADDR_OBJ_SETMODEL  0x00613CF0u /* thiscall(obj, model): modeli değiştirir, geri çağırmaları bağlar */

/* Sahne ve modeller (M2Scene.cpp / M2Model) */
#define ADDR_WORLD_SCENE   0x00C7B298u /* CM2Scene*: +8 model listesi başı */
#define ADDR_SCENE_CREATE  0x00707350u /* thiscall(sahne, ad, bayrak) -> CM2Model* (referans 1) */
#define ADDR_MODEL_RELEASE 0x007103A0u /* thiscall(model) */
#define ADDR_MODEL_SETCB   0x007133A0u /* thiscall(model, fonk, arg, x): +0x1F4 geri çağırma */
#define ADDR_MODEL_SETLIGHT 0x007134B0u /* thiscall(model, fonk, arg): +0x3BC ışık geri çağırması */
#define SCENE_MODELS       0x08
#define MODEL_NEXT         0x0C
#define MODEL_SHARED       0x30
#define MODEL_CB           0x1F4
#define MODEL_CBARG        0x1F8

/* Harita dekor objeleri (CMapDoodadDef, WDOODADDEF) */
#define ADDR_DOODAD_CB     0x006951E0u /* dekor modellerine bağlanan geri çağırma; arg = tanım */
#define ADDR_DOODAD_CREATE 0x00695100u /* fastcall(ad, tanım, bayrak=0): modeli oluşturur, konumlar */
#define DOODAD_MODEL       0x88

/* Harita alanları ve bina verisi (Map.cpp / MapObjRead.cpp) */
#define ADDR_MAP_UNLOAD_ALL 0x006A6710u /* tüm yüklü alanları boşaltır (oyunun ışınlanma yolu) */
#define ADDR_MAP_AREAS      0x00C96088u /* yüklü alan listesi; boşsa dünya yüklü değil */
#define ADDR_WORLD_SNAP     0x00C62954u /* sonraki karede gökyüzü/ışık anında güncellensin */
#define ADDR_MAPOBJ_BUCKETS 0x00CA8054u /* CMapObj hash kovaları (12 bayt: bağlantı ofseti, baş) */
#define ADDR_MAPOBJ_MASK    0x00CA805Cu
/* DBC tabloları (WowClientDB<T>): +0 kayıtlar, +4 kayıt sayısı, +8 kimlik
 * dizini (T**), +0xC en büyük kimlik, +0x10 yüklendi. Her tablonun kendi
 * yükleme fonksiyonu (thiscall, yüklüyse hiçbir şey yapmaz) dosyayı SFile
 * ile okur; kayıtlardaki metinler, kayıtların arkasındaki metin bloğuna
 * işaretçidir. */
#define ADDR_SMEM_FREE  0x00646430u /* stdcall(ptr, ad, satır, bayrak) */
#define ADDR_SMEM_ALLOC 0x006462E0u /* stdcall(boyut, ad, satır, bayrak) */
/* text: the columns that hold a text, as 4 byte places in the row, ended by 0. Not guessed: the game's own row readers
 * (row) were run with two different text places and these columns moved with them (helper/test_hdtables.c does it again). */
typedef struct { const char *file; uintptr_t load, table; uint32_t row; uint8_t text[34]; } DbInfo;
static const DbInfo DBS[] = {
	{"DBFilesClient\\CharSections.dbc",              0x005540A0u, 0x00C0DF64u, 0x00575540u, {6,7,8}},
	{"DBFilesClient\\CharHairGeosets.dbc",           0x00541840u, 0x00C0DF78u, 0x005753B0u, {0}},
	{"DBFilesClient\\CharacterFacialHairStyles.dbc", 0x00541EF0u, 0x00C0DF28u, 0x00575A80u, {0}},
	{"DBFilesClient\\CreatureDisplayInfoExtra.dbc",  0x00542C50u, 0x00C0DE9Cu, 0x00576D70u, {18}},
	{"DBFilesClient\\CharVariations.dbc",            0x00541CC0u, 0x00C0DF3Cu, 0x00575960u, {0}},
	{"DBFilesClient\\HelmetGeosetVisData.dbc",       0x00546F00u, 0x00C0DC44u, 0x0057AB10u, {0}},
	{"DBFilesClient\\CreatureDisplayInfo.dbc",       0x00542E90u, 0x00C0DE88u, 0x00576FA0u, {6,7,8}},
	{"DBFilesClient\\CreatureModelData.dbc",         0x00543300u, 0x00C0DE60u, 0x005775A0u, {2}},
	{"DBFilesClient\\CreatureSoundData.dbc",         0x00543540u, 0x00C0DE4Cu, 0x005778A0u, {0}},
	{"DBFilesClient\\ItemDisplayInfo.dbc",           0x00547590u, 0x00C0DC08u, 0x0057B150u, {1,2,3,4,5,14,15,16,17,18,19,20,21}},
	{"DBFilesClient\\SoundEntries.dbc",              0x0054D9E0u, 0x00C0D8D4u, 0x005811B0u, {2,3,4,5,6,7,8,9,10,11,12,23}},
	{"DBFilesClient\\NPCSounds.dbc",                 0x0054AFA0u, 0x00C0DA64u, 0x0057E910u, {0}},
	{"DBFilesClient\\LightFloatBand.dbc",            0x00549030u, 0x00CE9D88u, 0x00588DB0u, {0}},
	/* O (Raid Visuals): büyü görselleri; Spell'deki görsel/ikon kimlikleri ve
	 * yalnız O'da olan görsel kayıtları birlikte değişir */
	{"DBFilesClient\\Spell.dbc",                     0x0054FFD0u, 0x00C0D780u, 0x00583750u, {120,121,122,123,124,125,126,127,129,130,131,132,133,134,135,136,138,139,140,141,142,143,144,145,147,148,149,150,151,152,153,154}},
	{"DBFilesClient\\SpellIcon.dbc",                 0x0054F4B0u, 0x00C0D7E4u, 0x00582AB0u, {1}},
	{"DBFilesClient\\SpellVisual.dbc",               0x005508E0u, 0x00C0D730u, 0x00585490u, {0}},
	{"DBFilesClient\\SpellVisualEffectName.dbc",     0x00550460u, 0x00C0D758u, 0x00584FE0u, {1,2}},
	{"DBFilesClient\\SpellVisualKit.dbc",            0x00550690u, 0x00C0D744u, 0x00585180u, {0}},
};
#define NDBS (sizeof DBS / sizeof DBS[0])
#define DB_RECORDS 0x00
#define DB_COUNT   0x04
#define DB_INDEX   0x08
#define DB_MAXID   0x0C
#define DB_LOADED  0x10

/* VanillaHelpers "ResizeCharacterSkin": T paketindeki işaret dosyasını oyun
 * açılırken görürse karakter ten birleştirmesini 256<<m ölçeğine yamalar
 * (VanillaHelpers.dll 0x1001CE60); ardından birleştirme sistemi (0x476020)
 * global tamponunu bu ölçekle ayırır. 2x'te orijinal tenler yanlış yerleşir,
 * 1x'te HD tenler düşük çözünürlükte kalır; tampon ise çalışırken
 * büyütülemez. Bu yüzden oyun hep en büyük ölçekte açılır (işaret dosyası
 * gizlenmez) ve yalnızca YERLEŞİM sabitleri T açık/kapalıya göre değişir;
 * tamponu ayıran/bırakan sabitler (0x4760A8/AD, 0x476792/97, 0x44AFBA/C6)
 * en büyük ölçekte kalır, böylece hiçbir yazma tamponu aşmaz. Karakterlerin
 * ten dokusu (bileşen+0x184) yeniden kurulurken yeni ölçekle oluşturulur.
 *
 * 4x: işaret dosyası yalnız T'de (2x) olabilir; 4x ten getiren bir paket (Y gibi)
 * işaret taşımaz. Bu yüzden açılışta her paketin ten ölçeği temel ten dokusunun
 * genişliğinden ölçülür (skin_scale_of_pack) ve tampon gerekirse VanillaHelpers'ın
 * seçtiğinden büyük ayrılır. Yerleşim, açık paketlerin en büyük ölçeğidir. */
#define VH_REGION_TABLE  0x00B42450u /* 40 dword, ölçekle kaydırılır */
#define VH_REGION_COUNT  40
#define VH_ALLOC_CONST   0x004760A8u /* birleştirme tamponu boyutu (256<<enBüyük) */
static const uintptr_t VH_LAYOUT_256[] = {0x004778D3u, 0x00477930u, 0x00477935u};
static const uintptr_t VH_LAYOUT_512[] = {0x00477CA1u, 0x00477DD1u, 0x00477F43u};
static const uintptr_t VH_LAYOUT_255[] = {0x00477A10u, 0x00477A15u};
/* tamponu ayıran (0x476020) ve yeniden ayıran (0x476792) sabitler */
static const uintptr_t VH_BUFFER[] = {0x004760A8u, 0x004760ADu, 0x00476792u, 0x00476797u};
/* Doku havuzu (0x44AF90 al, 0x44B110 geri ver) yalnızca 8..256 boyutlar içindir:
 * 0x905844'teki tablo 2 biçim x 6 genişlik x 6 yükseklik (log2(boyut/8) = 0..5)
 * girişlik, hemen ardında 0x905BA0'da başka bir yapı başlar. VanillaHelpers
 * T'nin işaret dosyasını görünce almadaki boyut sınırını (0x44AFBA/C6, cmp edx/edi,
 * 0x100) 256<<m yapar; bu yüzden 512/1024'lük ten tamponu tablonun dışına indeks
 * hesaplar ve oradaki veriyi serbest liste sanıp yazar (ERROR #132, 0x0044B06B,
 * yazılan adres 0x3F3F3F3E). Sınır 256'da kalınca büyük doku havuzu atlar ve
 * doğrudan ayrılır (0x44B0EA -> 0x5A4AF0, havuz boşken izlenen yolun aynısı);
 * geri verme zaten 256 sınırıyla havuza dönmez. Bu iki sabit her açılışta
 * oyunun kendi değerine geri yazılır. */
static const uintptr_t TEXPOOL_LIMIT[] = {0x0044AFBAu, 0x0044AFC6u};
static const uint8_t TEXPOOL_LIMIT_OP[][2] = {{0x81, 0xFA}, {0x81, 0xFF}}; /* cmp edx / cmp edi, imm32 */
#define TEXPOOL_LIMIT_VALUE 0x100u
#define SKIN_SCALE_MAX   2 /* 4x */
#define ADDR_SFILE_READ  0x00656B40u /* stdcall SFileReadFileEx(h, tampon, boyut, &okunan, ov, 0, 0) */
#define ADDR_COMPONENT_INIT_CALL 0x00402B07u /* call CCharacterComponent::Initialize */
#define ADDR_HANDLE_CLOSE  0x0041AED0u /* fastcall(tutamaç) */
#define TYPEMASK_CORPSE    0x80
#define CORPSE_COMPONENT   0x29C
#define COMPONENT_TEXTURE  0x184 /* CharacterBaseSkin dokusu */
#define COMPONENT_DIRTY    0x08
static int g_vhMax = -1;    /* birleştirme tamponunun ölçeği (yerleşim bunu aşamaz) */
static int g_vhMarker = -1; /* VanillaHelpers'ın işaret dosyasından seçtiği ölçek */
static signed char g_packSkin[26] = {-1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,
                                     -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1};
static LONG g_skinPacks;    /* ten dokusu getiren paketlerin bitleri */

#define MAPOBJ_HASH  0x04
#define MAPOBJ_NAME  0x1C

typedef int (__fastcall *StormSearch_t)(void *arc, const char *name, uint32_t a1,
                                        uint32_t a2, uint32_t a3, uint32_t a4, uint32_t a5);
typedef void (__fastcall *RegisterFunc_t)(const char *name, void *fn);
typedef void (*LoadScript_t)(void);
typedef int (__stdcall *SFileOpen_t)(void *arc, const char *name, uint32_t scope, void **h);
typedef uint32_t (__stdcall *SFileSize_t)(void *h, uint32_t *high);
typedef int (__stdcall *SFileClose_t)(void *h);
typedef int (__stdcall *SFileRead_t)(void *h, void *buf, uint32_t size, uint32_t *read, void *ov, int a, int b);
typedef int (__thiscall *TexProcess_t)(void *tex);
typedef void (__fastcall *TexFreeImage_t)(void *bits, int format, int w, int h);
typedef uint32_t (__thiscall *GxTexSize_t)(void *dev, void *gx, int w, int h);
typedef void (__thiscall *GxTexDirty_t)(void *dev, void *gx, const int32_t *rect, int immediate);
typedef void (__thiscall *UnitRebuild_t)(void *unit);
/* Takes no stack argument: the game calls it as `mov ecx, obj; call [vt+0x28]`
 * (0x613E3D). Declaring an extra argument shifted the stack by 4 bytes per
 * game object and corrupted locals (crashes at 0x706B8C, HDToggle+0x2998/+0x2A88). */
typedef const char *(__thiscall *ObjModelName_t)(void *obj);
typedef void *(__thiscall *SceneCreate_t)(void *scene, const char *name, int flags);
typedef void (__thiscall *ObjSetModel_t)(void *obj, void *model);
typedef void (__thiscall *ModelRelease_t)(void *model);
typedef void (__thiscall *ModelSetCb_t)(void *model, void *fn, void *arg, int x);
typedef void (__thiscall *ModelSetLight_t)(void *model, void *fn, void *arg);
typedef int (__fastcall *DoodadCreate_t)(const char *name, void *def, int flag);
typedef void (*MapUnloadAll_t)(void);
typedef void (__fastcall *HandleClose_t)(void *h);
typedef void (*ComponentInit_t)(void);
typedef void (__thiscall *DbLoad_t)(void *table);
typedef void (__stdcall *SMemFree_t)(void *ptr, const char *name, int line, int flags);
typedef void *(__stdcall *SMemAlloc_t)(uint32_t size, const char *name, int line, int flags);
typedef void (__fastcall *GxTexRelease_t)(void *gx);
typedef int (__stdcall *SFile2Open_t)(int zero, const char *name, int flag, void **h);
typedef uint32_t (__stdcall *SFile2Size_t)(void *h, uint32_t *high);
typedef int (__stdcall *SFile2Read_t)(void *h, void *buf, uint32_t size, uint32_t *read, void *ov, int unused);
typedef int (__stdcall *SFile2Close_t)(void *h);

typedef int (__fastcall *LuaGettop_t)(void *L);
typedef double (__fastcall *LuaTonumber_t)(void *L, int idx);
typedef const char *(__fastcall *LuaTostring_t)(void *L, int idx);
typedef void (__fastcall *LuaPushnil_t)(void *L);
typedef void (__fastcall *LuaPushnumber_t)(void *L, double n);
typedef void (__fastcall *LuaPushstring_t)(void *L, const char *s);
typedef void (__fastcall *LuaPushboolean_t)(void *L, int b);

#define lua_gettop(L)        ((LuaGettop_t)ADDR_LUA_GETTOP)(L)
#define lua_tonumber(L, i)   ((LuaTonumber_t)ADDR_LUA_TONUMBER)(L, i)
#define lua_tostring(L, i)   ((LuaTostring_t)ADDR_LUA_TOSTRING)(L, i)
#define lua_pushnil(L)       ((LuaPushnil_t)ADDR_LUA_PUSHNIL)(L)
#define lua_pushnumber(L, n) ((LuaPushnumber_t)ADDR_LUA_PUSHNUMBER)(L, n)
#define lua_pushstring(L, s) ((LuaPushstring_t)ADDR_LUA_PUSHSTRING)(L, s)
#define lua_pushboolean(L, b) ((LuaPushboolean_t)ADDR_LUA_PUSHBOOLEAN)(L, b)

/* Bu paketler hiç kapatılamaz: Z, OctoWoW'un DBC birleştirme yaması. Z'nin
 * dosyaları, aynı dosyayı içeren paketlerden biri kapalıyken yok sayılır. */
#define MERGE_PACK_BIT ('Z' - 'A')
/* H: OctoWoW HD fixes. Its files are corrected copies of files from the other packs (or
 * textures those files need); when a pack that has the same file is off, the corrected copy
 * is skipped too, so the file falls back exactly as the rest of that pack does.
 * V: the same for Project Reforged's Ultra HD pack U (it loads above U, H loads below it). */
#define FIX_PACKS ((1L << ('H' - 'A')) | (1L << ('V' - 'A')))
static const char PROTECTED[] = "Z";

static HMODULE g_self;
static char g_dir[MAX_PATH];        /* DLL klasörü, sonda '\' ile */
static volatile LONG g_offMask;     /* bit i: 'A'+i kapalı (dosya çözmede geçerli olan) */
/* İstenen seçim. HDPack_Set yalnızca bunu değiştirir; HDPack_Refresh onu
 * g_offMask'e uygular ve aynı çağrıda her şeyi yeniler. Böylece dosyaların yeni
 * seçimle okunduğu ama tabloların (DBC) henüz eski kaldığı bir ara an olmaz. */
static volatile LONG g_wantMask;
static LONG g_appliedMask;          /* ekrandaki dokuların yüklendiği seçim */
static StormSearch_t g_stormSearch; /* orijinal arama (trampolin) */
static LoadScript_t g_loadScript;   /* çağrı noktasındaki asıl hedef */
static int g_hooksOk;
static char g_status[160] = "not loaded";
static CRITICAL_SECTION g_logLock;

/* --- günlük -------------------------------------------------------------- */
static void hdlog(const char *fmt, ...)
{
	char path[MAX_PATH + 32], line[512];
	SYSTEMTIME t;
	va_list ap;
	FILE *f;
	GetLocalTime(&t);
	int n = snprintf(line, sizeof line, "%02d:%02d:%02d ", t.wHour, t.wMinute, t.wSecond);
	va_start(ap, fmt);
	vsnprintf(line + n, sizeof line - n, fmt, ap);
	va_end(ap);
	snprintf(path, sizeof path, "%s" HDS_FILE ".log", g_dir);
	EnterCriticalSection(&g_logLock);
	if ((f = fopen(path, "a")) != NULL) {
		fprintf(f, "%s\n", line);
		fclose(f);
	}
	LeaveCriticalSection(&g_logLock);
}

/* --- teşhis günlüğü ------------------------------------------------------------
 * HDToggle.ini [HDToggle] debug=0|1|2 (varsayılan 0: yayın davranışı).
 * 1: her yenilemenin ayrıntısı (her doku, ten parçası, model ve karakter; aşama süreleri),
 *    açılışta yüklü modüller ve dlls.txt.
 * 2: ayrıca her ten parçası birleştirmesi ve her dosya yönlendirmesi.
 * Ayrıntı satırları yenileme başına bir bütçeyle sınırlıdır (günlük şişmesin). */
static int g_debug;
static volatile LONG g_dbgBudget1, g_dbgBudget2;
#define DBG_BUDGET1 6000
#define DBG_BUDGET2 4000
#define dbg1(...) do { if (g_debug >= 1 && InterlockedDecrement(&g_dbgBudget1) >= 0) hdlog("D1 " __VA_ARGS__); } while (0)
#define dbg2(...) do { if (g_debug >= 2 && InterlockedDecrement(&g_dbgBudget2) >= 0) hdlog("D2 " __VA_ARGS__); } while (0)

static void dbg_reset_budget(void)
{
	InterlockedExchange(&g_dbgBudget1, DBG_BUDGET1);
	InterlockedExchange(&g_dbgBudget2, DBG_BUDGET2);
}

/* --- bellek ölçümü --------------------------------------------------------------
 * 32 bit oyunun adres alanı (LAA ile 4 GB, yoksa 2 GB) dolunca oyun "Not enough memory
 * resources" ile kapanır (Storm SFile.cpp 1395, M2.cpp 111 gibi rastgele bir ayırmada).
 * Kullanılan alan, özel ayrılmış (commit) bellek ve en büyük boş blok günlüğe yazılır:
 * açılışta, her yenilemenin öncesinde/sonrasında ve belirli aralıklarla. Yenileme
 * öncesi/sonrası farkı, aç/kapat'ın bellek bırakıp bırakmadığını gösterir. */
typedef struct { uint32_t used, commit, largest, total; } MemUsage; /* MB */

static MemUsage mem_usage(void)
{
	SYSTEM_INFO si;
	GetSystemInfo(&si);
	uintptr_t lo = (uintptr_t)si.lpMinimumApplicationAddress, hi = (uintptr_t)si.lpMaximumApplicationAddress;
	uint64_t freeB = 0, commit = 0, largest = 0;
	MEMORY_BASIC_INFORMATION m;
	for (uintptr_t a = lo; a < hi && VirtualQuery((void *)a, &m, sizeof m) == sizeof m;) {
		if (m.State == MEM_FREE) {
			freeB += m.RegionSize;
			if (m.RegionSize > largest)
				largest = m.RegionSize;
		} else if (m.State == MEM_COMMIT && m.Type == MEM_PRIVATE) {
			commit += m.RegionSize;
		}
		uintptr_t next = (uintptr_t)m.BaseAddress + m.RegionSize;
		if (next <= a)
			break;
		a = next;
	}
	uint64_t total = (uint64_t)(hi - lo) + 1;
	MemUsage u = {(uint32_t)((total - freeB) >> 20), (uint32_t)(commit >> 20), (uint32_t)(largest >> 20),
	              (uint32_t)(total >> 20)};
	return u;
}

/* Büyük ayırmaların (aynı AllocationBase'e ait bölgelerin toplamı) önceki ölçümle farkı:
 * yeni, kalkan ya da 4 MB'tan fazla değişen ayırmalar türü, sahibi ve ilk baytlarıyla
 * yazılır. Aç/kapat sırasında kimin büyük blok ayırıp bıraktığını gösterir. */
#define BIGMAP_MIN (4u << 20)
#define BIGMAP_MAX 512
typedef struct { uintptr_t base; uint32_t size, commit, type; } BigAlloc;
static BigAlloc g_big[BIGMAP_MAX];
static int g_nbig = -1;
static SRWLOCK g_bigLock = SRWLOCK_INIT;

static int big_snapshot(BigAlloc *out)
{
	SYSTEM_INFO si;
	GetSystemInfo(&si);
	uintptr_t hi = (uintptr_t)si.lpMaximumApplicationAddress;
	int n = 0;
	BigAlloc cur = {0, 0, 0, 0};
	MEMORY_BASIC_INFORMATION m;
	for (uintptr_t a = (uintptr_t)si.lpMinimumApplicationAddress; a < hi && VirtualQuery((void *)a, &m, sizeof m) == sizeof m;) {
		uintptr_t base = m.State == MEM_FREE ? 0 : (uintptr_t)m.AllocationBase;
		if (base != cur.base) {
			if (cur.base && cur.size >= BIGMAP_MIN && n < BIGMAP_MAX)
				out[n++] = cur;
			cur.base = base, cur.size = 0, cur.commit = 0, cur.type = m.Type;
		}
		if (base) {
			cur.size += (uint32_t)m.RegionSize;
			if (m.State == MEM_COMMIT)
				cur.commit += (uint32_t)m.RegionSize;
		}
		uintptr_t next = (uintptr_t)m.BaseAddress + m.RegionSize;
		if (next <= a)
			break;
		a = next;
	}
	if (cur.base && cur.size >= BIGMAP_MIN && n < BIGMAP_MAX)
		out[n++] = cur;
	return n;
}

static void big_describe(const BigAlloc *b, char *out, size_t cap)
{
	const char *type = b->type == MEM_IMAGE ? "image" : b->type == MEM_MAPPED ? "mapped" : "private";
	char owner[MAX_PATH] = "";
	if (b->type == MEM_IMAGE) {
		GetModuleFileNameA((HMODULE)b->base, owner, sizeof owner);
	} else if (b->type == MEM_MAPPED) {
		typedef DWORD (WINAPI *MappedName_t)(HANDLE, LPVOID, LPSTR, DWORD);
		MappedName_t f = (MappedName_t)(void *)GetProcAddress(GetModuleHandleA("kernel32.dll"), "K32GetMappedFileNameA");
		if (!f || !f(GetCurrentProcess(), (void *)b->base, owner, sizeof owner))
			strcpy(owner, "no file");
	}
	char head[40] = "";
	uint32_t w[4];
	SIZE_T got = 0; /* ReadProcessMemory: bölge bu arada bırakılmış olsa da güvenli */
	if (ReadProcessMemory(GetCurrentProcess(), (void *)b->base, w, sizeof w, &got) && got == sizeof w) {
		snprintf(head, sizeof head, " [%08X %08X %08X %08X]", (unsigned)w[0], (unsigned)w[1], (unsigned)w[2], (unsigned)w[3]);
	}
	const char *slash = strrchr(owner, '\\');
	snprintf(out, cap, "0x%08X %u MB (%u MB committed) %s%s%s%s", (unsigned)b->base, b->size >> 20, b->commit >> 20,
	         type, *owner ? " " : "", slash ? slash + 1 : owner, head);
}

static void big_diff(void)
{
	static BigAlloc now[BIGMAP_MAX];
	char d[MAX_PATH + 128];
	AcquireSRWLockExclusive(&g_bigLock);
	int n = big_snapshot(now);
	if (g_nbig < 0) {
		for (int i = 0; i < n; i++) {
			big_describe(&now[i], d, sizeof d);
			hdlog("  allocation %s", d);
		}
	} else {
		for (int i = 0; i < n; i++) {
			int j = 0;
			while (j < g_nbig && g_big[j].base != now[i].base)
				j++;
			big_describe(&now[i], d, sizeof d);
			if (j == g_nbig)
				hdlog("  + new %s", d);
			else if (now[i].size != g_big[j].size || now[i].commit + BIGMAP_MIN <= g_big[j].commit ||
			         g_big[j].commit + BIGMAP_MIN <= now[i].commit)
				hdlog("  ~ was %u MB (%u MB committed), now %s", g_big[j].size >> 20, g_big[j].commit >> 20, d);
		}
		for (int j = 0; j < g_nbig; j++) {
			int i = 0;
			while (i < n && now[i].base != g_big[j].base)
				i++;
			if (i == n) {
				big_describe(&g_big[j], d, sizeof d);
				hdlog("  - gone %s", d);
			}
		}
	}
	memcpy(g_big, now, (size_t)n * sizeof now[0]);
	g_nbig = n;
	ReleaseSRWLockExclusive(&g_bigLock);
}

static double ms_now(void) /* milliseconds */
{
	LARGE_INTEGER f, n;
	QueryPerformanceFrequency(&f), QueryPerformanceCounter(&n);
	return (double)n.QuadPart * 1000.0 / (double)f.QuadPart;
}

/* Model önbelleğindeki modeller ve bunların eskimiş (silinmeyi bekleyen) olanları.
 * Önbellek ana iş parçacığında değişir: yalnızca oradan (yenileme öncesi/sonrası) çağrılır. */
static void model_counts(int *all, int *stale)
{
	*all = *stale = 0;
	for (int b = 0; b < M2CACHE_NBUCKETS; b++)
		for (uint8_t *sh = *(uint8_t **)(ADDR_M2CACHE_BUCKETS + b * 4); sh && *all < 1000000; sh = *(uint8_t **)(sh + M2S_NEXT)) {
			++*all;
			if (sh[M2S_NAME] == M2_STALE_MARK)
				++*stale;
		}
}

static void memlog(const char *when)
{
	MemUsage u = mem_usage();
	uint8_t *dev = *(uint8_t **)ADDR_GX_DEVICE;
	hdlog("memory %s: %u/%u MB address space used, %u MB private, largest free block %u MB; game texture memory %u MB",
	      when, u.used, u.total, u.commit, u.largest, dev ? *(uint32_t *)(dev + GXDEV_TEXMEM) >> 20 : 0);
	if (strstr(when, "refresh")) {
		int all, stale;
		model_counts(&all, &stale);
		hdlog("  models cached %d, of them stale (waiting to be freed) %d; stale models freed right away so far %d", all, stale,
		      g_staleFreed);
	}
	if (g_debug && strcmp(when, "at start"))
		big_diff();
	if (u.largest < 64 || u.used > u.total / 100 * 92)
		hdlog("WARNING: the game's address space is nearly full; it may close with \"Not enough memory "
		      "resources\" (fewer HD packs, especially Ultra T/U, use less)");
}

/* Belirli aralıklarla ölçüm: ayrı bir iş parçacığı DLL'i bellekte tutardı; bunun yerine
 * her dosya aramasında süre dolmuş mu bakılır, ölçümü yalnızca süreyi ilk alan çağrı yapar. */
static volatile LONG g_memNext;
#ifdef HDS_IN_HELPER
static DWORD WINAPI memlog_work(void *unused)
{
	(void)unused;
	memlog("now");
	return 0;
}
#endif
static void mem_tick(void)
{
	LONG next = g_memNext;
	DWORD now = GetTickCount();
	if ((LONG)(now - (DWORD)next) >= 0 &&
	    InterlockedCompareExchange(&g_memNext, (LONG)(now + (g_debug ? 60000u : 300000u)), next) == next) {
#ifdef HDS_IN_HELPER /* this DLL stays for good: the walk (11 ms with 20,000 pieces) can go beside the game */
		if (!g_debug && QueueUserWorkItem(memlog_work, NULL, WT_EXECUTEDEFAULT))
			return;
#endif
		memlog("now");
	}
}

/* arşivin dosya adı (patch-A.mpq) ya da "-" (yok/silinmiş) */
static const char *arc_label(void *arc)
{
	if (!arc)
		return "-";
	const char *p = (const char *)arc + ARC_NAME, *b = p;
	for (; *p; p++)
		if (*p == '\\' || *p == '/')
			b = p + 1;
	return b;
}

/* --- server check ------------------------------------------------------------
 * HD Switch works on every server except the ones listed here (Capycraft, Ravencraft).
 * The realm list address (realmList CVar, which the game loads from realmlist.wtf)
 * must not be in a listed domain, and the selected realm (realmName CVar) must not
 * be one of their realms: a login proxy (local address) or a bare IPv4 address
 * hides the domain, the realm name still tells. OctoWoW's own domain and realms
 * are always allowed. Names are compared as salted hashes, so the DLL holds no
 * plain domain or realm name to edit. On a listed server the DLL locks itself:
 * every pack stays as installed (on), the saved selection is not applied and the
 * Lua API refuses changes. */
#define ADDR_CVAR_REALMLIST 0x00C2812Cu /* CVar* realmList (0x5AB680) */
#define ADDR_CVAR_REALMNAME 0x00C28130u /* CVar* realmName (0x5AB7D0) */
#define CVAR_VALUE          0x20        /* const char* current value */
#define NAME_HASH_SEED      0x6B1D93E5u
static const uint32_t OK_DOMAIN = 0x8ECA3A76u;
static const uint32_t OK_REALMS[] = {0x6C77EC91u, 0xE560D97Cu, 0xD5B3393Cu};
static const uint32_t BLOCKED_DOMAINS[] = {0x7B636D6Au, 0x93752FF1u};
static const uint32_t BLOCKED_REALMS[] = {0xF9D6C9E7u, 0x27ADA730u, 0x87B95FE4u, 0x3B09DC4Eu};
static volatile LONG g_locked;      /* 1: a listed server */
static char g_fileHost[128], g_fileRealm[64]; /* from realmlist.wtf / Config.wtf at startup */

static uint32_t name_hash(const char *s, size_t n)
{
	uint32_t h = NAME_HASH_SEED;
	for (size_t i = 0; i < n && s[i]; i++) {
		unsigned char c = (unsigned char)s[i];
		if (c >= 'A' && c <= 'Z')
			c += 32;
		h = (h ^ c) * 0x01000193u;
	}
	return h;
}

/* "host[:port]" -> host, lower case, without quotes/spaces */
static void host_of(const char *in, char *out, size_t size)
{
	size_t n = 0;
	while (*in == ' ' || *in == '"')
		in++;
	for (; *in && *in != ':' && *in != '"' && *in != ' ' && *in != '\r' && *in != '\n' && n + 1 < size; in++)
		out[n++] = (char)((*in >= 'A' && *in <= 'Z') ? *in + 32 : *in);
	out[n] = 0;
}

static int hash_listed(uint32_t h, const uint32_t *list, size_t n)
{
	for (size_t i = 0; i < n; i++)
		if (h == list[i])
			return 1;
	return 0;
}

/* hash of the last two labels ("name.tld"), 0 if there is no dot */
static uint32_t domain_hash(const char *h)
{
	const char *last = strrchr(h, '.'), *dom = h;
	if (!last)
		return 0;
	for (const char *p = h; p < last; p++)
		if (*p == '.')
			dom = p + 1;
	return name_hash(dom, strlen(dom));
}

/* 1: allowed. An unknown address or a realm not chosen yet is allowed. */
static int server_verdict(const char *address, const char *realm)
{
	char host[128] = "";
	if (address)
		host_of(address, host, sizeof host);
	uint32_t dom = domain_hash(host);
	if (dom == OK_DOMAIN)
		return 1;
	if (hash_listed(dom, BLOCKED_DOMAINS, sizeof BLOCKED_DOMAINS / sizeof BLOCKED_DOMAINS[0]))
		return 0;
	if (realm && realm[0]) {
		uint32_t r = name_hash(realm, strlen(realm));
		if (!hash_listed(r, OK_REALMS, sizeof OK_REALMS / sizeof OK_REALMS[0]) &&
		    hash_listed(r, BLOCKED_REALMS, sizeof BLOCKED_REALMS / sizeof BLOCKED_REALMS[0]))
			return 0;
	}
	return 1;
}

static const char *cvar_value(uintptr_t global)
{
	uint8_t *cv = *(uint8_t **)global;
	return cv ? *(const char **)(cv + CVAR_VALUE) : NULL;
}

static int server_ok_now(void)
{
	const char *host = cvar_value(ADDR_CVAR_REALMLIST), *realm = cvar_value(ADDR_CVAR_REALMNAME);
	return server_verdict(host ? host : g_fileHost, realm ? realm : g_fileRealm);
}

/* value of `set <key> "<value>"` in a WTF file (case-insensitive key) */
static void wtf_value(const char *path, const char *key, char *out, size_t size)
{
	char line[512];
	size_t klen = strlen(key);
	FILE *f = fopen(path, "r");
	out[0] = 0;
	if (!f)
		return;
	while (fgets(line, sizeof line, f)) {
		char *p = line;
		while (*p == ' ' || *p == '\t')
			p++;
		if (_strnicmp(p, "set ", 4))
			continue;
		p += 4;
		while (*p == ' ')
			p++;
		if (_strnicmp(p, key, klen) || (p[klen] != ' ' && p[klen] != '\t'))
			continue;
		p += klen;
		while (*p == ' ' || *p == '\t')
			p++;
		if (*p == '"')
			p++;
		size_t n = 0;
		while (*p && *p != '"' && *p != '\r' && *p != '\n' && n + 1 < size)
			out[n++] = *p++;
		out[n] = 0;
	}
	fclose(f);
}

/* game folder: the DLL lives in <game>\mods\ */
static void game_path(char *out, size_t size, const char *file)
{
	char dir[MAX_PATH];
	snprintf(dir, sizeof dir, "%s", g_dir);
	size_t n = strlen(dir);
	if (n >= 5 && !_stricmp(dir + n - 5, "mods\\"))
		dir[n - 5] = 0;
	snprintf(out, size, "%s%s", dir, file);
}

static void read_server_files(void)
{
	char path[MAX_PATH + 64];
	game_path(path, sizeof path, "realmlist.wtf");
	wtf_value(path, "realmlist", g_fileHost, sizeof g_fileHost);
	game_path(path, sizeof path, "WTF\\Config.wtf");
	if (!g_fileHost[0])
		wtf_value(path, "realmList", g_fileHost, sizeof g_fileHost);
	wtf_value(path, "realmName", g_fileRealm, sizeof g_fileRealm);
}

/* --- update check -------------------------------------------------------------------
 * Once per game start, a few seconds after loading, a background thread asks
 * GitHub for the latest release tag. Nothing about the player is sent; only a
 * strict "digits and dots" tag is accepted, and the download link shown to the
 * player is fixed in the addon, never taken from the answer. [HDToggle]
 * updatecheck=0 in HDToggle.ini turns it off; it never runs when locked. */
#define UPDATE_URL "https://api.github.com/repos/fmustafayaman/OctoWoW-HD-Switch/releases/latest"
static volatile LONG g_updateDone;  /* 1: the check finished (successfully or not) */
static char g_latest[16];           /* newer version than this one, "" if none */

/* "1", "1.2" or "1.2.3" (up to 3 digits each) -> comparable number; -1 if malformed */
#ifndef HDS_IN_HELPER
static void ini_path_early(char *out, size_t size);
static long version_number(const char *v)
{
	long parts[3] = {0, 0, 0};
	int n = 0, digits = 0;
	for (const char *p = v;; p++) {
		if (*p >= '0' && *p <= '9') {
			if (++digits > 3)
				return -1;
			parts[n] = parts[n] * 10 + (*p - '0');
		} else if (*p == '.' || !*p) {
			if (!digits)
				return -1;
			n++, digits = 0;
			if (!*p)
				break;
			if (n == 3)
				return -1;
		} else {
			return -1;
		}
	}
	return parts[0] * 1000000 + parts[1] * 1000 + parts[2];
}

/* tag value from a GitHub release JSON: "tag_name":"v1.2.3" -> "1.2.3" */
static int parse_tag(const char *json, char *out, size_t size)
{
	const char *p = strstr(json, "\"tag_name\"");
	if (!p || !(p = strchr(p + 10, ':')))
		return 0;
	while (*++p == ' ')
		;
	if (*p++ != '"')
		return 0;
	if (*p == 'v' || *p == 'V')
		p++;
	size_t n = 0;
	while (p[n] && p[n] != '"' && n + 1 < size)
		n++;
	if (p[n] != '"' || !n)
		return 0;
	memcpy(out, p, n);
	out[n] = 0;
	return version_number(out) >= 0;
}

static DWORD WINAPI update_thread(void *arg) /* arg: this DLL, referenced for the thread's lifetime */
{
	char path[MAX_PATH + 32], url[300], buf[16384], tag[16];
	ini_path_early(path, sizeof path);
	GetPrivateProfileStringA("HDToggle", "updateurl", UPDATE_URL, url, sizeof url, path);
	Sleep(GetPrivateProfileIntA("HDToggle", "updatedelay", 5000, path));
	HINTERNET net = InternetOpenA("HDToggle/" HDT_VERSION, INTERNET_OPEN_TYPE_PRECONFIG, NULL, NULL, 0);
	HINTERNET req = NULL;
	DWORD got = 0, n = 0;
	if (net) {
		DWORD ms = 8000;
		InternetSetOptionA(net, INTERNET_OPTION_CONNECT_TIMEOUT, &ms, sizeof ms);
		InternetSetOptionA(net, INTERNET_OPTION_RECEIVE_TIMEOUT, &ms, sizeof ms);
		req = InternetOpenUrlA(net, url, "Accept: application/vnd.github+json\r\n", (DWORD)-1,
		                       INTERNET_FLAG_RELOAD | INTERNET_FLAG_NO_CACHE_WRITE | INTERNET_FLAG_NO_COOKIES |
		                       INTERNET_FLAG_NO_UI | (strncmp(url, "https:", 6) ? 0 : INTERNET_FLAG_SECURE), 0);
	}
	if (req)
		while (got + 1 < sizeof buf && InternetReadFile(req, buf + got, sizeof buf - 1 - got, &n) && n)
			got += n;
	buf[got] = 0;
	if (req)
		InternetCloseHandle(req);
	if (net)
		InternetCloseHandle(net);
	if (!got || !parse_tag(buf, tag, sizeof tag)) {
		hdlog("update check: no answer (%lu)", req ? 0ul : GetLastError());
	} else if (version_number(tag) > version_number(HDT_VERSION)) {
		snprintf(g_latest, sizeof g_latest, "%s", tag);
		hdlog("update check: version %s is available (this is %s)", tag, HDT_VERSION);
	} else {
		hdlog("update check: up to date (%s)", HDT_VERSION);
	}
	InterlockedExchange(&g_updateDone, 1);
	FreeLibraryAndExitThread((HMODULE)arg, 0);
	return 0;
}
#endif

/* --- ayar dosyası ---------------------------------------------------------- */
static int letter_bit(char c)
{
	if (c >= 'a' && c <= 'z')
		c -= 32;
	if (c < 'A' || c > 'Z' || strchr(PROTECTED, c))
		return -1;
	return c - 'A';
}

static void mask_to_letters(LONG mask, char *out)
{
	int n = 0;
	for (int i = 0; i < 26; i++)
		if (mask & (1L << i))
			out[n++] = (char)('A' + i);
	out[n] = 0;
}

static void ini_path(char *out, size_t size, const char *file)
{
	snprintf(out, size, "%s%s", g_dir, file);
}

#ifndef HDS_IN_HELPER
static void ini_path_early(char *out, size_t size) { ini_path(out, size, HDS_FILE ".ini"); }
#endif

static void load_settings(void)
{
	char path[MAX_PATH + 32], buf[64];
	LONG mask = 0;
	ini_path(path, sizeof path, HDS_FILE ".ini");
	GetPrivateProfileStringA("HDToggle", "off", "", buf, sizeof buf, path);
	if (g_locked)
		buf[0] = 0; /* listed server: everything stays as installed */
	for (char *p = buf; *p; p++) {
		int b = letter_bit(*p);
		if (b >= 0)
			mask |= 1L << b;
	}
	InterlockedExchange(&g_offMask, mask);
	InterlockedExchange(&g_wantMask, mask);
	g_appliedMask = mask;
	g_debug = (int)GetPrivateProfileIntA("HDToggle", "debug", 0, path);
	dbg_reset_budget();
}

static void save_settings(void)
{
	char path[MAX_PATH + 32], letters[27];
	ini_path(path, sizeof path, HDS_FILE ".ini");
	mask_to_letters(g_wantMask, letters);
	WritePrivateProfileStringA("HDToggle", "off", letters, path);
}

/* --- Storm arşiv listesi ----------------------------------------------- */
typedef struct {
	void *arc;
	int bit; /* paket harfi biti, paket değilse -1 */
	int prio;
} ArcInfo;

/* Data\patch-X.mpq -> X'in biti; diğerleri -1 */
/* Next to DMorph a plain letter only counts when it is one of the supported Project Reforged files (by size): the
 * same letters are used by login screens (Patch-c, patch-l) and a lava pack (patch-W). */
#ifdef HDS_IN_HELPER
static int plain_ok(const char *path, int bit)
{
	static const struct { char letter; uint32_t size; } KNOWN[] = {
		{'A', 1748152913u}, {'B', 1608961816u}, {'C', 2083036611u}, {'D', 1648472586u}, {'E', 719685533u},
		{'G', 774538222u}, {'I', 162091469u}, {'M', 438564005u}, {'P', 7272085u}, {'S', 262721653u},
		{'T', 541957195u}, {'T', 499342621u}, {'U', 1662548731u},
		{'F', 55948859u}, {'H', 30430255u}, {'O', 9315256u}, {'V', 15515u}, {'X', 51658668u}, {'Z', 287750u},
	};
	WIN32_FILE_ATTRIBUTE_DATA d;
	if (!GetFileAttributesExA(path, GetFileExInfoStandard, &d) || d.nFileSizeHigh)
		return 0;
	for (size_t i = 0; i < sizeof KNOWN / sizeof KNOWN[0]; i++)
		if (KNOWN[i].letter == 'A' + bit && KNOWN[i].size == d.nFileSizeLow)
			return 1;
	return 0;
}
#else
#define plain_ok NULL
#endif

/* Called with the archive lock held. The answer is kept per archive: every file the game opens asks for all of them. */
static int archive_bit(const void *arc, const char *path)
{
	static struct { const void *arc; int bit; char path[MAX_PATH]; } seen[MAX_ARCHIVES];
	static int n;
	for (int i = 0; i < n; i++)
		if (seen[i].arc == arc) {
			if (strcmp(seen[i].path, path) != 0) {
				snprintf(seen[i].path, sizeof seen[i].path, "%s", path);
				seen[i].bit = PackBit(path, plain_ok);
			}
			return seen[i].bit;
		}
	int bit = PackBit(path, plain_ok);
	if (n < MAX_ARCHIVES) {
		seen[n].arc = arc;
		seen[n].bit = bit;
		snprintf(seen[n].path, sizeof seen[n].path, "%s", path);
		n++;
	}
	return bit;
}

/* Listenin anlık kopyası (öncelik sırasıyla). Kilit yalnızca okuma boyunca
 * tutulur; arama çağrıları kilitsiz yapılır (Storm her tutamacı zaten
 * listeye karşı doğruluyor). */
static int snapshot(ArcInfo *out, int max)
{
	int n = 0;
	EnterCriticalSection((LPCRITICAL_SECTION)ADDR_ARCHIVE_LOCK);
	uintptr_t a = *(uintptr_t *)ADDR_ARCHIVE_HEAD;
	while (a && !(a & 1) && n < max) {
		out[n].arc = (void *)a;
		out[n].bit = archive_bit((const void *)a, (const char *)(a + ARC_NAME));
		out[n].prio = *(int *)(a + ARC_PRIO);
		n++;
		a = *(uintptr_t *)(a + ARC_NEXT);
	}
	LeaveCriticalSection((LPCRITICAL_SECTION)ADDR_ARCHIVE_LOCK);
	return n;
}

/* Tek arşivde arama: 0 yok, 1 var, 3 bu arşivde "silindi" işareti var
 * (yamalar dosya silebilir; Storm genel aramada bunu "yok" diye bitirir). */
static int archive_lookup(void *arc, const char *name)
{
	int r = g_stormSearch(arc, name, 0, 0, 0, 0, 0);
	return r == 1 || r == 3 ? r : 0;
}

/* --- which archives hold a file: remembered (2 Jan 2027) ------------------------------
 * Once a pack was off, every file the game opens asked up to 21 HD archives, and a refresh asked the same names
 * again and again. What an archive holds never changes, so each name is asked once: which HD letters hold it, and
 * the archives that hold it in the game's order ("deleted" marks too), down to the first one that is no HD pack.
 * Which of them counts follows from the switches each time, so switching needs no clearing.
 * A name is known by the three hashes Storm itself looks it up with (0x654B90, 0x654BE0, 0x6530D0): two names with
 * the same three are the same file for the game as well. The list is read under Storm's own lock, which also guards
 * the memory; the questions to Storm are asked outside it. Archives opened or closed: everything starts over. */
typedef struct {
	LONG packs;      /* letters (bits) whose archives hold the file */
	int n;           /* in[]: holders in the game's order, filled only when packs != 0 */
	struct { void *arc; int bit, r; } in[MAX_ARCHIVES]; /* r: 1 there, 3 marked deleted */
} Holders;
#define NAME_WAYS    4
#define NAME_SETS    4096
#define NAME_HOLDERS 8
typedef struct {
	uint32_t key[3];
	uint32_t packs;
	uint16_t epoch; /* 0: empty */
	uint8_t n, deleted;
	uint8_t arc[NAME_HOLDERS];
	uint32_t unused;
} NameEntry;        /* 32 bytes, 512 KB in all; taken once a pack is off */
static NameEntry *g_names;
static uint8_t g_nameNext[NAME_SETS]; /* the place in each set that is overwritten next */
static uint32_t g_hashTab[3][256];    /* the part of Storm's table that name lookups use */
static struct { uint32_t sig[2]; int n; uint16_t epoch; void *arc[MAX_ARCHIVES]; signed char bit[MAX_ARCHIVES]; } g_arcs;
static uint32_t g_nameAsked, g_nameHits;

static void name_table_init(void)
{
	uint32_t seed = 0x00100001u;
	for (int i = 0; i < 256; i++)
		for (int k = 0; k < 5; k++) { /* Storm's table has five columns, the first three are for names */
			seed = (seed * 125 + 3) % 0x2AAAAB;
			uint32_t hi = (seed & 0xFFFF) << 16;
			seed = (seed * 125 + 3) % 0x2AAAAB;
			if (k < 3)
				g_hashTab[k][i] = hi | (seed & 0xFFFF);
		}
}

/* 0: a letter outside ASCII is in it (the game's own upper case decides there), ask Storm */
static int name_key(const char *name, uint32_t key[3])
{
	uint32_t h[3] = {0x7FED7FEDu, 0x7FED7FEDu, 0x7FED7FEDu}, s[3] = {0xEEEEEEEEu, 0xEEEEEEEEu, 0xEEEEEEEEu};
	int plain = 1;
	for (; *name; name++) {
		uint32_t c = (uint8_t)*name;
		if (c >= 'a' && c <= 'z')
			c -= 32;
		else if (c == '/')
			c = '\\';
		plain &= c < 0x80;
		for (int k = 0; k < 3; k++) {
			h[k] = g_hashTab[k][c] ^ (s[k] + h[k]);
			s[k] += c + h[k] + s[k] * 32 + 3;
		}
	}
	key[0] = h[0], key[1] = h[1], key[2] = h[2];
	return plain;
}

#define ARC_FILE    0x140 /* open file */
#define ARC_HASHES  0x164 /* places in the name table, a power of two */
#define ARC_GROUP   0x170 /* several archives behind one (not used by the game) */
#define ARC_BASE    0x174 /* archive this one patches, and +0x178 the folder in it (not used by the game) */
#define ARC_TABLE   0x294 /* name table, 16 bytes each: two hashes, language, block */
#define ARC_CLOSED  0x298

/* With Storm's lock held. 0: surely not in this archive, its name table says so; 1: ask Storm. */
static int may_hold(const uint8_t *arc, const uint32_t key[3])
{
	const uint32_t *tab = *(const uint32_t *const *)(arc + ARC_TABLE);
	uint32_t count = *(const uint32_t *)(arc + ARC_HASHES);
	if (!tab || !count || (count & (count - 1)) || *(void *const *)(arc + ARC_GROUP) || *(void *const *)(arc + ARC_BASE) ||
	    arc[ARC_BASE + 4])
		return 1;
	uint32_t i = key[0] & (count - 1);
	for (uint32_t k = 0; k < count; k++, i = (i + 1) & (count - 1)) {
		const uint32_t *e = tab + i * 4;
		if (e[3] == 0xFFFFFFFFu)
			return 0;
		if (e[0] == key[1] && e[1] == key[2] && e[3] != 0xFFFFFFFEu)
			return 1;
	}
	return 0;
}

/* With Storm's lock held: is the archive list the one we remember for? Reads it again when it isn't. */
static void archives_check(void)
{
	uint32_t a = 0x811C9DC5u, b = 0;
	int n = 0;
	for (uintptr_t p = *(uintptr_t *)ADDR_ARCHIVE_HEAD; p && !(p & 1) && n < MAX_ARCHIVES; p = *(uintptr_t *)(p + ARC_NEXT), n++) {
		a = (a ^ (uint32_t)p) * 0x01000193u;
		a = (a ^ *(uint32_t *)(p + ARC_FILE)) * 0x01000193u;
		a = (a ^ *(uint32_t *)(p + ARC_PRIO)) * 0x01000193u;
		b = (b + *(uint32_t *)(p + ARC_TABLE) + *(uint32_t *)(p + ARC_CLOSED)) * 0x9E3779B1u + *(uint32_t *)(p + ARC_HASHES);
	}
	if (g_arcs.epoch && g_arcs.sig[0] == a && g_arcs.sig[1] == b && g_arcs.n == n)
		return;
	n = 0;
	for (uintptr_t p = *(uintptr_t *)ADDR_ARCHIVE_HEAD; p && !(p & 1) && n < MAX_ARCHIVES; p = *(uintptr_t *)(p + ARC_NEXT), n++) {
		g_arcs.arc[n] = (void *)p;
		g_arcs.bit[n] = (signed char)archive_bit((const void *)p, (const char *)(p + ARC_NAME));
	}
	g_arcs.sig[0] = a, g_arcs.sig[1] = b, g_arcs.n = n;
	if (!++g_arcs.epoch) { /* 65,535 changes of the list: start clean */
		g_arcs.epoch = 1;
		if (g_names)
			memset(g_names, 0, NAME_SETS * NAME_WAYS * sizeof *g_names);
	}
}

static void holders(const char *name, Holders *h)
{
	LPCRITICAL_SECTION lock = (LPCRITICAL_SECTION)ADDR_ARCHIVE_LOCK;
	void *ask[MAX_ARCHIVES];
	signed char bits[MAX_ARCHIVES];
	uint8_t at[MAX_ARCHIVES], got[MAX_ARCHIVES];
	uint32_t key[3];
	int plain = name_key(name, key), n = 0;
	h->packs = 0, h->n = 0;

	EnterCriticalSection(lock);
	archives_check();
	if (!g_names) /* only from here on, so a game that never switches anything off doesn't carry it */
		g_names = VirtualAlloc(NULL, NAME_SETS * NAME_WAYS * sizeof *g_names, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
	uint32_t set = (key[0] ^ key[1] >> 7) & (NAME_SETS - 1);
	g_nameAsked++;
	for (NameEntry *e = g_names ? g_names + set * NAME_WAYS : NULL, *end = e + NAME_WAYS; g_names && e < end; e++) {
		if (e->epoch != g_arcs.epoch || e->key[0] != key[0] || e->key[1] != key[1] || e->key[2] != key[2])
			continue;
		h->packs = (LONG)e->packs, h->n = e->n;
		for (int i = 0; i < e->n; i++) {
			h->in[i].arc = g_arcs.arc[e->arc[i]];
			h->in[i].bit = g_arcs.bit[e->arc[i]];
			h->in[i].r = e->deleted >> i & 1 ? 3 : 1;
		}
		g_nameHits++;
		LeaveCriticalSection(lock);
		return;
	}
	uint16_t epoch = g_arcs.epoch;
	for (int i = 0; i < g_arcs.n; i++) /* the HD packs first: most files are in none of them */
		if (g_arcs.bit[i] >= 0 && (!plain || may_hold(g_arcs.arc[i], key)))
			ask[n] = g_arcs.arc[i], bits[n] = g_arcs.bit[i], n++;
	LeaveCriticalSection(lock);

	for (int i = 0; i < n; i++)
		if (archive_lookup(ask[i], name))
			h->packs |= 1L << bits[i];
	if (h->packs) {
		EnterCriticalSection(lock);
		archives_check();
		if (epoch != g_arcs.epoch)
			epoch = 0; /* an archive came or went in between: answer, but don't remember */
		n = 0;
		for (int i = 0; i < g_arcs.n; i++)
			if (!plain || may_hold(g_arcs.arc[i], key))
				ask[n] = g_arcs.arc[i], bits[n] = g_arcs.bit[i], at[n] = (uint8_t)i, n++;
		LeaveCriticalSection(lock);
		for (int i = 0; i < n; i++) {
			int r = archive_lookup(ask[i], name);
			if (!r)
				continue;
			h->in[h->n].arc = ask[i], h->in[h->n].bit = bits[i], h->in[h->n].r = r;
			got[h->n++] = at[i];
			if (bits[i] < 0)
				break; /* always open: nothing below it can ever be asked for */
		}
	}
	if (h->n > NAME_HOLDERS)
		return; /* doesn't fit, asked again next time */
	EnterCriticalSection(lock);
	if (g_names && epoch == g_arcs.epoch) {
		NameEntry *s = g_names + set * NAME_WAYS, *e = NULL;
		for (int i = 0; i < NAME_WAYS; i++) {
			if (s[i].epoch == epoch && s[i].key[0] == key[0] && s[i].key[1] == key[1] && s[i].key[2] == key[2])
				e = &s[i]; /* another thread was faster */
			else if (!e && s[i].epoch != epoch)
				e = &s[i];
		}
		if (!e)
			e = &s[g_nameNext[set]++ & (NAME_WAYS - 1)];
		e->key[0] = key[0], e->key[1] = key[1], e->key[2] = key[2];
		e->packs = (uint32_t)h->packs, e->n = (uint8_t)h->n, e->deleted = 0;
		for (int i = 0; i < h->n; i++) {
			e->arc[i] = got[i];
			if (h->in[i].r == 3)
				e->deleted |= (uint8_t)(1u << i);
		}
		e->epoch = epoch;
	}
	LeaveCriticalSection(lock);
}

/* Genel aramada dosyanın okunacağı arşivi seçer. NULL: doğal genel arama
 * aynen kalsın; aksi halde istek o arşive yönlendirilir. */
static void *resolve_in(const Holders *h, LONG mask)
{
	/* 1) Kapalı paketlerden birinde (dosya ya da silme işareti olarak) var mı?
	 *    Yoksa hiçbir şey değişmez. */
	if (!(h->packs & mask))
		return NULL;
	/* Z, diğer paketlerin DBC'lerini birleştiren yamadır (ör. C+O'nun
	 * CreatureModelData'sı, S'nin SoundEntries'i): aynı dosyayı içeren bir paket
	 * kapalıysa Z'nin birleşik sürümü de geçersizdir. H ve V (düzeltmeler) de aynı:
	 * düzelttiği dosyanın paketi kapalıysa düzeltilmiş kopya da atlanır. */
	mask |= (1L << MERGE_PACK_BIT) | FIX_PACKS;

	/* 2) Öncelik sırasıyla ilk sahibi bul. Açık bir arşivse doğal sonuç
	 *    zaten doğru; kapalıysa bir alttaki açık sahibe yönlendir (o arşivde
	 *    silme işareti varsa sonuç da "yok" olur, tıpkı paket hiç yokmuş gibi).
	 *    Açık sahip yoksa dosya yalnızca pakette var: yine paketten okunur. */
	for (int i = 0; i < h->n; i++)
		if (h->in[i].bit < 0 || !(mask & (1L << h->in[i].bit)))
			return i ? h->in[i].arc : NULL;
	return NULL;
}

static void *resolve(const char *name, LONG mask)
{
	Holders h;
	holders(name, &h);
	return resolve_in(&h, mask);
}

/* --- arama kancası ------------------------------------------------------- */
static volatile LONG g_everOff, g_frontState;
static void front_ensure(void);
static int search_known(const Holders *known, void *arc, const char *name, uint32_t a1, uint32_t a2, uint32_t a3, uint32_t a4,
                        uint32_t a5)
{
	LONG mask = g_offMask;
	if (!g_frontState && !InterlockedExchange(&g_frontState, 1))
		front_ensure();
	mem_tick();
	/* VanillaHelpers would enlarge DMorph's already doubled skin again (patch-U carries this file) */
	if (!arc && g_minScale > 0 && name && !_stricmp(name, "VanillaHelpers\\ResizeCharacterSkin.txt"))
		return 0;
	if (!arc && mask && name && *name) {
		Holders own;
		if (!known)
			holders(name, &own), known = &own;
		arc = resolve_in(known, mask);
		if (arc)
			dbg2("file %s -> %s (a pack that has it is off)", name, arc_label(arc));
	}
	return g_stormSearch(arc, name, a1, a2, a3, a4, a5);
}

static int __fastcall hook_search(void *arc, const char *name, uint32_t a1, uint32_t a2,
                                  uint32_t a3, uint32_t a4, uint32_t a5)
{
	return search_known(NULL, arc, name, a1, a2, a3, a4, a5);
}

/* --- a file-lookup cache in front of us (1 Jan 2027) --------------------------------
 * ducielperf.dll (filecache=1, its default) hooks the same search after us and remembers
 * which archive a file came from: with a pack switched off it went on answering with the
 * HD copy, so the log said "off" and the picture stayed HD. Our entry therefore goes in
 * front of such a hook. Once a pack has been off in this session, files an HD pack has
 * never go through the other hook again (it may remember either copy); all other files
 * still do and keep its speed. */
static int patch_bytes(uintptr_t addr, const void *bytes, size_t len);
static StormSearch_t g_prevSearch;  /* the other DLL's hook behind ours, or NULL */
static volatile LONG g_everOff, g_frontState; /* 0 not looked yet, 1 in front / nobody else there */

static int __fastcall hook_front(void *arc, const char *name, uint32_t a1, uint32_t a2,
                                 uint32_t a3, uint32_t a4, uint32_t a5)
{
	if (g_offMask)
		g_everOff = 1;
	if (!arc && name && *name) {
		if (g_minScale > 0 && !_stricmp(name, "VanillaHelpers\\ResizeCharacterSkin.txt"))
			return hook_search(arc, name, a1, a2, a3, a4, a5);
		if (g_everOff) {
			Holders h;
			holders(name, &h);
			if (h.packs)
				return search_known(&h, arc, name, a1, a2, a3, a4, a5);
		}
	}
	return g_prevSearch(arc, name, a1, a2, a3, a4, a5);
}

static void *search_entry_target(void)
{
	const uint8_t *p = (const uint8_t *)ADDR_STORM_SEARCH;
	return p[0] == 0xE9 ? (void *)(ADDR_STORM_SEARCH + 5 + *(const int32_t *)(p + 1)) : NULL;
}

/* Called at the first file search (every DLL is loaded by then) and at every switch. Goes in front
 * once only: a DLL that hooks after that keeps our entry behind it, taking its place would loop. */
static void front_ensure(void)
{
	static LONG warned;
	void *t = search_entry_target();
	if (t == (void *)hook_search || t == (void *)hook_front)
		return;
	if (!t || g_prevSearch) {
		if (!InterlockedExchange(&warned, 1))
			hdlog("file search: another DLL changed it after us, switching packs off may not show");
		return;
	}
	g_prevSearch = (StormSearch_t)t;
	int32_t rel = (int32_t)((uintptr_t)hook_front - (ADDR_STORM_SEARCH + 5));
	patch_bytes(ADDR_STORM_SEARCH + 1, &rel, 4);
	hdlog("file search: another DLL's hook (a file-lookup cache?) was in front, ours goes first now");
}

/* --- Lua API ----------------------------------------------------------------- */

/* HDPack_List() -> "A", true, "B", false, ...  (yüklü harfli paketler, harf sırasıyla) */
static int enforce_server(void);

static int __fastcall lua_HDPack_List(void *L)
{
	if (!enforce_server())
		return 0;
	ArcInfo list[MAX_ARCHIVES];
	int n = snapshot(list, MAX_ARCHIVES), count = 0;
	LONG mask = g_wantMask;
	for (int b = 0; b < 26; b++) {
		if (strchr(PROTECTED, 'A' + b))
			continue;
		for (int i = 0; i < n; i++) {
			if (list[i].bit != b)
				continue;
			char s[2] = {(char)('A' + b), 0};
			lua_pushstring(L, s);
			lua_pushboolean(L, !(mask & (1L << b)));
			count += 2;
			break;
		}
	}
	return count;
}

/* HDPack_Set("B", 0|1) -> true | nil */
static int __fastcall lua_HDPack_Set(void *L)
{
	const char *s = lua_gettop(L) >= 2 ? lua_tostring(L, 1) : NULL;
	int b = s && s[0] && !s[1] ? letter_bit(s[0]) : -1;
	if (b < 0 || !g_hooksOk || !enforce_server()) {
		lua_pushnil(L);
		return 1;
	}
	int on = lua_tonumber(L, 2) != 0;
	LONG old, val;
	do {
		old = g_wantMask;
		val = on ? old & ~(1L << b) : old | (1L << b);
	} while (InterlockedCompareExchange(&g_wantMask, val, old) != old);
	save_settings();
	hdlog("pack %c %s", 'A' + b, on ? "on" : "off");
	lua_pushboolean(L, 1);
	return 1;
}

/* HDPack_SetMany("BCD", "EG") -> how many changed | nil. The first are switched on, the second off; the choice is saved
 * and written to the log once. A letter in both is off. */
static int __fastcall lua_HDPack_SetMany(void *L)
{
	if (!g_hooksOk || !enforce_server()) {
		lua_pushnil(L);
		return 1;
	}
	LONG want[2] = {0, 0}, old, val;
	for (int i = 0; i < 2; i++)
		for (const char *s = lua_gettop(L) > i ? lua_tostring(L, i + 1) : NULL; s && *s; s++) {
			int b = letter_bit(*s);
			if (b >= 0)
				want[i] |= 1L << b;
		}
	do {
		old = g_wantMask;
		val = (old & ~want[0]) | want[1];
	} while (InterlockedCompareExchange(&g_wantMask, val, old) != old);
	if (val != old) {
		char on[27], off[27];
		save_settings();
		mask_to_letters(old & ~val, on), mask_to_letters(val & ~old, off);
		hdlog("packs on: %s, off: %s", *on ? on : "-", *off ? off : "-");
	}
	lua_pushnumber(L, __builtin_popcount((uint32_t)(val ^ old)));
	return 1;
}

/* HDPack_Memory() -> used, free, largest free block, limit (MB) | nil: the game's address space. Asked every 2 seconds
 * while a window shows it. Three of the numbers cost nothing; the largest free block means walking through the whole
 * memory, so that is done beside the game and the answer is the one of the last walk (the first call waits for it). */
static volatile LONG g_largestMB = -1, g_largestBusy;
static volatile LONG g_largestAt;
static DWORD WINAPI largest_work(void *unused)
{
	(void)unused;
	InterlockedExchange(&g_largestMB, (LONG)mem_usage().largest);
	InterlockedExchange(&g_largestAt, (LONG)GetTickCount());
	InterlockedExchange(&g_largestBusy, 0);
	return 0;
}

static int __fastcall lua_HDPack_Memory(void *L)
{
	MEMORYSTATUSEX m = {.dwLength = sizeof m};
	if (!GlobalMemoryStatusEx(&m)) {
		lua_pushnil(L);
		return 1;
	}
	if (g_largestMB < 0) {
		largest_work(NULL);
	} else if (GetTickCount() - (DWORD)g_largestAt > 1000 && !InterlockedExchange(&g_largestBusy, 1)) {
		if (!QueueUserWorkItem(largest_work, NULL, WT_EXECUTEDEFAULT))
			largest_work(NULL);
	}
	lua_pushnumber(L, (double)((m.ullTotalVirtual - m.ullAvailVirtual) >> 20));
	lua_pushnumber(L, (double)(m.ullAvailVirtual >> 20));
	lua_pushnumber(L, (double)g_largestMB);
	lua_pushnumber(L, (double)(m.ullTotalVirtual >> 20));
	return 4;
}

/* Dosyanın verilen seçimde okunacağı arşiv (NULL: bulunamadı / silinmiş). Only for a file that is in an HD pack. */
static void *owner_in(const Holders *h, LONG mask)
{
	void *a = resolve_in(h, mask);
	return a ? a : h->n && h->in[0].r == 1 ? h->in[0].arc : NULL;
}

/* 0: no pack in "changed" has the file; 1: one has, but it still comes from the same archive; 2: another one now */
static int file_moved(const char *name, LONG changed, LONG before, LONG now, void **was, void **will)
{
	Holders h;
	holders(name, &h);
	if (!(h.packs & changed))
		return 0;
	*was = owner_in(&h, before), *will = owner_in(&h, now);
	return *was != *will ? 2 : 1;
}

/* Eski GxTex nesnesini (old) yeni dokunun (fresh) tanımıyla yerinde yeniden
 * kurar. Nesnenin adresi değişmez: arayüz çizim grupları gibi GxTex
 * işaretçisini saklayan yerler aynı nesneyi kullanmaya devam eder. D3D
 * dokusu, oyunun doku kalitesi değişince yaptığı gibi bırakılır, yer tutucu
 * konur ve doku kirli işaretlenir; ilk kullanımda yeni boyutla yeniden
 * oluşturulup geri çağırmayla (dosyadan) doldurulur. */
static void rebuild_gxtex_in_place(uint8_t *old, const uint8_t *fresh)
{
	uint8_t *dev = *(uint8_t **)ADDR_GX_DEVICE;
	uint32_t before = ((GxTexSize_t)ADDR_GXDEV_TEXSIZE)(dev, old, -1, -1);
	void *d3d = *(void **)(old + GXTEX_D3D);
	if (d3d && !old[GXTEX_RECREATE])
		(*(void (__stdcall ***)(void *))d3d)[2](d3d); /* IUnknown::Release */
	memcpy(old + GXTEX_DESC, fresh + GXTEX_DESC, 7 * 4);
	int32_t *rect = (int32_t *)(old + GXTEX_RECT);
	rect[0] = 0, rect[1] = 0, rect[2] = *(int32_t *)(fresh + GXTEX_DESC + 4), rect[3] = *(int32_t *)(fresh + GXTEX_DESC);
	*(int16_t *)(old + GXTEX_W1A) = -1, *(int16_t *)(old + GXTEX_W1A + 2) = -1;
	*(void **)(old + GXTEX_D3D) = *(void **)(dev + GXDEV_TEXSTUB);
	old[GXTEX_RECREATE] = 1;
	old[GXTEX_FLAGSDIRTY] = 1;
	uint32_t after = ((GxTexSize_t)ADDR_GXDEV_TEXSIZE)(dev, old, -1, -1);
	*(uint32_t *)(dev + GXDEV_TEXMEM) += after - before;
	static const int32_t whole[4] = {0, 0, 0, 0};
	((GxTexDirty_t)ADDR_GXDEV_TEXDIRTY)(dev, old, whole, 0);
}

/* The temporary texture is a finished one: read, decoded, uploaded. The old object takes it over whole, so the file is
 * not read, decoded and uploaded a second time at the next draw. The old object keeps its address, its callback
 * (+0x40, +0x44) and its place in the device's list (+0x4C, +0x50); the temporary one leaves with the old picture, and
 * the game's own destroy (0x58AD60) does the counting.
 * The device sends a texture to Direct3D only when the state's value changes, and the value is the object's address:
 * a stage that holds this object would go on with the old picture. So it is told that the stage holds something else
 * (0x594150, which the game does for every state after a device reset).
 * 0: there is no finished texture (device lost, out of memory): rebuild_gxtex_in_place does it at the next draw. */
#ifndef SWAP_TEXTURES /* test_swap.c compares both ways */
#define SWAP_TEXTURES 1
#endif
#define ADDR_GXTEX_DESTROY   0x0058AD60u /* fastcall(gxTex) */
#define ADDR_GXDEV_FORGET    0x00594150u /* thiscall(device, state): send it again with the next draw */
#define GXDEV_STATES   0x2824 /* what the game wants: 24 bytes a state, the value first */
#define GXDEV_SENT     0x2830 /* what Direct3D has: 16 bytes a state */
#define GXSTATE_TEXTURE 0x17  /* stages 0 to 7: states 0x17 to 0x1E */
typedef void (__thiscall *GxDevForget_t)(void *dev, int state);
static int g_texSwapped;
static int adopt_gxtex(uint8_t *old, uint8_t *fresh)
{
	static const uint8_t part[][2] = {{0x00, 3}, {GXTEX_RECT, 16}, {GXTEX_W1A, 4}, {GXTEX_DESC, 28}, {GXTEX_D3D, 4}};
	uint8_t *dev = *(uint8_t **)ADDR_GX_DEVICE, keep[28];
	if (!SWAP_TEXTURES || fresh[GXTEX_DIRTY] || fresh[GXTEX_RECREATE] || !*(void **)(fresh + GXTEX_D3D))
		return 0;
	for (size_t i = 0; i < sizeof part / sizeof *part; i++) {
		uint8_t *a = old + part[i][0], *b = fresh + part[i][0];
		memcpy(keep, a, part[i][1]), memcpy(a, b, part[i][1]), memcpy(b, keep, part[i][1]);
	}
	uint8_t *want = *(uint8_t **)(dev + GXDEV_STATES), *sent = *(uint8_t **)(dev + GXDEV_SENT);
	for (int s = GXSTATE_TEXTURE; want && sent && s < GXSTATE_TEXTURE + 8; s++) {
		if (*(uint8_t **)(sent + s * 16) != old)
			continue;
		if (*(uint8_t **)(want + s * 24) == old)
			((GxDevForget_t)ADDR_GXDEV_FORGET)(dev, s);
		else /* on its way to another value already; it must not find the old one again */
			*(uintptr_t *)(sent + s * 16) = ~(uintptr_t)old;
	}
	((GxTexRelease_t)ADDR_GXTEX_DESTROY)(fresh);
	g_texSwapped++;
	return 1;
}

/* Does the file have all the smaller copies it promises? The first load uploads whatever lay in the buffer for a missing
 * one; the reload at the next draw completes them (MissingMips.h), so those pictures stay on that way. */
static int all_copies(const uint8_t *blp, uint32_t size)
{
	if (size < 148 || memcmp(blp, "BLP2", 4))
		return 0;
	uint32_t w = *(const uint32_t *)(blp + 12), h = *(const uint32_t *)(blp + 16);
	const uint32_t *sizes = (const uint32_t *)(blp + 84);
	uint32_t block = blp[10] ? 16 : 8; /* DXT1 or DXT3/5 */
	for (int i = 0; i < 16; i++) {
		if (!sizes[i] || (blp[8] == 2 && sizes[i] < (w + 3) / 4 * ((h + 3) / 4) * block))
			return 0;
		if (!blp[11] || (w <= 1 && h <= 1))
			return 1;
		w = w > 1 ? w / 2 : 1, h = h > 1 ? h / 2 : 1;
	}
	return 0;
}

/* Bir dokuyu yeni dosyasına göre yeniden kurar: dosya güncel seçimle okunur,
 * oyunun BLP işleme fonksiyonu geçici bir GxTex oluşturur (yeni boyut,
 * biçim, bayrak); tanımı eski GxTex'e aktarılır ve geçici olan bırakılır. */
static int reload_texture(uint8_t *tex)
{
	const char *name = (const char *)(tex + TEX_NAME);
	uint8_t *oldGx = *(uint8_t **)(tex + TEX_GX);
	void *h = NULL;
	if (!oldGx || !*(void **)ADDR_GX_DEVICE)
		return 0;
	if (!((SFile2Open_t)ADDR_SFILE2_OPEN)(0, name, (*(uint32_t *)(tex + TEX_FLAGS) & 2) != 0, &h) || !h)
		return 0;
	uint32_t hi = 0, size = ((SFile2Size_t)ADDR_SFILE2_SIZE)(h, &hi), got = 0;
	uint8_t *buf = size && !hi ? HeapAlloc(GetProcessHeap(), 0, size) : NULL;
	int ok = buf && ((SFile2Read_t)ADDR_SFILE2_READ)(h, buf, size, &got, 0, 0) && got == size;
	((SFile2Close_t)ADDR_SFILE2_CLOSE)(h);
	if (!ok) {
		if (buf)
			HeapFree(GetProcessHeap(), 0, buf);
		return 0;
	}
	uint32_t savedFlags = *(uint32_t *)(tex + TEX_FLAGS), savedGxFlags = *(uint32_t *)(tex + TEX_GXFLAG);
	*(uint32_t *)(tex + TEX_FLAGS) &= ~1u;
	*(uint32_t *)(tex + TEX_GXFLAG) &= ~0x40u;
	*(void **)(tex + TEX_GX) = NULL;
	void *fake[8] = {0};
	fake[1] = buf; /* yükleme nesnesinin +4'ü: dosya içeriği */
	*(void **)(tex + TEX_ASYNC) = fake;
	int r = ((TexProcess_t)ADDR_TEX_PROCESS)(tex);
	*(void **)(tex + TEX_ASYNC) = NULL;
	int whole = all_copies(buf, size);
	HeapFree(GetProcessHeap(), 0, buf);
	uint8_t *fresh = *(uint8_t **)(tex + TEX_GX);
	*(void **)(tex + TEX_GX) = oldGx;
	if (!r || !fresh) {
		/* işlenemedi: eski doku olduğu gibi kalsın */
		*(uint32_t *)(tex + TEX_FLAGS) = savedFlags;
		*(uint32_t *)(tex + TEX_GXFLAG) = savedGxFlags;
		return 0;
	}
	if (!whole || !adopt_gxtex(oldGx, fresh)) {
		rebuild_gxtex_in_place(oldGx, fresh);
		((GxTexRelease_t)ADDR_GXTEX_RELEASE)(fresh);
	}
	return 1;
}

/* Sahnedeki her karakterin modelini, oyunun görünüm değişikliğinde (şekil
 * değiştirme, binek, morph) kullandığı yolla baştan kurdurur: model dosyadan
 * güncel seçimle okunur, ten/saç/ekipman oyun tarafından yeniden uygulanır.
 * Oyunun kontrolü "görünüm değişti mi?" diye saklanan kaydı karşılaştırdığı
 * için, saklanan kaydın tek alanı farklı bir kopyası bir anlığına gösterilir;
 * yeniden kurma gerçek kaydı kendisi geri yazar. */
/* Is the object still in the object manager's list, with the given type?
 * Rebuilding one object can change others (the game may remove or replace
 * objects meanwhile), so every collected pointer is checked again right before
 * it is used; a stale or empty entry is skipped (it crashed at HDToggle+0x2998). */
static int scene_ready(void);
static int model_stale(uint8_t *model);
static const char *m2_name(uint8_t *sh);
static int g_skippedObjects;
static int object_alive(uint8_t *mgr, uint8_t *want, uint32_t typemask)
{
	uint8_t *m = *(uint8_t **)ADDR_OBJMGR;
	if (!want || !m || m != mgr)
		return 0;
	uintptr_t link = *(uintptr_t *)(m + OBJMGR_LINK);
	int guard = 0;
	for (uintptr_t o = *(uintptr_t *)(m + OBJMGR_FIRST); o && !(o & 1) && guard < 65536;
	     o = *(uintptr_t *)(o + link + 4), guard++) {
		if ((uint8_t *)o == want) {
			uint8_t *d = *(uint8_t **)(o + OBJ_DESC);
			return d && (*(uint32_t *)(d + 8) & typemask);
		}
	}
	return 0;
}

static int rebuild_units(void)
{
	uint8_t *mgr = *(uint8_t **)ADDR_OBJMGR;
	if (!mgr)
		return 0;
	static uint8_t *units[4096];
	int n = 0, done = 0;
	uintptr_t link = *(uintptr_t *)(mgr + OBJMGR_LINK);
	uintptr_t o = *(uintptr_t *)(mgr + OBJMGR_FIRST);
	while (o && !(o & 1) && n < 4096) {
		uint8_t *desc = *(uint8_t **)(o + OBJ_DESC);
		if (desc && (*(uint32_t *)(desc + 8) & TYPEMASK_UNIT))
			units[n++] = (uint8_t *)o;
		o = *(uintptr_t *)(o + link + 4);
	}
	static uint8_t fake[CDI_RECORD_SIZE];
	/* kameranın izlediği karakter (genellikle oyuncunun kendisi): dünya çerçevesi -> kamera -> +0x88 GUID */
	uint8_t *wf = *(uint8_t **)ADDR_WORLDFRAME, *cam = wf ? *(uint8_t **)(wf + WORLDFRAME_CAMERA) : NULL;
	uint64_t camGuid = cam ? *(uint64_t *)(cam + CAMERA_TARGET) : 0;
	for (int i = 0; i < n; i++) {
		uint8_t *u = units[i];
		if (!object_alive(mgr, u, TYPEMASK_UNIT) || !scene_ready()) {
			g_skippedObjects++;
			dbg1("character %p skipped: %s", (void *)u, scene_ready() ? "gone from the object list" : "scene not ready");
			continue;
		}
		uint8_t *real = *(uint8_t **)(u + UNIT_DISPLAYREC);
		uint8_t *desc = *(uint8_t **)(u + OBJ_DESC);
		uint64_t guid = desc ? *(uint64_t *)desc : 0;
		int me = camGuid && guid == camGuid;
		uint8_t *m0 = *(uint8_t **)(u + OBJ_MODEL), *c0 = *(uint8_t **)(u + UNIT_COMPONENT);
		char before[96] = "-";
		if (g_debug && m0 && *(uint8_t **)(m0 + MODEL_SHARED))
			snprintf(before, sizeof before, "%s%s", m2_name(*(uint8_t **)(m0 + MODEL_SHARED)),
			         model_stale(m0) ? " (stale)" : "");
		if (!real) {
			dbg1("character %08X%08X%s: no display record, not rebuilt (model %s)", (unsigned)(guid >> 32), (unsigned)guid,
			     me ? " [CAMERA/PLAYER]" : "", before);
			continue;
		}
		memcpy(fake, real, sizeof fake);
		*(uint32_t *)(fake + 0x0C) ^= 0x80000000u;
		*(uint8_t **)(u + UNIT_DISPLAYREC) = fake;
		((UnitRebuild_t)ADDR_UNIT_REBUILD)(u);
		int built = *(uint8_t **)(u + UNIT_DISPLAYREC) != fake;
		if (!built)
			*(uint8_t **)(u + UNIT_DISPLAYREC) = real; /* kurulmadı: eskisi kalsın */
		else
			done++;
		if (g_debug) {
			uint8_t *m1 = *(uint8_t **)(u + OBJ_MODEL), *c1 = *(uint8_t **)(u + UNIT_COMPONENT);
			char after[96] = "-";
			if (m1 && *(uint8_t **)(m1 + MODEL_SHARED))
				snprintf(after, sizeof after, "%s%s", m2_name(*(uint8_t **)(m1 + MODEL_SHARED)), model_stale(m1) ? " (stale)" : "");
			dbg1("character %08X%08X%s: %s; model %s -> %s (%s); skin component %p -> %p; display %u", (unsigned)(guid >> 32),
			     (unsigned)guid, me ? " [CAMERA/PLAYER]" : "", built ? "rebuilt" : "NOT rebuilt (game saw no change)", before,
			     after, m1 == m0 ? "same model object" : "new model object", (void *)c0, (void *)c1,
			     desc ? *(uint32_t *)(desc + UNIT_DESC_DISPLAYID) : 0);
		}
	}
	return done;
}

/* Modelin ortak verisi eskidi mi (dosyası değişti, adı işaretlendi)? */
static int model_stale(uint8_t *model)
{
	uint8_t *sh = model ? *(uint8_t **)(model + MODEL_SHARED) : NULL;
	return sh && sh[M2S_NAME] == M2_STALE_MARK;
}

/* Eskiyen modelin asıl adı (işaretten sonrası). */
static const char *m2_name(uint8_t *sh)
{
	const char *n = (const char *)(sh + M2S_NAME);
	return *n == M2_STALE_MARK ? n + 1 : n;
}

/* Haritadaki dekor objelerini (ağaç, fıçı, çit...) yeniden kurar: oyunun
 * dekor kaldırma adımları (geri çağırmaları temizle, modeli bırak) ve
 * CMapDoodadDef::CreateModel ile, aynı tanım ve konumla. */
/* The world scene can be used only while it is set up: a scene without its
 * model cache (+4) makes every model creation crash (0x706B8C, seen after a
 * world reload). */
#define SCENE_CACHE 0x04
static int scene_ready(void)
{
	uint8_t *scene = *(uint8_t **)ADDR_WORLD_SCENE;
	return scene && *(void **)(scene + SCENE_CACHE);
}

static int rebuild_doodads(void)
{
	uint8_t *scene = *(uint8_t **)ADDR_WORLD_SCENE;
	if (!scene_ready())
		return 0;
	/* 2.2 MB, only for the time it is needed */
	struct { uint8_t *def; char name[264]; } *todo = VirtualAlloc(NULL, 8192 * sizeof *todo, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
	int n = 0, done = 0;
	if (!todo)
		return 0;
	for (uint8_t *m = *(uint8_t **)(scene + SCENE_MODELS); m && n < 8192; m = *(uint8_t **)(m + MODEL_NEXT)) {
		if (*(uintptr_t *)(m + MODEL_CB) != ADDR_DOODAD_CB || !model_stale(m))
			continue;
		uint8_t *def = *(uint8_t **)(m + MODEL_CBARG);
		if (!def || *(uint8_t **)(def + DOODAD_MODEL) != m)
			continue;
		const char *base = m2_name(*(uint8_t **)(m + MODEL_SHARED));
		todo[n].def = def;
		snprintf(todo[n].name, sizeof todo[n].name, "%s.m2", base);
		n++;
	}
	for (int i = 0; i < n; i++) {
		uint8_t *def = todo[i].def, *old = *(uint8_t **)(def + DOODAD_MODEL);
		if (!old)
			continue;
		((ModelSetCb_t)ADDR_MODEL_SETCB)(old, NULL, NULL, 0);
		((ModelSetLight_t)ADDR_MODEL_SETLIGHT)(old, NULL, NULL);
		((ModelRelease_t)ADDR_MODEL_RELEASE)(old);
		*(void **)(def + DOODAD_MODEL) = NULL;
		if (((DoodadCreate_t)ADDR_DOODAD_CREATE)(todo[i].name, def, 0))
			done++;
	}
	VirtualFree(todo, 0, MEM_RELEASE);
	return done;
}

/* Oyun nesnelerini (sandık, kapı, posta kutusu...) yeniden kurar: oyunun
 * CGObject_C model oluşturma yolu (ad -> sahne modeli -> SetModel). */
static int rebuild_gameobjects(void)
{
	uint8_t *mgr = *(uint8_t **)ADDR_OBJMGR, *scene = *(uint8_t **)ADDR_WORLD_SCENE;
	if (!mgr || !scene_ready())
		return 0;
	static uint8_t *objs[4096];
	int n = 0, done = 0;
	uintptr_t link = *(uintptr_t *)(mgr + OBJMGR_LINK);
	for (uintptr_t o = *(uintptr_t *)(mgr + OBJMGR_FIRST); o && !(o & 1) && n < 4096; o = *(uintptr_t *)(o + link + 4)) {
		uint8_t *desc = *(uint8_t **)(o + OBJ_DESC);
		if (desc && (*(uint32_t *)(desc + 8) & TYPEMASK_GAMEOBJECT) && model_stale(*(uint8_t **)(o + OBJ_MODEL)))
			objs[n++] = (uint8_t *)o;
	}
	for (int i = 0; i < n; i++) {
		uint8_t *obj = objs[i];
		scene = *(uint8_t **)ADDR_WORLD_SCENE;
		if (!object_alive(mgr, obj, TYPEMASK_GAMEOBJECT) || !scene_ready() ||
		    !model_stale(*(uint8_t **)(obj + OBJ_MODEL))) {
			g_skippedObjects++;
			continue;
		}
		void **vt = *(void ***)obj;
		const char *name = ((ObjModelName_t)vt[OBJ_VT_MODELNAME])(obj);
		if (!name || !name[0])
			continue;
		void *model = ((SceneCreate_t)ADDR_SCENE_CREATE)(scene, name, 0);
		if (!model)
			continue;
		((ObjSetModel_t)ADDR_OBJ_SETMODEL)(obj, model);
		((ModelRelease_t)ADDR_MODEL_RELEASE)(model); /* SetModel kendi referansını aldı */
		done++;
	}
	return done;
}

/* Dosyası değişen bina verilerini (CMapObj) önbellekten çıkarır. Önbellek
 * yalnızca hash'i karşılaştırdığı için hash, o kovaya hiçbir aramanın
 * düşemeyeceği bir değere çevrilir; nesne kendi yaşam döngüsünde silinir. */
#define MAPOBJ_LINKS 0x08  /* two list links of 8 bytes: hash bucket, all buildings */
#define MAPOBJ_REFS  0x1C8 /* placed in the world so often */
#define ADDR_MAPOBJ_DESTROY 0x006A0330u /* fastcall(building): cancels a pending read, gives everything back */
typedef void (__fastcall *MapObjDestroy_t)(void *obj);
static uint8_t *g_evicted[512];
static int g_evictedCount;
static int evict_mapobjs(LONG changed)
{
	g_evictedCount = 0;
	uint8_t *buckets = *(uint8_t **)ADDR_MAPOBJ_BUCKETS;
	uint32_t mask = *(uint32_t *)ADDR_MAPOBJ_MASK;
	if (!buckets || mask == 0xFFFFFFFFu)
		return 0;
	int n = 0;
	char root[300], group[300];
	for (uint32_t b = 0; b <= mask; b++) {
		uint8_t *bucket = buckets + b * 12;
		uint32_t linkoff = *(uint32_t *)bucket;
		for (uintptr_t o = *(uintptr_t *)(bucket + 8); o && !(o & 1);) {
			uintptr_t next = *(uintptr_t *)(o + linkoff + 4);
			const char *name = (const char *)(o + MAPOBJ_NAME);
			snprintf(root, sizeof root, "%s", name);
			snprintf(group, sizeof group, "%s", name);
			char *dot = strrchr(group, '.');
			if (dot && (size_t)(dot - group) + 9 < sizeof group)
				strcpy(dot, "_000.wmo");
			void *was, *will;
			int stale = file_moved(root, changed, g_appliedMask, g_offMask, &was, &will) == 2 ||
			            file_moved(group, changed, g_appliedMask, g_offMask, &was, &will) == 2;
			if (stale) {
				uint32_t h = *(uint32_t *)(o + MAPOBJ_HASH);
				*(uint32_t *)(o + MAPOBJ_HASH) = (h & ~mask) | ((b + 1) & mask);
				if (g_evictedCount < (int)(sizeof g_evicted / sizeof *g_evicted))
					g_evicted[g_evictedCount++] = (uint8_t *)o;
				n++;
			}
			o = next;
		}
	}
	return n;
}

/* Right after the world was unloaded: the taken out buildings that nobody uses any more go now, in the steps of the
 * game's own 0x6A3160, instead of some seconds later. That one would also throw away the buildings whose files did not
 * change, and they would all be read again a moment later. */
static int free_evicted_mapobjs(void)
{
	int n = 0;
	for (int i = 0; i < g_evictedCount; i++) {
		uint8_t *o = g_evicted[i];
		if (*(uint32_t *)(o + MAPOBJ_REFS))
			continue;
		int linked = *(uint32_t *)(o + MAPOBJ_LINKS + 4) != 0;
		for (int k = 0; linked && k < 2; k++) {
			uint32_t *link = (uint32_t *)(o + MAPOBJ_LINKS + k * 8), prev = link[0], next = link[1];
			if (!prev)
				continue;
			/* [0]: the link before; [1]: the next object, or the head's own link with bit 0 set */
			uint32_t at = (next & 1) || !next ? next & ~1u : next + ((uint32_t)(uintptr_t)link - *(uint32_t *)(uintptr_t)(prev + 4));
			*(uint32_t *)(uintptr_t)at = prev;
			*(uint32_t *)(uintptr_t)(prev + 4) = next;
			link[0] = link[1] = 0;
		}
		((MapObjDestroy_t)ADDR_MAPOBJ_DESTROY)(o);
		n++;
	}
	g_evictedCount = 0;
	return n;
}

/* Bir tablonun bellekteki kayıt boyutu: ana bloktaki (+0, +4 kayıt) kayıtlar
 * ardışık durduğundan dizinin gösterdiği en küçük pozitif uzaklık; hepsi bunun
 * katı değilse 0. Yalnızca hiç değiştirilmemiş tablolarda ölçülür (oyunun ilk
 * yüklediği canlı tablo, saklanan sürümler). */
static uint32_t db_stride(const uint8_t *db) /* rows outside the loaded ones (DMorph's looks) are left out */
{
	uint8_t *base = *(uint8_t **)(db + DB_RECORDS), **index = *(uint8_t ***)(db + DB_INDEX);
	uint32_t maxid = *(uint32_t *)(db + DB_MAXID), count = *(uint32_t *)(db + DB_COUNT), stride = 0;
	if (!base || !index || count < 2)
		return 0;
	for (uint32_t i = 0; i <= maxid; i++)
		if (index[i] > base && (!stride || (uint32_t)(index[i] - base) < stride))
			stride = (uint32_t)(index[i] - base);
	for (uint32_t i = 0; stride && i <= maxid; i++)
		if (index[i] && index[i] >= base && (uint32_t)(index[i] - base) / stride < count && (uint32_t)(index[i] - base) % stride)
			stride = 0;
	return stride;
}

/* The versions of a table. The table the game started with stays where it is; of every other version only the rows that
 * are different are kept (with what the start version had in their place) and the texts that are new. Before, up to three
 * whole copies of each table stayed until exit: ItemDisplayInfo alone 14 to 18 MB a copy, 4 of them a number list nobody
 * used. Rows and texts are one allocation, the number list a second one; each is given back on its own. */
typedef struct {
	const DbInfo *db;
	void *owner;     /* the archive the file came from */
	uint32_t n, nnew, ngone;
	uint32_t *ids;   /* n rows that differ, nnew rows the start version has not, ngone rows it has and this one has not */
	uint8_t *rows;   /* n + nnew rows as this version has them */
	uint8_t *start;  /* n rows as the start version has them */
	uint8_t *added;  /* the nnew rows where the game sees them (made once) */
} DbVersion;
#define DB_VERSIONS_MAX 96
static DbVersion g_dbVersions[DB_VERSIONS_MAX];
static int g_dbVersionCount;
static DbVersion *g_dbCurrent[NDBS]; /* NULL: as the game started */
static void *g_dbStartOwner[NDBS];
static uint8_t g_dbSeen[NDBS];
static uint32_t g_dbLiveStride[NDBS]; /* canlı tablonun kayıt boyutu: ilk yeniden yüklemede, el değmemişken ölçülür */
static uint32_t g_dbKept;             /* bytes of everything kept here */

static int u32_order(const void *a, const void *b)
{
	uint32_t x = *(const uint32_t *)a, y = *(const uint32_t *)b;
	return x < y ? -1 : x > y;
}

static int id_find(const uint32_t *ids, uint32_t n, uint32_t id) /* -1: not there */
{
	uint32_t lo = 0, hi = n;
	while (lo < hi) {
		uint32_t m = (lo + hi) / 2;
		if (ids[m] < id)
			lo = m + 1;
		else
			hi = m;
	}
	return lo < n && ids[lo] == id ? (int)lo : -1;
}

static int row_of_start(const uint8_t *live, const uint8_t *row, uint32_t size) /* one of the rows the game loaded itself */
{
	const uint8_t *first = *(uint8_t **)(live + DB_RECORDS);
	return row >= first && row < first + *(uint32_t *)(live + DB_COUNT) * size;
}

/* The start version's row, when some version has been laid over it; NULL: the live row was never touched. */
static const uint8_t *start_row(const DbInfo *db, uint32_t id, uint32_t size)
{
	for (int i = 0; i < g_dbVersionCount; i++) {
		const DbVersion *v = &g_dbVersions[i];
		int at = v->db == db ? id_find(v->ids, v->n, id) : -1;
		if (at >= 0)
			return v->start + (uint32_t)at * size;
	}
	return NULL;
}

/* Reads the file that is in force now and keeps what is different from the start version. */
static DbVersion *db_version(const DbInfo *db, void *owner, uint32_t size)
{
	for (int i = 0; i < g_dbVersionCount; i++)
		if (g_dbVersions[i].db == db && g_dbVersions[i].owner == owner)
			return &g_dbVersions[i];
	uint8_t tab[0x20] = {0};
	if (g_dbVersionCount == DB_VERSIONS_MAX)
		return NULL;
	((DbLoad_t)db->load)(tab);
	uint8_t **idx = *(uint8_t ***)(tab + DB_INDEX), *first = *(uint8_t **)(tab + DB_RECORDS);
	if (!*(uint32_t *)(tab + DB_LOADED) || !idx)
		return NULL; /* yüklenemedi (bu durumda oyun da hata verirdi) */
	uint32_t count = *(uint32_t *)(tab + DB_COUNT), max = *(uint32_t *)(tab + DB_MAXID), fresh = db_stride(tab);
	const uint8_t *live = (const uint8_t *)db->table;
	uint8_t **lidx = *(uint8_t ***)(live + DB_INDEX);
	uint32_t lmax = *(uint32_t *)(live + DB_MAXID), top = max > lmax ? max : lmax, words = size / 4;
	DbVersion *v = NULL;
	uint8_t *block = NULL, *kind = NULL;
	uint32_t *tp = NULL;
	int keep = 0; /* 1: the file's own rows and texts must stay */
	if (fresh != size) {
		hdlog("DBC skipped: %s (record size %u/%u)", db->file, size, fresh);
		goto done;
	}
	/* where the texts end; a text anywhere else, or one more column that points there in every row: then the file stays
	 * whole. (Single numbers in that range are chance: 200.0 is the address 0x43480000.) */
	const uint8_t *texts = first + count * size, *end = texts;
	for (uint32_t i = 0; i < count; i++)
		for (const uint8_t *c = db->text; *c && *c < words; c++) {
			const uint8_t *p = *(uint8_t **)(first + i * size + *c * 4);
			if (p < texts || p - texts >= 0x8000000)
				keep = 1;
			else if (p >= end)
				end = p + strlen((const char *)p) + 1;
		}
	uint32_t isText[8] = {0};
	for (const uint8_t *c = db->text; *c; c++)
		isText[*c >> 5] |= 1u << (*c & 31);
	for (uint32_t c = 0; c < words && !keep; c++) {
		uint32_t i = isText[c >> 5] >> (c & 31) & 1 ? count : 0, in = 0;
		for (; i < count; i++, in++) {
			const uint8_t *p = *(uint8_t **)(first + i * size + c * 4);
			if (p < texts || p >= end)
				break;
		}
		keep = in == count;
	}
	/* kind: 1 differs, 2 new, 3 gone */
	kind = HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, top + 1);
	if (!kind)
		goto done;
	uint32_t n = 0, nnew = 0, ngone = 0, ntext = 0;
	for (const uint8_t *c = db->text; *c && *c < words; c++)
		ntext++;
	for (uint32_t id = 0; id <= top; id++) {
		const uint8_t *t = id <= max ? idx[id] : NULL, *s = id <= lmax ? lidx[id] : NULL;
		if (s && !row_of_start(live, s, size))
			s = NULL; /* hung in later, by a pack of ours or by DMorph's looks */
		if (!t && !s)
			continue;
		if (!s)
			kind[id] = 2, nnew++;
		else if (!t)
			kind[id] = 3, ngone++;
		else {
			const uint8_t *was = start_row(db, id, size);
			s = was ? was : s;
			for (uint32_t c = 0; c < words && !kind[id]; c++) {
				uint32_t a = ((const uint32_t *)s)[c], b = ((const uint32_t *)t)[c];
				if (a != b && (!(isText[c >> 5] >> (c & 31) & 1) || keep || strcmp((char *)(uintptr_t)a, (char *)(uintptr_t)b)))
					kind[id] = 1, n++;
			}
		}
	}
	/* the texts to take along: not those that the start version has in the same place */
	uint32_t total = 0, used = 0, bytes = 0;
	if (ntext && !keep && n + nnew) {
		tp = HeapAlloc(GetProcessHeap(), 0, (SIZE_T)(n + nnew) * ntext * 8);
		if (!tp)
			goto done;
		for (uint32_t id = 0; id <= max; id++)
			if (kind[id] == 1 || kind[id] == 2)
				for (const uint8_t *c = db->text; *c; c++)
					tp[total++] = ((uint32_t *)idx[id])[*c];
		qsort(tp, total, 4, u32_order);
		for (uint32_t i = 0; i < total; i++)
			if (!used || tp[used - 1] != tp[i])
				tp[used++] = tp[i];
		for (uint32_t i = 0; i < used; i++) {
			tp[total + i] = bytes;
			bytes += (uint32_t)strlen((char *)(uintptr_t)tp[i]) + 1;
		}
	}
	SIZE_T need = (SIZE_T)(n + nnew + ngone) * 4 + (SIZE_T)(n + nnew + n) * size + bytes;
	block = HeapAlloc(GetProcessHeap(), 0, need + 4);
	if (!block)
		goto done;
	v = &g_dbVersions[g_dbVersionCount];
	memset(v, 0, sizeof *v);
	v->db = db, v->owner = owner, v->n = n, v->nnew = nnew, v->ngone = ngone;
	v->ids = (uint32_t *)block;
	v->rows = block + (n + nnew + ngone) * 4;
	v->start = v->rows + (n + nnew) * size;
	char *pool = (char *)v->start + n * size;
	for (uint32_t i = 0; i < used; i++)
		strcpy(pool + tp[total + i], (char *)(uintptr_t)tp[i]);
	uint32_t at[4] = {0, 0, n, n + nnew};
	for (uint32_t id = 0; id <= top; id++) {
		if (!kind[id])
			continue;
		uint32_t i = at[kind[id]]++;
		v->ids[i] = id;
		if (kind[id] == 3)
			continue;
		uint32_t *row = (uint32_t *)(v->rows + i * size);
		memcpy(row, idx[id], size);
		for (const uint8_t *c = db->text; used && *c; c++)
			row[*c] = (uint32_t)(uintptr_t)(pool + tp[total + (uint32_t)id_find(tp, used, row[*c])]);
		if (kind[id] == 1) {
			const uint8_t *was = start_row(db, id, size); /* this version is not in the list yet */
			memcpy(v->start + i * size, was ? was : lidx[id], size);
		}
	}
	g_dbVersionCount++;
	g_dbKept += (uint32_t)need + (keep ? count * size + (uint32_t)(end - texts) : 0);
	dbg1("table %s: %u rows differ, %u new, %u gone, %u KB kept%s", db->file, n, nnew, ngone, (unsigned)(need >> 10),
	     keep ? " and the whole file" : "");
done:
	if (!v || !keep)
		((SMemFree_t)ADDR_SMEM_FREE)(first, "HDToggle", __LINE__, 0);
	((SMemFree_t)ADDR_SMEM_FREE)(idx, "HDToggle", __LINE__, 0);
	if (tp)
		HeapFree(GetProcessHeap(), 0, tp);
	if (kind)
		HeapFree(GetProcessHeap(), 0, kind);
	return v;
}

/* Room for higher numbers. The old list stays: the game reads it anew for every row, but other DLLs might not (once per
 * table, and only when the packs bring numbers above the highest one of the start). */
static int db_grow(uint8_t *live, uint32_t max)
{
	uint8_t **old = *(uint8_t ***)(live + DB_INDEX);
	uint32_t lmax = *(uint32_t *)(live + DB_MAXID);
	if (max <= lmax)
		return 1;
	uint8_t **now = ((SMemAlloc_t)ADDR_SMEM_ALLOC)((max + 1) * sizeof *now, "HDToggle", __LINE__, 0);
	if (!now)
		return 0;
	memset(now, 0, (max + 1) * sizeof *now);
	memcpy(now, old, (lmax + 1) * sizeof *now);
	*(uint8_t **volatile *)(live + DB_INDEX) = now; /* önce dizin, sonra sınır: okuyan taşmaz */
	*(volatile uint32_t *)(live + DB_MAXID) = max;
	return 1;
}

/* Lays a version over the live table, row by row at the same addresses: every kept row pointer stays good. Numbers the
 * live table does not have (C's new models) are added, or rows that name them would find nothing and the game would fall
 * (0x60B0A9). Rows the new version does not have stay as they are (old data that names them still finds a row), and rows
 * of others (DMorph's looks) are never touched. */
static uint32_t db_apply(size_t k, DbVersion *v, uint32_t size, uint32_t *added)
{
	static const DbVersion none;
	const DbInfo *db = &DBS[k];
	uint8_t *live = (uint8_t *)db->table;
	const DbVersion *from = g_dbCurrent[k] ? g_dbCurrent[k] : &none, *to = v ? v : &none;
	uint32_t copied = 0;
	*added = 0;
	g_dbCurrent[k] = v;
	uint8_t **lidx = *(uint8_t ***)(live + DB_INDEX);
	for (int part = 0; part < 2; part++) {
		const uint32_t *ids = part ? from->ids + from->n + from->nnew : from->ids;
		for (uint32_t i = 0; i < (part ? from->ngone : from->n); i++) {
			if (id_find(to->ids, to->n, ids[i]) >= 0 || id_find(to->ids + to->n + to->nnew, to->ngone, ids[i]) >= 0)
				continue;
			const uint8_t *was = start_row(db, ids[i], size);
			if (was && memcmp(lidx[ids[i]], was, size))
				memcpy(lidx[ids[i]], was, size), copied++;
		}
	}
	for (uint32_t i = 0; i < to->n; i++)
		if (memcmp(lidx[to->ids[i]], to->rows + i * size, size))
			memcpy(lidx[to->ids[i]], to->rows + i * size, size), copied++;
	if (to->nnew) {
		if (!v->added) {
			if (db_grow(live, v->ids[v->n + v->nnew - 1]))
				v->added = ((SMemAlloc_t)ADDR_SMEM_ALLOC)(v->nnew * size, "HDToggle", __LINE__, 0);
			if (!v->added) {
				hdlog("DBC: no memory for the %u new rows of %s", v->nnew, db->file);
				return copied;
			}
			memcpy(v->added, v->rows + v->n * size, v->nnew * size);
			g_dbKept += v->nnew * size;
		}
		lidx = *(uint8_t ***)(live + DB_INDEX);
		for (uint32_t i = 0; i < v->nnew; i++) {
			uint8_t **at = &lidx[v->ids[v->n + i]], *row = v->rows + (v->n + i) * size;
			if (!*at) {
				*(uint8_t *volatile *)at = v->added + i * size;
				++*added;
				continue;
			}
			int ours = 0; /* added by another version before? */
			for (int j = 0; j < g_dbVersionCount && !ours; j++)
				ours = g_dbVersions[j].db == db && g_dbVersions[j].added && *at >= g_dbVersions[j].added &&
				       *at < g_dbVersions[j].added + g_dbVersions[j].nnew * size;
			if (ours && memcmp(*at, row, size))
				memcpy(*at, row, size), copied++;
		}
	}
	return copied;
}

/* Değişen paketlerin etkilediği DBC tablolarını yerinde değiştirir. */
static uint32_t reload_dbcs(LONG changed, LONG now) /* -> bit k: rows of table DBS[k] changed */
{
	uint32_t tables = 0;
	for (size_t k = 0; k < NDBS; k++) {
		const DbInfo *db = &DBS[k];
		uint8_t *live = (uint8_t *)db->table;
		void *was, *owner;
		if (!*(uint32_t *)(live + DB_LOADED) || file_moved(db->file, changed, g_appliedMask, now, &was, &owner) != 2)
			continue;
		if (!g_dbSeen[k]) {
			g_dbSeen[k] = 1;
			g_dbLiveStride[k] = db_stride(live);
			g_dbStartOwner[k] = was;
		}
		uint32_t size = g_dbLiveStride[k], added;
		DbVersion *v = NULL;
		if (!size || !owner || (owner != g_dbStartOwner[k] && !(v = db_version(db, owner, size)))) {
			hdlog("DBC skipped: %s (record size %u)", db->file, size);
			continue;
		}
		uint32_t copied = db_apply(k, v, size, &added);
		hdlog("DBC reloaded: %s (%u records, %u new)", db->file, copied, added);
		if (copied || added)
			tables |= 1u << k;
	}
	return tables;
}

/* Dosyayı güncel seçimle belleğe okur (SFile, gevşek dosya + MPQ). */
static uint8_t *read_whole(const char *name, int flag, uint32_t *size)
{
	void *h = NULL;
	if (!((SFile2Open_t)ADDR_SFILE2_OPEN)(0, name, flag, &h) || !h)
		return NULL;
	uint32_t hi = 0, sz = ((SFile2Size_t)ADDR_SFILE2_SIZE)(h, &hi), got = 0;
	uint8_t *buf = sz && !hi ? HeapAlloc(GetProcessHeap(), 0, sz) : NULL;
	int ok = buf && ((SFile2Read_t)ADDR_SFILE2_READ)(h, buf, sz, &got, 0, 0) && got == sz;
	((SFile2Close_t)ADDR_SFILE2_CLOSE)(h);
	if (!ok && buf) {
		HeapFree(GetProcessHeap(), 0, buf);
		buf = NULL;
	}
	*size = sz;
	return buf;
}

/* Çözülmüş hali bellekte tutulan dokuyu (karakter ten/yüz/saç parçaları gibi)
 * yeni dosyasından yeniden çözer. Oyunun çözme fonksiyonu yeni görüntüyü
 * ayırıp boyutları yazar; eski görüntü ancak bu başarılı olursa bırakılır. */
/* Çözücü (0x449840) +0x118'i istek olarak okur ve otomatik isteklerin yerine seçtiği
 * biçimi yazar: istek 8 -> alfa yoksa 5, 1 bit alfa 3, fazlası 4; istek 9 -> alfa yoksa 5,
 * varsa 9. Karakter dokusu önbelleği (0x47AE30) parçaları 9 (bazılarını 5) ile ister.
 * Yeni dosyanın alfası eskisinden farklı olabileceği için seçilmiş biçimler isteğe
 * döndürülür; yoksa alfasız parçalar (tenin kendisi) eski HD görüntüde kalıyordu:
 * paketler kapanınca 1024'lük ten OctoWoW'un modeline giydiriliyor, yüz bozuluyordu. */
static int image_request(int fmt)
{
	return fmt == 5 ? 9 : fmt == 3 || fmt == 4 ? 8 : fmt;
}

static int reload_image_texture(uint8_t *tex)
{
	uint32_t size;
	uint8_t *buf = read_whole((const char *)(tex + TEX_NAME), (*(uint32_t *)(tex + TEX_FLAGS) & 2) != 0, &size);
	if (!buf)
		return 0;
	void *oldBits = *(void **)(tex + TEX_BITS);
	int oldFmt = *(int *)(tex + TEX_FORMAT), oldW = *(int *)(tex + TEX_W), oldH = *(int *)(tex + TEX_H);
	uint32_t savedFlags = *(uint32_t *)(tex + TEX_FLAGS);
	*(uint32_t *)(tex + TEX_FLAGS) &= ~1u;
	*(void **)(tex + TEX_BITS) = NULL;
	*(int *)(tex + TEX_FORMAT) = image_request(oldFmt);
	void *fake[8] = {0};
	fake[1] = buf;
	*(void **)(tex + TEX_ASYNC) = fake;
	int r = ((TexProcess_t)ADDR_TEX_DECODE_IMAGE)(tex);
	*(void **)(tex + TEX_ASYNC) = NULL;
	HeapFree(GetProcessHeap(), 0, buf);
	if (!r || !*(void **)(tex + TEX_BITS)) {
		/* çözülemedi: eski görüntü olduğu gibi kalsın */
		*(void **)(tex + TEX_BITS) = oldBits;
		*(int *)(tex + TEX_FORMAT) = oldFmt, *(int *)(tex + TEX_W) = oldW, *(int *)(tex + TEX_H) = oldH;
		*(uint32_t *)(tex + TEX_FLAGS) = savedFlags;
		return 0;
	}
	if (oldBits)
		((TexFreeImage_t)ADDR_TEX_FREE_IMAGE)(oldBits, oldFmt, oldW, oldH);
	return 1;
}

static int patch_bytes(uintptr_t addr, const void *bytes, size_t len);

static int scale_of(uint32_t v) { return v == 256 ? 0 : v == 512 ? 1 : v == 1024 ? 2 : -1; }

/* Ten birleştirme yerleşimini istenen ölçeğe getirir (en büyük ölçeği aşmaz). */
static int set_skin_layout(int want)
{
	if (g_vhMax < 0)
		return -1;
	if (want > g_vhMax)
		want = g_vhMax;
	int cur = scale_of(*(uint32_t *)VH_LAYOUT_256[1]);
	if (cur < 0 || cur == want)
		return cur;
	uint32_t v;
	for (size_t i = 0; i < sizeof VH_LAYOUT_256 / sizeof VH_LAYOUT_256[0]; i++)
		v = 256u << want, patch_bytes(VH_LAYOUT_256[i], &v, 4);
	for (size_t i = 0; i < sizeof VH_LAYOUT_512 / sizeof VH_LAYOUT_512[0]; i++)
		v = 512u << want, patch_bytes(VH_LAYOUT_512[i], &v, 4);
	for (size_t i = 0; i < sizeof VH_LAYOUT_255 / sizeof VH_LAYOUT_255[0]; i++)
		v = (256u << want) - 1, patch_bytes(VH_LAYOUT_255[i], &v, 4);
	uint32_t table[VH_REGION_COUNT];
	memcpy(table, (void *)VH_REGION_TABLE, sizeof table);
	for (int i = 0; i < VH_REGION_COUNT; i++)
		table[i] = want > cur ? table[i] << (want - cur) : table[i] >> (cur - want);
	DWORD old;
	if (VirtualProtect((void *)VH_REGION_TABLE, sizeof table, PAGE_READWRITE, &old)) {
		memcpy((void *)VH_REGION_TABLE, table, sizeof table);
		VirtualProtect((void *)VH_REGION_TABLE, sizeof table, old, &old);
	}
	hdlog("character skin layout %d -> %d (buffer scale %d)", cur, want, g_vhMax);
	return want;
}

/* Yerleşim: açık paketlerin en büyük ten ölçeği (hiçbiri yoksa vanilla). OctoWoW
 * dışında VanillaHelpers'ın kendi seçimi kalır. */
static int wanted_skin_scale(LONG mask)
{
	if (g_locked)
		return g_vhMarker < g_minScale ? g_minScale : g_vhMarker;
	int want = g_minScale;
	for (int b = 0; b < 26; b++)
		if (g_packSkin[b] > want && !(mask & (1L << b)))
			want = g_packSkin[b];
	return want;
}

/* --- ten ölçeği ölçümü ------------------------------------------------------
 * Paketin temel ten dokusu (Character\Irk\Cinsiyet\IrkCinsiyetSkin00_NN.blp,
 * vanilla'da 256x256) bu arşivde varsa genişliğinden ölçek çıkar: 512 -> 1 (2x),
 * 1024 -> 2 (4x). Arşive özel arama kancadan geçmez; kapalı paketler de ölçülür. */
static const char *const SKIN_RACES[] = {"Human", "Orc", "Dwarf", "NightElf", "Scourge", "Tauren",
                                         "Gnome", "Troll", "Goblin", "BloodElf"};
static const char *const SKIN_SEXES[] = {"Male", "Female"};
#define SKIN_COLORS 20

static int blp_size_in(void *arc, const char *name, uint32_t *w, uint32_t *h)
{
	void *fh = NULL;
	if (!((SFileOpen_t)ADDR_SFILE_OPEN)(arc, name, 0, &fh) || !fh)
		return 0;
	uint8_t head[20];
	uint32_t got = 0;
	int ok = ((SFileRead_t)ADDR_SFILE_READ)(fh, head, sizeof head, &got, NULL, 0, 0) && got == sizeof head &&
	         memcmp(head, "BLP2", 4) == 0;
	((SFileClose_t)ADDR_SFILE_CLOSE)(fh);
	if (ok)
		*w = *(uint32_t *)(head + 12), *h = *(uint32_t *)(head + 16);
	return ok;
}

static int skin_scale_of_pack(void *arc)
{
	int scale = -1;
	char name[96];
	for (size_t r = 0; r < sizeof SKIN_RACES / sizeof SKIN_RACES[0]; r++)
		for (size_t x = 0; x < 2; x++)
			for (int c = 0; c < SKIN_COLORS; c++) {
				snprintf(name, sizeof name, "Character\\%s\\%s\\%s%sSkin00_%02d.blp", SKIN_RACES[r], SKIN_SEXES[x],
				         SKIN_RACES[r], SKIN_SEXES[x], c);
				if (archive_lookup(arc, name) != 1)
					continue;
				uint32_t w = 0, h = 0;
				if (blp_size_in(arc, name, &w, &h) && w == h) {
					int s = scale_of(w);
					if (s > scale)
						scale = s;
				}
				break; /* bu ırk/cinsiyet için bir doku yeter */
			}
	return scale;
}

static void measure_pack_skins(void)
{
	ArcInfo list[MAX_ARCHIVES];
	int n = snapshot(list, MAX_ARCHIVES);
	g_skinPacks = 0;
	for (int i = 0; i < n; i++) {
		int b = list[i].bit;
		if (b < 0)
			continue;
		int s = skin_scale_of_pack(list[i].arc); /* a pack can be two archives (patch-hd-X and X2): the larger counts */
		if (s > g_packSkin[b] || !(g_skinPacks & (1L << b)))
			g_packSkin[b] = (signed char)s;
		if (s >= 0) {
			g_skinPacks |= 1L << b;
			hdlog("pack %c: character skins %dx", 'A' + b, 1 << s);
		}
	}
}

/* --- ten parçasını bölgeye uydurma ------------------------------------------
 * Oyun her parçayı (0x477460 -> 0x477C80/0x477DB0/0x477F20) ölçeklemeden
 * kopyalar: bölge boyutu kadar pikseli, kaynağın kendi mip sayısı kadar
 * seviyede. Bölgeden büyük doku (4x doku, 2x yerleşim) tamponun son
 * seviyesinden sonrasına yazar (0x477D15'te çökme); küçük doku
 * (1x doku, 2x yerleşim) VanillaHelpers'ın sınır denetimine takılıp hiç
 * çizilmez. Doku bölgeden 2^k büyükse ilk k mip seviyesi atlanır; küçükse
 * eksik üst seviyeler en yakın komşu ile büyütülerek üretilir. Alfa maskesi
 * (piksel başına 2 bit, seviyenin piksellerinin hemen ardında) aynı şekilde
 * büyütülür. Seviye sayısı yerleşimin seviye sayısını hiç aşmaz. */
#define ADDR_SKIN_PASTE 0x00477460u /* thiscall(bileşen, mipler, alfa, hedef*, kaynak*, boyut*, bilgi*), ret 0x18 */
static const uintptr_t SKIN_PASTE_CALLS[] = {0x004770D7u, 0x0047715Bu};
#define PASTE_LEVELS_MAX 16
typedef void (__thiscall *SkinPaste_t)(void *comp, uint8_t **mips, int alpha, int32_t *dst, int32_t *src,
                                         int32_t *size, uint32_t *info);
static SkinPaste_t g_skinPaste;
static int g_pasteFitted, g_pasteSkipped;

/* a = b * 2^k ise k, değilse 99 */
static int pow2_ratio(uint32_t a, uint32_t b)
{
	if (!a || !b)
		return 99;
	for (int k = 0; k <= 4; k++) {
		if (a == b << k)
			return k;
		if (b == a << k)
			return -k;
	}
	return 99;
}

/* Every pixel 2^shift times in both directions. Each row is widened once and then copied down. */
static void upscale_level(const uint8_t *src, uint32_t sw, uint32_t sh, int withMask, uint8_t *out, int shift)
{
	uint32_t w = sw << shift, h = sh << shift, times = 1u << shift;
	for (uint32_t y = 0; y < sh; y++) {
		const uint16_t *sp = (const uint16_t *)src + y * sw;
		uint16_t *row = (uint16_t *)out + (y << shift) * w, *op = row;
		for (uint32_t x = 0; x < sw; x++)
			for (uint32_t i = 0; i < times; i++)
				*op++ = sp[x];
		for (uint32_t i = 1; i < times; i++)
			memcpy(row + i * w, row, w * 2);
	}
	if (!withMask)
		return;
	const uint8_t *sm = src + sw * sh * 2;
	uint8_t *om = out + w * h * 2;
	memset(om, 0, (w * h + 3) / 4);
	for (uint32_t y = 0; y < h; y++) {
		if ((y & (times - 1)) && !(w & 3)) { /* the same row once more, when rows start at whole bytes */
			memcpy(om + y * w / 4, om + (y - 1) * w / 4, w / 4);
			continue;
		}
		for (uint32_t x = 0; x < w; x++) {
			uint32_t si = (y >> shift) * sw + (x >> shift), oi = y * w + x;
			om[oi >> 2] |= (uint8_t)(((sm[si >> 2] >> ((si & 3) * 2)) & 3) << ((oi & 3) * 2));
		}
	}
}

/* Room for the enlarged levels of one part, used again for the next one (some 590 KB were asked for and given back for
 * every part of every character before). Main thread only, like all skin building. Given back at the next refresh. */
static uint8_t *g_pasteRoom;
static size_t g_pasteRoomSize;
static uint8_t *paste_room(size_t bytes)
{
	if (bytes > g_pasteRoomSize) {
		free(g_pasteRoom);
		g_pasteRoom = malloc(bytes);
		g_pasteRoomSize = g_pasteRoom ? bytes : 0;
	}
	return g_pasteRoom;
}

/* debug: birleştirilen parçanın doku adı (oyunun doku listesinde çözülmüş verisi bu olan doku) */
static const char *image_name(uint8_t **mips)
{
	uintptr_t link = *(uintptr_t *)ADDR_TEX_LIST_LINK;
	uintptr_t t = *(uintptr_t *)ADDR_TEX_LIST_HEAD;
	for (int guard = 0; t && !(t & 1) && guard < 65536; t = *(uintptr_t *)(t + link + 4), guard++) {
		void *bits = *(void **)(t + TEX_BITS);
		if (bits && mips && (bits == (void *)mips || bits == (void *)mips[0]))
			return (const char *)(t + TEX_NAME);
	}
	return "?";
}

static void __fastcall hook_skin_paste(void *comp, void *edx, uint8_t **mips, int alpha, int32_t *dst, int32_t *src,
                                       int32_t *size, uint32_t *info)
{
	(void)edx;
	int layout = scale_of(*(uint32_t *)VH_LAYOUT_256[1]);
	if (!mips || !info || !size || layout < 0 || !info[0] || !info[1]) {
		g_skinPaste(comp, mips, alpha, dst, src, size, info);
		return;
	}
	uint32_t levels = 9 + (uint32_t)layout; /* 256<<yerleşim dokusunun seviye sayısı */
	/* temel ten (kaynak konumu = hedef konumu) bütün tuvalin boyutundadır */
	uint32_t ew = src == dst ? 256u << layout : (uint32_t)size[0];
	uint32_t eh = src == dst ? 256u << layout : (uint32_t)size[1];
	uint32_t sw = info[0], sh = info[1];
	int k = pow2_ratio(sw, ew);
	uint32_t fit[6];
	memcpy(fit, info, sizeof fit);
	dbg2("skin paste comp %p: %s %ux%u (%u mips), region %ux%u at %d,%d, layout %d, %s", comp,
	     g_debug >= 2 ? image_name(mips) : "", sw, sh, info[3], ew, eh, dst ? dst[0] : -1, dst ? dst[1] : -1, layout,
	     k == 0 ? "same size" : k == 99 || k != pow2_ratio(sh, eh) ? "not a power-of-two ratio" : k > 0 ? "downscaled" : "upscaled");
	if (g_locked || k != pow2_ratio(sh, eh) || k == 99) {
		/* yalnız güvenlik: tamponun dışına yazma */
		if (fit[3] > levels)
			fit[3] = levels;
		if (!g_locked && (sw < ew || sh < eh)) {
			if (g_pasteSkipped++ < 16 || g_debug)
				hdlog("skin part %ux%u does not fit region %ux%u: skipped%s%s", sw, sh, ew, eh, g_debug ? " " : "",
				      g_debug ? image_name(mips) : "");
			return;
		}
		g_skinPaste(comp, mips, alpha, dst, src, size, fit);
		return;
	}
	if (k == 0) {
		if (fit[3] > levels)
			fit[3] = levels;
		g_skinPaste(comp, mips, alpha, dst, src, size, fit);
		return;
	}
	uint8_t *m[PASTE_LEVELS_MAX];
	uint32_t count;
	if (k > 0) {
		if (info[3] <= (uint32_t)k)
			return; /* bölge boyutunda seviyesi yok */
		count = info[3] - (uint32_t)k;
		if (count > PASTE_LEVELS_MAX)
			count = PASTE_LEVELS_MAX;
		for (uint32_t i = 0; i < count; i++)
			m[i] = mips[i + (uint32_t)k];
		fit[0] = sw >> k, fit[1] = sh >> k;
	} else {
		int u = -k;
		size_t bytes = 0, at[4];
		for (int j = 0; j < u; j++) {
			size_t px = (size_t)(sw << (u - j)) * (sh << (u - j));
			at[j] = bytes;
			bytes += px * 2 + (px + 3) / 4 + 4;
		}
		uint8_t *block = paste_room(bytes);
		if (!block)
			return;
		for (int j = 0; j < u; j++) {
			m[j] = block + at[j];
			upscale_level(mips[0], sw, sh, alpha != 0, m[j], u - j);
		}
		count = (uint32_t)u + info[3];
		if (count > PASTE_LEVELS_MAX)
			count = PASTE_LEVELS_MAX;
		for (uint32_t i = (uint32_t)u; i < count; i++)
			m[i] = mips[i - (uint32_t)u];
		fit[0] = sw << u, fit[1] = sh << u;
	}
	if (count > levels)
		count = levels;
	fit[3] = count;
	if (g_pasteFitted++ < 16 || g_debug)
		hdlog("skin part %ux%u fitted to region %ux%u%s%s", sw, sh, ew, eh, g_debug ? " " : "", g_debug ? image_name(mips) : "");
	g_skinPaste(comp, m, alpha, dst, src, size, fit);
}

/* Cesetlerin ten dokusunu bırakır; bir sonraki hazırlıkta yeni ölçekle oluşur. */
static int reset_corpse_skins(void)
{
	uint8_t *mgr = *(uint8_t **)ADDR_OBJMGR;
	if (!mgr)
		return 0;
	int n = 0;
	uintptr_t link = *(uintptr_t *)(mgr + OBJMGR_LINK);
	for (uintptr_t o = *(uintptr_t *)(mgr + OBJMGR_FIRST); o && !(o & 1); o = *(uintptr_t *)(o + link + 4)) {
		uint8_t *desc = *(uint8_t **)(o + OBJ_DESC);
		uint8_t *comp = desc && (*(uint32_t *)(desc + 8) & TYPEMASK_CORPSE) ? *(uint8_t **)(o + CORPSE_COMPONENT) : NULL;
		if (comp && *(void **)(comp + COMPONENT_TEXTURE)) {
			((HandleClose_t)ADDR_HANDLE_CLOSE)(*(void **)(comp + COMPONENT_TEXTURE));
			*(void **)(comp + COMPONENT_TEXTURE) = NULL;
			comp[COMPONENT_DIRTY] = 1;
			n++;
		}
	}
	return n;
}

/* --- what a switch has to rebuild -----------------------------------------------
 * Reloading the world and rebuilding every character used to happen for every pack but I, M and S. Now it is decided by
 * what really changed. By the file lists of the packs (1 Jan 2027): no pack holds terrain (ADT, WDT, WDL); E holds the
 * ground textures (new "_s" ones are only looked for when a piece of land loads) and the light table, so E always
 * reloads the world. The other packs of the lists reload it only when a doodad, the grass or a building in it changed;
 * B, D, E, H and R hold dungeons, doodads, land, buildings: they rebuild the characters only when one of them uses
 * something that changed. A letter that is not in the lists does everything, as before. */
void (*HdTablesHook)(int done); /* DmorphHelper.c, NULL without it: 0 before the tables are switched, 1 after */
#define PACK(c) (1L << ((c) - 'A'))
#define PACKS_NO_LAND (PACK('A') | PACK('B') | PACK('C') | PACK('D') | PACK('G') | PACK('H') | PACK('P') | PACK('R') | PACK('T') | PACK('Z'))
#define PACKS_NO_BODY (PACK('B') | PACK('D') | PACK('E') | PACK('H') | PACK('R'))
#define PACKS_NO_WORLD (PACK('I') | PACK('M') | PACK('S')) /* interface, maps, sounds: nothing in the world */
#define TABLES_NO_BODY 0x1C00u /* SoundEntries, NPCSounds, LightFloatBand (places in DBS) */
enum { USED_BY_WORLD = 1, USED_BY_BODIES = 2 };

static int world_file(const char *name) { return !_strnicmp(name, "World", 5) && (name[5] == '\\' || name[5] == '/'); }

static int is_gameobject_model(const uint8_t *model)
{
	uint8_t *mgr = *(uint8_t **)ADDR_OBJMGR;
	if (!mgr)
		return 0;
	uintptr_t link = *(uintptr_t *)(mgr + OBJMGR_LINK);
	for (uintptr_t o = *(uintptr_t *)(mgr + OBJMGR_FIRST); o && !(o & 1); o = *(uintptr_t *)(o + link + 4)) {
		uint8_t *desc = *(uint8_t **)(o + OBJ_DESC);
		if (*(uint8_t **)(o + OBJ_MODEL) == model)
			return desc && (*(uint32_t *)(desc + 8) & TYPEMASK_GAMEOBJECT) != 0;
	}
	return 0;
}

/* Who still uses a model whose file changed? Objects like chests are left out: rebuild_gameobjects finds its own. */
static int stale_users(void)
{
	static uint8_t *seen[4096];
	int n = 0, users = 0;
	if (scene_ready())
		for (uint8_t *m = *(uint8_t **)(*(uint8_t **)ADDR_WORLD_SCENE + SCENE_MODELS); m; m = *(uint8_t **)(m + MODEL_NEXT)) {
			if (!model_stale(m))
				continue;
			if (n < 4096)
				seen[n++] = *(uint8_t **)(m + MODEL_SHARED);
			if (*(uintptr_t *)(m + MODEL_CB) == ADDR_DOODAD_CB)
				users |= USED_BY_WORLD;
			else if (!world_file(m2_name(*(uint8_t **)(m + MODEL_SHARED))))
				users |= USED_BY_BODIES;
			else if (!is_gameobject_model(m))
				users |= USED_BY_WORLD | USED_BY_BODIES;
		}
	/* in use, but not in the world's own list: grass, other scenes */
	for (int b = 0; b < M2CACHE_NBUCKETS; b++)
		for (uint8_t *sh = *(uint8_t **)(ADDR_M2CACHE_BUCKETS + b * 4); sh; sh = *(uint8_t **)(sh + M2S_NEXT)) {
			if (sh[M2S_NAME] != M2_STALE_MARK || *(void **)(sh + M2S_LRU_SLOT))
				continue;
			int i = 0;
			while (i < n && seen[i] != sh)
				i++;
			if (i == n)
				users |= world_file(m2_name(sh)) ? USED_BY_WORLD : USED_BY_BODIES;
		}
	return users;
}

/* Marks the models whose file changed: every later load reads the new file, the old ones go when nobody uses them. */
static int mark_stale_models(LONG changed, LONG now)
{
	int models = 0;
	char file[300];
	for (int b = 0; b < M2CACHE_NBUCKETS; b++) {
		for (uint8_t *sh = *(uint8_t **)(ADDR_M2CACHE_BUCKETS + b * 4); sh; sh = *(uint8_t **)(sh + M2S_NEXT)) {
			char *name = (char *)(sh + M2S_NAME);
			size_t len = strnlen(name, M2S_NAMELEN);
			if (name[0] == M2_STALE_MARK || len + 2 > M2S_NAMELEN)
				continue;
			snprintf(file, sizeof file, "%s.m2", name);
			void *was, *will;
			if (file_moved(file, changed, g_appliedMask, now, &was, &will) == 2) {
				dbg1("model marked stale %s: %s -> %s", file, arc_label(was), arc_label(will));
				memmove(name + 1, name, len + 1);
				name[0] = M2_STALE_MARK;
				models++;
			}
		}
	}
	return models;
}

#define ADDR_M2CACHE         0x00CEEFB0u
#define ADDR_TEXPOOL_EMPTY   0x00449010u /* destroys the textures that wait 30 seconds for a new owner */
typedef void (__cdecl *TexPoolEmpty_t)(void);
#define ADDR_GXRS_SET        0x00593710u /* thiscall(device, state, value): remembered, sent at the next draw */
typedef void (__thiscall *GxRsSet_t)(void *dev, int state, void *value);

/* The render state remembers the last texture of each stage by its address. A new one could get the address of one thrown
 * away here, and the game would take it for the one it already sent: so the stages are set to "none" first, and what
 * was sent is forgotten (it is only ever compared). */
static void empty_texture_pool(void)
{
	uint8_t *dev = *(uint8_t **)ADDR_GX_DEVICE;
	uint8_t *sent = dev && *(void **)(dev + GXDEV_STATES) ? *(uint8_t **)(dev + GXDEV_SENT) : NULL;
	for (int s = GXSTATE_TEXTURE; sent && s < GXSTATE_TEXTURE + 8; s++) {
		((GxRsSet_t)ADDR_GXRS_SET)(dev, s, NULL);
		if (*(uintptr_t *)(sent + s * 16))
			*(uintptr_t *)(sent + s * 16) = ~(uintptr_t)0;
	}
	((TexPoolEmpty_t)ADDR_TEXPOOL_EMPTY)();
}
static int purge_stale_models(uint8_t *cache);
static struct { double seconds; int textures, models; } g_last; /* HDPack_LastRefresh */

/* HDPack_LastRefresh() -> seconds, textures rebuilt, models replaced of the last switching (0, 0, 0: none yet) */
static int __fastcall lua_HDPack_LastRefresh(void *L)
{
	lua_pushnumber(L, g_last.seconds);
	lua_pushnumber(L, g_last.textures);
	lua_pushnumber(L, g_last.models);
	return 3;
}

/* HDPack_Refresh() -> yeniden kurulan doku sayısı | nil
 * Son yenilemeden bu yana açılıp kapanan paketlerden etkilenen ve ekranda
 * kullanılan dokuları yeni boyutlarıyla baştan kurar. */
static int refresh_core_body(int glue);
static int refresh_core(int glue)
{
	static int busy;
	if (busy) {
		hdlog("refresh already running: nested call ignored");
		return 0;
	}
	busy = 1;
	g_skippedObjects = 0;
	int r = refresh_core_body(glue);
	busy = 0;
	return r;
}

static int refresh_core_body(int glue)
{
	LONG now = g_wantMask, changed = now ^ g_appliedMask;
	LONG before = g_appliedMask;
	front_ensure();
	if (now)
		g_everOff = 1;
	InterlockedExchange(&g_offMask, now); /* bundan sonra her dosya yeni seçimle okunur */
	int reloaded = 0, failed = 0, seen = 0, other = 0, images = 0;
	double t0 = ms_now();
	dbg_reset_budget();
	{ /* the walk through the whole memory is done once, at the end */
		MEMORYSTATUSEX m = {.dwLength = sizeof m};
		if (g_debug)
			memlog("before refresh");
		else if (GlobalMemoryStatusEx(&m))
			hdlog("memory before refresh: %u/%u MB address space used", (unsigned)((m.ullTotalVirtual - m.ullAvailVirtual) >> 20),
			      (unsigned)(m.ullTotalVirtual >> 20));
	}
	if (g_debug) {
		char a[27], b[27], c[27];
		mask_to_letters(before, a), mask_to_letters(now, b), mask_to_letters(changed, c);
		hdlog("D1 refresh start (%s): off before [%s], off now [%s], changed [%s]; skin layout %d, buffer %d",
		      glue ? "glue" : "world", a, b, c, scale_of(*(uint32_t *)VH_LAYOUT_256[1]), g_vhMax);
	}
	/* Order: first everything old goes, then the new is read, so that old and new never lie in memory together, and
	 * nothing is rebuilt that is thrown away a moment later. The world is emptied with the game's own function of a
	 * teleport; it comes back from the next frame on as it always did. Characters and objects do not hang on it: they
	 * look for their piece of land again in every frame as long as they have none (0x69E906). */
	LONG worldChanged = glue ? 0 : changed & ~PACKS_NO_WORLD; /* character screens: no world, units or game objects */
	int models = changed ? mark_stale_models(changed, now) : 0, purged = 0;
	if (models)
		InterlockedExchange(&g_staleUntil, (LONG)(GetTickCount() + 60000));
	int users = worldChanged ? stale_users() : 0, wmos = 0, world = 0, loaded = 0;
	if (worldChanged) {
		uintptr_t areas = *(uintptr_t *)ADDR_MAP_AREAS;
		loaded = areas && !(areas & 1);
		wmos = evict_mapobjs(changed);
		if (loaded && (wmos || (users & USED_BY_WORLD) || (worldChanged & ~PACKS_NO_LAND))) {
			((MapUnloadAll_t)ADDR_MAP_UNLOAD_ALL)();
			*(uint32_t *)ADDR_WORLD_SNAP = 1;
			world = 1;
			free_evicted_mapobjs();
		}
	}
	if (models) {
		purged = purge_stale_models((uint8_t *)ADDR_M2CACHE);
		empty_texture_pool();
	}
	double tWorld = ms_now();
	if (changed) {
		/* önce listeyi topla (yeniden kurma listeyi değiştirmez, yine de güvenli) */
		static uint8_t *texs[65536];
		int n = 0;
		uintptr_t link = *(uintptr_t *)ADDR_TEX_LIST_LINK;
		uintptr_t t = *(uintptr_t *)ADDR_TEX_LIST_HEAD;
		while (t && !(t & 1) && n < 65536) {
			texs[n++] = (uint8_t *)t;
			t = *(uintptr_t *)(t + link + 4);
		}
		for (int i = 0; i < n; i++) {
			uint8_t *tex = texs[i];
			const char *name = (const char *)(tex + TEX_NAME);
			uint8_t *gx = *(uint8_t **)(tex + TEX_GX);
			void *was, *will;
			int moved;
			if (*(void **)(tex + TEX_ASYNC) || !name[0])
				continue; /* hâlâ yükleniyor ya da adsız: zaten güncel seçimle kurulacak */
			if (!gx) {
				/* Bellekte çözülmüş görüntü (karakter parçaları: ten, yüz, saç...). Biçimi
				 * çözücünün seçtiği (3/4/5) olanlar da yeniden çözülür; istek
				 * reload_image_texture'da oyunun asıl isteğine döndürülür. */
				if (*(void **)(tex + TEX_BITS) && (moved = file_moved(name, changed, g_appliedMask, now, &was, &will)) != 0) {
					if (moved == 2) {
						int fmt0 = *(int *)(tex + TEX_FORMAT), w0 = *(int *)(tex + TEX_W), h0 = *(int *)(tex + TEX_H);
						int ok = reload_image_texture(tex);
						ok ? images++ : failed++;
						dbg1("image %s %s: %s -> %s, %dx%d fmt %d -> %dx%d fmt %d", ok ? "re-decoded" : "FAILED", name,
						     arc_label(was), arc_label(will), w0, h0, fmt0, *(int *)(tex + TEX_W), *(int *)(tex + TEX_H),
						     *(int *)(tex + TEX_FORMAT));
					} else {
						dbg2("image unchanged %s (still %s)", name, arc_label(was));
					}
				} else if (*(void **)(tex + TEX_BITS)) {
					dbg2("image not touched %s", name);
				} else {
					dbg2("image without bits skipped %s", name);
				}
				continue;
			}
			/* Yalnızca dosyadan akan standart BLP dokuları. Karakter/saç gibi
			 * çözülmüş veriyi bellekte tutan, kendi geri çağırması olan dokular
			 * bu yolla kurulamaz; onlar yeniden birleştirilince güncellenir. */
			if (*(uintptr_t *)(gx + GXTEX_USERFUNC) != ADDR_TEX_BLP_CALLBACK ||
			    *(uint8_t **)(gx + GXTEX_USERARG) != tex) {
				other++;
				if (g_debug && file_moved(name, changed, g_appliedMask, now, &was, &will))
					dbg1("texture with its own callback (0x%08X) not rebuilt here: %s", (unsigned)*(uintptr_t *)(gx + GXTEX_USERFUNC), name);
				continue;
			}
			seen++;
			moved = file_moved(name, changed, g_appliedMask, now, &was, &will);
			if (!moved)
				continue;
			if (moved == 1) {
				dbg2("texture unchanged %s (still %s)", name, arc_label(was));
				continue;
			}
			int ok = reload_texture(tex);
			ok ? reloaded++ : failed++;
			dbg1("texture %s %s: %s -> %s, now %ux%u", ok ? "rebuilt" : "FAILED", name, arc_label(was), arc_label(will),
			     *(uint32_t *)(gx + GXTEX_DESC), *(uint32_t *)(gx + GXTEX_DESC + 4));
		}
	}
	double tTex = ms_now();
	free(g_pasteRoom), g_pasteRoom = NULL, g_pasteRoomSize = 0;
	/* what DMorph changed in the rows by itself (hidden horns) is taken off first, so it is never kept as a pack's own row */
	if (changed && HdTablesHook)
		HdTablesHook(0);
	uint32_t dbcs = changed ? reload_dbcs(changed, now) : 0;
	if (changed && HdTablesHook)
		HdTablesHook(1);
	int layoutBefore = scale_of(*(uint32_t *)VH_LAYOUT_256[1]);
	set_skin_layout(wanted_skin_scale(now));
	int layout = scale_of(*(uint32_t *)VH_LAYOUT_256[1]) != layoutBefore;
	if ((changed & g_skinPacks) || layout)
		reset_corpse_skins();
	int doodads = 0, units = 0, gobjs = 0;
	if (worldChanged) {
		if (scene_ready()) {
			if ((worldChanged & ~PACKS_NO_BODY) || (users & USED_BY_BODIES) || images || failed || layout || (dbcs & ~TABLES_NO_BODY))
				units = rebuild_units();
			gobjs = rebuild_gameobjects();
		} else if (*(void **)ADDR_WORLD_SCENE) {
			hdlog("world scene not ready: characters and game objects not rebuilt");
		}
		if (!loaded) /* no land: what stands there all the same, one by one */
			doodads = rebuild_doodads();
	}
	if (models && units + gobjs + doodads) { /* what these still used until now */
		purged += purge_stale_models((uint8_t *)ADDR_M2CACHE);
		empty_texture_pool();
	}
	g_staleFreed += purged;
	g_appliedMask = now;
	if (g_debug)
		hdlog("D1 refresh timing: models+world %.0f ms, textures %.0f ms, DBC+characters %.0f ms; detail lines left %ld/%ld",
		      tWorld - t0, tTex - tWorld, ms_now() - tTex, (long)g_dbgBudget1, (long)g_dbgBudget2);
	if (changed)
		g_last.seconds = (ms_now() - t0) / 1000, g_last.textures = reloaded + images, g_last.models = models;
	hdlog("refresh: %d BLP textures scanned, %d rebuilt, %d images re-decoded, %d failed, %d other textures skipped; %d models, %d buildings evicted; "
	      "%d DBC; world %s; %d characters, %d doodads, %d game objects rebuilt; %d old models freed; %.0f ms",
	      seen, reloaded, images, failed, other, models, wmos, __builtin_popcount(dbcs), world ? "reloading" : loaded ? "stays" : "not loaded",
	      units, doodads, gobjs, purged, ms_now() - t0);
	if (g_skippedObjects)
		hdlog("refresh: %d characters/objects skipped (gone or changed during the rebuild)", g_skippedObjects);
	memlog("after refresh");
	return reloaded;
}

/* Checked on every API call. Moving to a listed server (its realm list, or one of
 * its realms behind a proxy) locks the DLL and asks for every pack to be
 * turned back on. The packs are restored by the next HDPack_Refresh, which the
 * addon schedules at a safe moment (never while the world is loading). */
static int enforce_server(void)
{
	if (g_locked)
		return 0;
	if (server_ok_now())
		return 1;
	InterlockedExchange(&g_locked, 1);
	InterlockedExchange(&g_wantMask, 0);
	hdlog("server not supported: HD Switch locked, all packs will be restored");
	return 0;
}

static int __fastcall lua_HDPack_Refresh(void *L)
{
	if (!g_hooksOk || !enforce_server()) {
		/* locked: only the one restoring refresh (back to all packs on) */
		if (g_hooksOk && g_locked && (g_appliedMask || g_offMask))
			refresh_core(0);
		lua_pushnil(L);
		return 1;
	}
	lua_pushnumber(L, refresh_core(0));
	return 1;
}

/* --- character select / create (glue screens) --------------------------------
 * Addons are not loaded there, so the DLL adds the button itself: right after
 * the game registers the glue script functions (call site 0x46A880), the HDPack
 * functions are registered in that Lua state too and dll/glue.lua is executed. */
#define ADDR_GLUE_REGISTER_CALL  0x0046A880u /* call 0x46ABB0 (glue script functions) */
#define ADDR_GLUE_REGISTER       0x0046ABB0u
#define ADDR_FRAMESCRIPT_EXECUTE 0x00704CD0u /* fastcall(code, chunk name), as RunScript */
#define ADDR_CREATE_COMPONENT    0x00B42078u /* CCharacterComponent* of the character being created */
#define ADDR_CREATE_SCENE        0x00B420F0u /* character create scene */
#define ADDR_CREATE_APPLY        0x00470B70u /* fastcall(desc, 1): new component + model from desc (sex change path) */
#define COMPONENT_DESC           0x18        /* copy of the description (0x5B dwords, 0x476B90) */
#define DESC_SIZE                0x16C
#define COMPONENT_MODEL          0x38
/* Character select keeps one component + model per listed character (entry +0x110)
 * and only builds one when the slot is empty (0x472A67), so re-selecting shows the
 * old model. Releasing them through the game's own release (also used when the
 * list is refreshed) makes the next selection build the character from the new files. */
#define ADDR_CHARLIST            0x00B42144u /* character entries, 0x120 bytes each */
#define ADDR_CHARLIST_COUNT      0x00B42140u
#define CHARLIST_STRIDE          0x120
#define CHARENTRY_COMPONENT      0x110
#define CHARENTRY_MODEL          0x114       /* released by 0x473700 but not cleared */
#define ADDR_CHARENTRY_RELEASE   0x00473700u /* thiscall(entry) */
typedef void (__fastcall *CharEntryRelease_t)(void *entry, void *unused);
typedef void (__fastcall *FrameScriptExecute_t)(const char *code, const char *name);
typedef void (__fastcall *CreateApply_t)(void *desc, int rebuild);
#include "glue_lua.h"

/* Rebuilds the character on the create screen from its current description, the
 * way the game does on a sex change, so race, sex, skin, face and hair stay as
 * they are while the model, textures and skin are read with the new selection. */
static int rebuild_create_character(void)
{
	uint8_t *comp = *(uint8_t **)ADDR_CREATE_COMPONENT;
	if (!comp || !*(void **)ADDR_CREATE_SCENE || !*(void **)(comp + COMPONENT_MODEL))
		return 0;
	uint8_t desc[DESC_SIZE];
	memcpy(desc, comp + COMPONENT_DESC, sizeof desc);
	((CreateApply_t)ADDR_CREATE_APPLY)(desc, 1);
	return 1;
}

static int release_select_characters(void)
{
	uint8_t *list = *(uint8_t **)ADDR_CHARLIST;
	uint32_t count = *(uint32_t *)ADDR_CHARLIST_COUNT;
	int n = 0;
	if (!list || count > 64)
		return 0;
	for (uint32_t i = 0; i < count; i++) {
		uint8_t *e = list + i * CHARLIST_STRIDE;
		if (!*(void **)(e + CHARENTRY_COMPONENT))
			continue;
		((CharEntryRelease_t)ADDR_CHARENTRY_RELEASE)(e, NULL);
		*(void **)(e + CHARENTRY_MODEL) = NULL; /* never released twice */
		n++;
	}
	return n;
}

/* HDPack_RefreshGlue("select" | "create" | "none") -> refreshed texture count | nil
 * Like HDPack_Refresh without the world steps. On the create screen it also
 * rebuilds the character; on the select screen it releases the stored
 * characters, and Lua re-selects the current one so it is built again. */
static int __fastcall lua_HDPack_RefreshGlue(void *L)
{
	const char *screen = lua_gettop(L) >= 1 ? lua_tostring(L, 1) : NULL;
	if (!g_hooksOk || !enforce_server()) {
		if (g_hooksOk && g_locked && (g_appliedMask || g_offMask))
			refresh_core(1);
		lua_pushnil(L);
		return 1;
	}
	LONG changed = g_wantMask ^ g_appliedMask;
	int n = refresh_core(1);
	if (changed && screen && !strcmp(screen, "create") && rebuild_create_character())
		hdlog("character create: character rebuilt");
	if (changed && screen && !strcmp(screen, "select")) {
		int r = release_select_characters();
		hdlog("character select: %d characters released, rebuilt on selection", r);
	}
	lua_pushnumber(L, n);
	return 1;
}

/* HDPack_Update() -> newer version string ("1.2.3") | nil (none, not checked yet, or off) */
static int __fastcall lua_HDPack_Update(void *L)
{
	if (g_updateDone && g_latest[0] && !g_locked)
		lua_pushstring(L, g_latest);
	else
		lua_pushnil(L);
	return 1;
}

/* HDPack_Info() -> version, hooks installed and allowed, status, locked */
static int __fastcall lua_HDPack_Info(void *L)
{
	int ok = enforce_server();
	lua_pushstring(L, HDT_VERSION);
	lua_pushboolean(L, g_hooksOk && ok);
	lua_pushstring(L, ok ? g_status : "not available on this server");
	lua_pushboolean(L, !ok);
	return 4;
}

/* --- paket denetimi -----------------------------------------------------------
 * HDPack_Scan(): Data klasöründeki HD paketlerinin SHA-256'sını arka planda hesaplar (the files that PackNames.h counts
 * as HD packs: patch-hd-X, patch-hd-X2, patch-Z-zhd-X, patch-Z-zhd-X2; not the login screens patch-c and patch-l);
 * eklenti bunları desteklenen setle (PackRefs.lua, sürüm betiğinin ürettiği) karşılaştırır. Sonuç
 * boyut ve değişme zamanıyla ayar dosyasında ([PackHashes]) saklanır; değişmeyen paket yeniden okunmaz.
 * İş parçacığı kendi DLL referansını tutar ve son adımda bırakır (güncelleme kontrolüyle aynı). */
typedef struct { uint32_t h[8]; uint64_t len; uint8_t buf[64]; uint32_t used; } Sha256;
static const uint32_t SHA_K[64] = {
	0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
	0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
	0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
	0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
	0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
	0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
	0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
	0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2};
#define ROR32(x, n) (((x) >> (n)) | ((x) << (32 - (n))))

static void sha256_block(Sha256 *c, const uint8_t *p)
{
	uint32_t w[64], a, b, d, e, f, g, h, k, t1, t2;
	for (int i = 0; i < 16; i++)
		w[i] = (uint32_t)p[i * 4] << 24 | (uint32_t)p[i * 4 + 1] << 16 | (uint32_t)p[i * 4 + 2] << 8 | p[i * 4 + 3];
	for (int i = 16; i < 64; i++)
		w[i] = w[i - 16] + (ROR32(w[i - 15], 7) ^ ROR32(w[i - 15], 18) ^ (w[i - 15] >> 3)) + w[i - 7] +
		       (ROR32(w[i - 2], 17) ^ ROR32(w[i - 2], 19) ^ (w[i - 2] >> 10));
	a = c->h[0], b = c->h[1], k = c->h[2], d = c->h[3], e = c->h[4], f = c->h[5], g = c->h[6], h = c->h[7];
	for (int i = 0; i < 64; i++) {
		t1 = h + (ROR32(e, 6) ^ ROR32(e, 11) ^ ROR32(e, 25)) + ((e & f) ^ (~e & g)) + SHA_K[i] + w[i];
		t2 = (ROR32(a, 2) ^ ROR32(a, 13) ^ ROR32(a, 22)) + ((a & b) ^ (a & k) ^ (b & k));
		h = g, g = f, f = e, e = d + t1, d = k, k = b, b = a, a = t1 + t2;
	}
	c->h[0] += a, c->h[1] += b, c->h[2] += k, c->h[3] += d, c->h[4] += e, c->h[5] += f, c->h[6] += g, c->h[7] += h;
}

static void sha256_init(Sha256 *c)
{
	static const uint32_t iv[8] = {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
	                               0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19};
	memcpy(c->h, iv, sizeof iv);
	c->len = 0, c->used = 0;
}

static void sha256_update(Sha256 *c, const uint8_t *p, size_t n)
{
	c->len += n;
	if (c->used) {
		while (n && c->used < 64)
			c->buf[c->used++] = *p++, n--;
		if (c->used < 64)
			return;
		sha256_block(c, c->buf), c->used = 0;
	}
	for (; n >= 64; p += 64, n -= 64)
		sha256_block(c, p);
	memcpy(c->buf, p, n), c->used = (uint32_t)n;
}

static void sha256_hex(Sha256 *c, char out[65])
{
	uint64_t bits = c->len * 8;
	uint8_t pad = 0x80, zero = 0, lenb[8];
	sha256_update(c, &pad, 1);
	while (c->used != 56)
		sha256_update(c, &zero, 1);
	for (int i = 0; i < 8; i++)
		lenb[i] = (uint8_t)(bits >> (56 - i * 8));
	sha256_update(c, lenb, 8);
	for (int i = 0; i < 8; i++)
		snprintf(out + i * 8, 9, "%08x", (unsigned)c->h[i]);
}

#define SCAN_MAX 48
typedef struct { char name[24]; double size; char sha[65]; char letter; } ScanEntry; /* sha "" : okunamadı */
static ScanEntry g_scan[SCAN_MAX];
static volatile LONG g_scanState;           /* 0 hiç, 1 sürüyor, 2 bitti */
static volatile LONG g_scanCount, g_scanDoneMB, g_scanTotalMB;

static int scan_cmp(const void *a, const void *b) { return _stricmp(((const ScanEntry *)a)->name, ((const ScanEntry *)b)->name); }

/* Data klasörü: ayar dosyasında datadir varsa o (testler), yoksa oyunun klasöründeki Data */
static void data_dir(char *out, size_t size, const char *ini)
{
	GetPrivateProfileStringA("Test", "datadir", "", out, (DWORD)size, ini);
	if (out[0]) {
		size_t n = strlen(out);
		if (out[n - 1] != '\\' && n + 1 < size)
			out[n] = '\\', out[n + 1] = 0;
		return;
	}
	GetModuleFileNameA(NULL, out, (DWORD)size);
	char *slash = strrchr(out, '\\');
	snprintf(slash ? slash + 1 : out, size - (size_t)((slash ? slash + 1 : out) - out), "Data\\");
}

/* The HD packs in the folder (ends with \), by name. */
static int scan_list(const char *dir, ScanEntry *found)
{
	char path[MAX_PATH + 64];
	int n = 0;
	snprintf(path, sizeof path, "%.290spatch-*.mpq", dir);
	WIN32_FIND_DATAA fd;
	HANDLE fh = FindFirstFileA(path, &fd);
	if (fh == INVALID_HANDLE_VALUE)
		return 0;
	do {
		if (n == SCAN_MAX || strlen(fd.cFileName) >= sizeof found[n].name || (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY))
			continue;
		snprintf(path, sizeof path, "%.290s%.23s", dir, fd.cFileName);
		int bit = PackBit(path, plain_ok);
		if (bit < 0)
			continue;
		memset(&found[n], 0, sizeof found[n]);
		snprintf(found[n].name, sizeof found[n].name, "%s", fd.cFileName);
		found[n++].letter = (char)('A' + bit);
	} while (FindNextFileA(fh, &fd));
	FindClose(fh);
	qsort(found, (size_t)n, sizeof found[0], scan_cmp);
	return n;
}

/* 1: the game has this file open as one of its archives */
static int scan_loaded(const char *name)
{
	int in = 0;
	EnterCriticalSection((LPCRITICAL_SECTION)ADDR_ARCHIVE_LOCK);
	uintptr_t a = *(uintptr_t *)ADDR_ARCHIVE_HEAD;
	for (int i = 0; a && !(a & 1) && i < MAX_ARCHIVES && !in; i++, a = *(uintptr_t *)(a + ARC_NEXT))
		in = !_stricmp(arc_label((void *)a), name);
	LeaveCriticalSection((LPCRITICAL_SECTION)ADDR_ARCHIVE_LOCK);
	return in;
}

static DWORD WINAPI scan_thread(void *arg) /* arg: bu DLL, iş parçacığı boyunca referanslı */
{
	char ini[MAX_PATH + 32], dir[MAX_PATH + 32], path[MAX_PATH + 64], cached[128];
	ini_path(ini, sizeof ini, HDS_FILE ".ini");
	data_dir(dir, sizeof dir, ini);
	SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
	static ScanEntry found[SCAN_MAX];
	WIN32_FILE_ATTRIBUTE_DATA at[SCAN_MAX];
	int n = scan_list(dir, found);
	double total = 0;
	for (int i = 0; i < n; i++) {
		snprintf(path, sizeof path, "%.290s%.23s", dir, found[i].name);
		if (!GetFileAttributesExA(path, GetFileExInfoStandard, &at[i]))
			memset(&at[i], 0, sizeof at[i]);
		found[i].size = (double)at[i].nFileSizeHigh * 4294967296.0 + at[i].nFileSizeLow;
		total += found[i].size;
	}
	InterlockedExchange(&g_scanTotalMB, (LONG)(total / 1048576.0));
	InterlockedExchange(&g_scanDoneMB, 0);
	double done = 0;
	uint8_t *buf = malloc(1 << 20);
	for (int i = 0; i < n; i++) {
		ScanEntry *e = &found[i];
		char key[32], stamp[64];
		snprintf(key, sizeof key, "%s", e->name);
		for (char *k = key; *k; k++)
			if (*k >= 'A' && *k <= 'Z')
				*k += 32;
		snprintf(stamp, sizeof stamp, "%lu:%lu:%lu:%lu", at[i].nFileSizeHigh, at[i].nFileSizeLow,
		         at[i].ftLastWriteTime.dwHighDateTime, at[i].ftLastWriteTime.dwLowDateTime);
		GetPrivateProfileStringA("PackHashes", key, "", cached, sizeof cached, ini);
		size_t sl = strlen(stamp);
		if (!strncmp(cached, stamp, sl) && cached[sl] == ' ' && strlen(cached + sl + 1) == 64) {
			memcpy(e->sha, cached + sl + 1, 65);
		} else if (buf) {
			snprintf(path, sizeof path, "%.290s%.23s", dir, e->name);
			HANDLE f = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL,
			                       OPEN_EXISTING, FILE_FLAG_SEQUENTIAL_SCAN, NULL);
			if (f != INVALID_HANDLE_VALUE) {
				Sha256 c;
				sha256_init(&c);
				DWORD got;
				double read = 0;
				while (ReadFile(f, buf, 1 << 20, &got, NULL) && got) {
					sha256_update(&c, buf, got);
					read += got;
					InterlockedExchange(&g_scanDoneMB, (LONG)((done + read) / 1048576.0));
				}
				CloseHandle(f);
				if (read == e->size) {
					sha256_hex(&c, e->sha);
					char line[160];
					snprintf(line, sizeof line, "%s %s", stamp, e->sha);
					WritePrivateProfileStringA("PackHashes", key, line, ini);
				}
			}
		}
		done += e->size;
		InterlockedExchange(&g_scanDoneMB, (LONG)(done / 1048576.0));
	}
	free(buf);
	memcpy(g_scan, found, sizeof found[0] * (size_t)n);
	InterlockedExchange(&g_scanCount, n);
	for (int i = 0; i < n; i++)
		hdlog("pack check: %s %.0f %s", g_scan[i].name, g_scan[i].size, g_scan[i].sha[0] ? g_scan[i].sha : "unreadable");
	InterlockedExchange(&g_scanState, 2);
	FreeLibraryAndExitThread((HMODULE)arg, 0);
	return 0;
}

/* HDPack_Scan([again]) -> "running"|"done"|"failed", MB done, MB total, number of packs found.
 * Starts the check on the first call (or with again=1 after one finished). */
static int __fastcall lua_HDPack_Scan(void *L)
{
	int again = lua_gettop(L) >= 1 && lua_tonumber(L, 1) == 1;
	if (g_scanState == 0 || (g_scanState == 2 && again)) {
		HMODULE self = NULL;
		InterlockedExchange(&g_scanState, 1);
		InterlockedExchange(&g_scanCount, 0);
		if (!GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS, (LPCSTR)(void *)scan_thread, &self)) {
			InterlockedExchange(&g_scanState, 0);
			lua_pushstring(L, "failed");
			return 1;
		}
		HANDLE t = CreateThread(NULL, 0, scan_thread, self, 0, NULL);
		if (!t) {
			FreeLibrary(self);
			InterlockedExchange(&g_scanState, 0);
			lua_pushstring(L, "failed");
			return 1;
		}
		CloseHandle(t);
	}
	lua_pushstring(L, g_scanState == 2 ? "done" : "running");
	lua_pushnumber(L, g_scanDoneMB);
	lua_pushnumber(L, g_scanTotalMB);
	lua_pushnumber(L, g_scanState == 2 ? g_scanCount : 0);
	return 4;
}

/* HDPack_ScanEntry(i) -> file name, size in bytes, SHA-256 (nil if it could not be read), letter of its switch, in use by
 * the running game; i = 1..count */
static int __fastcall lua_HDPack_ScanEntry(void *L)
{
	int i = lua_gettop(L) >= 1 ? (int)lua_tonumber(L, 1) : 0;
	if (g_scanState != 2 || i < 1 || i > g_scanCount) {
		lua_pushnil(L);
		return 1;
	}
	const ScanEntry *e = &g_scan[i - 1];
	lua_pushstring(L, e->name);
	lua_pushnumber(L, e->size);
	if (e->sha[0])
		lua_pushstring(L, e->sha);
	else
		lua_pushnil(L);
	char letter[2] = {e->letter, 0};
	lua_pushstring(L, letter);
	lua_pushboolean(L, scan_loaded(e->name));
	return 5;
}

static int __fastcall lua_HDPack_RefreshGlue(void *L);

/* Açılış teşhisi (bir kez, arayüz yüklenirken; yükleyici kilidi altında değil):
 * aynı adlı ikinci bir HDToggle kopyası (eski elle kurulumdan kalan, dlls.txt'te ikinci
 * satır) her zaman bildirilir; debug açıkken yüklü modüller ve dlls.txt yazılır. */
static void startup_diagnostics(void)
{
	static int done;
	if (done)
		return;
	done = 1;
	char me[MAX_PATH];
	GetModuleFileNameA(g_self, me, sizeof me);
	HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPMODULE, GetCurrentProcessId());
	int copies = 0;
	if (snap != INVALID_HANDLE_VALUE) {
		MODULEENTRY32 e;
		e.dwSize = sizeof e;
		for (BOOL ok = Module32First(snap, &e); ok; ok = Module32Next(snap, &e)) {
			if (!_stricmp(e.szModule, "HDToggle.dll") && _stricmp(e.szExePath, me)) {
				copies++;
				hdlog("WARNING: another HDToggle.dll is loaded too: %s. Remove it and its line in dlls.txt; "
				      "only %s should be loaded", e.szExePath, me);
			}
			dbg1("module %s (%lu KB) %s", e.szModule, (unsigned long)(e.modBaseSize / 1024), e.szExePath);
		}
		CloseHandle(snap);
	}
	if (g_debug) {
		char path[MAX_PATH + 32];
		GetModuleFileNameA(NULL, path, sizeof path);
		char *sl = strrchr(path, '\\');
		snprintf(sl ? sl + 1 : path, sizeof path - (size_t)((sl ? sl + 1 : path) - path), "dlls.txt");
		FILE *f = fopen(path, "r");
		char line[300];
		hdlog("D1 debug level %d; this DLL: %s; game: %s", g_debug, me, path);
		while (f && fgets(line, sizeof line, f)) {
			line[strcspn(line, "\r\n")] = 0;
			hdlog("D1 dlls.txt: %s", line);
		}
		if (f)
			fclose(f);
	}
	(void)copies;
}

static void register_lua(void)
{
	startup_diagnostics();
	RegisterFunc_t reg = (RegisterFunc_t)ADDR_REGISTER_FUNC;
	reg("HDPack_List", (void *)lua_HDPack_List);
	reg("HDPack_Set", (void *)lua_HDPack_Set);
	reg("HDPack_SetMany", (void *)lua_HDPack_SetMany);
	reg("HDPack_Memory", (void *)lua_HDPack_Memory);
	reg("HDPack_LastRefresh", (void *)lua_HDPack_LastRefresh);
	reg("HDPack_Refresh", (void *)lua_HDPack_Refresh);
	reg("HDPack_Info", (void *)lua_HDPack_Info);
	reg("HDPack_Update", (void *)lua_HDPack_Update);
	reg("HDPack_Scan", (void *)lua_HDPack_Scan);
	reg("HDPack_ScanEntry", (void *)lua_HDPack_ScanEntry);
}

/* --- teşhis: oyunun bir dokuyu yükleyemeyip beyaz/varsayılanla değiştirdiği yerler.
 * Davranış değişmez; her doku adı bir kez günlüğe yazılır. */
#define ADDR_LOCKFAIL_CALL  0x004488FAu /* UpdateBlpTextureAsync: GxTex_Lock'ta dosya okunamadı */
#define ADDR_ASYNCFAIL_CALL 0x0044A513u /* yükleme tamamlanınca BLP işlenemedi */
void *g_origLockDefault; /* asm köprüsü kullanır */
static void (__fastcall *g_origAsyncDefault)(void *list, uint8_t *tex);
static char g_failSeen[64][96];
static int g_failCount;

static void note_texfail(const char *why, const char *name)
{
	if (!name)
		name = "?";
	for (int i = 0; i < g_failCount && i < 64; i++)
		if (!strncmp(g_failSeen[i], name, sizeof g_failSeen[i] - 1))
			return;
	if (g_failCount < 64)
		snprintf(g_failSeen[g_failCount], sizeof g_failSeen[0], "%s", name);
	g_failCount++;
	hdlog("texture failed to load (%s): %s", why, name);
}

void __cdecl hdt_note_lockfail(const char *name) { note_texfail("re-read", name); }

/* call 0x448920 yerine: esi = doku adı; kayıt alıp asıl fonksiyona atlar */
__asm__(".globl _hdt_lockfail_stub\n"
        "_hdt_lockfail_stub:\n"
        "  pushal\n"
        "  pushl %esi\n"
        "  call _hdt_note_lockfail\n"
        "  addl $4, %esp\n"
        "  popal\n"
        "  jmp *_g_origLockDefault\n");
void hdt_lockfail_stub(void);

static void __fastcall hook_async_default(void *list, uint8_t *tex)
{
	note_texfail("first load", tex ? (const char *)(tex + TEX_NAME) : NULL);
	g_origAsyncDefault(list, tex);
}

/* --- incomplete mip chains (white textures) ------------------------------------
 * Next to DMorph MissingMips.h does this, for every player and better (it makes the missing copies instead of borrowing
 * the bigger one); this one came first and took its work away, so there it is left out.
 * Several HD pack BLPs that are not square (512x128 casting bar border, 512x256
 * daggers...) lack their last mip level: the 1x1 entry has size 0. The first load
 * tolerates it, but when a texture has to be uploaded again (device reset, window
 * or resolution change, a toggle) the game reloads the file synchronously
 * (0x4489A0), wants every level down to 1x1 (count from the size, 0x5A4AC0) and
 * fills the texture with white when one is missing ("Texture %s not loaded --
 * replaced with default"). With DXT every level of 4x4 or less is exactly one
 * block, so a missing one-block level is the previous one-block level: right after
 * that reload path reads the header (call 0x4489F6 -> 0x5A7B40) the in-memory mip
 * table is completed. Files are not changed. */
#define ADDR_BLP_OPEN_CALL 0x004489F6u /* in 0x4489A0: call CBLPFile::Open */
#define ADDR_BLP_OPEN      0x005A7B40u /* thiscall(blp, name, flag), ret 8 */
#define BLP_COMPRESSION    0x0C        /* byte: 2 = DXT */
#define BLP_HASMIPS        0x0F
#define BLP_WIDTH          0x10
#define BLP_HEIGHT         0x14
#define BLP_MIPOFS         0x18        /* 16 dwords */
#define BLP_MIPSIZE        0x58        /* 16 dwords */
#ifndef HDS_IN_HELPER
typedef int (__thiscall *BlpOpen_t)(void *blp, const char *name, int flag);
static int g_mipFixed;

static int complete_mip_chain(uint8_t *blp)
{
	if (blp[BLP_COMPRESSION] != 2 || !blp[BLP_HASMIPS])
		return 0;
	uint32_t w = *(uint32_t *)(blp + BLP_WIDTH), h = *(uint32_t *)(blp + BLP_HEIGHT);
	uint32_t *ofs = (uint32_t *)(blp + BLP_MIPOFS), *size = (uint32_t *)(blp + BLP_MIPSIZE);
	if (!w || !h)
		return 0;
	int fixed = 0;
	uint32_t pw = w, ph = h;
	for (int i = 1; i < 16 && (pw > 1 || ph > 1); i++) {
		uint32_t lw = pw > 1 ? pw / 2 : 1, lh = ph > 1 ? ph / 2 : 1;
		/* both levels one DXT block: the data is interchangeable */
		if (!size[i] && size[i - 1] && pw <= 4 && ph <= 4) {
			ofs[i] = ofs[i - 1];
			size[i] = size[i - 1];
			fixed++;
		}
		pw = lw, ph = lh;
	}
	return fixed;
}

static int __fastcall hook_blp_open(uint8_t *blp, void *edx, const char *name, int flag)
{
	(void)edx;
	int r = ((BlpOpen_t)ADDR_BLP_OPEN)(blp, name, flag);
	if (r && complete_mip_chain(blp) && g_mipFixed++ < 64)
		hdlog("mip chain completed (missing last level in the pack): %s", name ? name : "?");
	return r;
}
#endif

/* --- stale texture info in the character texture cache (crash at 0x477FE8) ---------
 * Skin compositing does not read a section texture's size from the texture: it
 * goes through a TextureCache entry (TextureCache.cpp, CACHEENTRY) that copies the
 * info once (0x47B150: +0x1C width, +0x20 height, +0x24 format, +0x28 mip count...,
 * from TextureGetInfo 0x44B430) and keeps it while +0x1C is non-zero. A refresh
 * re-decodes such textures in place with the new file (other size, fewer mips);
 * the entry kept the old HD info, so the blit walked mip levels the new image
 * does not have and read address 2. At each of the 5 call sites the cached info is
 * compared with the texture and dropped when it differs; the game recomputes it. */
#define ADDR_TEXCACHE_GETINFO 0x0047B150u /* fastcall(entry, out, flag), ret 4 */
#define TEXCACHE_TEXTURE      0x18
#define TEXCACHE_W            0x1C
#define TEXCACHE_H            0x20
#define TEXCACHE_FORMAT       0x24
static const uintptr_t TEXCACHE_CALLS[] = {0x00476EF2u, 0x00476FA4u, 0x00477025u, 0x004770B2u, 0x0047712Du};
typedef int (__fastcall *TexCacheGetInfo_t)(uint8_t *entry, void *out, int flag);
static int g_texInfoDropped;

static int __fastcall hook_texcache_getinfo(uint8_t *entry, void *out, int flag)
{
	uint8_t *tex = entry ? *(uint8_t **)(entry + TEXCACHE_TEXTURE) : NULL;
	if (tex && *(uint32_t *)(entry + TEXCACHE_W) && *(void **)(tex + TEX_BITS) &&
	    (*(uint32_t *)(entry + TEXCACHE_W) != *(uint32_t *)(tex + TEX_W) ||
	     *(uint32_t *)(entry + TEXCACHE_H) != *(uint32_t *)(tex + TEX_H) ||
	     *(uint32_t *)(entry + TEXCACHE_FORMAT) != *(uint32_t *)(tex + TEX_FORMAT))) {
		if (g_texInfoDropped++ < 32 || g_debug)
			hdlog("texture cache: outdated size %ux%u -> %ux%u, recomputed: %s",
			      *(uint32_t *)(entry + TEXCACHE_W), *(uint32_t *)(entry + TEXCACHE_H),
			      *(uint32_t *)(tex + TEX_W), *(uint32_t *)(tex + TEX_H), (const char *)(tex + TEX_NAME));
		*(uint32_t *)(entry + TEXCACHE_W) = 0; /* the game recomputes it from the texture */
	}
	return ((TexCacheGetInfo_t)ADDR_TEXCACHE_GETINFO)(entry, out, flag);
}

typedef void (__fastcall *M2CacheClean_t)(uint8_t *cache, void *edx);
typedef void (__fastcall *AsyncCancel_t)(void *read, void *edx);
typedef void (__fastcall *M2SharedDtor_t)(uint8_t *model, void *edx);
static M2CacheClean_t g_origM2Clean;

/* LRU'daki eskimiş modelleri oyunun temizleyicisinin adımlarıyla siler. */
static int purge_stale_models(uint8_t *cache)
{
	int n = 0;
	uint8_t **slot = (uint8_t **)(cache + M2CACHE_LRU_HEAD);
	for (uint8_t *m; (m = *slot) != NULL;) {
		if (m[M2S_NAME] != M2_STALE_MARK) {
			slot = (uint8_t **)(m + M2S_LRU_NEXT);
			continue;
		}
		uint8_t *next = *(uint8_t **)(m + M2S_LRU_NEXT);
		*slot = next;
		if (next)
			*(uint8_t ***)(next + M2S_LRU_SLOT) = slot;
		else
			*(uint8_t ***)(cache + M2CACHE_LRU_TAILSLOT) = slot;
		*(void **)(m + M2S_LRU_SLOT) = NULL;
		*(void **)(m + M2S_LRU_NEXT) = NULL;
		void **read = *(void ***)(m + M2S_ASYNC);
		if (read) {
			void *file = *read;
			((AsyncCancel_t)ADDR_ASYNC_CANCEL)(read, NULL);
			*(void **)(m + M2S_ASYNC) = NULL;
			((SFile2Close_t)ADDR_SFILE2_CLOSE)(file);
		}
		((M2SharedDtor_t)ADDR_M2SHARED_DTOR)(m, NULL);
		((SMemFree_t)ADDR_SMEM_FREE)(m, "delete", -1, 0);
		n++;
	}
	return n;
}

static void __fastcall hook_m2cache_clean(uint8_t *cache, void *edx)
{
	if (cache && (LONG)(GetTickCount() - (DWORD)g_staleUntil) < 0) {
		int n = purge_stale_models(cache);
		if (n) {
			g_staleFreed += n;
			dbg1("%d stale models freed right away", n);
		}
	}
	g_origM2Clean(cache, edx);
}

static void hook_call_site(uintptr_t site, void *hook, void **orig)
{
	if (*(uint8_t *)site != 0xE8)
		return;
	*orig = (void *)(site + 5 + *(int32_t *)(site + 1));
	uint8_t c[5] = {0xE8};
	*(int32_t *)(c + 1) = (int32_t)((uintptr_t)hook - (site + 5));
	patch_bytes(site, c, sizeof c);
}

/* Doku havuzunun boyut sınırını oyunun kendi değerine döndürür (bkz. TEXPOOL_LIMIT).
 * Kilitliyken de yapılır: yalnızca orijinal oyun kodunu geri getirir. */
static void restore_texpool_limit(void)
{
	for (size_t i = 0; i < sizeof TEXPOOL_LIMIT / sizeof TEXPOOL_LIMIT[0]; i++) {
		const uint8_t *op = (const uint8_t *)(TEXPOOL_LIMIT[i] - 2);
		uint32_t cur = *(uint32_t *)TEXPOOL_LIMIT[i];
		if (op[0] != TEXPOOL_LIMIT_OP[i][0] || op[1] != TEXPOOL_LIMIT_OP[i][1]) {
			hdlog("texture pool limit at 0x%08X: unexpected code, left alone", (unsigned)TEXPOOL_LIMIT[i]);
			continue;
		}
		if (cur == TEXPOOL_LIMIT_VALUE)
			continue;
		uint32_t v = TEXPOOL_LIMIT_VALUE;
		patch_bytes(TEXPOOL_LIMIT[i], &v, 4);
		hdlog("texture pool size limit at 0x%08X restored to %u (was %u)", (unsigned)TEXPOOL_LIMIT[i], v, cur);
	}
}

static ComponentInit_t g_componentInit;
/* Birleştirme sistemi tamponunu (VanillaHelpers'ın en büyük ölçeğiyle) ayırdıktan
 * hemen sonra, ilk karakter çizilmeden önce yerleşimi seçime göre ayarla. */
static void hook_component_init(void)
{
	/* tampon g_componentInit içinde 0x44AF90 üzerinden ayrılır: sınır önce düzelmeli */
	restore_texpool_limit();
	/* tampon burada ayrılır: önce paketlerin ten ölçeğini ölç, VanillaHelpers'ın
	 * seçtiğinden büyük bir ölçek gerekiyorsa tamponu o ölçekle ayırt */
	g_vhMarker = scale_of(*(uint32_t *)VH_ALLOC_CONST);
	if (g_vhMarker >= 0 && !g_locked) {
		measure_pack_skins();
		int need = g_vhMarker;
		for (int b = 0; b < 26; b++)
			if (g_packSkin[b] > need)
				need = g_packSkin[b];
		if (need > SKIN_SCALE_MAX)
			need = SKIN_SCALE_MAX;
		if (need > g_vhMarker) {
			uint32_t v = 256u << need;
			for (size_t i = 0; i < sizeof VH_BUFFER / sizeof VH_BUFFER[0]; i++)
				patch_bytes(VH_BUFFER[i], &v, 4);
			hdlog("skin compositing buffer raised to %ux%u for %dx skins", v, v, 1 << need);
		}
	}
	g_componentInit();
	g_vhMax = scale_of(*(uint32_t *)VH_ALLOC_CONST);
	set_skin_layout(wanted_skin_scale(g_offMask));
	hdlog("skin compositing: buffer scale %d, layout %d", g_vhMax, scale_of(*(uint32_t *)VH_LAYOUT_256[1]));
}

static void hook_loadscript(void)
{
	g_loadScript();
	register_lua();
}

/* HDPack_Log("text"): glue.lua reports its errors here (those screens show none) */
static int __fastcall lua_HDPack_Log(void *L)
{
	const char *msg = lua_gettop(L) >= 1 ? lua_tostring(L, 1) : NULL;
	if (msg)
		hdlog("%.400s", msg);
	return 0;
}

static LoadScript_t g_glueRegister;
static void hook_glue_register(void)
{
	g_glueRegister();
	startup_diagnostics();
	RegisterFunc_t reg = (RegisterFunc_t)ADDR_REGISTER_FUNC;
	reg("HDPack_List", (void *)lua_HDPack_List);
	reg("HDPack_Set", (void *)lua_HDPack_Set);
	reg("HDPack_SetMany", (void *)lua_HDPack_SetMany);
	reg("HDPack_Memory", (void *)lua_HDPack_Memory);
	reg("HDPack_LastRefresh", (void *)lua_HDPack_LastRefresh);
	reg("HDPack_Info", (void *)lua_HDPack_Info);
	reg("HDPack_RefreshGlue", (void *)lua_HDPack_RefreshGlue);
	reg("HDPack_Log", (void *)lua_HDPack_Log);
	reg("HDPack_Update", (void *)lua_HDPack_Update);
	((FrameScriptExecute_t)ADDR_FRAMESCRIPT_EXECUTE)(GLUE_LUA, "HDSwitch");
}

/* --- kurulum --------------------------------------------------------------- */
static int patch_bytes(uintptr_t addr, const void *bytes, size_t len)
{
	DWORD old;
	if (!VirtualProtect((void *)addr, len, PAGE_EXECUTE_READWRITE, &old))
		return 0;
	memcpy((void *)addr, bytes, len);
	VirtualProtect((void *)addr, len, old, &old);
	FlushInstructionCache(GetCurrentProcess(), (void *)addr, len);
	return 1;
}

static int find_bytes(const void *needle, size_t len, uintptr_t from, uintptr_t to)
{
	for (uintptr_t p = from; p + len <= to; p++)
		if (memcmp((const void *)p, needle, len) == 0)
			return 1;
	return 0;
}

static int verify_build(void)
{
	static const char build[] = "WoW [Release] Build 5875";
	/* .rdata/.data aralığında sürüm metni */
	return find_bytes(build, sizeof build - 1, 0x007FF000u, 0x00870000u);
}

static int install_hooks(void)
{
	static const uint8_t searchPrologue[9] = {0x55, 0x8B, 0xEC, 0x81, 0xEC, 0x44, 0x02, 0x00, 0x00};
	static const uint8_t registerPrologue[4] = {0x56, 0x57, 0x8B, 0xF9};

	if (!verify_build()) {
		snprintf(g_status, sizeof g_status, "WoW.exe is not build 5875");
		return 0;
	}
	/* a jump of 5 bytes at the start = another DLL's hook (ducielperf loaded before us): it stays behind ours */
	void *before = search_entry_target();
	if (before ? memcmp((uint8_t *)ADDR_STORM_SEARCH + 5, searchPrologue + 5, 4) != 0
	           : memcmp((void *)ADDR_STORM_SEARCH, searchPrologue, sizeof searchPrologue) != 0) {
		snprintf(g_status, sizeof g_status, "the Storm search function was changed by another mod");
		return 0;
	}
	if (memcmp((void *)ADDR_REGISTER_FUNC, registerPrologue, sizeof registerPrologue) != 0) {
		snprintf(g_status, sizeof g_status, "FrameScript_RegisterFunction is not where expected");
		return 0;
	}
	if (*(uint8_t *)ADDR_LOADSCRIPT_CALL != 0xE8) {
		snprintf(g_status, sizeof g_status, "unexpected LoadScriptFunctions call site");
		return 0;
	}

	/* Trampolin: orijinal ilk 9 bayt + 0x6549A9'a atlama */
	uint8_t *tramp = VirtualAlloc(NULL, 32, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
	if (!tramp) {
		snprintf(g_status, sizeof g_status, "could not allocate memory");
		return 0;
	}
	memcpy(tramp, searchPrologue, sizeof searchPrologue);
	tramp[9] = 0xE9;
	*(int32_t *)(tramp + 10) = (int32_t)(ADDR_STORM_SEARCH + 9 - ((uintptr_t)tramp + 14));
	FlushInstructionCache(GetCurrentProcess(), tramp, 32);
	g_stormSearch = (StormSearch_t)tramp;

	/* LoadScriptFunctions: çağrı noktasındaki hedefi (başka bir mod
	 * değiştirmiş olabilir) zincirle. */
	int32_t rel = *(int32_t *)(ADDR_LOADSCRIPT_CALL + 1);
	g_loadScript = (LoadScript_t)(ADDR_LOADSCRIPT_CALL + 5 + rel);
	uint8_t call[5] = {0xE8};
	*(int32_t *)(call + 1) = (int32_t)((uintptr_t)hook_loadscript - (ADDR_LOADSCRIPT_CALL + 5));

	/* CCharacterComponent::Initialize çağrı noktası (yoksa ten ölçeği hiç değişmez) */
	if (*(uint8_t *)ADDR_COMPONENT_INIT_CALL == 0xE8) {
		int32_t crel = *(int32_t *)(ADDR_COMPONENT_INIT_CALL + 1);
		g_componentInit = (ComponentInit_t)(ADDR_COMPONENT_INIT_CALL + 5 + crel);
		uint8_t ccall[5] = {0xE8};
		*(int32_t *)(ccall + 1) = (int32_t)((uintptr_t)hook_component_init - (ADDR_COMPONENT_INIT_CALL + 5));
		patch_bytes(ADDR_COMPONENT_INIT_CALL, ccall, sizeof ccall);
	}

	/* karakter seçim / oluşturma ekranları: çağrı noktası beklenen hedefi göstermiyorsa (başka bir mod) eklenmez */
	if (*(uint8_t *)ADDR_GLUE_REGISTER_CALL == 0xE8 &&
	    ADDR_GLUE_REGISTER_CALL + 5 + *(int32_t *)(ADDR_GLUE_REGISTER_CALL + 1) == ADDR_GLUE_REGISTER) {
		g_glueRegister = (LoadScript_t)ADDR_GLUE_REGISTER;
		uint8_t gcall[5] = {0xE8};
		*(int32_t *)(gcall + 1) = (int32_t)((uintptr_t)hook_glue_register - (ADDR_GLUE_REGISTER_CALL + 5));
		patch_bytes(ADDR_GLUE_REGISTER_CALL, gcall, sizeof gcall);
	} else {
		hdlog("character screens: unexpected call site, button not added");
	}

	/* ten doku önbelleğindeki eskimiş boyut bilgisi: 5 çağrı noktası */
	for (size_t i = 0; i < sizeof TEXCACHE_CALLS / sizeof TEXCACHE_CALLS[0]; i++) {
		uintptr_t site = TEXCACHE_CALLS[i];
		if (*(uint8_t *)site == 0xE8 && site + 5 + *(int32_t *)(site + 1) == ADDR_TEXCACHE_GETINFO) {
			void *orig = NULL;
			hook_call_site(site, (void *)hook_texcache_getinfo, &orig);
		} else {
			hdlog("texture cache fix: call site 0x%08X changed by another mod, skipped", (unsigned)site);
		}
	}

	/* ten parçalarını bölgeye uydurma: 2 çağrı noktası */
	for (size_t i = 0; i < sizeof SKIN_PASTE_CALLS / sizeof SKIN_PASTE_CALLS[0]; i++) {
		uintptr_t site = SKIN_PASTE_CALLS[i];
		if (*(uint8_t *)site == 0xE8 && site + 5 + *(int32_t *)(site + 1) == ADDR_SKIN_PASTE) {
			void *orig = NULL;
			hook_call_site(site, (void *)hook_skin_paste, &orig);
			g_skinPaste = (SkinPaste_t)orig;
		} else {
			hdlog("skin part fitting: call site 0x%08X changed by another mod, skipped", (unsigned)site);
		}
	}

#ifndef HDS_IN_HELPER
	/* eksik mip zinciri (beyaz dokular): yalnızca eşzamanlı yeniden yükleme yolu */
	{
		void *orig = NULL;
		hook_call_site(ADDR_BLP_OPEN_CALL, (void *)hook_blp_open, &orig);
		if (orig && orig != (void *)ADDR_BLP_OPEN) {
			/* başka bir mod bu çağrıyı değiştirmiş: geri al, dokunma */
			uint8_t c[5] = {0xE8};
			*(int32_t *)(c + 1) = (int32_t)((uintptr_t)orig - (ADDR_BLP_OPEN_CALL + 5));
			patch_bytes(ADDR_BLP_OPEN_CALL, c, sizeof c);
			hdlog("mip fix: call site changed by another mod, not installed");
		}
	}
#endif

	/* eskimiş modelleri 30 sn bekletmeden sil: önbellek temizleyicisinin çağrı noktası */
	if (*(uint8_t *)ADDR_M2CACHE_CLEAN_CALL == 0xE8 &&
	    ADDR_M2CACHE_CLEAN_CALL + 5 + *(int32_t *)(ADDR_M2CACHE_CLEAN_CALL + 1) == ADDR_M2CACHE_CLEAN) {
		void *orig = NULL;
		hook_call_site(ADDR_M2CACHE_CLEAN_CALL, (void *)hook_m2cache_clean, &orig);
		g_origM2Clean = (M2CacheClean_t)orig;
	} else {
		hdlog("model cache: call site changed by another mod, stale models are freed by the game after 30 s");
	}

	/* teşhis kancaları */
	hook_call_site(ADDR_LOCKFAIL_CALL, (void *)hdt_lockfail_stub, &g_origLockDefault);
	hook_call_site(ADDR_ASYNCFAIL_CALL, (void *)hook_async_default, (void **)&g_origAsyncDefault);

	uint8_t jmp[9] = {0xE9, 0, 0, 0, 0, 0xCC, 0xCC, 0xCC, 0xCC};
	g_prevSearch = (StormSearch_t)before;
	if (before)
		g_frontState = 1;
	*(int32_t *)(jmp + 1) = (int32_t)((uintptr_t)(before ? hook_front : hook_search) - (ADDR_STORM_SEARCH + 5));

	if (!patch_bytes(ADDR_LOADSCRIPT_CALL, call, sizeof call) ||
	    !patch_bytes(ADDR_STORM_SEARCH, jmp, before ? 5 : sizeof jmp)) {
		snprintf(g_status, sizeof g_status, "could not patch code");
		return 0;
	}
	snprintf(g_status, sizeof g_status, "ready");
	return 1;
}

/* --- öz-sınama -------------------------------------------------------------
 * HDToggle.ini'de [Test] selftest=1 varsa, oyun arşivleri yükledikten sonra her
 * "tN=X|Yol|açıkBoyut|kapalıBoyut" satırı için dosyanın paket açıkken ve X
 * kapalıyken hangi boyutta okunduğunu ölçer, beklenenle karşılaştırıp
 * HDToggle.log'a yazar. Kullanıcının ayarına (g_offMask) dokunmaz: arşivi
 * kendisi seçer ve dosyayı o arşivden açar (belirli arşiv aramaları kancadan
 * geçmez). Giriş yapmadan gerçek Storm ile çekirdek mekanizmayı doğrular. */
static void *natural_owner(const char *name)
{
	ArcInfo list[MAX_ARCHIVES];
	int n = snapshot(list, MAX_ARCHIVES);
	for (int i = 0; i < n; i++) {
		int r = archive_lookup(list[i].arc, name);
		if (r)
			return r == 1 ? list[i].arc : NULL;
	}
	return NULL;
}

static uint32_t size_in(void *arc, const char *name)
{
	void *h = NULL;
	if (!arc || !((SFileOpen_t)ADDR_SFILE_OPEN)(arc, name, 0, &h) || !h)
		return 0;
	uint32_t hi = 0, sz = ((SFileSize_t)ADDR_SFILE_SIZE)(h, &hi);
	((SFileClose_t)ADDR_SFILE_CLOSE)(h);
	return sz;
}

static const char *arc_name(void *arc)
{
	if (!arc)
		return "-";
	const char *p = (const char *)((uintptr_t)arc + ARC_NAME), *b = p;
	for (; *p; p++)
		if (*p == '\\' || *p == '/')
			b = p + 1;
	return b;
}

static DWORD WINAPI selftest_thread(void *unused)
{
	(void)unused;
	char path[MAX_PATH + 32], key[16], val[400];
	ini_path(path, sizeof path, HDS_FILE ".ini");
	ArcInfo list[MAX_ARCHIVES];
	int n = 0;
	for (int w = 0; w < 240; w++) { /* arşivler yüklenene kadar (en çok 2 dk) */
		n = snapshot(list, MAX_ARCHIVES);
		int letters = 0;
		for (int i = 0; i < n; i++)
			letters += list[i].bit >= 0;
		if (letters > 0 && w > 10)
			break;
		Sleep(500);
	}
	Sleep(3000);
	n = snapshot(list, MAX_ARCHIVES);
	hdlog("selftest: %d archives (by priority)", n);
	for (int i = 0; i < n; i++)
		hdlog("  %4d  %s", list[i].prio, (const char *)((uintptr_t)list[i].arc + ARC_NAME));
	int pass = 0, fail = 0;
	for (int t = 1; t < 200; t++) {
		snprintf(key, sizeof key, "t%d", t);
		GetPrivateProfileStringA("Test", key, "", val, sizeof val, path);
		if (!val[0])
			break;
		char *f1 = strchr(val, '|'), *f2 = f1 ? strchr(f1 + 1, '|') : NULL, *f3 = f2 ? strchr(f2 + 1, '|') : NULL;
		int b = letter_bit(val[0]);
		if (b < 0 || !f1 || !f2 || !f3)
			continue;
		*f2 = 0, *f3 = 0;
		const char *file = f1 + 1;
		uint32_t expOn = strtoul(f2 + 1, NULL, 10), expOff = strtoul(f3 + 1, NULL, 10);
		void *aOn = natural_owner(file);
		void *aOff = resolve(file, 1L << b);
		if (!aOff)
			aOff = aOn;
		uint32_t on = size_in(aOn, file), off = size_in(aOff, file);
		int ok = on == expOn && off == expOff;
		ok ? pass++ : fail++;
		hdlog("%s %c %s  on=%u(%s) off=%u(%s)  expected %u/%u", ok ? "PASS" : "FAIL", 'A' + b, file,
		      on, arc_name(aOn), off, arc_name(aOff), expOn, expOff);
	}
	hdlog("selftest done: %d passed, %d failed", pass, fail);
	return 0;
}

#ifdef HDS_IN_HELPER
/* minScale: the skin size DMorph set up (1 = 512, 0 = the game's own 256) */
int HdSwitchStart(HMODULE inst, int minScale)
{
	g_minScale = minScale;
#else
BOOL WINAPI DllMain(HINSTANCE inst, DWORD reason, LPVOID reserved)
{
	(void)reserved;
	if (reason != DLL_PROCESS_ATTACH)
		return TRUE;
#ifdef HDS_TEST_MINSCALE
	g_minScale = HDS_TEST_MINSCALE;
#endif
#endif
	g_self = inst;
#ifndef HDS_IN_HELPER
	DisableThreadLibraryCalls(inst);
#endif
	InitializeCriticalSection(&g_logLock);
	name_table_init();
	GetModuleFileNameA(inst, g_dir, sizeof g_dir);
	char *slash = strrchr(g_dir, '\\');
	if (slash)
		slash[1] = 0;
	else
		g_dir[0] = 0;

	char logPath[MAX_PATH + 32];
	snprintf(logPath, sizeof logPath, "%s" HDS_FILE ".log", g_dir);
	DeleteFileA(logPath);

	read_server_files();
	if (!server_verdict(g_fileHost, g_fileRealm))
		g_locked = 1;
	load_settings();
	g_hooksOk = install_hooks();
	if (g_locked)
		hdlog("server not supported (%s): HD Switch locked", g_fileHost[0] ? g_fileHost : "no realm list");
	char letters[27];
	mask_to_letters(g_wantMask, letters);
	hdlog("HDToggle %s: %s (packs off: %s)", HDT_VERSION, g_status, letters[0] ? letters : "none");
	{
		const uint8_t *exe = (const uint8_t *)GetModuleHandleA(NULL);
		const IMAGE_NT_HEADERS *nt = (const IMAGE_NT_HEADERS *)(exe + ((const IMAGE_DOS_HEADER *)exe)->e_lfanew);
		int laa = (nt->FileHeader.Characteristics & IMAGE_FILE_LARGE_ADDRESS_AWARE) != 0;
		hdlog("WoW.exe large address aware: %s", laa ? "yes" : "NO (the game can use only 2 GB)");
		memlog("at start");
		g_memNext = (LONG)GetTickCount() + (g_debug ? 60000 : 300000);
	}

	char ini[MAX_PATH + 32];
	ini_path(ini, sizeof ini, HDS_FILE ".ini");
#ifndef HDS_IN_HELPER
	if (g_hooksOk && !g_locked && GetPrivateProfileIntA("HDToggle", "updatecheck", 1, ini))
	{
		/* the thread holds its own reference to the DLL and drops it as its last
		 * step (FreeLibraryAndExitThread), so the DLL can never be unloaded under it */
		HMODULE self = NULL;
		if (GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS, (LPCSTR)(void *)update_thread, &self)) {
			HANDLE t = CreateThread(NULL, 0, update_thread, self, 0, NULL);
			if (t)
				CloseHandle(t);
			else
				FreeLibrary(self), InterlockedExchange(&g_updateDone, 1);
		} else {
			InterlockedExchange(&g_updateDone, 1);
		}
	}
	else
#endif
		InterlockedExchange(&g_updateDone, 1);
	if (g_hooksOk && GetPrivateProfileIntA("Test", "selftest", 0, ini))
		CloseHandle(CreateThread(NULL, 0, selftest_thread, NULL, 0, NULL));
#ifdef HDS_IN_HELPER
	return g_hooksOk;
#else
	return TRUE;
#endif
}
