// بطاقةُ «ربط المبيعات النقدية بعميل نقدي» في إعدادات PicPos (قسم البيع السريع).
//
// • `cash_link_walk_in_sales`: **مشغَّلٌ افتراضياً** من أول تشغيل (غيابُ القيمة =
//   مشغَّل؛ `0` يُطفئه). هو مفتاحُ طوارئ للرجوع لا خيارٌ يوميّ. على **المضيف/الجهاز
//   الرئيسيّ** فقط؛ على جهازٍ عميلٍ يظهر معطَّلاً بسببه (المضيفُ هو من يربط).
//
// ⚠️ تظهر البطاقةُ لمن يملك `settings_edit` فقط (الحارسُ هو `hasPermissionProvider`
// فيمرّ بتجاوز مدير النظام)؛ لغيره **لا شيء** (لا مفتاحَ معطَّلاً يغري).
// الحفظُ عبر مستودع الإعدادات العاديّ، ويُسجَّل كلُّ تبديلٍ في سجلّ النشاط
// (مَن غيَّر وما القيمةُ الجديدة). لا تستورد الواجهةُ `data/database`.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/cash_link_gate.dart' show isCashLinkSettingOn;
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../data/providers/audit_providers.dart'
    show activityLoggerProvider;
import '../../../data/providers/auth_providers.dart'
    show authProvider, hasPermissionProvider;
import '../../../data/providers/inventory_providers.dart'
    show isClientModeProvider;
import '../../../data/providers/providers.dart'
    show CashLinkWalkIn, databaseProvider, kCashLinkWalkInSettingKey;
import '../../../data/providers/repository_providers.dart'
    show settingsRepositoryProvider;
import '../../../services/activity_logger.dart' show ActivityLoggerOperations;

/// يُنسي معرّفَ «عميل نقدي» المخزَّنَ بعد التبديل (يُستبدَل في الاختبارات).
final cashLinkCacheInvalidatorProvider = Provider<void Function()>(
  (ref) =>
      () => ref.read(databaseProvider).invalidateCashLinkCache(),
);

class WalkInCashLinkCard extends ConsumerStatefulWidget {
  const WalkInCashLinkCard({super.key});

  @override
  ConsumerState<WalkInCashLinkCard> createState() => _WalkInCashLinkCardState();
}

class _WalkInCashLinkCardState extends ConsumerState<WalkInCashLinkCard> {
  bool? _link;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(settingsRepositoryProvider);
    final link = isCashLinkSettingOn(await repo.getSetting(kCashLinkWalkInSettingKey));
    if (mounted) setState(() => _link = link);
  }

  Future<void> _save(String label, bool next) async {
    final old = _link;
    if (next == old) return;
    try {
      await ref
          .read(settingsRepositoryProvider)
          .saveSetting(kCashLinkWalkInSettingKey, next ? '1' : '0');
    } catch (e) {
      debugPrint('[WalkInCashLink] save failed: $e');
      return;
    }
    ref.read(cashLinkCacheInvalidatorProvider)();
    if (!mounted) return;
    setState(() => _link = next);
    try {
      final auth = ref.read(authProvider);
      await ref.read(activityLoggerProvider).logSettingsChange(
            auth.user?.id ?? 0,
            auth.user?.displayName ?? '',
            '$kCashLinkWalkInSettingKey ($label)',
            oldValue: old == true ? '1' : '0',
            newValue: next ? '1' : '0',
          );
    } catch (e) {
      debugPrint('[ActivityLog] $kCashLinkWalkInSettingKey: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final canEdit =
        ref.watch(hasPermissionProvider(PermissionCodes.settingsEdit)).value == true;
    if (!canEdit) return const SizedBox.shrink();
    final isClient = ref.watch(isClientModeProvider);
    final hint = Theme.of(context).hintColor;
    final warn = Theme.of(context).colorScheme.error;
    final link = _link;
    return Column(
      key: const Key('walk_in_cash_link_card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (link == null)
          const LinearProgressIndicator()
        else ...[
          SwitchListTile(
            key: const Key('cash_link_switch'),
            contentPadding: EdgeInsets.zero,
            title: Text(
              tr('ربط المبيعات النقدية بعميل نقدي'),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            value: link,
            onChanged: isClient
                ? null
                : (v) => _save(tr('ربط المبيعات النقدية بعميل نقدي'), v),
          ),
          if (isClient)
            Text(
              tr('يُضبط هذا الخيار من الجهاز الرئيسي فقط؛ المضيف هو من يربط الفواتير.'),
              key: const Key('cash_link_client_reason'),
              style: TextStyle(fontSize: FontScale.caption, color: hint),
            ),
          Text(
            tr('مفتاح طوارئ للرجوع. الوضع المعتاد: مشغَّل — كل بيع نقدي مسدَّد بالكامل بلا عميل يُسجَّل على سجل «عميل نقدي». إطفاؤه يرجع السلوك السابق للفواتير الجديدة فقط؛ لا تُطفئه إلا للضرورة.'),
            key: const Key('cash_link_warning'),
            style: TextStyle(fontSize: FontScale.caption, color: warn, fontWeight: FontWeight.w700),
          ),
        ],
      ],
    );
  }
}