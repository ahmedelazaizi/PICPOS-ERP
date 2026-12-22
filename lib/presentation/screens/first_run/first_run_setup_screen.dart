// شاشةُ الإعداد الأول (v2) — الإطار: ترويسةٌ بالشعار وشريطُ تقدّمٍ رفيع، شريطٌ
// جانبيّ (288) بالخطوات وصفحاتها الفرعيّة و«قراراتك حتى الآن»، عمودُ ملاحظاتٍ
// بجانب النموذج (≥ 1440) أو تحته، وتذييلٌ بـ«السابق/التالي/إنهاء». «التالي»
// مفعَّلٌ دائماً: النقرُ والخطوةُ غيرُ صالحةٍ يُبقي الخطوةَ ويُظهر `s.error` عند
// الحقل المسؤول (`first_run_issue_fields`) مع النصّ العامّ في التذييل
// (`first_run_error`). تحلّ محلّ المعالج القديم في بوّابة الإقلاع
// (‏`buildFirstRunEntry`).
//
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show KeyDownEvent, LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app_main_screen.dart';
import '../../../core/i18n/locale_provider.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/models/first_run/first_run_draft.dart';
import '../../../domain/models/first_run/first_run_path.dart';
import '../../../domain/models/first_run/first_run_steps.dart';
import '../../../domain/models/first_run/first_run_validation.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../setup_wizard/setup_finish_runner.dart' show SetupRunStageLabel;
import 'first_run_controller.dart';
import 'first_run_issue_fields.dart';
import 'first_run_step_notes.dart';
import 'first_run_subchecks.dart';
import 'first_run_success_page.dart';
import 'first_run_texts.dart';
import 'first_run_view_state.dart';
import 'first_run_window_close.dart';
import 'steps/step_account.dart';
import 'steps/step_company.dart';
import 'steps/step_first_sync.dart';
import 'steps/step_link.dart';
import 'steps/step_mode.dart';
import 'steps/step_prep.dart';
import 'steps/step_review.dart';
import 'steps/step_storage_branch.dart';
import 'steps/step_storage_local.dart';
import 'steps/step_storage_pg.dart';
import 'steps/step_users_hq.dart';
import 'steps/step_users_local.dart';
import 'widgets/first_run_callout.dart';
import 'widgets/first_run_contrast.dart';
import 'widgets/first_run_failure_banner.dart';
import 'widgets/first_run_header.dart';
import 'widgets/first_run_notes_column.dart';
import 'widgets/first_run_rail.dart';
import 'widgets/first_run_scroll_area.dart';
import 'widgets/first_run_stepper.dart';

class FirstRunSetupScreen extends ConsumerStatefulWidget {
  const FirstRunSetupScreen({super.key, this.onStart, this.onRestart});

  /// «ابدأ الاستخدام» — الافتراضيُّ ينتقل إلى `MainScreen`.
  final VoidCallback? onStart;

  /// إعادة التشغيل الآن (المقر: PostgreSQL يحتاج إقلاعا جديدا). الافتراضي يغلق
  /// القاعدة ويشغّل نسخة جديدة؛ هذه الشاشة تسبق تسجيل الدخول فلا سلة تُفقد.
  final VoidCallback? onRestart;

  @override
  ConsumerState<FirstRunSetupScreen> createState() =>
      _FirstRunSetupScreenState();
}

