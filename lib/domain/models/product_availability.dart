// إتاحةُ الصنف حسب الفرع والقناة (مخطط 203، `product_channels`). خالصة.

/// [branchId] صفر = كلّ الفروع، و[channel] فارغ = كلّ القنوات.
typedef AvailabilityRule = ({int branchId, String channel, bool available});

/// هل يُباع الصنفُ في [channel] من [branchId]؟ القاعدةُ الأخصُّ تحسم: الفرعُ
/// والقناة، ثم الفرعُ وحدَه، ثم القناةُ وحدَها، ثم العامّة. بلا قاعدةٍ: متاح.
bool isProductAvailable(
  Iterable<AvailabilityRule> rules, {
  required int? branchId,
  required String channel,
}) {
  for (final (branch, name) in [
    if (branchId != null) (branchId, channel),
    if (branchId != null) (branchId, ''),
    (0, channel),
    (0, ''),
  ]) {
    for (final r in rules) {
      if (r.branchId == branch && r.channel == name) return r.available;
    }
  }
  return true;
}
