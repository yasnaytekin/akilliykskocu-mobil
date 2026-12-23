/* Mobil uygulama (Android + iOS) sunucu tarafi (16.12.2026)
   Uygulama siteyi canli acar (Capacitor). Bu modul yalniz uygulamaya ozel isleri yapar:
     1) Cihaz kaydi: uygulamadaki push anahtari (Android FCM, iOS APNs) uyeye baglanir.
     2) Gonderim: push.js'in uyeyeGonder'i web aboneliklerine ek olarak buradaki cihazlara da yollar.
        Android -> Firebase Cloud Messaging HTTP v1, iOS -> dogrudan APNs. Dis kutuphane yok (crypto, https, http2).
     3) Magaza odemesi: Google Play / App Store satin almalari RevenueCat uzerinden gelir.
        RevenueCat'in webhook'u siparisi Siparisler tablosuna 'odendi' olarak yazar; erisim web ile aynidir.

   Ayar dosyasi: backend/uygulama-ayar.json (sunucuda elle olusturulur, git'e girmez). Ornek: uygulama-ayar.ornek.json
   Anahtar dosyalari: backend/firebase-hizmet.json (FCM hizmet hesabi), backend/apns-anahtar.p8 (APNs anahtari)
   Ayar yoksa uclar calisir ama gonderim sessizce atlanir; site bundan etkilenmez.

   Uclar:
     GET  /api/uygulama/ayar              (herkese acik) RevenueCat acik anahtarlari, urun kimlikleri
     POST /api/uygulama/cihaz             (uye) { token, platform: 'android'|'ios', surum }
     POST /api/uygulama/cihaz-sil         (uye) { token }
     POST /api/uygulama/magaza-bildirim   (RevenueCat) Authorization: Bearer <revenuecat.webhookSifre> */
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const https = require('https');

const AYAR = path.join(__dirname, 'uygulama-ayar.json');
const CIHAZ = path.join(__dirname, 'uygulama-cihaz.json');

/* ---------- ayar ---------- */
let ayarOn = { mt: -2, v: {} };
function ayar() {
    let mt = -1;
    try { mt = fs.statSync(AYAR).mtimeMs; } catch (e) { }
    if (mt !== ayarOn.mt) {
        let v = {};
        try { v = JSON.parse(fs.readFileSync(AYAR, 'utf8')) || {}; } catch (e) { v = {}; }
        ayarOn = { mt: mt, v: v };
    }
    return ayarOn.v;
}
/* site urunu -> magaza urun kimligi. Iki magazada da ayni kimligi kullanmak en kolayi. */
function urunler() {
    const u = ayar().urunler;
    return (u && typeof u === 'object') ? u : { 'ders-materyalleri': 'ders_materyalleri', 'hazirlik-seti': 'hazirlik_seti' };
}
function siteUrunu(magazaKimlik) {
    const u = urunler();
    return Object.keys(u).find(function (k) { return u[k] === magazaKimlik; }) || null;
}

/* ---------- cihaz deposu: { token: { uid, platform, tarih, son, surum } } ---------- */
let depo = null, yazZaman = null;
function oku() {
    if (depo) return depo;
    try { depo = JSON.parse(fs.readFileSync(CIHAZ, 'utf8')); } catch (e) { depo = {}; }
    if (!depo || typeof depo !== 'object' || Array.isArray(depo)) depo = {};
    return depo;
}
function kaydet() {
    if (yazZaman) return;
    yazZaman = setTimeout(function () {
        yazZaman = null;
        try { fs.writeFileSync(CIHAZ + '.tmp', JSON.stringify(depo)); fs.renameSync(CIHAZ + '.tmp', CIHAZ); }
        catch (e) { console.error('[uygulama] cihazlar yazilamadi:', e.message); }
    }, 1500);
}
function gecerliToken(t, p) {
    if (typeof t !== 'string') return false;
    if (p === 'ios') return /^[0-9a-f]{64,200}$/i.test(t);
    if (p === 'android') return /^[A-Za-z0-9_:\-]{100,400}$/.test(t);
    return false;
}
function cihazSil(t) { const d = oku(); if (d[t]) { delete d[t]; kaydet(); } }
function uyeCihazlari(uid) {
    const d = oku();
    return Object.keys(d).filter(function (t) { return d[t].uid === uid; }).map(function (t) { return Object.assign({ token: t }, d[t]); });
}
function cihazliUyeler() {
    const d = oku(), s = new Set();
    Object.keys(d).forEach(function (t) { s.add(d[t].uid); });
    return s;
}
function ozet() {
    const d = oku(), t = Object.keys(d);
    return { cihaz: t.length, android: t.filter(function (k) { return d[k].platform === 'android'; }).length, ios: t.filter(function (k) { return d[k].platform === 'ios'; }).length };
}

