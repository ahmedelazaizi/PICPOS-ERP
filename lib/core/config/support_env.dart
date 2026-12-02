/// متغيرات البيئة الخاصة بالدعم الفني (إعادة ضبط كلمة المرور… إلخ).
///
/// البادئة `PICPOS_<NAME>` فقط.
const String _kSupportEnvPrefix = 'PICPOS';

/// هل ضُبط `<PREFIX>_<name>=1` في [env]؟
bool supportEnvFlag(Map<String, String> env, String name) =>
    env['${_kSupportEnvPrefix}_$name'] == '1';
