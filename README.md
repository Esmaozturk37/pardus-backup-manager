# 🌷 Pardus Backup Manager 🦋

> Dosyalarım güvende olsun diye hazırladığım küçük yedekleme aracı. 💾

**Ders:** BLM0365 – Linux Araçları ve Kabuk Programlama  
**Dönem:** 2026–2027 Güz  
**Proje konusu:** 3.3 – Yedekleme ve Geri Yükleme Aracı

---

## 🌸 Merhaba!

Bu proje, Linux Araçları ve Kabuk Programlama dersi için hazırladığım dönem projesi. Bash kullanarak PARDUS üzerinde çalışabilecek bir yedekleme ve geri yükleme aracı geliştiriyorum.

Amacım, seçtiğim klasörlerin yedeğini kolayca alabilmek ve ihtiyaç duyduğumda bu yedekleri tekrar kullanabilmek. Programı yalnızca terminalden değil, grafik arayüz ve terminal menüsü üzerinden de kullanılabilecek şekilde hazırladım.

Uygulamayı Pardus GNU/Linux 25.2 (Yirmibeş) canlı oturumunda, VirtualBox üzerinde denedim. Yedek oluşturma, listeleme, geri yükleme, GUI, TUI, raporlama, log ve cron işlemlerini gerçek sistem üzerinde kontrol ettim. Denemeler sırasında aldığım ekran görüntülerini aşağıda paylaştım. 🌱

## 🧺 Program neler yapıyor?

- 🌷 Seçilen klasörü tarih ve saat bilgisi ekleyerek `.tar.gz` biçiminde yedekliyor.
- 🔎 Oluşturulan arşivin açılabilirliğini kontrol ediyor ve SHA-256 kontrol dosyası hazırlıyor.
- 📂 Alınan yedekleri listeliyor; dosya adlarını ve boyutlarını gösteriyor.
- 👀 Yedek dosyasının içeriğini görüntülüyor.
- ♻️ Seçilen yedeği istenen klasöre geri yüklüyor. Hedefte aynı isimli klasör varsa mevcut dosyaların üzerine yazmamak için işlemi durduruyor.
- 🧹 Yeni yedek alındığında azami yedek sayısını aşıyorsa en eski arşivleri ve SHA-256 dosyalarını otomatik kaldırıyor. Ayrıca belirlenen günden eski yedekler ayrı bir temizlik işlemiyle silinebiliyor.
- 📊 Disk ve inode kullanım bilgilerini içeren rapor oluşturuyor.
- ⏰ Rapor oluşturma görevini cron'a ekleyebiliyor veya kaldırabiliyor.
- 📝 Yapılan işlemleri ve hataları tarih-saat bilgisiyle log dosyasına yazıyor.
- ⚙️ Yedekleme konumu ve diğer ayarları `ayarlar.conf` dosyasından okuyor.

## 🪄 Üç farklı kullanım şekli

Programın temel işlemleri aynı Bash fonksiyonlarını kullanıyor. Kullanım şekli komut satırı parametresiyle seçiliyor.

| Kullanım | Açıklama | Komut |
|---|---|---|
| 🖥️ **GUI** | Zenity ile grafik arayüz | `./yedekleme.sh --gui` |
| 🪟 **TUI** | whiptail ile terminal menüsü | `./yedekleme.sh --tui` |
| ⌨️ **CLI** | Pencere açmadan komutla çalışma | `./yedekleme.sh --rapor` |

## 🌿 Kullanılan araçlar

- **Bash:** Programın ana dili
- **tar:** Klasörleri arşivleme ve geri yükleme
- **Zenity:** Grafik arayüz
- **whiptail:** Terminal arayüzü
- **cron / crontab:** Zamanlanmış görevler
- **coreutils, findutils, grep, gawk ve sed:** Dosya, dizin ve metin işlemleri
- **Git:** Geliştirme adımlarını takip etme

### Gerekli paketleri yükleme

