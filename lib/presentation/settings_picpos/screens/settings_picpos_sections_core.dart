part of 'settings_picpos_screen.dart';

extension _SettingsPicposCoreSections on _SettingsPicposScreenState {
  _SettingsSection _buildSystemSection(BuildContext context, ThemeMode themeMode, FeaturePolicy features, BusinessProfile profile) => 
      _SettingsSection(
        id: 'system',
        title: tr('النظام والمظهر'),
        icon: PhosphorIconsBold.slidersHorizontal,
        group: tr('التشغيل'),
        desc: tr('الشركة · العملة · المظهر'),
        keywords: tr('شركة صناعة عملة مظهر ثيم داكن نهاري شاشة رئيسية قاعدة بيانات صيانة مزامنة شيكات فروع سيرفر شبكة لمس كيبورد'),
        children: () => [
          // ═══ 1. النظام والمظهر — على بلوكات التصميم ═══
          SettingsBlockGrid(
            blocks: [
              SettingsBlockSpan(
                span: 12,
                child: SettingsBlock(
                  title: tr('مظهر البرنامج'),
                  subtitle: tr('يُطبَّق على كل الشاشات وشاشة العميل'),
                  child: SettingsChoiceBlock<ThemeMode>(
                    selected: themeMode,
                    onSelect: (m) =>
                        ref.read(themeModeProvider.notifier).setMode(m),
                    options:  [
                      SettingsChoiceOption(
                        value: ThemeMode.light,
                        label: tr('فاتح'),
                        sub: tr('الأنسب للإضاءة القوية والطباعة من الشاشة'),
                      ),
                      SettingsChoiceOption(
                        value: ThemeMode.dark,
                        label: tr('غامق'),
                        sub: tr('مريح للكاشير في الورديات الليلية'),
                      ),
                      SettingsChoiceOption(
                        value: ThemeMode.system,
                        label: tr('تلقائي'),
                        sub: tr('يتبع مظهر ويندوز'),
                      ),
                    ],
                  ),
                ),
              ),
              SettingsBlockSpan(
                span: 7,
                child: SettingsBlock(
                  title: tr('هوية الشركة والتشغيل'),
                  subtitle: tr('تظهر في الفواتير والتقارير المطبوعة'),
                  tint: AppColors.info,
                  child: SettingsRowsBody(
                    children: [
                      // ⚠️ الحُرّاسُ باقون: `settingsCompany` هنا و
                      //    `systemDatabase` في مربّع قاعدة البيانات أسفل.
                      PermissionGuard(
                        permission: PermissionCodes.settingsCompany,
                        fallback: const SizedBox.shrink(),
                        child: SettingsValueRow(
                          first: true,
                          icon: PhosphorIconsBold.buildings,
                          title: tr('معلومات الشركة'),
                          sub: tr('الاسم، السجل التجاري، الرقم الضريبي، الشعار'),
                          onTap: () => showCompanyInfoDialog(context, picpos: true),
                        ),
                      ),
                      // الودجتاتُ القائمةُ نفسُها — بُدِّل رسمُها إلى صفِّ
                      // بلوك، ومنتقياتُها ومعالجةُ القفل فيها كما هي.
                      const _IndustryModeToggle(),
                      const _CurrencySelector(),
                       const UserLanguageSelector(),
                    ],
                  ),
                ),
              ),
               SettingsBlockSpan(
                span: 5,
                child: SettingsBlock(
                  title: tr('سلوك التشغيل'),
                  subtitle: tr('خيارات تسري على هذا الجهاز فقط'),
                  tint: AppColors.warning,
                  child: const SettingsRowsBody(
                    children: [
                      // ⚠️ مفتاحٌ واحدٌ لا ثلاثة: التصميمُ يعرض معه
                      //    «المزامنة الإجبارية» و«بدء تلقائي مع ويندوز»،
                      //    والأولى في التطبيق **زرُّ إجراءٍ** لا مفتاحاً
                      //    (‏لوحةُ المزامنة أسفل)، والثانيةُ لا وجودَ لها
                      //    أصلاً. ومفتاحٌ لا يبدّل شيئاً أسوأُ من غيابه.
                      _TouchModeSwitchRow(),
                    ],
                  ),
                ),
              ),
              // LITE-2b: «ملزم بالفوترة الإلكترونية؟» — توثيقٌ فقط، قرب
              // «معلومات الشركة»، ومحروسٌ بنفس صلاحيتها (لايت والكاملة).
              SettingsBlockSpan(
                span: 12,
                child: PermissionGuard(
                  permission: PermissionCodes.settingsCompany,
                  fallback: const SizedBox.shrink(),
                  child: SettingsBlock(
                    title: tr('ملزم بالفوترة الإلكترونية؟'),
                    subtitle: tr('توثيق فقط — لا يفعّل الإرسال'),
                    tint: AppColors.info,
                    child: const EInvoiceObligationCard(),
                  ),
                ),
              ),
               SettingsBlockSpan(
                span: 12,
                child: SettingsBlock(
                  title: tr('الشاشات المتقدمة'),
                  subtitle: tr('قاعدة البيانات، الربط، وأدوات الصيانة'),
                  tint: context.picposMuted,
                  child: _AdvancedTiles(onOpenConnections: () => setState(() => _selectedSectionId = linkedDevicesSectionId)),
                ),
              ),
              // ⚠️ لوحةُ الدفع اليدويِّ بلوكٌ لا مربّع: لها حالةُ تشغيلٍ
              //    وزرٌّ يخمُد أثناء العمل، ولا تُختصر في سطرِ حالة.
               SettingsBlockSpan(
                span: 12,
                child: SettingsBlock(
                  title: tr('مزامنة يدويّة'),
                  subtitle: tr('دفعُ التغييرات إلى السيرفر عند الحاجة'),
                  tint: AppColors.info,
                  child: const _ForceSyncPanel(),
                ),
              ),
            ],
          ),
        ],
      )
;

