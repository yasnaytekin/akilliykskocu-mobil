# Akıllı YKS Koçu — Android ve iOS uygulaması

Capacitor 9 ile akilliykskocu.com.tr'yi açan; bildirim, akşam hatırlatıcısı ve mağaza ödemesi ekleyen uygulama.

- Kurulum ve mağaza adımları: **[KURULUM.md](KURULUM.md)**
- Siteye eklenecek parçalar: `site-yamasi/` (`python site-yamasi/uygula.py <site-klasörü>`)
- Derleme: GitHub Actions (`.github/workflows/android.yml`, `ios.yml`). Mac gerekmez.

Yerelde çalışmak istersen (isteğe bağlı): Node 24+, `npm ci`, `npx cap sync`, Android Studio ile `npx cap open android`.
