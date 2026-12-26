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
    'viewItems': ('الأصناف', 'Items'),
    'viewInvoice': ('الفاتورة ({count})', 'Invoice ({count})'),
    'lastReceipt': ('آخر إيصال', 'Last receipt'),
    'openReturns': ('مرتجع', 'Return'),
    'estimatedTotal': ('تقديري', 'Estimated'),
    'heldSub': (
      'طلبات الخادم والمسودات المحلية الخاصة بالمستخدم والفرع',
      'Server holds and local drafts for this user and branch',
    ),
    'shiftSub': (
      'فتح الوردية وإغلاقها وجرد الدرج',
      'Open, close and count the drawer',
    ),
    'shiftNoOpen': (
      'لا توجد وردية مفتوحة. افتح وردية للبدء بالبيع.',
      'No open shift. Open a shift before selling.',
    ),
    'shiftOpeningCash': ('النقد الافتتاحي', 'Opening cash'),
    'shiftOpen': ('فتح الوردية', 'Open shift'),
    'shiftNumber': ('رقم الوردية', 'Shift number'),
    'shiftOpenedAt': ('وقت الفتح', 'Opened at'),
    'shiftClosedAt': ('وقت الإغلاق', 'Closed at'),
    'shiftCashier': ('الكاشير', 'Cashier'),
    'shiftBranch': ('الفرع', 'Branch'),
    'shiftSalesCount': ('عدد المبيعات', 'Sales count'),
    'shiftSalesTotal': ('إجمالي المبيعات', 'Sales total'),
    'shiftBankTotal': ('صافي البنك / البطاقات — خارج الدرج', 'Net bank / cards — outside drawer'),
    'shiftClickTotal': ('صافي Click — خارج الدرج', 'Net Click — outside drawer'),
    'shiftCreditTotal': ('مبيعات آجلة — خارج الدرج', 'Credit sales — outside drawer'),
    'shiftClose': ('إغلاق الوردية', 'Close shift'),
    'shiftBlindCount': (
      'أدخل النقد المعدود؛ لن يظهر الرصيد المتوقع قبل الإرسال.',
      'Enter the counted cash; expected cash stays hidden until submission.',
    ),
    'shiftCountedCash': ('النقد المعدود', 'Counted cash'),
    'shiftNotes': ('ملاحظة اختيارية', 'Optional note'),
    'shiftApprovalRequired': (
      'موافقة مدير على فرق الوردية',
      'Manager approval for shift variance',
    ),
    'shiftApprovalHelp': (
      'يلزم اعتماد مستخدم آخر مخوّل. أدخل اسم المدير وكلمة مروره أو بطاقته.',
      'Another authorised user must approve. Enter the manager username and password, or card.',
    ),
    'shiftManagerUsername': ('اسم مستخدم المدير', 'Manager username'),
    'shiftManagerPassword': (
      'كلمة مرور المدير / PIN',
      'Manager password / PIN',
    ),
    'shiftManagerCard': (
      'بطاقة المدير (بدلاً من كلمة المرور)',
      'Manager card (instead of password)',
    ),
    'shiftApprove': ('اعتماد الفرق', 'Approve variance'),
    'shiftApprovalFailed': (
      'تعذّر الاعتماد. تحقق من بيانات المدير وصلاحياته؛ لا يمكن اعتماد فرقك بنفسك.',
      'Approval failed. Check manager credentials and permissions; self-approval is not allowed.',
    ),
    'approvalManagerUsername': ('اسم مستخدم المدير', 'Manager username'),
    'approvalManagerPassword': (
      'كلمة مرور المدير في المكتب',
      'Manager office password',
    ),
    'approvalPasswordHelp': (
      'هي كلمة مرور المكتب نفسها، لا رمز الجوال ولا رمز القفل',
      'It is the same office password, not the phone code or the lock code',
    ),
    'approvalInvalidCredentials': (
      'بيانات المدير غير صحيحة',
      'The manager’s credentials are incorrect',
    ),
    'approvalSelf': (
      'لا يمكنك اعتماد عمليتك بنفسك',
      'You cannot approve your own operation',
    ),
    'approvalNotAuthorised': (
      'هذا المستخدم لا يملك صلاحية الاعتماد',
      'This user is not allowed to approve',
    ),
    'approvalBranchDenied': (
      'المدير ليس له وصول لهذا الفرع',
      'This manager has no access to this branch',
    ),
    'approvalPasswordChange': (
      'كلمة مرور المدير مؤقتة وعليه تغييرها أولاً',
      'The manager’s password is temporary and must be changed first',
    ),
    'approvalLockedMinutes': (
      'الاعتماد مقفل مؤقتاً بسبب كثرة المحاولات. حاول بعد {minutes} دقيقة',
      'Approval is temporarily locked after too many attempts. Try again in {minutes} minutes',
    ),
    'approvalLockedSoon': (
      'الاعتماد مقفل مؤقتاً بسبب كثرة المحاولات. حاول بعد قليل',
      'Approval is temporarily locked after too many attempts. Try again shortly',
    ),
    'approvalNotReady': (
      'الخادم غير جاهز. حاول بعد قليل',
      'The server is not ready. Try again shortly',
    ),
    'approvalSessionRequired': (
      'انتهت جلسة الكاشير. سجّل الدخول من جديد',
      'The cashier session has ended. Sign in again',
    ),
    'shiftOpeningRequired': (
      'أدخل الرصيد الافتتاحي (صفراً إن لم يكن في الدرج نقد)',
      'Enter the opening cash (0 if the drawer has none)',
    ),    'shiftReason': (
      'سبب فرق النقد (عند الطلب)',
      'Cash variance reason (if required)',
    ),
    'shiftSubmitCount': ('إرسال العد والإغلاق', 'Submit count and close'),
    'shiftRetrySameOperation': (
      'التحقق ثم إعادة المحاولة للعملية نفسها',
      'Check, then retry the same operation',
    ),
    'shiftReceipt': ('إيصال إغلاق الوردية', 'Shift closing receipt'),
    'shiftCashNotDelivered': (
      'لم يُسلَّم النقد ({amount}) إلى الصندوق الرئيسي ويبقى في الدرج',
      'Cash ({amount}) was not delivered to the main safe and remains in the drawer',
    ),
    'shiftPrintShare': ('طباعة / مشاركة', 'Print / Share'),
    'shiftExpectedCash': ('النقد المتوقع', 'Expected cash'),
    'shiftVariance': ('الفرق', 'Variance'),
    'shiftPendingCount': (
      'مبيعات هذا الجهاز المعلقة',
      'This device’s pending sales',
    ),
    'shiftPendingClose': (
      'لا يمكن إغلاق الوردية قبل إرسال أو معالجة مبيعاتها المعلقة على هذا الجهاز.',
      'Close is blocked until this device’s pending sales for the shift are sent or resolved.',
    ),
    'shiftOfficeRequired': (
      'يلزم الاتصال بجهاز المكتب لفتح الوردية أو إغلاقها.',
      'Connect to the office desktop to open or close a shift.',
    ),
    'shiftOfflineReadOnly': (
      'غير متصل: بيانات الوردية المحفوظة للقراءة فقط؛ لا يمكن الفتح أو الإغلاق.',
      'Offline: cached shift data is read-only; opening and closing are unavailable.',
    ),
    'shiftReasonRequired': (
      'يتطلب فرق النقد سبباً. أدخل السبب ثم أعد الإرسال.',
      'A reason is required for this cash variance. Enter one and submit again.',
    ),
    'shiftReconciliation': (
      'الوردية بحاجة إلى مصالحة. تحقّق من الخادم وأعد المحاولة بالعملية نفسها؛ لا تفتح وردية جديدة.',
      'This shift needs reconciliation. Check the server and retry the same operation; do not open another shift.',
    ),
    'shiftClosing': (
      'الإغلاق قيد المعالجة على الخادم. تحقّق من الحالة قبل إعادة المحاولة.',
      'The server is processing this close. Check its status before retrying.',
    ),
    'shiftAlreadyOpen': (
      'اطلب من مدير الفرع إغلاق وردية الجهاز السابق من سطح المكتب.',
      'Ask the branch manager to close the previous device’s shift from the desktop.',
    ),
    'shiftCheckDesktopClose': (
      'تحقّق بعد إغلاقها من سطح المكتب',
      'Check after desktop closure',
    ),
    'shiftPermission': (
      'لا تملك صلاحية إدارة الوردية على هذا الجهاز.',
      'You do not have permission to manage shifts on this device.',
    ),
    'saleNeedsShift': (
      'يجب تأكيد وردية مفتوحة قبل الدفع. افتح تبويب الوردية.',
      'A confirmed open shift is required before checkout. Open the Shift tab.',
    ),
    'openShiftTab': ('الانتقال إلى الوردية', 'Go to Shift'),
    'saleRejectedClosedShift': (
      'أُغلقت الوردية المرتبطة بهذه المبيعة؛ رُفض الإرسال وتلزم مصالحة يدوية. لم تُنسب إلى وردية أخرى.',
      'The sale’s shift is closed; replay was rejected for manual reconciliation. It was not assigned to another shift.',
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
    'previewActionCompact': ('معاينة', 'Preview'),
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
    'localPreviewActionCompact': ('معاينة محلياً', 'Preview locally'),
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
    'printer': ('الطابعة', 'Printer'),
    'printerMsg': (
      'هذه معاينة فقط؛ إعداد الطابعة غير متاح.',
      'Preview only. Printer setup is not available.',
    ),
    'cashierAccount': ('حساب الكاشير', 'Cashier account'),
    'signOut': ('تسجيل الخروج', 'Sign out'),
    'signOutConfirmBody': (
      'ستنتهي جلسة الكاشير الحالية ويبقى هذا الجهاز مقترناً. هل تريد تسجيل الخروج؟',
      'The current cashier session will end and this tablet stays paired. Sign out?',
    ),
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
      'امسح رمز QR الظاهر على الشاشة، أو الصق رمز الاتصال أدناه.',
      'Scan the QR code shown on screen, or paste the connection code below.',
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
    'connectionCode': ('رمز الاتصال', 'Connection code'),
    'connectionCodeHelp': (
      'لا تعمل الكاميرا؟ انسخ «رمز الاتصال» من شاشة المكتب والصقه هنا.',
      'Camera not working? Copy the "connection code" from the office screen and paste it here.',
    ),
    'advancedOptions': ('خيارات متقدمة', 'Advanced options'),
    'err_bad_length': (
      'رمز الاتصال غير صحيح، أعد كتابته أو امسح QR.',
      'The connection code is not correct. Retype it or scan the QR.',
    ),
    'err_bad_char': (
      'رمز الاتصال غير صحيح، أعد كتابته أو امسح QR.',
      'The connection code is not correct. Retype it or scan the QR.',
    ),
    'err_bad_checksum': (
      'رمز الاتصال غير صحيح، أعد كتابته أو امسح QR.',
      'The connection code is not correct. Retype it or scan the QR.',
    ),
    'err_bad_address': (
      'رمز الاتصال غير صحيح، أعد كتابته أو امسح QR.',
      'The connection code is not correct. Retype it or scan the QR.',
    ),
    'err_unsupported_version': (
      'رمز الاتصال من إصدار أحدث. حدّث التطبيق أو امسح QR.',
      'This connection code is from a newer version. Update the app or scan the QR.',
    ),
    'err_cert_mismatch': (
      'هذا ليس المكتب الذي أصدر الرمز، أو أُعيد إنشاء شهادته. لا تتابع؛ اطلب رمزاً جديداً من المكتب.',
      'This is not the office that issued the code, or its certificate was recreated. Do not continue; ask the office for a new code.',
    ),
    'err_unreachable': (
      'تعذّر الوصول إلى المكتب. تأكد أن الهاتف على شبكة المحل نفسها ثم أعد المحاولة.',
      'The office could not be reached. Make sure the phone is on the shop network, then try again.',
    ),
    'cameraUnavailable': (
      'الكاميرا غير متاحة. أدخل بيانات الربط يدوياً.',
      'The camera is not available. Enter the pairing details manually.',
    ),
    'cameraDenied': (
      'إذن الكاميرا مرفوض. فعّله من إعدادات الهاتف ← التطبيقات ← PicPos ← الأذونات، أو أدخل بيانات الربط يدوياً.',
      'Camera permission was denied. Enable it in Phone Settings → Apps → PicPos → Permissions, or enter the pairing details manually.',
    ),
    'scanRetry': ('إعادة المحاولة', 'Try again'),
    'enterManually': ('إدخال يدوي', 'Enter manually'),
    'err_camera_denied': (
      'إذن الكاميرا مرفوض. فعّله من إعدادات الهاتف أو أدخل بيانات الربط يدوياً أدناه.',
      'Camera permission was denied. Enable it in the phone settings or enter the pairing details manually below.',
    ),
    'err_camera_unavailable': (
      'الكاميرا غير متاحة. أدخل بيانات الربط يدوياً أدناه.',
      'The camera is not available. Enter the pairing details manually below.',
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
    'unpairConfirmBody': (
      'سيتوقف هذا الجهاز عن العمل حتى يُقترَن من جديد؛ هل أنت متأكد؟',
      'This tablet will stop working until it is paired again. Are you sure?',
    ),
    'unpairConfirm': ('إلغاء الربط', 'Unpair'),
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
    'err_edition_not_enabled': (
      'هذه الميزة ليست ضمن باقتك الحالية',
      'This feature is not part of your current plan',
    ),
    'err_permission_denied': (
      'ليست لديك صلاحية لهذا الإجراء.',
      'You do not have permission for that.',
    ),
    'err_role_not_permitted': (
      'دورك لا يسمح بهذه العملية؛ راجع مدير النظام',
      'Your role does not allow this operation; ask your system administrator',
    ),
    'err_rate_limited': (
      'محاولات كثيرة. انتظر قليلاً ثم أعد المحاولة.',
      'Too many attempts. Wait a moment and try again.',
    ),
    'err_unavailable': (
      'جهاز المكتب غير متاح الآن.',
      'The desktop is not available right now.',
    ),
    'err_trial_limit_reached': (
      'بلغت النسخة التجريبية حدّها. فعّل الترخيص على جهاز المكتب للمتابعة.',
      'The trial limit was reached. Activate the license on the desktop to continue.',
    ),
    'err_rejected': (
      'رفض جهاز المكتب الطلب.',
      'The desktop rejected the request.',
    ),
    'err_customer_required_for_credit': (
      'البيع النقدي يتطلب دفع كامل المبلغ؛ اختر عميلاً للبيع الآجل',
      'A cash sale must be paid in full; select a customer for a credit sale',
    ),
    'err_shift_not_found': (
      'لم يُعثر على الوردية في جهاز المكتب. افتح وردية ثم أعد المحاولة.',
      'The shift was not found on the desktop. Open a shift and try again.',
    ),
    'err_shift_closed_manual_reconciliation': (
      'الوردية مغلقة وتلزم مصالحة يدوية. لا يمكن إتمام البيع عليها.',
      'The shift is closed and needs manual reconciliation. The sale cannot be completed on it.',
    ),
    'err_validation_failed': (
      'رفض جهاز المكتب بيانات الفاتورة. راجع الأصناف والكميات ثم ادفع من جديد.',
      'The desktop rejected the invoice data. Check items and quantities, then pay again.',
    ),
    'err_price_discount_policy_violation': (
      'الخصم أو السعر خارج السياسة المسموحة لهذا المستخدم.',
      'The discount or price is outside the policy allowed for this user.',
    ),
    'err_safe_scope_denied': (
      'لا تملك صلاحية استعمال هذه الخزنة.',
      'You are not allowed to use this cash safe.',
    ),
    'err_sale_failed': (
      'تعذّر حفظ الفاتورة في جهاز المكتب. أعد المحاولة.',
      'The desktop could not save the invoice. Try again.',
    ),
    'err_no_open_shift': (
      'لا توجد وردية مفتوحة. افتح وردية قبل الدفع.',
      'There is no open shift. Open a shift before paying.',
    ),
    'err_conflict': (
      'تغيّرت البيانات على جهاز المكتب. حدّث ثم أعد المحاولة.',
      'The data changed on the desktop. Refresh and try again.',
    ),
    'err_hold_close_failed': (
      'تم الدفع، لكن تعذّر إغلاق الطلب المعلّق على جهاز المكتب. ألغِه يدوياً من «المعلّقة».',
      'Paid, but the held order could not be closed on the desktop. Cancel it manually from Held.',
    ),
    'err_session_expired': (
      'انتهت جلسة الكاشير. سجّل الدخول من جديد.',
      'The cashier session ended. Sign in again.',
    ),
    'sessionExpired': (
      'انتهت جلسة الكاشير. سجّل الدخول مرة أخرى — الجهاز ما زال مقترناً بجهاز المكتب.',
      'The cashier session ended. Sign in again — this tablet is still paired with the desktop.',
    ),
    'connectingDesktop': (
      'جارٍ الاتصال بجهاز المكتب…',
      'Connecting to the office desktop…',
    ),
    'connectFailedRetry': (
      'تعذّر الاتصال — إعادة المحاولة',
      'Could not connect — retry',
    ),
    'connectRetrying': (
      'تتم إعادة المحاولة تلقائياً.',
      'Retrying automatically.',
    ),
    'connectingStatus': ('جارٍ الاتصال', 'Connecting'),
    'lastContactOk': ('آخر اتصال ناجح {time}', 'Last successful contact {time}'),
    'lastContactFailed': (
      'آخر اتصال ناجح {time} — تعذّر الوصول إلى جهاز المكتب ({reason})',
      'Last successful contact {time} — the desktop is unreachable ({reason})',
    ),
    'neverContacted': (
      'لم يتم الاتصال بجهاز المكتب بعد — {reason}',
      'The desktop has not been reached yet — {reason}',
    ),
    'conn_timeout': ('انتهت المهلة', 'timed out'),
    'conn_refused': (
      'جهاز المكتب لا يستقبل الاتصال، ربما السيرفر متوقف',
      'the desktop refuses connections, the server may be stopped',
    ),
    'conn_unreachable': (
      'الشبكة غير متاحة أو تغيّر عنوان جهاز المكتب',
      'the network is down or the desktop address changed',
    ),
    'conn_certificate': (
      'تعذّر التحقق من شهادة جهاز المكتب',
      'the desktop certificate could not be verified',
    ),
    'conn_network': ('خطأ في الشبكة', 'network error'),
    'conn_restarting': (
      'جهاز المكتب يعيد تشغيل الخدمة',
      'the desktop is restarting its service',
    ),
    'conn_token': (
      'رفض جهاز المكتب الطلب مؤقتاً',
      'the desktop refused the request for now',
    ),
    'conn_rateLimited': ('طلبات كثيرة، سنعيد المحاولة', 'too many requests, retrying'),
    'conn_serverError': ('خطأ في جهاز المكتب', 'the desktop reported an error'),
    'conn_badReply': (
      'ردّ غير متوقع من جهاز المكتب',
      'unexpected reply from the desktop',
    ),
    'conn_session': ('انتهت جلسة الدخول', 'the sign-in session ended'),
    'conn_unknown': ('سبب غير معروف', 'unknown reason'),
    'clearCart': ('إفراغ السلة', 'Empty cart'),
    'clearCartConfirm': (
      'هل تريد حذف كل الأصناف من السلة؟',
      'Remove every item from the cart?',
    ),
    'removeLine': ('حذف الصنف', 'Remove item'),
    'decreaseQuantity': ('إنقاص الكمية', 'Decrease quantity'),
    'increaseQuantity': ('زيادة الكمية', 'Increase quantity'),
    'quantity': ('الكمية', 'Quantity'),
    'cartSummary': (
      '{count} أصناف — الإجمالي {total}',
      '{count} items — total {total}',
    ),
    'showCart': ('عرض السلة', 'Show cart'),
    'hideCart': ('إخفاء السلة', 'Hide cart'),
    'cartRestored': ('تمت استعادة السلة المحفوظة', 'Saved cart restored'),
    'receiptInvoice': ('رقم الفاتورة', 'Invoice number'),
    'receiptDate': ('التاريخ والوقت', 'Date and time'),
    'receiptCashier': ('الكاشير', 'Cashier'),
    'receiptBranch': ('الفرع', 'Branch'),
    'receiptItems': ('الأصناف', 'Items'),
    'receiptQty': ('الكمية', 'Qty'),
    'receiptPrice': ('السعر', 'Price'),
    'receiptLineTotal': ('الإجمالي', 'Total'),
    'receiptPaymentMethod': ('طريقة الدفع', 'Payment method'),
    'receiptPaid': ('المدفوع', 'Paid'),
    'receiptChange': ('الباقي', 'Change'),
    'receiptTendered': ('المستلَم', 'Received'),
    'cashDue': ('المطلوب', 'Due'),
    'cashTendered': ('المستلَم', 'Received'),
    'cashChange': ('الباقي', 'Change'),
    'cashShort': ('ناقص', 'Short by'),
    'cashExact': ('المبلغ بالضبط', 'Exact amount'),
    'paymentTenderInvalid': ('أدخل مبلغاً مستلَماً صحيحاً.', 'Enter a valid received amount.'),
    'paymentTenderBelowDue': ('المستلَم أقل من المطلوب.', 'The received amount is less than the amount due.'),
    'editLinePrice': ('تعديل السعر', 'Edit price'),
    'linePriceTitle': ('سعر الوحدة', 'Unit price'),
    'linePriceInvalid': ('أدخل سعراً أكبر من صفر.', 'Enter a price greater than zero.'),
    'receiptNewSale': ('بيع جديد', 'New sale'),
    'receiptCopyNumber': ('نسخ رقم الفاتورة', 'Copy invoice number'),
    'receiptCopied': ('تم نسخ رقم الفاتورة', 'Invoice number copied'),
    'receiptPrintShare': ('طباعة / مشاركة', 'Print / Share'),
    'receiptSavedOnPhone': (
      'محفوظ على الهاتف — سيُرسل عند الاتصال',
      'Saved on this phone — will be sent when connected',
    ),
    'paymentTitle': ('وسيلة الدفع', 'Payment method'),
    'paymentConfirm': ('تأكيد الدفع', 'Confirm payment'),
    'paymentApproval': ('طلب موافقة مدير', 'Request manager approval'),
    'paymentDenied': ('ليس لديك صلاحية لهذه العملية. يلزم اعتماد مدير مخوّل.', 'You lack permission. An authorised manager must approve.'),
    'paymentOnlineRequired': ('الدفع غير النقدي والآجل يتطلبان الخادم ولا يُضافان لطابور الأوفلاين. عند انقطاع الرد، اتصل وأعد المحاولة بنفس الطلب للتحقق.', 'Non-cash and credit require the server and are never queued. If the response is lost, reconnect and retry the same request to verify.'),
    'paymentCustomerRequired': ('اختر عميلاً مسجّلاً للبيع الآجل.', 'Select a registered customer for credit.'),
    'paymentSplitRequired': ('المختلط يحتاج جزأين على الأقل.', 'Mixed payment requires at least two parts.'),
    'paymentInvalid': ('تحقق من المبالغ والحسابات. استخدم حساباً واحداً لكل مسار: نقد أو بنك أو Click.', 'Check amounts and accounts. Use one account per cash, bank or Click channel.'),
    'paymentReferenceRequired': ('رقم مرجع العملية إلزامي لـ Click والتحويل.', 'Click and transfer require a transaction reference.'),
    'paymentSumMismatch': ('مجموع أجزاء الدفع يجب أن يساوي إجمالي الفاتورة.', 'Payment parts must sum to the invoice total.'),
    'paymentTerminalRequired': ('حدّث التهيئة لتسجيل طرفية الهاتف ورمز الفرع قبل البيع.', 'Refresh bootstrap to register this phone terminal and branch code before selling.'),
    'paymentBankSafe': ('الحساب البنكي المستقبِل', 'Receiving bank account'),
    'paymentClickSafe': ('حساب Click المستقبِل', 'Receiving Click bank account'),
    'paymentReference': ('رقم مرجع العملية', 'Transaction reference'),
    'paymentCashAmount': ('الجزء النقدي', 'Cash part'),
    'paymentBankAmount': ('جزء البطاقة / التحويل', 'Card / transfer part'),
    'paymentClickAmount': ('جزء Click', 'Click part'),
    'paymentCustomer': ('العميل المسجّل', 'Registered customer'),
    'paymentSearch': ('ابحث بالاسم أو الكود', 'Search by name or code'),
    'paymentNoOptions': ('لا توجد نتائج', 'No results'),
    'returnsOnline': ('المرتجعات تحتاج اتصالاً بالخادم ولا تُخزّن في طابور الأوفلاين.', 'Returns require the server and are never queued offline.'),
    'returnsSearch': ('رقم الفاتورة / التاريخ / العميل', 'Invoice number / date / customer'),
    'returnsRefresh': ('تحديث الفواتير', 'Refresh invoices'),
    'returnsQuantity': ('كمية المرتجع', 'Return quantity'),
    'returnsReason': ('سبب المرتجع', 'Return reason'),
    'returnsRefund': ('طريقة الرد', 'Refund method'),
    'returnsSubmit': ('تأكيد المرتجع', 'Confirm return'),
    'returnsSaved': ('تم تسجيل المرتجع على الخادم', 'Return recorded on the server'),
    'returnsReasonRequired': ('سبب المرتجع إلزامي.', 'A return reason is required.'),
    'returnsInvalidQuantity': ('أدخل كمية صحيحة لا تتجاوز كمية الفاتورة.', 'Enter a valid quantity not exceeding the invoice quantity.'),
    'returnsSelectLines': ('اختر صنفاً وكمية للمرتجع.', 'Select at least one line and quantity.'),
    'pay_bank': ('بطاقة / بنك', 'Card / bank'),
    'pay_click': ('Click', 'Click'),
    'pay_transfer': ('تحويل بنكي', 'Bank transfer'),
    'pay_cash': ('نقداً', 'Cash'),
    'pay_card': ('بطاقة', 'Card'),
    'pay_credit': ('آجل', 'Credit'),
    'pay_mixed': ('مختلط', 'Mixed'),
    'scanCameraTooltip': ('مسح بالكاميرا', 'Scan with camera'),
    'scanTitle': ('مسح الباركود', 'Scan barcode'),
    'scanClose': ('إغلاق', 'Close'),
    'scanTorch': ('الفلاش', 'Torch'),
    'scanAdded': ('تمت الإضافة: {name}', 'Added: {name}'),
    'scanNotFound': ('غير موجود: {code}', 'Not found: {code}'),
    'scanCartCount': ('في السلة: {count}', 'In cart: {count}'),
    'scanManualHint': ('اكتب الباركود يدوياً', 'Type the barcode'),
    'scanManualAdd': ('إضافة', 'Add'),
    'scanPermissionDenied': (
      'الكاميرا غير مسموح بها. اسمح للتطبيق باستعمال الكاميرا من إعدادات الهاتف لمسح الباركود، أو اكتب الباركود يدوياً.',
      'Camera access is denied. Allow the camera for this app in the phone settings to scan barcodes, or type the barcode.',
    ),
    'scanOpenSettings': ('فتح إعدادات التطبيق', 'Open app settings'),
    'scanCameraUnavailable': (
      'الكاميرا غير متاحة. اكتب الباركود يدوياً.',
      'The camera is not available. Type the barcode.',
    ),
    'searchNoResults': ('لا توجد نتائج', 'No results'),
    'searchSuggestionStock': ('المتوفر: {qty}', 'In stock: {qty}'),
    'err_unknown': ('حدث خطأ غير متوقع.', 'Something went wrong.'),
  });

  static Tr of(BuildContext context) => Tr.of(context, table);

  /// Message of a stable error code (`err_<code>`); `err_unknown` if none.
  static bool hasError(String code) =>
      table.entries.containsKey('err_${code.toLowerCase()}');

  static String errorText(BuildContext context, String code) {
    final key = 'err_${code.toLowerCase()}';
    return of(context)(table.entries.containsKey(key) ? key : 'err_unknown');
  }
}
