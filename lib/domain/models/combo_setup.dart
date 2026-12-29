// تعريفُ الكومبو كما يحرّره المديرُ في بطاقة الصنف.

class ComboSetupItem {
  const ComboSetupItem({
    required this.id,
    required this.productId,
    required this.name,
    required this.quantity,
    required this.extraPrice,
    required this.isDefault,
    required this.salePrice,
  });

  final int id;

  /// صنفُ المكوّن.
  final int productId;
  final String name;
  final double quantity;
  final double extraPrice;
  final bool isDefault;

  /// سعرُ مفرقه: وزنُه في توزيع سعر الوجبة.
  final double salePrice;
}

class ComboSetupGroup {
  const ComboSetupGroup({
    required this.id,
    required this.name,
    required this.minSelect,
    required this.maxSelect,
    required this.items,
  });

  final int id;
  final String name;
  final int minSelect;
  final int maxSelect;
  final List<ComboSetupItem> items;
}
