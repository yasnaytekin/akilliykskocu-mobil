# Akıllı YKS Koçu — Mobil Uygulama Kurulumu

Bu klasör Android ve iOS uygulamasının tamamıdır. Uygulamalar GitHub'da derlenir; Mac ya da Android Studio gerekmez.

## Nasıl çalışıyor?

- Uygulama, **akilliykskocu.com.tr'yi canlı açar** (Capacitor 9). Sitede yaptığın her değişiklik uygulamaya anında yansır; mağazaya yeni sürüm göndermen gerekmez.
- Uygulamaya özel özellikler (bunlar Apple'ın "siteden farkı olmalı" kuralını karşılamak için de gerekli):
  - **Push bildirimleri:** sitenin mevcut sabah görev bildirimi ve duyurular uygulamaya da gider (Android: Firebase, iOS: Apple APNs).
  - **Akşam çalışma hatırlatıcısı:** telefonda kurulur, internet istemez. O gün uygulamaya girildiyse o günü atlar. 7 gün hiç girilmezse kendiliğinden susar.
  - **App Store ödemesi (iOS):** %100 Hazırım (aylık abonelik, YKS'ye kadar) ve föy paketi uygulamada Apple'ın ödeme ekranıyla satılır (Face ID / Touch ID ile onay). Ödemeyi sunucu doğrudan Apple imzasıyla doğrular; aracı servis yok. Web'deki PayTR ödemesi aynen kalır.
  - **Apple ile giriş** (uygulama + site) ve **Face ID ile hızlı giriş.**
  - Bağlantı yokken çevrimdışı ekran, Android geri tuşu, yerel paylaş menüsü, bildirime dokununca ilgili sayfa, `akilliykskocu.com.tr` bağlantılarının uygulamada açılması.
- Değişen yerler:
  - `mobil/` → uygulamanın kendisi (bu klasör, ayrı git deposu)
  - Site tarafı canlıda hazır (`backend/uygulama.js`, `appleMagaza.js`, `girisEk.js`, `frontend/app-kopru.js`). `mobil/site-yamasi/` eski ilk sürümdür, **artık çalıştırma**.

| Klasör / dosya | Ne işe yarar |
|---|---|
| `capacitor.config.json` | Uygulama adı, paket kimliği (`tr.com.akilliykskocu.app`), açılış adresi |
| `www/` | Yalnız çevrimdışı ekranı (site canlı açıldığı için başka sayfa yok) |
| `android/`, `ios/` | Yerel projeler. İzinler, simgeler, bildirim simgesi, uygulama bağlantıları burada |
| `assets/` | Simge ve açılış ekranının kaynak görselleri (`npm run ikon` ile yeniden üretilir) |
| `.github/workflows/` | Android ve iOS derleme akışları |
| `site-yamasi/` | Sunucu modülü (`uygulama.js`), uygulama köprüsü (`app-kopru.js`), yama betiği |

---

## Adım 1 — GitHub deposu (10 dk)

1. github.com'da **özel (private)** bir depo aç: `akilliykskocu-mobil`.
2. Bilgisayarında [Git for Windows](https://git-scm.com/download/win) yoksa kur.
3. `Siteler\akilliykskocu\mobil` klasöründe:
   ```
   git init -b main
   git add .
   git commit -m "Mobil uygulama ilk sürüm"
   git remote add origin https://github.com/<kullanıcı-adın>/akilliykskocu-mobil.git
   git push -u origin main
   ```
4. GitHub'da **Actions** sekmesine bak. İlk çalışmada:
   - **Android:** imza anahtarı olmadığı için **test APK'sı** üretir. Çalışmanın altındaki *Artifacts* bölümünden indir, telefona kur. Uygulamayı ilk kez burada görürsün (push ve ödeme henüz kapalı).
   - **iOS:** Apple hesabı bağlanmadığı için yalnız kodun derlendiğini doğrular.

> `.gitignore` gizli dosyaları (anahtarlar, `google-services.json`, `.p8`) dışarıda tutar. Gizli bilgiler GitHub'da **Settings → Secrets and variables → Actions** altında durur.

## Adım 2 — Site

Site tarafı canlıya yüklendi (23 Aralık 2026). Anahtarlar girilene kadar uçlar çalışır, bildirim ve mağaza satışı sessizce kapalı kalır.

## Adım 3 — Google Play (Android)

1. **Geliştirici hesabı:** play.google.com/console → 25 $ tek seferlik.
   - Kişisel hesaplarda Google'ın kuralı: üretime çıkmadan önce **en az 12 test kullanıcısı, kesintisiz 14 gün kapalı testte** olmalı. 2.500'den fazla üyen ve öğretmenlerin var: profil sayfasına bir "Android beta'ya katıl" çağrısı koymak yeter. Şirket hesabında (D-U-N-S numarası gerekir) bu kural yok.
2. **Uygulama oluştur:** paket adı `tr.com.akilliykskocu.app`.
3. **Yükleme anahtarı** (bilgisayarında bir kez; Java/Android Studio ile gelen `keytool`):
   ```
   keytool -genkeypair -v -keystore yukleme.jks -alias yukleme -keyalg RSA -keysize 4096 -validity 10000
   ```
   `yukleme.jks` dosyasını ve şifreyi **git'e koymadan** güvenli bir yerde sakla. GitHub secret'ları:
   | Secret | Değer |
   |---|---|
   | `ANDROID_KEYSTORE_BASE64` | PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("yukleme.jks"))` |
   | `ANDROID_KEYSTORE_PASSWORD` | anahtar deposu şifresi |
   | `ANDROID_KEY_ALIAS` | `yukleme` |
   | `ANDROID_KEY_PASSWORD` | anahtar şifresi (genelde aynısı) |
4. Bir push yap, Actions imzalı `app-release.aab` üretir. **İlk AAB'yi Play Console'a elle yükle** (Google'ın API'si ilk sürümü kabul etmez).
5. **Otomatik yükleme için:** Play Console → Kullanıcılar ve izinler → hizmet hesabı ekle (Google Cloud'da hizmet hesabı + JSON anahtar). JSON içeriği → `PLAY_SERVICE_ACCOUNT_JSON` secret'ı. Bundan sonra Actions → Android → *Run workflow* → "Play Console'a yükle" + kanal (`alpha` = kapalı test).
6. **Uygulama bağlantıları:** Play Console → Uygulama imzalama → *Uygulama imzalama anahtarı sertifikası* SHA-256'sını ve yükleme anahtarının SHA-256'sını sunucudaki `uygulama-ayar.json` → `android.sha256` listesine yaz. Sitedeki bağlantılar bundan sonra telefonda uygulamada açılır.

## Adım 4 — Firebase (Android push, ücretsiz)

1. console.firebase.google.com → yeni proje → **Android uygulaması ekle** → paket `tr.com.akilliykskocu.app`.
2. İndirilen `google-services.json` içeriğinin tamamı → `GOOGLE_SERVICES_JSON` secret'ı.
3. Proje ayarları → Hizmet hesapları → **Yeni özel anahtar oluştur** → dosyayı sunucuda `backend/firebase-hizmet.json` olarak koy (git'e ve zip yedeklerine koyma).

## Adım 5 — Apple (iOS)

1. **Paket kimliği:** developer.apple.com → Certificates, IDs & Profiles → **Identifiers** → `tr.com.akilliykskocu.app` (yoksa + ile oluştur, *App IDs → App*). Şunları işaretle:
   - Push Notifications
   - Sign In with Apple (*Enable as a primary App ID*)
   - Associated Domains
   - In-App Purchase (varsayılan açık)
2. **App Store Connect → Uygulamalar → +** → Yeni uygulama, paket kimliği `tr.com.akilliykskocu.app`, SKU `akilliykskocu`.
3. **App Store Connect API anahtarı:** Kullanıcılar ve Erişim → Entegrasyonlar → App Store Connect API → yeni anahtar, rol **Admin**. GitHub secret'ları:
   | Secret | Değer |
   |---|---|
   | `ASC_KEY_ID` | anahtar kimliği (ör. `ABC123DEFG`) |
   | `ASC_ISSUER_ID` | sayfanın üstündeki Issuer ID |
   | `ASC_KEY_P8` | indirilen `AuthKey_....p8` dosyasının metni |
   | `APPLE_TEAM_ID` | Developer → Membership → Team ID |
4. Push'larda iOS yalnız imzasız derlenir (kod denetimi). TestFlight için: Actions → iOS → *Run workflow* → "App Store Connect'e yükle" işaretli. Derleme API anahtarıyla geçici bir dağıtım sertifikası ve App Store profili oluşturur, yükledikten sonra ikisini siler (`ci/imza.js`). Cihaz kaydı gerekmez. TestFlight'ta "Ekip" iç test grubu otomatik dağıtımlı; yeni sürüm işlenince TestFlight uygulamasına düşer.
   - Not: GitHub'ın Mac makineleri bazen dolu oluyor; iş 15 dk içinde başlamazsa kendiliğinden iptal olur, *Re-run* yeter.
5. **APNs anahtarı (iOS push):** Developer → **Keys → +** → *Apple Push Notifications service (APNs)*. `.p8` dosyasını sunucuda `backend/apns-anahtar.p8` olarak koy; Key ID'yi `uygulama-ayar.json` → `apns.anahtarKimlik`'e, Team ID'yi `apns.ekipKimlik`'e yaz.
6. `apns.ekipKimlik` dolunca site `/.well-known/apple-app-site-association` dosyasını sunar (uygulama bağlantıları + şifre otomatik doldurma).

## Adım 6 — Sunucu ayarı

`backend/uygulama-ayar.ornek.json` dosyasını `backend/uygulama-ayar.json` olarak kopyala ve doldur. Bu dosya gizli bilgi içerir: zip yedeklerinden de hariç tut. Değişiklikler yeniden başlatma olmadan okunur. Bildirimleri denemek için yönetim panelindeki mevcut "deneme bildirimi" düğmesini kullan: web ve uygulama cihazlarına birlikte gider.

## Adım 7 — App Store ödemesi (aracı servis yok)

1. **Sözleşme:** App Store Connect → İş (Business) → *Paid Apps Agreement*, banka ve vergi bilgileri. Bunlar olmadan uygulama içi satış açılmaz.
2. **Small Business Program:** developer.apple.com/app-store/small-business-program → başvur. Komisyon %30 yerine %15 olur.
3. **Ürünler** (App Store Connect → uygulama → Monetization):
   | Kimlik | Tür | Fiyat (yaklaşık) | Sitedeki karşılığı |
   |---|---|---|---|
   | `hazirim_aylik` | Auto-Renewable Subscription, 1 ay (grup: `hazirim`) | 179 TL | %100 Hazırım aylık |
   | `hazirim_yks` | Non-Renewing Subscription | 649 TL | %100 Hazırım YKS'ye kadar |
   | `foy_paketi` | Non-Renewing Subscription | 229 TL | Ders materyalleri föy paketi |
   Açıklamaya süreyi yaz: YKS'ye kadar olanlar için "YKS 2027'ye (21 Haziran 2027) kadar". Süre sunucuda, web satışıyla aynı kuralla uygulanır. Her ürüne inceleme için bir ekran görüntüsü ister.
4. **Sunucu bildirimleri:** App Store Connect → uygulama → App Information → *App Store Server Notifications* → **Version 2**:
   - Production URL: `https://akilliykskocu.com.tr/api/uygulama/apple-bildirim`
   - Sandbox URL: aynı adres
   Yenileme, iade ve iptal bu adrese gelir; sunucu Apple imzasını doğrular.
5. **Test:** App Store Connect → Kullanıcılar ve Erişim → **Sandbox** → test hesabı aç. TestFlight'taki uygulamada bu hesapla satın al. Sipariş yönetim panelinde `ap-` ile başlayan numarayla, "test" işaretli görünür.
6. Satışı geçici kapatmak için `uygulama-ayar.json` → `"apple": { "magazaSatis": false }`.

## Adım 7b — Apple ile giriş (site için)

Uygulamada ek ayar gerekmez. Sitede de görünmesi için:
1. Developer → Identifiers → + → **Services IDs** → kimlik `tr.com.akilliykskocu.web`. *Sign In with Apple* işaretle → Configure:
   - Primary App ID: `tr.com.akilliykskocu.app`
   - Domains: `akilliykskocu.com.tr`
   - Return URLs: `https://akilliykskocu.com.tr/giris.html`
2. `uygulama-ayar.json` → `"apple": { "servisKimlik": "tr.com.akilliykskocu.web" }`. Giriş ve kayıt sayfasında "Apple ile devam et" düğmesi kendiliğinden çıkar.
3. **E-postasını gizleyenler:** Developer → Services → *Sign in with Apple for Email Communication* → gönderen alan adını (`akilliykskocu.com.tr`) ve gönderen adresini ekle. Yoksa bu üyelere mail gitmez.

## Adım 8 — Mağaza sayfası için gerekenler

- **Gizlilik politikası:** `https://akilliykskocu.com.tr/kvkk.html`
- **Hesap silme:** profil sayfasında var (`/api/hesap/sil`). Google ayrıca bir web adresi ister: `https://akilliykskocu.com.tr/profil.html`
- **Apple incelemesi için test hesabı:** dolu programı olan bir deneme üyesi hazırla, kullanıcı adı ve şifresini "App Review Information" alanına yaz.
- **Ekran görüntüleri:** panel, program oluşturucu, soru robotu, Akıllı Defter, konu anlatımı.
- **Yaş derecelendirmesi / içerik anketi:** eğitim, reklam yok.

## Bilinen sınırlar ve sonraki işler

- **Oturum süresi:** giriş jetonu 5 gün geçerli. Face ID'yi açan kullanıcı 180 gün boyunca tek dokunuşla yeniden girer.
- **Android ödemesi:** RevenueCat kaldırıldı; Android'de uygulama içi satış şimdilik yok (Google Play Billing ayrıca eklenecek).
- **Sonraki aşama:** kamerayla optik okuma.
- **Apple 4.2 (Minimum Functionality):** siteyi canlı açan uygulamalar zaman zaman reddedilir. Push, yerel hatırlatıcı, mağaza ödemesi ve çevrimdışı ekran bu riski azaltır. Reddedilirse sıradaki adım: Akıllı Defter'in ve günlük görevlerin çevrimdışı çalışması.
- Uygulamadaki **yerel** bir değişiklik (izin, simge, eklenti) yeni mağaza sürümü ister. Sürüm numarası `package.json` → `version`; derleme numarası her çalışmada kendiliğinden artar.
- Simgeyi değiştirmek için `assets/` içindeki görselleri değiştir, `npm run ikon` çalıştır.
