// Widget temaları (25.12.2026): Akıllı YKS Koçu (site renkleri), E-mürekkep, Kâğıt katlama, Fotokopi.
// Tema, widget'a uzun basıp "Widget'ı düzenle" ile seçilir. Kilit ekranı boyutları sistem görünümünde kalır.
import WidgetKit
import SwiftUI
import AppIntents
import UIKit

// MARK: - Tema seçimi

enum WTema: String, AppEnum, CaseIterable {
    case site, murekkep, kagit, fotokopi
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Tema"
    static var caseDisplayRepresentations: [WTema: DisplayRepresentation] = [
        .site: "Akıllı YKS Koçu",
        .murekkep: "E-mürekkep",
        .kagit: "Kâğıt katlama",
        .fotokopi: "Fotokopi"
    ]
}

struct TemaSecimi: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Tema"
    static var description = IntentDescription("Widget'ın görünümünü seç.")
    @Parameter(title: "Tema", default: .site) var tema: WTema
    init() {}
    init(tema: WTema) { self.tema = tema }
}

/// Hangi widget: kâğıt katlamada zemin rengi buna göre değişir.
enum WTur { case gorevler, halkalar, bugun, sayac }

// MARK: - Renk ve yazı

func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r / 255, green: g / 255, blue: b / 255) }

struct Palet {
    let yazi: Color      // ana yazı
    let soluk: Color     // ikincil yazı
    let vurgu: Color     // çubuk, rozet
    let iz: Color        // boş halka / çubuk izi
}

enum Kagit {
    static let sari = rgb(255, 214, 102)
    static let beyaz = rgb(252, 252, 250)
    static let murekkep = rgb(40, 42, 64)
    static func zemin(_ t: WTur) -> Color {
        switch t {
        case .gorevler: return rgb(52, 64, 120)
        case .halkalar: return rgb(236, 108, 74)
        case .bugun: return rgb(56, 150, 140)
        case .sayac: return rgb(52, 64, 120)
        }
    }
}

extension WTema {
    func palet(_ cs: ColorScheme) -> Palet {
        switch self {
        case .site:
            return cs == .dark
                ? Palet(yazi: .white, soluk: rgb(160, 172, 196), vurgu: rgb(96, 135, 245), iz: Color.white.opacity(0.12))
                : Palet(yazi: rgb(27, 42, 74), soluk: rgb(107, 118, 140), vurgu: rgb(39, 70, 166), iz: rgb(226, 231, 240))
        case .murekkep:
            return Palet(yazi: rgb(34, 34, 34), soluk: rgb(34, 34, 34).opacity(0.62), vurgu: rgb(34, 34, 34), iz: rgb(34, 34, 34).opacity(0.25))
        case .kagit:
            return Palet(yazi: .white, soluk: Color.white.opacity(0.78), vurgu: Kagit.sari, iz: Color.white.opacity(0.28))
        case .fotokopi:
            return Palet(yazi: rgb(18, 18, 18), soluk: rgb(18, 18, 18).opacity(0.7), vurgu: rgb(18, 18, 18), iz: rgb(18, 18, 18).opacity(0.2))
        }
    }

    func baslik(_ s: CGFloat) -> Font {
        switch self {
        case .site: return .custom("Poppins-Bold", fixedSize: s)
        case .murekkep, .kagit: return .custom("Montserrat-Bold", fixedSize: s)
        case .fotokopi: return .custom("ArchivoBlack-Regular", fixedSize: s)
        }
    }

    func govde(_ s: CGFloat) -> Font {
        switch self {
        case .site: return .custom("Poppins-Medium", fixedSize: s)
        case .murekkep, .kagit: return .custom("Montserrat-Medium", fixedSize: s)
        case .fotokopi: return .custom("ArchivoBlack-Regular", fixedSize: s * 0.92)
        }
    }

    /// Fotokopide büyük yazılar yana basık (fotokopi makinesinde kaymış gibi).
    var genis: CGFloat { self == .fotokopi ? 1.35 : 1 }

    func bant(_ y: Int?) -> Color {
        switch self {
        case .site: return Renk.bant(y)
        case .kagit: return Kagit.sari
        default: return palet(.light).yazi
        }
    }
}

