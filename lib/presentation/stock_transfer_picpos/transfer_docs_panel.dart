// لوحةُ «سندات التحويل» لمستودعٍ أو صنف: كلُّ الحالات بشارة حالةٍ ونصِّ أثر
// المخزون (من `transferStateInfo`). تُستعمل في بطاقة المستودع وبطاقة الصنف.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../data/providers/manufacturing_providers.dart'
    show warehouseNameMapProvider;
import '../../data/providers/transfer_docs_for_providers.dart';
import 'transfer_state_banner.dart';
import 'transfer_status_bar.dart' show transferStateLabel;

Color transferStateColor(String state) => switch (state) {
  'in_transit' || 'received_short' => AppColors.warning,
  'rejected' || 'cancelled' => AppColors.error,
  'received' || 'closed' || 'legacy_done' => AppColors.success,
  _ => AppColors.info,
};

class TransferDocsPanel extends ConsumerWidget {
  const TransferDocsPanel({super.key, this.warehouseId, this.productId});

  final int? warehouseId;
  final int? productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(
      transferDocsForProvider((warehouseId: warehouseId, productId: productId)),
    );
    final names = ref.watch(warehouseNameMapProvider);
    String name(Object? id) =>
        id is num ? (names[id.toInt()] ?? '#${id.toInt()}') : '—';
    return Column(
      key: const Key('transfer_docs_panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Text(
            tr('سندات التحويل (كل الحالات)'),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
        async.when(
          loading: () => Padding(
            padding: const EdgeInsets.all(12),
            child: Text(tr('جارٍ التحميل…')),
          ),
          error: (e, _) => Text('$e'),
          data: (docs) => docs.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    tr('لا سندات تحويل'),
                    key: const Key('transfer_docs_empty'),
                  ),
                )
              : Column(
                  children: [
                    for (final d in docs)
                      _TransferDocRow(
                        doc: d,
                        warehouseId: warehouseId,
                        productId: productId,
                        name: name,
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _TransferDocRow extends StatelessWidget {
  const _TransferDocRow({
    required this.doc,
    required this.warehouseId,
    required this.productId,
    required this.name,
  });

  final Map<String, Object?> doc;
  final int? warehouseId;
  final int? productId;
  final String Function(Object?) name;

  @override
  Widget build(BuildContext context) {
    final state = '${doc['state']}';
    final color = transferStateColor(state);
    final from = (doc['warehouseId'] as num?)?.toInt();
    final to = (doc['toWarehouseId'] as num?)?.toInt();
    final id = '${doc['bondNumber'] ?? doc['globalId']}';
    final label = id.length > 12 ? id.substring(0, 8) : id;
    final dir = warehouseId == null
        ? '${name(from)} ← ${name(to)}'
        : (from == warehouseId
              ? tr('صادر إلى {p0}', {'p0': name(to)})
              : tr('وارد من {p0}', {'p0': name(from)}));
    final qty = productId == null ? null : transferDocQtyOf(doc, productId!);
    final ms = doc['createdAt'];
    final day = ms is num
        ? DateTime.fromMillisecondsSinceEpoch(
            ms.toInt(),
          ).toIso8601String().substring(0, 10)
        : '';
    return ListTile(
      key: Key('transfer_doc_row_${doc['globalId']}'),
      dense: true,
      title: Text(
        [label, dir, if (qty != null) '× ${qty.toStringAsFixed(2)}'].join(' · '),
      ),
      subtitle: Text(
        '$day · ${tr('أثر المخزون')}: ${transferStateInfo(state).stockEffect}',
      ),
      trailing: Container(
        key: Key('transfer_state_chip_$state'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          transferStateLabel(state),
          style: TextStyle(
            fontSize: FontScale.micro,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ),
    );
  }
}

/// نسخةٌ قابلةٌ للطيّ للتبويبات الضيّقة (بطاقة الصنف): لا تُبنى ولا تقرأ
/// شيئاً قبل فتحها، وارتفاعُها محدود.
class TransferDocsExpander extends StatelessWidget {
  const TransferDocsExpander({super.key, this.warehouseId, this.productId});

  final int? warehouseId;
  final int? productId;

  @override
  Widget build(BuildContext context) => ExpansionTile(
    key: const Key('transfer_docs_expander'),
    dense: true,
    tilePadding: EdgeInsets.zero,
    title: Text(
      tr('سندات التحويل (كل الحالات)'),
      style: const TextStyle(fontWeight: FontWeight.w800),
    ),
    children: [
      ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 220),
        child: SingleChildScrollView(
          child: TransferDocsPanel(
            warehouseId: warehouseId,
            productId: productId,
          ),
        ),
      ),
    ],
  );
}
