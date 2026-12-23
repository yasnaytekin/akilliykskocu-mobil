"""Mobil uygulama yamasini siteye uygular (16.12.2026).

Kullanim (akilliykskocu klasorunde):
    python mobil/site-yamasi/uygula.py akilliykskocu-canli

Ne yapar:
  - Yeni dosyalari kopyalar: backend/uygulama.js, backend/uygulama-ayar.ornek.json, frontend/app-kopru.js
  - Mevcut dosyalara kucuk eklemeler yapar (her biri tek yerde, iki kez uygulanmaz):
      backend/index.js        uygulama uclarini baglar, sayfa sayacina 'uygulama-*' adlarini ekler
      backend/push.js         gunluk gorev / duyuru bildirimleri uygulama cihazlarina da gider; panel sayilari
      backend/materyal.js, rehber.js, yazili.js   sunucunun urettigi sayfalara app-kopru.js
      frontend/*.html         app-kopru.js (yonetim.html haric)
      frontend/bildirim.js    uygulamada web push yerine uygulama bildirim seridi
      frontend/materyal-satis.js, hazirlik-setim.js   uygulamada web odeme yerine magaza odemesi
  - Degisen her dosyanin onceki halini ../yedek-yukleme/y<tarih>-uygulama/ altina koyar.
Uygulamanin disinda (tarayicida) sitenin davranisi degismez: app-kopru.js ilk satirda cikar.
"""
import os
import re
import shutil
import sys
import time

KOK = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else 'akilliykskocu-canli')
YAMA = os.path.dirname(os.path.abspath(__file__))
YEDEK = os.path.join(os.path.dirname(KOK), 'yedek-yukleme', 'y' + time.strftime('%Y%m%d') + '-uygulama')
ISARET = '16.12.2026: mobil uygulama'
KOPRU = '<script src="/app-kopru.js?v=1" defer></script>'

degisen, atlanan = [], []


def yedekle(yol):
    hedef = os.path.join(YEDEK, os.path.relpath(yol, KOK))
    if not os.path.exists(hedef):
        os.makedirs(os.path.dirname(hedef), exist_ok=True)
        shutil.copy2(yol, hedef)


def yamala(goreli, ciftler):
    yol = os.path.join(KOK, goreli)
    s = open(yol, encoding='utf-8', newline='').read()
    crlf = '\r\n' in s
    if crlf:
        s = s.replace('\r\n', '\n')
    yeni = s
    for eski, yerine, zaten in ciftler:
        if zaten and zaten in yeni:
            continue
        n = yeni.count(eski)
        assert n == 1, (goreli, eski[:70], n)
        yeni = yeni.replace(eski, yerine)
    if yeni == s:
        atlanan.append(goreli)
        return
    yedekle(yol)
    if crlf:
        yeni = yeni.replace('\n', '\r\n')
    open(yol, 'w', encoding='utf-8', newline='').write(yeni)
    degisen.append(goreli)


def kopyala(kaynak, hedef):
    k = os.path.join(YAMA, kaynak)
    h = os.path.join(KOK, hedef)
    if os.path.exists(h) and open(k, 'rb').read() == open(h, 'rb').read():
        atlanan.append(hedef)
        return
    if os.path.exists(h):
        yedekle(h)
    shutil.copy2(k, h)
    degisen.append(hedef)


assert os.path.isfile(os.path.join(KOK, 'backend', 'index.js')), 'Site klasoru bulunamadi: ' + KOK

# 1) yeni dosyalar
kopyala('backend/uygulama.js', 'backend/uygulama.js')
kopyala('backend/uygulama-ayar.ornek.json', 'backend/uygulama-ayar.ornek.json')
kopyala('frontend/app-kopru.js', 'frontend/app-kopru.js')

# 2) backend/index.js
yamala('backend/index.js', [
    ("require('./push').kur(app);\n",
     "require('./push').kur(app);\n/* " + ISARET + ": cihaz kaydi, magaza odemesi, uygulama baglantilari */\nrequire('./uygulama').kur(app);\n",
     "require('./uygulama').kur(app);"),
    ("].indexOf(s) !== -1) require('./sayac').olay('sayfa', s);",
     "].indexOf(s) !== -1 || /^uygulama-[a-z0-9-]{3,40}$/.test(s)) require('./sayac').olay('sayfa', s);",
     "/^uygulama-[a-z0-9-]{3,40}$/"),
])

