// بطاقةُ «ربط المبيعات النقدية بعميل نقدي» + «تنبيه الاسم الحرّ» في إعدادات
// PicPos (قسم البيع السريع) — الدفعة ب2 من ربط البيع النقدي.
//
// • `cash_link_walk_in_sales` (`1` = مشغَّل): قرارُ الدفعة 1. على **المضيف/الجهاز
//   الرئيسيّ** فقط؛ على جهازٍ عميلٍ يظهر معطَّلاً بسببه (المضيفُ هو من يربط).
// • `walk_in_name_match_prompt`: تنبيهُ الكاشير حين يطابق الاسمُ الحرُّ عميلاً
//   مسجَّلاً واحداً. مطفأٌ افتراضياً كي لا يتغيّر سلوكُ الكاشير دون قرار.
//
// ⚠️ تظهر البطاقةُ لمن يملك `settings_edit` فقط (الحارسُ هو `hasPermissionProvider`
// فيمرّ بتجاوز مدير النظام)؛ لغيره **لا شيء** (لا مفتاحَ معطَّلاً يغري).
// الحفظُ عبر مستودع الإعدادات العاديّ، ويُسجَّل كلُّ تبديلٍ في سجلّ النشاط
// (مَن غيَّر وما القيمةُ الجديدة). لا تستورد الواجهةُ `data/database`.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
import '../../../data/providers/walk_in_name_match_provider.dart'
    show kWalkInNameMatchPromptKey, walkInSettingOn;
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
  bool? _prompt;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(settingsRepositoryProvider);
    final link = walkInSettingOn(await repo.getSetting(kCashLinkWalkInSettingKey));
    final prompt = walkInSettingOn(await repo.getSetting(kWalkInNameMatchPromptKey));
    if (mounted) {
      setState(() {
        _link = link;
        _prompt = prompt;
      });
    }
  }

  Future<void> _save(String key, String label, bool next) async {
    final old = key == kCashLinkWalkInSettingKey ? _link : _prompt;
    if (next == old) return;
    try {
      await ref.read(settingsRepositoryProvider).saveSetting(key, next ? '1' : '0');
    } catch (e) {
      debugPrint('[WalkInCashLink] save $key failed: $e');
      return;
    }
    if (key == kCashLinkWalkInSettingKey) {
      ref.read(cashLinkCacheInvalidatorProvider)();
    }
    if (!mounted) return;
    setState(() => key == kCashLinkWalkInSettingKey ? _link = next : _prompt = next);
    try {
      final auth = ref.read(authProvider);
      await ref.read(activityLoggerProvider).logSettingsChange(
            auth.user?.id ?? 0,
            auth.user?.displayName ?? '',
            '$key ($label)',
            oldValue: old == true ? '1' : '0',
            newValue: next ? '1' : '0',
          );
    } catch (e) {
      debugPrint('[ActivityLog] $key: $e');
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
    final prompt = _prompt;
    return Column(
      key: const Key('walk_in_cash_link_card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (link == null || prompt == null)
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
                : (v) => _save(
                      kCashLinkWalkInSettingKey,
                      tr('ربط المبيعات النقدية بعميل نقدي'),
                      v,
                    ),
          ),
          if (isClient)
            Text(
              tr('يُضبط هذا الخيار من الجهاز الرئيسي فقط؛ المضيف هو من يربط الفواتير.'),
              key: const Key('cash_link_client_reason'),
              style: TextStyle(fontSize: 12, color: hint),
            ),
          Text(
            tr('قيد الاعتماد. لا تفعّله في بيئة حقيقية قبل اعتماد المحاسب. التفعيل يجعل كل بيع نقدي بلا عميل يُسجَّل على سجل «عميل نقدي». إيقافه يرجع السلوك السابق للفواتير الجديدة'),
            key: const Key('cash_link_warning'),
            style: TextStyle(fontSize: 12, color: warn, fontWeight: FontWeight.w700),
          ),
          const Divider(height: 24),
          SwitchListTile(
            key: const Key('walk_in_prompt_switch'),
            contentPadding: EdgeInsets.zero,
            title: Text(
              tr('تنبيه الكاشير عند تطابق الاسم الحر مع عميل مسجَّل'),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            value: prompt,
            onChanged: (v) => _save(
              kWalkInNameMatchPromptKey,
              tr('تنبيه الاسم الحر'),
              v,
            ),
          ),
          Text(
            tr('مطفأ افتراضياً. عند التفعيل يسأل النظام الكاشير، عند إتمام بيع بلا عميل، إن كان الاسم أو الهاتف المكتوب يطابق تماماً عميلاً مسجَّلاً واحداً: هل يُسجَّل البيع عليه؟ يغيّر سلوك الكاشير، فلا تفعّله دون قرار.'),
            key: const Key('walk_in_prompt_warning'),
            style: TextStyle(fontSize: 12, color: hint),
          ),
        ],
      ],
    );
  }
}
