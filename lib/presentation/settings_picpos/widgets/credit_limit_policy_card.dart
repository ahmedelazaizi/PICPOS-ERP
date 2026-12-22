// بطاقةُ «سياسة الحدّ الائتماني» في إعدادات PicPos.
//
// تضبط المفتاحَين اللذين يقرؤهما `enforceCreditLimit`:
//   • `credit_limit_policy`          — للعملاء (مبيعات آجلة)
//   • `supplier_credit_limit_policy` — للموردين (مشتريات آجلة)
// بقيم `block` (الافتراضيّ: يمنع) · `warn` (يسمح ويسجّل تحذيراً) · `off`.
// الحفظُ عبر `settingsRepositoryProvider` العاديّ (يعمل في وضع العميل بنفس
// مسار مزامنة/واجهة الإعدادات). الحدُّ نفسُه (`credit_limit`) لكلّ طرفٍ؛
// الصفرُ يعني «بلا حدّ» فلا تسري عليه السياسة.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../data/providers/repository_providers.dart'
    show settingsRepositoryProvider;
import '../../../services/credit_limit_guard.dart'
    show CreditLimitPolicy, parseCreditLimitPolicy;

const kCustomerCreditPolicyKey = 'credit_limit_policy';
const kSupplierCreditPolicyKey = 'supplier_credit_limit_policy';

class CreditLimitPolicyCard extends ConsumerStatefulWidget {
  const CreditLimitPolicyCard({super.key});

  @override
  ConsumerState<CreditLimitPolicyCard> createState() =>
      _CreditLimitPolicyCardState();
}

class _CreditLimitPolicyCardState extends ConsumerState<CreditLimitPolicyCard> {
  CreditLimitPolicy? _customers;
  CreditLimitPolicy? _suppliers;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(settingsRepositoryProvider);
    final c = parseCreditLimitPolicy(
      await repo.getSetting(kCustomerCreditPolicyKey),
    );
    final s = parseCreditLimitPolicy(
      await repo.getSetting(kSupplierCreditPolicyKey),
    );
    if (mounted) {
      setState(() {
        _customers = c;
        _suppliers = s;
      });
    }
  }

  Future<void> _save(String key, CreditLimitPolicy p) async {
    await ref.read(settingsRepositoryProvider).saveSetting(key, p.name);
    if (!mounted) return;
    setState(() {
      if (key == kCustomerCreditPolicyKey) {
        _customers = p;
      } else {
        _suppliers = p;
      }
    });
  }

  String _describe(CreditLimitPolicy p) => switch (p) {
    CreditLimitPolicy.block => tr(
      'يمنع تجاوز الحد — إلا لمن يملك صلاحية «تجاوز الحد الائتماني» (يُسجَّل في سجل النشاط)',
    ),
    CreditLimitPolicy.warn => tr(
      'يسمح بالتجاوز ويسجّل تحذيراً في سجل النشاط دون منع',
    ),
    CreditLimitPolicy.off => tr('لا فحص للحد الائتماني إطلاقاً'),
  };

  String _label(CreditLimitPolicy p) => switch (p) {
    CreditLimitPolicy.block => tr('منع'),
    CreditLimitPolicy.warn => tr('تحذير'),
    CreditLimitPolicy.off => tr('إيقاف'),
  };

  Widget _row(
    String title,
    String keyPrefix,
    String settingKey,
    CreditLimitPolicy? value,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          if (value == null)
            const LinearProgressIndicator()
          else ...[
            SegmentedButton<CreditLimitPolicy>(
              key: Key('credit_policy_$keyPrefix'),
              showSelectedIcon: false,
              segments: [
                for (final p in CreditLimitPolicy.values)
                  ButtonSegment(
                    value: p,
                    label: Text(_label(p)),
                    tooltip: _describe(p),
                  ),
              ],
              selected: {value},
              onSelectionChanged: (s) => _save(settingKey, s.first),
            ),
            const SizedBox(height: 4),
            Text(
              _describe(value),
              key: Key('credit_policy_${keyPrefix}_desc'),
              style: TextStyle(
                fontSize: FontScale.caption,
                color: Theme.of(context).hintColor,
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const Key('credit_limit_policy_card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          tr(
            'الحد الائتماني يُضبط لكل عميل/مورد (الصفر = بلا حد). هذه السياسة تحدد ما يحدث عند تجاوزه في الفواتير الآجلة.',
          ),
          style: TextStyle(fontSize: FontScale.caption, color: Theme.of(context).hintColor),
        ),
        _row(
          tr('سياسة الحد الائتماني للعملاء'),
          'customers',
          kCustomerCreditPolicyKey,
          _customers,
        ),
        _row(
          tr('سياسة الحد الائتماني للموردين'),
          'suppliers',
          kSupplierCreditPolicyKey,
          _suppliers,
        ),
        Text(
          tr(
            'ملاحظة: التجاوز في وضع «منع» يتطلب صلاحية «تجاوز الحد الائتماني» (override_credit_limit).',
          ),
          key: const Key('credit_policy_override_note'),
          style: const TextStyle(fontSize: FontScale.caption, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}
