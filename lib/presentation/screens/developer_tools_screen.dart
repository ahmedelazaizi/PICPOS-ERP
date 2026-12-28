import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/utils/time_display.dart';
// ═══════════════════════════════════════════════════════════════════════════
// DEVELOPER TOOLS SCREEN — locked behind the developer password
// ═══════════════════════════════════════════════════════════════════════════
//
// One screen, one purpose: let the developer (NOT the end-user, NOT
// even the admin) change runtime configuration after install. Every
// mutation flows through `ConfigService` so audit + hash + lock-checks
// stay in one place.
//
// Surfaces:
//   • Snapshot panel (profile / mode / hash) for diagnostics.
//   • Change business profile (dropdown of `BusinessProfileCatalog`).
//   • Change deployment mode (segmented control).
//   • Per-feature overrides (grouped by module: pos / restaurant /
//     enterprise; cores hidden because they can't be disabled).
//   • Reset setup wizard.
//   • Change / clear developer password.
//
// Access:
//   `DeveloperPasswordGate` wraps the whole screen. If the
//   `developerSessionProvider` is active, the gate is invisible. Else
//   a password prompt is shown and the screen mounts only on success.
//   The session uses a sliding 10-minute window.
// ═══════════════════════════════════════════════════════════════════════════

import 'package:picpos_erp/core/widgets/app_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/config/business_profile.dart';
import '../../core/config/business_profile_meta.dart';
import '../../core/config/business_profile_provider.dart';
import '../../core/config/feature_key.dart';
import '../../core/config/picpos_bookings_retirement.dart';
import '../../core/config/runtime_config_snapshot.dart';
import '../../core/design_system/type_scale.dart';
import '../../core/permissions/permission_codes.dart';
import '../../core/theme/app_colors.dart';
import '../../data/providers/providers.dart';
import 'developer_tools_reclass_panel.dart';
import 'developer_categories/developer_categories_section.dart';
import 'first_run/provisioning_providers.dart';
import 'first_run/reprovision_confirm_dialog.dart';
import '../picpos_shell/picpos_surface.dart';

class DeveloperToolsScreen extends ConsumerWidget {
  const DeveloperToolsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return const Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: DeveloperPasswordGate(child: _DeveloperToolsBody()),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════
// PASSWORD GATE — verifies the developer password before mounting body
// ═════════════════════════════════════════════════════════════════════════

/// بوّابةُ كلمةِ مرور المطوّر — لا تُركَّب [child] إلّا بعد التحقّق.
///
/// عامّةٌ عن قصد: قشرةُ PicPos (`DeveloperToolsPicposScreen`) تُعيد استعمالها
/// كما هي بدل نسخِها. وبوّابةٌ منسوخةٌ بوّابةٌ تتخلّف عن أصلها.
class DeveloperPasswordGate extends ConsumerStatefulWidget {
  final Widget child;
  const DeveloperPasswordGate({super.key, required this.child});

