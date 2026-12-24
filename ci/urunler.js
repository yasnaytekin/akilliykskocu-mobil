#!/usr/bin/env node
// App Store uygulama içi ürünlerini App Store Connect API ile açar (bir kez; tekrar çalıştırılırsa var olana dokunmaz).
//   hazirim_aylik : otomatik yenilenen abonelik, 1 ay (grup: hazirim)   ~179,99 TL
//   hazirim_yks   : yenilenmeyen abonelik (YKS'ye kadar)                ~649,99 TL
//   foy_paketi    : yenilenmeyen abonelik (föy PDF'leri, YKS'ye kadar)  ~229,99 TL
// Yalnız Türkiye'de satılır. Ortam: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH
'use strict';
const crypto = require('crypto');
const fs = require('fs');

const UYGULAMA = '6851376311';
const API = 'https://api.appstoreconnect.apple.com';
const ULKE = 'TUR';

const ABONELIK = {
    grup: '%100 Hazırım', grupRef: 'hazirim',
    urun: 'hazirim_aylik', ad: '%100 Hazırım Aylık', sure: 'ONE_MONTH', fiyat: 179.99,
    aciklama: 'Her ay yenilenir; ayda 40 föy PDF'
};
const TEK = [
    { urun: 'hazirim_yks', ad: '%100 Hazırım YKS\'ye kadar', fiyat: 649.99, aciklama: 'YKS 2027\'ye kadar tüm paket, yenilenmez' },
    { urun: 'foy_paketi', ad: 'Föy Paketi', fiyat: 229.99, aciklama: '385 konu föyü PDF, YKS\'ye kadar' }
];

