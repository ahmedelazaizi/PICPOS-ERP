/// Strings of the «الإشعارات» tab (CON-P): a notification center that lives in
/// the app only.
const Map<String, (String, String)> notificationStrings = {
  'ntNotWhenClosed': (
    'لا تصل الإشعارات والتطبيق مغلق',
    'Notifications do not arrive while the app is closed',
  ),
  'ntNotWhenClosedHint': (
    'تُحسب الإشعارات على هذا الهاتف عند فتح التطبيق وتحديث بياناته.',
    'Notifications are worked out on this phone when the app is open and refreshes.',
  ),
  'ntEmpty': ('لا توجد إشعارات', 'No notifications'),
  'ntMarkAllRead': ('تعليم الكل كمقروء', 'Mark all as read'),
  'ntUnreadCount': ('غير المقروء: {n}', 'Unread: {n}'),
  'ntApproval': ('طلب موافقة جديد: {what}', 'New approval request: {what}'),
  'ntOffline': (
    'المكتب غير متصل منذ {n} دقيقة',
    'The office has been offline for {n} minutes',
  ),
  'ntStale': (
    'بيانات قديمة: آخر تحديث قبل {n} دقيقة',
    'Stale data: last updated {n} minutes ago',
  ),
  'ntUnverified': (
    'تعذّر التحقق من بعض البيانات',
    'Some data could not be verified',
  ),
  'ntCommandDone': ('نُفِّذ أمرك', 'Your command was carried out'),
  'ntCommandRejected': ('رُفض أمرك: {reason}', 'Your command was refused: {reason}'),
  'ntCommandRejectedNoReason': ('رُفض أمرك', 'Your command was refused'),
  'ntCommandExpired': ('انتهت صلاحية أمرك', 'Your command expired'),
  'ntTabCount': ('{label} ({n})', '{label} ({n})'),
};
