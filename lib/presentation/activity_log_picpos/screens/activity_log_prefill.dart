part of 'activity_log_picpos_screen.dart';

/// تعبئةُ المساعد المسبقة لسجلّ العمليات (دراسة التوجيه §3.6، النوعُ «أ»):
/// الفترةُ فقط. منقولٌ عن الشاشة الأمّ لأنها عند سقف `file_size_ratchet`.
///
///  * **الشاشةُ العامّةُ وحدَها** (بلا عنوانٍ ولا فئةٍ ولا أفعالٍ مسبقة) تستهلك
///    الطلب: مداخلُ مركز التقارير الخمسةُ (سجلُّ الإلغاءات والطباعة…) تفتح
///    نسخةً مرشَّحةً لا يجوز أن يبتلع مستمِعُها طلباً كُتب للسجلّ العامّ.
///  * بلا طلبٍ لا يحدث شيء: المدى الافتراضيُّ (آخرُ 7 أيام) كما كان.
///  * الاستهلاكُ بعد الإطار الأول (طلبٌ كُتب قبل البناء) **وبمستمعٍ** (التابُ
///    مبنيٌّ في الخلف فلا `initState` ثانٍ).
mixin _LogPrefillMixin
    on ConsumerState<ActivityLogPicposScreen>, _ActivityLogFiltersPicposMixin {
  bool get _isPlainLog =>
      widget.presetTitle == null &&
      widget.presetSubtitle == null &&
      widget.presetCategory == null &&
      widget.presetActions == null;

  @override
  void initState() {
    super.initState();
    if (!_isPlainLog) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _consumeLogPrefill());
    pendingScreenPrefill.addListener(_consumeLogPrefill);
  }

  @override
  void dispose() {
    pendingScreenPrefill.removeListener(_consumeLogPrefill);
    super.dispose();
  }

  void _consumeLogPrefill() {
    if (!mounted) return;
    final range = pendingScreenPrefill.take(ScreenId.activityLog)?.range;
    if (range == null) return;
    // الحدّان بيومَيهما (`loadLogs` يضبط بدايةَ اليوم ونهايتَه)؛ ونهايةٌ بعد
    // اليوم تُطبَّق كما هي.
    setState(() {
      fromDate = DateTime(range.start.year, range.start.month, range.start.day);
      toDate = DateTime(range.end.year, range.end.month, range.end.day);
    });
    loadLogs();
  }
}
