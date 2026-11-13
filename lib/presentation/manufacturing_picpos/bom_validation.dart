import 'package:picpos_erp/core/i18n/tr.dart';

/// سطر مكوّنٍ كما أدخله المستخدم في محرر قائمة المكوّنات.
class BomLineInput {
  const BomLineInput({
    required this.rawMaterialId,
    required this.quantity,
    required this.baseFactor,
    required this.wastagePercent,
  });

  final int? rawMaterialId;
  final double? quantity;
  final double? baseFactor;
  final double? wastagePercent;
}

/// تحقق خالص (بلا قاعدة بيانات) من مدخلات القائمة. يعيد أول رسالة خطأ بالعربية
/// أو `null` إن كانت المدخلات سليمة.
///
/// القواعد: كود غير فارغ، منتج تام، ناتج متوقع > 0، مكوّن واحد على الأقل، وفي
/// كل سطر: خامة مختارة، كمية > 0، معامل تحويل > 0، هالك ≥ 0، ولا يتكرر المكوّن،
/// ولا يكون المكوّن هو المنتج التام نفسه.
String? validateBomInput({
  required String code,
  required int? finishedProductId,
  required double? expectedQuantity,
  required List<BomLineInput> lines,
}) {
  if (code.trim().isEmpty) return tr('أدخل كود القائمة.');
  if (finishedProductId == null) return tr('اختر المنتج التام.');
  if (expectedQuantity == null || expectedQuantity <= 0) {
    return tr('كمية الناتج المتوقعة يجب أن تكون أكبر من صفر.');
  }
  if (lines.isEmpty) return tr('أضف مكوّناً واحداً على الأقل.');
  final seen = <int>{};
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final n = i + 1;
    final material = line.rawMaterialId;
    if (material == null) return tr('اختر الخامة في السطر {p0}.', {'p0': n});
    if (material == finishedProductId) {
      return tr('السطر {p0}: المكوّن هو المنتج التام نفسه.', {'p0': n});
    }
    if (!seen.add(material)) {
      return tr('السطر {p0}: الخامة مكرّرة في القائمة.', {'p0': n});
    }
    final q = line.quantity;
    if (q == null || q <= 0) {
      return tr('السطر {p0}: الكمية يجب أن تكون أكبر من صفر.', {'p0': n});
    }
    final f = line.baseFactor;
    if (f == null || f <= 0) {
      return tr('السطر {p0}: معامل التحويل يجب أن يكون أكبر من صفر.',
          {'p0': n});
    }
    final w = line.wastagePercent;
    if (w == null || w < 0) {
      return tr('السطر {p0}: نسبة الهالك لا تكون سالبة.', {'p0': n});
    }
  }
  return null;
}

/// يكشف الدوران في القوائم: هل يؤدي أحد المكوّنات — مباشرةً أو عبر قوائم
/// المنتجات نصف المصنّعة — إلى [finishedProductId]؟ يعيد رسالة أو `null`.
///
/// [childrenOf] يعيد مكوّنات القوائم النشطة للمنتج المعطى (فارغة إن لم يكن له
/// قائمة). العمق محدود بالمنتجات المزارة فلا حلقة لا نهائية.
Future<String?> findBomCycle({
  required int finishedProductId,
  required Iterable<int> componentIds,
  required Future<List<int>> Function(int productId) childrenOf,
}) async {
  final visited = <int>{};
  Future<bool> reaches(int product) async {
    if (product == finishedProductId) return true;
    if (!visited.add(product)) return false;
    for (final child in await childrenOf(product)) {
      if (await reaches(child)) return true;
    }
    return false;
  }

  for (final id in componentIds) {
    if (await reaches(id)) {
      return tr('قائمة دائرية: أحد المكوّنات يتكوّن بدوره من هذا المنتج التام.');
    }
  }
  return null;
}
