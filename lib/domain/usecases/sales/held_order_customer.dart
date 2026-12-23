import 'dart:convert';

/// اسم/هاتف/ملاحظة «العميل لمرّة واحدة» على الفاتورة المعلّقة، مع الاسم المختار
/// في السلّة. يُخزَّن JSON في عمود `held_orders.note` القائم (بلا تغيير مخطط؛
/// الطلبات القديمة عمودها فارغ).
class HeldOneTimeCustomer {
  const HeldOneTimeCustomer({this.name, this.phone, this.note});

  final String? name;
  final String? phone;
  final String? note;

  bool get isEmpty => name == null && phone == null && note == null;

  String? encode(String? selectedName) => isEmpty
      ? null
      : jsonEncode({
          'selectedName': selectedName,
          'adhocName': name,
          'adhocPhone': phone,
          'adhocNote': note,
        });

  /// [storedName] = `held_orders.customer_name`، وهو المرجع حين لا توجد حمولة.
  static ({String? selectedName, HeldOneTimeCustomer oneTime}) decode(
      String? stored, String? storedName) {
    if (stored != null && stored.startsWith('{')) {
      try {
        final m = jsonDecode(stored) as Map<String, dynamic>;
        return (
          selectedName: m['selectedName'] as String?,
          oneTime: HeldOneTimeCustomer(
            name: m['adhocName'] as String?,
            phone: m['adhocPhone'] as String?,
            note: m['adhocNote'] as String?,
          ),
        );
      } on FormatException {
        // ليست حمولتنا: ملاحظة نصية عادية.
      }
    }
    return (selectedName: storedName, oneTime: const HeldOneTimeCustomer());
  }
}
