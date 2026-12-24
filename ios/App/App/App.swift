import SwiftUI
import Capacitor
import WidgetKit

@main
struct CapacitorApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Environment(\.scenePhase) private var evre

    var body: some Scene {
        WindowGroup {
            CapacitorView()
                .ignoresSafeArea()
                .onOpenURL { url in
                    // Widget'tan gelen bağlantı: akilliykskocu://ac?yol=/konu.html?id=...  → sitedeki sayfa
                    if url.scheme == "akilliykskocu" {
                        let yol = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "yol" })?.value ?? "/index.html"
                        let guvenli = yol.hasPrefix("/") && !yol.hasPrefix("//") ? yol : "/index.html"
                        if let hedef = URL(string: "https://akilliykskocu.com.tr" + guvenli) {
                            AnaViewController.son?.webView?.load(URLRequest(url: hedef))
                        }
                        return
                    }
                    SceneDelegateProxy.shared.handle(openURL: url)
                }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    SceneDelegateProxy.shared.handle(userActivity: activity)
                }
        }
        .onChange(of: evre) { yeni in
            // uygulamada yapılan (görev, soru) widget'a yansısın
            if yeni == .background { WidgetCenter.shared.reloadAllTimelines() }
        }
    }
}