PARDUS terminalinde aşağıdaki komut kullanılabilir:

```bash
sudo apt update
sudo apt install -y bash tar gzip coreutils findutils grep gawk sed zenity whiptail cron git
```

## 🐣 Kurulum

1. Depoyu klonla:

   ```bash
   git clone https://github.com/Esmaozturk37/pardus-backup-manager.git
   cd pardus-backup-manager
   ```

2. Betiklere çalıştırma izni ver:

   ```bash
   chmod +x yedekleme.sh test_et.sh test_cron.sh test_arayuz.sh test_tum.sh
   ```

3. İstersen `ayarlar.conf` dosyasındaki yedek konumunu, saklama süresini ve cron saatini düzenle.
4. Temel işlevleri kontrol etmek için test dosyasını çalıştır:

   ```bash
   ./test_et.sh
   ```

Tüm otomatik testleri birlikte çalıştırmak için `./test_tum.sh` komutunu kullanabilirsin. Temel test, azami yedek sayısı aşıldığında en eski arşivlerin ve SHA-256 dosyalarının otomatik kaldırıldığını, en yeni yedeklerin korunduğunu da kontrol eder. Test betikleri denemeler için geçici klasörler oluşturur; kişisel belgelerin üzerinde işlem yapmaz.

## 💻 Kullanım örnekleri

### 🖥️ Grafik arayüz (GUI)

```bash
./yedekleme.sh --gui
```

Zenity penceresinden yedek oluşturma, yedekleri listeleme, içerik görüntüleme, geri yükleme, eski yedekleri temizleme, rapor ve cron işlemlerine ulaşılabilir.

### 🪟 Terminal arayüzü (TUI)

```bash
./yedekleme.sh --tui
```

whiptail menüsü üzerinden temel işlemler terminal içinde yapılabilir.

### ⌨️ Komut satırı (CLI)

Aşağıdaki örnekler grafik pencere açmadan çalışır:

```bash
# Yardım ekranı
./yedekleme.sh --yardim

# Rapor oluşturma
./yedekleme.sh --rapor

# Belgeler klasörünün yedeğini alma
./yedekleme.sh --yedek-al "$HOME/Belgeler"

# Yedekleri listeleme
./yedekleme.sh --listele

# Bir yedeğin içeriğini görüntüleme
./yedekleme.sh --icerik "$HOME/PardusYedekleri/ARSIV_ADI.tar.gz"

# Yedeği seçilen klasöre geri yükleme
./yedekleme.sh --geri-yukle "$HOME/PardusYedekleri/ARSIV_ADI.tar.gz" "$HOME/GeriYuklenenler"

# 30 günden eski yedekleri onaylayarak silme
./yedekleme.sh --temizle 30 --force
```

**Küçük bir güvenlik notu:** CLI üzerinden eski yedekleri silmek için `--force` parametresi gerekiyor. GUI ve TUI tarafında da silme işleminden önce onay soruluyor.

## ⏰ Cron ile otomatik rapor

`ayarlar.conf` dosyasındaki `CRON_TAKVIMI` değeri varsayılan olarak `0 9 * * *`. Bu ayar raporun her gün saat 09.00'da oluşturulmasını sağlar.

```bash
# Rapor görevini crontab'a ekle
./yedekleme.sh --cron-ekle

# Bu uygulamaya ait görevi kaldır
./yedekleme.sh --cron-sil
```

Cron görevini ekleyip kaldırmak için sistemde `crontab` komutunun bulunması gerekir. Program kendi görevini ayırt etmek için `PARDUS_BACKUP_MANAGER_REPORT` etiketini kullanır.

## ⚙️ Ayar dosyası

Programın temel ayarları `ayarlar.conf` dosyasında bulunuyor:

