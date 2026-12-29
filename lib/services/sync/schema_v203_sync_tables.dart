// جداول مخطط 203 على السلك (التصميم §3). ليس فيها جداول التقارير الأربعة:
// تبقى على الرئيسي.

/// تُسحب بهذا الترتيب بعد كل آبائها (`products`، `kitchen_stations`،
/// `restaurant_tables`، `parties`، `table_orders`). دلتا فقط: لا استراتيجية لها
/// في `fullSync`، والرئيسي يغلب.
const kV203PullTables = <String>[
  'combo_groups', // → products
  'combo_items', // → combo_groups, products
  'product_channels', // → products
  'product_stations', // → products, kitchen_stations
  'table_bookings', // → restaurant_tables, parties, table_orders
];

/// أدنى مخطط رئيسي يخدم الجدول. ما ليس هنا يخدمه كل رئيسي مدعوم.
const kPullTableHostSchema = <String, int>{
  'combo_groups': 203,
  'combo_items': 203,
  'product_channels': 203,
  'product_stations': 203,
  'table_bookings': 203,
};