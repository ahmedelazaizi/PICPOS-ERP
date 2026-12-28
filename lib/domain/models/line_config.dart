// هويّةُ سطرِ الطاولة: الصنفُ وحدَه لا يكفي، فالكبيرُ بجبنةٍ والعاديُّ صنفٌ
// واحدٌ بسعرين ونصَّين. النصُّ هو ملاحظةُ السطر المركّبة (الإضافاتُ وملاحظةُ
// الكاشير) كما تُحفَظ في `table_order_items.notes` و`work_order_items.notes`.

/// سطرٌ كما يعرفه المطبخ: بلا سعر، فالتذكرةُ لا تحمله.
typedef KitchenLineKey = ({int productId, String note});

/// سطرٌ على الطلب: التكوينُ نفسُه بسعرين سطران.
typedef OrderLineKey = ({int productId, String price, String note});

KitchenLineKey kitchenLineKey(int productId, [String? note]) =>
    (productId: productId, note: kitchenNote(note));

OrderLineKey orderLineKey(int productId, double unitPrice, [String? note]) => (
      productId: productId,
      // نصٌّ لا كسرٌ ثنائيّ: السعرُ يعبر السلكَ وقاعدتين.
      price: unitPrice.toStringAsFixed(6),
      note: note?.trim() ?? '',
    );

/// وسما التذكرة قبل نصِّ السطر («زيادة — +جبنة»)، بلغتَي الواجهة: التذكرةُ
/// تُكتب بلغة الرئيسي وتُقرأ على جهازٍ قد تكون لغتُه أخرى.
const Set<String> kKitchenLineMarks = {
  'زيادة', 'إلغاء', 'Increase', 'Cancel', //
};
const String kKitchenMarkSeparator = ' — ';

/// بادئتا اسم العرض على السطر؛ يفهمهما الكاشيرُ لا الطبّاخ.
const List<String> _offerPrefixes = [
  'عرض:', 'عرض (يدوي):', 'Offer:', 'Offer (manual):', //
];

/// نصُّ السطر كما يخصّ المطبخ: بلا وسمِ التذكرة ولا اسمِ العرض. فارغٌ لسطرٍ
/// عاديّ.
String kitchenNote(String? note) {
  var text = note?.trim() ?? '';
  if (text.isEmpty) return '';
  final mark = text.split(kKitchenMarkSeparator).first;
  if (kKitchenLineMarks.contains(mark)) {
    text = text.length == mark.length
        ? ''
        : text.substring(mark.length + kKitchenMarkSeparator.length);
  }
  if (_offerPrefixes.any(text.startsWith)) {
    final end = text.indexOf(' | ');
    text = end < 0 ? '' : text.substring(end + 3);
  }
  return text.trim();
}

/// يجمع كمّيّاتِ [lines] على مفاتيحها.
Map<K, double> sumLines<K>(Iterable<(K, double)> lines) {
  final out = <K, double>{};
  for (final (key, quantity) in lines) {
    out[key] = (out[key] ?? 0) + quantity;
  }
  return out;
}

/// تساوي مجموعتَي كمّيّات، والغائبُ صفر.
bool sameLines<K>(Map<K, double> a, Map<K, double> b) => {...a.keys, ...b.keys}
    .every((k) => ((a[k] ?? 0) - (b[k] ?? 0)).abs() < 1e-9);
