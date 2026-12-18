import 'package:flutter/widgets.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'admin_design_strings.dart';
import 'command_strings.dart';
import 'device_key_strings.dart';
import 'notification_strings.dart';
import 'office_ops_strings.dart';
import 'operations_strings.dart';
import 'pin_strings.dart';
import 'reports_strings.dart';

/// Arabic (default) + English strings of PicPos إدارة.
abstract final class S {
  static const table = L10nTable({
    'appTitle': ('PicPos إدارة', 'PicPos Admin'),
    'navDashboard': ('الرئيسية', 'Dashboard'),
    'navApprovals': ('الموافقات', 'Approvals'),
    'navReports': ('التقارير', 'Reports'),
    'navOperations': ('العمليات', 'Operations'),
    'navNotifications': ('الإشعارات', 'Notifications'),
    'navSettings': ('الإعدادات', 'Settings'),
    'dashboardSub': ('مؤشرات اليوم والشهر', "Today's and this month's KPIs"),
    'approvalsSub': (
      'المرتجعات والإجازات والرواتب والتجاوزات',
      'Returns, leave, payroll and overrides',
    ),
    'reportsSub': (
      'الشهر والفروع والمناديب والذمم',
      'Month, branches, reps and balances',
    ),
    'operationsSub': (
      'ما نفّذته من هذا الهاتف ونتيجته',
      'What you sent from this phone and how it ended',
    ),
    'notificationsSub': (
      'تنبيهات تُحسب على هذا الهاتف',
      'Alerts worked out on this phone',
    ),
    'settingsSub': ('اللغة والمظهر والربط', 'Language, theme and pairing'),
    'kpiNetSales': ('صافي المبيعات', 'Net sales'),
    'kpiInvoices': ('عدد الفواتير', 'Invoices'),
    'kpiGrossProfit': ('مجمل الربح', 'Gross profit'),
    'kpiReturns': ('المرتجعات', 'Returns'),
    'kpiAfterPairing': ('يظهر بعد الربط', 'Shown after pairing'),
    'cashBanks': ('النقدية والبنوك', 'Cash & banks'),
    'cashBanksSub': (
      'أرصدة الحسابات في دفتر الأستاذ',
      'General-ledger balances',
    ),
    'notPaired': ('الجهاز غير مربوط بعد', 'This device is not paired yet'),
    'notPairedMsg': (
      'اربط الجوال بجهاز المكتب لعرض البيانات.',
      'Pair this phone with the desktop to see data.',
    ),
    'noVerifiedData': (
      'لا توجد بيانات موثّقة بعد — يتم تحديثها من جهاز المكتب عند المزامنة',
      'No verified data yet — the office computer updates it on sync',
    ),
    'comingTitle': ('قيد الإنشاء', 'Coming soon'),
    'approvalsComing': (
      'صندوق الموافقات قيد الإنشاء — متاح قريباً.',
      'The approvals inbox is under construction — coming soon.',
    ),
    'reportsComing': (
      'التقارير المالية وتصديرها PDF/Excel قيد الإنشاء — متاحة قريباً.',
      'Financial reports with PDF/Excel export are under construction — coming soon.',
    ),
    'operationsComing': (
      'السندات والقيود وحالات الشيكات قيد الإنشاء — متاحة قريباً.',
      'Vouchers, journals and cheque actions are under construction — coming soon.',
    ),
    'notificationsComing': (
      'الإشعارات الفورية قيد الإنشاء — متاحة قريباً.',
      'Instant notifications are under construction — coming soon.',
    ),
    'pairing': ('الربط', 'Pairing'),
    'openPairing': ('فتح شاشة الربط', 'Open pairing screen'),
    'accountDevice': ('الحساب والجهاز', 'Account & device'),
    'boundUser': ('المستخدم', 'User'),
    'boundToUser': (
      'هذا الجوال مربوط بالمستخدم {user}',
      'This phone is paired to {user}',
    ),
    'unknownUser': ('مستخدم غير معروف', 'Unknown user'),
    'pairedStatus': ('الجهاز مربوط', 'Device paired'),
    'logout': ('تسجيل الخروج', 'Sign out'),
    'logoutWarning': (
      'سيتم تسجيل خروجك مع بقاء الجهاز مربوطاً بهذا المستخدم.',
      'You will be signed out; this phone will remain paired to this user.',
    ),
    'switchUserUnpair': (
      'تبديل المستخدم / فك ربط الجهاز',
      'Switch user / unpair device',
    ),
    'unpairDevice': ('فك ربط الجهاز', 'Unpair device'),
    'unpairWarning': (
      'سيُحذف الربط من هذا الجوال. للدخول بمستخدم آخر، ستحتاج رمز ربط جديداً من جهاز المكتب: ربط التطبيقات والأجهزة ← تطبيق الإدارة ← ربط جوال.',
      'Pairing will be removed from this phone. To use another account, get a new pairing code on the office computer: Link apps & devices → Admin app → Pair phone.',
    ),
    'revokeOnDesktop': (
      'تعذّر إلغاء الربط على الخادم. ألغِ الجهاز من جهاز المكتب عند عودة الاتصال.',
      'Could not revoke on the server. Revoke this device from the office computer when connected.',
    ),
    'cancel': ('إلغاء', 'Cancel'),
    'keyFingerprintTitle': ('تأكيد مفتاح التوقيع', 'Confirm the signing key'),
    'keyFingerprintBody': (
      'قارن هذه البصمة بالبصمة المعروضة في برنامج المكتب (ربط التطبيقات والأجهزة). إن اختلفت فلا تتابع.',
      'Compare this fingerprint with the one shown in the office program (Link apps & devices). If they differ, do not continue.',
    ),
    'keyFingerprintMatches': ('البصمة مطابقة', 'It matches'),
    'signing_key_not_confirmed': (
      'لم يُؤكَّد مفتاح التوقيع — أُلغي الربط',
      'Signing key not confirmed — pairing cancelled',
    ),
    'about': ('حول التطبيق', 'About'),
    'version': ('الإصدار {v}', 'Version {v}'),
    'pairTitle': ('ربط هذا الجوال', 'Pair this phone'),
    'pairSub': (
      'بالسحابة وبشبكة المحل معاً',
      'With the cloud and the shop network',
    ),
    'pairStep1': (
      'على جهاز المكتب: المستخدمون ← «ربط جوال» للمستخدم.',
      'On the desktop: Users → “Pair phone” for the user.',
    ),
    'pairStep2': (
      'امسح رمز QR الظاهر على الشاشة.',
      'Scan the QR code shown on the screen.',
    ),
    'pairStep3': (
      'سجّل الدخول بكلمة مرور الجوال ثم اضبط رمز القفل.',
      'Sign in with your mobile password, then set an app PIN.',
    ),
    'scanQr': ('مسح رمز QR', 'Scan QR code'),
    'manualEntry': ('أو أدخل الرمز يدوياً', 'Or enter the code manually'),
    'serverUrl': ('عنوان الخادم', 'Server address'),
    'pairingCode': ('رمز الربط', 'Pairing code'),
    'pair': ('ربط', 'Pair'),
    'previewOnly': (
      'معاينة — الربط متاح قريباً',
      'Preview — pairing coming soon',
    ),
    'previewApp': ('معاينة التطبيق', 'Preview the app'),
    'pasteOffer': (
      'الصق بيانات الربط JSON (اختياري)',
      'Paste pairing JSON (optional)',
    ),
    'signIn': ('تسجيل الدخول', 'Sign in'),
    'username': ('اسم المستخدم', 'Username'),
    'mobilePassword': ('كلمة مرور الجوال', 'Mobile password'),
    'activationCode': ('رمز التفعيل', 'Activation code'),
    'activationCodeHelp': (
      'اختياري: الرمز الظاهر في المكتب (16 خانة). اتركه فارغاً إن كنت تستعمل كلمة مرور.',
      'Optional: the code shown at the office (16 symbols). Leave empty if you use a password.',
    ),
    'invalid_activation_code': (
      'رمز التفعيل غير صحيح؛ تحقق منه',
      'The activation code is not valid; check it',
    ),
    'activationSigningIn': ('جارٍ تسجيل الدخول…', 'Signing in…'),
    'activationEnded': (
      'انتهى تفعيل هذا الهاتف؛ اطلب من المكتب تفعيلاً جديداً',
      'This phone’s activation has ended; ask the office for a new activation',
    ),
    'activationRetryLater': (
      'تعذّر تسجيل الدخول الآن. لم يُحذف شيء، جرّب مرة أخرى.',
      'Could not sign in now. Nothing was removed; try again.',
    ),
    'appPinSetupTitle': ('إعداد رمز قفل التطبيق', 'Set an app lock PIN'),
    'appPinSetupBody': (
      'أنشئ رمز قفل من 6 أرقام لحماية التطبيق واعتماد الأوامر. لا يُحفظ إلا مُتحقّق الرمز في التخزين الآمن',
      'Create a 6-digit PIN to protect the app and approve commands. Only its verifier is stored in secure storage.',
    ),
    'appPinLockedTitle': ('التطبيق مقفل', 'App locked'),
    'appPinLockedBody': (
      'أدخل رمز قفل التطبيق للمتابعة.',
      'Enter your app lock PIN to continue.',
    ),
    'appPin': ('رمز قفل التطبيق', 'App PIN'),
    'confirmAppPin': ('تأكيد رمز القفل', 'Confirm PIN'),
    'saveAppPin': ('حفظ رمز القفل', 'Save PIN'),
    'unlockApp': ('فتح التطبيق', 'Unlock app'),
    'app_pin_mismatch': ('رمزا القفل غير متطابقين', 'PINs do not match'),
    'incorrect_app_pin': ('رمز قفل التطبيق غير صحيح', 'Incorrect app PIN'),
    ...pinStrings,
    ...deviceKeyStrings,
    ...commandStrings,
    ...adminDesignStrings,
    ...reportsStrings,
    ...notificationStrings,
    ...operationsStrings,
    ...officeOpsStrings,
    'invalid_app_pin': (
      'رمز القفل يجب أن يكون 6 أرقام',
      'The PIN must be 6 digits',
    ),
    'requestFailed': ('تعذّر إكمال الطلب', 'Request failed'),
    'unknownError': ('حدث خطأ غير متوقع؛ حاول مجدداً', 'Something went wrong; try again'),
    'invalid_credentials': (
      'اسم المستخدم أو كلمة مرور الجوال غير صحيحة',
      'Wrong username or mobile password',
    ),
    'user_locked': (
      'الحساب مقفل مؤقتاً بعد محاولات خاطئة — انتظر ثم أعد المحاولة',
      'Account temporarily locked after failed attempts — wait and try again',
    ),
    'mobile_access_denied': (
      'هذا المستخدم غير مفعّل لتطبيق الإدارة',
      'This user is not enabled for the admin app',
    ),
    'cameraDenied': (
      'إذن الكاميرا مرفوض. فعّله من إعدادات الهاتف ← التطبيقات ← PicPos إدارة ← الأذونات، أو أدخل بيانات الربط يدوياً أدناه.',
      'Camera permission was denied. Enable it in Phone Settings → Apps → PicPos Admin → Permissions, or enter the pairing details manually below.',
    ),
    'cameraUnavailable': (
      'الكاميرا غير متاحة. أدخل بيانات الربط يدوياً أدناه.',
      'The camera is not available. Enter the pairing details manually below.',
    ),
    'scanRetry': ('إعادة المحاولة', 'Try again'),
    'enterManually': ('إدخال يدوي', 'Enter manually'),
    'qr_invalid': (
      'النص ليس رمز ربط صالحاً.',
      'The text is not a valid pairing code.',
    ),
    'qr_invalid_url': (
      'عنوان الخادم في الرمز غير صالح.',
      'The server address in the code is not valid.',
    ),
    'qr_wrong_kind': (
      'هذا الرمز لتطبيق آخر. اطلب رمز «ربط تطبيق الإدارة» من المكتب.',
      'This code is for another app. Ask the office for an “Admin app” pairing code.',
    ),
    'qr_no_tls': (
      'عنوان الخادم في الرمز غير مشفّر (https)؛ رُفض الربط.',
      'The server address in the code is not encrypted (https); pairing refused.',
    ),
    'invalid_code': ('رمز الربط غير صحيح', 'Invalid pairing code'),
    'code_expired': ('انتهت صلاحية رمز الربط', 'Pairing code expired'),
    'too_many_attempts': (
      'محاولات كثيرة — انتظر ثم أعد المحاولة',
      'Too many attempts — wait and try again',
    ),
    'retrySeconds': (
      'انتظر {seconds} ثانية ثم أعد المحاولة',
      'Wait {seconds} seconds and try again',
    ),
    'refresh': ('تحديث', 'Refresh'),
    'asOf': ('آخر تحديث', 'As of'),
    'staleSnapshot': ('بيانات قديمة', 'Stale data'),
    'unverifiedSnapshots': (
      'تعذّر التحقق من بعض البيانات',
      'Some data could not be verified',
    ),
    'viewOnly': ('للعرض فقط', 'View only'),
    'noPendingApprovals': ('لا توجد موافقات معلّقة', 'No pending approvals'),
    'approve': ('موافقة', 'Approve'),
    'reject': ('رفض', 'Reject'),
    'approveApproval': ('تأكيد الموافقة', 'Confirm approval'),
    'rejectApproval': ('رفض الطلب', 'Reject request'),
    'rejectionReason': ('سبب الرفض', 'Reason for rejection'),
    'approvalSubmitting': ('جارٍ إرسال الأمر…', 'Submitting command…'),
    'approvalQueued': ('في قائمة الانتظار', 'Queued'),
    'approvalProgress': ('قيد التنفيذ', 'In progress'),
    'approvalDone': ('تم التنفيذ', 'Completed'),
    'approvalApproved': ('تم الاعتماد', 'Approved'),
    'approvalRejectDone': ('تم الرفض', 'Rejected'),
    'approvalRejected': ('رفض الخادم الأمر', 'The server rejected the command'),
    'approvalPermissionDenied': (
      'لا تملك صلاحية الاعتماد',
      'Permission denied',
    ),
    'approvalStale': (
      'تغيّر الطلب؛ حدّث البيانات',
      'Request changed; refresh data',
    ),
    'approvalNetworkError': (
      'تعذّر الاتصال؛ لم يُحفظ الأمر دون اتصال',
      'Network error; command was not saved offline',
    ),
    'approvalExpired': ('انتهت صلاحية الأمر', 'Command expired'),
    'approvalRetry': ('إعادة المحاولة', 'Retry'),
    'approvalPoll': ('تحديث الحالة', 'Check status'),
  });

