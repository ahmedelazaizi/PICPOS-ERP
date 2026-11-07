import 'package:flutter/widgets.dart';
import 'package:picpos_ui/picpos_ui.dart';

/// Arabic (default) + English strings of PicPos كاشير.
abstract final class S {
  static const table = L10nTable({
    'appTitle': ('PicPos كاشير', 'PicPos Cashier'),
    'navSale': ('البيع', 'Sale'),
    'navHeld': ('المعلّقة', 'Held'),
    'navShift': ('الوردية', 'Shift'),
    'navReturns': ('المرتجعات', 'Returns'),
    'navSettings': ('الإعدادات', 'Settings'),
    'saleSub': ('الأصناف والسلة والدفع', 'Items, cart and payment'),
    'heldSub': (
      'طلبات الخادم والمسودات المحلية الخاصة بالمستخدم والفرع',
      'Server holds and local drafts for this user and branch',
    ),
    'shiftSub': (
      'فتح الوردية وإغلاقها وجرد الدرج',
      'Open, close and count the drawer',
    ),
    'returnsSub': ('مرتجع برقم الفاتورة', 'Return by invoice number'),
    'settingsSub': (
      'اللغة والمظهر والطابعة والربط',
      'Language, theme, printer and pairing',
    ),
    'items': ('الأصناف', 'Items'),
    'itemsMsg': (
      'هذه معاينة فقط؛ عرض الأصناف والبحث غير متاح.',
      'Preview only. Items and search are not available.',
    ),
    'itemsEmpty': (
      'لا توجد أصناف متاحة لهذا الفرع بعد.',
      'No items are available for this branch yet.',
    ),
    'err_insufficient_stock': (
      'الصنف غير متوفر في أي مستودع. سجّل رصيداً افتتاحياً أو فاتورة شراء أولاً.',
      'The item is unavailable in every warehouse. Record opening stock or a purchase invoice first.',
    ),
    'err_internal_error': (
      'تعذّر إتمام العملية بسبب خطأ في جهاز المكتب.',
      'The desktop could not complete the operation due to an internal error.',
    ),
    'err_http_500': (
      'حدث خطأ في جهاز المكتب أثناء معالجة العملية. أعد المحاولة لاحقاً.',
      'The desktop encountered an error processing this operation. Try again later.',
    ),
    'scanOrSearch': (
      'امسح الباركود أو ابحث عن صنف',
      'Scan a barcode or search an item',
    ),
    'cart': ('السلة', 'Cart'),
    'cartEmpty': ('السلة فارغة', 'Cart is empty'),
    'subtotal': ('المجموع', 'Subtotal'),
    'tax': ('الضريبة', 'Tax'),
    'total': ('الإجمالي', 'Total'),
    'pay': ('الدفع', 'Pay'),
    'previewAction': ('معاينة السعر', 'Preview price'),
    'totalsMismatch': (
      'تغيّرت الأسعار أو الضريبة؛ أعد معاينة السعر ثم ادفع',
      'Prices or tax changed; preview the price again, then pay',
    ),
    'holdCart': ('تعليق الطلب', 'Hold order'),
    'pendingNotSynced': (
      'معلّق محلياً — لم تتم المزامنة',
      'Pending — not synced',
    ),
    'holdAccepted': ('تم حفظ المعلّق على الخادم', 'Hold saved on server'),
    'heldOrders': ('الطلبات المعلّقة', 'Held orders'),
    'localHoldDrafts': ('المسودات المحلية', 'Local drafts'),
    'noServerHolds': ('لا توجد طلبات معلّقة على الخادم.', 'No server holds.'),
    'noLocalHoldDrafts': (
      'لا توجد مسودات محلية غير متزامنة.',
      'No unsynced local drafts.',
    ),
    'syncHolds': ('مزامنة المسودات', 'Sync drafts'),
    'discount': ('الخصم', 'Discount'),
    'invoiceDiscount': ('خصم الفاتورة', 'Invoice discount'),
    'restoreHold': (
      'استعادة المعلّق المنتهي كطلب جديد',
      'Restore expired hold as a new hold',
    ),
    'resumeHold': ('متابعة المعلّق', 'Resume hold'),
    'keepOldPrice': ('الاحتفاظ بالسعر الأصلي', 'Keep original price'),
    'priceOverrideReason': (
      'سبب الاحتفاظ بالسعر الأصلي',
      'Reason for keeping the original price',
    ),
    'priceOverrideReasonRequired': (
      'أدخل سبب الاحتفاظ بالسعر الأصلي.',
      'Enter a reason for keeping the original price.',
    ),
    'priceOverrideAvailable': (
      'صلاحية الاحتفاظ بالسعر متاحة.',
      'Permission to keep the original price is available.',
    ),
    'priceOverrideUnavailable': (
      'لا تملك صلاحية الاحتفاظ بالسعر الأصلي.',
      'You cannot keep the original price.',
    ),
    'editHold': ('تحرير التعليق', 'Edit hold'),
    'cancelHold': ('إلغاء التعليق', 'Cancel hold'),
    'cancelReason': ('سبب الإلغاء', 'Cancellation reason'),
    'saveHoldChanges': ('حفظ التعديل', 'Save hold changes'),
    'continueAction': ('متابعة', 'Continue'),
    'repricingDifferences': (
      'فروق الأسعار الحالية',
      'Current pricing differences',
    ),
    'stock': ('المخزون', 'Stock'),
    'onlineStatus': ('متصل', 'Online'),
    'offlineStatus': ('غير متصل', 'Offline'),
    'syncOffline': (
      'مزامنة المبيعات والتحقق من الاتصال',
      'Sync sales and check connection',
    ),
    'offlineCatalogNote': (
      'غير متصل — استخدام الأصناف المحفوظة ({time})',
      'Offline — using saved catalog ({time})',
    ),
    'localPreviewAction': ('معاينة السعر محلياً', 'Preview price (local)'),
    'localPreviewLabel': (
      'معاينة محلية — لم تُرسل إلى جهاز المكتب',
      'Local preview — not sent to the desktop',
    ),
    'localReceiptPending': (
      'محفوظة محلياً — بانتظار الإرسال',
      'Saved locally — waiting to send',
    ),
    'outboxCounts': (
      'مبيعات معلّقة: {pending} · مرفوضة: {rejected}',
      'Pending sales: {pending} · Rejected: {rejected}',
    ),
    'discardRejected': ('حذف المرفوضة', 'Discard rejected'),
    'syncedReceiptNumber': (
      'تم الإرسال إلى جهاز المكتب — الإيصال {number}',
      'Sent to desktop — receipt {number}',
    ),
    'receiptTitle': ('الإيصال {number}', 'Receipt {number}'),
    'receiptClose': ('إغلاق', 'Close'),
    'cashSafeUnavailable': (
      'لا توجد خزنة نقدية متاحة.',
      'No cash safe is available.',
    ),
    'retry': ('إعادة المحاولة', 'Retry'),
    'comingTitle': ('قيد الإنشاء', 'Coming soon'),
    'heldComing': (
      'هذه معاينة فقط؛ الطلبات المعلّقة غير متاحة.',
      'Preview only. Held orders are not available.',
    ),
    'shiftComing': (
      'هذه معاينة فقط؛ إدارة الورديات غير متاحة.',
      'Preview only. Shift management is not available.',
    ),
    'returnsComing': (
      'هذه معاينة فقط؛ المرتجعات غير متاحة.',
      'Preview only. Returns are not available.',
    ),
    'printer': ('الطابعة', 'Printer'),
    'printerMsg': (
      'هذه معاينة فقط؛ إعداد الطابعة غير متاح.',
      'Preview only. Printer setup is not available.',
    ),
    'pairing': ('الربط', 'Pairing'),
    'openPairing': ('شاشة الربط', 'Pairing screen'),
    'about': ('حول التطبيق', 'About'),
    'version': ('الإصدار {v}', 'Version {v}'),
    'pairTitle': ('ربط جهاز الكاشير', 'Pair this cashier tablet'),
    'pairSub': (
      'بجهاز المكتب الرئيسي عبر شبكة المحل',
      'With the main desktop over the shop network',
    ),
    'pairStep1': (
      'على جهاز المكتب: «ربط جهاز» ← نوع الجهاز «نقطة بيع (كاشير / مندوب)» ← اختر الفرع.',
      'On the desktop: "Pair device" → device kind "Point of sale (cashier / rep)" → choose the branch.',
    ),
    'pairStep2': (
      'امسح رمز QR الظاهر على الشاشة، أو أدخل البيانات يدوياً أدناه.',
      'Scan the QR code shown on screen, or enter the details below.',
    ),
    'pairStep3': (
      'بعد الربط سجّل دخول الكاشير؛ الفرع ثابت بالرمز.',
      'After pairing, sign the cashier in; the branch is fixed by the code.',
    ),
    'scanQr': ('مسح رمز QR', 'Scan QR code'),
    'manualEntry': ('أو أدخل الرمز يدوياً', 'Or enter the code manually'),
    'serverAddress': ('عنوان جهاز المكتب', 'Desktop address'),
    'pairingCode': ('رمز الربط', 'Pairing code'),
    'pair': ('ربط', 'Pair'),
    'previewStatus': ('معاينة فقط', 'Preview only'),
    'previewApp': ('معاينة التطبيق', 'Preview the app'),
    'pairFingerprint': (
      'بصمة شهادة جهاز المكتب (SHA-256)',
      'Desktop certificate fingerprint (SHA-256)',
    ),
    'pairBusy': ('جارٍ الربط…', 'Pairing…'),
    'cameraUnavailable': (
      'الكاميرا غير متاحة. أدخل بيانات الربط يدوياً.',
      'The camera is not available. Enter the pairing details manually.',
    ),
    'cancel': ('إلغاء', 'Cancel'),
    'unpairedNotice': (
      'أُلغي ربط هذا الجهاز من المكتب ومُسحت بياناته. اربطه من جديد.',
      'The office unpaired this tablet and its data was wiped. Pair it again.',
    ),
    'signInTitle': ('تسجيل دخول الكاشير', 'Cashier sign-in'),
    'signInSub': (
      'الفرع {branch} · الجهاز {terminal}',
      'Branch {branch} · Terminal {terminal}',
    ),
    'username': ('اسم المستخدم', 'Username'),
    'password': ('كلمة المرور', 'Password'),
    'signIn': ('دخول', 'Sign in'),
    'signingIn': ('جارٍ الدخول…', 'Signing in…'),
    'unpairDevice': ('إلغاء ربط هذا الجهاز', 'Unpair this tablet'),
    'err_incomplete': (
      'البيانات ناقصة: العنوان والرمز والبصمة كلها مطلوبة.',
      'Details are incomplete: address, code and fingerprint are all required.',
    ),
    'err_no_fingerprint': (
      'بصمة الشهادة مطلوبة؛ الربط بلا بصمة غير آمن.',
      'The certificate fingerprint is required; pairing without it is not safe.',
    ),
    'err_not_json': (
      'النص ليس رمز ربط صالحاً.',
      'The text is not a valid pairing code.',
    ),
    'err_not_object': (
      'النص ليس رمز ربط صالحاً.',
      'The text is not a valid pairing code.',
    ),
    'err_not_https': (
      'عنوان الجهاز يجب أن يكون https.',
      'The desktop address must be https.',
    ),
    'err_bad_kind': ('نوع الربط غير معروف.', 'Unknown pairing kind.'),
    'err_wrong_kind': (
      'هذا الرمز لنوع جهاز آخر. اطلب رمز «نقطة بيع» من المكتب.',
      'This code is for another device kind. Ask the office for a "Point of sale" code.',
    ),
    'err_expired': (
      'انتهت صلاحية الرمز. اطلب رمزاً جديداً من المكتب.',
      'The code expired. Ask the office for a new one.',
    ),
    'err_no_tls': (
      'جهاز المكتب لا يستعمل اتصالاً مشفّراً؛ رُفض الربط.',
      'The desktop is not using an encrypted connection; pairing refused.',
    ),
    'err_invalid_code': (
      'الرمز غير صحيح أو مستعمل أو منتهٍ، أو لنوع جهاز آخر.',
      'The code is wrong, already used, expired or for another device kind.',
    ),
    'err_clearSaleBeforeEditHold': (
      'أكمل أو عالج السلة الحالية قبل تحرير طلب معلّق.',
      'Finish or resolve the current sale before editing a hold.',
    ),
    'err_active_hold_requires_lock': (
      'استأنف التعليق النشط عبر القفل؛ لا يُنشأ تعليق جديد منه.',
      'Resume an active hold through its lock; it cannot be cloned.',
    ),
    'err_source_price_mismatch': (
      'السعر المحتفظ به لا يطابق السعر الأصلي للصنف في التعليق.',
      'The retained price does not match the product price in the source hold.',
    ),
    'err_network': (
      'تعذّر الوصول إلى جهاز المكتب. تحقّق من الشبكة والعنوان والبصمة.',
      'Cannot reach the desktop. Check the network, the address and the fingerprint.',
    ),
    'err_unauthorized': (
      'بيانات الدخول غير صحيحة.',
      'The sign-in details are wrong.',
    ),
    'err_invalid_credentials': (
      'اسم المستخدم أو كلمة المرور غير صحيحة.',
      'The username or password is wrong.',
    ),
    'err_locked_out': (
      'الحساب مقفل مؤقتاً بعد محاولات خاطئة. حاول لاحقاً.',
      'The account is temporarily locked after wrong attempts. Try again later.',
    ),
    'err_password_change_required': (
      'يجب تغيير كلمة المرور على جهاز المكتب أولاً.',
      'The password must be changed on the desktop first.',
    ),
    'err_pos_access_denied': (
      'هذا المستخدم لا يملك صلاحية نقطة البيع على جهاز الكاشير.',
      'This user has no point-of-sale access on a cashier tablet.',
    ),
    'err_branch_access_denied': (
      'هذا المستخدم ليس من فرع هذا الجهاز.',
      'This user is not assigned to this tablet\'s branch.',
    ),
    'err_device_revoked': (
      'أُلغي ربط هذا الجهاز من المكتب.',
      'The office unpaired this tablet.',
    ),
    'err_device_scope': (
      'هذا الجهاز لا يملك صلاحية هذا الإجراء.',
      'This tablet is not allowed to do that.',
    ),
    'err_permission_denied': (
      'ليست لديك صلاحية لهذا الإجراء.',
      'You do not have permission for that.',
    ),
    'err_rate_limited': (
      'محاولات كثيرة. انتظر قليلاً ثم أعد المحاولة.',
      'Too many attempts. Wait a moment and try again.',
    ),
    'err_unavailable': (
      'جهاز المكتب غير متاح الآن.',
      'The desktop is not available right now.',
    ),
    'err_rejected': (
      'رفض جهاز المكتب الطلب.',
      'The desktop rejected the request.',
    ),
    'err_unknown': ('حدث خطأ غير متوقع.', 'Something went wrong.'),
  });

  static Tr of(BuildContext context) => Tr.of(context, table);

  /// Message of a stable error code (`err_<code>`); `err_unknown` if none.
  static String errorText(BuildContext context, String code) {
    final key = 'err_${code.toLowerCase()}';
    return of(context)(table.entries.containsKey(key) ? key : 'err_unknown');
  }
}