/* ---------- yardimcilar ---------- */
function b64url(b) { return Buffer.from(b).toString('base64').replace(/=+$/, '').replace(/\+/g, '-').replace(/\//g, '_'); }
function istek(adres, secenek, govde) {
    return new Promise(function (coz, red) {
        const r = https.request(adres, Object.assign({ timeout: 10000 }, secenek), function (y) {
            let v = ''; y.setEncoding('utf8');
            y.on('data', function (p) { v += p; });
            y.on('end', function () { coz({ durum: y.statusCode, govde: v }); });
        });
        r.on('timeout', function () { r.destroy(new Error('zaman asimi')); });
        r.on('error', red);
        if (govde) r.write(govde);
        r.end();
    });
}

/* ---------- Android: FCM HTTP v1 ---------- */
let fcmHesap = null, fcmJeton = { deger: null, bitis: 0 };
function fcmHizmet() {
    if (fcmHesap) return fcmHesap;
    const yol = path.join(__dirname, (ayar().fcm && ayar().fcm.hizmetDosyasi) || 'firebase-hizmet.json');
    try { fcmHesap = JSON.parse(fs.readFileSync(yol, 'utf8')); } catch (e) { fcmHesap = null; }
    return fcmHesap;
}
async function fcmErisim() {
    if (fcmJeton.deger && Date.now() < fcmJeton.bitis) return fcmJeton.deger;
    const h = fcmHizmet();
    if (!h || !h.private_key || !h.client_email) throw new Error('FCM hizmet hesabi yok');
    const simdi = Math.floor(Date.now() / 1000);
    const bas = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
    const yuk = b64url(JSON.stringify({ iss: h.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: 'https://oauth2.googleapis.com/token', iat: simdi, exp: simdi + 3600 }));
    const imza = b64url(crypto.sign('RSA-SHA256', Buffer.from(bas + '.' + yuk), h.private_key));
    const govde = 'grant_type=' + encodeURIComponent('urn:ietf:params:oauth:grant-type:jwt-bearer') + '&assertion=' + bas + '.' + yuk + '.' + imza;
    const y = await istek('https://oauth2.googleapis.com/token', { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded', 'Content-Length': Buffer.byteLength(govde) } }, govde);
    const j = JSON.parse(y.govde || '{}');
    if (!j.access_token) throw new Error('FCM erisim jetonu alinamadi (' + y.durum + ')');
    fcmJeton = { deger: j.access_token, bitis: Date.now() + Math.max(60, (j.expires_in || 3600) - 300) * 1000 };
    return fcmJeton.deger;
}
async function fcmGonder(token, ileti) {
    const h = fcmHizmet();
    const erisim = await fcmErisim();
    const govde = JSON.stringify({
        message: {
            token: token,
            notification: { title: ileti.baslik, body: ileti.metin },
            data: { adres: ileti.adres, etiket: ileti.etiket },
            android: { priority: ileti.acil ? 'HIGH' : 'NORMAL', ttl: (ileti.ttl || 6 * 3600) + 's', notification: { tag: ileti.etiket, color: '#2746a6', icon: 'ic_stat_bildirim' } }
        }
    });
    const y = await istek('https://fcm.googleapis.com/v1/projects/' + encodeURIComponent(h.project_id) + '/messages:send', {
        method: 'POST', headers: { Authorization: 'Bearer ' + erisim, 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(govde) }
    }, govde);
    if (y.durum === 200) return 'tamam';
    if (y.durum === 404 || /UNREGISTERED|registration-token-not-registered/.test(y.govde)) return 'sil';
    if (y.durum === 400 && /INVALID_ARGUMENT/.test(y.govde) && /token/i.test(y.govde)) return 'sil';
    throw new Error('FCM ' + y.durum + ': ' + String(y.govde).slice(0, 160));
}

/* ---------- iOS: APNs (HTTP/2, ES256 jeton) ---------- */
let apnsJeton = { deger: null, bitis: 0 }, apnsOturum = null;
function apnsAyar() {
    const a = ayar().apns || {};
    if (!a.anahtarKimlik || !a.ekipKimlik || !a.paketKimlik) return null;
    return a;
}
function apnsJwt(a) {
    if (apnsJeton.deger && Date.now() < apnsJeton.bitis) return apnsJeton.deger;
    const anahtar = fs.readFileSync(path.join(__dirname, a.anahtarDosyasi || 'apns-anahtar.p8'), 'utf8');
    const bas = b64url(JSON.stringify({ alg: 'ES256', kid: a.anahtarKimlik }));
    const yuk = b64url(JSON.stringify({ iss: a.ekipKimlik, iat: Math.floor(Date.now() / 1000) }));
    const imza = b64url(crypto.sign('sha256', Buffer.from(bas + '.' + yuk), { key: anahtar, dsaEncoding: 'ieee-p1363' }));
    apnsJeton = { deger: bas + '.' + yuk + '.' + imza, bitis: Date.now() + 40 * 60 * 1000 };   // Apple: 20-60 dk arasi yenile
    return apnsJeton.deger;
}
function apnsBaglanti(a) {
    if (apnsOturum && !apnsOturum.closed && !apnsOturum.destroyed) return apnsOturum;
    const http2 = require('http2');
    apnsOturum = http2.connect(a.gelistirme ? 'https://api.sandbox.push.apple.com' : 'https://api.push.apple.com');
    apnsOturum.on('error', function () { apnsOturum = null; });
    apnsOturum.on('goaway', function () { apnsOturum = null; });
    apnsOturum.setTimeout(5 * 60 * 1000, function () { try { apnsOturum.close(); } catch (e) { } apnsOturum = null; });
    return apnsOturum;
}
function apnsGonder(token, ileti) {
    const a = apnsAyar();
    if (!a) return Promise.reject(new Error('APNs ayari yok'));
    const govde = JSON.stringify({ aps: { alert: { title: ileti.baslik, body: ileti.metin }, sound: 'default', 'thread-id': ileti.etiket }, adres: ileti.adres, etiket: ileti.etiket });
    return new Promise(function (coz, red) {
        let r;
        try {
            r = apnsBaglanti(a).request({
                ':method': 'POST', ':path': '/3/device/' + token,
                authorization: 'bearer ' + apnsJwt(a), 'apns-topic': a.paketKimlik, 'apns-push-type': 'alert',
                'apns-priority': ileti.acil ? '10' : '5', 'apns-expiration': String(Math.floor(Date.now() / 1000) + (ileti.ttl || 6 * 3600)),
                'apns-collapse-id': String(ileti.etiket).slice(0, 60), 'content-type': 'application/json'
            });
        } catch (e) { return red(e); }
        let durum = 0, v = '';
        r.setEncoding('utf8');
        r.on('response', function (h) { durum = h[':status']; });
        r.on('data', function (p) { v += p; });
        r.on('end', function () {
            if (durum === 200) return coz('tamam');
            if (durum === 410 || (durum === 400 && /BadDeviceToken|DeviceTokenNotForTopic/.test(v))) return coz('sil');
            if (durum === 403 && /ExpiredProviderToken|InvalidProviderToken/.test(v)) apnsJeton = { deger: null, bitis: 0 };
            red(new Error('APNs ' + durum + ': ' + v.slice(0, 160)));
        });
        r.on('error', red);
        r.setTimeout(10000, function () { r.close(); red(new Error('APNs zaman asimi')); });
        r.end(govde);
    });
}

/* ---------- gonderim (push.js cagirir) ---------- */
async function uyeyeGonder(uid, ileti) {
    let gonderilen = 0, silinen = 0, hata = 0;
    const liste = uyeCihazlari(uid);
    if (!liste.length) return { gonderilen, silinen, hata };
    const i = {
        baslik: String(ileti.baslik || 'Akıllı YKS Koçu').slice(0, 80),
        metin: String(ileti.metin || '').slice(0, 220),
        adres: /^\/[^\s]*$/.test(String(ileti.adres || '')) ? ileti.adres : '/index.html',
        etiket: String(ileti.etiket || 'genel').slice(0, 40), acil: !!ileti.acil, ttl: ileti.ttl
    };
    for (const c of liste) {
        try {
            const s = c.platform === 'ios' ? await apnsGonder(c.token, i) : await fcmGonder(c.token, i);
            if (s === 'sil') { cihazSil(c.token); silinen++; }
            else { gonderilen++; const d = oku(); if (d[c.token]) { d[c.token].son = new Date().toISOString(); kaydet(); } }
        } catch (e) {
            hata++;
            if (!/ayari yok|hizmet hesabi yok/.test(e.message)) console.error('[uygulama] push gonderilemedi (' + c.platform + '):', e.message);
        }
    }
    return { gonderilen, silinen, hata };
}

/* ---------- magaza odemesi (RevenueCat webhook) ---------- */
async function magazaOlayi(o) {
    const Siparis = require('./models/Siparis');
    const User = require('./models/User');
    const uid = parseInt(o.app_user_id, 10);
    const urun = siteUrunu(o.product_id);
    if (!uid || !urun) return 'atla';
    const tx = String(o.transaction_id || o.original_transaction_id || o.id || '').replace(/[^A-Za-z0-9._\-]/g, '').slice(0, 34);
    if (!tx) return 'atla';
    const no = 'mg-' + tx;
    const test = o.environment === 'SANDBOX';
    const materyal = urun === 'ders-materyalleri';
    const k = await User.findByPk(uid);
    if (!k) return 'atla';
    let s = await Siparis.findOne({ where: { no: no } });

    if (o.type === 'INITIAL_PURCHASE' || o.type === 'NON_RENEWING_PURCHASE') {
        if (s && s.durum === 'odendi') return 'zaten';
        const tl = o.currency === 'TRY' && typeof o.price_in_purchased_currency === 'number';
        if (!s) {
            s = await Siparis.create({
                no: no, oid: String(o.original_transaction_id || tx).slice(0, 64), userId: uid, urun: urun,
                tutar: tl ? Math.round(o.price_in_purchased_currency * 100) : 0, durum: 'odendi', test: test, odendi: new Date(),
                onay: JSON.stringify({ magaza: o.store, olay: o.id, zaman: o.purchased_at_ms, para: o.currency, fiyat: o.price_in_purchased_currency })
            });
        } else { s.durum = 'odendi'; s.odendi = new Date(); await s.save(); }
        if (materyal) require('./materyalSatis').erisimSifirla(uid);
        else {
            const od = require('./odeme');
            const set = od.setCoz(k.hazirlikSeti);
            set.satin = { siparis: s.no, tarih: new Date().toISOString(), tutar: s.tutar, test: test, magaza: o.store };
            k.hazirlikSeti = set; k.changed('hazirlikSeti', true);
            await k.save({ fields: ['hazirlikSeti'] });
        }
        try { const yb = require('./yoneticiBildirim'); yb.satis('odendi', s, k); } catch (e) { }
        try { require('./sayac').olay(materyal ? 'materyal' : 'hazirlik', test ? 'odendiTest' : 'magazaOdendi'); } catch (e) { }
        console.log('[uygulama] magaza odemesi ' + no + ' ' + urun + (test ? ' (test)' : ''));
        return 'odendi';
    }
    /* Tek seferlik urunde iade, RevenueCat'te CANCELLATION olayi olarak gelir */
    if ((o.type === 'CANCELLATION' || o.type === 'REFUND') && s && s.durum !== 'iade') {
        s.durum = 'iade'; s.iadeTutar = s.tutar; await s.save();
        if (materyal) require('./materyalSatis').erisimSifirla(uid);
        else {
            const od = require('./odeme');
            const set = od.setCoz(k.hazirlikSeti);
            if (set.satin && set.satin.siparis === s.no) { set.satin.iade = new Date().toISOString(); k.hazirlikSeti = set; k.changed('hazirlikSeti', true); await k.save({ fields: ['hazirlikSeti'] }); }
        }
        try { const yb = require('./yoneticiBildirim'); yb.satis('iade', s, k); } catch (e) { }
        console.log('[uygulama] magaza iadesi ' + no);
        return 'iade';
    }
    return 'atla';
}

/* ---------- uclar ---------- */
function kur(app) {
    const auth = require('./authMiddleware');

    /* Uygulama baglantilari: siteye verilen bir bağlantı (bildirim, paylaşım) telefonda uygulamada açılsın.
       express.static nokta ile baslayan klasörleri sunmadigi icin burada ayrica veriliyor. */
    app.get('/.well-known/assetlinks.json', function (req, res) {
        const a = ayar().android || {};
        const parmak = Array.isArray(a.sha256) ? a.sha256 : [];
        res.set('Cache-Control', 'public, max-age=3600');
        res.json(parmak.length ? [{
            relation: ['delegate_permission/common.handle_all_urls'],
            target: { namespace: 'android_app', package_name: a.paket || 'tr.com.akilliykskocu.app', sha256_cert_fingerprints: parmak }
        }] : []);
    });
    app.get(['/.well-known/apple-app-site-association', '/apple-app-site-association'], function (req, res) {
        const a = ayar().apns || {};
        res.set('Cache-Control', 'public, max-age=3600');
        if (!a.ekipKimlik) return res.status(404).json({});
        res.type('application/json').send(JSON.stringify({
            applinks: { details: [{
                appIDs: [a.ekipKimlik + '.' + (a.paketKimlik || 'tr.com.akilliykskocu.app')],
                components: [
                    { '/': '/api/*', exclude: true }, { '/': '/yonetim.html', exclude: true },
                    { '/': '/foy-pdf/*', exclude: true }, { '/': '*' }
                ]
            }] }
        }));
    });

    app.get('/api/uygulama/ayar', function (req, res) {
        const a = ayar(), rc = a.revenuecat || {};
        res.set('Cache-Control', 'public, max-age=600');
        res.json({
            revenuecat: { android: rc.androidAnahtar || '', ios: rc.iosAnahtar || '' },
            urunler: urunler(),
            magazaSatis: !!(rc.androidAnahtar || rc.iosAnahtar) && a.magazaSatis !== false,
            hatirlatma: a.hatirlatma || { saat: 19, dakika: 0 }
        });
    });

    app.post('/api/uygulama/cihaz', auth, function (req, res) {
        const b = req.body || {}, p = b.platform === 'ios' ? 'ios' : (b.platform === 'android' ? 'android' : null);
        const t = String(b.token || '');
        if (!p || !gecerliToken(t, p)) return res.status(400).json({ error: 'Cihaz bilgisi geçersiz.' });
        const d = oku();
        if (!d[t] && uyeCihazlari(req.kullanici.id).length >= 6) {
            /* en eski cihazi birak */
            const eski = uyeCihazlari(req.kullanici.id).sort(function (x, y) { return String(x.tarih).localeCompare(String(y.tarih)); })[0];
            if (eski) cihazSil(eski.token);
        }
        d[t] = { uid: req.kullanici.id, platform: p, tarih: d[t] ? d[t].tarih : new Date().toISOString(), son: d[t] ? d[t].son : null, surum: String(b.surum || '').slice(0, 20) };
        kaydet();
        try { require('./sayac').olay('sayfa', 'uygulama-push-' + p); } catch (e) { }
        res.json({ success: true });
    });

    app.post('/api/uygulama/cihaz-sil', auth, function (req, res) {
        const t = String((req.body && req.body.token) || ''), d = oku();
        if (d[t] && d[t].uid === req.kullanici.id) cihazSil(t);
        res.json({ success: true });
    });

    app.post('/api/uygulama/magaza-bildirim', async function (req, res) {
        const sifre = ((ayar().revenuecat || {}).webhookSifre) || '';
        const gelen = String(req.get('authorization') || '').replace(/^Bearer\s+/i, '');
        const esit = sifre.length >= 24 && gelen.length === sifre.length && crypto.timingSafeEqual(Buffer.from(gelen), Buffer.from(sifre));
        if (!esit) return res.status(401).send('yetkisiz');
        try {
            const o = (req.body && req.body.event) || {};
            const s = await magazaOlayi(o);
            res.json({ tamam: true, sonuc: s });
        } catch (e) {
            console.error('[uygulama] magaza bildirimi:', e.message);
            res.status(500).send('hata');   // RevenueCat tekrar dener
        }
    });
}

module.exports = { kur: kur, uyeyeGonder: uyeyeGonder, cihazliUyeler: cihazliUyeler, ozet: ozet };
