// YKS Sayacı: okul koridorlarındaki "YKS'ye X gün" LED panosu, ana ekranda.
// Veri yok, ağ yok: kalan gün cihazın saatinden (İstanbul) hesaplanır.
// Widget'lar sürekli animasyon çalıştıramaz; yanıp sönmeler zaman çizelgesine saniye saniye eklenen girişlerle yapılır:
//  - gece yarısı gün değişirken değişen haneler: söner, yanar, söner, yeni rakamla yanar
//  - gün içinde ara ara bir saniyelik titreme (bazı ledler bir an kararır)
import WidgetKit
import SwiftUI

// MARK: - Zaman çizelgesi

struct SayacGiris: TimelineEntry {
    let date: Date
    var gun: Int            // panoda yazan sayı
    var gizli: Set<Int> = []  // sönük duran hane sırası (soldan, 0'dan)
    var titreme: Int = 0      // 0 değilse: bu tohumla bazı ledler kararır
}

struct SayacSaglayici: TimelineProvider {
    func placeholder(in context: Context) -> SayacGiris { SayacGiris(date: Date(), gun: Takvim.kalan(Date()).gun) }
    func getSnapshot(in context: Context, completion: @escaping (SayacGiris) -> Void) {
        completion(SayacGiris(date: Date(), gun: Takvim.kalan(Date()).gun))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SayacGiris>) -> Void) {
        let tk = Takvim.tr
        let simdi = Date()
        var girisler = [SayacGiris(date: simdi, gun: Takvim.kalan(simdi).gun)]
        let yarin = tk.date(byAdding: .day, value: 1, to: tk.startOfDay(for: simdi)) ?? simdi.addingTimeInterval(86400)

        // gün içi titremeler: 17-29 dakikada bir, bir saniyelik
        var t = simdi.addingTimeInterval(60)
        var tohum = Int(simdi.timeIntervalSince1970) % 9973 + 1
        while t < yarin.addingTimeInterval(3600) {
            let gece = tk.startOfDay(for: t.addingTimeInterval(3))
            let gunu = Takvim.kalan(t).gun
            // gece yarısına 10 sn'den yakın titremeleri atla
            if abs(t.timeIntervalSince(gece)) > 10 && abs(t.timeIntervalSince(tk.startOfDay(for: t.addingTimeInterval(86400)))) > 10 {
                girisler.append(SayacGiris(date: t, gun: gunu, titreme: tohum))
                girisler.append(SayacGiris(date: t.addingTimeInterval(1), gun: gunu))
            }
            tohum = (tohum * 7919 + 13) % 9973 + 1
            t = t.addingTimeInterval(Double(17 * 60 + (tohum % 13) * 60))
        }

        // gece yarısı geçişleri
        for gece in [yarin] {
            let eski = Takvim.kalan(gece.addingTimeInterval(-60)).gun
            let yeni = Takvim.kalan(gece.addingTimeInterval(60)).gun
            guard eski != yeni else { continue }
            let degisen = Takvim.degisenHaneler(eski, yeni)
            girisler.append(SayacGiris(date: gece, gun: eski, gizli: degisen))
            girisler.append(SayacGiris(date: gece.addingTimeInterval(0.7), gun: eski))
            girisler.append(SayacGiris(date: gece.addingTimeInterval(1.4), gun: eski, gizli: degisen))
            girisler.append(SayacGiris(date: gece.addingTimeInterval(2.1), gun: yeni, gizli: Takvim.degisenHaneler(yeni, eski)))
            girisler.append(SayacGiris(date: gece.addingTimeInterval(2.8), gun: yeni))
        }
        girisler.sort { $0.date < $1.date }
        completion(Timeline(entries: girisler, policy: .after(yarin.addingTimeInterval(10))))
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

    /// Sağdan hizalı karşılaştırma; uzunluk değişirse (100 -> 99) bütün haneler değişmiş sayılır. Dönen sıra: a'nın haneleri.
    static func degisenHaneler(_ a: Int, _ b: Int) -> Set<Int> {
        let x = Array(String(a)), y = Array(String(b))
        guard x.count == y.count else { return Set(0..<x.count) }
        return Set((0..<x.count).filter { x[$0] != y[$0] })
    }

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
// Taban ızgara (ör. 40x40) widget'ın gerçek boyutuna göre kenarlara kadar genişletilir; içerik ortada kalır.

struct Isik {
    var kirmizi = Set<Int>()
    var kehribar = Set<Int>()
}

struct LedPano: View {
    let tabanSutun: Int
    let tabanSatir: Int
    let titreme: Int
    /// (dx, dy): taban ızgaranın gerçek ızgaradaki kayması
    let icerik: (Int, Int) -> Isik

    var body: some View {
        Canvas { ctx, boyut in
            let p = min(boyut.width / CGFloat(tabanSutun), boyut.height / CGFloat(tabanSatir))
            let sutun = Int((boyut.width / p).rounded(.up)), satir = Int((boyut.height / p).rounded(.up))
            let ox = (boyut.width - p * CGFloat(sutun)) / 2, oy = (boyut.height - p * CGFloat(satir)) / 2
            let isik = icerik((sutun - tabanSutun) / 2, (satir - tabanSatir) / 2)
            let r = p * 0.37
            func daire(_ x: Int, _ y: Int, _ olc: CGFloat = 1) -> Path {
                let cx = ox + (CGFloat(x) + 0.5) * p, cy = oy + (CGFloat(y) + 0.5) * p
                return Path(ellipseIn: CGRect(x: cx - r * olc, y: cy - r * olc, width: 2 * r * olc, height: 2 * r * olc))
            }
            func karar(_ k: Int) -> Bool {   // titremede kararan ledler
                guard titreme != 0 else { return false }
                var h = UInt32(truncatingIfNeeded: k &* 2654435761 &+ titreme &* 40503)
                h ^= h >> 15; h = h &* 2246822519; h ^= h >> 13
                return h % 100 < 14
            }
            // sönük ledler: kenarlara kadar, hafif kızıl
            var sonuk = Path()
            for y in 0..<satir { for x in 0..<sutun {
                let k = Izgara.anahtar(x, y)
                if !isik.kirmizi.contains(k) && !isik.kehribar.contains(k) { sonuk.addPath(daire(x, y)) }
            } }
            ctx.fill(sonuk, with: .color(Color(red: 0.20, green: 0.085, blue: 0.07)))
            for (kume, renk) in [(isik.kirmizi, Color(red: 1.0, green: 0.17, blue: 0.08)), (isik.kehribar, Color(red: 1.0, green: 0.64, blue: 0.06))] {
                var yol = Path(), cek = Path(), los = Path()
                for k in kume {
                    let x = k % 1000, y = k / 1000
                    if karar(k) { los.addPath(daire(x, y)); continue }
                    yol.addPath(daire(x, y, 1.04)); cek.addPath(daire(x, y, 0.42))
                }
                var c2 = ctx
                c2.addFilter(.shadow(color: renk.opacity(0.85), radius: p * 0.9))
                c2.fill(yol, with: .color(renk))
                ctx.fill(cek, with: .color(.white.opacity(0.45)))
                ctx.fill(los, with: .color(renk.opacity(0.32)))
            }
            // panonun önündeki camın hafif yansıması
            let cam = Path(CGRect(origin: .zero, size: boyut))
            ctx.fill(cam, with: .linearGradient(Gradient(colors: [.white.opacity(0.07), .clear, .clear]),
                                                startPoint: .zero, endPoint: CGPoint(x: boyut.width * 0.55, y: boyut.height)))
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
                Text("\(giris.gun)").font(.system(size: 22, weight: .bold, design: .rounded)).minimumScaleFactor(0.6)
                Text("gün").font(.system(size: 11, weight: .semibold))
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 0) {
                Text("YKS \(String(k.yil))").font(.system(size: 13, weight: .semibold))
                Text("\(giris.gun) gün kaldı").font(.system(size: 20, weight: .bold, design: .rounded))
            }
        case .accessoryInline:
            Text("YKS'ye \(giris.gun) gün")
        case .systemMedium:
            LedPano(tabanSutun: 88, tabanSatir: 36, titreme: giris.titreme) { dx, dy in orta(dx, dy) }
        default:
            LedPano(tabanSutun: 40, tabanSatir: 40, titreme: giris.titreme) { dx, dy in kucuk(dx, dy) }
        }
    }

    /// Sayıyı hane hane yazar; gizli haneler sönük kalır (yer tutmaya devam eder).
    func sayi(_ s: String, x: Int, y: Int, olc: Int) -> Set<Int> {
        var yanan = Set<Int>()
        var cx = x
        for (i, ch) in s.enumerated() {
            let r = Yazi.noktalar(String(ch), x: cx, y: y, olc: olc)
            if !giris.gizli.contains(i) { yanan.formUnion(r.0) }
            cx += r.1 + olc
        }
        return yanan
    }

    func kucuk(_ dx: Int, _ dy: Int) -> Isik {
        let sut = 40
        let s = String(giris.gun)
        var i = Isik()
        i.kirmizi.formUnion(Yazi.noktalar("YKS'YE", x: dx + (sut - Yazi.genislik("YKS'YE")) / 2, y: dy + 4).0)
        i.kirmizi.formUnion(sayi(s, x: dx + (sut - Yazi.genislik(s, olc: 2)) / 2, y: dy + 14, olc: 2))
        i.kehribar.formUnion(Yazi.noktalar("GÜN", x: dx + (sut - Yazi.genislik("GÜN")) / 2, y: dy + 31).0)
        return i
    }

    func orta(_ dx: Int, _ dy: Int) -> Isik {
        let sut = 88
        let s = String(giris.gun)
        var i = Isik()
        let sw = Yazi.genislik(s, olc: 3)
        let toplam = sw + 5 + Yazi.genislik("KALDI")
        let x0 = dx + max(2, (sut - toplam) / 2)
        i.kirmizi.formUnion(Yazi.noktalar("YKS'YE", x: x0 + 1, y: dy + 3).0)
        i.kirmizi.formUnion(sayi(s, x: x0, y: dy + 13, olc: 3))
        let sagX = x0 + sw + 5
        i.kehribar.formUnion(Yazi.noktalar("GÜN", x: sagX, y: dy + 19).0)
        i.kirmizi.formUnion(Yazi.noktalar("KALDI", x: sagX, y: dy + 27).0)
        return i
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
    var body: some Widget {
        YKSSayacWidget()
        GorevlerWidget()
        HalkalarWidget()
        BugunWidget()
        TemaSayacWidget()
    }
}
