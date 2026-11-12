import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../data/providers/clock_skew_provider.dart';

/// شريط تحذير دائم حين تختلف ساعة/منطقة السيرفر الزمنية عن هذا الجهاز.
/// يُركَّب على مستوى التطبيق فيظهر في شاشات السيرفر والعملاء معاً.
class ClockSkewBanner extends ConsumerStatefulWidget {
  const ClockSkewBanner({super.key});

  @override
  ConsumerState<ClockSkewBanner> createState() => _ClockSkewBannerState();
}

class _ClockSkewBannerState extends ConsumerState<ClockSkewBanner> {
  bool _showHow = false;

  @override
  Widget build(BuildContext context) {
    final r = ref.watch(clockSkewWarningProvider);
    if (r == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final fg = scheme.onErrorContainer;
    final amount = r.hoursApart >= 1
        ? tr('{n} ساعة', {'n': r.hoursApart})
        : tr('{n} دقيقة', {'n': r.minutesApart});
    return Material(
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(children: [
              Icon(Icons.schedule, color: fg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('ساعة/منطقة السيرفر الزمنية تختلف عن هذا الجهاز بمقدار {amount} — اضبطها لتصحيح التواريخ والتقارير',
                      {'amount': amount}),
                  style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                  textDirection: TextDirection.rtl,
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _showHow = !_showHow),
                style: TextButton.styleFrom(foregroundColor: fg),
                child: Text(tr('كيف أصلحها'), textDirection: TextDirection.rtl),
              ),
            ]),
            if (_showHow)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  tr('على جهاز السيرفر: الإعدادات ← الوقت واللغة ← التاريخ والوقت ← المنطقة الزمنية (اختر توقيت عمّان UTC+03:00) ثم اضغط «مزامنة الآن». افعل الشيء نفسه على أي جهاز تختلف ساعته.'),
                  style: TextStyle(color: fg),
                  textDirection: TextDirection.rtl,
                ),
              ),
          ],
        ),
      ),
    );
  }
}