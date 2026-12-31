# کتابخانه‌ها و مجوزهای شخص ثالث

SpiraZip از سه کتابخانهٔ متن‌باز SwiftPM استفاده می‌کند. هیچ‌یک از آن‌ها کد تبلیغاتی، ردیابی یا شبکه ندارند.

| کتابخانه | نسخهٔ پین‌شده | محصول SwiftPM | کاربرد در SpiraZip | مجوز |
|---|---|---|---|---|
| [ZipArchive/ZipArchive](https://github.com/ZipArchive/ZipArchive) (`SSZipArchive`) | `from: 2.4.2` | `ZipArchive` | ساخت ZIP با AES-256 و استخراج کامل ZIP | MIT |
| [mtgto/Unrar.swift](https://github.com/mtgto/Unrar.swift) | `from: 0.6.0` | `Unrar` | استخراج RAR4 و RAR5 (فقط استخراج) | Swift wrapper: MIT · کتابخانهٔ UnRAR: مجوز RARLAB (فقط استخراج) |
| [matteo-pacini/libarchive-for-swift](https://github.com/matteo-pacini/libarchive-for-swift) | `exactVersion: 1.0.0` | `libarchive` (C API) | 7Z، TAR و همهٔ قالب‌های دیگر: فهرست، استخراج، تست و ساخت | MIT |

## اجزای داخل libarchive.xcframework (نسخهٔ 1.0.0)

| کتابخانه | نسخه | مجوز |
|---|---|---|
| libarchive | 3.8.7 | BSD جدید |
| zlib | 1.3.2 | zlib |
| bzip2 | 1.0.8 | BSD-style |
| xz (liblzma) | 5.8.3 | مالکیت عمومی (کتابخانه) |
| zstd | 1.5.7 | BSD |
| lz4 | 1.10.0 | BSD 2-Clause |

متن کامل مجوزها در مخزن‌های اصلی و در پوشهٔ `ThirdPartyLicenses` مخزن `libarchive-for-swift` موجود است.

## نکته‌های صادقانه دربارهٔ قالب‌ها

- **RAR:** فقط استخراج و تست پشتیبانی می‌شود. ساخت آرشیو RAR به‌دلیل مجوز RARLAB در این برنامه وجود ندارد.
- **رمزگذاری در ساخت:** فقط برای ZIP (AES-256) فعال است. ساخت 7Z، TAR، TAR.GZ، TAR.BZ2، TAR.XZ و TAR.ZST رمزگذاری ندارد و در رابط کاربری هم همین صادقانه گفته می‌شود.
- **رمزگذاری در خواندن:** ZIP (PKWARE سنتی و WinZip AES)، RAR (رمز فایل و رمز سرصفحه) و 7Z رمزگذاری‌شده پشتیبانی می‌شوند.
- **RAR چندجلدی:** با باز کردن جلد اول (`.part1.rar` یا `.rar` کنار `.r00`) پشتیبانی می‌شود؛ اگر جلد دنباله باز شود، SpiraZip خودش جلد اول را در همان پوشه پیدا می‌کند.
- **7Z چندجلدی (`.7z.001`):** فقط جلد اول به‌عنوان آرشیو 7Z کامل خوانده می‌شود؛ پیوند خودکار جلدها در این نسخه انجام نمی‌شود.
- **پیوندهای نمادین:** هنگام استخراج ساخته نمی‌شوند و شمرده می‌شوند تا خارج شدن از پوشهٔ مقصد ممکن نباشد.
