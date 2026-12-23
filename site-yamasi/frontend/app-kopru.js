/* Akıllı YKS Koçu mobil uygulama köprüsü (16.12.2026)
   Yalnız Android / iOS uygulamasının içinde çalışır; tarayıcıda ilk satırda çıkar, sitede hiçbir şeyi değiştirmez.
   Uygulama siteyi canlı açar (Capacitor). Bu dosya yerel özellikleri siteye bağlar:
     - Geri tuşu (Android), paylaş menüsü, uygulama içi bağlantılar
     - Push bildirimleri: izin + cihaz kaydı (/api/uygulama/cihaz), bildirime dokununca ilgili sayfa
     - Akşam çalışma hatırlatıcısı: telefonda kurulur, internet istemez. O gün uygulamaya girildiyse o günü atlar.
     - Mağaza ödemesi (Google Play / App Store, RevenueCat): ders materyalleri ve hazırlık seti
   Sayfalar şu nesneyi kullanabilir: window.YKSUygulama */
(function () {
  'use strict';
  var C = window.Capacitor;
  if (!C || typeof C.isNativePlatform !== 'function' || !C.isNativePlatform()) return;
  if (window.YKSUygulama) return;

  var P = C.Plugins || {};
  var PLATFORM = C.getPlatform();            /* 'android' | 'ios' */
  var SURUM = (navigator.userAgent.match(/AkilliYKSKocuUygulama\/([\d.]+)/) || [])[1] || '';
  /* Derleme push destekliyorsa kullanici ajaninda ' push' olur (CI ekler). Android'de Firebase ayari olmadan
     push kaydi uygulamayi kapatir; o yuzden yalniz bu isaret varsa push'a dokunulur. */
  var PUSH_YAPI = / push(\s|$)/.test(navigator.userAgent);
  var HATIRLATMA_ID = 7100;                  /* 7101..7107: önümüzdeki 7 akşam */

  document.documentElement.classList.add('uygulama', 'uygulama-' + PLATFORM);

  /* ---------- küçük yardımcılar ---------- */
  function yerel(k, v) {
    try { if (v === undefined) return localStorage.getItem(k); if (v === null) localStorage.removeItem(k); else localStorage.setItem(k, v); } catch (e) { }
    return null;
  }
  function jeton() { return yerel('token'); }
  function uyeKimlik() {
    var t = jeton();
    if (!t) return null;
    try {
      var p = JSON.parse(atob(t.split('.')[1].replace(/-/g, '+').replace(/_/g, '/')));
      if (p.exp && p.exp * 1000 < Date.now()) return null;
      return p.user && p.user.id ? String(p.user.id) : null;
    } catch (e) { return null; }
  }
  function api(yol, govde) {
    var h = { 'Content-Type': 'application/json' }, t = jeton();
    if (t) h.Authorization = 'Bearer ' + t;
    return fetch(yol, { method: govde ? 'POST' : 'GET', headers: h, body: govde ? JSON.stringify(govde) : undefined })
      .then(function (r) { return r.json().catch(function () { return {}; }).then(function (j) { if (!r.ok) { var e = new Error(j.error || 'Hata'); e.durum = r.status; throw e; } return j; }); });
  }
  function sayac(ad) {
    try { fetch('/api/sayac/sayfa', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ sayfa: ad }), keepalive: true })['catch'](function () { }); } catch (e) { }
  }
  function git(adres) {
    if (typeof adres !== 'string' || adres.charAt(0) !== '/' || adres.charAt(1) === '/') adres = '/index.html';
    if (location.pathname + location.search !== adres) location.href = adres;
  }
  var ayarSoz = null;
  function ayar() {
    if (!ayarSoz) ayarSoz = api('/api/uygulama/ayar')['catch'](function () { ayarSoz = null; return {}; });
    return ayarSoz;
  }

  /* ---------- geri tuşu (Android) ---------- */
  if (P.App && PLATFORM === 'android') {
    P.App.addListener('backButton', function (e) {
      var acik = document.querySelector('.acik[id$="Ortu"], .uy-ortu.acik, .dm-ortu.acik');
      if (acik) { acik.classList.remove('acik'); return; }
      if (e && e.canGoBack && history.length > 1) history.back();
      else if (P.App.minimizeApp) P.App.minimizeApp(); else P.App.exitApp();
    });
  }

  /* ---------- paylaş: navigator.share yoksa yerel paylaş menüsü ---------- */
  if (P.Share && !navigator.share) {
    navigator.share = function (v) {
      v = v || {};
      return P.Share.share({ title: v.title, text: v.text, url: v.url, dialogTitle: 'Paylaş' });
    };
    navigator.canShare = function () { return true; };
  }

  /* ---------- push bildirimleri ---------- */
  var push = PUSH_YAPI ? P.PushNotifications : null;
  function cihazKaydet(token) {
    var uid = uyeKimlik();
    if (!uid || !token) return;
    var imza = uid + '|' + token;
    if (yerel('uyg_push_kayit') === imza) return;
    api('/api/uygulama/cihaz', { token: token, platform: PLATFORM, surum: SURUM })
      .then(function () { yerel('uyg_push_kayit', imza); })['catch'](function () { });
  }
  if (push) {
    push.addListener('registration', function (t) { cihazKaydet(t && t.value); yerel('uyg_push_token', t && t.value); });
    push.addListener('registrationError', function () { });
    push.addListener('pushNotificationActionPerformed', function (a) {
      var d = (a && a.notification && a.notification.data) || {};
      sayac('uygulama-bildirim-tik');
      git(d.adres);
    });
  }
  function pushIzinDurumu() {
    if (!push) {
      /* push yoksa yalniz akşam hatırlatıcısı için yerel bildirim izni */
      if (!P.LocalNotifications) return Promise.resolve('yok');
      return P.LocalNotifications.checkPermissions().then(function (s) { return s.display; })['catch'](function () { return 'yok'; });
    }
    return push.checkPermissions().then(function (s) { return s.receive; })['catch'](function () { return 'yok'; });
  }
  function bildirimleriAc() {
    if (!push) {
      if (!P.LocalNotifications) return Promise.resolve(false);
      return P.LocalNotifications.requestPermissions().then(function (s) {
        if (s.display !== 'granted') { sayac('uygulama-bildirim-red'); return false; }
        sayac('uygulama-bildirim-izin');
        return hatirlaticiKur().then(function () { return true; });
      });
    }
    return push.requestPermissions().then(function (s) {
      if (s.receive !== 'granted') { sayac('uygulama-bildirim-red'); return false; }
      sayac('uygulama-bildirim-izin');
      return push.register().then(function () { hatirlaticiKur(); return true; });
    });
  }
  /* İzin önceden verildiyse her açılışta sessizce kaydol (hesap değişmiş olabilir) */
  pushIzinDurumu().then(function (d) {
    if (d === 'granted' && uyeKimlik()) { if (push) push.register()['catch'](function () { }); hatirlaticiKur(); }
  });

  /* ---------- akşam çalışma hatırlatıcısı (yerel bildirim) ---------- */
  var MESAJLAR = [
    ['Bugünün görevleri seni bekliyor 📚', 'Programındaki görevlere 10 dakika ayır, serini bozma.'],
    ['Bugün bir konu bitirelim mi?', 'Kısa bir konu anlatımı ve 10 soru: yarın kendine teşekkür edersin.'],
    ['Soru robotu hazır 🤖', 'Zayıf konularından 10 soru çöz, doğru oranını yükselt.'],
    ['YKS yaklaşıyor ⏳', 'Her gün biraz: bugün programındaki ilk görevle başla.'],
    ['Defterine bir not düş ✍️', 'Bugün öğrendiğin bir şeyi Akıllı Defter\'e yaz, tekrar kartı olsun.'],
    ['Serini koru 🔥', 'Bugün girmezsen serin sıfırlanır. 5 dakika yeter.'],
    ['Hedefine bir adım daha', 'Bugünün görevlerine göz at, en kısasından başla.']
  ];
  function hatirlaticiKapali() { return yerel('uyg_hatirlatma') === 'kapali'; }
  function hatirlaticiKur() {
    var L = P.LocalNotifications;
    if (!L || hatirlaticiKapali()) return Promise.resolve(false);
    return ayar().then(function (a) {
      var saat = (a.hatirlatma && a.hatirlatma.saat) || 19, dk = (a.hatirlatma && a.hatirlatma.dakika) || 0;
      var ozel = (yerel('uyg_hatirlatma_saat') || '').split(':');
      if (ozel.length === 2) { saat = +ozel[0]; dk = +ozel[1]; }
      return L.checkPermissions().then(function (s) {
        if (s.display !== 'granted') return false;
        var iptal = [];
        for (var i = 1; i <= 7; i++) iptal.push({ id: HATIRLATMA_ID + i });
        return L.cancel({ notifications: iptal })['catch'](function () { }).then(function () {
          /* Uygulama bugün açıldı: bugünün hatırlatması gereksiz, yarından itibaren 7 akşam kur.
             7 gün hiç girilmezse hatırlatma kendiliğinden susar (rahatsız etmesin). */
          var liste = [], bas = new Date();
          for (var g = 1; g <= 7; g++) {
            var z = new Date(bas.getFullYear(), bas.getMonth(), bas.getDate() + g, saat, dk, 0);
            var m = MESAJLAR[(z.getDate() + g) % MESAJLAR.length];
            liste.push({ id: HATIRLATMA_ID + g, title: m[0], body: m[1], schedule: { at: z, allowWhileIdle: true }, smallIcon: 'ic_stat_bildirim', iconColor: '#2746a6', extra: { adres: '/index.html' } });
          }
          return L.schedule({ notifications: liste }).then(function () { return true; });
        });
      });
    })['catch'](function () { return false; });
  }
  if (P.LocalNotifications) {
    P.LocalNotifications.addListener('localNotificationActionPerformed', function (a) {
      var x = (a && a.notification && a.notification.extra) || {};
      sayac('uygulama-hatirlatma-tik');
      git(x.adres);
    });
  }
  function hatirlaticiAyarla(acik, saatDk) {
    if (!acik) {
      yerel('uyg_hatirlatma', 'kapali');
      var iptal = []; for (var i = 1; i <= 7; i++) iptal.push({ id: HATIRLATMA_ID + i });
      return P.LocalNotifications ? P.LocalNotifications.cancel({ notifications: iptal }) : Promise.resolve();
    }
    yerel('uyg_hatirlatma', null);
    if (saatDk && /^\d{1,2}:\d{2}$/.test(saatDk)) yerel('uyg_hatirlatma_saat', saatDk);
    var L = P.LocalNotifications;
    return (L ? L.requestPermissions() : Promise.resolve({})).then(hatirlaticiKur);
  }

  /* bildirim.js panelde şerit için bunu çağırır (web push yerine) */
  function bildirimSeridi(yuva) {
    if (!yuva || !uyeKimlik()) return;
    pushIzinDurumu().then(function (d) {
      if (d === 'granted' || d === 'yok') return;
      var kapat = +(yerel('bildirim_kapat') || 0);
      if (Date.now() - kapat < 7 * 864e5) return;
      yuva.innerHTML = '<div class="bl-serit" role="region" aria-label="Bildirimler"><span class="bl-ikon" aria-hidden="true">🔔</span>' +
        '<div class="bl-metin"><b>Günün görevleri bildirim olarak gelsin.</b> Sabah görev listen, akşam kısa bir hatırlatma. Ayarlardan istediğin zaman kapatabilirsin.</div>' +
        '<button type="button" class="ks-dugme bl-ac">Bildirimleri aç</button>' +
        '<button type="button" class="bl-x" aria-label="Şimdi değil">×</button></div>';
      sayac('uygulama-bildirim-serit');
      yuva.querySelector('.bl-x').addEventListener('click', function () { yerel('bildirim_kapat', String(Date.now())); yuva.innerHTML = ''; });
      yuva.querySelector('.bl-ac').addEventListener('click', function () {
        bildirimleriAc().then(function (tamam) {
          yuva.innerHTML = tamam ? '<div class="bl-serit"><span class="bl-ikon">✅</span><div class="bl-metin"><b>Bildirimler açık.</b> Her sabah günün görevlerini haber vereceğim.</div></div>' : '';
          if (tamam) setTimeout(function () { yuva.innerHTML = ''; }, 5000);
        });
      });
    });
  }

  /* ---------- mağaza ödemesi (RevenueCat) ---------- */
  var Purchases = P.Purchases, magazaHazir = null;
  function magaza() {
    if (magazaHazir) return magazaHazir;
    magazaHazir = ayar().then(function (a) {
      var anahtar = a.revenuecat && a.revenuecat[PLATFORM];
      var uid = uyeKimlik();
      if (!Purchases || !anahtar || !a.magazaSatis) throw new Error('Uygulama içi satın alma şu an kapalı.');
      if (!uid) throw new Error('Satın almak için önce giriş yap.');
      return Purchases.isConfigured().then(function (d) {
        if (!d || !d.isConfigured) return Purchases.configure({ apiKey: anahtar, appUserID: uid });
        return Purchases.getAppUserID().then(function (k) { if (!k || k.appUserID !== uid) return Purchases.logIn({ appUserID: uid }); });
      }).then(function () { return a; });
    });
    magazaHazir['catch'](function () { magazaHazir = null; });
    return magazaHazir;
  }
  function erisimBekle(urun) {
    /* Mağaza onayı sunucumuza RevenueCat üzerinden birkaç saniyede düşer */
    var yol = urun === 'hazirlik-seti' ? '/api/hazirlik/durum' : '/api/materyal/durum';
    var deneme = 0;
    return new Promise(function (coz) {
      (function bak() {
        deneme++;
        api(yol).then(function (d) {
          var acik = urun === 'hazirlik-seti' ? !!(d && d.satin) : !!(d && d.erisim);
          if (acik || deneme >= 15) coz(acik); else setTimeout(bak, 2000);
        })['catch'](function () { if (deneme >= 15) coz(false); else setTimeout(bak, 2000); });
      })();
    });
  }
  function satinAl(urun) {
    return magaza().then(function (a) {
      var kimlik = a.urunler && a.urunler[urun];
      if (!kimlik) throw new Error('Bu ürün uygulamada satılmıyor.');
      return Purchases.getProducts({ productIdentifiers: [kimlik], type: 'NON_SUBSCRIPTION' }).then(function (r) {
        var urunNesne = r && r.products && r.products[0];
        if (!urunNesne) throw new Error('Ürün mağazada bulunamadı. Biraz sonra tekrar dene.');
        sayac('uygulama-satin-' + urun);
        return Purchases.purchaseStoreProduct({ product: urunNesne });
      });
    }).then(function () {
      sayac('uygulama-odendi-' + urun);
      return erisimBekle(urun);
    })['catch'](function (e) {
      if (e && (e.userCancelled || e.code === '1' || /cancel/i.test(String(e.message)))) return null;
      throw e;
    });
  }
  function geriYukle() {
    return magaza().then(function () { return Purchases.restorePurchases(); }).then(function () { return erisimBekle('ders-materyalleri'); });
  }

  /* ---------- dış bağlantılar ---------- */
  /* Uygulamada web ödeme sayfalarına yönlendirmek mağaza kurallarına aykırı: bu bağlantılar uygulamada gizlenir */
  var stil = document.createElement('style');
  stil.textContent = 'html.uygulama .web-odeme, html.uygulama .dm-guven, html.uygulama .yalniz-web { display: none !important; }';
  (document.head || document.documentElement).appendChild(stil);

  window.YKSUygulama = {
    platform: PLATFORM,
    surum: SURUM,
    magazaVar: !!Purchases,
    satinAl: satinAl,
    geriYukle: geriYukle,
    bildirimleriAc: bildirimleriAc,
    bildirimSeridi: bildirimSeridi,
    hatirlaticiAyarla: hatirlaticiAyarla,
    hatirlaticiKapali: hatirlaticiKapali
  };

  /* her açılışta: hatırlatmaları kaydır, açılışı say */
  if (uyeKimlik()) hatirlaticiKur();
  if (!sessionStorage.getItem('uyg_acilis')) { try { sessionStorage.setItem('uyg_acilis', '1'); } catch (e) { } sayac('uygulama-acilis-' + PLATFORM); }
  if (P.App) P.App.addListener('resume', function () { if (uyeKimlik()) hatirlaticiKur(); });
  try { document.dispatchEvent(new CustomEvent('yks-uygulama-hazir')); } catch (e) { }
})();
