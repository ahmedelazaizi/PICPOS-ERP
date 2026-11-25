/// مخطط 201 §7-ب «إصدار المزامنة N»: جداول الحجوزات الخمسة المتقاعدة.
///
/// أصنافها أُزيلت من Drift وجداولها باقية فعلياً في القواعد المرقّاة حتى
/// الإسقاط المؤجَّل. خرجت من كل قوائم المزامنة (`pullTables` وما يتبعها)،
/// لكن عميلاً أقدم (200) ما زال يطلب سحبها: يردّ الخادم عليه بقائمة فارغة
/// ناجحة بدل 403 أو خطأ SQL، فيتقدّم عنده كل شيء بلا ضجيج.
///
/// تُفحص هذه المجموعة **قبل** `_syncPullTables.contains` في `_getSyncPull`.
const Set<String> kRetiredSyncTables = {
  'booking_resources',
  'booking_services',
  'bookings',
  'booking_reminders',
  'table_reservations',
};
