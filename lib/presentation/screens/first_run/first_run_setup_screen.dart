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
import 'package:window_manager/window_manager.dart';

import '../../../app_main_screen.dart';
import '../../../core/i18n/locale_provider.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/models/first_run/first_run_path.dart';
import '../../../domain/models/first_run/first_run_steps.dart';
import '../../../domain/models/first_run/first_run_validation.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'first_run_controller.dart';
import 'first_run_issue_fields.dart';
import 'first_run_step_notes.dart';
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
import 'widgets/first_run_header.dart';
import 'widgets/first_run_notes_column.dart';
import 'widgets/first_run_rail.dart';
import 'widgets/first_run_stepper.dart';

class FirstRunSetupScreen extends ConsumerStatefulWidget {
  const FirstRunSetupScreen({super.key, this.onStart, this.onRestart});

  /// «ابدأ الاستخدام» — الافتراضيُّ ينتقل إلى `MainScreen`.
  final VoidCallback? onStart;

  /// إعادة التشغيل الآن (المقر: PostgreSQL يحتاج إقلاعا جديدا). الافتراضي يُنهي
  /// العملية؛ هذه الشاشة تسبق تسجيل الدخول فلا سلة بيع قائمة تُفقد.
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

  /// «التالي» دائماً مفعَّل: الآلةُ تُرجع `blocked` فيبقى المستخدمُ ويظهر الخطأ.
  void _onNext(FirstRunUiState s) {
    // مسودةٌ قديمةٌ اختارت «المرآة» (لم تعد متاحةً): لا تقدُّم حتى يُختار مسارٌ آخر.
    if (s.draft.currentStep == FirstRunStep.mode &&
        s.draft.path == FirstRunPath.mirror) {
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
    if (validateStep(s.draft.currentStep, s.draft, s.secrets) != null) {
      return KeyEventResult.ignored;
    }
    _onNext(s);
    return KeyEventResult.handled;
  }

  Widget _stepBody(FirstRunUiState s) {
    final path = s.draft.path;
    return switch (s.draft.currentStep) {
      FirstRunStep.mode => const StepMode(),
      FirstRunStep.company => const StepCompany(),
      FirstRunStep.storage => switch (path) {
          FirstRunPath.hq => const StepStoragePg(),
          FirstRunPath.branch => const StepStorageBranch(),
          _ => const StepStorageLocal(),
        },
      FirstRunStep.users => path == FirstRunPath.hq
          ? const StepUsersHq()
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
    // الصفحةُ الفرعيّةُ عرضٌ فقط: تعود إلى الأولى مع كلّ خطوةٍ جديدة.
    ref.listen<int>(
      firstRunControllerProvider.select((s) => s.draft.step),
      (_, _) => ref.read(firstRunSubPageProvider.notifier).reset(),
    );
    // عند منعٍ جديد: يُركَّز الحقلُ المسؤول بعد رسم الإطار الذي يحمل الخطأ.
    ref.listen<FirstRunStepIssue?>(
      firstRunControllerProvider.select((s) => s.error),
      (_, next) {
        if (next == null) return;
        final s = ref.read(firstRunControllerProvider);
        final key = firstRunIssueFieldKey(next.issue, s.draft, s.secrets);
        if (key == null) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) focusFirstRunField(context, key);
        });
      },
    );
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
                      ? FirstRunSuccessPage(
                          onStart: _start,
                          onRestart: widget.onRestart ?? windowManager.close,
                        )
                      : _shell(context, s),
            ),
          ),
        ),
      ),
    );
  }

  Widget _footer(BuildContext context, FirstRunUiState s) {
    final d = s.draft;
    final step = d.currentStep;
    final issue = validateStep(step, d, s.secrets);
    final isReview = step == FirstRunStep.review;
    final ctl = ref.read(firstRunControllerProvider.notifier);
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
            child: s.error == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: FirstRunCallout(
                      key: const Key('first_run_error'),
                      title: firstRunIssueText(s.error!.issue),
                      tone: FirstRunTone.danger,
                      icon: Icons.error_outline,
                    ),
                  ),
          ),
          Row(
            children: [
              if (d.step > 0)
                OutlinedButton.icon(
                  key: const Key('first_run_back'),
                  onPressed: s.busy ? null : ctl.back,
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: Text(tr('السابق')),
                ),
              const Spacer(),
              if (issue != null && !s.busy)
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
                  foregroundColor: Theme.of(context).colorScheme.onPrimary,
                ),
                icon: s.busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(isReview ? Icons.check_circle_outline : Icons.arrow_forward, size: 18),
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
    final err = s.error;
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
        Expanded(
          child: SingleChildScrollView(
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