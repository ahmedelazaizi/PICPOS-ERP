import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/tr.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/models/item_card_data.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

String _money(double v) => v.toStringAsFixed(2);
String _yesNo(bool v) => v ? tr('نعم') : tr('لا');

/// عمودان: العنوانُ والقيمة.
class _FactGrid extends StatelessWidget {
  const _FactGrid(this.facts);

  final List<(String, String)> facts;

  @override
  Widget build(BuildContext context) {
    final muted = context.picposMuted;
    return Wrap(
      spacing: 24,
      runSpacing: 14,
      children: [
        for (final (label, value) in facts)
          SizedBox(
            width: 240,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(color: muted, fontSize: 12)),
                const SizedBox(height: 2),
                Text(
                  value.isEmpty ? '—' : value,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// جدولٌ بسيطٌ بأعمدةٍ مرنةٍ (لا يفيض عرضاً).
class _SimpleTable extends StatelessWidget {
  const _SimpleTable({required this.headers, required this.rows, this.empty});

  final List<String> headers;
  final List<List<String>> rows;
  final String? empty;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return PicPosEmptyState(
        icon: PhosphorIconsBold.tray,
        title: empty ?? tr('لا توجد بيانات'),
      );
    }
    final head = Theme.of(context).textTheme.labelLarge?.copyWith(
      color: context.picposMuted,
      fontWeight: FontWeight.w700,
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              for (final h in headers) Expanded(child: Text(h, style: head)),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.separated(
            itemCount: rows.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  for (final c in rows[i])
                    Expanded(child: Text(c, overflow: TextOverflow.ellipsis)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// نظرة عامة: الحقولُ الأساسيّة ومستوى المخزون.
class ItemOverviewTab extends StatelessWidget {
  const ItemOverviewTab({super.key, required this.data});

  final ItemCardData data;

  @override
  Widget build(BuildContext context) {
    final p = data.product;
    final total = data.stockTotal;
    final status = total <= 0
        ? tr('نفد')
        : (total <= p.minStock ? tr('منخفض') : tr('جيد'));
    return SingleChildScrollView(
      child: _FactGrid([
        (tr('الاسم'), trData(p.name)),
        (tr('الكود'), p.code),
        (tr('الباركود'), p.barcode ?? ''),
        (tr('التصنيف'), p.categoryName ?? ''),
        (tr('الوحدة'), data.unitName ?? ''),
        (tr('نوع الصنف'), p.productType),
        (tr('سعر البيع'), _money(p.salePrice)),
        (tr('التكلفة'), _money(p.costPrice)),
        (tr('إجمالي المخزون'), _money(total)),
        (tr('الحد الأدنى'), _money(p.minStock)),
        (tr('مستوى المخزون'), status),
      ]),
    );
  }
}

/// المستودعات: الرصيدُ والمحجوزُ ومتوسطُ التكلفة وسعرُ المستودع.
class ItemWarehousesTab extends StatelessWidget {
  const ItemWarehousesTab({super.key, required this.data});

  final ItemCardData data;

  @override
  Widget build(BuildContext context) => _SimpleTable(
    headers: [
      tr('المستودع'),
      tr('الكمية'),
      tr('المحجوز'),
      tr('متوسط التكلفة'),
      tr('سعر المستودع'),
    ],
    rows: [
      for (final w in data.warehouses)
        [
          trData(w.warehouseName),
          _money(w.quantity),
          _money(w.reserved),
          _money(w.averageCost),
          w.warehousePrice == null ? '—' : _money(w.warehousePrice!),
        ],
    ],
    empty: tr('لا أرصدة لهذا الصنف في أي مستودع'),
  );
}

/// التسعير: الأسعارُ العامّةُ وأسعارُ الوحدات وأسعارُ المستودعات.
class ItemPricingTab extends StatelessWidget {
  const ItemPricingTab({super.key, required this.data});

  final ItemCardData data;

  @override
  Widget build(BuildContext context) {
    final p = data.product;
    final priced = [
      for (final w in data.warehouses)
        if (w.warehousePrice != null) w,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FactGrid([
          (tr('سعر البيع'), _money(p.salePrice)),
          (tr('سعر الجملة'), _money(p.wholesalePrice)),
          (tr('التكلفة'), _money(p.costPrice)),
          (tr('سعر طلبات'), _money(p.priceTalabat)),
          (tr('سعر كريم'), _money(p.priceCareem)),
          (tr('سعر أشيائي'), _money(p.priceAshyae)),
        ]),
        const SizedBox(height: 16),
        Text(
          tr('أسعار المستودعات'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Expanded(
          child: _SimpleTable(
            headers: [tr('المستودع'), tr('سعر البيع')],
            rows: [
              for (final w in priced)
                [trData(w.warehouseName), _money(w.warehousePrice!)],
            ],
            empty: tr('لا أسعار خاصة بالمستودعات'),
          ),
        ),
      ],
    );
  }
}

/// الحركة: حركاتُ المخزون للصنف (الأحدثُ أوّلاً).
class ItemMovementsTab extends ConsumerWidget {
  const ItemMovementsTab({super.key, required this.productId});

  final int productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(productMovementsProvider(productId));
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('$e')),
      data: (moves) {
        final sorted = [...moves]
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return _SimpleTable(
          headers: [
            tr('التاريخ'),
            tr('المستودع'),
            tr('النوع'),
            tr('الكمية'),
            tr('الرصيد بعد'),
          ],
          rows: [
            for (final m in sorted.take(300))
              [
                m.createdAt.toIso8601String().substring(0, 10),
                trData(m.warehouseName ?? ''),
                m.movementType,
                _money(m.quantity),
                _money(m.balanceAfter),
              ],
          ],
          empty: tr('لا توجد حركات لهذا الصنف'),
        );
      },
    );
  }
}

/// الإعدادات: خياراتُ الصنف (للعرض).
class ItemSettingsTab extends StatelessWidget {
  const ItemSettingsTab({super.key, required this.data});

  final ItemCardData data;

  @override
  Widget build(BuildContext context) {
    final p = data.product;
    return SingleChildScrollView(
      child: _FactGrid([
        (tr('نشط'), _yesNo(p.isActive)),
        (tr('مقفل'), _yesNo(p.isLocked)),
        (tr('تتبع المخزون'), _yesNo(p.trackInventory)),
        (tr('السماح بالبيع بالسالب'), _yesNo(p.allowNegativeSale)),
        (tr('تتبع الصلاحية'), _yesNo(p.trackExpiry)),
        (tr('أيام الصلاحية الافتراضية'), '${p.defaultShelfDays}'),
        (tr('التنبيه قبل (يوم)'), '${p.alertDaysBefore}'),
        (tr('نسبة الضريبة'), _money(p.taxRate)),
        (tr('معفى من الضريبة'), _yesNo(p.taxExempt)),
        (tr('الحد الأدنى'), _money(p.minStock)),
      ]),
    );
  }
}

/// الهوية والوحدات: الباركوداتُ والوحداتُ وبياناتُ الميزان.
class ItemIdentityTab extends StatelessWidget {
  const ItemIdentityTab({super.key, required this.data});

  final ItemCardData data;

  @override
  Widget build(BuildContext context) {
    final p = data.product;
    final all = [
      if ((p.barcode ?? '').isNotEmpty) p.barcode!,
      ...data.barcodes.where((b) => b != p.barcode),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FactGrid([
          (tr('الباركودات'), all.join('، ')),
          (tr('نوع الميزان'), p.scaleType ?? ''),
          (tr('رقم PLU'), p.scalePluNumber?.toString() ?? ''),
          (tr('يباع بالوزن'), _yesNo(p.isSoldByWeight)),
          (
            tr('سعر الكيلو'),
            p.pricePerUnit == null ? '' : _money(p.pricePerUnit!),
          ),
        ]),
        const SizedBox(height: 16),
        Text(tr('الوحدات'), style: Theme.of(context).textTheme.titleSmall),
        Expanded(
          child: _SimpleTable(
            headers: [
              tr('الوحدة'),
              tr('الباركود'),
              tr('معامل التحويل'),
              tr('السعر'),
            ],
            rows: [
              for (final u in data.units)
                [
                  u.isBase ? '${u.name} (${tr('أساسية')})' : u.name,
                  u.barcode ?? '—',
                  u.factor.toString(),
                  _money(u.salePrice),
                ],
            ],
            empty: tr('لا وحدات إضافية لهذا الصنف'),
          ),
        ),
      ],
    );
  }
}

/// الملفات: صورةُ الصنف ووصفُه وبياناتُه الضريبيّة.
class ItemFilesTab extends StatelessWidget {
  const ItemFilesTab({super.key, required this.data});

  final ItemCardData data;

  @override
  Widget build(BuildContext context) {
    final p = data.product;
    return SingleChildScrollView(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 160,
            height: 160,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border.all(color: context.picposMuted),
              borderRadius: BorderRadius.circular(8),
            ),
            child: p.imageData == null
                ? Text(tr('لا توجد صورة'))
                : Image.memory(p.imageData!, fit: BoxFit.cover),
          ),
          const SizedBox(width: 24),
          Expanded(
            child: _FactGrid([
              (tr('الوصف'), p.description ?? ''),
              (tr('نسبة الضريبة'), _money(p.taxRate)),
              (tr('معفى من الضريبة'), _yesNo(p.taxExempt)),
            ]),
          ),
        ],
      ),
    );
  }
}

/// مواقع المخزون: مواقعُ الصنف المعيَّنةُ في كلّ مستودع.
class ItemLocationsTab extends StatelessWidget {
  const ItemLocationsTab({super.key, required this.data});

  final ItemCardData data;

  @override
  Widget build(BuildContext context) => _SimpleTable(
    headers: [
      tr('المستودع'),
      tr('رمز الموقع'),
      tr('الاسم'),
      tr('الموقع الرئيسي'),
      tr('الحالة'),
    ],
    rows: [
      for (final l in data.locations)
        [
          trData(l.warehouseName),
          l.code,
          l.locationName ?? '—',
          _yesNo(l.isPrimary),
          l.active ? tr('نشط') : tr('معطل'),
        ],
    ],
    empty: tr('لا مواقع معيّنة لهذا الصنف'),
  );
}
