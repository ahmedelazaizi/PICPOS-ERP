import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../core/config/brand.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/models/pos_button_visibility.dart';
import '../../../services/client_write_interceptor.dart';

/// «أزرار نقطة البيع» — شاشةُ إظهار/إخفاء أزرار البيع السريع والسلة.
///
/// تُبنى كلُّها من [kPosButtons] (سجلٌّ واحد). كلُّ تبديلٍ يُحفظ فوراً
/// (محلياً + دفعةٌ للخادم في وضع العميل) ويُبطل مزوِّدَ الزرّ، فلا يوجد
/// «حفظ» مؤجَّلٌ يكتب قيماً قديمة فوق قيمٍ أحدث.
///
/// الأزرارُ الحرجة ([PosButtonSpec.locked]) تظهر معطَّلةً بملاحظة.
class PosButtonsVisibilitySection extends ConsumerStatefulWidget {
  const PosButtonsVisibilitySection({super.key, this.layout});

  /// الواجهةُ المعروضة؛ الافتراضيُّ بحسب العلامة (PicPos أو الكلاسيكيّ).
  final PosLayout? layout;

  @override
  ConsumerState<PosButtonsVisibilitySection> createState() =>
      _PosButtonsVisibilitySectionState();
}

class _PosButtonsVisibilitySectionState
    extends ConsumerState<PosButtonsVisibilitySection> {
  final Map<PosButton, bool> _visible = {};
  bool _loaded = false;

  PosLayout get _layout =>
      widget.layout ?? (Brand.isPicPos ? PosLayout.picpos : PosLayout.classic);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(settingsRepositoryProvider);
    final deliveryDefault = ref.read(posButtonDeliveryDefaultProvider);
    for (final spec in posButtonsFor(_layout)) {
      final raw = spec.locked ? null : await repo.getSetting(spec.settingKey!);
      _visible[spec.id] = isPosButtonVisible(
        spec,
        raw,
        deliveryFeatureEnabled: deliveryDefault,
      );
    }
    if (mounted) setState(() => _loaded = true);
  }

  Future<void> _set(PosButtonSpec spec, bool value) async {
    setState(() => _visible[spec.id] = value);
    await _persist({spec.settingKey!: value.toString()}, [spec.id]);
  }

  Future<void> _restoreDefaults() async {
    final deliveryDefault = ref.read(posButtonDeliveryDefaultProvider);
    final changes = <String, String>{};
    final ids = <PosButton>[];
    for (final spec in posButtonsFor(_layout).where((s) => !s.locked)) {
      final shown = isPosButtonVisible(
        spec,
        null,
        deliveryFeatureEnabled: deliveryDefault,
      );
      changes[spec.settingKey!] = shown.toString();
      ids.add(spec.id);
      _visible[spec.id] = shown;
    }
    setState(() {});
    await _persist(changes, ids);
  }

  Future<void> _persist(
    Map<String, String> changes,
    List<PosButton> ids,
  ) async {
    final repo = ref.read(settingsRepositoryProvider);
    for (final e in changes.entries) {
      await repo.saveSetting(e.key, e.value);
    }
    for (final id in ids) {
      final provider = kPosButtonVisibilityProviders[id];
      if (provider != null) ref.invalidate(provider);
    }
    try {
      await ClientWriteInterceptor.saveSettings(changes);
    } catch (e) {
      // الحفظ المحلي تمّ؛ مزامنةُ الخادم ستُعاد لاحقاً.
      debugPrint('[POS-BUTTONS] server sync failed (local saved): $e');
    }
  }

  static String _groupTitle(PosButtonGroup g) => switch (g) {
    PosButtonGroup.checkout => 'أزرار الدفع والسلة',
    PosButtonGroup.invoices => 'أزرار الفواتير',
    PosButtonGroup.returns => 'أزرار المرتجع والاستبدال والتعليق',
    PosButtonGroup.cart => 'أزرار السلة',
    PosButtonGroup.topBar => 'أزرار الشريط العلوي',
  };

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final specs = posButtonsFor(_layout).toList();
    final children = <Widget>[
      Text(
        tr(
          'اختر الأزرار التي تظهر في شاشة البيع. الإخفاء يعطّل اختصار لوحة المفاتيح للزرّ أيضاً.',
        ),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ];
    for (final group in PosButtonGroup.values) {
      final inGroup = specs.where((s) => s.group == group).toList();
      if (inGroup.isEmpty) continue;
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            tr(_groupTitle(group)),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
      );
      for (final spec in inGroup) {
        children.add(
          CheckboxListTile(
            key: ValueKey('pos_button_${spec.id.name}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(tr(spec.labelAr)),
            subtitle: spec.locked ? Text(tr('لا يمكن إخفاؤه')) : null,
            value: _visible[spec.id] ?? true,
            onChanged: spec.locked ? null : (v) => _set(spec, v ?? true),
          ),
        );
      }
    }
    children.add(
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          key: const ValueKey('pos_buttons_restore_defaults'),
          onPressed: _restoreDefaults,
          child: Text(tr('استعادة الافتراضي')),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}
