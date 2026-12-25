// Hesaba bağlı widget'lar (25.12.2026): bugünün görevleri (işaretlenebilir), başarı halkaları, bugün.
// Veri sunucudan gelir (/api/beta/widget). Anahtarı uygulama yazar: uygulamayla ortak anahtarlık grubu.
// Son gelen veri widget'ın kendi önbelleğinde tutulur: internet yokken de son hali görünür.
import WidgetKit
import SwiftUI
import AppIntents
import Security

// MARK: - Veri

struct WBugun: Codable { var soru: Int; var dogru: Int; var yanlis: Int; var oran: Int?; var konu: Int }
struct WHalka: Codable, Hashable { var id: String?; var ad: String; var ders: String; var skor: Int }
struct WGorev: Codable, Hashable { var id: String; var metin: String; var tur: String; var ders: String; var url: String?; var bitti: Bool }
struct WVeri: Codable {
    var tarih: String; var kaynak: String?; var ad: String?
    var yksGun: Int; var ortalama: Int?; var olculen: Int; var seri: Int
    var bugun: WBugun; var halkalar: [WHalka]; var gorevler: [WGorev]
}

enum Ortak {
    static let grup = "TLWD4H9V88.tr.com.akilliykskocu.ortak"
    static let site = "https://akilliykskocu.com.tr"
    static let onbellekAnahtari = "widget-veri"

    static func anahtar() -> String? {
        let sorgu: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "tr.com.akilliykskocu.widget",
            kSecAttrAccount as String: "anahtar",
            kSecAttrAccessGroup as String: grup,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var sonuc: AnyObject?
        guard SecItemCopyMatching(sorgu as CFDictionary, &sonuc) == errSecSuccess, let d = sonuc as? Data else { return nil }
        let s = String(decoding: d, as: UTF8.self)
        return s.isEmpty ? nil : s
    }

    static func onbellek() -> WVeri? {
        guard let d = UserDefaults.standard.data(forKey: onbellekAnahtari) else { return nil }
        return try? JSONDecoder().decode(WVeri.self, from: d)
    }
    static func onbellegeYaz(_ v: WVeri) {
        if let d = try? JSONEncoder().encode(v) { UserDefaults.standard.set(d, forKey: onbellekAnahtari) }
    }

    enum Durum { case veri(WVeri), girisYok }

    /// Sunucudan taze veri; olmazsa önbellek.
    static func getir() async -> Durum {
        guard let a = anahtar() else { return .girisYok }
        var istek = URLRequest(url: URL(string: site + "/api/beta/widget")!)
        istek.setValue("Bearer " + a, forHTTPHeaderField: "Authorization")
        istek.timeoutInterval = 12
        do {
            let (d, r) = try await URLSession.shared.data(for: istek)
            if let h = r as? HTTPURLResponse, h.statusCode == 401 || h.statusCode == 403 { return .girisYok }
            let v = try JSONDecoder().decode(WVeri.self, from: d)
            onbellegeYaz(v)
            return .veri(v)
        } catch {
            if let v = onbellek() { return .veri(v) }
            return .girisYok
        }
    }

    /// Görevi işaretle / işareti kaldır: önce önbellekte (widget hemen güncellensin), sonra sunucuda.
    static func gorevDegistir(_ id: String) async {
        var v = onbellek()
        if let i = v?.gorevler.firstIndex(where: { $0.id == id }) { v!.gorevler[i].bitti.toggle(); onbellegeYaz(v!) }
        guard let a = anahtar(), let son = v else { return }
        let bitti = son.gorevler.filter { $0.bitti }.map { $0.id }
        var istek = URLRequest(url: URL(string: site + "/api/hesap/gorev-durum")!)
        istek.httpMethod = "POST"
        istek.setValue("Bearer " + a, forHTTPHeaderField: "Authorization")
        istek.setValue("application/json", forHTTPHeaderField: "Content-Type")
        istek.httpBody = try? JSONSerialization.data(withJSONObject: ["bitti": bitti])
        istek.timeoutInterval = 12
        _ = try? await URLSession.shared.data(for: istek)
    }

    static func baglanti(_ yol: String?) -> URL {
        var c = URLComponents(); c.scheme = "akilliykskocu"; c.host = "ac"
        c.queryItems = [URLQueryItem(name: "yol", value: yol ?? "/index.html")]
        return c.url ?? URL(string: "akilliykskocu://ac")!
    }
}

