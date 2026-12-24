// YKS Sayacı: okul koridorlarındaki "YKS'ye X gün" LED panosu, ana ekranda.
// Veri yok, ağ yok: kalan gün cihazın saatinden (İstanbul) hesaplanır; her gece yarısı yenilenir.
import WidgetKit
import SwiftUI

// MARK: - Zaman çizelgesi

struct SayacGiris: TimelineEntry {
    let date: Date
}

struct SayacSaglayici: TimelineProvider {
    func placeholder(in context: Context) -> SayacGiris { SayacGiris(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (SayacGiris) -> Void) { completion(SayacGiris(date: Date())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SayacGiris>) -> Void) {
        let tk = Takvim.tr
        var girisler = [SayacGiris(date: Date())]
        var gun = tk.startOfDay(for: Date())
        for _ in 0..<7 {
            gun = tk.date(byAdding: .day, value: 1, to: gun) ?? gun.addingTimeInterval(86400)
            girisler.append(SayacGiris(date: gun.addingTimeInterval(5)))
        }
        completion(Timeline(entries: girisler, policy: .atEnd))
    }
}

enum Takvim {
    static let tr: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Istanbul") ?? .current
        return c
    }()
    /// YKS günleri (ilk oturum). 2028 tarihi henüz açıklanmadı: Haziran'ın üçüncü hafta sonu varsayıldı (sitedeki program oluşturucuyla aynı).
    static let sinavlar: [(yil: Int, ay: Int, gun: Int)] = [(2027, 6, 19), (2028, 6, 17)]

    static func kalan(_ simdi: Date) -> (gun: Int, yil: Int) {
        let bugun = tr.startOfDay(for: simdi)
        for s in sinavlar {
            guard let t = tr.date(from: DateComponents(year: s.yil, month: s.ay, day: s.gun)) else { continue }
            let g = tr.dateComponents([.day], from: bugun, to: tr.startOfDay(for: t)).day ?? 0
            if g >= 0 { return (g, s.yil) }
        }
        return (0, sinavlar.last?.yil ?? 2028)
    }
}

// MARK: - 5x7 nokta yazısı (pano yazısı gibi); Türkçe işaretler gövdenin üstünde / altında

enum Yazi {
    static let gliflar: [Character: [String]] = [
        "A": ["01110", "10001", "10001", "11111", "10001", "10001", "10001"],
        "D": ["11110", "10001", "10001", "10001", "10001", "10001", "11110"],
        "E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
        "G": ["01110", "10001", "10000", "10111", "10001", "10001", "01111"],
        "I": ["01110", "00100", "00100", "00100", "00100", "00100", "01110"],
        "K": ["10001", "10010", "10100", "11000", "10100", "10010", "10001"],
        "L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
        "N": ["10001", "10001", "11001", "10101", "10011", "10001", "10001"],
        "S": ["01111", "10000", "10000", "01110", "00001", "00001", "11110"],
        "U": ["10001", "10001", "10001", "10001", "10001", "10001", "01110"],
        "Y": ["10001", "10001", "01010", "00100", "00100", "00100", "00100"],
        "0": ["01110", "10001", "10011", "10101", "11001", "10001", "01110"],
        "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
        "2": ["01110", "10001", "00001", "00010", "00100", "01000", "11111"],
        "3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
        "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
        "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
        "6": ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
        "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
        "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
        "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
        "'": ["1", "1", "1", "0", "0", "0", "0"],
        " ": ["000", "000", "000", "000", "000", "000", "000"],
    ]
    static let ust: [Character: (Character, String)] = ["Ü": ("U", "01010"), "İ": ("I", "00100")]

    /// Bir metni ızgara noktalarına çevirir. olc: her yazı pikseli olc x olc nokta. Döner: yanan noktalar ve genişlik.
    static func noktalar(_ metin: String, x: Int, y: Int, olc: Int = 1, ara: Int = 1) -> (Set<Int>, Int) {
        var yanan = Set<Int>()
        var cx = x
        for ch in metin {
            var taban = ch, isaret: String? = nil
            if let u = ust[ch] { taban = u.0; isaret = u.1 }
            guard let g = gliflar[taban] else { continue }
            let gen = g[0].count
            func bas(_ satir: String, _ ry: Int) {
                for (i, b) in satir.enumerated() where b == "1" {
                    for dy in 0..<olc { for dx in 0..<olc { yanan.insert(Izgara.anahtar(cx + i * olc + dx, y + ry * olc + dy)) } }
                }
            }
            for (ry, satir) in g.enumerated() { bas(satir, ry) }
            if let i = isaret { bas(i, -2) }
            cx += (gen + ara) * olc
        }
        return (yanan, cx - x - ara * olc)
    }
    static func genislik(_ metin: String, olc: Int = 1, ara: Int = 1) -> Int { noktalar(metin, x: 0, y: 0, olc: olc, ara: ara).1 }
}

enum Izgara {
    static func anahtar(_ x: Int, _ y: Int) -> Int { y * 1000 + x }
}

// MARK: - LED pano çizimi

struct LedPano: View {
    let sutun: Int
    let satir: Int
    let kirmizi: Set<Int>
    let kehribar: Set<Int>

