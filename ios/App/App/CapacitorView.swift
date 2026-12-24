import SwiftUI
import Capacitor
import WebKit

public struct CapacitorView: UIViewControllerRepresentable {
    public func makeUIViewController(context: Context) -> CAPBridgeViewController {
        AnaViewController()
    }

    public func updateUIViewController(_ vc: CAPBridgeViewController, context: Context) {}
}

/// Uygulamaya özel yerel eklentileri (YerelEklenti.swift) köprüye bağlar ve:
///  - web görünümünü güvenli alana yerleştirir (sayfa durum çubuğunun ve ev çubuğunun altına girmez;
///    o iki şeridin rengi sayfadan gelir: Arac.ekranRenk),
///  - site ilk yüklenene kadar açılış ekranını (maskot + dönen çark) gösterir,
///  - sonraki sayfa geçişlerinde üstte ince bir yükleme çubuğu gösterir,
///  - kenardan kaydırınca bir önceki sayfaya döner,
///  - sitede en son açılan adresi saklar (bağlantı kopunca "Tekrar dene" oraya döner).
class AnaViewController: CAPBridgeViewController {
    static let sonAdresAnahtari = "uyg_son_adres"
    /// widget bağlantıları için açık olan görünüm
    static weak var son: AnaViewController?

    let ustBant = UIView()
    let altBant = UIView()
    private let acilis = UIView()
    private let cark = UIActivityIndicatorView(style: .large)
    private let cubuk = UIProgressView(progressViewStyle: .bar)
    private var gozlemler: [NSKeyValueObservation] = []
    private var acilisBitti = false

    override open func capacitorDidLoad() {
        AnaViewController.son = self
        bridge?.registerPluginInstance(YerelPlugin())
        bridge?.registerPluginInstance(AracPlugin())
        guard let wv = webView else { return }

        let lacivert = UIColor(red: 27 / 255, green: 24 / 255, blue: 72 / 255, alpha: 1)
        let kap = UIView()
        kap.backgroundColor = lacivert
        for b in [ustBant, altBant] {
            b.backgroundColor = lacivert
            b.translatesAutoresizingMaskIntoConstraints = false
            kap.addSubview(b)
        }
        wv.translatesAutoresizingMaskIntoConstraints = false
        kap.addSubview(wv)

        cubuk.translatesAutoresizingMaskIntoConstraints = false
        cubuk.progressTintColor = UIColor(red: 39 / 255, green: 70 / 255, blue: 166 / 255, alpha: 1)
        cubuk.trackTintColor = .clear
        cubuk.alpha = 0
        kap.addSubview(cubuk)

        // Açılış katmanı: açılış ekranıyla aynı görsel, altında dönen çark
        acilis.backgroundColor = lacivert
        acilis.translatesAutoresizingMaskIntoConstraints = false
        let resim = UIImageView(image: UIImage(named: "Splash"))
        resim.contentMode = .scaleAspectFill
        resim.clipsToBounds = true
        resim.translatesAutoresizingMaskIntoConstraints = false
        acilis.addSubview(resim)
        cark.color = .white
        cark.translatesAutoresizingMaskIntoConstraints = false
        cark.startAnimating()
        acilis.addSubview(cark)
        kap.addSubview(acilis)

        view = kap

        let g = kap.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            wv.topAnchor.constraint(equalTo: g.topAnchor),
            wv.bottomAnchor.constraint(equalTo: g.bottomAnchor),
            wv.leadingAnchor.constraint(equalTo: kap.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: kap.trailingAnchor),
            ustBant.topAnchor.constraint(equalTo: kap.topAnchor),
            ustBant.bottomAnchor.constraint(equalTo: g.topAnchor),
            ustBant.leadingAnchor.constraint(equalTo: kap.leadingAnchor),
            ustBant.trailingAnchor.constraint(equalTo: kap.trailingAnchor),
            altBant.topAnchor.constraint(equalTo: g.bottomAnchor),
            altBant.bottomAnchor.constraint(equalTo: kap.bottomAnchor),
            altBant.leadingAnchor.constraint(equalTo: kap.leadingAnchor),
            altBant.trailingAnchor.constraint(equalTo: kap.trailingAnchor),
            cubuk.topAnchor.constraint(equalTo: g.topAnchor),
            cubuk.leadingAnchor.constraint(equalTo: kap.leadingAnchor),
            cubuk.trailingAnchor.constraint(equalTo: kap.trailingAnchor),
            cubuk.heightAnchor.constraint(equalToConstant: 3),
            acilis.topAnchor.constraint(equalTo: kap.topAnchor),
            acilis.bottomAnchor.constraint(equalTo: kap.bottomAnchor),
            acilis.leadingAnchor.constraint(equalTo: kap.leadingAnchor),
            acilis.trailingAnchor.constraint(equalTo: kap.trailingAnchor),
            resim.topAnchor.constraint(equalTo: acilis.topAnchor),
            resim.bottomAnchor.constraint(equalTo: acilis.bottomAnchor),
            resim.leadingAnchor.constraint(equalTo: acilis.leadingAnchor),
            resim.trailingAnchor.constraint(equalTo: acilis.trailingAnchor),
            cark.centerXAnchor.constraint(equalTo: acilis.centerXAnchor),
            cark.bottomAnchor.constraint(equalTo: g.bottomAnchor, constant: -64)
        ])

        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.scrollView.bounces = false
        wv.allowsLinkPreview = false
        wv.allowsBackForwardNavigationGestures = true

        gozlemler.append(wv.observe(\.estimatedProgress, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.durumGuncelle() }
        })
        gozlemler.append(wv.observe(\.isLoading, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.durumGuncelle() }
        })
        gozlemler.append(wv.observe(\.url, options: [.new]) { w, _ in
            if let u = w.url, let h = u.host, h.hasSuffix("akilliykskocu.com.tr") {
                UserDefaults.standard.set(u.absoluteString, forKey: AnaViewController.sonAdresAnahtari)
            }
        })
        // Çok yavaş bağlantıda açılış ekranında takılı kalınmasın
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in self?.acilisiKapat() }
    }

    private func durumGuncelle() {
        guard let wv = webView else { return }
        let p = Float(wv.estimatedProgress)
        if !acilisBitti {
            if (!wv.isLoading && wv.url != nil) || p >= 0.9 { acilisiKapat() }
            return
        }
        if wv.isLoading && p < 1 {
            if cubuk.alpha == 0 { cubuk.setProgress(0.05, animated: false) }
            cubuk.alpha = 1
            cubuk.setProgress(max(p, 0.05), animated: true)
        } else if cubuk.alpha > 0 {
            cubuk.setProgress(1, animated: true)
            UIView.animate(withDuration: 0.25, delay: 0.15, options: []) { self.cubuk.alpha = 0 }
        }
    }

    private func acilisiKapat() {
        if acilisBitti { return }
        acilisBitti = true
        UIView.animate(withDuration: 0.3, animations: { self.acilis.alpha = 0 }) { _ in
            self.cark.stopAnimating()
            self.acilis.removeFromSuperview()
        }
    }

    /// Şerit renkleri; koyu = şeritler koyu renkli, durum çubuğu yazısı beyaz.
    func renkAyarla(ust: UIColor?, alt: UIColor?, koyu: Bool) {
        if let u = ust { ustBant.backgroundColor = u }
        if let a = alt { altBant.backgroundColor = a }
        statusBarStyle = koyu ? .lightContent : .darkContent
        setNeedsStatusBarAppearanceUpdate()
    }
}
