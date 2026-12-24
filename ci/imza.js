#!/usr/bin/env node
// App Store imzası (cihaz kaydı gerekmez).
// Her derlemede App Store Connect API ile geçici bir dağıtım sertifikası ve App Store profili oluşturur,
// derleme bitince ikisini de siler. Yüklenen TestFlight / App Store sürümleri bundan etkilenmez.
//
//   node ci/imza.js hazirla <csr.pem> <cikti-klasoru>   -> sertifika.cer, profil(-widget).mobileprovision, durum.json
//   node ci/imza.js proje <durum.json>                  -> Xcode projesinde App hedefini elle imzaya çevirir
//   node ci/imza.js temizle <durum.json>                -> profili siler, sertifikayı iptal eder
//
// Ortam: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH, APPLE_TEAM_ID
'use strict';
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

const PAKET = 'tr.com.akilliykskocu.app';
const API = 'https://api.appstoreconnect.apple.com/v1';
const PROJE = path.join(__dirname, '..', 'ios/App/App.xcodeproj/project.pbxproj');
const HEDEF_RELEASE = '504EC3181FED79650016851F /* Release */ = {';
// Ana ekran widget'ı (YKS sayacı) ayrı bir uzantı: kendi paket kimliği ve profili var
const WIDGET_PAKET = PAKET + '.YKSSayac';
const WIDGET_RELEASE = '7A5C2026000000000000AA15 /* Release */ = {';