    var body: some View {
        Canvas { ctx, boyut in
            let p = min(boyut.width / CGFloat(sutun), boyut.height / CGFloat(satir))
            let ox = (boyut.width - p * CGFloat(sutun)) / 2, oy = (boyut.height - p * CGFloat(satir)) / 2
            let r = p * 0.36
            func daire(_ x: Int, _ y: Int, _ olc: CGFloat = 1) -> Path {
                let cx = ox + (CGFloat(x) + 0.5) * p, cy = oy + (CGFloat(y) + 0.5) * p
                return Path(ellipseIn: CGRect(x: cx - r * olc, y: cy - r * olc, width: 2 * r * olc, height: 2 * r * olc))
            }
            // sönük ledler
            var sonuk = Path()
            for y in 0..<satir { for x in 0..<sutun where !kirmizi.contains(Izgara.anahtar(x, y)) && !kehribar.contains(Izgara.anahtar(x, y)) { sonuk.addPath(daire(x, y)) } }
            ctx.fill(sonuk, with: .color(Color(red: 0.16, green: 0.08, blue: 0.07)))
            // yanan ledler: önce ışıma, sonra çekirdek
            for (kume, renk) in [(kirmizi, Color(red: 1.0, green: 0.17, blue: 0.08)), (kehribar, Color(red: 1.0, green: 0.64, blue: 0.06))] {
                var yol = Path(), cek = Path()
                for k in kume { let x = k % 1000, y = k / 1000; yol.addPath(daire(x, y, 1.04)); cek.addPath(daire(x, y, 0.42)) }
                var c2 = ctx
                c2.addFilter(.shadow(color: renk.opacity(0.85), radius: p * 0.9))
                c2.fill(yol, with: .color(renk))
                ctx.fill(cek, with: .color(.white.opacity(0.45)))
            }
        }
    }
}

// MARK: - Görünümler

struct SayacGorunum: View {
    @Environment(\.widgetFamily) var aile
    let giris: SayacGiris

    var body: some View {
        let k = Takvim.kalan(giris.date)
        switch aile {
        case .accessoryCircular:
            VStack(spacing: -2) {
                Text("\(k.gun)").font(.system(size: 22, weight: .bold, design: .rounded)).minimumScaleFactor(0.6)
                Text("gün").font(.system(size: 11, weight: .semibold))
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 0) {
                Text("YKS \(String(k.yil))").font(.system(size: 13, weight: .semibold))
                Text("\(k.gun) gün kaldı").font(.system(size: 20, weight: .bold, design: .rounded))
            }
        case .accessoryInline:
            Text("YKS'ye \(k.gun) gün")
        case .systemMedium:
            orta(k.gun)
        default:
            kucuk(k.gun)
        }
    }

    func kucuk(_ gun: Int) -> some View {
        let sut = 40, sat = 40
        let sayi = String(gun)
        var kir = Set<Int>(), keh = Set<Int>()
        let ust = Yazi.genislik("YKS'YE")
        kir.formUnion(Yazi.noktalar("YKS'YE", x: (sut - ust) / 2, y: 4).0)
        let sg = Yazi.genislik(sayi, olc: 2)
        kir.formUnion(Yazi.noktalar(sayi, x: (sut - sg) / 2, y: 14, olc: 2).0)
        let alt = Yazi.genislik("GÜN")
        keh.formUnion(Yazi.noktalar("GÜN", x: (sut - alt) / 2, y: 31).0)
        return LedPano(sutun: sut, satir: sat, kirmizi: kir, kehribar: keh)
            .padding(2)
    }

    func orta(_ gun: Int) -> some View {
        let sut = 88, sat = 36
        let sayi = String(gun)
        var kir = Set<Int>(), keh = Set<Int>()
        let toplam = Yazi.genislik(sayi, olc: 3) + 5 + Yazi.genislik("KALDI")
        let x0 = max(2, (sut - toplam) / 2)
        kir.formUnion(Yazi.noktalar("YKS'YE", x: x0 + 1, y: 3).0)
        let r = Yazi.noktalar(sayi, x: x0, y: 13, olc: 3)
        kir.formUnion(r.0)
        let sagX = x0 + r.1 + 5
        keh.formUnion(Yazi.noktalar("GÜN", x: sagX, y: 19).0)
        kir.formUnion(Yazi.noktalar("KALDI", x: sagX, y: 27).0)
        return LedPano(sutun: sut, satir: sat, kirmizi: kir, kehribar: keh)
            .padding(.horizontal, 4)
    }
}

struct YKSSayacWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "YKSSayac", provider: SayacSaglayici()) { giris in
            SayacGorunum(giris: giris)
                .containerBackground(for: .widget) { Color(red: 0.055, green: 0.04, blue: 0.04) }
        }
        .configurationDisplayName("YKS sayacı")
        .description("YKS'ye kalan gün, okul koridorundaki LED sayaç gibi.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
        .contentMarginsDisabled()
    }
}

@main
struct YKSSayacPaketi: WidgetBundle {
    var body: some Widget { YKSSayacWidget() }
}
