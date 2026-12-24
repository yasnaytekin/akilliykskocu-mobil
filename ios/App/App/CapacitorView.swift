import SwiftUI
import Capacitor
import WebKit

public struct CapacitorView: UIViewControllerRepresentable {
    public func makeUIViewController(context: Context) -> CAPBridgeViewController {
        AnaViewController()
    }

    public func updateUIViewController(_ vc: CAPBridgeViewController, context: Context) {}
}

/// Uygulamaya özel yerel eklentiyi (YerelEklenti.swift) köprüye bağlar ve
/// web görünümünü güvenli alana yerleştirir: sayfa durum çubuğunun ve alttaki
/// ev çubuğunun altına girmez. O iki şeridin rengi sayfadan gelir (ekranRenk).
class AnaViewController: CAPBridgeViewController {
    let ustBant = UIView()
    let altBant = UIView()

    override open func capacitorDidLoad() {
        bridge?.registerPluginInstance(YerelPlugin())
        bridge?.registerPluginInstance(AracPlugin())
        guard let wv = webView else { return }

        let kap = UIView()
        kap.backgroundColor = .systemBackground
        for b in [ustBant, altBant] {
            b.backgroundColor = .systemBackground
            b.translatesAutoresizingMaskIntoConstraints = false
            kap.addSubview(b)
        }
        wv.translatesAutoresizingMaskIntoConstraints = false
        kap.addSubview(wv)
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
            altBant.trailingAnchor.constraint(equalTo: kap.trailingAnchor)
        ])

        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.scrollView.bounces = false
        wv.allowsLinkPreview = false
    }

    /// Şerit renkleri; koyu = şeritler koyu renkli, durum çubuğu yazısı beyaz.
    func renkAyarla(ust: UIColor?, alt: UIColor?, koyu: Bool) {
        if let u = ust { ustBant.backgroundColor = u; view.backgroundColor = u }
        if let a = alt { altBant.backgroundColor = a }
        statusBarStyle = koyu ? .lightContent : .darkContent
        setNeedsStatusBarAppearanceUpdate()
    }
}
