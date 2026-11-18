/// Strings of the device key and its «موثَّق» status (S3).
const Map<String, (String, String)> deviceKeyStrings = {
  'deviceFingerprint': ('بصمة الجهاز', 'Device fingerprint'),
  'deviceKeyVerified': (
    'موثَّق من جهاز المكتب',
    'Verified by the office computer',
  ),
  'deviceKeyPending': (
    'بانتظار توثيق جهاز المكتب — قارن البصمة أعلاه بالمعروضة على جهاز المكتب ثم أكّدها هناك',
    'Waiting for the office computer — compare the fingerprint above with the one on the office computer and confirm it there',
  ),
  'deviceKeyMissing': (
    'لا مفتاح لهذا الجهاز — اربطه من جديد من جهاز المكتب',
    'This device has no key — pair it again from the office computer',
  ),
};