  _SettingsSection _buildDevicesSection(BuildContext context, ThemeMode themeMode, FeaturePolicy features, BusinessProfile profile) => 
      _SettingsSection(
        id: 'devices',
        title: tr('الأجهزة والطباعة'),
        icon: PhosphorIconsBold.printer,
        group: tr('التشغيل'),
        desc: tr('طابعات · نقاط بيع · قوالب'),
        keywords: tr('طابعة باركود ماسح ميزان حراري قوالب فواتير نقاط بيع بصمة تصميم'),
        children: () => [
          // ═══ 2. الأجهزة والطباعة — شبكةُ بلوكاتِ التصميم ═══
          SettingsBlockGrid(
            blocks: [
               SettingsBlockSpan(
                span: 12,
                child: SettingsBlock(
                  title: tr('إدارة الأجهزة'),
                  subtitle: tr('كل جهاز طرفي مربوط بالنظام'),
                  child: const _DeviceTiles(),
                ),
              ),
               SettingsBlockSpan(
                span: 12,
                child: SettingsBlock(
                  title: tr('باركود الميزان'),
                  subtitle: tr('بادئةُ الملصق وتوزيعُ خاناته'),
                  tint: context.picposMuted,
                  child: const _ScaleBarcodeSettings(),
                ),
              ),
              if (features.hrEnabled)
                 SettingsBlockSpan(
                  span: 12,
                  child: SettingsBlock(
                    title: tr('جهاز البصمة'),
                    subtitle: tr('ربطُ الحضور والانصراف'),
                    tint: AppColors.info,
                    child: const FingerprintSettingsWidget(),
                  ),
                ),
            ],
          ),
        ],
      )
;

