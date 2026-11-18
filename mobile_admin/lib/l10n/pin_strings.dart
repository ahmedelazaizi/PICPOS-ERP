/// Strings of the PIN attempt limit and the command PIN dialog (S2).
const Map<String, (String, String)> pinStrings = {
  'pinWrongBeforeLock': (
    'رمز قفل التطبيق غير صحيح — تبقّى {n} محاولات قبل القفل المؤقت',
    'Incorrect app PIN — {n} attempts left before a temporary lock',
  ),
  'pinWrongLocked': (
    'رمز قفل التطبيق غير صحيح — الإدخال مقفل {seconds} ثانية، وتبقّى {n} محاولات قبل مسح بيانات الجهاز',
    'Incorrect app PIN — entry locked for {seconds} s; {n} attempts left before this device is wiped',
  ),
  'pinLocked': (
    'الإدخال مقفل مؤقتاً — انتظر {seconds} ثانية، وتبقّى {n} محاولات قبل مسح بيانات الجهاز',
    'Entry is temporarily locked — wait {seconds} s; {n} attempts left before this device is wiped',
  ),
  'pinWiped': (
    'تجاوزت عدد المحاولات المسموح؛ مُسحت بيانات الجهاز. اربطه من جديد من جهاز المكتب.',
    'Too many wrong attempts; this device was wiped. Pair it again from the office computer.',
  ),
  'commandPinTitle': ('تأكيد بالرمز', 'Confirm with your PIN'),
  'commandPinBody': (
    'أدخل رمز القفل لاعتماد الأوامر. يبقى صالحاً 5 دقائق.',
    'Enter your app PIN to approve commands. It stays valid for 5 minutes.',
  ),
  'commandPinConfirm': ('تأكيد', 'Confirm'),
  'commandPinChangeTitle': ('غيّر رمز القفل', 'Change your PIN'),
  'commandPinChangeBody': (
    'الأوامر تتطلب رمزاً من 6 أرقام لا يكون مكرراً ولا متسلسلاً (مثل 000000 أو 123456). اختر رمزاً جديداً وأدخل كلمة مرور الجوال لتأكيد هويتك.',
    'Commands need a 6-digit PIN that is not repeated or sequential (like 000000 or 123456). Choose a new one and enter your mobile password to confirm it is you.',
  ),
  'newAppPin': ('الرمز الجديد', 'New PIN'),
  'commandPinSave': ('حفظ ومتابعة', 'Save and continue'),
  'weak_command_pin': (
    'الرمز يجب أن يكون 6 أرقام، غير مكرر وغير متسلسل',
    'The PIN must be 6 digits, not repeated and not sequential',
  ),
  'sessionExpired': (
    'انتهت الجلسة — سجّل الدخول من جديد',
    'Session expired — sign in again',
  ),
};