function b64url(b) { return Buffer.from(b).toString('base64').replace(/=+$/, '').replace(/\+/g, '-').replace(/\//g, '_'); }
function jeton() {
    const s = Math.floor(Date.now() / 1000);
    const bas = b64url(JSON.stringify({ alg: 'ES256', kid: process.env.ASC_KEY_ID, typ: 'JWT' }));
    const yuk = b64url(JSON.stringify({ iss: process.env.ASC_ISSUER_ID, iat: s, exp: s + 1100, aud: 'appstoreconnect-v1' }));
    const imza = crypto.sign('sha256', Buffer.from(bas + '.' + yuk), { key: fs.readFileSync(process.env.ASC_KEY_PATH, 'utf8'), dsaEncoding: 'ieee-p1363' });
    return bas + '.' + yuk + '.' + b64url(imza);
}
async function istek(yontem, yol, govde) {
    const r = await fetch(API + yol, { method: yontem, headers: { Authorization: 'Bearer ' + jeton(), 'Content-Type': 'application/json' }, body: govde ? JSON.stringify(govde) : undefined });
    const t = await r.text();
    if (!r.ok) throw new Error(yontem + ' ' + yol + ' -> ' + r.status + ' ' + t.slice(0, 900));
    return t ? JSON.parse(t) : {};
}
async function hepsi(yol) {
    let out = [], sonraki = yol;
    while (sonraki) {
        const j = await istek('GET', sonraki.replace(API, ''));
        out = out.concat(j.data || []);
        sonraki = j.links && j.links.next;
    }
    return out;
}
function enYakin(noktalar, hedef) {
    let iyi = null;
    for (const p of noktalar) {
        const f = parseFloat(p.attributes.customerPrice);
        if (!iyi || Math.abs(f - hedef) < Math.abs(parseFloat(iyi.attributes.customerPrice) - hedef)) iyi = p;
    }
    return iyi;
}
async function adim(ad, fn) {
    try { const r = await fn(); console.log('✓', ad); return r; }
    catch (e) { console.log('✗', ad, '\n   ', e.message); return null; }
}

async function abonelik() {
    const A = ABONELIK;
    const gruplar = await istek('GET', `/v1/apps/${UYGULAMA}/subscriptionGroups?include=subscriptions&limit=50`);
    let grup = (gruplar.data || []).find(g => g.attributes.referenceName === A.grupRef);
    if (!grup) {
        grup = (await istek('POST', '/v1/subscriptionGroups', { data: { type: 'subscriptionGroups', attributes: { referenceName: A.grupRef },
            relationships: { app: { data: { type: 'apps', id: UYGULAMA } } } } })).data;
        console.log('✓ abonelik grubu açıldı:', A.grupRef);
        await adim('grup adı (tr)', () => istek('POST', '/v1/subscriptionGroupLocalizations', { data: { type: 'subscriptionGroupLocalizations',
            attributes: { locale: 'tr', name: A.grup }, relationships: { subscriptionGroup: { data: { type: 'subscriptionGroups', id: grup.id } } } } }));
    } else console.log('• abonelik grubu zaten var');

    const mevcut = (gruplar.included || []).find(x => x.type === 'subscriptions' && x.attributes.productId === A.urun);
    let ab = mevcut;
    if (!ab) {
        ab = (await istek('POST', '/v1/subscriptions', { data: { type: 'subscriptions',
            attributes: { name: A.ad, productId: A.urun, subscriptionPeriod: A.sure, familySharable: false, groupLevel: 1 },
            relationships: { group: { data: { type: 'subscriptionGroups', id: grup.id } } } } })).data;
        console.log('✓ abonelik açıldı:', A.urun);
        await adim('abonelik adı (tr)', () => istek('POST', '/v1/subscriptionLocalizations', { data: { type: 'subscriptionLocalizations',
            attributes: { locale: 'tr', name: A.ad, description: A.aciklama }, relationships: { subscription: { data: { type: 'subscriptions', id: ab.id } } } } }));
    } else console.log('• abonelik zaten var:', A.urun);

    await adim('abonelik satış ülkesi (Türkiye)', () => istek('POST', '/v1/subscriptionAvailabilities', { data: { type: 'subscriptionAvailabilities',
        attributes: { availableInNewTerritories: false },
        relationships: { subscription: { data: { type: 'subscriptions', id: ab.id } }, availableTerritories: { data: [{ type: 'territories', id: ULKE }] } } } }));

    await adim('abonelik fiyatı', async () => {
        const noktalar = await hepsi(`/v1/subscriptions/${ab.id}/pricePoints?filter[territory]=${ULKE}&limit=200`);
        const p = enYakin(noktalar, A.fiyat);
        if (!p) throw new Error('Türkiye fiyat noktası bulunamadı');
        console.log('   fiyat:', p.attributes.customerPrice, 'TRY');
        return istek('POST', '/v1/subscriptionPrices', { data: { type: 'subscriptionPrices', attributes: { preserveCurrentPrice: false },
            relationships: { subscription: { data: { type: 'subscriptions', id: ab.id } },
                subscriptionPricePoint: { data: { type: 'subscriptionPricePoints', id: p.id } },
                territory: { data: { type: 'territories', id: ULKE } } } } });
    });
}

async function tekSeferlik(U) {
    const var_ = await istek('GET', `/v1/apps/${UYGULAMA}/inAppPurchasesV2?filter[productId]=${U.urun}&limit=5`);
    let iap = (var_.data || []).find(x => x.attributes.productId === U.urun);
    if (!iap) {
        iap = (await istek('POST', '/v2/inAppPurchases', { data: { type: 'inAppPurchases',
            attributes: { name: U.ad, productId: U.urun, inAppPurchaseType: 'NON_RENEWING_SUBSCRIPTION', familySharable: false },
            relationships: { app: { data: { type: 'apps', id: UYGULAMA } } } } })).data;
        console.log('✓ ürün açıldı:', U.urun);
        await adim(U.urun + ' adı (tr)', () => istek('POST', '/v1/inAppPurchaseLocalizations', { data: { type: 'inAppPurchaseLocalizations',
            attributes: { locale: 'tr', name: U.ad, description: U.aciklama }, relationships: { inAppPurchaseV2: { data: { type: 'inAppPurchases', id: iap.id } } } } }));
    } else console.log('• ürün zaten var:', U.urun);

    await adim(U.urun + ' satış ülkesi (Türkiye)', () => istek('POST', '/v1/inAppPurchaseAvailabilities', { data: { type: 'inAppPurchaseAvailabilities',
        attributes: { availableInNewTerritories: false },
        relationships: { inAppPurchase: { data: { type: 'inAppPurchases', id: iap.id } }, availableTerritories: { data: [{ type: 'territories', id: ULKE }] } } } }));

    await adim(U.urun + ' fiyatı', async () => {
        const noktalar = await hepsi(`/v2/inAppPurchases/${iap.id}/pricePoints?filter[territory]=${ULKE}&limit=200`);
        const p = enYakin(noktalar, U.fiyat);
        if (!p) throw new Error('Türkiye fiyat noktası bulunamadı');
        console.log('   fiyat:', p.attributes.customerPrice, 'TRY');
        return istek('POST', '/v1/inAppPurchasePriceSchedules', {
            data: { type: 'inAppPurchasePriceSchedules', relationships: {
                inAppPurchase: { data: { type: 'inAppPurchases', id: iap.id } },
                baseTerritory: { data: { type: 'territories', id: ULKE } },
                manualPrices: { data: [{ type: 'inAppPurchasePrices', id: '${fiyat1}' }] } } },
            included: [{ type: 'inAppPurchasePrices', id: '${fiyat1}', attributes: { startDate: null },
                relationships: { inAppPurchasePricePoint: { data: { type: 'inAppPurchasePricePoints', id: p.id } } } }]
        });
    });
}

(async () => {
    await adim('aylık abonelik', abonelik);
    for (const u of TEK) await adim(u.urun, () => tekSeferlik(u));
    const anlasma = await adim('anlaşma durumu', async () => {
        const j = await istek('GET', `/v1/apps/${UYGULAMA}?fields[apps]=name,bundleId`);
        return j.data.attributes;
    });
    if (anlasma) console.log('   uygulama:', anlasma.name, anlasma.bundleId);
})().catch(e => { console.error(e.message); process.exit(1); });
