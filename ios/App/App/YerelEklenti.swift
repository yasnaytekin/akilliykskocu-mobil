import Foundation
import UIKit
import Capacitor
import StoreKit
import AuthenticationServices
import LocalAuthentication
import Security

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
        CAPPluginMethod(name: "biyometriSil", returnType: CAPPluginReturnPromise)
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
}
