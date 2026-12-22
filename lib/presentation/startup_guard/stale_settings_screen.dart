import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:picpos_erp/core/config/brand.dart';
import 'package:picpos_erp/core/design_system/type_scale.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/theme/app_colors.dart';

import 'stale_settings_guard.dart';

/// تطبيق أدنى يُعرض من `main` قبل أي اتصال بقاعدة بيانات حين تُوجد إعدادات
/// نسخة سابقة تتصل بـPostgreSQL (DEFECT-344). لا يلمس قاعدة ولا ملفاً.
class StaleSettingsGuardApp extends StatelessWidget {
  const StaleSettingsGuardApp({super.key, required this.onDecision});

  final void Function(StaleSettingsDecision decision) onDecision;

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
        home: StaleSettingsGuardView(onDecision: onDecision),
      );
}

class StaleSettingsGuardView extends StatelessWidget {
  const StaleSettingsGuardView({super.key, required this.onDecision});

  final void Function(StaleSettingsDecision decision) onDecision;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.storage_rounded,
                      size: 56, color: AppColors.error),
                  const SizedBox(height: 16),
                  Text(
                    tr('تم العثور على إعدادات نسخة سابقة تتصل بقاعدة PostgreSQL على هذا الجهاز.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: FontScale.metric, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    key: const Key('stale_settings_continue'),
                    onPressed: () =>
                        onDecision(StaleSettingsDecision.continueWithOld),
                    child: Text(tr('المتابعة بها')),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    key: const Key('stale_settings_fresh'),
                    onPressed: () =>
                        onDecision(StaleSettingsDecision.startFresh),
                    child: Text(tr(
                        'البدء من جديد (يحفظ الإعدادات القديمة في ملف احتياطي ولا يحذف أي قاعدة)')),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    key: const Key('stale_settings_cancel'),
                    onPressed: () => onDecision(StaleSettingsDecision.cancel),
                    child: Text(tr('إلغاء')),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
