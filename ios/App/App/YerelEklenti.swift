import Foundation
import UIKit
import Capacitor
import StoreKit
import AuthenticationServices
import LocalAuthentication
import Security
import QuickLook
import VisionKit
import WebKit
import AVFoundation
import WidgetKit

/// Akıllı YKS Koçu'na özel yerel özellikler (23.12.2026). Site JS'inden `Capacitor.Plugins.Yerel` olarak çağrılır
/// (bkz. sitedeki app-kopru.js). Üçüncü taraf kütüphane yok.
///  - App Store satın alma (StoreKit 2): ürünler, satın al, bitir, geri yükle, aboneliği yönet.
///    İmzalı işlem (JWS) sunucuya gider, sunucu doğrular; ancak ondan sonra `bitir` çağrılır.
///  - Apple ile giriş (AuthenticationServices): kimlik jetonu sunucuda doğrulanır.
///  - Face ID ile hızlı giriş: sunucunun verdiği cihaz anahtarı Keychain'de biyometri korumalı saklanır.
@objc(YerelPlugin)
public class YerelPlugin: CAPPlugin, CAPBridgedPlugin, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    public let identifier = "YerelPlugin"
    public let jsName = "Yerel"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "urunler", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "satinAl", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "bitir", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "geriYukle", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "haklar", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "aboneligiYonet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "appleGiris", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "biyometriDurum", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "biyometriKaydet", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "biyometriOku", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "biyometriSil", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "widgetAnahtar", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "widgetYenile", returnType: CAPPluginReturnPromise)
    ]

    private var guncellemeGorevi: Task<Void, Never>?
    private var urunOnbellek: [String: Product] = [:]
    private var appleCagri: CAPPluginCall?

    // MARK: - Yaşam döngüsü

    override public func load() {
        // Uygulama dışında tamamlanan işlemler (yenileme, aile onayı, yarım kalan) burada gelir.
        // retainUntilConsumed: sayfa henüz dinlemiyorsa olay bekletilir.
        guncellemeGorevi = Task.detached { [weak self] in
            for await sonuc in Transaction.updates {
                self?.islemBildir(sonuc)
            }
        }
    }

    deinit { guncellemeGorevi?.cancel() }

    private func islemSozluk(_ sonuc: VerificationResult<Transaction>) -> [String: Any] {
        let t = sonuc.unsafePayloadValue
        return ["jws": sonuc.jwsRepresentation, "islem": String(t.id), "urun": t.productID]
    }

    private func islemBildir(_ sonuc: VerificationResult<Transaction>) {
        notifyListeners("magazaIslem", data: islemSozluk(sonuc), retainUntilConsumed: true)
    }

    private func pencereSahnesi() -> UIWindowScene? {
        if let s = bridge?.viewController?.view.window?.windowScene { return s }
        return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }

    // MARK: - App Store

    @objc func urunler(_ call: CAPPluginCall) {
        let kimlikler = call.getArray("kimlikler", String.self) ?? []
        Task { @MainActor in
            do {
                let liste = try await Product.products(for: kimlikler)
                var cikti: [[String: Any]] = []
                for p in liste {
                    self.urunOnbellek[p.id] = p
                    var d: [String: Any] = [
                        "kimlik": p.id, "ad": p.displayName, "aciklama": p.description,
                        "fiyat": p.displayPrice, "tutar": NSDecimalNumber(decimal: p.price).doubleValue
                    ]
                    if let a = p.subscription {
                        d["donem"] = "\(a.subscriptionPeriod.value) \(a.subscriptionPeriod.unit)"
                    }
                    cikti.append(d)
                }
                call.resolve(["urunler": cikti])
            } catch {
                call.reject("Ürünler alınamadı: \(error.localizedDescription)")
            }
        }
    }

    @objc func satinAl(_ call: CAPPluginCall) {
        guard let kimlik = call.getString("kimlik"),
              let hesapMetni = call.getString("hesap"),
              let hesap = UUID(uuidString: hesapMetni) else {
            call.reject("Ürün ya da hesap bilgisi eksik.")
            return
        }
        Task { @MainActor in
            do {
                var urun = self.urunOnbellek[kimlik]
                if urun == nil { urun = try await Product.products(for: [kimlik]).first }
                guard let urun = urun else {
                    call.reject("Ürün App Store'da bulunamadı. Biraz sonra tekrar dene.")
                    return
                }
                let secenek: Set<Product.PurchaseOption> = [.appAccountToken(hesap)]
                let sonuc: Product.PurchaseResult
                if #available(iOS 17.0, *), let sahne = self.pencereSahnesi() {
                    sonuc = try await urun.purchase(confirmIn: sahne, options: secenek)
                } else {
                    sonuc = try await urun.purchase(options: secenek)
                }
                switch sonuc {
                case .success(let dogrulama):
                    var d = self.islemSozluk(dogrulama)
                    d["durum"] = "tamam"
                    call.resolve(d)
                case .userCancelled:
                    call.resolve(["durum": "iptal"])
                case .pending:
                    call.resolve(["durum": "bekliyor"])
                @unknown default:
                    call.resolve(["durum": "bilinmiyor"])
                }
            } catch {
                call.reject("Satın alma tamamlanamadı: \(error.localizedDescription)")
            }
        }
    }

    /// Sunucu işlemi kaydettikten sonra çağrılır; bitirilmeyen işlem Apple tarafından yeniden verilir.
    @objc func bitir(_ call: CAPPluginCall) {
        guard let metin = call.getString("islem"), let kimlik = UInt64(metin) else {
            call.reject("İşlem kimliği yok.")
            return
        }
        Task {
            for await sonuc in Transaction.unfinished {
                let t = sonuc.unsafePayloadValue
                if t.id == kimlik { await t.finish() }
            }
            call.resolve()
        }
    }

    private func islemListesi() async -> [[String: Any]] {
        var liste: [[String: Any]] = []
        var gorulen = Set<UInt64>()
        for await sonuc in Transaction.currentEntitlements {
            let t = sonuc.unsafePayloadValue
            if gorulen.insert(t.id).inserted { liste.append(islemSozluk(sonuc)) }
        }
        for await sonuc in Transaction.unfinished {
            let t = sonuc.unsafePayloadValue
            if gorulen.insert(t.id).inserted { liste.append(islemSozluk(sonuc)) }
        }
        return liste
    }

    @objc func haklar(_ call: CAPPluginCall) {
        Task {
            let l = await self.islemListesi()
            call.resolve(["islemler": l])
        }
    }

    @objc func geriYukle(_ call: CAPPluginCall) {
        Task {
            do { try await AppStore.sync() } catch {
                if let e = error as? StoreKitError, case .userCancelled = e { call.resolve(["islemler": [], "iptal": true]); return }
            }
            let l = await self.islemListesi()
            call.resolve(["islemler": l])
        }
    }

    @objc func aboneligiYonet(_ call: CAPPluginCall) {
        Task { @MainActor in
            guard let sahne = self.pencereSahnesi() else { call.reject("Pencere bulunamadı."); return }
            do {
                try await AppStore.showManageSubscriptions(in: sahne)
                call.resolve()
            } catch {
                if let url = URL(string: "https://apps.apple.com/account/subscriptions") {
                    _ = await UIApplication.shared.open(url)
                }
                call.resolve()
            }
        }
    }

    // MARK: - Apple ile giriş

    @objc func appleGiris(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            if let onceki = self.appleCagri { onceki.reject("Yeni giriş başladı.") }
            let istek = ASAuthorizationAppleIDProvider().createRequest()
            istek.requestedScopes = [.fullName, .email]
            if let n = call.getString("nonce") { istek.nonce = n }
            let denetci = ASAuthorizationController(authorizationRequests: [istek])
            denetci.delegate = self
            denetci.presentationContextProvider = self
            self.appleCagri = call
            denetci.performRequests()
        }
    }

    public func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        if let w = bridge?.viewController?.view.window { return w }
        if let s = pencereSahnesi(), let w = s.windows.first { return w }
        return ASPresentationAnchor()
    }

    public func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        guard let call = appleCagri else { return }
        appleCagri = nil
        guard let k = authorization.credential as? ASAuthorizationAppleIDCredential,
              let jetonVeri = k.identityToken,
              let jeton = String(data: jetonVeri, encoding: .utf8) else {
            call.reject("Apple kimliği alınamadı.")
            return
        }
        var d: [String: Any] = ["kimlikJetonu": jeton, "kullanici": k.user]
        if let kod = k.authorizationCode, let s = String(data: kod, encoding: .utf8) { d["kod"] = s }
        if let a = k.fullName?.givenName { d["ad"] = a }
        if let s = k.fullName?.familyName { d["soyad"] = s }
        if let e = k.email { d["eposta"] = e }
        call.resolve(d)
    }

    public func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        guard let call = appleCagri else { return }
        appleCagri = nil
        if let e = error as? ASAuthorizationError, e.code == .canceled {
            call.resolve(["iptal": true])
            return
        }
        call.reject("Apple ile giriş yapılamadı: \(error.localizedDescription)")
    }

    // MARK: - Face ID ile hızlı giriş (Keychain)

    private let servis = "tr.com.akilliykskocu.app.hizli-giris"
    private let hesapAdi = "cihaz-anahtari"

    private func tabanSorgu() -> [String: Any] {
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: servis,
            kSecAttrAccount as String: hesapAdi
        ]
    }

    @objc func biyometriDurum(_ call: CAPPluginCall) {
        let ctx = LAContext()
        var hata: NSError?
        let uygun = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &hata)
        let tur: String
        switch ctx.biometryType {
        case .faceID: tur = "faceID"
        case .touchID: tur = "touchID"
        default: tur = "yok"
        }
        // Kayıt var mı: kullanıcıya Face ID sormadan bak
        var q = tabanSorgu()
        let sessiz = LAContext()
        sessiz.interactionNotAllowed = true
        q[kSecUseAuthenticationContext as String] = sessiz
        let durum = SecItemCopyMatching(q as CFDictionary, nil)
        let kayitli = durum == errSecSuccess || durum == errSecInteractionNotAllowed
        call.resolve(["var": uygun, "tur": tur, "kayitli": kayitli])
    }

    @objc func biyometriKaydet(_ call: CAPPluginCall) {
        guard let deger = call.getString("deger"), let veri = deger.data(using: .utf8) else {
            call.reject("Kaydedilecek değer yok.")
            return
        }
        var hata: Unmanaged<CFError>?
        guard let erisim = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, &hata) else {
            call.reject("Face ID koruması kurulamadı.")
            return
        }
        SecItemDelete(tabanSorgu() as CFDictionary)
        var ek = tabanSorgu()
        ek[kSecAttrAccessControl as String] = erisim
        ek[kSecValueData as String] = veri
        let durum = SecItemAdd(ek as CFDictionary, nil)
        if durum == errSecSuccess { call.resolve() } else { call.reject("Kaydedilemedi (\(durum)).") }
    }

    @objc func biyometriOku(_ call: CAPPluginCall) {
        let neden = call.getString("neden") ?? "Akıllı YKS Koçu'na giriş"
        DispatchQueue.global(qos: .userInitiated).async {
            let ctx = LAContext()
            ctx.localizedReason = neden
            ctx.localizedFallbackTitle = ""
            var q = self.tabanSorgu()
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            q[kSecUseAuthenticationContext as String] = ctx
            var sonuc: AnyObject?
            let durum = SecItemCopyMatching(q as CFDictionary, &sonuc)
            switch durum {
            case errSecSuccess:
                if let v = sonuc as? Data, let s = String(data: v, encoding: .utf8) { call.resolve(["deger": s]) }
                else { call.reject("Kayıt okunamadı.") }
            case errSecUserCanceled, errSecAuthFailed:
                call.resolve(["iptal": true])
            case errSecItemNotFound:
                call.resolve(["yok": true])
            default:
                call.reject("Face ID ile okunamadı (\(durum)).")
            }
        }
    }

    @objc func biyometriSil(_ call: CAPPluginCall) {
        SecItemDelete(tabanSorgu() as CFDictionary)
        call.resolve()
    }

    // MARK: - Ana ekran widget'ları (25.12.2026)
    // Sunucunun verdiği, yalnız widget uçlarını açan anahtar uygulamayla widget'ın ortak anahtarlık grubuna yazılır.
    // Boş anahtar = çıkış: silinir. Her iki durumda widget'lar yenilenir.

    static let widgetGrubu = "TLWD4H9V88.tr.com.akilliykskocu.ortak"

    @objc func widgetAnahtar(_ call: CAPPluginCall) {
        let anahtar = call.getString("anahtar") ?? ""
        let sorgu: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "tr.com.akilliykskocu.widget",
            kSecAttrAccount as String: "anahtar",
            kSecAttrAccessGroup as String: YerelPlugin.widgetGrubu
        ]
        SecItemDelete(sorgu as CFDictionary)
        if !anahtar.isEmpty {
            var ek = sorgu
            ek[kSecValueData as String] = Data(anahtar.utf8)
            ek[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let durum = SecItemAdd(ek as CFDictionary, nil)
            if durum != errSecSuccess { call.reject("Widget anahtarı kaydedilemedi (\(durum))"); return }
        }
        WidgetCenter.shared.reloadAllTimelines()
        call.resolve()
    }

    @objc func widgetYenile(_ call: CAPPluginCall) {
        WidgetCenter.shared.reloadAllTimelines()
        call.resolve()
    }
}

