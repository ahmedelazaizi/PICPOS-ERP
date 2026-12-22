// بطاقةُ «سياسة التكلفة الصفرية» في إعدادات PicPos (قسم التكلفة والمخزون).
//
// تضبط المفتاحَ `zero_cost_policy` الذي يقرؤه البيعُ والصرفُ في الخادم
// (`SaleCostResolver`/`CostBasisResolver`) بقيم:
//   block — منع (الافتراضيّ)  ·  warn — تحذير وتسجيل  ·  allow — سماح صامت
// رسالةُ المنع («فعّل إعداد السماح…») تُرشد إلى هذه البطاقة.
//
// الحفظُ عبر `settingsRepositoryProvider` العاديّ (بلا مخطّط جديد)، فيصل
// الخادمَ بمزامنة الإعدادات، و`POST /api/settings` يحرس المفتاحَ بنفس
// الصلاحية. ويُسجَّل كلُّ تغييرٍ في سجلّ النشاط (أثرُ «الضبط الصريح» الذي
// تقرؤه هجرةُ الافتراضي). لا تستورد الواجهةُ `data/database`، فالافتراضيُّ
// `block` مكرَّرٌ هنا عمداً (مثبَّتٌ باختبار).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../data/providers/audit_providers.dart'
    show activityLoggerProvider;
import '../../../data/providers/auth_providers.dart'
    show authProvider, hasPermissionProvider;
import '../../../data/providers/repository_providers.dart'
    show settingsRepositoryProvider;
import '../../../services/activity_logger.dart' show ActivityLoggerOperations;

const kZeroCostPolicySettingKey = 'zero_cost_policy';
const _kValues = <String>['block', 'warn', 'allow'];

/// قيمةٌ مجهولةٌ أو غائبةٌ ⇒ `block` (نفسُ ما يطبّقه الخادم).
String parseZeroCostPolicyValue(String? raw) {
  final v = raw?.trim().toLowerCase();
  return _kValues.contains(v) ? v! : 'block';
}

class ZeroCostPolicyCard extends ConsumerStatefulWidget {
  const ZeroCostPolicyCard({super.key});

  @override
  ConsumerState<ZeroCostPolicyCard> createState() => _ZeroCostPolicyCardState();
}

class _ZeroCostPolicyCardState extends ConsumerState<ZeroCostPolicyCard> {
  String? _value;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final raw =
        await ref.read(settingsRepositoryProvider).getSetting(kZeroCostPolicySettingKey);
    if (mounted) setState(() => _value = parseZeroCostPolicyValue(raw));
  }

  Future<void> _save(String next) async {
    final old = _value;
    if (next == old) return;
    await ref
        .read(settingsRepositoryProvider)
        .saveSetting(kZeroCostPolicySettingKey, next);
    if (!mounted) return;
    setState(() => _value = next);
    try {
      final auth = ref.read(authProvider);
      await ref.read(activityLoggerProvider).logSettingsChange(
            auth.user?.id ?? 0,
            auth.user?.displayName ?? '',
            '$kZeroCostPolicySettingKey (${tr('سياسة التكلفة الصفرية')})',
            oldValue: old,
            newValue: next,
          );
    } catch (e) {
      debugPrint('[ActivityLog] zero_cost_policy: $e');
    }
  }

  String _label(String v) {
    if (v == 'warn') return tr('تحذير وتسجيل');
    if (v == 'allow') return tr('سماح صامت');
    return tr('منع (افتراضي)');
  }

  String _describe(String v) {
    if (v == 'warn') {
      return tr(
        'يسمح بالبيع والصرف بتكلفة صفرية ويسجّل تحذيراً في سجل النشاط. قد تُرحَّل مبيعاتٌ بلا تكلفة بضاعة مباعة فيظهر الربح أعلى من حقيقته.',
      );
    }
    if (v == 'allow') {
      return tr(
        'خطر: يسمح بالبيع والصرف بتكلفة صفرية بلا أي تنبيه ولا تسجيل. يتضخّم الربح ويخرج مخزونٌ بلا قيمة في الدفاتر دون أن يلاحظ أحد. لا يُنصح به إلا مؤقتاً.',
      );
    }
    return tr(
      'يرفض البيع والصرف لأي صنف تكلفته غير معروفة (صفر) ويطلب إدخال تكلفته أولاً. الأسلم لدقّة الأرباح والمخزون.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = ref
            .watch(hasPermissionProvider(PermissionCodes.settingsZeroCostPolicyEdit))
            .value ==
        true;
    final value = _value;
    final hint = Theme.of(context).hintColor;
    return Column(
      key: const Key('zero_cost_policy_card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('سياسة الصرف والبيع بتكلفة صفرية'),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                tr('ما يحدث حين يُباع أو يُصرف صنفٌ لا تكلفة معروفة له.'),
                style: TextStyle(fontSize: FontScale.caption, color: hint),
              ),
              const SizedBox(height: 6),
              if (value == null)
                const LinearProgressIndicator()
              else ...[
                SegmentedButton<String>(
                  key: const Key('zero_cost_policy_selector'),
                  showSelectedIcon: false,
                  segments: [
                    for (final v in _kValues)
                      ButtonSegment(
                        value: v,
                        label: Text(_label(v)),
                        tooltip: _describe(v),
                      ),
                  ],
                  selected: {value},
                  onSelectionChanged: canEdit ? (s) => _save(s.first) : null,
                ),
                const SizedBox(height: 4),
                Text(
                  _describe(value),
                  key: const Key('zero_cost_policy_desc'),
                  style: TextStyle(
                    fontSize: FontScale.caption,
                    color: value == 'allow' ? Theme.of(context).colorScheme.error : hint,
                  ),
                ),
              ],
              if (!canEdit)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    tr('تغيير هذه السياسة يتطلب صلاحية «ضبط سياسة التكلفة الصفرية».'),
                    key: const Key('zero_cost_policy_no_permission'),
                    style: const TextStyle(fontSize: FontScale.caption, fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