// MARK: - Görevi işaretle (etkileşimli widget, iOS 17)

struct GorevIsaretle: AppIntent {
    static var title: LocalizedStringResource = "Görevi işaretle"
    static var isDiscoverable: Bool = false
    @Parameter(title: "Görev") var gorevId: String
    init() {}
    init(gorevId: String) { self.gorevId = gorevId }
    func perform() async throws -> some IntentResult {
        await Ortak.gorevDegistir(gorevId)
        return .result()
    }
}

// MARK: - Zaman çizelgesi

struct HesapGiris: TimelineEntry {
    let date: Date
    let durum: Ortak.Durum
    var tema: WTema = .site
}

struct HesapSaglayici: TimelineProvider {
    static let ornek = WVeri(tarih: "", kaynak: "program", ad: "Elif", yksGun: 176, ortalama: 68, olculen: 11, seri: 4,
        bugun: WBugun(soru: 42, dogru: 30, yanlis: 12, oran: 71, konu: 2),
        halkalar: [WHalka(id: nil, ad: "Temel Kavramlar", ders: "TYT Matematik", skor: 81), WHalka(id: nil, ad: "Sözcükte Anlam", ders: "TYT Türkçe", skor: 62),
                   WHalka(id: nil, ad: "Kimya Bilimi", ders: "TYT Kimya", skor: 44), WHalka(id: nil, ad: "Problemler", ders: "TYT Matematik", skor: 73)],
        gorevler: [WGorev(id: "1", metin: "Matematik · Temel Kavramlar (konu + 62 soru)", tur: "konu", ders: "Matematik", url: nil, bitti: true),
                   WGorev(id: "2", metin: "Türkçe · Sözcükte Anlam (konu + 90 soru)", tur: "konu", ders: "Türkçe", url: nil, bitti: false),
                   WGorev(id: "3", metin: "Kimya · Kimya Bilimi (konu + 61 soru)", tur: "konu", ders: "Kimya", url: nil, bitti: false)])
    func placeholder(in context: Context) -> HesapGiris { HesapGiris(date: Date(), durum: .veri(Self.ornek)) }
    func getSnapshot(in context: Context, completion: @escaping (HesapGiris) -> Void) {
        if context.isPreview { completion(placeholder(in: context)); return }
        Task { completion(HesapGiris(date: Date(), durum: await Ortak.getir())) }
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<HesapGiris>) -> Void) {
        Task {
            let d = await Ortak.getir()
            let simdi = Date()
            let gece = Takvim.tr.date(byAdding: .day, value: 1, to: Takvim.tr.startOfDay(for: simdi)) ?? simdi.addingTimeInterval(86400)
            let sonra = min(simdi.addingTimeInterval(30 * 60), gece.addingTimeInterval(60))
            completion(Timeline(entries: [HesapGiris(date: simdi, durum: d)], policy: .after(sonra)))
        }
    }
}

// MARK: - Görünüm parçaları

enum Renk {
    static let lacivert = Color(red: 27 / 255, green: 42 / 255, blue: 74 / 255)
    static let mavi = Color(red: 39 / 255, green: 70 / 255, blue: 166 / 255)
    static func bant(_ y: Int?) -> Color {
        guard let y else { return Color(red: 0.81, green: 0.84, blue: 0.89) }
        if y >= 75 { return Color(red: 15 / 255, green: 157 / 255, blue: 110 / 255) }
        if y >= 50 { return Color(red: 217 / 255, green: 119 / 255, blue: 6 / 255) }
        return Color(red: 220 / 255, green: 38 / 255, blue: 38 / 255)
    }
}

/// "Matematik · Temel Kavramlar — 1. Bölüm (konu + 62 soru)" → ("Temel Kavramlar — 1. Bölüm", "Matematik · 62 soru")
func gorevParcala(_ g: WGorev) -> (String, String) {
    var m = g.metin
    var ek = ""
    if let a = m.range(of: " ("), m.hasSuffix(")") {
        ek = String(m[a.upperBound..<m.index(before: m.endIndex)])
        m = String(m[..<a.lowerBound])
    }
    var ders = g.ders
    if let b = m.range(of: " · ") { ders = String(m[..<b.lowerBound]); m = String(m[b.upperBound...]) }
    let soru = ek.components(separatedBy: " ").first(where: { Int($0) != nil }).map { "\($0) soru" } ?? ek
    return (m, [ders, soru].filter { !$0.isEmpty }.joined(separator: " · "))
}