// MARK: - Araçlar (24.12.2026)


/// Sitenin uygulamada düzgün çalışması için yerel araçlar. JS'te `Capacitor.Plugins.Arac`.
///  - dosyaAc: siteden gelen dosyayı (PDF, resim) önizlemede açar; paylaş / Dosyalar'a kaydet oradan.
///  - sayfaPdf: bir sayfayı (ör. slayt) arka planda açıp PDF'e çevirir, önizlemede açar.
///  - yazdir: açık sayfayı iOS yazdırma ekranıyla yazdırır.
///  - ekranYonu: ekranı yatay / dikey çevirir (slaytı büyütmek için).
///  - ekranRenk: durum çubuğu ve alttaki şeridin rengi (sayfaya uysun).
///  - kodOkut: kamerayla karekod okur (kitapçık / yaprak test optiği).
@objc(AracPlugin)
public class AracPlugin: CAPPlugin, CAPBridgedPlugin, QLPreviewControllerDataSource, WKNavigationDelegate {
    public let identifier = "AracPlugin"
    public let jsName = "Arac"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "dosyaAc", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "sayfaPdf", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "yazdir", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "ekranYonu", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "ekranRenk", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "kodOkut", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "sonAdres", returnType: CAPPluginReturnPromise)
    ]

    private var onizlemeURL: URL?
    private var pdfGorunum: WKWebView?
    private var pdfCagri: CAPPluginCall?
    private var pdfAd = "sayfa.pdf"
    private var pdfYatay = true
    private var tarayici: KodTarayici?

    // MARK: Dosya önizleme

    private static func guvenliAd(_ s: String) -> String {
        let t = s.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined(separator: "-")
        return t.isEmpty ? "dosya.pdf" : String(t.prefix(90))
    }

    private static func geciciYaz(_ veri: Data, _ ad: String) throws -> URL {
        let klasor = FileManager.default.temporaryDirectory.appendingPathComponent("paylas", isDirectory: true)
        try? FileManager.default.createDirectory(at: klasor, withIntermediateDirectories: true)
        let url = klasor.appendingPathComponent(guvenliAd(ad))
        try? FileManager.default.removeItem(at: url)
        try veri.write(to: url, options: .atomic)
        return url
    }

    private func onizle(_ url: URL) {
        onizlemeURL = url
        let ql = QLPreviewController()
        ql.dataSource = self
        bridge?.viewController?.present(ql, animated: true)
    }

    public func numberOfPreviewItems(in controller: QLPreviewController) -> Int { onizlemeURL == nil ? 0 : 1 }

    public func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
        return (onizlemeURL ?? URL(fileURLWithPath: "/")) as NSURL
    }

    @objc func dosyaAc(_ call: CAPPluginCall) {
        guard let b64 = call.getString("veri"), let veri = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) else {
            call.reject("Dosya okunamadı"); return
        }
        let ad = call.getString("ad") ?? "dosya.pdf"
        DispatchQueue.main.async {
            do { self.onizle(try Self.geciciYaz(veri, ad)); call.resolve() } catch { call.reject("Dosya kaydedilemedi") }
        }
    }

    // MARK: Sayfayı PDF'e çevir

    @objc func sayfaPdf(_ call: CAPPluginCall) {
        guard let s = call.getString("url"), let url = URL(string: s) else { call.reject("Adres yok"); return }
        pdfAd = call.getString("ad") ?? "sayfa.pdf"
        pdfYatay = call.getBool("yatay") ?? true
        DispatchQueue.main.async {
            self.pdfCagri?.reject("Yeni PDF istendi")
            self.pdfGorunum?.removeFromSuperview()
            let ayar = WKWebViewConfiguration()
            if let depo = self.bridge?.webView?.configuration.websiteDataStore { ayar.websiteDataStore = depo }
            let boy = self.pdfYatay ? CGSize(width: 1123, height: 794) : CGSize(width: 794, height: 1123)
            let wv = WKWebView(frame: CGRect(origin: CGPoint(x: -4000, y: 0), size: boy), configuration: ayar)
            wv.navigationDelegate = self
            self.bridge?.viewController?.view.addSubview(wv)
            self.pdfGorunum = wv
            self.pdfCagri = call
            wv.load(URLRequest(url: url))
        }
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === pdfGorunum else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.pdfUret(webView) }
    }

    public func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === pdfGorunum else { return }
        pdfBitir(hata: "Sayfa açılamadı")
    }

    public func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard webView === pdfGorunum else { return }
        pdfBitir(hata: "Sayfa açılamadı")
    }

    private func pdfUret(_ wv: WKWebView) {
        guard wv === pdfGorunum else { return }
        let sayfa = pdfYatay ? CGRect(x: 0, y: 0, width: 841.8, height: 595.2) : CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        let r = UIPrintPageRenderer()
        r.addPrintFormatter(wv.viewPrintFormatter(), startingAtPageAt: 0)
        r.setValue(NSValue(cgRect: sayfa), forKey: "paperRect")
        r.setValue(NSValue(cgRect: sayfa), forKey: "printableRect")
        let veri = NSMutableData()
        UIGraphicsBeginPDFContextToData(veri, sayfa, nil)
        r.prepare(forDrawingPages: NSRange(location: 0, length: r.numberOfPages))
        for i in 0..<r.numberOfPages {
            UIGraphicsBeginPDFPage()
            r.drawPage(at: i, in: UIGraphicsGetPDFContextBounds())
        }
        UIGraphicsEndPDFContext()
        if r.numberOfPages == 0 || veri.length == 0 { pdfBitir(hata: "PDF oluşturulamadı"); return }
        do {
            let url = try Self.geciciYaz(veri as Data, pdfAd)
            pdfBitir(hata: nil)
            onizle(url)
        } catch { pdfBitir(hata: "PDF kaydedilemedi") }
    }

    private func pdfBitir(hata: String?) {
        if let c = pdfCagri { if let h = hata { c.reject(h) } else { c.resolve() } }
        pdfCagri = nil
        pdfGorunum?.navigationDelegate = nil
        pdfGorunum?.removeFromSuperview()
        pdfGorunum = nil
    }

    // MARK: Yazdır

    @objc func yazdir(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            guard let wv = self.bridge?.webView else { call.reject("Sayfa yok"); return }
            let bilgi = UIPrintInfo(dictionary: nil)
            bilgi.outputType = .general
            bilgi.jobName = call.getString("ad") ?? "Akıllı YKS Koçu"
            let pc = UIPrintInteractionController.shared
            pc.printInfo = bilgi
            pc.printFormatter = wv.viewPrintFormatter()
            pc.present(animated: true) { _, _, _ in call.resolve() }
        }
    }

    // MARK: Ekran yönü ve renkleri

    @objc func ekranYonu(_ call: CAPPluginCall) {
        let yatay = call.getBool("yatay") ?? false
        DispatchQueue.main.async {
            let sahne = self.bridge?.viewController?.view.window?.windowScene
                ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            if let s = sahne {
                s.requestGeometryUpdate(.iOS(interfaceOrientations: yatay ? .landscapeRight : .portrait)) { _ in }
                self.bridge?.viewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
            call.resolve()
        }
    }

    private static func renk(_ s: String?) -> UIColor? {
        guard var h = s?.trimmingCharacters(in: .whitespaces), h.hasPrefix("#") else { return nil }
        h.removeFirst()
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        return UIColor(red: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }

    @objc func ekranRenk(_ call: CAPPluginCall) {
        let ust = Self.renk(call.getString("ust")), alt = Self.renk(call.getString("alt"))
        let koyu = call.getBool("koyu") ?? false
        Task { @MainActor in
            (self.bridge?.viewController as? AnaViewController)?.renkAyarla(ust: ust, alt: alt, koyu: koyu)
            call.resolve()
        }
    }

    // MARK: Son açılan site adresi (çevrimdışı sayfasındaki "Tekrar dene" için)

    @objc func sonAdres(_ call: CAPPluginCall) {
        call.resolve(["adres": UserDefaults.standard.string(forKey: AnaViewController.sonAdresAnahtari) ?? ""])
    }

    // MARK: Karekod

    @objc func kodOkut(_ call: CAPPluginCall) {
        Task { @MainActor in
            guard DataScannerViewController.isSupported else {
                call.reject("Bu telefon karekod okumayı desteklemiyor. Kodu elle yaz.", "desteklenmiyor"); return
            }
            AVCaptureDevice.requestAccess(for: .video) { izin in
                Task { @MainActor in
                    guard izin, DataScannerViewController.isAvailable else {
                        call.reject("Kameraya izin yok. Ayarlar > Akıllı YKS Koçu > Kamera'yı aç.", "izin"); return
                    }
                    guard let vc = self.bridge?.viewController else { call.reject("Ekran yok"); return }
                    let t = KodTarayici { [weak self] kod in
                        if let k = kod { call.resolve(["kod": k]) } else { call.resolve(["iptal": true]) }
                        self?.tarayici = nil
                    }
                    self.tarayici = t
                    t.goster(vc)
                }
            }
        }
    }
}

/// VisionKit karekod tarayıcısı: ilk okunan karekodu döndürür.
@MainActor
final class KodTarayici: NSObject, DataScannerViewControllerDelegate {
    private let bitti: (String?) -> Void
    private var tamam = false
    private weak var gezgin: UINavigationController?

    init(bitti: @escaping (String?) -> Void) { self.bitti = bitti }

    func goster(_ vc: UIViewController) {
        let tara = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true)
        tara.delegate = self
        let cerceve = KareCerceve()
        cerceve.translatesAutoresizingMaskIntoConstraints = false
        tara.overlayContainerView.addSubview(cerceve)
        NSLayoutConstraint.activate([
            cerceve.topAnchor.constraint(equalTo: tara.overlayContainerView.topAnchor),
            cerceve.bottomAnchor.constraint(equalTo: tara.overlayContainerView.bottomAnchor),
            cerceve.leadingAnchor.constraint(equalTo: tara.overlayContainerView.leadingAnchor),
            cerceve.trailingAnchor.constraint(equalTo: tara.overlayContainerView.trailingAnchor)
        ])
        cerceve.degisti = { [weak tara] kare in tara?.regionOfInterest = kare }
        tara.navigationItem.title = "Karekodu okut"
        tara.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
            self?.kapat(nil)
        })
        let nav = UINavigationController(rootViewController: tara)
        nav.modalPresentationStyle = .fullScreen
        gezgin = nav
        vc.present(nav, animated: true) { try? tara.startScanning() }
    }

    private func kapat(_ kod: String?) {
        if tamam { return }
        tamam = true
        let b = bitti
        if let n = gezgin { n.dismiss(animated: true) { b(kod) } } else { b(kod) }
    }

    func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
        for oge in addedItems {
            if case .barcode(let b) = oge, let s = b.payloadStringValue, !s.isEmpty {
                dataScanner.stopScanning()
                kapat(s)
                return
            }
        }
    }

    func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
        kapat(nil)
    }
}


