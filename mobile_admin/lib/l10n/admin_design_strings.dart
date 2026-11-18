/// Strings added by the shared design-system rollout (AD-1/AD-2). They live in
/// their own partial so `strings.dart` keeps its size budget.
const Map<String, (String, String)> adminDesignStrings = {
  // Hero-bar status on the dashboard while there is no signed-in session.
  'dashStatusOffline': ('غير متصل', 'Offline'),
  // Shown only on a lab build that pins the TLS certificate (never in release).
  'labTlsPinActive': ('تثبيت شهادة TLS للمختبر مفعّل', 'LAB TLS PIN ACTIVE'),
};
