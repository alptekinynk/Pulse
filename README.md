# Pulse · macOS SSH yöneticisi

Sunucularınızı müşteri ve cluster bazında düzenleyin. Bir grubu tek seferde açın ve **Ortak yaz** ile aynı komutu seçtiğiniz terminallerde çalıştırın.

![Pulse’ta Atlas müşterisinin API grubunu açma ve üç terminalde aynı anda hostname ve uptime komutlarını çalıştırma](docs/pulse-demo.gif)

*Demodaki makineler, IP adresleri ve terminal çıktıları örnektir.*

Repoyu klonladıysanız [kaynaktan kurulum](#kaynaktan-kurulum) adımlarını izleyin. Hazır bir DMG indirdiyseniz [DMG ile kurulum](#dmg-ile-kurulum) bölümüne geçin.

## Kaynaktan kurulum

Pulse, macOS 13 ve üzerindeki Apple Silicon ve Intel Mac’ler için derlenir. Projeyi yazma izniniz olan herhangi bir klasörde tutabilirsiniz.

### 1. Geliştirme araçlarını hazırlayın

Terminal’i açın. Apple Command Line Tools yüklü değilse aşağıdaki komutu çalıştırın ve açılan pencerede kurulumu tamamlayın.

```bash
xcode-select --install
```

Node.js ve npm yüklü değilse [Node.js LTS yükleyicisini](https://nodejs.org/en/download) kullanın. Homebrew kullanıyorsanız bunun yerine `brew install node` çalıştırabilirsiniz.

Devam etmeden önce aşağıdaki komutların sürüm bilgisi gösterdiğini kontrol edin.

```bash
git --version
swiftc --version
node --version
npm --version
```

### 2. Repoyu klonlayın

Repoyu zaten klonladıysanız Terminal’de `build.sh` dosyasının bulunduğu klasöre geçin ve 3. adımdan devam edin. İlk kez indiriyorsanız şu komutları çalıştırın.

```bash
mkdir -p ~/Developer
cd ~/Developer
git clone https://github.com/alptekinynk/Pulse.git
cd Pulse
```

### 3. Pulse’u derleyin

```bash
bash build.sh
```

İlk derlemede betik, bağımlılıkları `npm ci --ignore-scripts` ile indirir. Bu aşamada internet bağlantısı gerekir. Derleme tamamlandığında proje klasöründe `Pulse.app` oluşur.

### 4. Uygulamalar klasörüne kurun

Aşağıdaki komutla proje klasörünü Finder’da açın.

```bash
open .
```

`Pulse.app` dosyasını **Uygulamalar** klasörüne sürükleyin. Ardından Spotlight’ta (⌘ Boşluk) **Pulse** aratıp açın. Uygulamayı taşımadan denemek için proje klasöründe `open ./Pulse.app` çalıştırabilirsiniz.

İlk deneme için **3 terminal aç** düğmesine tıklayın. Üç yerel kabuk açıldığında [ortak yazmayı](#ortak-yazma) deneyebilir veya [ilk SSH bağlantınızı](#ilk-bağlantı) kurabilirsiniz.

## DMG ile kurulum

Paket macOS 13 ve üzeri için Apple Silicon ve Intel sürümlerini içerir. Çalıştırmak için Node.js veya Xcode gerekmez.

1. Pulse açık ise oturumlarınızı tamamlayıp uygulamayı kapatın.
2. `Pulse-1.0-universal.dmg` dosyasını açın ve Pulse uygulamasını Applications klasörüne sürükleyin.
3. Disk görüntüsünü çıkarın ve Uygulamalar klasöründen Pulse’u açın.

Bu sürüm yerel imzalıdır. Apple Developer ID imzası ve noter onayı bulunmadığı için macOS internetten indirilen kopyanın açılmasını engelleyebilir.

## İlk bağlantı

1. ⌘N ile ad, müşteri, cluster ve adresi girin. **Kayıt seç…** ile ortak bir kimlik bilgisi seçin veya kullanıcı adını elle girin. Elle girişte parola isteğe bağlıdır.
2. Sol listeden makineye tıklayın. SSH ilk bağlantıda anahtar izi sorarsa onaylamadan önce sunucu yöneticisinden doğrulayın.
3. OpenSSH, mevcut SSH yapılandırmanızı ve anahtarlarınızı kullanır. SSH parola istediğinde panel başlığındaki **Parola** düğmesi kayıtlı parolayı yalnız o oturuma yollar. İstemin doğru makineye ait olduğunu kontrol edin. Düğme yalnızca terminal yankısı kapalı ve satır modu açıkken çalışır. Bu kontrol istemin kimliğini doğrulayamaz.
4. ⌘K ile arayın. Enter ilk sonucu açar. Yıldız favoriye ekler, ⧉ adresi kopyalar, ••• kaydı düzenler. Müşteri sekmeleri envanteri filtreler. Açık terminaller sekme değişiminde görünür kalır.
5. Cluster yanındaki ▷ ile filtreye uyan makineleri topluca açın. **Düzen** ile ızgara ve yan yana görünüm arasında geçin. ⌘T yeni yerel zsh açar. Paneli × ile kapatın. ⌘W ana pencereyi kapatır.

## Kimlik bilgileri

Sol menüde **Kimlik bilgileri → Yeni kayıt** ile bir kayıt adı, SSH kullanıcı adı ve parola kaydedin. Liste tüm müşteriler için ortaktır. Makine eklerken veya düzenlerken **Kayıt seç…** ile ad ya da kullanıcı adına göre arayın. Buradan da yeni kayıt oluşturabilirsiniz. Yeni kayıt hemen kasaya kaydedilir; makineyle bağlantısı makineyi kaydettiğinizde kurulur.

**Düzenle** ile yapılan değişiklikler bağlı tüm makinelerde geçerli olur. Bu işlem sunucudaki parolayı değiştirmez. Kullanıcı adını değiştirdiyseniz açık SSH oturumlarına yeniden bağlanın. Kullanımdaki bir kaydı silmek için önce ilgili makinelerde **Elle gir** seçeneğine geçin veya başka bir kayıt seçin.

Mevcut makineler kendi giriş bilgilerini korur. İlk kayıtta kasa yeni biçime geçer; eski Pulse sürümleri bu biçimi açamaz.

## Ortak yazma

Ana ekrandan **3 terminal aç** ile üç yerel oturum deneyebilirsiniz. SSH oturumlarında önce tek tek oturum açın. Hedef panellerin sol üst kutularını işaretleyin, **Ortak yaz** veya ⌘⇧B ile listeyi doğrulayın. Seçili bir panelde `hostname` yazın ve Enter'a basın. Her terminal çıktıyı ayrı gösterir. ⌘⇧B ile durdurun.

Yayın, seçili panellerden girilen tuşları ve yapıştırılan metni iletir. Oturumların aynı komut satırında, dizinde veya yetki düzeyinde olduğunu denetlemez. Parola girmeden önce yayını durdurun. Seçim değişimi, yeni oturum, oturum sonlanması veya uygulamadan ayrılma yayını durdurur.

## Yerel veriler

Envanter ve parolalar `~/Library/Application Support/PulseSSH/vault.bin` dosyasında AES-256-GCM ile şifrelenir. Rastgele anahtar bu Mac'in Anahtar Zinciri'nde `local.pulse.sshmanager` servisi altında saklanır. Kasa dosyası tek başına geri yükleme için yeterli değildir. Anahtar silinirse veriler kurtarılamaz. Uygulama açıldığında kasa bellekte çözülür. Mac'inizi açık ve kilitsiz bırakmayın.

Pulse terminal çıktılarını dosyaya kaydetmez. Yerel ve uzak kabukların geçmiş dosyaları, SSH known_hosts kayıtları ve pano kendi ayarlarına tabidir. SSH ayarlarında tanımlı proxy ve diğer bağlantı kuralları geçerlidir.

## Derlemeyi test etme

Derleme sonrasında, uygulamayı taşımadan önce proje klasöründe isteğe bağlı olarak şu testi çalıştırabilirsiniz.

```bash
./Pulse.app/Contents/MacOS/Pulse --self-test
```

Test geçici bir kasa ve üç yerel zsh oturumu kullanır. Uzak SSH sunucusu gerektirmez. Başarılı olduğunda Terminal’de `Vault PASS` ve `PASS` görünür. Uygulamayı yeniden derlediğinizde yerel imza değişebilir ve Anahtar Zinciri yeniden izin isteyebilir.

## DMG oluşturma

Proje kökünde `bash package-dmg.sh` çalıştırın. Betik ayrı bir klasörde iki mimari için derleme yapar, disk görüntüsünü doğrular ve SHA-256 dosyasını üretir. GitHub Releases için `dist/` içindeki DMG ve yanındaki `.sha256` dosyasını birlikte yükleyin. Bu dizin Git takibinin dışındadır.

İki dosya aynı klasördeyken o klasörde `shasum -a 256 -c Pulse-1.0-universal.dmg.sha256` ile bütünlüğü kontrol edebilirsiniz.