/// Karekod tarayıcısının üstündeki çerçeve: ortada kare bir pencere, köşe işaretleri, altında ipucu.
/// Karekod yalnız bu karenin içinde aranır (regionOfInterest).
final class KareCerceve: UIView {
    var degisti: ((CGRect) -> Void)?
    private let golge = CAShapeLayer()
    private let koseler = CAShapeLayer()
    private let ipucu = UILabel()
    private var sonKare = CGRect.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        golge.fillRule = .evenOdd
        golge.fillColor = UIColor.black.withAlphaComponent(0.55).cgColor
        layer.addSublayer(golge)
        koseler.strokeColor = UIColor.white.cgColor
        koseler.fillColor = UIColor.clear.cgColor
        koseler.lineWidth = 5
        koseler.lineCap = .round
        layer.addSublayer(koseler)
        ipucu.text = "Kitapçığın son sayfasındaki karekodu\nçerçevenin içine getir"
        ipucu.numberOfLines = 2
        ipucu.textAlignment = .center
        ipucu.textColor = .white
        ipucu.font = .systemFont(ofSize: 16, weight: .semibold)
        addSubview(ipucu)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) yok") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let k = min(bounds.width, bounds.height) * 0.68
        let kare = CGRect(x: (bounds.width - k) / 2, y: (bounds.height - k) / 2 - 30, width: k, height: k)
        let yol = UIBezierPath(rect: bounds)
        yol.append(UIBezierPath(roundedRect: kare, cornerRadius: 22))
        golge.frame = bounds
        golge.path = yol.cgPath

        let u: CGFloat = 36, r: CGFloat = 22
        let ky = UIBezierPath()
        let (x0, y0, x1, y1) = (kare.minX, kare.minY, kare.maxX, kare.maxY)
        ky.move(to: CGPoint(x: x0, y: y0 + u)); ky.addLine(to: CGPoint(x: x0, y: y0 + r))
        ky.addQuadCurve(to: CGPoint(x: x0 + r, y: y0), controlPoint: CGPoint(x: x0, y: y0)); ky.addLine(to: CGPoint(x: x0 + u, y: y0))
        ky.move(to: CGPoint(x: x1 - u, y: y0)); ky.addLine(to: CGPoint(x: x1 - r, y: y0))
        ky.addQuadCurve(to: CGPoint(x: x1, y: y0 + r), controlPoint: CGPoint(x: x1, y: y0)); ky.addLine(to: CGPoint(x: x1, y: y0 + u))
        ky.move(to: CGPoint(x: x1, y: y1 - u)); ky.addLine(to: CGPoint(x: x1, y: y1 - r))
        ky.addQuadCurve(to: CGPoint(x: x1 - r, y: y1), controlPoint: CGPoint(x: x1, y: y1)); ky.addLine(to: CGPoint(x: x1 - u, y: y1))
        ky.move(to: CGPoint(x: x0 + u, y: y1)); ky.addLine(to: CGPoint(x: x0 + r, y: y1))
        ky.addQuadCurve(to: CGPoint(x: x0, y: y1 - r), controlPoint: CGPoint(x: x0, y: y1)); ky.addLine(to: CGPoint(x: x0, y: y1 - u))
        koseler.frame = bounds
        koseler.path = ky.cgPath

        ipucu.frame = CGRect(x: 20, y: kare.maxY + 24, width: bounds.width - 40, height: 48)
        if kare != sonKare { sonKare = kare; degisti?(kare) }
    }
}