struct GirisYok: View {
    var tema: WTema = .site
    @Environment(\.colorScheme) var cs
    var body: some View {
        let p = tema.palet(cs)
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "person.crop.circle.badge.questionmark").font(.title2).foregroundStyle(tema == .site ? p.vurgu : p.yazi)
            Text("Giriş yap").font(tema.baslik(16)).foregroundStyle(p.yazi)
            Text("Akıllı YKS Koçu uygulamasını açıp hesabına gir; bu kutu dolsun.").font(tema.govde(11)).foregroundStyle(p.soluk)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(Ortak.baglanti("/giris.html"))
    }
}

// MARK: - 1) Bugünün görevleri

struct SatirZemin: ViewModifier {
    let tema: WTema
    let bitti: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if tema == .kagit { content.kagitSerit(katli: bitti) } else { content }
    }
}

struct GorevSatiri: View {
    let g: WGorev
    var tema: WTema = .site
    var altGoster = true
    var sira = 0
    @Environment(\.colorScheme) var cs
    var body: some View {
        let parca = gorevParcala(g)
        let p = tema.palet(cs)
        let yazi = tema == .kagit ? Kagit.murekkep : p.yazi
        let soluk = tema == .kagit ? Kagit.murekkep.opacity(0.6) : p.soluk
        HStack(spacing: 10) {
            Button(intent: GorevIsaretle(gorevId: g.id)) {
                TemaKutu(tema: tema, bitti: g.bitti, boy: 20, tohum: sira + 1)
            }
            .buttonStyle(.plain)
            Link(destination: Ortak.baglanti(g.url ?? "/programim.html")) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(parca.0).font(tema.baslik(13)).lineLimit(1)
                        .strikethrough(g.bitti, color: soluk).foregroundStyle(g.bitti ? soluk : yazi)
                    if altGoster && !parca.1.isEmpty { Text(parca.1).font(tema.govde(10.5)).foregroundStyle(soluk).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(SatirZemin(tema: tema, bitti: g.bitti))
            }
        }
        .rotationEffect(.degrees(tema == .fotokopi ? (sira % 2 == 0 ? -0.7 : 0.5) : 0))
    }
}

struct GorevListesi: View {
    let v: WVeri
    let tema: WTema
    let buyuk: Bool
    @Environment(\.colorScheme) var cs
    var body: some View {
        let p = tema.palet(cs)
        let yap = v.gorevler.filter { $0.bitti }.count, top = v.gorevler.count
        let sinir = buyuk ? 7 : 3
        let cubuk = top > 0 && (buyuk || tema != .kagit)
        VStack(alignment: .leading, spacing: buyuk ? 9 : (tema == .kagit ? 6 : 7)) {
            HStack(alignment: .center) {
                TemaBaslik(tema: tema, metin: "Bugün", boy: 17)
                Spacer()
                if top > 0 { TemaRozet(tema: tema, metin: "\(yap)/\(top)") }
            }
            if cubuk { TemaCubuk(tema: tema, oran: CGFloat(yap) / CGFloat(max(top, 1)), tamam: yap == top, yukseklik: tema == .site ? 5 : 6) }
            if v.gorevler.isEmpty {
                Text("Bugün için görev yok. Programını oluşturunca burada görünür.").font(tema.govde(12)).foregroundStyle(p.soluk)
            } else if v.gorevler.count == 1 && v.gorevler[0].tur == "tatil" {
                Text(v.gorevler[0].metin).font(tema.govde(13)).foregroundStyle(p.soluk)
            } else {
                // önce bitmeyenler, sonra bitenler
                let sirali = v.gorevler.filter { !$0.bitti } + v.gorevler.filter { $0.bitti }
                ForEach(Array(sirali.prefix(sinir).enumerated()), id: \.element) { i, g in
                    GorevSatiri(g: g, tema: tema, altGoster: buyuk || tema != .kagit, sira: i)
                }
                if sirali.count > sinir {
                    Link(destination: Ortak.baglanti("/programim.html")) { Text("+\(sirali.count - sinir) görev daha").font(tema.govde(10)).foregroundStyle(p.soluk) }
                }
            }
            Spacer(minLength: 0)
        }
    }
}

