import 'package:flutter/widgets.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'strings_errors.dart';
import 'strings_printing.dart';
import 'strings_purchase_cost.dart';
import 'strings_wh_docs.dart';
import 'strings_wh_extra.dart';
import 'strings_wh_search.dart';
import 'strings_wh_shell.dart';

/// Arabic (default) + English strings of PicPos مخازن.
abstract final class S {
  static const table = L10nTable({
    ...kHostErrorStrings,
    ...kWhPrintingStrings,
    ...kWhPurchaseCostStrings,
    ...kWhExtraStrings,
    ...kWhDocsStrings,
    ...kWhSearchStrings,
    ...kWhShellStrings,
    'appTitle': ('PicPos مخازن', 'PicPos Warehouse'),
    'navHome': ('الرئيسية', 'Home'),
    'navLookup': ('بحث صنف', 'Item lookup'),
    'navDocuments': ('المستندات', 'Documents'),
    'navOutbox': ('قائمة الإرسال', 'Outbox'),
    'navSettings': ('الإعدادات', 'Settings'),
    'homeSub': ('مهامك وصلاحياتك على هذا الهاتف', 'Your tasks and permissions on this phone'),
    'lookupSub': ('امسح باركود أو ابحث بالاسم', 'Scan a barcode or search by name'),
    'documentsSub': ('الاستلام والتحويل والجرد والسندات', 'Receiving, transfers, counts and vouchers'),
    'outboxSub': ('العمليات المحفوظة بانتظار الإرسال', 'Operations saved and waiting to be sent'),
    'settingsSub': ('اللغة والمظهر والربط', 'Language, theme and pairing'),
    'notAvailable': ('غير متاح بعد', 'Not available yet'),
    'documentsNoAccess': (
      'حسابك لا يملك صلاحية أي مستند في تطبيق المخازن. اطلب من المدير منحك الصلاحية.',
      'Your account has no document permission in the Warehouse app. Ask the manager to grant it.'
    ),
    'outboxEmpty': ('لا توجد عمليات بانتظار الإرسال.', 'Nothing is waiting to be sent.'),
    'outboxNote': (
      'تُحفظ العمليات مشفّرةً على الهاتف وتُرسل إلى المكتب بالترتيب بنفس المعرّف، فلا تتكرر إن انقطع الاتصال. المرفوضة نهائية وتظهر مع سببها.',
      'Operations are stored encrypted on the phone and sent to the office in order with the same id, so a lost connection never repeats them. Rejected ones are final and show their reason.'
    ),
    'sendNow': ('أرسل الآن', 'Send now'),
    'attempts': ('المحاولات: {n}', 'Attempts: {n}'),
    'queueCounts': ('بانتظار الإرسال: {p} · مرفوضة: {r}', 'Waiting: {p} · Rejected: {r}'),
    'waitingNetwork': ('بانتظار الاتصال بالمكتب', 'Waiting for the office connection'),
    'dismiss': ('إخفاء', 'Dismiss'),
    'retryOp': ('إعادة المحاولة', 'Retry'),
    'discardTitle': ('تجاهل العملية؟', 'Discard this operation?'),
    'discardBody': ('لن تُرسل هذه العملية إلى المكتب ولا يمكن التراجع.', 'This operation will not be sent to the office. This cannot be undone.'),
    'discard': ('تجاهل', 'Discard'),
    'status_pending': ('بانتظار الإرسال', 'Pending'),
    'status_accepted': ('مقبولة', 'Accepted'),
    'status_rejected': ('مرفوضة', 'Rejected'),
    'bannerOffline': (
      'لا اتصال بالمكتب. العمليات المحفوظة: {n}',
      'Office not reachable. Saved operations: {n}'
    ),
    'bannerLogin': (
      'انتهت الجلسة؛ سجّل الدخول من جديد لإرسال {n} عملية محفوظة.',
      'Session ended; sign in again to send {n} saved operations.'
    ),
    'bannerPending': ('عمليات بانتظار الإرسال: {n}', 'Operations waiting to be sent: {n}'),
    'needsOffice': ('هذه الشاشة تحتاج الاتصال بالمكتب.', 'This screen needs the office connection.'),
    'blindQty': ('الكمية محجوبة أثناء الجرد', 'Quantity hidden during a count'),
    'add': ('إضافة', 'Add'),
    'remove': ('حذف', 'Remove'),
    'skip': ('تخطّي', 'Skip'),
    'item': ('صنف', 'Item'),
    'warehouse': ('المخزن', 'Warehouse'),
    'good': ('سليم', 'Good'),
    'damaged': ('تالف', 'Damaged'),
    'batchNo': ('رقم الدفعة', 'Batch number'),
    'batchOptional': ('الدفعة (اختياري)', 'Batch (optional)'),
    'expiryDate': ('تاريخ الانتهاء', 'Expiry date'),
    'binOptional': ('الموقع (اختياري)', 'Bin (optional)'),
    'approve': ('اعتماد', 'Approve'),
    'askSupervisor': ('اعتماد مشرف على هذا الهاتف', 'Supervisor approval on this phone'),
    'supervisorUser': ('اسم المشرف', 'Supervisor username'),
    'supervisorPassword': ('كلمة مرور المشرف', 'Supervisor password'),
    'askApproval': ('اطلب اعتماد مشرف', 'Ask a supervisor to approve'),
    'reject': ('رفض', 'Reject'),
    'refreshNote': ('اسحب للتحديث', 'Pull to refresh'),
    'labelsTitle': ('الملصقات', 'Labels'),
    'labelsSub': ('طباعة ملصق صنف أو موقع', 'Print an item or bin label'),
    'labelItem': ('صنف', 'Item'),
    'labelBin': ('موقع', 'Bin'),
    'copies': ('النسخ', 'Copies'),
    'less': ('أقل', 'Less'),
    'more': ('أكثر', 'More'),
    'printLabel': ('طباعة', 'Print'),
    'printed': ('طُبع الملصق.', 'The label was printed.'),
    'printQueued': ('تعذّرت الطباعة ({why}); حُفظت للإعادة.', 'Printing failed ({why}); kept for retry.'),
    'noPrinterConnected': ('لا توجد طابعة متصلة. اختر طابعة من الإعدادات.', 'No printer connected. Choose a printer in Settings.'),
    'choosePrinter': ('اختيار الطابعة', 'Choose printer'),
    'printerTitle': ('الطابعة', 'Printer'),
    'printerUnsupported': ('الطباعة غير متاحة في هذا الإصدار على هذا الجهاز.', 'Printing is not available on this device in this build.'),
    'printerCurrent': ('الطابعة: {name}', 'Printer: {name}'),
    'findBluetooth': ('البحث عن طابعات بلوتوث مقترنة', 'Find paired Bluetooth printers'),
    'printer_permission': ('امنح التطبيق إذن البلوتوث من إعدادات الهاتف.', 'Grant the app Bluetooth permission in the phone settings.'),
    'printer_permissionBlocked': ('إذن البلوتوث مرفوض نهائياً؛ فعّل «الأجهزة القريبة» للتطبيق من إعدادات الهاتف.', 'Bluetooth permission is blocked; enable Nearby devices for the app in the phone settings.'),
    'printerNotFound': ('تعذّر الوصول إلى الطابعة؛ تأكد أنها تعمل وفي المدى ومقترنة بالهاتف. حُفظ الملصق للإعادة.', 'The printer could not be reached; check it is on, in range and paired with the phone. The label is kept for retry.'),
    'printerNoneFound': ('لا توجد طابعات بلوتوث مقترنة؛ اقرنها أولاً من إعدادات بلوتوث الهاتف.', 'No paired Bluetooth printers; pair one in the phone Bluetooth settings first.'),
    'printer_bluetoothOff': ('البلوتوث مُطفأ؛ شغّله ثم أعد المحاولة.', 'Bluetooth is off; switch it on and try again.'),
    'networkPrinter': ('طابعة شبكة (عنوان:منفذ)', 'Network printer (host:port)'),
    'useNetworkPrinter': ('استعمال طابعة الشبكة', 'Use the network printer'),
    'err_idempotency_conflict': ('هذا المعرّف استُعمل لطلب مختلف؛ رُفض.', 'This id was already used for a different request; refused.'),
    'err_stale': ('تغيّر المستند منذ آخر قراءة؛ حدّث الصفحة.', 'The document changed since you read it; refresh.'),
    'err_invalid_transition': ('لا يسمح بهذا الإجراء في حالة المستند الحالية.', 'This action is not allowed in the document\'s current state.'),
    'err_stock_changed': ('الرصيد لا يكفي أو تغيّر؛ لم يُنفَّذ شيء.', 'The stock is not enough or changed; nothing was done.'),
    'err_batch_expired': ('لا توجد دفعات صالحة كافية؛ لم يُنفَّذ شيء.', 'Not enough valid batches; nothing was done.'),
    'err_over_receipt': ('الكمية تتجاوز المطلوب أو المرسل ولا تُقبل.', 'The quantity exceeds what was ordered or dispatched and is not accepted.'),
    'err_po_not_receivable': ('أمر الشراء غير مفتوح للاستلام.', 'The purchase order is not open for receiving.'),
    'err_po_not_found': ('أمر الشراء غير موجود.', 'Purchase order not found.'),
    'err_product_not_in_order': ('الصنف ليس في الأمر.', 'The item is not in the order.'),
    'err_batch_required': ('هذا الصنف يتطلب رقم دفعة وتاريخ انتهاء.', 'This item needs a batch number and expiry date.'),
    'err_invalid_condition': ('حالة الصنف غير صالحة.', 'Invalid item condition.'),
    'err_invalid_quantity': ('الكمية غير صالحة.', 'Invalid quantity.'),
    'err_bins_disabled': ('مواقع التخزين غير مفعّلة في المكتب.', 'Storage bins are not enabled at the office.'),
    'err_location_not_found': ('الموقع غير موجود في هذا المخزن.', 'The bin does not exist in this warehouse.'),
    'err_warehouse_forbidden': ('هذا المخزن خارج صلاحيتك أو فرع هاتفك.', 'This warehouse is outside your access or this phone\'s branch.'),
    'err_doc_not_found': ('المستند غير موجود.', 'Document not found.'),
    'err_doc_mismatch': ('المعرّف يخص مستنداً آخر.', 'The id belongs to a different document.'),
    'err_not_owner': ('لا يرسل المستند إلا من أنشأه.', 'Only the author can send this document.'),
    'err_empty_document': ('المستند فارغ.', 'The document is empty.'),
    'err_approval_mismatch': ('الإثبات لمستند أو إجراء آخر؛ رُفض.', 'The approval is for another document or action; refused.'),
    'err_approval_stale': ('تغيّر المستند بعد الاعتماد؛ اطلب اعتماداً جديداً.', 'The document changed after the approval; ask again.'),
    'err_approval_expired': ('انتهت صلاحية الاعتماد؛ اطلب اعتماداً جديداً.', 'The approval expired; ask again.'),
    'err_approval_already_used': ('استُعمل هذا الاعتماد من قبل.', 'This approval was already used.'),
    'err_approval_not_document_bound': ('هذا الاعتماد لا يخص مستنداً بعينه؛ رُفض.', 'This approval is not tied to a document; refused.'),
    'err_approver_not_authorised': ('هذا المستخدم لا يملك صلاحية الاعتماد.', 'That user may not approve.'),
    'err_invalid_credentials': ('بيانات المشرف غير صحيحة.', 'The supervisor credentials are wrong.'),
    'err_self_approval': ('لا يعتمد المستند من أنشأه أو نفّذه أو عدّه؛ يعتمده شخص آخر.', 'You cannot approve what you created, handled or counted; someone else must.'),
    'err_staged_transfers_disabled': ('التحويل المرحلي متوقف في المكتب حتى يُفعَّل من إعدادات المكتب.', 'Staged transfers are switched off at the office until they are enabled in the office settings.'),
    'err_same_warehouse': ('المخزنان متطابقان.', 'Source and destination are the same.'),
    'err_warehouse_not_found': ('المخزن غير موجود.', 'Warehouse not found.'),
    'err_product_not_found': ('الصنف غير موجود.', 'Item not found.'),
    'err_reason_required': ('السبب إلزامي.', 'A reason is required.'),
    'err_count_not_open': ('لا يمكنك العدّ في هذه المهمة الآن.', 'You cannot count in this task now.'),
    'err_incomplete_count': ('لم تُعدّ كل الأصناف.', 'Not every item was counted.'),
    'err_recount_required': ('يلزم عدّ ثانٍ قبل الاعتماد.', 'A recount is required before approval.'),
    'err_already_finalized': ('اعتُمد هذا الجرد سابقاً.', 'This count was already approved.'),
    'err_count_not_submitted': ('لم يُرسل أحد نتيجة العدّ بعد.', 'No count has been submitted yet.'),
    'err_task_not_found': ('مهمة الجرد غير موجودة.', 'Count task not found.'),
    'err_nothing_to_post': ('لا كمية سليمة للترحيل.', 'No good quantity to post.'),
    'err_accounts_not_mapped': ('حسابات المخزون غير مربوطة في المكتب.', 'Inventory accounts are not mapped at the office.'),
    'err_no_barcode': ('لا باركود لهذا الصنف.', 'This item has no barcode.'),
    'err_item_not_found': ('الصنف غير موجود.', 'Item not found.'),
    'err_period_closed': ('الفترة المحاسبية مغلقة في المكتب؛ لم يُنفَّذ شيء.', 'The accounting period is closed at the office; nothing was done.'),
    'err_duplicate_document': ('هذا المستند مسجّل بالفعل في المكتب.', 'This document is already recorded at the office.'),
    'err_busy': ('المكتب مشغول؛ ستُعاد المحاولة.', 'The office is busy; it will be retried.'),
    'err_dead_letter': (
      'تكرّر فشل هذه العملية في المكتب فأُوقف إرسالها وتحتاج مراجعة المدير.',
      'The office kept failing on this operation, so sending stopped; ask the manager to review it.'
    ),
    'err_dependency_rejected': ('لم تُرسل لأن عملية سابقة مرتبطة بها رُفضت.', 'Not sent because an earlier operation it depends on was rejected.'),
    'forUser': ('محفوظة للمستخدم {u}', 'Saved for user {u}'),
    'status_locked': ('بانتظار صاحبها', 'Waiting for its owner'),
    'bannerForeign': (
      'عمليات محفوظة لمستخدم آخر: {n}. تُرسل عندما يدخل صاحبها.',
      'Operations saved for another user: {n}. They are sent when that user signs in.'
    ),
    'unpairedNotice': (
      'تم فك ربط هذا الهاتف من المكتب. لم يُحذف شيء من عملياتك.',
      'This phone was unpaired from the office. None of your operations were deleted.'
    ),
    'unpairBlocked': (
      'لا يمكن فك الربط: توجد {n} عملية لم تُرسَل بعد. أرسلها أولاً أو انتظر اكتمال المزامنة',
      'Cannot unpair: {n} operations have not been sent yet. Send them first or wait for the sync to finish'
    ),
    'unsentRetainedAlert': (
      'تنبيه: يحتفظ الهاتف بـ {n} عملية لم تُرسَل، ولن تُحذف إلا بعد إرسالها أو بقرار صريح منك.',
      'Warning: this phone keeps {n} unsent operations. They are deleted only after they are sent or by your explicit decision.'
    ),
    'discardUnsent': ('حذف العمليات غير المُرسَلة بقرار صريح', 'Discard unsent operations (explicit decision)'),
    'discardUnsentBody': (
      'ستُحذف {n} عملية لم تُرسَل حذفاً نهائياً ويُسجَّل هذا القرار. لا يمكن التراجع.',
      'The {n} unsent operations will be deleted for good and this decision is logged. This cannot be undone.'
    ),
    'receiptRejected': ('رفض المكتب الاستلام: {why}', 'The office rejected the receipt: {why}'),
    'opRejected': ('رفض المكتب العملية: {why}', 'The office rejected the operation: {why}'),
    'damagedOf': ('منها تالف (المرسل {q})', 'Of which damaged (dispatched {q})'),
    'qtyExceeds': ('المستلم والتالف معاً يتجاوزان المرسل.', 'Received plus damaged exceeds what was dispatched.'),
    'transfersOffNote': (
      'التحويل المرحلي متوقف في المكتب؛ لا يمكن إنشاء طلب جديد الآن.',
      'Staged transfers are switched off at the office; a new request cannot be made now.'
    ),
    'badgeNeedsSetup': ('غير مفعّل لحسابك', 'Not enabled for your account'),
    'kind_receipt_lines': ('استلام: الأصناف', 'Receipt: lines'),
    'kind_receipt_submit': ('استلام: إرسال', 'Receipt: submit'),
    'kind_count_entries': ('جرد: الكميات', 'Count: entries'),
    'kind_count_submit': ('جرد: إرسال', 'Count: submit'),
    'kind_transfer_request': ('طلب تحويل', 'Transfer request'),
    'kind_transfer_dispatch': ('تحويل: إرسال البضاعة', 'Transfer: dispatch'),
    'kind_transfer_receive': ('تحويل: استلام', 'Transfer: receive'),
    'kind_voucher_create': ('سند مخزني', 'Stock voucher'),
    'roleClerk': ('موظف مخزن / مسؤول مخزن', 'Warehouse clerk / keeper'),
    'roleKeeper': ('مسؤول مخزن', 'Warehouse keeper'),
    'noPermission': ('ليست لديك صلاحية', 'No permission'),
    'roleSupervisor': ('مشرف / مدير مخزون', 'Supervisor / stock manager'),
    'hello': ('مرحباً {name}', 'Hello {name}'),
    'branch': ('الفرع: {name}', 'Branch: {name}'),
    'warehouses': ('المخازن المتاحة لك', 'Your warehouses'),
    'noWarehouses': (
      'لا توجد مخازن متاحة لحسابك في فرع هذا الهاتف. اطلب من المدير منحك الوصول.',
      'No warehouse is available to your account in this phone\'s branch. Ask the manager for access.'
    ),
    'capabilities': ('ما يتاح لك', 'What you can do'),
    'capLookup': ('بحث صنف ورصيده', 'Look up an item and its stock'),
    'capReceive': ('استلام أمر شراء', 'Receive a purchase order'),
    'capCount': ('جرد', 'Stock count'),
    'capTransfer': ('تحويل بين المخازن', 'Transfer between warehouses'),
    'capApprove': ('اعتماد الجرد والفروقات', 'Approve counts and variances'),
    'refresh': ('تحديث', 'Refresh'),
    'sessionUnknown': ('تعذّر التحقق من حسابك الآن.', 'Your account could not be verified right now.'),
    'scanOrType': ('امسح الباركود أو اكتبه', 'Scan or type the barcode'),
    'search': ('بحث', 'Search'),
    'scanCamera': ('مسح بالكاميرا', 'Scan with camera'),
    'lookupHint': ('ابدأ بمسح صنف.', 'Start by scanning an item.'),
    'lookupNone': ('لا يوجد صنف بهذا الباركود أو الاسم.', 'No item matches this barcode or name.'),
    'stockIn': ('الرصيد في {wh}', 'Stock in {wh}'),
    'reserved': ('محجوز {q}', 'Reserved {q}'),
    'noStockInScope': ('لا رصيد مسجّل في مخازنك.', 'No stock recorded in your warehouses.'),
    'pairTitle': ('ربط هذا الهاتف', 'Pair this phone'),
    'pairSub': ('بجهاز المكتب الرئيسي عبر شبكة المحل', 'With the main desktop over the shop network'),
    'pairStep1': (
      'اطلب من المدير المسؤول عن ربط الأجهزة: الإعدادات › ربط التطبيقات › PicPos مخازن › إقران هاتف.',
      'Ask the manager who pairs devices: Settings › Linked apps › PicPos Warehouse › Pair a phone.'
    ),
    'pairStep2': ('امسح رمز QR الظاهر على شاشة المكتب، أو الصق رمز الاتصال أدناه.', 'Scan the QR code shown on the office screen, or paste the connection code below.'),
    'pairStep3': ('ثم سجّل الدخول بحسابك.', 'Then sign in with your own account.'),
    'scanQr': ('مسح رمز QR', 'Scan QR code'),
    'connectionCode': ('رمز الاتصال', 'Connection code'),
    'connectionCodeHelp': (
      'لا تعمل الكاميرا؟ انسخ «رمز الاتصال» من شاشة المكتب والصقه هنا.',
      'Camera not working? Copy the "connection code" from the office screen and paste it here.',
    ),
    'advancedOptions': ('خيارات متقدمة', 'Advanced options'),
    'manualEntry': ('أو أدخل البيانات يدوياً', 'Or enter the details manually'),
    'serverAddress': ('عنوان المكتب (مثال 192.168.1.10:8080)', 'Office address (e.g. 192.168.1.10:8080)'),
    'pairingCode': ('رمز الإقران', 'Pairing code'),
    'fingerprint': ('بصمة الشهادة (SHA-256)', 'Certificate fingerprint (SHA-256)'),
    'pair': ('ربط', 'Pair'),
    'cameraDenied': (
      'إذن الكاميرا مرفوض. فعّله من إعدادات الهاتف ← التطبيقات ← PicPos المخازن ← الأذونات، أو أدخل بيانات الإقران يدوياً.',
      'Camera permission was denied. Enable it in Phone Settings → Apps → PicPos Warehouse → Permissions, or enter the pairing details manually.',
    ),
    'cameraUnavailable': (
      'الكاميرا غير متاحة. أدخل بيانات الإقران يدوياً.',
      'The camera is not available. Enter the pairing details manually.',
    ),
    'scanRetry': ('إعادة المحاولة', 'Try again'),
    'enterManually': ('إدخال يدوي', 'Enter manually'),
    'err_camera_denied': (
      'إذن الكاميرا مرفوض. فعّله من إعدادات الهاتف أو أدخل بيانات الإقران يدوياً أدناه.',
      'Camera permission was denied. Enable it in the phone settings or enter the pairing details manually below.',
    ),
    'err_camera_unavailable': (
      'الكاميرا غير متاحة. أدخل بيانات الإقران يدوياً أدناه.',
      'The camera is not available. Enter the pairing details manually below.',
    ),
    'cancel': ('إلغاء', 'Cancel'),
    'pairingBusy': ('جارٍ الربط…', 'Pairing…'),
    'pasteHint': (
      'يمكنك لصق نص رمز QR كاملاً في خانة العنوان.',
      'You can paste the whole QR text into the address field.'
    ),
    'loginTitle': ('تسجيل الدخول', 'Sign in'),
    'loginSub': ('بحسابك في PicPos', 'With your PicPos account'),
    'username': ('اسم المستخدم', 'Username'),
    'password': ('كلمة المرور', 'Password'),
    'signIn': ('دخول', 'Sign in'),
    'signingIn': ('جارٍ الدخول…', 'Signing in…'),
    'pairedTo': ('مرتبط بالفرع {name}', 'Paired to branch {name}'),
    'unpair': ('فك الربط ومسح البيانات', 'Unpair and wipe data'),
    'unpairBody': (
      'سيُمسح ما على هذا الهاتف ويلزم إقرانه من جديد. لا يتم فك الربط ما دامت هناك عمليات لم تُرسَل.',
      'Everything on this phone is wiped and it must be paired again. Unpairing is refused while operations are unsent.'
    ),
    'confirm': ('تأكيد', 'Confirm'),
    'signOut': ('تسجيل الخروج', 'Sign out'),
    'signOutBody': (
      'ستنتهي جلستك الحالية ويبقى هذا الجهاز مقترناً. هل تريد تسجيل الخروج؟',
      'Your current session will end and this device stays paired. Sign out?',
    ),
    'account': ('الحساب', 'Account'),
    'pairing': ('الربط', 'Pairing'),
    'about': ('حول التطبيق', 'About'),
    'version': ('الإصدار {v}', 'Version {v}'),
    'appPinSetupTitle': ('أنشئ رمز قفل التطبيق', 'Create an app lock PIN'),
    'appPinSetupBody': (
      'رمز من 4 إلى 6 أرقام يحمي هذا الهاتف عند تركه أو فقده.',
      'A 4-6 digit PIN protects this phone when it is left or lost.'
    ),
    'appPin': ('رمز القفل', 'App PIN'),
    'confirmAppPin': ('أعد كتابة الرمز', 'Repeat the PIN'),
    'saveAppPin': ('حفظ الرمز', 'Save PIN'),
    'appPinLockedTitle': ('التطبيق مقفل', 'App locked'),
    'appPinLockedBody': ('أدخل رمز القفل للمتابعة.', 'Enter the PIN to continue.'),
    'unlockApp': ('فتح', 'Unlock'),
    'err_invalid_app_pin': ('الرمز يجب أن يكون 4 إلى 6 أرقام.', 'The PIN must be 4-6 digits.'),
    'err_app_pin_mismatch': ('الرمزان غير متطابقين.', 'The PINs do not match.'),
    'err_incorrect_app_pin': ('الرمز غير صحيح.', 'Incorrect PIN.'),
    'err_not_json': ('النص ليس رمز إقران صالحاً.', 'The text is not a valid pairing code.'),
    'err_not_object': ('النص ليس رمز إقران صالحاً.', 'The text is not a valid pairing code.'),
    'err_incomplete': ('بيانات الإقران ناقصة.', 'The pairing details are incomplete.'),
    'err_bad_kind': ('هذا الرمز لجهاز من نوع آخر.', 'This code is for another kind of device.'),
    'err_wrong_kind': ('هذا الرمز ليس لتطبيق المخازن.', 'This code is not for the Warehouse app.'),
    'err_no_fingerprint': (
      'الخادم لا يستعمل اتصالاً مشفّراً (TLS) فرُفض الربط.',
      'The server does not use TLS, so pairing was refused.'
    ),
    'err_not_https': ('الرمز لا يحمل عنواناً مشفّراً (https).', 'The code has no https address.'),
    'err_no_tls': ('الخادم لا يستعمل اتصالاً مشفّراً.', 'The server is not using an encrypted connection.'),
    'err_expired': ('انتهت صلاحية الرمز؛ اطلب رمزاً جديداً.', 'The code has expired; ask for a new one.'),
    'err_network': (
      'تعذّر الاتصال بالمكتب أو لم تتطابق بصمة الشهادة.',
      'Could not reach the office, or the certificate fingerprint does not match.'
    ),
    'err_unauthorized': ('اسم المستخدم أو كلمة المرور غير صحيحة، أو انتهت الجلسة.', 'Wrong username or password, or the session ended.'),
    'err_permission_denied': ('حسابك لا يملك صلاحية تطبيق المخازن.', 'Your account does not have Warehouse app access.'),
    'err_device_scope': ('هذا الهاتف غير مقترن كجهاز مخازن.', 'This phone is not paired as a warehouse device.'),
    'err_device_revoked': ('أُلغي ربط هذا الهاتف؛ أُعيد إلى شاشة الربط.', 'This phone was unpaired; returning to pairing.'),
    'err_rate_limited': ('محاولات كثيرة؛ انتظر قليلاً.', 'Too many attempts; wait a moment.'),
    'err_unavailable': ('المكتب غير متاح الآن.', 'The office is not available right now.'),
    'err_rejected': ('الطلب مرفوض.', 'The request was rejected.'),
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
    'err_unknown': ('حدث خطأ غير متوقع.', 'Something went wrong.'),
  });

  static Tr of(BuildContext context) => Tr.of(context, table);

  /// A user-facing message for an error [code] (see `errorCode` in wh_session).
  static String errorText(BuildContext context, String code) {
    final t = of(context);
    final key = 'err_$code';
    return t(table.entries.containsKey(key) ? key : 'err_unknown');
  }
}