# 3) backend/push.js
yamala('backend/push.js', [
    ("    const liste = uyeAbonelikleri(uid);\n    let gonderilen = 0, silinen = 0, hata = 0;\n    if (!liste.length) return { gonderilen, silinen, hata };\n",
     "    const liste = uyeAbonelikleri(uid);\n"
     "    /* " + ISARET + ": once uygulama cihazlari (Android FCM, iOS APNs) */\n"
     "    let mobil = { gonderilen: 0, silinen: 0, hata: 0 };\n"
     "    try { mobil = await require('./uygulama').uyeyeGonder(uid, ileti); } catch (e) { console.error('[push] mobil:', e.message); }\n"
     "    let gonderilen = mobil.gonderilen, silinen = mobil.silinen, hata = mobil.hata;\n"
     "    if (!liste.length) return { gonderilen, silinen, hata };\n",
     "require('./uygulama').uyeyeGonder"),
    ("    Object.keys(d).forEach(function (e) { s.add(d[e].uid); });\n    return s;\n}",
     "    Object.keys(d).forEach(function (e) { s.add(d[e].uid); });\n"
     "    try { require('./uygulama').cihazliUyeler().forEach(function (u) { s.add(u); }); } catch (e) { }\n"
     "    return s;\n}",
     "require('./uygulama').cihazliUyeler()"),
    ("    return { cihaz: e.length, uye: aboneUyeler().size, bugun: bugunUye.size, tur: tur };",
     "    let m = { cihaz: 0, android: 0, ios: 0 };\n"
     "    try { m = require('./uygulama').ozet(); } catch (x) { }\n"
     "    tur.iphone += m.ios; tur.android += m.android;\n"
     "    return { cihaz: e.length + m.cihaz, uye: aboneUyeler().size, bugun: bugunUye.size, tur: tur, uygulama: m.cihaz };",
     "require('./uygulama').ozet()"),
])

# 4) sunucunun urettigi sayfalar (JS dizgisi icinde: \n kacisi korunur)
for dosya in ['backend/materyal.js', 'backend/rehber.js', 'backend/yazili.js']:
    yamala(dosya, [
        ('<script src="/altmenu.js?v=7" defer></script>\\n',
         KOPRU + '\\n<script src="/altmenu.js?v=7" defer></script>\\n',
         KOPRU),
    ])

# 5) statik sayfalar
fdir = os.path.join(KOK, 'frontend')
for ad in sorted(os.listdir(fdir)):
    if not ad.endswith('.html') or ad in ('yonetim.html', 'ozgun-onizleme.html'):
        continue
    s = open(os.path.join(fdir, ad), encoding='utf-8').read()
    if KOPRU in s:
        atlanan.append('frontend/' + ad)
        continue
    m = re.search(r'<meta charset=["\']?utf-8["\']?\s*/?>', s, re.I)
    if m and s.count(m.group(0)) == 1:
        yamala('frontend/' + ad, [(m.group(0), m.group(0) + '\n' + KOPRU, KOPRU)])
    elif s.count('<head>') == 1:
        yamala('frontend/' + ad, [('<head>', '<head>\n' + KOPRU, KOPRU)])
    else:
        print('  <head> bulunamadi, atlandi:', ad)

# 6) bildirim seridi
yamala('frontend/bildirim.js', [
    ("  if (!yuva || !t) return;\n",
     "  if (!yuva || !t) return;\n"
     "  /* " + ISARET + ": uygulamada web push yok; serit uygulama bildirimlerini acar (app-kopru.js) */\n"
     "  if (window.Capacitor && window.Capacitor.isNativePlatform && window.Capacitor.isNativePlatform()) {\n"
     "    if (window.YKSUygulama) window.YKSUygulama.bildirimSeridi(yuva);\n"
     "    else document.addEventListener('yks-uygulama-hazir', function () { window.YKSUygulama.bildirimSeridi(yuva); });\n"
     "    return;\n"
     "  }\n",
     "window.YKSUygulama.bildirimSeridi"),
])

