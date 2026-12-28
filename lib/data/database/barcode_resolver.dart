import 'package:drift/drift.dart';
import 'package:picpos_api_client/picpos_api_client.dart'
    show normalizeScannedBarcode;

import '../../core/i18n/tr.dart';
import 'database.dart';

// ═══════════════════════════════════════════════════════════════════════════
// CANONICAL BARCODE RESOLVER — المصدرُ الوحيدُ لتطبيع الباركود والبحث عنه
// ═══════════════════════════════════════════════════════════════════════════
//
// 🔴 العلّةُ (بلاغ «الصنف غير موجود» في البيع السريع بينما الجرد يقول
// «الباركود موجود»): ثلاثُ مصادرَ للحقيقة بقواعدَ مختلفة —
//   • البحثُ (`getProductByBarcode`): أصنافٌ **نشطةٌ فقط**، باركودٌ رئيسيٌّ
//     أو بديل، بلا باركودات الوحدات، وبلا تطبيعٍ (أرقامٌ هنديّة/مسافات).
//   • التفرّدُ (`barcodeExists`): **كلُّ** الأصناف (ولو غيرَ نشطةٍ/محذوفة)
//     والبدائلُ، وبلا باركودات الوحدات أيضاً.
// فصنفٌ معطَّلٌ/محذوفٌ ناعماً يحمل الباركودَ يمنع إضافتَه لصنفٍ جديد، ولا
// يجده البيعُ — فيبدو الباركودُ «موجوداً وغير موجود». وكذلك باركودُ وحدةٍ.
//
// الآن: نفسُ الدالّتين (`barcodeCandidates` + `findBarcodeMatches`) تخدمان
// البحثَ والتفرّدَ؛ الفرقُ الوحيدُ أنّ البحثَ يطلب النشطَ فقط والتفرّدَ يضمّ
// المعطَّلَ ويسمّي الصنفَ المتعارض. والمحذوفُ خارجَ الاثنين (DEL-1): لا يُحذف
// إلّا صنفٌ بلا تعاملات، ولا سبيلَ لاسترجاعه، فباركودُه يعود حرّاً.

/// أين وُجد الباركود.
enum BarcodeSource { primary, alternate, unit }

/// صفُّ مطابقةٍ واحد.
class BarcodeMatch {
  const BarcodeMatch(this.product, this.source, {this.unit});
  final Product product;
  final BarcodeSource source;
  final ProductUnit? unit;

  /// الصنفُ قابلٌ للبيع الآن (نشطٌ وغيرُ محذوفٍ ناعماً).
  bool get isLive => product.isActive && product.deletedAt == null;
}

/// نسخٌ يُطابَق بها الباركودُ المخزَّن: المطبَّعُ والخامُ المقصوص — فتُلتقط
/// بياناتٌ قديمةٌ خُزِّنت قبل التطبيع بأرقامٍ هنديّةٍ أو بمسافة. وإن كان
/// الباركودُ UPC-A (١٢ رقماً) فنسخةُ EAN-13 بصفرٍ بادئ والعكس، فهما الرمزُ نفسُه.
List<String> barcodeCandidates(String raw) {
  final normalized = normalizeScannedBarcode(raw);
  if (normalized.isEmpty) return const [];
  final out = <String>{normalized, raw.trim()};
  final digitsOnly = RegExp(r'^[0-9]+$').hasMatch(normalized);
  if (digitsOnly) {
    // Legacy rows saved before normalisation may hold Arabic-Indic or
    // Extended (Persian) digits — match them too.
    String shift(int base) => normalized.replaceAllMapped(
        RegExp(r'[0-9]'),
        (m) => String.fromCharCode(base + int.parse(m[0]!)));
    out..add(shift(0x0660))..add(shift(0x06F0));
  }
  if (digitsOnly && normalized.length == 12) out.add('0$normalized');
  if (digitsOnly && normalized.length == 13 && normalized.startsWith('0')) {
    out.add(normalized.substring(1));
  }
  out.removeWhere((s) => s.isEmpty);
  return out.toList();
}

