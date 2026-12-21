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

1. **Ayarlar → Müşteriler → Müşteri ekle** ile müşteriyi oluşturun. **Bağlantılara dön** ile ana ekrana geçin. ⌘N ile makine adı ve adresini girin, müşteri ve rolü seçin. **Kayıt seç…** ile ortak bir kimlik bilgisi seçin veya oluşturun.
2. Sol listeden makineye tıklayın. SSH ilk bağlantıda anahtar izi sorarsa onaylamadan önce sunucu yöneticisinden doğrulayın.
3. OpenSSH mevcut SSH yapılandırmanızı ve anahtarlarınızı kullanır. İlk iki dakika içinde kayıtla eşleşen standart SSH parola istemine Pulse bir kez otomatik yanıt verir. Başarısız denemelerde, farklı istemlerde, ek doğrulama veya anahtar parolası gerektiğinde terminalde elle giriş yapın.
4. ⌘K ile arayın. Enter ilk sonucu açar. Yıldız favoriye ekler, ⧉ adresi kopyalar, ••• kaydı düzenler. Müşteri sekmeleri envanteri filtreler. Açık terminaller sekme değişiminde görünür kalır.
5. Cluster yanındaki ▷ ile filtreye uyan makineleri topluca açın. **Düzen** ile ızgara ve yan yana görünüm arasında geçin. ⌘T yeni yerel zsh açar. Paneli × ile kapatın. ⌘W ana pencereyi kapatır.

## Müşteriler, roller ve cluster’lar

Sol menüden **Ayarlar**’ı seçin veya ⌘, tuşlarına basın. Açık terminaller çalışmaya devam eder, ortak yazma durur. **Bağlantılara dön** veya Esc ile aynı müşteri ve terminal düzenine dönün.

**Ayarlar** içinden müşterileri, rolleri ve müşteriye bağlı cluster’ları yönetin. Yeni rol oluştururken **Cluster’a bağlı rol** seçeneğini işaretlerseniz makine formunda cluster seçimi gerekir. Müşteri ve cluster alanlarının yanındaki **＋** ile formdan ayrılmadan kayıt ekleyebilirsiniz. Ad değişikliği bağlı makineleri de günceller. Kullanılan roller ve cluster’lar tek başına silinemez.

**Ayarlar → Müşteriler → Düzenle → Sil** müşteriyi, o müşterinin makinelerini ve cluster’larını birlikte siler. Onay penceresinde bağlı kayıt sayılarını kontrol edin. İşlem geri alınamaz. Ortak kimlik bilgileri, roller ve diğer müşteriler korunur. Açık oturumlar devam eder.

**Kubernetes Node** sistem rolünde cluster, Master veya Worker ve node numarası seçin. Pulse sıfırdan başlayarak aynı cluster ve node tipi için ilk boş numarayı önerir. Envanterde önce master’lar, sonra worker’lar numara sırasıyla görünür. Cluster’a bağlı olmayan makineler rol altında listelenir.

## Kimlik bilgileri

**Ayarlar → Kimlik bilgileri → Kimlik bilgisi ekle** ile bir kayıt adı, SSH kullanıcı adı ve parola kaydedin. Liste tüm müşteriler için ortaktır. Makine eklerken veya düzenlerken **Kayıt seç…** ile ad ya da kullanıcı adına göre arayın. Buradan da yeni kayıt oluşturabilirsiniz. Yeni kayıt hemen kasaya kaydedilir; makineyle bağlantısı makineyi kaydettiğinizde kurulur.

Göz düğmesi yazdığınız parolayı gösterir veya gizler. Kayıtlı parolayı görmek için düzenleme ekranında parola alanı boşken göz düğmesine basın ve Touch ID veya Mac parolasıyla doğrulayın. Pulse odağı kaybedince parola gizlenir.

**Düzenle** ile yapılan değişiklikler bağlı tüm makinelerde geçerli olur. Bu işlem sunucudaki parolayı değiştirmez. Kullanıcı adını değiştirdiyseniz açık SSH oturumlarına yeniden bağlanın. Kullanımdaki bir kaydı silmek için önce ilgili makinelerde başka bir kayıt seçin.

`sudo` parola istediğinde ortak yazmayı durdurun ve doğru panelde **Parola** düğmesine basın. Parola yalnız o oturuma, ek onay olmadan gönderilir. Pulse yaygın parola istemlerini tanır ancak istemin kaynağını doğrulayamaz. Tanımadığınız bir isteme parola göndermeyin.

Mevcut makineler kendi giriş bilgilerini korur. İlk kayıtta kasa yeni biçime geçer; eski Pulse sürümleri bu biçimi açamaz.

## Terminal seçimi ve ortak yazma

**Tümünü seç** ile tüm panelleri, sol üst kutularla tek tek panelleri seçin. **Seçilenleri kapat** ile listeyi bir kez onaylayarak topluca kapatın. **Seçimi kaldır** tüm kutuları temizler.