  @override
  ConsumerState<DeveloperPasswordGate> createState() =>
      _DeveloperPasswordGateState();
}

class _DeveloperPasswordGateState
    extends ConsumerState<DeveloperPasswordGate> {
  final _pwdCtl = TextEditingController();
  final _confirmCtl = TextEditingController();
  bool _visible = false;
  String? _error;
  bool _verifying = false;

  @override
  void dispose() {
    _pwdCtl.dispose();
    _confirmCtl.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    setState(() {
      _verifying = true;
      _error = null;
    });
    final auth = ref.read(developerAuthServiceProvider);
    final ok = await auth.verify(_pwdCtl.text);
    if (!ok) {
      setState(() {
        _verifying = false;
        _error = tr('كلمة المرور غير صحيحة');
      });
      return;
    }
    ref.read(developerSessionProvider.notifier).unlock();
    if (mounted) setState(() => _verifying = false);
  }

  /// مسار التعافي: تعيين كلمة مرور مطوّر لما تكون **مش مضبوطة أصلاً**.
  ///
  /// من غيره كان `--reset-dev-password` بيقفل الشاشة بدل ما يفتحها: الحالة
  /// الوحيدة اللي بيوصّلك ليها هي `isFirstTime`، وفيها الخانة والزرار
  /// الاتنين كانوا متعطّلين ومفيش أي طريق لتعيين كلمة جديدة — فالتعافي
  /// الموثَّق في `DeveloperAuthService` («يعيّن كلمة جديدة عند أول دخول»)
  /// ما كانش موجود، والحل الوحيد كان إعادة تشغيل الويزارد من الأول.
  ///
  /// أمنياً: الوصول للحالة دي بيتطلّب تشغيل الـ exe بعلم CLI أو متغيّر بيئة
  /// على الجهاز نفسه — يعني اللي يقدر يعمله يقدر أصلاً يوصل لملف الداتابيز.
  /// و`setPassword` بيسجّل في سجل التدقيق بمستوى critical.
  Future<void> _createPassword() async {
    final pwd = _pwdCtl.text.trim();
    final cnf = _confirmCtl.text.trim();
    if (pwd.length < 4 || pwd != cnf) {
      setState(() {
        _error = pwd.length < 4
            ? tr('يجب أن لا تقل كلمة المرور عن 4 أحرف')
            : tr('تأكيد كلمة المرور غير مطابق');
      });
      return;
    }
    setState(() {
      _verifying = true;
      _error = null;
    });
    try {
      await ref.read(developerAuthServiceProvider).setPassword(pwd);
      if (!mounted) return;
      ref.read(developerSessionProvider.notifier).unlock();
      setState(() => _verifying = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _verifying = false;
          _error = tr('فشل التعيين: {e}', {'e': e});
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(developerSessionProvider);
    if (session.isActive) {
      // Listen for the session expiring while the user is on the page
      // — kick them out so they can't continue mutating without
      // re-authenticating.
      return widget.child;
    }
    final auth = ref.watch(developerAuthServiceProvider);
    final isFirstTime = !auth.isConfigured;
    return Center(
      child: SizedBox(
        width: 420,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  PhosphorIconsBold.shieldStar,
                  size: IconScale.illustration,
                  color: AppColors.primary,
                ),
                const SizedBox(height: 12),
                 Text(
                  tr('أدوات المطوّر'),
                  style: const TextStyle(
                    fontSize: FontScale.metric,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  isFirstTime
                      ? tr('لم يتم تعيين كلمة مرور مطوّر على هذا التركيب. عيّن واحدة الآن لحماية الشاشة وفتحها.')
                      : tr('هذه الشاشة محمية. أدخل كلمة مرور المطوّر للمتابعة.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: FontScale.caption,
                    color: context.picposMuted,
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _pwdCtl,
                  obscureText: !_visible,
                  onSubmitted: (_) =>
                      isFirstTime ? _createPassword() : _verify(),
                  decoration: InputDecoration(
                    labelText: isFirstTime
                        ? tr('كلمة مرور مطوّر جديدة')
                        : tr('كلمة مرور المطوّر'),
                    prefixIcon: const Icon(PhosphorIconsBold.lock),
                    suffixIcon: IconButton(
                      icon: Icon(_visible
                          ? PhosphorIconsBold.eyeSlash
                          : PhosphorIconsBold.eye),
                      onPressed: () =>
                          setState(() => _visible = !_visible),
                    ),
                    errorText: isFirstTime ? null : _error,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                if (isFirstTime) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: _confirmCtl,
                    obscureText: !_visible,
                    onSubmitted: (_) => _createPassword(),
                    decoration: InputDecoration(
                      labelText: tr('تأكيد كلمة المرور'),
                      prefixIcon: const Icon(PhosphorIconsBold.lockKey),
                      errorText: _error,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child:  Text(tr('إلغاء')),
                    ),
                    const Spacer(),
                    ElevatedButton.icon(
                      onPressed: _verifying
                          ? null
                          : (isFirstTime ? _createPassword : _verify),
                      icon: _verifying
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Icon(isFirstTime
                              ? PhosphorIconsBold.key
                              : PhosphorIconsBold.signIn),
                      label: Text(isFirstTime ? tr('تعيين وفتح') : tr('فتح')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════
// BODY — the actual tools (mounted only after the gate unlocks)
// ═════════════════════════════════════════════════════════════════════════

class _DeveloperToolsBody extends ConsumerWidget {
  const _DeveloperToolsBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
  // ignore: unused_local_variable
    final snapshot = ref.watch(runtimeConfigSnapshotProvider);
  // ignore: unused_local_variable
    final hash = ref.watch(runtimeConfigHashProvider);
  // ignore: unused_local_variable
    final session = ref.watch(developerSessionProvider);

    return Scaffold(
      appBar: AppBar(
        title:  Row(
          children: [
            const Icon(PhosphorIconsBold.shieldStar),
            const SizedBox(width: 8),
            Text(tr('أدوات المطوّر')),
          ],
        ),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: tr('إنهاء الجلسة'),
            icon: const Icon(PhosphorIconsBold.signOut),
            onPressed: () {
              ref.read(developerSessionProvider.notifier).clear();
              if (Navigator.canPop(context)) Navigator.pop(context);
            },
          ),
        ],
      ),
      body: const DeveloperToolsPanels(),
    );
  }
}

/// لوحاتُ أدوات المطوّر بلا قشرة (‏بلا `Scaffold`/`AppBar`).
///
/// استُخرجت ليركب عليها إطارُ العلامتَين معاً بلا نسخِ منطق: `_DeveloperToolsBody`
/// أعلاه (‏قشرةُ UralCash — حرفاً بحرفٍ ما كانت عليه) و
/// `DeveloperToolsPicposScreen` (‏قشرةُ PicPos). فلا تنطبق «مصيدةُ النسخ
/// §٥.٨»: لا نسخةَ ثانيةً تُصان، وشاشةُ UralCash لم يتبدّل فيها بايت.
///
/// ⚠️ **ولا تُركَّب إلّا خلفَ [DeveloperPasswordGate]** — هي بوّابةُ كلمةِ
/// مرور المطوّر، وتركيبُ اللوحات بدونها يفتح تبديلَ نمطِ التشغيل بلا
/// تحقّق. (تصفيرُ البيانات خرج من التطبيق إلى أداة الصيانة:
/// `docs/maintenance_tool_ar.md`.)
///
/// [searchQuery] ترشيحٌ اختياريٌّ بعنوان اللوحة؛ فارغاً (‏وهو ما تمرّره قشرةُ
/// UralCash) يعرض السبعَ كلَّها بترتيبها.
class DeveloperToolsPanels extends ConsumerWidget {
  final String searchQuery;

  const DeveloperToolsPanels({super.key, this.searchQuery = ''});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(runtimeConfigSnapshotProvider);
    final hash = ref.watch(runtimeConfigHashProvider);
    final session = ref.watch(developerSessionProvider);
    final canReclass = ref
            .watch(hasPermissionProvider(PermissionCodes.inventoryReclassify))
            .value ??
        false;

    // العنوانُ هنا هو عينُ العنوان الذي ترسمه كلُّ لوحةٍ في `_SectionHeader`
    // — لو تبدّل هناك فليتبدّل هنا، وإلّا رشّح البحثُ باسمٍ لا يراه المستخدم.
    final panels = <(String, Widget)>[
      (
        tr('الحالة الحالية'),
        _SnapshotPanel(snapshot: snapshot, hash: hash, session: session)
      ),
      (tr('تغيير ملف النشاط'), _ChangeProfileSection(snapshot: snapshot)),
      (tr('تغيير نمط التشغيل'), _ChangeModeSection(snapshot: snapshot)),
      (tr('تخصيص الميزات'), const _FeatureOverridesSection()),
      (tr('مجموعات التصنيفات'), const DeveloperCategoriesSection()),
      // DEFECT-096: بصلاحية inventory_reclassify فوق كلمة مرور المطوّر.
      if (canReclass)
        (reclassPanelTitle(), const InventoryReclassDevPanel()),
      (tr('تغيير كلمة مرور المطوّر'), const _ChangeDeveloperPasswordSection()),
      (tr('منطقة الخطر — إعادة ضبط'), const _ResetWizardSection()),
    ];

    final q = searchQuery.trim();
    final shown =
        q.isEmpty ? panels : panels.where((p) => p.$1.contains(q)).toList();

    if (shown.isEmpty) {
      return Center(
        child: Text(
          tr('لا توجد أداةٌ تطابق «{q}»', {'q': q}),
          style: TextStyle(fontSize: FontScale.body, color: context.picposMuted),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (var i = 0; i < shown.length; i++) ...[
          if (i > 0) const SizedBox(height: 16),
          shown[i].$2,
        ],
      ],
    );
  }
}

// ─── Snapshot panel ─────────────────────────────────────────────────────

class _SnapshotPanel extends StatelessWidget {
  final RuntimeConfigSnapshot snapshot;
  final String hash;
  final DeveloperSession session;
  const _SnapshotPanel({
    required this.snapshot,
    required this.hash,
    required this.session,
  });

  String _hhmm(DateTime dt) => formatClock(dt);

  @override
  Widget build(BuildContext context) {
    final remaining = session.expiresAt == null
        ? Duration.zero
        : session.expiresAt!.difference(DateTime.now());
    return Card(
      color: AppColors.primary.withValues(alpha: 0.04),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  PhosphorIconsBold.gauge,
                  color: AppColors.primary,
                  size: IconScale.medium,
                ),
                const SizedBox(width: 8),
                 Text(
                  tr('الحالة الحالية'),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                if (remaining > Duration.zero)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.success.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      tr('الجلسة: {p0}:{p1}', {'p0': remaining.inMinutes, 'p1': (remaining.inSeconds % 60).toString().padLeft(2, '0')}),
                      style: const TextStyle(
                          fontSize: FontScale.micro, color: AppColors.success),
                    ),
                  ),
              ],
            ),
            const Divider(),
            _row(context, tr('ملف النشاط'),
                BusinessProfileCatalog.metaFor(snapshot.profile).arabicName),
            _row(context, tr('نمط التشغيل'), _modeLabel(snapshot.mode)),
            _row(context, 'Config Hash', hash.substring(0, 12)),
            _row(context, tr('وقت اللقطة'), _hhmm(snapshot.capturedAt)),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Text(label,
                style: TextStyle(fontSize: FontScale.caption, color: context.picposMuted)),
            const Spacer(),
            Text(value, style: const TextStyle(fontSize: FontScale.caption, fontWeight: FontWeight.w600)),
          ],
        ),
      );

  String _modeLabel(DeploymentMode m) {
    switch (m) {
      case DeploymentMode.standalone: return tr('مستقل (Standalone)');
      case DeploymentMode.server:     return tr('سيرفر (Server)');
      case DeploymentMode.client:     return tr('عميل (Client)');
      case DeploymentMode.mirror:     return tr('مرآة (Mirror)');
    }
  }
}

// ─── Change profile ─────────────────────────────────────────────────────

class _ChangeProfileSection extends ConsumerStatefulWidget {
  final RuntimeConfigSnapshot snapshot;
  const _ChangeProfileSection({required this.snapshot});

  @override
  ConsumerState<_ChangeProfileSection> createState() =>
      _ChangeProfileSectionState();
}

class _ChangeProfileSectionState
    extends ConsumerState<_ChangeProfileSection> {
  late BusinessProfile _selected = widget.snapshot.profile;

  Future<void> _apply() async {
    if (_selected == widget.snapshot.profile) return;
    try {
      await ref.read(configServiceProvider).changeProfile(_selected);
      if (!mounted) return;
      AppToast.show(
        context,
        tr('تم تغيير ملف النشاط إلى {p0}', {'p0': BusinessProfileCatalog.metaFor(_selected).arabicName}),
        type: ToastType.success,
      );
    } catch (e) {
      if (mounted) {
        AppToast.show(context, '$e', type: ToastType.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
             _SectionHeader(
              icon: PhosphorIconsBold.briefcase,
              label: tr('تغيير ملف النشاط'),
            ),
            const SizedBox(height: 8),
             Text(
              tr('يبدّل قائمة الشاشات والـ feature flags بالكامل. أى overrides يدوية تظل سارية فوق الـ defaults الجديدة.'),
              style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<BusinessProfile>(
              initialValue: _selected,
              decoration:  InputDecoration(
                labelText: tr('ملف النشاط الجديد'),
                prefixIcon: const Icon(PhosphorIconsBold.briefcase),
                border: const OutlineInputBorder(),
              ),
              items: BusinessProfileCatalog.all()
                  .map((m) => DropdownMenuItem(
                        value: m.profile,
                        child: Text(m.arabicName),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _selected = v ?? _selected),
            ),
            const SizedBox(height: 8),
            Text(
              BusinessProfileCatalog.metaFor(_selected).arabicDescription,
              style: TextStyle(
                fontSize: FontScale.micro,
                color: context.picposMuted,
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: ElevatedButton.icon(
                onPressed: _selected == widget.snapshot.profile
                    ? null
                    : _apply,
                icon: const Icon(PhosphorIconsBold.check),
                label:  Text(tr('تطبيق')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Change mode ────────────────────────────────────────────────────────

class _ChangeModeSection extends ConsumerStatefulWidget {
  final RuntimeConfigSnapshot snapshot;
  const _ChangeModeSection({required this.snapshot});

  @override
  ConsumerState<_ChangeModeSection> createState() =>
      _ChangeModeSectionState();
}

class _ChangeModeSectionState extends ConsumerState<_ChangeModeSection> {
  late DeploymentMode _selected = widget.snapshot.mode;

  /// A1: developer tools no longer switch the mode in place. The single path is
  /// "re-provision this device" (forget the mode and the pairing; the first-run
  /// setup returns after a restart), so the choice made there is the choice that
  /// is committed.
  Future<void> _apply() async {
    if (_selected == widget.snapshot.mode) return;
    if (!await confirmReprovision(context)) {
      if (mounted) setState(() => _selected = widget.snapshot.mode);
      return;
    }
    await ref.read(provisioningActionsProvider).reprovision();
    if (!mounted) return;
    AppToast.show(
      context,
      tr('تمت إعادة التوفير. أعد تشغيل البرنامج لبدء الإعداد من جديد.'),
      type: ToastType.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
             _SectionHeader(
              icon: PhosphorIconsBold.network,
              label: tr('تغيير نمط التشغيل'),
            ),
            const SizedBox(height: 12),
            SegmentedButton<DeploymentMode>(
              segments:  [
                ButtonSegment(
                  value: DeploymentMode.standalone,
                  label: Text(tr('مستقل')),
                  icon: const Icon(PhosphorIconsBold.desktop, size: IconScale.small),
                ),
                ButtonSegment(
                  value: DeploymentMode.server,
                  label: Text(tr('سيرفر')),
                  icon: const Icon(PhosphorIconsBold.hardDrives, size: IconScale.small),
                ),
                ButtonSegment(
                  value: DeploymentMode.client,
                  label: Text(tr('عميل')),
                  icon: const Icon(PhosphorIconsBold.deviceMobile, size: IconScale.small),
                ),
                if (widget.snapshot.mode == DeploymentMode.mirror)
                  ButtonSegment(
                    value: DeploymentMode.mirror,
                    label: Text(tr('مرآة')),
                    icon: const Icon(PhosphorIconsBold.copy, size: IconScale.small),
                  ),
              ],
              selected: {_selected},
              onSelectionChanged: (s) =>
                  setState(() => _selected = s.first),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: ElevatedButton.icon(
                onPressed: _selected == widget.snapshot.mode ? null : _apply,
                icon: const Icon(PhosphorIconsBold.check),
                label:  Text(tr('تطبيق')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Feature overrides ──────────────────────────────────────────────────

class _FeatureOverridesSection extends ConsumerWidget {
  const _FeatureOverridesSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final policy = ref.watch(featureFlagsProvider);
    final overrides = ref.watch(featureOverridesProvider);
    // Group keys by module, hide cores (cannot be disabled).
    final byModule = <String, List<FeatureKey>>{};
    for (final k in FeatureKey.values) {
      if (k.isCore) continue;
      if (isFeatureKeyHiddenByBookingsRetirement(k)) continue;
      byModule.putIfAbsent(k.module, () => []).add(k);
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
             _SectionHeader(
              icon: PhosphorIconsBold.toggleRight,
              label: tr('تخصيص الميزات'),
            ),
            const SizedBox(height: 8),
             Text(
              tr('كل ميزة لها قيمة افتراضية من ملف النشاط. أى توجيه يدوى هنا يحلّ محل الافتراضى. الميزات الأساسية (محاسبة / مخزون / مبيعات / خزينة) محمية ولا تظهر هنا.'),
              style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted),
            ),
            const SizedBox(height: 12),
            for (final entry in byModule.entries) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  _moduleLabel(entry.key),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: FontScale.caption,
                  ),
                ),
              ),
              for (final key in entry.value)
                _FeatureRow(
                  fk: key,
                  enabled: policy.flag(key),
                  hasOverride: overrides.containsKey(key),
                ),
              const Divider(),
            ],
          ],
        ),
      ),
    );
  }

  String _moduleLabel(String module) {
    switch (module) {
      case 'pos':         return tr('البيع السريع');
      case 'restaurant':  return tr('المطعم');
      case 'enterprise':  return tr('المؤسسة');
      default:            return module;
    }
  }
}

class _FeatureRow extends ConsumerWidget {
  final FeatureKey fk;
  final bool enabled;
  final bool hasOverride;
  const _FeatureRow({
    required this.fk,
    required this.enabled,
    required this.hasOverride,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fk.name,
                  style: const TextStyle(fontSize: FontScale.caption, fontWeight: FontWeight.w500),
                ),
                Text(
                  fk.settingKey,
                  style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted),
                ),
              ],
            ),
          ),
          if (hasOverride)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: IconButton(
                tooltip: tr('إزالة التوجيه (الرجوع للافتراضى)'),
                icon: const Icon(PhosphorIconsBold.arrowCounterClockwise, size: IconScale.small),
                onPressed: () {
                  ref.read(configServiceProvider).clearOverride(fk);
                },
              ),
            ),
          Switch(
            value: enabled,
            onChanged: (v) {
              ref.read(configServiceProvider).setOverride(fk, v);
            },
          ),
        ],
      ),
    );
  }
}

// ─── Change developer password ──────────────────────────────────────────

class _ChangeDeveloperPasswordSection extends ConsumerStatefulWidget {
  const _ChangeDeveloperPasswordSection();

  @override
  ConsumerState<_ChangeDeveloperPasswordSection> createState() =>
      _ChangeDeveloperPasswordSectionState();
}

class _ChangeDeveloperPasswordSectionState
    extends ConsumerState<_ChangeDeveloperPasswordSection> {
  final _newCtl = TextEditingController();
  final _confirmCtl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _newCtl.dispose();
    _confirmCtl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final pwd = _newCtl.text.trim();
    final cnf = _confirmCtl.text.trim();
    if (pwd.length < 4 || pwd != cnf) {
      AppToast.show(
        context,
        pwd.length < 4
            ? tr('يجب أن لا تقل كلمة المرور عن 4 أحرف')
            : tr('تأكيد كلمة المرور غير مطابق'),
        type: ToastType.error,
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(developerAuthServiceProvider).setPassword(pwd);
      if (!mounted) return;
      _newCtl.clear();
      _confirmCtl.clear();
      AppToast.show(context, tr('تم تغيير كلمة مرور المطوّر'), type: ToastType.success);
      // Extend the active session — saves the user from re-entering the
      // (just-changed) password again.
      ref.read(developerSessionProvider.notifier).extend();
    } catch (e) {
      if (mounted) {
        AppToast.show(context, tr('فشل التغيير: {e}', {'e': e}), type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
             _SectionHeader(
              icon: PhosphorIconsBold.key,
              label: tr('تغيير كلمة مرور المطوّر'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _newCtl,
              obscureText: true,
              decoration:  InputDecoration(
                labelText: tr('كلمة مرور جديدة'),
                prefixIcon: const Icon(PhosphorIconsBold.lock),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _confirmCtl,
              obscureText: true,
              decoration:  InputDecoration(
                labelText: tr('تأكيد كلمة المرور'),
                prefixIcon: const Icon(PhosphorIconsBold.lockKey),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: ElevatedButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(PhosphorIconsBold.floppyDisk),
                label:  Text(tr('حفظ')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Reset wizard ───────────────────────────────────────────────────────

class _ResetWizardSection extends ConsumerWidget {
  const _ResetWizardSection();

  Future<void> _reset(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title:  Text(tr('إعادة ضبط الإعداد')),
        content:  Text(
          tr('سيتم تشغيل الـ wizard من جديد عند بدء التطبيق التالى. البيانات (مبيعات / مشتريات / عملاء…) لا تُحذف. هل تريد المتابعة؟'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child:  Text(tr('إلغاء')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            onPressed: () => Navigator.pop(ctx, true),
            child:  Text(tr('إعادة ضبط')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(configServiceProvider).resetWizard();
      if (!context.mounted) return;
      AppToast.show(
        context,
        tr('تم إعادة الضبط — أعد تشغيل التطبيق'),
        type: ToastType.warning,
      );
    } catch (e) {
      if (context.mounted) {
        AppToast.show(context, '$e', type: ToastType.error);
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      color: AppColors.error.withValues(alpha: 0.04),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
             _SectionHeader(
              icon: PhosphorIconsBold.arrowsCounterClockwise,
              label: tr('منطقة الخطر — إعادة ضبط'),
              color: AppColors.error,
            ),
            const SizedBox(height: 8),
             Text(
              tr('يعيد تشغيل الـ setup wizard. البيانات تظل سليمة لكن إعدادات التشغيل (الملف، النمط، الميزات) ستُسأل من جديد.'),
              style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.error,
                  side: const BorderSide(color: AppColors.error),
                ),
                onPressed: () => _reset(context, ref),
                icon: const Icon(PhosphorIconsBold.arrowsCounterClockwise),
                label:  Text(tr('إعادة ضبط الإعداد')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════
// Section header helper
// ═════════════════════════════════════════════════════════════════════════

class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;
  const _SectionHeader({
    required this.icon,
    required this.label,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.primary;
    return Row(
      children: [
        Icon(icon, color: c, size: IconScale.medium),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: FontScale.body,
            color: c,
          ),
        ),
      ],
    );
  }
}