  static Tr of(BuildContext context) => Tr.of(context, table);

  static String errorText(
    BuildContext context,
    String code, {
    Duration? retryAfter,
  }) {
    final t = of(context);
    final message = switch (code) {
      'invalid_credentials' ||
      'invalid_activation_code' ||
      'user_locked' ||
      'mobile_access_denied' ||
      'invalid_code' ||
      'code_expired' ||
      'too_many_attempts' ||
      'signing_key_not_confirmed' ||
      'weak_command_pin' ||
      'password_required' ||
      'app_pin_mismatch' ||
      'incorrect_app_pin' ||
      'invalid_app_pin' ||
      'approvalNetworkError' ||
      'sessionExpired' => t(code),
      'not_json' || 'not_object' || 'invalid_qr' => t('qr_invalid'),
      'invalid_url' => t('qr_invalid_url'),
      'wrong_kind' => t('qr_wrong_kind'),
      'not_https' => t('qr_no_tls'),
      'expired' => t('code_expired'),
      'unknown_error' => t('unknownError'),
      'camera_denied' => t('cameraDenied'),
      'camera_unavailable' => t('cameraUnavailable'),
      _ => code,
    };
    if (retryAfter == null ||
        (code != 'user_locked' && code != 'too_many_attempts')) {
      return message;
    }
    return '$message — ${t('retrySeconds', {'seconds': retryAfter.inSeconds})}';
  }
}