extension BarcodeResolverDao on AppDatabase {
  /// كلُّ الأصناف التي تحمل [raw] — رئيسيّاً أو بديلاً أو باركودَ وحدة.
  /// [includeInactive] = false ⇒ الأصنافُ النشطةُ فقط (البيع)؛ والمحذوفُ مستبعَدٌ دائماً.
  /// [includeDeleted] لتشخيص المسح وحدَه (لا للبيع ولا للتفرّد)، مع [includeInactive].
  /// [excludeProductId] لتعديلِ صنفٍ لا يتعارض مع نفسه.
  Future<List<BarcodeMatch>> findBarcodeMatches(
    String raw, {
    bool includeInactive = false,
    bool includeDeleted = false,
    int? excludeProductId,
  }) async {
    final candidates = barcodeCandidates(raw);
    if (candidates.isEmpty) return const [];
    final out = <BarcodeMatch>[];
    final seen = <String>{};

    bool wanted(Product p) =>
        (excludeProductId == null || p.id != excludeProductId) &&
        (includeDeleted || p.deletedAt == null) &&
        (includeInactive || p.isActive);

    void add(Product p, BarcodeSource s, {ProductUnit? unit}) {
      if (!wanted(p)) return;
      if (seen.add('${p.id}:${s.name}')) {
        out.add(BarcodeMatch(p, s, unit: unit));
      }
    }

    // 1) primary
    final primary = await (select(products)
          ..where((p) => p.barcode.isIn(candidates))
          ..orderBy([(p) => OrderingTerm.asc(p.id)]))
        .get();
    for (final p in primary) {
      add(p, BarcodeSource.primary);
    }

    // 2) alternate barcodes (tombstoned rows do not hold the barcode)
    final alt = await (select(products).join([
      innerJoin(productBarcodes, productBarcodes.productId.equalsExp(products.id)),
    ])
          ..where(productBarcodes.barcode.isIn(candidates) &
              (includeDeleted
                  // Rows tombstoned with their product still identify it.
                  ? productBarcodes.deletedAt.isNull() |
                      products.deletedAt.isNotNull()
                  : productBarcodes.deletedAt.isNull()))
          ..orderBy([OrderingTerm.asc(products.id)]))
        .get();
    for (final r in alt) {
      add(r.readTable(products), BarcodeSource.alternate);
    }

    // 3) unit barcodes
    final unitRows = await (select(products).join([
      innerJoin(productUnits, productUnits.productId.equalsExp(products.id)),
    ])
          ..where(productUnits.barcode.isIn(candidates) &
              (includeDeleted
                  ? productUnits.deletedAt.isNull() |
                      products.deletedAt.isNotNull()
                  : productUnits.deletedAt.isNull()))
          ..orderBy([OrderingTerm.asc(products.id)]))
        .get();
    for (final r in unitRows) {
      add(r.readTable(products), BarcodeSource.unit,
          unit: r.readTable(productUnits));
    }
    return out;
  }

  /// أوّلُ مطابقةٍ بترتيب الأولويّة: رئيسيّ ثم بديل ثم وحدة، النشطُ أوّلاً.
  Future<BarcodeMatch?> resolveBarcode(
    String raw, {
    bool includeInactive = false,
    bool includeDeleted = false,
  }) async {
    final all = await findBarcodeMatches(raw,
        includeInactive: includeInactive, includeDeleted: includeDeleted);
    if (all.isEmpty) return null;
    for (final m in all) {
      if (m.isLive) return m;
    }
    for (final m in all) {
      if (m.product.deletedAt == null) return m;
    }
    return all.first;
  }

  /// التعارضُ الأوّلُ مع [raw] (نشطٌ أو معطَّل)، أو null إن كان الباركودُ حرّاً.
  Future<BarcodeMatch?> findBarcodeConflict(
    String raw, {
    int? excludeProductId,
  }) async {
    final all = await findBarcodeMatches(raw,
        includeInactive: true, excludeProductId: excludeProductId);
    return all.isEmpty ? null : all.first;
  }
}

/// رسالةُ رفضٍ تسمّي الصنفَ المتعارض وحالتَه وما يمكن فعلُه.
String describeBarcodeConflict(String barcode, BarcodeMatch m) {
  final p = m.product;
  final where = switch (m.source) {
    BarcodeSource.primary => tr('باركوده الرئيسي'),
    BarcodeSource.alternate => tr('باركود بديل له'),
    BarcodeSource.unit => tr('باركود إحدى وحداته'),
  };
  final state = p.isActive ? '' : tr(' (غير نشط)');
  final hint = m.isLive
      ? tr('غيّر الباركود أو عدّل الصنف الموجود.')
      : tr('استرجع الصنف من الأصناف غير النشطة أو غيّر باركوده القديم أولاً.');
  return tr('الباركود {b} مستخدم بالفعل في الصنف «{name}» ({code}){state} — {where}. {hint}', {
    'b': normalizeScannedBarcode(barcode),
    'name': p.name,
    'code': p.code,
    'state': state,
    'where': where,
    'hint': hint,
  });
}

/// رسالةُ التعارض الجاهزةُ للعرض، أو null إن كان الباركودُ حرّاً.
Future<String?> barcodeConflictMessage(
  AppDatabase db,
  String raw, {
  int? excludeProductId,
}) async {
  final m = await db.findBarcodeConflict(raw, excludeProductId: excludeProductId);
  return m == null ? null : describeBarcodeConflict(raw, m);
}