class _FirstRunSetupScreenState extends ConsumerState<FirstRunSetupScreen> {
  void _start() {
    if (widget.onStart != null) {
      widget.onStart!();
      return;
    }
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const MainScreen()),
      (r) => false,
    );
  }

  /// فهرسُ الصفحة الفرعيّة الحاليّة مقصوصاً لعدد صفحات الخطوة.
  int _sub(FirstRunDraft d) {
    final last = firstRunSubPageCount(d.currentStep, d.path) - 1;
    final i = ref.read(firstRunSubPageProvider);
    return i > last ? last : i;
  }

  /// «التالي» دائماً مفعَّل: الآلةُ تُرجع `blocked` فيبقى المستخدمُ ويظهر الخطأ.
  /// داخل خطوةٍ ذات صفحاتٍ فرعيّة: صفحةٌ صالحةٌ غيرُ أخيرة ⇒ الصفحةُ التالية دون
  /// تغيير `draft.step`؛ وغيرُ صالحة ⇒ تبقى ويظهر الخطأ عند حقلها؛ والأخيرةُ ⇒
  /// التحقّقُ الكاملُ للخطوة ثم الانتقال (وفشلُه بسبب صفحةٍ سابقةٍ يقفز إليها).
  void _onNext(FirstRunUiState s) {
    // مسودةٌ قديمةٌ اختارت «المرآة» (لم تعد متاحةً): لا تقدُّم حتى يُختار مسارٌ آخر.
    if (s.draft.currentStep == FirstRunStep.mode &&
        s.draft.path == FirstRunPath.mirror) {
      return;
    }
    final d = s.draft;
    final sub = _sub(d);
    final subIssue = ref.read(firstRunSubPageIssueProvider.notifier);
    subIssue.clear();
    if (sub < firstRunSubPageCount(d.currentStep, d.path) - 1) {
      final issue = validateSubPage(d.currentStep, d.path, sub, d, s.secrets);
      if (issue != null) {
        subIssue.show(issue);
        return;
      }
      ref.read(firstRunSubPageProvider.notifier).select(sub + 1);
      return;
    }
    final ctl = ref.read(firstRunControllerProvider.notifier);
    if (s.draft.currentStep == FirstRunStep.review) {
      ctl.finish();
    } else {
      ctl.next();
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key != LogicalKeyboardKey.enter &&
        key != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    // لا على زرٍّ ولا رقاقة: هناك Enter يضغطها.
    final focus = FocusManager.instance.primaryFocus;
    final inText =
        focus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;
    if (focus != null && focus != node && !inText) return KeyEventResult.ignored;
    final s = ref.read(firstRunControllerProvider);
    if (s.loading || s.busy || s.committed) return KeyEventResult.ignored;
    // Enter أثناء الكتابة لا يُظهر أخطاء الخطوة قبل أن يضغط المستخدم «التالي».
    final d = s.draft;
    if (validateSubPage(d.currentStep, d.path, _sub(d), d, s.secrets) != null) {
      return KeyEventResult.ignored;
    }
    _onNext(s);
    return KeyEventResult.handled;
  }

  /// «السابق»: صفحةٌ فرعيّةٌ سابقةٌ إن وُجدت، وإلا الخطوةُ السابقة.
  void _onBack(FirstRunUiState s) {
    final sub = _sub(s.draft);
    ref.read(firstRunSubPageIssueProvider.notifier).clear();
    if (sub > 0) {
      ref.read(firstRunSubPageProvider.notifier).select(sub - 1);
      return;
    }
    ref.read(firstRunControllerProvider.notifier).back();
  }

  /// سببُ المنع المعروضُ الآن: منعُ المتحكّم (إن كان صفحتُه الحاليّة) وإلا منعُ
  /// «التالي» الفرعيّ.
  FirstRunStepIssue? _shownError(FirstRunUiState s) {
    final d = s.draft;
    final step = d.currentStep;
    final sub = _sub(d);
    final err = s.error;
    if (err != null &&
        (err.step != step ||
            firstRunIssueSubPage(err.issue, step, d.path) == sub)) {
      return err;
    }
    final own = ref.watch(firstRunSubPageIssueProvider);
    return own == null ? null : FirstRunStepIssue(step, own);
  }

  Widget _stepBody(FirstRunUiState s) {
    final path = s.draft.path;
    final sub = _sub(s.draft);
    return switch (s.draft.currentStep) {
      FirstRunStep.mode => const StepMode(),
      FirstRunStep.company => StepCompany(page: sub),
      FirstRunStep.storage => switch (path) {
          FirstRunPath.hq => const StepStoragePg(),
          FirstRunPath.branch => const StepStorageBranch(),
          _ => const StepStorageLocal(),
        },
      FirstRunStep.users => path == FirstRunPath.hq
          ? StepUsersHq(page: sub)
          : const StepUsersLocal(),
      FirstRunStep.prep => const StepPrep(),
      FirstRunStep.link => const StepLink(),
      FirstRunStep.firstSync => const StepFirstSync(),
      FirstRunStep.account => const StepAccount(),
      FirstRunStep.review => const StepReview(),
      FirstRunStep.success => const SizedBox.shrink(),
    };
  }

  @override
  Widget build(BuildContext context) {
    // إعادةُ البناء عند تبديل اللغة (‏`tr()` يقرأ اللغةَ الحاليّة).
    ref.watch(userLocaleProvider);
    // الصفحةُ الفرعيّةُ عرضٌ فقط: تعود إلى الأولى مع كلّ خطوةٍ جديدة، وعند منعٍ
    // جديدٍ يُقفز إلى صفحته الفرعيّة (فشلُ التحقّق الكامل بسبب صفحةٍ سابقة) ثم
    // يُركَّز الحقلُ المسؤول بعد رسم الإطار الذي يحمل الخطأ. مستمعٌ واحدٌ كي
    // يسبق التصفيرُ القفزَ دوماً.
    ref.listen<FirstRunUiState>(firstRunControllerProvider, (prev, s) {
      final subIssue = ref.read(firstRunSubPageIssueProvider.notifier);
      if (prev?.draft.step != s.draft.step) {
        ref.read(firstRunSubPageProvider.notifier).reset();
        subIssue.clear();
      }
      if (!identical(prev?.draft, s.draft) ||
          !identical(prev?.secrets, s.secrets)) {
        subIssue.clear();
      }
      final next = s.error;
      if (next == null || identical(prev?.error, next)) return;
      ref.read(firstRunSubPageProvider.notifier).select(
            firstRunIssueSubPage(next.issue, s.draft.currentStep, s.draft.path),
          );
      _focusIssue(next.issue);
    });
    // منعُ «التالي» الفرعيّ: يُركَّز حقلُه بعد الرسم.
    ref.listen<FirstRunIssue?>(firstRunSubPageIssueProvider, (_, issue) {
      if (issue != null) _focusIssue(issue);
    });
    final isEnglish = I18nCatalog.activeLocale.languageCode == 'en';
    final s = ref.watch(firstRunControllerProvider);
    return Directionality(
      textDirection: isEnglish ? TextDirection.ltr : TextDirection.rtl,
      child: FirstRunWindowClose(
        child: Focus(
          autofocus: true,
          onKeyEvent: _onKey,
          child: Scaffold(
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            body: SafeArea(
              child: s.loading
                  ? const Center(child: CircularProgressIndicator())
                  : s.committed
                      ? Builder(
                          builder: (context) => FirstRunSuccessPage(
                            onStart: _start,
                            onRestart: widget.onRestart ??
                                () => FirstRunWindowClose.restart(context),
                          ),
                        )
                      : _shell(context, s),
            ),
          ),
        ),
      ),
    );
  }

  void _focusIssue(FirstRunIssue issue) {
    final s = ref.read(firstRunControllerProvider);
    final key = firstRunIssueFieldKey(issue, s.draft, s.secrets);
    if (key == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) focusFirstRunField(context, key);
    });
  }

  Widget _footer(BuildContext context, FirstRunUiState s) {
    final d = s.draft;
    final step = d.currentStep;
    final issue = validateSubPage(step, d.path, _sub(d), d, s.secrets);
    final shown = _shownError(s);
    final isReview = step == FirstRunStep.review;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // منطقةُ خطأٍ واحدةٌ مُعلَنةٌ لقارئ الشاشة: النصُّ العامّ للمنع.
          Semantics(
            liveRegion: true,
            container: true,
            child: shown == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: FirstRunCallout(
                      key: const Key('first_run_error'),
                      title: firstRunIssueText(shown.issue),
                      tone: FirstRunTone.danger,
                      icon: Icons.error_outline,
                    ),
                  ),
          ),
          Row(
            children: [
              if (d.step > 0 || _sub(d) > 0)
                OutlinedButton.icon(
                  key: const Key('first_run_back'),
                  onPressed: s.busy ? null : () => _onBack(s),
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: Text(tr('السابق')),
                ),
              const Spacer(),
              // التلميحُ يكرّر نصَّ البانر حرفياً؛ يظهر فقط حين لا بانر معروض.
              if (issue != null && !s.busy && shown == null)
                Flexible(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 12),
                    child: Text(
                      firstRunIssueText(issue),
                      key: const Key('first_run_blocked_hint'),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: context.picposMuted, fontSize: 12.5),
                    ),
                  ),
                ),
              FilledButton.icon(
                key: Key(isReview ? 'first_run_finish' : 'first_run_next'),
                onPressed: s.busy ? null : () => _onNext(s),
                style: FilledButton.styleFrom(
                  backgroundColor: isReview ? AppColors.success : AppColors.primary,
                  foregroundColor: firstRunOnFill(
                    context,
                    isReview ? AppColors.success : AppColors.primary,
                    Theme.of(context).colorScheme.onPrimary,
                  ),
                ),
                icon: s.busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        isReview
                            ? (s.failedStage != null
                                ? Icons.refresh
                                : Icons.check_circle_outline)
                            : Icons.arrow_forward,
                        size: 18,
                      ),
                label: Text(
                  isReview
                      ? (s.failedStage != null
                          ? tr('إعادة المحاولة')
                          : tr('إنهاء الإعداد والبدء'))
                      : tr('التالي'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// عمودُ النموذج: العنوانُ والبانر ثم جسمُ الخطوة (يمرَّر) ثم التذييل.
  /// [notesBelow] ملاحظاتٌ تُطوى تحت الجسم حين لا يتّسع العرضُ لعمودها.
  Widget _form(BuildContext context, FirstRunUiState s,
      {List<FirstRunNote> notesBelow = const []}) {
    final d = s.draft;
    final step = d.currentStep;
    final err = _shownError(s);
    final fieldKey = err != null && err.step == step
        ? firstRunIssueFieldKey(err.issue, d, s.secrets)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          firstRunStepTitle(step, d.path),
          key: const Key('first_run_step_title'),
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w900,
            color: context.picposText,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          firstRunStepSubtitle(step),
          style: TextStyle(fontSize: 13.5, color: context.picposMuted),
        ),
        const SizedBox(height: 14),
        if (s.resumedIncomplete)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: FirstRunCallout(
              key: const Key('first_run_resume_banner'),
              title: tr('إعداد غير مكتمل — أكمل'),
              body: tr('توقف الإعداد السابق قبل اكتماله. راجع البيانات ثم أكمل؛ لن يتكرر شيء.'),
              tone: FirstRunTone.warning,
              icon: Icons.history,
            ),
          ),
        // فشلُ الإنهاء ثابتٌ فوق الجسم الممرَّر فيراه المستخدم دون تمرير.
        if (step == FirstRunStep.review && s.failedStage != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: FirstRunFailureBanner(
              stageLabel: s.failedStage!.label,
              message: s.failureMessage,
            ),
          ),
        Expanded(
          child: FirstRunScrollArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FirstRunFieldErrorScope(
                  fieldKey: fieldKey,
                  message: err == null ? null : firstRunIssueText(err.issue),
                  child: _stepBody(s),
                ),
                if (notesBelow.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  FirstRunNotesColumn(notes: notesBelow),
                ],
              ],
            ),
          ),
        ),
        _footer(context, s),
      ],
    );
  }

  Widget _shell(BuildContext context, FirstRunUiState s) {
    final d = s.draft;
    final steps = stepsFor(d.path);
    final titles = [for (final st in steps) firstRunStepTitle(st, d.path)];
    final notes = firstRunStepNotes(d.currentStep, d.path);
    final subIndex = ref.watch(firstRunSubPageProvider);
    final ctl = ref.read(firstRunControllerProvider.notifier);

    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 900;
      final notesSide = c.maxWidth >= kFirstRunNotesSideMinWidth;
      final stepper = FirstRunStepper(
        titles: titles,
        current: d.step,
        maxStep: d.maxStep,
        compact: !wide,
        onSelect: ctl.jumpToStep,
        subPages: [for (final st in steps) firstRunSubPageTitles(st, d.path)],
        subIndex: subIndex,
      );
      final sideNotes = notesSide && notes.isNotEmpty;
      final form = _form(context, s, notesBelow: sideNotes ? const [] : notes);
      return Column(
        children: [
          FirstRunHeader(index: d.step, total: titles.length, path: d.path),
          Expanded(
            child: wide
                ? Row(
                    children: [
                      FirstRunRail(stepper: stepper, draft: d),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(28, 18, 28, 8),
                          child: Align(
                            alignment: AlignmentDirectional.topCenter,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: sideNotes ? 1160 : 820,
                              ),
                              child: sideNotes
                                  ? Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Expanded(child: form),
                                        const SizedBox(width: 24),
                                        SizedBox(
                                          width: kFirstRunNotesWidth,
                                          child: SingleChildScrollView(
                                            child: FirstRunNotesColumn(notes: notes),
                                          ),
                                        ),
                                      ],
                                    )
                                  : form,
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : Column(
                    children: [
                      stepper,
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: form,
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      );
    });
  }
}
