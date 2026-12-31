# SpiraZip

**مدیریت فایل و آرشیو برای iPhone، شبیه ZArchiver ولی بومی، تمیز و کاملاً آفلاین.**

SpiraZip یک برنامهٔ native SwiftUI برای iOS 17 و بالاتر است: پوشه‌ها را مرور می‌کند، داخل آرشیوها را بدون استخراج نشان می‌دهد، ZIP با AES-256 می‌سازد، RAR و 7Z و TAR را باز می‌کند و هیچ داده‌ای را به اینترنت نمی‌فرستد. نه تبلیغ، نه ردیابی، نه ابر.

کنار [spirakey](https://github.com/mr1time57/Keyboard) ساخته شده است: همان چشمهٔ فارسی راست‌به‌چپ، همان تمیزکاری، بدون هیچ وابستگی به سرور.

## نگاه کلی (English)

SpiraZip is a native, Persian-first (RTL) iOS file & archive manager in SwiftUI, inspired by ZArchiver. It browses the app's Documents folder (exposed in the Files app as **On My iPhone › SpiraZip**), peeks inside archives without extracting, extracts with Zip-Slip protection, creates ZIP/7Z/TAR archives with optional AES-256 encryption (ZIP), and opens archives from Files, Safari, Telegram or Mail via "Open in SpiraZip". Zero ads, zero tracking, zero network code.

## امکانات

- **مرورگر فایل:** نوار مسیر (breadcrumb)، جست‌وجوی زنده با یکسان‌سازی «ی/ک» عربی و فارسی، مرتب‌سازی بر اساس نام/تاریخ/حجم/نوع، نمای فهرستی و شبکه‌ای، نمایش فایل‌های مخفی، انتخاب چندتایی، Pull to Refresh.
- **عملیات فایل:** پوشهٔ جدید، فایل متنی جدید، تغییر نام (با میان‌بر یک‌ضربه‌ای `.zip` ↔ `.ipa` وقتی بسته `Payload/*.app` دارد)، کپی، جابه‌جایی، حذف با تأیید، اشتراک‌گذاری، پیش‌نمایش QuickLook، اطلاعات فایل با SHA-256 و MD5 و مجوز POSIX.
- **ورود فایل:** از Files یا iCloud Drive با `fileImporter` و کپی امن به پوشهٔ جاری.
- **کاوشگر آرشیو (بدون استخراج):** مرور پوشه‌های تودرتو، حجم اصلی و فشرده و درصد کاهش حجم، قفل برای مدخل‌های رمزدار، جست‌وجو در کل آرشیو، استخراج یک فایل یا انتخاب چندتایی، استخراج همه به پوشهٔ هم‌نام یا همین پوشه یا پوشهٔ دلخواه، تست سالم‌بودن، پیش‌نمایش فایل داخل آرشیو.
- **رمز:** پرسش رمز با نمایش/پنهان‌سازی، تشخیص رمز نادرست و تلاش دوباره.
- **ساخت آرشیو:** ZIP (با AES-256 اختیاری)، 7Z، TAR، TAR.GZ، TAR.BZ2، TAR.XZ، TAR.ZST؛ چهار سطح فشرده‌سازی (بدون فشرده‌سازی، سریع، معمولی، حداکثر)؛ برگهٔ پیشرفت زنده با نام فایل جاری، درصد، بایت‌ها و دکمهٔ لغو.
- **امنیت:** محافظت کامل در برابر Zip Slip (حذف `..`، مسیر مطلق، حرف درایو ویندوز، بایت صفر و بک‌اسلش)، کنترل خروج پیوند نمادین، عدم ساخت پیوند نمادین هنگام استخراج، بدون هیچ درخواست شبکه.

## قالب‌ها

| کار | قالب‌ها |
|---|---|
| ساخت | ZIP (AES-256 اختیاری)، 7Z، TAR، TAR.GZ، TAR.BZ2، TAR.XZ، TAR.ZST |
| استخراج و کاوش | ZIP، IPA، RAR (RAR4 و RAR5، رمزدار)، 7Z، TAR، TAR.GZ/TGZ، TAR.BZ2/TBZ2، TAR.XZ/TXZ، TAR.ZST/TZST، TAR.LZ4، ISO، CAB، CPIO، AR، و فایل‌های تک‌فشرده GZ/BZ2/XZ/ZST/LZ4 |
| تست سالم‌بودن | ZIP، RAR، 7Z و همهٔ قالب‌های TAR و تک‌فشرده |

نکته‌های صادقانه:

- RAR فقط استخراج می‌شود (ساخت RAR به‌دلیل مجوز RARLAB ممکن نیست).
- رمزگذاری هنگام **ساخت** فقط برای ZIP (AES-256) است. قالب‌های TAR و 7Z در ساخت رمز ندارند و در خود برنامه هم همین نوشته می‌شود.
- RAR چندجلدی (`.part1.rar`، `.r00`) با باز کردن جلد اول کار می‌کند و اگر جلد بعدی باز شود، SpiraZip جلد اول را خودش پیدا می‌کند. جلدهای `.7z.001` / `.zip.001` فقط تشخیص داده می‌شوند.
- پیوندهای نمادین داخل آرشیو هنگام استخراج ساخته نمی‌شوند و در خلاصهٔ استخراج شمرده می‌شوند.

## کتابخانه‌ها

- [ZipArchive/ZipArchive](https://github.com/ZipArchive/ZipArchive) (`2.4.2`، MIT): ساخت و استخراج ZIP با AES-256.
- [mtgto/Unrar.swift](https://github.com/mtgto/Unrar.swift) (`0.6.0`، MIT + UnRAR): استخراج RAR4/RAR5.
- [matteo-pacini/libarchive-for-swift](https://github.com/matteo-pacini/libarchive-for-swift) (`1.0.0`، MIT): `libarchive 3.8.7` با `zlib`، `bzip2`، `xz`، `zstd` و `lz4` برای 7Z، TAR و بقیهٔ قالب‌ها.

جزئیات مجوزها در [THIRD_PARTY.md](THIRD_PARTY.md) آمده است.

## حریم خصوصی

- `PrivacyInfo.xcprivacy` همراه برنامه است: `NSPrivacyTracking = false`، هیچ دادهٔ جمع‌آوری‌شده‌ای وجود ندارد.
- فقط دو دستهٔ API دارای دلیل اعلام شده: `UserDefaults` (ذخیرهٔ تنظیمات مرتب‌سازی و نما، دلیل `CA92.1`) و `FileTimestamp` (نمایش تاریخ فایل‌ها، دلیل `C617.1`).
- برنامه هیچ کد شبکه‌ای ندارد؛ نه تحلیل‌گر، نه تبلیغ، نه همگام‌سازی ابری.
- خواندن از کلیپ‌بورد وجود ندارد؛ فقط دکمهٔ «کپی» در برگهٔ اطلاعات، به درخواست خود کاربر، چک‌سام را در کلیپ‌بورد می‌گذارد.

## ساخت و نصب با SideStore

1. مخزن را روی GitHub بگذارید و Action «Build SpiraZip Unsigned IPA» را اجرا کنید (با push روی `main` یا `workflow_dispatch`).
2. از بخش Artifacts همان اجرا، فایل `SpiraZip.ipa` را دانلود کنید.
3. `SpiraZip.ipa` را با SideStore نصب کنید (امضای محلی، بدون نیاز به حساب توسعه‌دهنده).
4. در Files کنار **On My iPhone › SpiraZip** ظاهر می‌شود و با «Open in SpiraZip» از Telegram، Safari، Files یا Mail باز می‌شود.

نیازمندی‌های ساخت: macOS با Xcode 16 یا جدیدتر، [XcodeGen](https://github.com/yonaskolb/XcodeGen) و اتصال اینترنت فقط برای واکشی بسته‌های SwiftPM در زمان ساخت. خروجی CI کاملاً بدون امضا است (`_CodeSignature` و `embedded.mobileprovision` ندارد) و اسکریپت `scripts/verify_bundle.py` آن را بررسی می‌کند.

```sh
brew install xcodegen
xcodegen generate
xcodebuild -project SpiraZip.xcodeproj -scheme SpiraZip -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
python3 scripts/verify_bundle.py build/Build/Products/Release-iphoneos/SpiraZip.app
```

## تنظیمات پروژه

- Bundle ID: `com.mr1time57.spirazip`
- نسخه: `1.0.0` (ساخت `1`)
- حداقل iOS: `17.0`
- فقط iPhone (iPad نه)
- `UIFileSharingEnabled` و `LSSupportsOpeningDocumentsInPlace` روشن؛ `UISupportsDocumentBrowser` خاموش
- آیکون: `App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png` (۱۰۲۴×۱۰۲۴، RGB، بدون آلفا، تمام‌پر) که با `python3 scripts/make_icon.py` ساخته می‌شود.

## آزمون‌ها

منطق خالص برنامه در `Core/` است (بدون UIKit و SwiftUI) و آزمون‌های آن در `tests/` قرار دارند:

```sh
sh tests/run_tests.sh          # روی مک با swiftc عادی
# یا روی لینوکس با مسیر swiftc سفارشی:
sh tests/run_tests.sh /path/to/swiftc-wrapper
```

پوشش آزمون‌ها:

- `ArchiveSafety`: پاک‌سازی Zip Slip (مسیر مطلق، `..`، بایت صفر، بک‌اسلش ویندوز، حرف درایو)، مهار مسیر داخل ریشه، پیوند نمادین فرارکننده.
- `FormatDetector`: تشخیص همهٔ قالب‌ها، پسوندهای مرکب، جلدهای چندبخشی RAR/7Z/ZIP، نام خروجی پس از باز کردن فشرده‌سازی.
- `FileSizeFormatter`: قالب‌بندی فارسی حجم، ارقام فارسی، نسبت و درصد کاهش حجم.
- `ArchiveTreeBuilder`: ساخت درخت پوشه از فهرست تخت، پوشه‌های ضمنی، مرتب‌سازی پوشه‌اول، حذف مدخل‌های ناامن.
- `ZipCentralDirectory`: خواندن دایرکتوری مرکزی ZIP ساخته‌شده با Python، پرچم رمزگذاری/AES، ZIP64 و تشخیص بستهٔ `.ipa`.
- `PersianText`: یکسان‌سازی «ی/ک»، حذف اعراب، ارقام فارسی و اعتبار نام فایل.

## ساختار پروژه

```
SpiraZip/
├── project.yml                  XcodeGen (SwiftPM: ZipArchive, Unrar, libarchive)
├── .github/workflows/build-ipa.yml
├── App/                         ورودی برنامه، Info.plist، PrivacyInfo.xcprivacy، آیکون
├── Core/                        منطق خالص و آزمون‌پذیر (Swift Foundation)
├── Services/                    موتورها: LibArchive، Unrar، Zip، ArchiveService، فایل‌سیستم، چک‌سام
├── UI/                          SwiftUI: مرورگر فایل، کاوشگر آرشیو، برگه‌های فشرده‌سازی/رمز/پیشرفت/اطلاعات
├── tests/                       آزمون‌های منطق خالص + اجراکنندهٔ لینوکسی
└── scripts/                     make_icon.py، verify_bundle.py
```

## مجوز

کد برنامه آزاد است؛ کتابخانه‌های شخص ثالث مجوزهای خودشان را دارند (به [THIRD_PARTY.md](THIRD_PARTY.md) نگاه کنید).