| Ayar | Varsayılan değer | Ne işe yarıyor? |
|---|---|---|
| `YEDEK_DIZINI` | `~/PardusYedekleri` | Yedek arşivlerinin tutulduğu klasör |
| `RAPOR_DIZINI` | `~/PardusYedekleri/raporlar` | Sistem raporlarının kaydedildiği klasör |
| `LOG_DOSYASI` | `~/PardusYedekleri/uygulama.log` | İşlem ve hata kayıtlarının tutulduğu dosya |
| `SAKLAMA_GUNU` | `30` | Belirtilen günden eski yedeklerin otomatik temizlikte kullanılacak yaşı |
| `AZAMI_YEDEK_SAYISI` | `10` | Yeni yedek alındığında tutulacak en fazla arşiv sayısı; sınır aşılırsa en eski arşivler kaldırılır |
| `CRON_TAKVIMI` | `0 9 * * *` | Otomatik raporun çalışma zamanı |

Farklı bir ayar dosyası kullanmak gerekirse `PBM_CONFIG` ortam değişkeni kullanılabilir.

## 🗂️ Proje dosyaları

```text
pardus-backup-manager/
├── yedekleme.sh          # Ana Bash betiği (GUI, TUI ve CLI)
├── ayarlar.conf          # Yedekleme ve saklama ayarları
├── test_et.sh            # Temel işlev ve otomatik saklama testleri
├── test_cron.sh          # Cron testleri
├── test_arayuz.sh        # GUI ve TUI akış testleri
├── test_tum.sh           # Tüm testleri sırayla çalıştırır
├── ekran_goruntuleri/    # Pardus 25.2 testlerinden gerçek görüntüler
├── README.md             # Proje ve kullanım bilgileri
└── .gitignore            # Yedek, log ve geçici dosyaları Git dışında tutar
```

## ✅ Ödevde istenen özellikler

Aşağıdaki tabloyu hocamızın proje yönergesindeki zorunlu maddeleri takip etmek için hazırladım. Satır numaraları mevcut `yedekleme.sh` dosyasına göredir. Kod güncellendikçe bu numaraları son teslimden önce tekrar kontrol edeceğim.

| No | İstenen özellik | Projedeki karşılığı |
|---:|---|---|
| 1 | GUI, TUI ve CLI | GUI: `yedekleme.sh` 662–704; TUI: 725–766; CLI: 786–864 |
| 2 | Cron ile zamanlama | `yedekleme.sh` 499–605; ekleme: 548–578, kaldırma: 580–605 |
| 3 | Günlük (log) tutma | `yedekleme.sh` 26–35 (`log_yaz`, `hata_yaz`); işlem kayıtları 210–224, 363, 459, 572 ve 598 |
| 4 | Fonksiyon kullanımı | Örnek fonksiyonlar: `yedekleme.sh` 26, 59, 76, 173, 290, 366, 396, 431, 548, 580, 662, 725 ve 786 |
| 5 | Koşul ve döngüler | `if`: 64–74; `case`: 197–202 ve 670–704; `for`: 64–68, 383–393; `while`: 664 ve 727 |
| 6 | Bash dizisi | `yedekleme.sh` 60–61, 137–138, 369–370, 466 ve 500 |
| 7 | En az üç komutlu pipe zinciri | `yedekleme.sh` 141: `find | grep | sort`; 435: `find | wc | awk` |
| 8 | Düzenli ifade | `yedekleme.sh` 85, 141, 371 ve 489. satırlarda Bash regex / `grep -E` kullanımı |
| 9 | Ayar dosyası veya ortam değişkeni | `yedekleme.sh` 10–24; değerler `ayarlar.conf` dosyasından okunuyor |
| 10 | Hata kontrolü | `yedekleme.sh` 42–57 hata yakalama; 59–74 bağımlılık; 76–120 ayar; 768–784 parametre kontrolleri |

## 🌼 Ekran görüntüleri

Aşağıdaki görüntüleri Pardus GNU/Linux 25.2 (Yirmibeş) canlı oturumunda, VirtualBox üzerinde yaptığım denemeler sırasında aldım. Görüntülerde hem komut satırı çıktıları hem de Zenity ve whiptail arayüzleri yer alıyor.

