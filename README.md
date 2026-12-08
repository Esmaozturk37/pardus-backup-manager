# Pardus Backup Manager

Pardus üzerinde Bash ile geliştirilen yedekleme ve geri yükleme aracıdır. Proje, Linux Araçları ve Kabuk Programlama dersi dönem projesi kapsamında geliştirilmektedir.

## Projenin amacı

Kullanıcının seçtiği dizinleri tarih-saat bilgisi içeren `.tar.gz` arşivleri olarak yedeklemek, yedekleri listelemek, arşiv bütünlüğünü kontrol etmek ve ilerleyen geliştirme aşamalarında geri yükleme, eski yedek temizliği, raporlama, cron, GUI ve TUI özelliklerini sunmak.

## İlk geliştirme aşaması

- Bash betiği ve ayar dosyası oluşturuldu.
- Yardım ekranı eklendi.
- Gerekli temel komutların varlığı kontrol ediliyor.
- Seçilen dizin `.tar.gz` olarak yedekleniyor.
- Arşiv açılabilirlik kontrolünden geçiriliyor.
- SHA-256 kontrol dosyası oluşturuluyor.
- Yedekler listelenebiliyor.
- İşlem ve hata kayıtları tarih bilgisiyle tutuluyor.

## Kullanım

```bash
chmod +x yedekleme.sh
./yedekleme.sh --yardim
./yedekleme.sh --yedek-al "$HOME/Belgeler"
./yedekleme.sh --listele
```

## Ayarlar

`ayarlar.conf` dosyasından yedek dizini, rapor dizini, log dosyası, saklama süresi ve cron zamanlaması yönetilir.

## Geliştirme notu

Bu depo aşamalı olarak geliştirilecektir. Her anlamlı özellik eklendiğinde test edilip açıklayıcı bir Git commit'i oluşturulacaktır. README, tüm özellikler tamamlandığında dosya ve satır numaralarını içeren zorunlu özellik tablosu, kurulum adımları ve ekran görüntüleriyle güncellenecektir.