# 7) ders materyalleri: uygulamada magaza odemesi
yamala('frontend/materyal-satis.js', [
    ("  function satinPenceresi() {\n    if (!D) return;\n",
     "  /* " + ISARET + ": Google Play / App Store kurali geregi uygulamada web odemesi yerine magaza odemesi */\n"
     "  function uygulamaSatin() {\n"
     "    var U = window.YKSUygulama;\n"
     "    ac('<h3 id=\"dmPBaslik\">Tüm föyleri aç</h3>'\n"
     "      + '<p>' + D.sayi.foy + ' konu föyünün hepsi, tek seferlik. ' + gunAyYil(D.erisimBitis, true) + ' tarihine (YKS 2027) kadar istediğin kadar indirebilirsin; bu sürede eklenen föyler de dahil.</p>'\n"
     "      + '<div class=\"uy-mesaj\" id=\"dmPMesaj\"></div>'\n"
     "      + '<button type=\"button\" class=\"ks-dugme dm-ode\" id=\"dmMagaza\">' + (U.platform === 'ios' ? 'App Store ile satın al' : 'Google Play ile satın al') + '</button>'\n"
     "      + '<p class=\"dm-guven-uyg\" style=\"text-align:center;margin-top:12px\"><a href=\"#\" id=\"dmGeriYukle\">Daha önce satın aldım, geri yükle</a></p>');\n"
     "    function bilgi(m, tur) { var e = $('dmPMesaj'); e.className = 'uy-mesaj' + (m ? ' ' + (tur || 'iyi') : ''); e.textContent = m || ''; }\n"
     "    function sonuc(acik) {\n"
     "      if (acik) { bilgi('Föylerin açıldı. Sayfa yenileniyor…'); setTimeout(function () { location.reload(); }, 900); }\n"
     "      else if (acik === false) bilgi('Ödemen alındı; hesabına işlenmesi birkaç dakika sürebilir. Biraz sonra sayfayı yenile.');\n"
     "      else bilgi('');\n"
     "    }\n"
     "    $('dmMagaza').addEventListener('click', function () {\n"
     "      var b = this; b.disabled = true; bilgi('Mağaza ödeme ekranı açılıyor…');\n"
     "      U.satinAl('ders-materyalleri').then(sonuc)['catch'](function (e) { bilgi(e.message || 'Satın alma tamamlanamadı.', 'hata'); })\n"
     "        .then(function () { b.disabled = false; });\n"
     "    });\n"
     "    $('dmGeriYukle').addEventListener('click', function (e) {\n"
     "      e.preventDefault(); bilgi('Satın alımların kontrol ediliyor…');\n"
     "      U.geriYukle().then(function (acik) { if (acik) sonuc(true); else bilgi('Bu hesaba bağlı bir satın alma bulunamadı.', 'hata'); })\n"
     "        ['catch'](function (x) { bilgi(x.message || 'Geri yükleme yapılamadı.', 'hata'); });\n"
     "    });\n"
     "    olay('uygulamaPencere');\n"
     "  }\n"
     "  function satinPenceresi() {\n    if (!D) return;\n"
     "    if (window.YKSUygulama && window.YKSUygulama.magazaVar) { uygulamaSatin(); return; }\n",
     "function uygulamaSatin()"),
])

# 8) hazirlik seti: uygulamada magaza odemesi
yamala('frontend/hazirlik-setim.js', [
    ("        if (!D || D.satin || !D.satisAcik) return;\n",
     "        if (!D || D.satin || !D.satisAcik) return;\n"
     "        /* " + ISARET + ": uygulamada magaza odemesi */\n"
     "        if (window.YKSUygulama && window.YKSUygulama.magazaVar) {\n"
     "            mesaj('Mağaza ödeme ekranı açılıyor…');\n"
     "            window.YKSUygulama.satinAl('hazirlik-seti').then(function (acik) {\n"
     "                if (acik) location.reload();\n"
     "                else if (acik === false) mesaj('Ödemen alındı; setine işlenmesi birkaç dakika sürebilir. Biraz sonra sayfayı yenile.');\n"
     "                else mesaj('');\n"
     "            })['catch'](function (e) { mesaj(e.message || 'Satın alma tamamlanamadı.', 'kotu'); });\n"
     "            return;\n"
     "        }\n",
     "window.YKSUygulama.satinAl('hazirlik-seti')"),
])

print('Degisen (' + str(len(degisen)) + '):')
for d in degisen:
    print('  +', d)
if atlanan:
    print('Zaten uygulanmis / degismedi:', len(atlanan))
if degisen:
    print('Onceki haller:', YEDEK)
print('Sonraki adim: backend/uygulama-ayar.ornek.json -> backend/uygulama-ayar.json (KURULUM.md, adim 6)')
