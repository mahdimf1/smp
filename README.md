# Server Manager Pro (`smp`)

**ابزار مدیریت حرفه‌ای سرور لینوکس** — منوی تعاملی (TUI) + دستورات CLI  
طراحی و توسعه: [mahdimf1](https://github.com/mahdimf1)

[![License](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Linux-green.svg)](#)
[![Shell](https://img.shields.io/badge/shell-Bash-4EAA25.svg)](#)

---

## معرفی

`smp` یک جعبه‌ابزار همه‌کاره برای ادمین‌های سرور است؛ مخصوص محیط‌هایی که با محدودیت شبکه، رجیستری Docker و نیاز به DNS پایدار سروکار دارند. به‌جای ده‌ها اسکریپت پراکنده، یک فرمان واحد دارید:

```bash
smp
```

نسخهٔ ۲ با معماری ماژولار نوشته شده: تغییرات خطرناک سیستم (DNS، apt، Docker) با **بکاپ، dry-run و تأیید صریح** انجام می‌شوند — نه با `sed` کور روی کل سیستم.

---

## قابلیت‌ها

| ماژول | کارها |
|--------|--------|
| **منابع سیستم** | CPU از `/proc/stat`، حافظه، دیسک، ترافیک شبکه، Top پروسس‌ها |
| **DNS** | لیست ایران / تحریم‌شکن، رتبه‌بندی سرعت، اعمال امن بدون قطع `systemd-resolved` |
| **آینهٔ بسته‌ها** | انتخاب سریع‌ترین آرشیو Ubuntu/Debian؛ **پاکت security دست‌نخورده می‌ماند** |
| **Docker** | نصب آنلاین یا **آفلاین از `.deb`های داخل `vendor/`**، آینهٔ رجیستری با merge روی `daemon.json` |
| **پروکسی Xray** | دریافت لینک `vless` / `vmess` / `trojan` / `ss`، اجرای `teddysun/xray` در Docker، اتصال پروکسی به Docker daemon |
| **سرویس‌ها** | start/stop/restart با هشدار برای واحدهای حیاتی (مثل SSH) |
| **شبکه و لاگ** | اینترفیس، پورت‌ها، ping، traceroute، journal و خطاها |
| **نصب** | نصب سیستم‌wide به‌صورت فرمان `smp` |

---

## نصب سریع

### از همین مخزن

```bash
git clone https://github.com/mahdimf1/smp.git
cd smp
sudo ./smp --yes install
smp
```

پس از نصب، بسته در `/opt/server-manager-pro` قرار می‌گیرد و لینک `/usr/local/bin/smp` ساخته می‌شود.

### بدون نصب سیستم‌wide

```bash
cd smp
./smp                 # منوی تعاملی
./smp resources       # یا هر زیر‌فرمان CLI
```

---

## استفادهٔ CLI

```bash
smp                          # منوی کامل
smp resources
smp dns show | set-iran | set-tahrim | restore
smp pkg update
smp docker install | install-offline | mirrors | ps
smp proxy set-link 'vless://...' | status | docker-on | docker-off
smp install | uninstall | install-status
smp --dry-run pkg update     # فقط پیش‌نمایش
smp --yes dns set-iran       # بدون تأیید تعاملی
```

پرچم‌های سراسری: `--dry-run` · `--yes` / `-y` · `--no-color`

---

## ساختار پروژه

```text
smp/
├── smp                      # نقطهٔ ورود اصلی
├── server_manager_pro.sh    # لانچر سازگار
├── lib/                     # ماژول‌های Bash + پارسر لینک Xray
├── data/                    # لیست DNS، آینه‌ها، دامنه‌های تست
└── vendor/                  # منابع آفلاین
    ├── docker-deb/          # بسته‌های Docker CE (Ubuntu 22.04 amd64)
    └── images/              # teddysun/xray و alpine (docker load)
```

جزئیات منابع آفلاین: [`vendor/README.md`](vendor/README.md)

---

## پروکسی Docker و `ghcr.io`

اگر pull از GitHub Container Registry روی سرور timeout یا `connection refused` می‌دهد:

1. در منو: **Proxy → Set share link** (لینک Xray معتبر)
2. **Enable Docker daemon proxy**
3. سپس `docker pull` یا آپدیت پنل‌هایی مثل wg-mate

> **توجه:** DNS تحریم‌شکن سیستم‌wide روی سرور می‌تواند `ghcr.io` را به IP پروکسی اشتباه بفرستد. برای سرور، DNS عمومی + پروکسی Docker معمولاً پایدارتر است.

---

## نکات ایمنی (نسخهٔ ۲)

- بازنویسی کامل `daemon.json` انجام نمی‌شود؛ فقط `registry-mirrors` merge می‌شود.
- `systemd-resolved` disable نمی‌شود؛ در صورت امکان از drop-in استفاده می‌شود.
- `docker system prune -a` در منو نیست.
- بکاپ‌ها در `/var/backups/server-manager-pro` ثبت می‌شوند.

---

## پیش‌نیازها

- لینوکس با Bash ۴+
- برای ماژول Docker / Proxy: Docker در حال اجرا
- برای نصب آفلاین Docker: خانوادهٔ `apt` (Debian/Ubuntu) و فایل‌های `vendor/docker-deb/`
- اختیاری: `jq`، `dig`، `python3`، `curl` (در صورت نبود، در محیط apt قابل نصب خودکارند)

---

## مشارکت و پشتیبانی

ایده‌ها، باگ و Pull Request در همین مخزن پذیرفته می‌شود:

**https://github.com/mahdimf1/smp**

سازنده: **mahdimf1**

---

## مجوز

این پروژه تحت مجوز MIT منتشر می‌شود. استفاده، تغییر و توزیع آزاد است؛ ذکر منبع و حفظ کپی‌رایت توصیه می‌شود.
