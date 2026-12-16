/// Strings of signed commands (S5): the human text of every desktop rejection
/// code (admin_security_plan §5.5, §6), the countdown and the cancel action.
const Map<String, (String, String)> commandStrings = {
  'cmd_unsigned_command': (
    'رفض جهاز المكتب الأمر لأنه غير موقَّع',
    'The office computer refused the command: it is not signed',
  ),
  'cmd_malformed_command': (
    'رفض جهاز المكتب الأمر لأن صيغته غير صحيحة',
    'The office computer refused the command: it is malformed',
  ),
  'cmd_signature_invalid': (
    'رفض جهاز المكتب الأمر لأن توقيعه غير صالح؛ لم يُنفَّذ شيء',
    'The office computer refused the command: its signature is invalid. Nothing was changed',
  ),
  'cmd_device_key_unknown': (
    'جهاز المكتب لا يعرف مفتاح هذا الهاتف — اربطه من جديد من جهاز المكتب',
    'The office computer does not know this phone\'s key — pair it again from the office computer',
  ),
  'cmd_device_key_unverified': (
    'أكّد بصمة هذا الجهاز من شاشة الأجهزة المرتبطة على جهاز المكتب',
    'Confirm this device\'s fingerprint from the linked-devices screen on the office computer',
  ),
  'cmd_device_revoked': (
    'أُلغي ربط هذا الهاتف من جهاز المكتب',
    'This phone was unlinked from the office computer',
  ),
  'cmd_audience_mismatch': (
    'الأمر موجَّه إلى جهاز مكتب آخر؛ اربط الهاتف من جديد',
    'The command was addressed to another office computer — pair the phone again',
  ),
  'cmd_command_expired': (
    'انتهت صلاحية الأمر قبل وصوله إلى جهاز المكتب',
    'The command expired before it reached the office computer',
  ),
  'cmd_clock_skew': (
    'ساعة الهاتف تختلف كثيراً عن ساعة جهاز المكتب؛ صحّح الوقت ثم أعد المحاولة',
    'The phone clock differs too much from the office computer — fix the time and try again',
  ),
  'cmd_invalid_expiry': (
    'مدة صلاحية الأمر غير صحيحة؛ أعد المحاولة',
    'The command validity period is invalid — try again',
  ),
  'cmd_pin_required': (
    'انتهت نافذة الرمز؛ أدخل رمز القفل ثم أعد الاعتماد',
    'The PIN window ended — enter your PIN and approve again',
  ),
  'cmd_remote_commands_disabled': (
    'أوقف جهاز المكتب الاعتماد من الهاتف مؤقتاً',
    'The office computer has paused approvals from phones',
  ),
  'cmd_user_mismatch': (
    'الأمر لا يخص المستخدم المسجَّل لهذا الهاتف',
    'The command does not belong to the user registered for this phone',
  ),
  'cmd_command_replayed': (
    'سبق استلام هذا الأمر',
    'This command was already received',
  ),
  'cmd_command_id_conflict': (
    'تعارض في معرّف الأمر؛ أعد الاعتماد',
    'Command id conflict — approve again',
  ),
  'cmd_not_found': (
    'لم يعد الطلب موجوداً على جهاز المكتب',
    'The request no longer exists on the office computer',
  ),
  'cmd_account_locked': (
    'حساب المستخدم مقفل على جهاز المكتب',
    'The user account is locked on the office computer',
  ),
  'cmd_approval_required': (
    'صلاحيتك مشروطة بموافقة مدير؛ لا يمكن تنفيذ هذا الإجراء من الهاتف — نفّذه من جهاز المكتب بموافقة مدير',
    'Your permission requires a manager\'s approval, so this action cannot be run from the phone — run it on the office computer with a manager\'s approval',
  ),
  'cmd_maker_checker': (
    'لا يجوز اعتماد قيد أنشأتَه بنفسك',
    'You cannot approve a journal entry you created',
  ),
  'cmd_period_closed': (
    'الفترة المحاسبية مقفلة',
    'The accounting period is closed',
  ),
  'cmd_validation_failed': (
    'تعذّر تنفيذ الأمر؛ راجع الطلب على جهاز المكتب',
    'The command could not be run — review the request on the office computer',
  ),
  'cmd_edition_not_enabled': (
    'هذه الميزة ليست ضمن باقتك الحالية',
    'This feature is not part of your current plan',
  ),
  'cmd_execution_failed': (
    'تعذّر تنفيذ الأمر على جهاز المكتب. اطلب من المسؤول مراجعة سجل النشاط.',
    'The command could not be run on the office computer. Ask the administrator to check the activity log.',
  ),
  'cmd_no_cash_safe': (
    'لا توجد خزنة نقدية صالحة لصرف المرتجع على جهاز المكتب؛ اضبط الخزائن هناك ثم أعد المحاولة',
    'The office computer has no valid cash safe to pay the refund from — set up the safes there and try again',
  ),
  'cmd_executor_rejected': (
    'رفض جهاز المكتب الأمر؛ راجع الطلب هناك',
    'The office computer refused the command — review the request there',
  ),
  'cmd_cancelled': ('أُلغي الأمر', 'Command cancelled'),
  'cmd_user_disabled': (
    'أُبطل الأمر لتعطيل المستخدم',
    'Command voided: the user was disabled',
  ),
  // Approval categories (`SnapshotKinds.approvals`), D30.
  'kind_approvals.sales_returns': ('مرتجع مبيعات', 'Sales return'),
  'kind_approvals.purchase_returns': ('مرتجع مشتريات', 'Purchase return'),
  'kind_approvals.leave': ('طلب إجازة', 'Leave request'),
  'kind_approvals.payroll': ('مسيّر رواتب', 'Payroll'),
  'kind_approvals.journals': ('قيد يومية', 'Journal entry'),
  'kind_other': ('طلب', 'Request'),
  'cmdCancel': ('إلغاء الأمر', 'Cancel command'),
  'cmdCancelNotPossible': (
    'تعذّر الإلغاء؛ استلم جهاز المكتب الأمر',
    'Cannot cancel: the office computer already took the command',
  ),
  'cmdWaitingDesktop': (
    'بانتظار جهاز المكتب — ينتهي خلال {left}',
    'Waiting for the office computer — expires in {left}',
  ),
  'cmdExpiresDays': ('{n} يوم', '{n} d'),
  'cmdExpiresHours': ('{n} ساعة', '{n} h'),
  'cmdExpiresMinutes': ('{n} دقيقة', '{n} min'),
  'cmdNotReady': (
    'الاعتماد من الهاتف غير مفعّل بعد — وثّق بصمة الجهاز من جهاز المكتب وأنشئ رمز قفل',
    'Approvals from this phone are not enabled yet — confirm the device fingerprint on the office computer and set an app PIN',
  ),
  'cmdNotReadyTitle': (
    'الاعتماد من الهاتف غير مفعّل بعد — أكمل ما يلي:',
    'Approvals from this phone are not enabled yet — finish these:',
  ),
  'cmdStepVerify': (
    'وثّق بصمة هذا الجهاز على جهاز المكتب ثم اضغط «مزامنة الآن» هناك',
    'Confirm this device\'s fingerprint on the office computer, then press “Sync now” there',
  ),
  'cmdStepDesktop': (
    'حدّث برنامج المكتب ليدعم الاعتماد من الهاتف',
    'Update the office program so it supports approvals from the phone',
  ),
  'cmdStepPin': ('أنشئ رمز قفل من 6 أرقام', 'Set a 6-digit app PIN'),
  'cmdAutoCheck': (
    'يُعاد الفحص تلقائياً كل بضع ثوانٍ',
    'This is re-checked automatically every few seconds',
  ),
  'cmdCheckNow': ('تحقّق الآن', 'Check now'),
  'cmdReadyNow': (
    'الاعتماد من الهاتف مفعَّل',
    'Approvals from this phone are enabled',
  ),
  'cmdClockSkew': (
    'ساعة الهاتف تختلف كثيراً عن ساعة الخادم؛ اضبط ساعة الهاتف ثم سجّل الدخول من جديد',
    'This phone\'s clock differs too much from the server\'s — fix the phone clock and sign in again',
  ),
  'cmdSigningUnavailable': (
    'تعذّر توقيع الأمر على هذا الهاتف؛ اربطه من جديد',
    'This phone could not sign the command — pair it again',
  ),
};

/// Text key of an approvals snapshot kind (`approvals.sales_returns`, ...);
/// an unknown kind reads «طلب» — a raw key is never shown (D30).
String approvalKindKey(String kind) {
  final key = 'kind_$kind';
  return commandStrings.containsKey(key) ? key : 'kind_other';
}

/// Rejection codes the desktop reports in `RemoteResult.reason`.
String? commandReasonKey(String? reason) {
  if (reason == null || reason.isEmpty) return null;
  final key = 'cmd_$reason';
  return commandStrings.containsKey(key) ? key : null;
}