function b64url(b) { return Buffer.from(b).toString('base64').replace(/=+$/, '').replace(/\+/g, '-').replace(/\//g, '_'); }

function jeton() {
    const anahtar = fs.readFileSync(process.env.ASC_KEY_PATH, 'utf8');
    const simdi = Math.floor(Date.now() / 1000);
    const bas = b64url(JSON.stringify({ alg: 'ES256', kid: process.env.ASC_KEY_ID, typ: 'JWT' }));
    const yuk = b64url(JSON.stringify({ iss: process.env.ASC_ISSUER_ID, iat: simdi, exp: simdi + 1100, aud: 'appstoreconnect-v1' }));
    const imza = crypto.sign('sha256', Buffer.from(bas + '.' + yuk), { key: anahtar, dsaEncoding: 'ieee-p1363' });
    return bas + '.' + yuk + '.' + b64url(imza);
}

async function istek(yontem, yol, govde) {
    const r = await fetch(API + yol, {
        method: yontem,
        headers: { Authorization: 'Bearer ' + jeton(), 'Content-Type': 'application/json' },
        body: govde ? JSON.stringify(govde) : undefined
    });
    const metin = await r.text();
    if (!r.ok) throw new Error(yontem + ' ' + yol + ' -> ' + r.status + ' ' + metin.slice(0, 600));
    return metin ? JSON.parse(metin) : {};
}

async function hazirla(csrYolu, cikti) {
    fs.mkdirSync(cikti, { recursive: true });
    const durum = { olusturma: new Date().toISOString() };
    const yaz = () => fs.writeFileSync(path.join(cikti, 'durum.json'), JSON.stringify(durum, null, 2));

    const s = await istek('POST', '/certificates', { data: { type: 'certificates', attributes: {
        certificateType: 'DISTRIBUTION', csrContent: fs.readFileSync(csrYolu, 'utf8') } } });
    durum.sertifikaId = s.data.id; yaz();
    fs.writeFileSync(path.join(cikti, 'sertifika.cer'), Buffer.from(s.data.attributes.certificateContent, 'base64'));
    console.log('Dağıtım sertifikası:', s.data.attributes.serialNumber);

    const paket = await paketBul(PAKET, false);
    const no = process.env.GITHUB_RUN_NUMBER || Date.now();

    const ad = 'AYK App Store CI ' + no;
    const p = await profil(ad, paket.id, durum.sertifikaId);
    durum.profilId = p.data.id; durum.profilAdi = ad; durum.profilUuid = p.data.attributes.uuid; yaz();
    fs.writeFileSync(path.join(cikti, 'profil.mobileprovision'), Buffer.from(p.data.attributes.profileContent, 'base64'));
    console.log('App Store profili:', ad, durum.profilUuid);

    const wpaket = await paketBul(WIDGET_PAKET, true);
    const wad = 'AYK Widget CI ' + no;
    const w = await profil(wad, wpaket.id, durum.sertifikaId);
    durum.widget = { profilId: w.data.id, profilAdi: wad, profilUuid: w.data.attributes.uuid }; yaz();
    fs.writeFileSync(path.join(cikti, 'profil-widget.mobileprovision'), Buffer.from(w.data.attributes.profileContent, 'base64'));
    console.log('Widget profili:', wad, durum.widget.profilUuid);
}

async function paketBul(kimlik, yoksaOlustur) {
    const b = await istek('GET', '/bundleIds?filter[identifier]=' + encodeURIComponent(kimlik) + '&limit=20');
    let paket = (b.data || []).find(x => x.attributes.identifier === kimlik);
    if (!paket && yoksaOlustur) {
        const y = await istek('POST', '/bundleIds', { data: { type: 'bundleIds',
            attributes: { identifier: kimlik, name: 'Akilli YKS Kocu Widget', platform: 'IOS' } } });
        paket = y.data;
        console.log('Paket kimliği oluşturuldu:', kimlik);
    }
    if (!paket) throw new Error('Paket kimliği bulunamadı: ' + kimlik);
    return paket;
}

function profil(ad, paketId, sertifikaId) {
    return istek('POST', '/profiles', { data: { type: 'profiles',
        attributes: { name: ad, profileType: 'IOS_APP_STORE' },
        relationships: {
            bundleId: { data: { type: 'bundleIds', id: paketId } },
            certificates: { data: [{ type: 'certificates', id: sertifikaId }] }
        } } });
}

function elleImzala(s, baslik, profilAdi, etiket) {
    const i = s.indexOf(baslik);
    if (i < 0) throw new Error(etiket + ' hedefinin Release ayarı bulunamadı');
    const j = s.indexOf('name = Release;', i);
    let blok = s.slice(i, j);
    if (!blok.includes('CODE_SIGN_STYLE = Automatic;')) throw new Error(etiket + ': CODE_SIGN_STYLE bulunamadı');
    blok = blok.replace('CODE_SIGN_STYLE = Automatic;',
        'CODE_SIGN_STYLE = Manual;\n\t\t\t\tCODE_SIGN_IDENTITY = "Apple Distribution";\n' +
        '\t\t\t\tDEVELOPMENT_TEAM = ' + process.env.APPLE_TEAM_ID + ';\n' +
        '\t\t\t\tPROVISIONING_PROFILE_SPECIFIER = "' + profilAdi + '";');
    console.log(etiket + ' hedefi elle imzaya çevrildi:', profilAdi);
    return s.slice(0, i) + blok + s.slice(j);
}

function proje(durumYolu) {
    const d = JSON.parse(fs.readFileSync(durumYolu, 'utf8'));
    let s = fs.readFileSync(PROJE, 'utf8');
    s = elleImzala(s, HEDEF_RELEASE, d.profilAdi, 'App');
    if (d.widget) s = elleImzala(s, WIDGET_RELEASE, d.widget.profilAdi, 'Widget');
    fs.writeFileSync(PROJE, s);
}

async function temizle(durumYolu) {
    if (!fs.existsSync(durumYolu)) return console.log('Temizlenecek bir şey yok');
    const d = JSON.parse(fs.readFileSync(durumYolu, 'utf8'));
    for (const [yol, ad] of [[d.profilId && '/profiles/' + d.profilId, 'profil'], [d.widget && '/profiles/' + d.widget.profilId, 'widget profili'], [d.sertifikaId && '/certificates/' + d.sertifikaId, 'sertifika']]) {
        if (!yol) continue;
        try { await istek('DELETE', yol); console.log('Silindi:', ad); }
        catch (e) { console.log('Silinemedi (' + ad + '):', e.message); }
    }
}

const [komut, a, b] = process.argv.slice(2);
(async () => {
    if (komut === 'hazirla') await hazirla(a, b);
    else if (komut === 'proje') proje(a);
    else if (komut === 'temizle') await temizle(a);
    else throw new Error('Komut: hazirla | proje | temizle');
})().catch(e => { console.error(e.message); process.exit(1); });