  _SettingsSection _buildPosSection(BuildContext context, ThemeMode themeMode, FeaturePolicy features, BusinessProfile profile) => 
      _SettingsSection(
        id: 'pos',
        title: tr('البيع السريع'),
        icon: PhosphorIconsBold.shoppingCart,
        group: tr('التشغيل'),
        desc: tr('الكاشير · الدفع · الخصم'),
        keywords: tr('تراكم أصناف ميزان وزن سلة أزرار تصنيفات شبكة منتجات إيصال طباعة تلقائية بيع بالسالب خصم ضريبة درج مصروفات وردية مخزن افتراضي بادئة ترقيم طرق الدفع نقدي بطاقة تحويل آجل متعدد'),
        children: () => [
          // ═══ 3. البيع السريع — شبكةُ بلوكاتِ التصميم ═══
          //
          // ⚠️ الحارسُ `buildPosSettingsTileGuarded` يبقى كما هو: هو نفسُه
          //    ودجتٌ يحمل فحصَ الصلاحية، فيُوضَع جسماً للبلوك لا يُفكَّك.
          SettingsBlockGrid(
            blocks: [
              SettingsBlockSpan(
                span: 12,
                child: SettingsBlock(
                  title: tr('إعدادات البيع السريع'),
                  subtitle: tr('سلوكُ شاشة الكاشير وحدودُ الخصم'),
                  child: buildPosSettingsTileGuarded(
                    onOpen: () => showPosSettingsDialog(context, picpos: true),
                  ),
                ),
              ),
              // §٤ — شاشةُ السياسة بجوار ديالوج العرض.
              //
              // ⚠️ **بلوكان لا واحد عن قصد.** البلوكُ أعلاه يفتح ديالوجاً
              // يضبط **ما يُعرَض** (مقاساتٌ وأعمدةٌ وأيقونات)، وهذا يفتح
              // شاشةً تضبط **ما يحدث** (‏البيعُ بالسالب · سقفُ الخصم · من
              // يصادق على الإغلاق). ودمجُهما كان يخلط قرارَ مظهرٍ بقرارٍ
              // محاسبيّ في نافذةٍ واحدة.
              SettingsBlockSpan(
                span: 12,
                child: SettingsBlock(
                  title: tr('سياسة البيع السريع'),
                  subtitle: tr('ما يحدث بين المسح والإغلاق — بخمس خطوات'),
                  tint: AppColors.info,
                  child: buildQuickSalePolicyTileGuarded(
                    onOpen: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const QuickSalePolicyScreenPicpos(),
                      ),
                    ),
                  ),
                ),
              ),
              // POS-1: إظهار كمية بطاقة الصنف حسب التصنيف.
              SettingsBlockSpan(
                span: 12,
                child: SettingsBlock(
                  title: tr('كمية الصنف على البطاقة حسب التصنيف'),
                  subtitle: tr('ما يراه الكاشير من أرصدة'),
                  child: const CategoryStockVisibilityCard(),
                ),
              ),
               SettingsBlockSpan(
                span: 7,
                child: SettingsBlock(
                  title: tr('طرق الدفع الظاهرة'),
                  subtitle: tr('ما يراه الكاشير في لوحة الدفع'),
                  tint: AppColors.success,
                  child: const _PaymentMethodsSettingsCard(),
                ),
              ),
               SettingsBlockSpan(
                span: 5,
                child: SettingsBlock(
                  title: tr('إغلاق الوردية'),
                  subtitle: tr('الإغلاقُ السريع بلا جرد'),
                  tint: AppColors.warning,
                  child: const _QuickCloseSettingTile(),
                ),
              ),
              // ربطُ النقديّ بعميل نقدي (مفتاحُ طوارئ؛ مشغَّلٌ افتراضياً) — يختفي لغير المدير.
              SettingsBlockSpan(
                span: 12,
                child: SettingsBlock(
                  title: tr('ربط البيع النقدي بعميل نقدي'),
                  subtitle: tr('مفتاح طوارئ للرجوع — للمدير على الجهاز الرئيسي'),
                  tint: AppColors.warning,
                  child: const WalkInCashLinkCard(),
                ),
              ),
              // LITE-2b ف-6: تذكرةُ المطبخ من البيع السريع — مطعم/كافيه فقط.
              if (industryImpliesTables(ref.watch(industryModeProvider).name))
                SettingsBlockSpan(
                  span: 12,
                  child: SettingsBlock(
                    title: tr('طريقة الخدمة'),
                    subtitle: tr('مطعم/كافيه'),
                    tint: AppColors.success,
                    child: const TablelessServiceCard(),
                  ),
                ),
              if (industryImpliesTables(ref.watch(industryModeProvider).name))
                SettingsBlockSpan(
                  span: 12,
                  child: SettingsBlock(
                    title: tr('طباعة تذكرة المطبخ من البيع السريع'),
                    subtitle: tr('مطعم/كافيه — تُطبع مرة واحدة لكل بيعة'),
                    tint: AppColors.success,
                    child: const QuickSaleKitchenPrintCard(),
                  ),
                ),
            ],
          ),
        ],
      )
;

}