Ana ekrandan **3 terminal aç** ile üç yerel oturum deneyebilirsiniz. SSH oturumlarında önce tek tek oturum açın. Hedef panellerin sol üst kutularını işaretleyin, **Ortak yaz** veya ⌘⇧B ile listeyi doğrulayın. Seçili bir panelde `hostname` yazın ve Enter'a basın. Her terminal çıktıyı ayrı gösterir. ⌘⇧B ile durdurun.

Yayın, seçili panellerden girilen tuşları ve yapıştırılan metni iletir. Oturumların aynı komut satırında, dizinde veya yetki düzeyinde olduğunu denetlemez. Parola girmeden önce yayını durdurun. Seçim değişimi, yeni oturum, oturum sonlanması veya uygulamadan ayrılma yayını durdurur.

## Veri aktarımı ve işlem geçmişi

**Ayarlar → Veri aktarımı → Dışa aktar** ile başka bir Pulse kurulumunda açılabilen `.pulse` dosyası oluşturun.

- **Tümü** müşterileri, cluster’ları, rolleri, makineleri, favorileri ve parolalarıyla birlikte kimlik bilgilerini içerir. Eski makineye özel parolalar da aktarılır.
- **Özel** ile sırayla kimlik bilgilerini, müşterileri ve makineleri seçin. Seçili kimlik bilgileri, onları kullanan bir makine seçmeseniz de paylaşılır. Yalnızca seçili makinelerin gerektirdiği roller ve cluster’lar eklenir. Seçmediğiniz kimlik bilgileri ve eski makineye özel parolalar paylaşılmaz. İlgili makineler kullanıcı adı ve parola olmadan aktarılır. Bu makineleri açmadan önce **Kimlik seç** üzerinden bir kayıt bağlayın.

**Dosya parolası isteğe bağlıdır. Boş bırakırsanız dosyayı alan herkes içindeki parolaları okuyabilir.** Kayıtlı parolaları dışa aktaran kişi Mac’te kimliğini doğrular. Dosya parolası belirlerseniz dosya AES-256-GCM ile şifrelenir; alıcının dosyayı açabilmesi için parolayı ayrı bir kanaldan paylaşın.

**Ayarlar → Veri aktarımı → İçe aktar** ile güvendiğiniz bir `.pulse` dosyasını seçin. Önizlemede makineleri ve çakışma sayılarını kontrol edin. Varsayılan seçenek mevcut kayıtları korur. Aynı adlı kimlik bilgisinin içeriği farklıysa yeni makineye yerel parola bağlanmaz. **Güncelle** eşleşen kayıtları değiştirir; ortak kimlik bilgilerini kullanan tüm makineler etkilenebilir. **Kopya olarak ekle** çakışan müşterileri ve kimlik bilgilerini yeni adlarla oluşturur. Dosya boyutu sınırı 32 MB’tır.

**Ayarlar → İşlem geçmişi** başarılı kayıt değişikliklerini ve aktarımları tarih sırasıyla gösterir. Geçmiş yerel şifreli kasada tutulur, parola alanlarını içermez ve aktarım dosyasına eklenmez.

## Yerel veriler

Envanter ve parolalar `~/Library/Application Support/PulseSSH/vault.bin` dosyasında AES-256-GCM ile şifrelenir. Rastgele anahtar bu Mac'in Anahtar Zinciri'nde `local.pulse.sshmanager` servisi altında saklanır. Kasa dosyası tek başına geri yükleme için yeterli değildir. Anahtar silinirse veriler kurtarılamaz. Uygulama açıldığında kasa bellekte çözülür. Mac'inizi açık ve kilitsiz bırakmayın.

Pulse terminal çıktılarını dosyaya kaydetmez. Yerel ve uzak kabukların geçmiş dosyaları, SSH known_hosts kayıtları ve pano kendi ayarlarına tabidir. SSH ayarlarında tanımlı proxy ve diğer bağlantı kuralları geçerlidir.

## Derlemeyi test etme

Derleme sonrasında, uygulamayı taşımadan önce proje klasöründe isteğe bağlı olarak şu testi çalıştırabilirsiniz.

```bash
./Pulse.app/Contents/MacOS/Pulse --self-test
```

Test geçici bir kasa ve üç yerel zsh oturumu kullanır. Uzak SSH sunucusu gerektirmez. Başarılı olduğunda Terminal’de `Transfer PASS`, `Vault PASS` ve `PASS` görünür. Uygulamayı yeniden derlediğinizde yerel imza değişebilir ve Anahtar Zinciri yeniden izin isteyebilir.

## DMG oluşturma

Proje kökünde `bash package-dmg.sh` çalıştırın. Betik ayrı bir klasörde iki mimari için derleme yapar, disk görüntüsünü doğrular ve SHA-256 dosyasını üretir. GitHub Releases için `dist/` içindeki DMG ve yanındaki `.sha256` dosyasını birlikte yükleyin. Bu dizin Git takibinin dışındadır.

İki dosya aynı klasördeyken o klasörde `shasum -a 256 -c Pulse-1.0-universal.dmg.sha256` ile bütünlüğü kontrol edebilirsiniz.
