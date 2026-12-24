# رِفد | RIFD POS
كل عملية محسوبة، وكل بضاعة محفوظة.

**الحالة: نواة أولية 0.1، غير مختبرة على Flutter، وليست جاهزة للاستخدام التجاري.**

## التشغيل (PowerShell)
    flutter create --platforms=android --project-name rifd_pos .
    flutter pub get
    dart run build_runner build
    flutter test
    flutter run

- أول أمر يولد مجلد android (غير مضمن). إن أنشأ test/widget_test.dart فاحذفه.
- اختبارات Windows قد تحتاج sqlite3.dll في PATH.
- افتح المجلد في VS Code أو Android Studio مع إضافة Flutter.
- لا يحتاج أي خدمة سحابية أو مفاتيح.

## GitHub
أنشئ مستودعاً خاصاً فارغاً ثم:

    git init
    git add .
    git commit -m "RIFD POS core 0.1"
    git branch -M main
    git remote add origin https://github.com/USER/rifd-pos.git
    git push -u origin main