// MARK: - Doku ve desen (widget paketindeki küçük PNG'ler)

enum Desen {
    static func resim(_ ad: String) -> Image { Image(uiImage: UIImage(named: ad) ?? UIImage()) }
    /// 4x4 Bayer titreşimi: e-mürekkep ekranının gri tonu.
    static var titresim: ImagePaint { ImagePaint(image: resim("dither").interpolation(.none), scale: 0.5) }
}

struct Doku: View {
    let ad: String
    var body: some View { Desen.resim(ad).resizable(resizingMode: .tile) }
}

struct TemaZemin: View {
    let tema: WTema
    let tur: WTur
    @Environment(\.colorScheme) var cs
    var body: some View {
        switch tema {
        case .site:
            cs == .dark ? rgb(17, 24, 39) : Color.white
        case .murekkep:
            ZStack {
                Color(white: 0.84)
                Doku(ad: "doku_murekkep").blendMode(.multiply)
            }.compositingGroup()
        case .kagit:
            ZStack {
                Kagit.zemin(tur)
                Doku(ad: "doku_murekkep").blendMode(.multiply).opacity(0.7)
                LinearGradient(colors: [Color.white.opacity(0.10), Color.black.opacity(0.10)], startPoint: .top, endPoint: .bottom)
            }.compositingGroup()
        case .fotokopi:
            ZStack(alignment: .leading) {
                Color(white: 0.91)
                Doku(ad: "doku_fotokopi").blendMode(.multiply)
                LinearGradient(colors: [Color.black.opacity(0.38), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 16)
                VStack { Spacer(); LinearGradient(colors: [.clear, Color.black.opacity(0.16)], startPoint: .top, endPoint: .bottom).frame(height: 12) }
            }.compositingGroup()
        }
    }
}

// MARK: - El çizimi (fotokopi): hafif titrek kare ve karalama

struct TitrekKare: Shape {
    var tohum: Int = 1
    func path(in r: CGRect) -> Path {
        func j(_ i: Int) -> CGFloat { CGFloat(((tohum * 7919 + i * 104729) % 17)) / 17 * 1.6 - 0.8 }
        var p = Path()
        p.move(to: CGPoint(x: r.minX + j(1), y: r.minY + j(2)))
        p.addLine(to: CGPoint(x: r.maxX + j(3), y: r.minY + j(4)))
        p.addLine(to: CGPoint(x: r.maxX + j(5), y: r.maxY + j(6)))
        p.addLine(to: CGPoint(x: r.minX + j(7), y: r.maxY + j(8)))
        p.addLine(to: CGPoint(x: r.minX + j(9) + 0.6, y: r.minY + j(10) - 0.4))
        return p
    }
}

struct Karalama: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        p.move(to: CGPoint(x: r.minX + w * 0.08, y: r.minY + h * 0.52))
        p.addLine(to: CGPoint(x: r.minX + w * 0.40, y: r.minY + h * 0.88))
        p.addLine(to: CGPoint(x: r.minX + w * 1.02, y: r.minY - h * 0.08))
        p.move(to: CGPoint(x: r.minX + w * 0.14, y: r.minY + h * 0.46))
        p.addLine(to: CGPoint(x: r.minX + w * 0.43, y: r.minY + h * 0.80))
        p.addLine(to: CGPoint(x: r.minX + w * 0.95, y: r.minY + h * 0.02))
        return p
    }
}

/// Kâğıt şeridin sağ üst köşesi katlanmış.
struct KatliKose: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct KagitSerit: ViewModifier {
    var katli = false
    var renk: Color = Kagit.beyaz
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(
                ZStack(alignment: .topTrailing) {
                    RoundedRectangle(cornerRadius: 2.5).fill(renk)
                        .shadow(color: .black.opacity(0.28), radius: 1.8, x: 0, y: 1.5)
                    if katli {
                        KatliKose().fill(Color.black.opacity(0.42)).frame(width: 13, height: 13)
                        KatliKose().fill(rgb(222, 222, 216)).frame(width: 12, height: 12).rotationEffect(.degrees(180))
                            .offset(x: -0.5, y: 0.5)
                    }
                }
            )
    }
}