struct GorevlerGorunum: View {
    @Environment(\.widgetFamily) var aile
    let giris: HesapGiris
    var body: some View {
        switch giris.durum {
        case .girisYok:
            if aile == .accessoryCircular || aile == .accessoryRectangular { Text("Giriş yap").font(.caption) } else { GirisYok(tema: giris.tema) }
        case .veri(let v):
            let yap = v.gorevler.filter { $0.bitti }.count, top = v.gorevler.count
            switch aile {
            case .accessoryCircular:
                Gauge(value: Double(yap), in: 0...Double(max(top, 1))) { Text("görev") } currentValueLabel: { Text("\(yap)/\(top)") }
                    .gaugeStyle(.accessoryCircularCapacity)
                    .widgetURL(Ortak.baglanti("/programim.html"))
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text("Bugün \(yap)/\(top) görev").font(.system(size: 14, weight: .semibold))
                    if let s = v.gorevler.first(where: { !$0.bitti }) { Text(gorevParcala(s).0).font(.system(size: 12)).lineLimit(2) }
                    else if top > 0 { Text("Hepsi bitti").font(.system(size: 12)) }
                }
                .widgetURL(Ortak.baglanti("/programim.html"))
            default:
                GorevListesi(v: v, tema: giris.tema, buyuk: aile == .systemLarge)
            }
        }
    }
}

struct GorevlerWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Gorevler", intent: TemaSecimi.self, provider: TemaliSaglayici()) { g in
            GorevlerGorunum(giris: g).containerBackground(for: .widget) { TemaZemin(tema: g.tema, tur: .gorevler) }
        }
        .configurationDisplayName("Bugünün görevleri")
        .description("Programındaki bugünün görevleri. Dokunarak işaretle. Temasını düzenleyerek seç.")
        .supportedFamilies([.systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular])
    }
}

// MARK: - 2) Başarı halkaları

