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

struct Halka: View {
    let skor: Int?
    var kalin: CGFloat = 6
    var yaziBoyu: CGFloat = 13
    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.1), lineWidth: kalin)
            if let s = skor {
                Circle().trim(from: 0, to: CGFloat(s) / 100)
                    .stroke(Renk.bant(s), style: StrokeStyle(lineWidth: kalin, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            Text(skor.map { "%\($0)" } ?? "–").font(.system(size: yaziBoyu, weight: .bold, design: .rounded)).minimumScaleFactor(0.6)
        }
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
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "person.crop.circle.badge.questionmark").font(.title2).foregroundStyle(Renk.mavi)
            Text("Giriş yap").font(.headline)
            Text("Akıllı YKS Koçu uygulamasını açıp hesabına gir; bu kutu dolsun.").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(Ortak.baglanti("/giris.html"))
    }
}

// MARK: - 1) Bugünün görevleri

struct GorevSatiri: View {
    let g: WGorev
    var body: some View {
        let parca = gorevParcala(g)
        let baslik = parca.0, alt = parca.1
        HStack(spacing: 10) {
            Button(intent: GorevIsaretle(gorevId: g.id)) {
                Image(systemName: g.bitti ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(g.bitti ? Renk.bant(100) : Color.secondary)
            }
            .buttonStyle(.plain)
            Link(destination: Ortak.baglanti(g.url ?? "/programim.html")) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(baslik).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        .strikethrough(g.bitti, color: .secondary).foregroundStyle(g.bitti ? Color.secondary : Color.primary)
                    if !alt.isEmpty { Text(alt).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct GorevlerGorunum: View {
    @Environment(\.widgetFamily) var aile
    let giris: HesapGiris
    var body: some View {
        switch giris.durum {
        case .girisYok:
            if aile == .accessoryCircular || aile == .accessoryRectangular { Text("Giriş yap").font(.caption) } else { GirisYok() }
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
                let sinir = aile == .systemLarge ? 7 : 3
                VStack(alignment: .leading, spacing: aile == .systemLarge ? 9 : 7) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Bugün").font(.system(size: 17, weight: .bold)).foregroundStyle(Renk.lacivert)
                        Spacer()
                        Text(top == 0 ? "" : "\(yap)/\(top)").font(.system(size: 15, weight: .bold, design: .rounded)).foregroundStyle(yap == top && top > 0 ? Renk.bant(100) : Renk.mavi)
                    }
                    if top > 0 {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.08))
                                Capsule().fill(yap == top ? Renk.bant(100) : Renk.mavi).frame(width: geo.size.width * CGFloat(yap) / CGFloat(top))
                            }
                        }.frame(height: 5)
                    }
                    if v.gorevler.isEmpty {
                        Text("Bugün için görev yok. Programını oluşturunca burada görünür.").font(.caption).foregroundStyle(.secondary)
                    } else if v.gorevler.count == 1 && v.gorevler[0].tur == "tatil" {
                        Text(v.gorevler[0].metin).font(.callout).foregroundStyle(.secondary)
                    } else {
                        // önce bitmeyenler, sonra bitenler
                        let sirali = v.gorevler.filter { !$0.bitti } + v.gorevler.filter { $0.bitti }
                        ForEach(sirali.prefix(sinir), id: \.self) { GorevSatiri(g: $0) }
                        if sirali.count > sinir {
                            Link(destination: Ortak.baglanti("/programim.html")) { Text("+\(sirali.count - sinir) görev daha").font(.caption2).foregroundStyle(.secondary) }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

struct GorevlerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Gorevler", provider: HesapSaglayici()) { g in
            GorevlerGorunum(giris: g).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Bugünün görevleri")
        .description("Programındaki bugünün görevleri. Dokunarak işaretle.")
        .supportedFamilies([.systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular])
    }
}

// MARK: - 2) Başarı halkaları

struct HalkalarGorunum: View {
    @Environment(\.widgetFamily) var aile
    let giris: HesapGiris
    var body: some View {
        switch giris.durum {
        case .girisYok:
            if aile == .accessoryCircular { Text("—") } else { GirisYok() }
        case .veri(let v):
            switch aile {
            case .accessoryCircular:
                Gauge(value: Double(v.ortalama ?? 0), in: 0...100) { Text("başarı") } currentValueLabel: { Text(v.ortalama.map { "%\($0)" } ?? "–") }
                    .gaugeStyle(.accessoryCircular)
                    .widgetURL(Ortak.baglanti("/karne.html"))
            case .systemSmall:
                VStack(spacing: 8) {
                    Halka(skor: v.ortalama, kalin: 11, yaziBoyu: 26).frame(width: 92, height: 92)
                    VStack(spacing: 0) {
                        Text("Başarı ortalaman").font(.system(size: 12, weight: .semibold))
                        Text(v.olculen > 0 ? "\(v.olculen) konu ölçüldü" : "Henüz ölçülmedi").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .widgetURL(Ortak.baglanti("/karne.html"))
            default:
                let n = aile == .systemLarge ? 6 : 4
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Başarı halkaların").font(.system(size: 15, weight: .bold)).foregroundStyle(Renk.lacivert)
                        Spacer()
                        Text(v.ortalama.map { "ort. %\($0)" } ?? "").font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(Renk.bant(v.ortalama))
                    }
                    if v.halkalar.isEmpty {
                        Text("Her konuda 5 soru çözdükçe halkaların burada dolar.").font(.caption).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: aile == .systemLarge ? 3 : 4), spacing: 10) {
                            ForEach(v.halkalar.prefix(n), id: \.self) { h in
                                Link(destination: Ortak.baglanti(h.id.map { "/konu.html?id=" + $0 } ?? "/karne.html")) {
                                    VStack(spacing: 4) {
                                        Halka(skor: h.skor, kalin: aile == .systemLarge ? 8 : 6, yaziBoyu: aile == .systemLarge ? 15 : 12)
                                            .frame(width: aile == .systemLarge ? 68 : 50, height: aile == .systemLarge ? 68 : 50)
                                        Text(h.ad).font(.system(size: 10, weight: .medium)).lineLimit(2).multilineTextAlignment(.center)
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
    }
}

struct HalkalarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Halkalar", provider: HesapSaglayici()) { g in
            HalkalarGorunum(giris: g).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Başarı halkaları")
        .description("Başarı ortalaman ve en son çalıştığın konuların halkaları.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular])
    }
}

// MARK: - 3) Bugün: soru, doğru, seri

struct BugunGorunum: View {
    @Environment(\.widgetFamily) var aile
    let giris: HesapGiris
    var body: some View {
        switch giris.durum {
        case .girisYok:
            if aile == .accessoryRectangular { Text("Giriş yap") } else { GirisYok() }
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
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Bugün").font(.system(size: 15, weight: .bold)).foregroundStyle(Renk.lacivert)
                        Spacer()
                        if v.seri > 0 {
                            HStack(spacing: 2) { Image(systemName: "flame.fill"); Text("\(v.seri)") }
                                .font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(.orange)
                        }
                    }
                    Spacer(minLength: 0)
                    HStack(alignment: .lastTextBaseline, spacing: 4) {
                        Text("\(v.bugun.soru)").font(.system(size: 38, weight: .bold, design: .rounded)).minimumScaleFactor(0.6)
                        Text("soru").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        Label(v.bugun.oran.map { "%\($0)" } ?? "–", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Renk.bant(v.bugun.oran))
                        Label("\(v.bugun.konu)", systemImage: "book.closed.fill").foregroundStyle(Renk.mavi)
                    }
                    .font(.system(size: 12, weight: .semibold))
                    Text("YKS'ye \(v.yksGun) gün").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .widgetURL(Ortak.baglanti("/index.html"))
            }
        }
    }
}

struct BugunWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Bugun", provider: HesapSaglayici()) { g in
            BugunGorunum(giris: g).containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Bugün")
        .description("Bugün kaç soru çözdün, doğru oranın ve serin.")
        .supportedFamilies([.systemSmall, .accessoryRectangular])
    }
}