### Yedek oluşturma ve listeleme

![Pardus üzerinde yedek oluşturma ve listeleme](ekran_goruntuleri/01-yedekolusturma-ve-listeleme.png)

### Yedek arşivinin içeriğini görüntüleme

![Yedek arşivinin içeriği](ekran_goruntuleri/02-yedekiceriginigörüntüleme.png)

### Yedeği geri yükleme ve dosyayı doğrulama

![Geri yüklenen dosyanın içeriği](ekran_goruntuleri/03-geri-yükleme-dogrulama.png)

### Grafik arayüz (Zenity)

![Zenity ana menüsü](ekran_goruntuleri/04-grafik-arayuz-zenity.png)

### Grafik arayüzde yedekleri listeleme

![Zenity yedek listesi](ekran_goruntuleri/05-gui-yedek-listesi.png)

### Terminal arayüzü (whiptail)

![Whiptail ana menüsü](ekran_goruntuleri/06-tui-terminal-arayuzu.png)

### Terminal arayüzünde yedekleri listeleme

![Whiptail yedek listesi](ekran_goruntuleri/07-tui-yedek-listesi.png)

### Sistem raporu oluşturma

![Sistem raporunun oluşturulması](ekran_goruntuleri/08-sistem-raporu-olusturma.png)

### Sistem raporunun içeriği

![Sistem raporunun içeriği](ekran_goruntuleri/08-sistem-raporu-icerigi.png)

### İşlem ve hata kayıtları

![Uygulama log kayıtları](ekran_goruntuleri/09-log-kayitlari.png)

### Cron görevini ekleme

![Cron görevini ekleme](ekran_goruntuleri/10-cron-gorevı-ekleme.png)

### Cron görevini kaldırma

![Cron görevini kaldırma](ekran_goruntuleri/11-cron-gorevı-kaldırma.png)

### Otomatik testlerin sonucu

![Otomatik test sonuçları](ekran_goruntuleri/12-tüm-otomatik-testler.png)
### Azami yedek sayısı ve otomatik temizleme testi

Yeni yedek alındığında belirlenen arşiv sayısı aşıldığında en eski yedeklerin ve SHA-256 dosyalarının otomatik kaldırıldığını, en yeni yedeklerin korunduğunu test ettim.

![Azami yedek sayısı testi](ekran_goruntuleri/13-azami-yedek.sayisi.png)

## 🎬 Tanıtım videosu

Ders yönergesine uygun olarak 17 dakika uzunluğunda, sesli anlatımlı proje tanıtım videosu hazırladım. Videoda programın kurulumu, temel yedekleme ve geri yükleme işlemleri, raporlama, otomatik görev yönetimi ve üç kullanım arayüzü tanıtılmaktadır.

**YouTube bağlantısı:** https://youtu.be/0Y0lB1ZXfVE

## 🛡️ Dikkat ettiğim güvenlik noktaları

- Kök dizinin (`/`) yedeklenmesine izin verilmiyor.
- Yedek klasörünün kaynak klasörün içinde olması engelleniyor.
- Geri yükleme öncesinde arşivin açılabilirliği ve varsa SHA-256 bilgisi kontrol ediliyor.
- Arşivde mutlak yol veya `..` yol bileşeni varsa geri yükleme durduruluyor.
- Hedefte aynı isimli klasör bulunursa mevcut dosyaların üzerine yazılmıyor.
- CLI üzerinden silme işleminde `--force` parametresi isteniyor.

## 🌱 Geliştirme notu

Projeyi adım adım geliştiriyorum. Yeni bir özellik eklediğimde veya bir hatayı düzelttiğimde değişikliği test edip ne yaptığımı açıklayan bir Git commit'i oluşturmaya dikkat ediyorum. Böylece proje sürecini GitHub geçmişinden de takip edebilmek mümkün oluyor.

---