struct HalkaKucuk: View {
    let v: WVeri
    let tema: WTema
    @Environment(\.colorScheme) var cs
    var body: some View {
        let p = tema.palet(cs)
        VStack(spacing: 8) {
            TemaHalka(tema: tema, skor: v.ortalama, kalin: 11, yazi: 24).frame(width: 92, height: 92)
            VStack(spacing: 0) {
                Text("Başarı ortalaman").font(tema.baslik(12)).foregroundStyle(p.yazi)
                Text(v.olculen > 0 ? "\(v.olculen) konu ölçüldü" : "Henüz ölçülmedi").font(tema.govde(10.5)).foregroundStyle(p.soluk)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(Ortak.baglanti("/karne.html"))
    }
}

struct HalkaIzgarasi: View {
    let v: WVeri
    let tema: WTema
    let buyuk: Bool
    @Environment(\.colorScheme) var cs
    var body: some View {
        let p = tema.palet(cs)
        let n = buyuk ? 6 : 4
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                TemaBaslik(tema: tema, metin: "Başarı halkaların", boy: 15)
                Spacer()
                if let o = v.ortalama { TemaRozet(tema: tema, metin: "ort. %\(o)") }
            }
            if v.halkalar.isEmpty {
                Text("Her konuda 5 soru çözdükçe halkaların burada dolar.").font(tema.govde(12)).foregroundStyle(p.soluk)
                Spacer(minLength: 0)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: buyuk ? 3 : 4), spacing: 10) {
                    ForEach(v.halkalar.prefix(n), id: \.self) { h in
                        Link(destination: Ortak.baglanti(h.id.map { "/konu.html?id=" + $0 } ?? "/karne.html")) {
                            VStack(spacing: 4) {
                                TemaHalka(tema: tema, skor: h.skor, kalin: buyuk ? 8 : 6, yazi: buyuk ? 15 : 12)
                                    .frame(width: buyuk ? 68 : 50, height: buyuk ? 68 : 50)
                                Text(h.ad).font(tema.govde(10)).foregroundStyle(p.yazi).lineLimit(2).multilineTextAlignment(.center)
                                    .frame(height: 26, alignment: .top)
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

struct HalkalarGorunum: View {
    @Environment(\.widgetFamily) var aile
    let giris: HesapGiris
    var body: some View {
        switch giris.durum {
        case .girisYok:
            if aile == .accessoryCircular { Text("—") } else { GirisYok(tema: giris.tema) }
        case .veri(let v):
            switch aile {
            case .accessoryCircular:
                Gauge(value: Double(v.ortalama ?? 0), in: 0...100) { Text("başarı") } currentValueLabel: { Text(v.ortalama.map { "%\($0)" } ?? "–") }
                    .gaugeStyle(.accessoryCircular)
                    .widgetURL(Ortak.baglanti("/karne.html"))
            case .systemSmall:
                HalkaKucuk(v: v, tema: giris.tema)
            default:
                HalkaIzgarasi(v: v, tema: giris.tema, buyuk: aile == .systemLarge)
            }
        }
    }
}

struct HalkalarWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Halkalar", intent: TemaSecimi.self, provider: TemaliSaglayici()) { g in
            HalkalarGorunum(giris: g).containerBackground(for: .widget) { TemaZemin(tema: g.tema, tur: .halkalar) }
        }
        .configurationDisplayName("Başarı halkaları")
        .description("Başarı ortalaman ve en son çalıştığın konuların halkaları. Temasını düzenleyerek seç.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular])
    }
}

// MARK: - 3) Bugün: soru, doğru, seri

struct BugunKucuk: View {
    let v: WVeri
    let tema: WTema
    @Environment(\.colorScheme) var cs
    var body: some View {
        let p = tema.palet(cs)
        let oranRengi = tema == .site ? Renk.bant(v.bugun.oran) : p.yazi
        let konuRengi = tema == .site ? p.vurgu : p.yazi
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .center) {
                TemaBaslik(tema: tema, metin: "Bugün", boy: 15)
                Spacer()
                if v.seri > 0 { TemaRozet(tema: tema, metin: "\(v.seri) gün", turuncu: true) }
            }
            Spacer(minLength: 0)
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text("\(v.bugun.soru)").font(tema.baslik(38)).foregroundStyle(p.yazi).minimumScaleFactor(0.6).lineLimit(1)
                    .scaleEffect(x: tema.genis, y: 1, anchor: .leading)
                    .padding(.trailing, tema == .fotokopi ? CGFloat(String(v.bugun.soru).count) * 9 : 0)
                Text("soru").font(tema.govde(13)).foregroundStyle(p.soluk)
            }
            HStack(spacing: 10) {
                Text(v.bugun.oran.map { "%\($0) doğru" } ?? "– doğru").foregroundStyle(oranRengi)
                Text("\(v.bugun.konu) konu").foregroundStyle(konuRengi)
            }
            .font(tema.baslik(11.5))
            Text("YKS'ye \(v.yksGun) gün").font(tema.govde(10.5)).foregroundStyle(p.soluk)
        }
        .widgetURL(Ortak.baglanti("/index.html"))
    }
}

struct BugunGorunum: View {
    @Environment(\.widgetFamily) var aile
    let giris: HesapGiris
    var body: some View {
        switch giris.durum {
        case .girisYok:
            if aile == .accessoryRectangular { Text("Giriş yap") } else { GirisYok(tema: giris.tema) }
        case .veri(let v):
            switch aile {
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text("Bugün \(v.bugun.soru) soru").font(.system(size: 14, weight: .semibold))
                    Text(v.bugun.oran.map { "%\($0) doğru" } ?? "Henüz soru yok").font(.system(size: 12))
                    if v.seri > 0 { Text("\(v.seri) gün seri").font(.system(size: 12)) }
                }
                .widgetURL(Ortak.baglanti("/index.html"))
            default:
                BugunKucuk(v: v, tema: giris.tema)
            }
        }
    }
}

struct BugunWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Bugun", intent: TemaSecimi.self, provider: TemaliSaglayici()) { g in
            BugunGorunum(giris: g).containerBackground(for: .widget) { TemaZemin(tema: g.tema, tur: .bugun) }
        }
        .configurationDisplayName("Bugün")
        .description("Bugün kaç soru çözdün, doğru oranın ve serin. Temasını düzenleyerek seç.")
        .supportedFamilies([.systemSmall, .accessoryRectangular])
    }
}