extension View {
    func kagitSerit(katli: Bool = false, renk: Color = Kagit.beyaz) -> some View { modifier(KagitSerit(katli: katli, renk: renk)) }
}

// MARK: - Halka

struct TemaHalka: View {
    let tema: WTema
    let skor: Int?
    var kalin: CGFloat = 6
    var yazi: CGFloat = 13
    /// Kâğıt temasında halka renkli zeminde durur; yazı beyaz.
    @Environment(\.colorScheme) var cs
    var body: some View {
        let p = tema.palet(cs)
        let oran = CGFloat(skor ?? 0) / 100
        ZStack {
            switch tema {
            case .site:
                Circle().stroke(p.iz, lineWidth: kalin)
                if skor != nil {
                    Circle().trim(from: 0, to: oran)
                        .stroke(Renk.bant(skor), style: StrokeStyle(lineWidth: kalin, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            case .murekkep:
                Circle().stroke(p.yazi, lineWidth: 1)
                Circle().inset(by: kalin).stroke(p.yazi, lineWidth: 1)
                if skor != nil {
                    Circle().inset(by: kalin / 2).trim(from: 0, to: oran)
                        .stroke(Desen.titresim, style: StrokeStyle(lineWidth: kalin - 1, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                }
            case .kagit:
                KagitHalka(dolu: Int((oran * 16).rounded()), kalin: kalin)
            case .fotokopi:
                Circle().stroke(p.iz, style: StrokeStyle(lineWidth: 1.2, dash: [2, 3]))
                if skor != nil {
                    ForEach(0..<3, id: \.self) { i in
                        Circle().inset(by: kalin * 0.3 + CGFloat(i) * kalin * 0.18)
                            .trim(from: 0, to: min(1, oran + CGFloat(i - 1) * 0.012))
                            .stroke(p.yazi, style: StrokeStyle(lineWidth: kalin * 0.36, lineCap: .round))
                            .rotationEffect(.degrees(-90 + Double(i) * 2.5))
                            .offset(x: CGFloat(i) * 0.5 - 0.5, y: CGFloat(1 - i) * 0.4)
                    }
                }
            }
            Text(skor.map { "%\($0)" } ?? "–")
                .font(tema.baslik(yazi))
                .foregroundStyle(p.yazi)
                .minimumScaleFactor(0.6).lineLimit(1)
                .padding(.horizontal, kalin)
        }
    }
}

/// 16 kâğıt parçasından halka; dolanlar sarı.
struct KagitHalka: View {
    let dolu: Int
    let kalin: CGFloat
    var body: some View {
        GeometryReader { g in
            let d = min(g.size.width, g.size.height)
            let r = d / 2 - kalin * 0.7
            let en = 2 * .pi * r / 16 * 0.74
            ZStack {
                ForEach(0..<16, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1.2)
                        .fill(i < dolu ? Kagit.sari : Color.white.opacity(0.32))
                        .frame(width: en, height: kalin * 1.4)
                        .shadow(color: .black.opacity(i < dolu ? 0.3 : 0), radius: 1, x: 0, y: 1)
                        .offset(y: -r)
                        .rotationEffect(.degrees(Double(i) * 22.5 + 11.25))
                }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
    }
}

// MARK: - İşaret kutusu

struct TemaKutu: View {
    let tema: WTema
    let bitti: Bool
    var boy: CGFloat = 20
    var tohum: Int = 1
    @Environment(\.colorScheme) var cs
    var body: some View {
        let p = tema.palet(cs)
        ZStack {
            switch tema {
            case .site:
                if bitti {
                    RoundedRectangle(cornerRadius: boy * 0.3).fill(Renk.bant(100))
                    Image(systemName: "checkmark").font(.system(size: boy * 0.55, weight: .heavy)).foregroundStyle(.white)
                } else {
                    RoundedRectangle(cornerRadius: boy * 0.3).strokeBorder(p.soluk.opacity(0.6), lineWidth: 1.8)
                }
            case .murekkep:
                if bitti {
                    Rectangle().fill(p.yazi)
                    Image(systemName: "checkmark").font(.system(size: boy * 0.55, weight: .heavy)).foregroundStyle(Color(white: 0.84))
                } else {
                    Rectangle().strokeBorder(p.yazi, lineWidth: 1.6)
                }
            case .kagit:
                RoundedRectangle(cornerRadius: 2).fill(bitti ? Kagit.sari : Kagit.beyaz)
                    .shadow(color: .black.opacity(0.3), radius: 1.2, x: 0, y: 1)
                if bitti {
                    Image(systemName: "checkmark").font(.system(size: boy * 0.55, weight: .heavy)).foregroundStyle(Kagit.murekkep)
                }
            case .fotokopi:
                TitrekKare(tohum: tohum).stroke(p.yazi, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if bitti {
                    Karalama().stroke(p.yazi, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                        .padding(boy * 0.12)
                }
            }
        }
        .frame(width: boy, height: boy)
    }
}

// MARK: - İlerleme çubuğu

struct TemaCubuk: View {
    let tema: WTema
    let oran: CGFloat
    var tamam = false
    var yukseklik: CGFloat = 5
    @Environment(\.colorScheme) var cs
    var body: some View {
        let p = tema.palet(cs)
        let o = max(0, min(1, oran))
        GeometryReader { g in
            ZStack(alignment: .leading) {
                switch tema {
                case .site:
                    Capsule().fill(p.iz)
                    Capsule().fill(tamam ? Renk.bant(100) : p.vurgu).frame(width: max(o > 0 ? yukseklik : 0, g.size.width * o))
                case .murekkep:
                    Rectangle().strokeBorder(p.yazi, lineWidth: 1)
                    Rectangle().fill(Desen.titresim).frame(width: max(0, (g.size.width - 4) * o)).padding(2)
                case .kagit:
                    Capsule().fill(p.iz)
                    RoundedRectangle(cornerRadius: 1.5).fill(Kagit.sari).frame(width: g.size.width * o)
                        .shadow(color: .black.opacity(0.3), radius: 1, x: 0, y: 1)
                case .fotokopi:
                    Rectangle().strokeBorder(p.yazi, lineWidth: 1.8)
                    Rectangle().fill(p.yazi).frame(width: g.size.width * o)
                }
            }
        }
        .frame(height: yukseklik)
    }
}

// MARK: - Rozet (seri, sayı)

struct TemaRozet: View {
    let tema: WTema
    let metin: String
    var turuncu = false
    @Environment(\.colorScheme) var cs
    var body: some View {
        let p = tema.palet(cs)
        switch tema {
        case .site:
            Text(metin).font(tema.baslik(11))
                .foregroundStyle(turuncu ? rgb(194, 65, 12) : p.vurgu)
                .padding(.horizontal, 8).padding(.vertical, 2)
                .background(Capsule().fill(turuncu ? rgb(255, 237, 213) : (cs == .dark ? Color.white.opacity(0.1) : rgb(232, 238, 252))))
        case .murekkep:
            Text(metin).font(tema.baslik(11)).foregroundStyle(Color(white: 0.84))
                .padding(.horizontal, 6).padding(.vertical, 1.5)
                .background(Rectangle().fill(p.yazi))
        case .kagit:
            Text(metin).font(tema.baslik(11)).foregroundStyle(Kagit.murekkep)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 2).fill(Kagit.sari).shadow(color: .black.opacity(0.3), radius: 1.2, x: 0, y: 1))
                .rotationEffect(.degrees(-3))
        case .fotokopi:
            Text(metin.uppercased(with: Locale(identifier: "tr_TR"))).font(tema.baslik(10)).foregroundStyle(p.yazi)
                .padding(.horizontal, 5).padding(.vertical, 1.5)
                .overlay(TitrekKare(tohum: 5).stroke(p.yazi, lineWidth: 1.6))
                .rotationEffect(.degrees(2))
        }
    }
}

// MARK: - Başlık

struct TemaBaslik: View {
    let tema: WTema
    let metin: String
    var boy: CGFloat = 16
    @Environment(\.colorScheme) var cs
    var body: some View {
        let p = tema.palet(cs)
        if tema == .fotokopi {
            Text(metin.uppercased(with: Locale(identifier: "tr_TR"))).font(tema.baslik(boy)).foregroundStyle(p.yazi)
                .scaleEffect(x: tema.genis, y: 1, anchor: .leading)
                .rotationEffect(.degrees(-1.2), anchor: .leading)
                .lineLimit(1)
        } else {
            Text(metin).font(tema.baslik(boy)).foregroundStyle(p.yazi).lineLimit(1)
        }
    }
}

// MARK: - Tema bilgisini taşıyan zaman çizelgesi

struct TemaliSaglayici: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> HesapGiris { HesapGiris(date: Date(), durum: .veri(HesapSaglayici.ornek), tema: .site) }
    func snapshot(for ayar: TemaSecimi, in context: Context) async -> HesapGiris {
        if context.isPreview { return HesapGiris(date: Date(), durum: .veri(HesapSaglayici.ornek), tema: ayar.tema) }
        return HesapGiris(date: Date(), durum: await Ortak.getir(), tema: ayar.tema)
    }
    func timeline(for ayar: TemaSecimi, in context: Context) async -> Timeline<HesapGiris> {
        let d = await Ortak.getir()
        let simdi = Date()
        let gece = Takvim.tr.date(byAdding: .day, value: 1, to: Takvim.tr.startOfDay(for: simdi)) ?? simdi.addingTimeInterval(86400)
        let sonra = min(simdi.addingTimeInterval(30 * 60), gece.addingTimeInterval(60))
        return Timeline(entries: [HesapGiris(date: simdi, durum: d, tema: ayar.tema)], policy: .after(sonra))
    }
}

// MARK: - 4) Temalı YKS sayacı

enum Hazirlik {
    /// Hazırlık yılı 1 Eylül'de başlar, YKS'nin ilk günü biter.
    static func durum(_ simdi: Date) -> (gun: Int, oran: CGFloat, geride: Int, toplam: Int) {
        let k = Takvim.kalan(simdi)
        let tk = Takvim.tr
        let bugun = tk.startOfDay(for: simdi)
        let bas = tk.date(from: DateComponents(year: k.yil - 1, month: 9, day: 1)) ?? bugun
        let bit = tk.date(byAdding: .day, value: k.gun, to: bugun) ?? bugun
        let top = max(1, tk.dateComponents([.day], from: bas, to: bit).day ?? 1)
        let gecen = max(0, min(top, tk.dateComponents([.day], from: bas, to: bugun).day ?? 0))
        let hafta = Int((Double(top) / 7).rounded(.up))
        return (k.gun, CGFloat(gecen) / CGFloat(top), min(hafta, gecen / 7), hafta)
    }
}

struct TemaSayacGiris: TimelineEntry {
    let date: Date
    let tema: WTema
}

struct TemaSayacSaglayici: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TemaSayacGiris { TemaSayacGiris(date: Date(), tema: .site) }
    func snapshot(for ayar: TemaSecimi, in context: Context) async -> TemaSayacGiris { TemaSayacGiris(date: Date(), tema: ayar.tema) }
    func timeline(for ayar: TemaSecimi, in context: Context) async -> Timeline<TemaSayacGiris> {
        let simdi = Date()
        let gece = Takvim.tr.date(byAdding: .day, value: 1, to: Takvim.tr.startOfDay(for: simdi)) ?? simdi.addingTimeInterval(86400)
        return Timeline(entries: [TemaSayacGiris(date: simdi, tema: ayar.tema), TemaSayacGiris(date: gece.addingTimeInterval(1), tema: ayar.tema)],
                        policy: .after(gece.addingTimeInterval(60)))
    }
}

struct SayacRakami: View {
    let tema: WTema
    let gun: Int
    var boy: CGFloat
    @Environment(\.colorScheme) var cs
    var body: some View {
        let p = tema.palet(cs)
        switch tema {
        case .kagit:
            Text("\(gun)").font(tema.baslik(boy)).foregroundStyle(Kagit.murekkep)
                .padding(.trailing, 6)
                .kagitSerit(katli: true)
                .rotationEffect(.degrees(-2))
        case .fotokopi:
            Text("\(gun)").font(tema.baslik(boy)).foregroundStyle(p.yazi)
                .scaleEffect(x: tema.genis, y: 1, anchor: .leading)
                .rotationEffect(.degrees(-1.5), anchor: .leading)
        default:
            Text("\(gun)").font(tema.baslik(boy)).foregroundStyle(p.yazi)
        }
    }
}

struct HaftaIzgarasi: View {
    let tema: WTema
    let geride: Int
    let toplam: Int
    @Environment(\.colorScheme) var cs
    var body: some View {
        let p = tema.palet(cs)
        let sutun = 9
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(14), spacing: 5), count: sutun), spacing: 5) {
            ForEach(0..<toplam, id: \.self) { i in
                let gecti = i < geride
                ZStack {
                    switch tema {
                    case .site:
                        Circle().fill(gecti ? p.vurgu : p.iz)
                    case .murekkep:
                        if gecti { Rectangle().fill(Desen.titresim).overlay(Rectangle().stroke(p.yazi, lineWidth: 1)) }
                        else { Rectangle().strokeBorder(p.yazi, lineWidth: 1) }
                    case .kagit:
                        RoundedRectangle(cornerRadius: 1.5).fill(gecti ? Kagit.sari : Color.white.opacity(0.3))
                            .shadow(color: .black.opacity(gecti ? 0.3 : 0), radius: 1, x: 0, y: 1)
                            .rotationEffect(.degrees(Double((i * 37) % 7) - 3))
                    case .fotokopi:
                        if gecti {
                            Karalama().stroke(p.yazi, style: StrokeStyle(lineWidth: 2, lineCap: .round)).padding(1)
                        } else {
                            TitrekKare(tohum: i + 2).stroke(p.yazi.opacity(0.55), lineWidth: 1.4)
                        }
                    }
                }
                .frame(width: 14, height: 14)
            }
        }
        .frame(width: CGFloat(sutun) * 14 + CGFloat(sutun - 1) * 5)
    }
}

struct TemaSayacGorunum: View {
    @Environment(\.widgetFamily) var aile
    @Environment(\.colorScheme) var cs
    let giris: TemaSayacGiris
    var body: some View {
        let t = giris.tema
        let p = t.palet(cs)
        let h = Hazirlik.durum(giris.date)
        let ust = t == .fotokopi ? "YKS'YE" : "YKS'ye"
        let alt = t == .fotokopi ? "GÜN KALDI" : "gün kaldı"
        if aile == .systemMedium {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ust).font(t.govde(14)).foregroundStyle(p.soluk)
                    SayacRakami(tema: t, gun: h.gun, boy: 54)
                    Text(alt).font(t.govde(14)).foregroundStyle(p.yazi)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 7) {
                    HaftaIzgarasi(tema: t, geride: h.geride, toplam: h.toplam)
                    Text("\(h.geride) hafta geride, \(h.toplam - h.geride) hafta önde").font(t.govde(10)).foregroundStyle(p.soluk).lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .widgetURL(Ortak.baglanti("/programim.html"))
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(ust).font(t.govde(13)).foregroundStyle(p.soluk)
                SayacRakami(tema: t, gun: h.gun, boy: t == .kagit ? 44 : 52)
                Text(alt).font(t.govde(13)).foregroundStyle(p.yazi)
                Spacer(minLength: 4)
                TemaCubuk(tema: t, oran: h.oran, yukseklik: t == .site ? 6 : 8)
                Text("hazırlığın %\(Int((h.oran * 100).rounded())) geride").font(t.govde(10)).foregroundStyle(p.soluk).lineLimit(1)
                    .padding(.top, 3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .widgetURL(Ortak.baglanti("/programim.html"))
        }
    }
}

struct TemaSayacWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "TemaSayac", intent: TemaSecimi.self, provider: TemaSayacSaglayici()) { g in
            TemaSayacGorunum(giris: g).containerBackground(for: .widget) { TemaZemin(tema: g.tema, tur: .sayac) }
        }
        .configurationDisplayName("YKS sayacı (temalı)")
        .description("YKS'ye kalan gün ve geride kalan haftalar. Temasını düzenleyerek seç.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
