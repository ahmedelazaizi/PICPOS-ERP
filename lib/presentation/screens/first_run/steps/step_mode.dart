// الخطوة ١ — طريقة التشغيل: اللغة والمظهر + ثلاثُ بطاقات + «خيارات متقدمة»
// (المرآة).
//
// سطرُ التفعيل «يمكن التفعيل لاحقًا من الإعدادات › حول» (العنوان ووصفه)
// يظهر في صفحة النجاح فقط، بقرار مالك النظام.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/i18n/locale_provider.dart';
import '../../../../core/i18n/tr.dart';
import '../../../../data/providers/providers.dart';
import '../../../../domain/models/first_run/first_run_path.dart';
import '../first_run_controller.dart';
import '../first_run_texts.dart';
import '../widgets/first_run_callout.dart';
import '../widgets/first_run_choice_card.dart';

/// اللغةُ تُطبَّق فوراً وتُحفَظ افتراضيّاً للجهاز (`device_locale`).
Future<void> setFirstRunLanguage(WidgetRef ref, String code) async {
  final locale = localeForCode(code);
  I18nCatalog.setLocale(locale);
  try {
    await ref.read(userLocaleProvider.notifier).setLocale(locale);
    await UserLocalePreference.saveDevice(
      ref.read(settingsRepositoryProvider),
      locale,
    );
  } catch (_) {
    // فشلُ حفظ اللغة لا يوقف الإعداد.
  }
}

class StepMode extends ConsumerWidget {
  const StepMode({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = ref.watch(firstRunControllerProvider.select((s) => s.draft.path));
    // الشاشةُ الأمُّ تُعيد البناءَ بـ`const StepMode()` فلا يصل التغييرُ إلى هنا:
    // اللغةُ تُراقَب في هذه الودجت كي تتبدّل نصوصُها فوراً.
    ref.watch(userLocaleProvider);
    final isDark = isEffectivelyDark(
      ref.watch(themeModeProvider),
      MediaQuery.platformBrightnessOf(context),
    );
    final theme = ref.read(themeModeProvider.notifier);
    final ctl = ref.read(firstRunControllerProvider.notifier);
    final isEnglish = I18nCatalog.activeLocale.languageCode == 'en';
    const icons = {
      FirstRunPath.standalone: Icons.computer_outlined,
      FirstRunPath.hq: Icons.dns_outlined,
      FirstRunPath.branch: Icons.store_outlined,
    };
    const mainPaths = [
      FirstRunPath.standalone,
      FirstRunPath.hq,
      FirstRunPath.branch,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 32,
          runSpacing: 8,
          children: [
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  key: const Key('first_run_lang_ar'),
                  label: const Text('العربية'),
                  selected: !isEnglish,
                  onSelected: (_) => setFirstRunLanguage(ref, 'ar'),
                ),
                ChoiceChip(
                  key: const Key('first_run_lang_en'),
                  label: const Text('English'),
                  selected: isEnglish,
                  onSelected: (_) => setFirstRunLanguage(ref, 'en'),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  key: const Key('first_run_theme_light'),
                  label: Text(tr('فاتح')),
                  selected: !isDark,
                  onSelected: (_) => theme.setMode(ThemeMode.light),
                ),
                ChoiceChip(
                  key: const Key('first_run_theme_dark'),
                  label: Text(tr('داكن')),
                  selected: isDark,
                  onSelected: (_) => theme.setMode(ThemeMode.dark),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        for (final p in mainPaths) ...[
          FirstRunChoiceCard(
            key: Key('first_run_path_${p.name}'),
            icon: icons[p]!,
            title: firstRunPathTitle(p),
            subtitle: firstRunPathSubtitle(p),
            selected: path == p,
            onTap: () => ctl.selectPathTo(p),
          ),
          const SizedBox(height: 10),
        ],
        if (path == FirstRunPath.mirror)
          FirstRunCallout(
            title: tr('وضع المرآة لم يعد متاحاً. اختر طريقة تشغيل أخرى.'),
            tone: FirstRunTone.warning,
            icon: Icons.warning_amber_rounded,
          ),
      ],
    );
  }
}
