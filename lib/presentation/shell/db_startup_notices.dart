import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:picpos_erp/core/config/brand.dart';
import 'package:picpos_erp/core/config/db_path_risk.dart';
import 'package:picpos_erp/core/design_system/type_scale.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/theme/app_colors.dart';

/// تطبيق أدنى يُعرض من `main` حين تكون نسخة أخرى ممسكة بملف القاعدة نفسه
/// (حارس النسخة الواحدة). لا تُفتح القاعدة.
class SingleInstanceBlockedApp extends StatelessWidget {
  const SingleInstanceBlockedApp({super.key, required this.onClose});

  /// يُنهي العملية (exit) — يمرَّر من main كي لا تعتمد الشاشة على dart:io.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: Brand.name,
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        ),
        theme: ThemeData(
          useMaterial3: true,
          fontFamily: 'Cairo',
          colorScheme: ColorScheme.fromSeed(seedColor: AppColors.error),
        ),
        home: Scaffold(
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.lock_outline, size: 56, color: AppColors.error),
                    const SizedBox(height: 16),
                    Text(tr('البرنامج يعمل بالفعل على ملف البيانات هذا'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: FontScale.metric, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    Text(
                      tr('توجد نسخة أخرى من البرنامج تستخدم ملف البيانات نفسه. تشغيل نسختين معاً قد يسبب أخطاء «قاعدة البيانات مقفلة» وضياع فواتير. أغلق النسخة الأخرى ثم أعد التشغيل.'),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    // M6: الإغلاق قد يستغرق حتى ~25 ثانية (انتظار معاملة جارية) والمهلة 2s فقط.
                    Text(
                      tr('إن كنت أغلقت البرنامج للتوّ فقد يكون ما زال يُغلق؛ انتظر بضع ثوانٍ ثم أعد التشغيل. وإن كان مجلد البيانات مشتركاً فقد يكون مستخدم آخر على الجهاز هو من يستعمله.'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: FontScale.bodySmall),
                    ),
                    const SizedBox(height: 24),
                    FilledButton(onPressed: onClose, child: Text(tr('إغلاق'))),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

bool _shown = false;

/// يعرض تحذير مسار القاعدة (شبكي/OneDrive) مرة واحدة لكل جلسة. لا يمنع شيئاً.
void showDbPathWarningOnce(BuildContext context) {
  final risk = pendingDbPathRisk;
  if (risk == null || _shown) return;
  _shown = true;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    final body = risk == DbPathRisk.network
        ? tr('ملف قاعدة البيانات على مسار شبكي. قاعدة SQLite بوضع WAL لا تعمل بأمان على المسارات الشبكية وقد تتلف البيانات. انقل مجلد البيانات إلى قرص محلي.')
        : tr('ملف قاعدة البيانات داخل مجلد OneDrive. المزامنة التلقائية قد تنسخ الملف أثناء الكتابة وتتلف البيانات. انقل مجلد البيانات خارج OneDrive أو استثنه من المزامنة.');
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(children: [
          const Icon(Icons.warning_amber_rounded, color: Colors.orange),
          const SizedBox(width: 8),
          Flexible(child: Text(tr('تحذير: مكان ملف البيانات غير آمن'))),
        ]),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('حسناً'))),
        ],
      ),
    );
  });
}
