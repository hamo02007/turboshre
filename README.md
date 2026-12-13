# Turbo Share ⚡ v2

مشاركة ملفات **من غير إنترنت** بين **أندرويد ↔ ويندوز ↔ لينكس** في كل الاتجاهات، بواجهة داكنة بسيطة.

## المميزات
| الجزء | التفاصيل |
|---|---|
| النقل | TCP مباشر، **4 مسارات متوازية** (1–8)، الملف بيتقسم لأجزاء 4MB بتتبعت مع بعض |
| الاستئناف | لو الاتصال قطع بيرجع لوحده ويكمّل من نفس النقطة — وكمان بعد قفل التطبيق (لو بعت نفس الملف تاني) |
| التشفير | TLS اختياري من الإعدادات |
| السلامة | SHA-256 لكل ملف بعد ما يوصل (✓ أخضر = سليم 100%) |
| الاكتشاف | UDP Broadcast + Multicast (رادار) + **بلوتوث BLE** + **QR** + IP يدوي |
| نقطة اتصال | الموبايل يعمل شبكة بنفسه، والتاني يتصل لوحده من الـ QR أو البلوتوث |
| WebShare | أي جهاز بمتصفح (آيفون/كمبيوتر) يحمّل ويرفع من غير تطبيق |
| غرفة النقل | سرعة لحظية + رسم بياني + وقت متبقي، إلغاء ملف واحد، "إرسال المزيد"، "فتح/تثبيت"، "قطع الاتصال" |
| الحافظة | ابعت النص المنسوخ بضغطة |
| الأجهزة الموثوقة | قبول تلقائي لأجهزتك |
| مزامنة مجلد | بيبعت الملفات الجديدة/المتعدّلة بس |
| السجل | المستلمة / المرسلة — فتح، تثبيت، مشاركة تاني، حذف |
| الخلفية | Foreground Service: النقل بيكمل والشاشة مقفولة |

## هيكل المشروع
```
lib/
  main.dart                 تشغيل التطبيق + التخزين + الصلاحيات
  core/                     المحرك (من غير واجهة)
    session.dart            غرفة النقل: المسارات المتوازية، الاستئناف، SHA-256، الحافظة، المزامنة
    server.dart             الاستقبال (TCP + TLS)
    discovery.dart          البحث التلقائي (Broadcast + Multicast)
    webshare.dart           سيرفر المتصفح
    protocol.dart / tls.dart / hashing.dart / partials.dart
    app_state.dart / prefs.dart / models.dart / media_repo.dart
    native.dart             الربط مع كود أندرويد
    permissions.dart        الصلاحيات حسب إصدار أندرويد
    firewall.dart           الجدار الناري في ويندوز
  ui/                       الشاشات
platform/
  android/                  AndroidManifest.xml + Kotlin + الأيقونات + file_paths.xml
  windows/                  الأيقونة + سكريبتات الجدار الناري
tool/                       سكريبتات بتجهّز المشروع وقت البناء
.github/workflows/build.yml البناء التلقائي (APK + Windows + Linux)
```

## البناء على GitHub (الطريقة المعتمدة)
1. ارفع **كل** محتوى المجلد ده على المستودع (ومعاه `.github`).
2. هيبدأ تلقائي في **Actions**.
3. النسخ الجاهزة في **Releases**: `TurboShare-android.apk` و`TurboShare-windows.zip` و`TurboShare-linux.tar.gz`.

## البناء على جهازك (اختياري)
```bash
flutter create --org com.m7mdov --project-name turbo_share --platforms=android,windows,linux app
# انسخ lib و assets و pubspec.yaml جوه app (بدّل القديم)
python tool/patch_android.py app
python tool/patch_windows.py app
python tool/patch_linux.py app
cd app
flutter pub get
flutter build apk --release        # build/app/outputs/flutter-apk/app-release.apk
flutter build windows --release    # build/windows/x64/runner/Release  (انسخ الفولدر كله)
```
نسخة ويندوز = الفولدر `Release` كله (فيه `turbo_share.exe` والملفات اللي جنبه)، ومش محتاجة Flutter على الكمبيوتر.

## الجدار الناري في ويندوز
- من جوه التطبيق: زرار **السماح** (في الرئيسية/الاستقبال/الإعدادات) ← وافق على رسالة ويندوز.
- أو شغّل `TurboShare-Firewall.bat` اللي جنب `turbo_share.exe` مرة واحدة.
- القواعد: TCP ‏48620 / 48623 / 48630-48639، UDP ‏48621، والبرنامج نفسه — على الشبكات الخاصة والعامة.

## مشاكل البناء الشائعة
| المشكلة | الحل |
|---|---|
| `unzip: command not found` (ويندوز) | اتحلت — بنسطّب Flutter بـ git |
| `Unsupported class file major version` | نسخة Java غلط — الـ workflow بيستخدم Java 17 |
| `minSdkVersion ... cannot be smaller` | السكريبت بيخليه 26 تلقائي |
| `Gradle ... timeout` | اعمل Re-run للـ job |
| CMake / Visual Studio (لو بتبني على جهازك) | سطّب Visual Studio 2022 مع "Desktop development with C++" |
| Linux: `gtk+-3.0 not found` | `sudo apt install libgtk-3-dev ninja-build clang cmake pkg-config` |
