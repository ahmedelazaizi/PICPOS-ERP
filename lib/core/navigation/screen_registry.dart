import '../config/business_profile.dart';
import '../config/feature_policy.dart';
import 'screen_id.dart';

/// Central place for profile → screen visibility mapping.
class ScreenRegistry {
  static const List<ScreenId> restaurant = [
    ScreenId.dashboard,
    ScreenId.pos,
    ScreenId.tables,
    // مصمّمُ القاعة — حيث كانت الطاولاتُ كان مصمّمُها: الخريطةُ لا
    // تُرسَم مرّةً ثمّ تُنسى — تُنقَل الطاولاتُ ويُضاف قسمٌ.
    ScreenId.floorPlanDesigner,
    ScreenId.products,
    ScreenId.categories,
    ScreenId.parties,
    ScreenId.inventory,
    ScreenId.purchases,
    ScreenId.treasury,
    ScreenId.reports,
    ScreenId.settings,
    ScreenId.kitchen,
    ScreenId.analytics,
    ScreenId.salesInvoices,
    ScreenId.activityLog,
    ScreenId.eInvoice,
    ScreenId.inventoryBonds,
    ScreenId.stockTransfer,
    ScreenId.fieldAudit,
    ScreenId.users,
    ScreenId.rolesAndPermissions,
    ScreenId.auditTrail,
    ScreenId.shiftClose,
    ScreenId.taxReports,
    ScreenId.salesReturns,
    ScreenId.purchaseReturns,
    // شاشةُ حسم القوالب: **كلُّ** نطاقٍ يطبع، وهي الموضعُ الوحيدُ الذي يقول
    // أيُّ قالبٍ يخرج مع أيِّ مستند. وحصرُها في نطاقٍ يترك البقيّةَ بلا
    // جوابٍ لسؤالٍ يقع فيها جميعاً.
    ScreenId.templateResolution,
    ScreenId.manufacturing,
  ];

  static const List<ScreenId> cafe = restaurant;

  static const List<ScreenId> supermarket = [
    ScreenId.dashboard,
    ScreenId.pos,
    ScreenId.offers,
    ScreenId.products,
    ScreenId.categories,
    ScreenId.parties,
    ScreenId.inventory,
    ScreenId.purchases,
    ScreenId.treasury,
    ScreenId.reports,
    ScreenId.settings,
    ScreenId.analytics,
    ScreenId.salesInvoices,
    ScreenId.activityLog,
    // NOTE: eInvoice intentionally excluded from the base supermarket flavor.
    // Pro/Plus retain it. Do not re-add without product-owner approval.
    ScreenId.inventoryBonds,
    ScreenId.stockTransfer,
    ScreenId.scalePlu,
    ScreenId.fieldAudit,
    ScreenId.users,
    ScreenId.rolesAndPermissions,
    ScreenId.auditTrail,
    ScreenId.shiftClose,
    ScreenId.taxReports,
    ScreenId.fiscalYear,
    ScreenId.salesReturns,
    ScreenId.purchaseReturns,
    // شاشةُ حسم القوالب: **كلُّ** نطاقٍ يطبع، وهي الموضعُ الوحيدُ الذي يقول
    // أيُّ قالبٍ يخرج مع أيِّ مستند. وحصرُها في نطاقٍ يترك البقيّةَ بلا
    // جوابٍ لسؤالٍ يقع فيها جميعاً.
    ScreenId.templateResolution,
    ScreenId.manufacturing,
  ];

  /// Supermarket + HR module (no tables/kitchen)
  static const List<ScreenId> supermarketPro = [
    ScreenId.dashboard,
    ScreenId.pos,
    ScreenId.offers,
    ScreenId.products,
    ScreenId.categories,
    ScreenId.parties,
    ScreenId.inventory,
    ScreenId.purchases,
    ScreenId.treasury,
    ScreenId.reports,
    ScreenId.settings,
    ScreenId.analytics,
    ScreenId.hr,
    ScreenId.salesInvoices,
    ScreenId.activityLog,
    ScreenId.eInvoice,
    ScreenId.inventoryBonds,
    ScreenId.loyalty,
    ScreenId.stockTransfer,
    ScreenId.scalePlu,
    ScreenId.fieldAudit,
    ScreenId.users,
    ScreenId.rolesAndPermissions,
    ScreenId.auditTrail,
    ScreenId.shiftClose,
    ScreenId.taxReports,
    ScreenId.fiscalYear,
    ScreenId.salesReturns,
    ScreenId.purchaseReturns,
    // شاشةُ حسم القوالب: **كلُّ** نطاقٍ يطبع، وهي الموضعُ الوحيدُ الذي يقول
    // أيُّ قالبٍ يخرج مع أيِّ مستند. وحصرُها في نطاقٍ يترك البقيّةَ بلا
    // جوابٍ لسؤالٍ يقع فيها جميعاً.
    ScreenId.templateResolution,
    ScreenId.manufacturing,
  ];

  /// Supermarket + Restaurant features (tables, kitchen, delivery) + HR
  static const List<ScreenId> supermarketPlus = [
    ScreenId.dashboard,
    ScreenId.pos,
    ScreenId.offers,
    ScreenId.tables,
    // مصمّمُ القاعة — حيث كانت الطاولاتُ كان مصمّمُها: الخريطةُ لا
    // تُرسَم مرّةً ثمّ تُنسى — تُنقَل الطاولاتُ ويُضاف قسمٌ.
    ScreenId.floorPlanDesigner,
    ScreenId.products,
    ScreenId.categories,
    ScreenId.parties,
    ScreenId.inventory,
    ScreenId.purchases,
    ScreenId.treasury,
    ScreenId.reports,
    ScreenId.settings,
    ScreenId.kitchen,
    ScreenId.analytics,
    ScreenId.hr,
    ScreenId.salesInvoices,
    ScreenId.activityLog,
    ScreenId.eInvoice,
    ScreenId.inventoryBonds,
    ScreenId.loyalty,
    ScreenId.stockTransfer,
    ScreenId.scalePlu,
    ScreenId.fieldAudit,
    ScreenId.users,
    ScreenId.rolesAndPermissions,
    ScreenId.auditTrail,
    ScreenId.shiftClose,
    ScreenId.taxReports,
    ScreenId.fiscalYear,
    ScreenId.salesReturns,
    ScreenId.purchaseReturns,
    // شاشةُ حسم القوالب: **كلُّ** نطاقٍ يطبع، وهي الموضعُ الوحيدُ الذي يقول
    // أيُّ قالبٍ يخرج مع أيِّ مستند. وحصرُها في نطاقٍ يترك البقيّةَ بلا
    // جوابٍ لسؤالٍ يقع فيها جميعاً.
    ScreenId.templateResolution,
    ScreenId.manufacturing,
  ];

  static const List<ScreenId> commercial = [
    ScreenId.dashboard,
    ScreenId.salesInvoices,
    ScreenId.products,
    ScreenId.categories,
    ScreenId.parties,
    ScreenId.inventory,
    ScreenId.purchases,
    ScreenId.treasury,
    ScreenId.reports,
    ScreenId.settings,
    ScreenId.branches,
    ScreenId.regions,
    ScreenId.analytics,
    ScreenId.hr,
    ScreenId.activityLog,
    ScreenId.eInvoice,
    ScreenId.inventoryBonds,
    ScreenId.stockTransfer,
    ScreenId.scalePlu,
    ScreenId.distribution,
    ScreenId.manufacturing,
    ScreenId.fieldAudit,
    ScreenId.users,
    ScreenId.rolesAndPermissions,
    ScreenId.auditTrail,
    ScreenId.pricingRules,
    ScreenId.shiftClose,
    ScreenId.taxReports,
    ScreenId.salesReturns,
    ScreenId.purchaseReturns,
    // شاشةُ حسم القوالب: **كلُّ** نطاقٍ يطبع، وهي الموضعُ الوحيدُ الذي يقول
    // أيُّ قالبٍ يخرج مع أيِّ مستند. وحصرُها في نطاقٍ يترك البقيّةَ بلا
    // جوابٍ لسؤالٍ يقع فيها جميعاً.
    ScreenId.templateResolution,
  ];

  static const List<ScreenId> unified = [
    ScreenId.dashboard,
    ScreenId.pos,
    ScreenId.offers,
    ScreenId.tables,
    // مصمّمُ القاعة — حيث كانت الطاولاتُ كان مصمّمُها: الخريطةُ لا
    // تُرسَم مرّةً ثمّ تُنسى — تُنقَل الطاولاتُ ويُضاف قسمٌ.
    ScreenId.floorPlanDesigner,
    ScreenId.products,
    ScreenId.categories,
    ScreenId.parties,
    ScreenId.inventory,
    ScreenId.purchases,
    ScreenId.treasury,
    ScreenId.reports,
    ScreenId.settings,
    ScreenId.branches,
    ScreenId.regions,
    ScreenId.kitchen,
    ScreenId.analytics,
    ScreenId.hr,
    ScreenId.salesInvoices,
    ScreenId.activityLog,
    ScreenId.eInvoice,
    ScreenId.inventoryBonds,
    ScreenId.loyalty,
    ScreenId.stockTransfer,
    ScreenId.scalePlu,
    ScreenId.distribution,
    ScreenId.manufacturing,
    ScreenId.operationalExpenses,
    ScreenId.chartOfAccounts,
    ScreenId.fiscalYear,
    ScreenId.stockMovements,
    ScreenId.purchaseOrders,
    ScreenId.accountMapping,
    ScreenId.journalEntries,
    ScreenId.costCenters,
    ScreenId.commercialPapers,
    ScreenId.fixedAssets,
    // ⚠️ **نطاقُهما نطاقُ [ScreenId.fixedAssets] بالضبط** — وهو `unified`
    //    وحدَه. وهما تفصيلان فيها خرجا إلى مدخلَين، فنطاقٌ أوسعُ كان يُظهر
    //    «فئات الأصول» في ملفٍّ لا شاشةَ أصولٍ فيه: مدخلٌ يُنشئ فئةً لا
    //    يستعملها أحد. والحلقةُ ترشّح بالنطاق **قبل** الصلاحية، فالنقصانُ
    //    يُسقطهما حتى عن مدير النظام.
    ScreenId.assetCategories,
    ScreenId.assetLocations,
    // «سند قيد» — نطاقُ أختِها `journalEntries` بالضبط: `unified` وحدَه.
    ScreenId.journalVoucher,
    // سندا القبض والصرف — نطاقُ `commercialPapers` و`treasury` معاً.
    ScreenId.receiptVoucher,
    ScreenId.paymentVoucher,
    // دفترُ الشيكات — نفسُ نطاقِ سندِ الصرف الذي يسحب منه.
    ScreenId.chequeBooks,
    // المشتريات الخارجيّة — نطاقُ `purchaseOrders` بالضبط: `unified`
    // وحدَه. الاستيرادُ مستندٌ مؤسّسيٌّ لا يقع في مطعمٍ ولا سوبرماركت.
    ScreenId.importPurchases,
    ScreenId.generalLedger,
    ScreenId.bankReconciliation,
    ScreenId.salesOrders,
    ScreenId.stockRequisitions,
    ScreenId.branchPerformance,
    ScreenId.helpCenter,
    ScreenId.landedCost,
    ScreenId.cycleCounting,
    ScreenId.reportBuilder,
    ScreenId.salesReturns,
    ScreenId.purchaseReturns,
    // ⚠️ **كانت ساقطةً من `unified` وحدَها** — بلاغُ المالك 2026-08-22:
    // «شاشةُ إغلاق الوردية لا تظهر في القائمة الجانبية».
    //
    // والسجلُّ أثبته بلا تخمين: `allowedIndices=[0…45, 60]` — الرقمُ **٦٠**
    // (`regions`) حاضرٌ و**٥٦** (`shiftClose`) غائب. وهما جارَان في هذه
    // القائمة بالضبط.
    //
    // وحضورُها في الستّ الأخرى (`restaurant` · `supermarket` · `…Pro` ·
    // `…Plus` · `commercial` · `lite`) يُثبت أن الغيابَ سهوٌ لا سياسة —
    // و`unified` **أوسعُ** النطاقات، فلا يُعقل أن تنقصها شاشةٌ تحملها
    // `lite`. وإغلاقُ الورديّة وظيفةُ نقطةِ بيعٍ جوهريّة، لا زينة.
    //
    // ولا يكفي وجودُها في `screenPermissionMap`: الحلقةُ في
    // `userAllowedScreensProvider` تُرشِّح بـ`flavorAllowedScreenIds` **قبل**
    // فحصِ الصلاحية، فما ليس في نطاق الملفّ يسقط حتى مع تجاوزِ مدير النظام.
    ScreenId.shiftClose,
    // ⚠️ في `unified` وحدَها كأخواتها المحاسبيّة (‏دليلُ الحسابات ودفترُ
    //    الأستاذ ومراكزُ التكلفة كلُّها هنا فقط). والملفّاتُ الأصغر لا
    //    تحمل الدورةَ المحاسبيّة أصلاً.
    ScreenId.financialStatements,
    // ميزانُ المراجعة وقوالبُ القيود — خرجتا من حاوية «الحسابات» شاشتين
    // مستقلّتين (أمرُ المالك 2026-09-20)، ونطاقُهما نطاقُ أخواتِهما
    // المحاسبيّات: `unified` وحدَها.
    ScreenId.trialBalance,
    ScreenId.journalTemplates,
    // شاشةُ حسم القوالب: **كلُّ** نطاقٍ يطبع، وهي الموضعُ الوحيدُ الذي يقول
    // أيُّ قالبٍ يخرج مع أيِّ مستند. وحصرُها في نطاقٍ يترك البقيّةَ بلا
    // جوابٍ لسؤالٍ يقع فيها جميعاً.
    ScreenId.templateResolution,
  ];

  /// أصغر نطاق نشحنه: نقطة بيع + مخازن + صناديق + تقارير.
  ///
  /// ١٩ شاشة مقابل ٢٧ لأصغر بروفايل قبله (`supermarket`) — فمفيش قايمة
  /// قريبة كانت تتنسخ.
  ///
  /// قرارات الاستبعاد اللي محتاجة تفسير:
  /// - **المشتريات داخلة** رغم إن اسم النطاق مش ذاكرها: بدونها المخزون
  ///   يزيد بسند إدخال يدوي بس، والمورد ملوش رصيد. محل بيع لازم يشتري.
  ///   أوامر الشراء والتكاليف المحملة برّه — دول تدفّق جملة.
  /// - **العملاء والموردين داخلة** لأن تصميم POS فيه «العميل» و«رصيد
  ///   العميل»؛ بدونها الحقلين ميّتين.
  /// - **المستخدمين داخلة** لأن الدخول للنظام نفسه محتاجها.
  /// - **التحليلات برّه** — `reports` بتغطي احتياج التجزئة.
  /// - كل شاشات المحاسبة الموسّعة (دليل الحسابات، اليومية، الأستاذ، مراكز
  ///   التكلفة، الأصول، الشيكات، السنوات المالية، التقارير الضريبية) برّه:
  ///   المحرك المحاسبي شغّال تحت زي أي بروفايل، بس الواجهة مش معروضة.
  static const List<ScreenId> lite = [
    ScreenId.dashboard,
    // بيع
    ScreenId.pos,
    ScreenId.salesInvoices,
    ScreenId.salesReturns,
    // مشتريات
    ScreenId.purchases,
    ScreenId.purchaseReturns,
    // مخازن
    ScreenId.products,
    ScreenId.categories,
    ScreenId.inventory,
    ScreenId.inventoryBonds,
    ScreenId.stockTransfer,
    ScreenId.fieldAudit,
    // صناديق
    ScreenId.treasury,
    ScreenId.shiftClose,
    // تقارير
    ScreenId.reports,
    ScreenId.activityLog,
    // لازمة للتشغيل
    ScreenId.parties,
    ScreenId.settings,
    ScreenId.users,
    // LITE-2a (ف-9): «الأدوار والصلاحيات» — صاحبُ المتجر يضبط أدوارَ موظفيه.
    // تُحرَس بـ`roles_manage` القائمة، وبوابةُ الإصدار لا تحجب `/api/roles`.
    ScreenId.rolesAndPermissions,
    // شاشةُ حسم القوالب: **كلُّ** نطاقٍ يطبع، وهي الموضعُ الوحيدُ الذي يقول
    // أيُّ قالبٍ يخرج مع أيِّ مستند. وحصرُها في نطاقٍ يترك البقيّةَ بلا
    // جوابٍ لسؤالٍ يقع فيها جميعاً.
    ScreenId.templateResolution,
    ScreenId.manufacturing,
  ];

  /// LITE-2a (ف-10، قرارُ المالك): «الأداء المالي» وحدَه يخرج من نطاق `lite`
  /// (تُدرجه محوِّلاتُ PicPos العامّة لكلّ نطاق فيُرشَّح بعد التحويل).
  /// «التصنيع» و«عروض الأسعار» يبقيان في «لايت».
  static const Set<ScreenId> liteExcluded = {ScreenId.financePerformance};

  /// PicPos-only widening of `lite`: adds the PLU scale-export screen.
  ///
  /// و«العروض» (طلبُ العميل OFFERS-1).
  ///
  /// UralCash's `lite` (above) MUST stay byte-unchanged — this is a
  /// brand-gated ADDITION, not a replacement. See `forProfile` below.
  static const List<ScreenId> litePicpos = [
    ...lite,
    ScreenId.scalePlu,
    ScreenId.offers,
    ScreenId.purchaseOrders, // «لايت» + أمر الشراء (قرارُ المالك 27-12)
  ];

  /// PicPos-only widening of `restaurant` (و`cafe` لأنه اسمٌ آخرُ له).
  ///
  /// ═══ العطبُ الميدانيُّ الذي أوجبها (بلاغُ المالك 2026-08-22) ═══
  ///
  /// «شاشةُ ميزان التسعير PLU لا تظهر في النظام، وبالتالي مديرُ PLU كذلك».
  ///
  /// والقياسُ على التنصيبة الحيّة: `settings.business_profile = restaurant`،
  /// و**`restaurant` هي التشكيلةُ الوحيدةُ التي لا تحمل [ScreenId.scalePlu]**
  /// من بين السبع (supermarket · supermarketPro · supermarketPlus ·
  /// commercial · unified · litePicpos كلُّها تحملها).
  ///
  /// وكلُّ ما عداها كان سليماً وقد فُحص واحداً واحداً قبل هذا التعديل:
  ///  • صفُّ الصلاحية موجودٌ (`permissions.code='settings_scale'`, id=133)
  ///  • ودورُ «مدير النظام» يملكها فعلاً (‏٢٣١ صلاحيةً من ٢٣٧)
  ///  • ومدخلُ التنقّل موجودٌ (`kAllNavItemDefs`، `index: 21`)
  ///  • وباني الشاشة موصولٌ (`app_main_screen.dart` ⇒ `ScalePluPicposScreen`)
  ///  • ودليلُ الفهارس متطابقٌ (`AppScreen.scalePlu(21)` = `ScreenId(21)`)
  ///
  /// ⇒ فالسببُ تشكيلةُ الشاشات وحدَها، لا صلاحيةٌ ولا توصيلة.
  ///
  /// ومطاعمُ كثيرةٌ تزن (السلطات · المشويّات · الحلويات بالوزن)، فحضورُ
  /// الميزان فيها ليس ترفاً.
  ///
  /// ⚠️ **و`restaurant` أعلاه تبقى بلا حرفٍ لـUralCash** — إضافةٌ محكومةٌ
  /// بالعلامة لا استبدال، وهو نفسُ عقدِ [litePicpos] وقرارِ المالك
  /// 2026-08-22 بألّا تُشارَك تعديلاتُ PicPos مع UralCash.
  static const List<ScreenId> restaurantPicpos = [
    ...restaurant,
    ScreenId.scalePlu,
  ];

  /// `litePicpos` بعد تطبيق «وضع المطاعم».
  ///
  /// طلبُ المالك 2026-08-14: «شاشةُ الطاولات وأوامرُ المطاعم والمطبخ يجب أن
  /// تظهر»، وقرارُه أن تكون **خلف رايةٍ** مطفأةٍ افتراضياً لا مفتوحةً دائماً.
  ///
  /// ── ⚠️ الشاشتان على `tablesEnabled` وحدَها ────────────────────────────
  /// `litePicpos.kitchenEnabled` **صحيحٌ سلفاً** منذ قرار المالك 2026-08-12،
  /// ومعناه هناك «الإضافاتُ والملاحظاتُ تعمل» (`ModifierSelectionDialog`) لا
  /// «شاشةُ KDS معروضة». فتعليقُ [ScreenId.kitchen] على `kitchenEnabled` كان
  /// سيُظهر شاشةَ المطبخ لكلّ تنصيبةِ PicPos اليومَ بلا أن يطلبها أحد.
  /// فالرايةُ الحاكمةُ للشاشتَين واحدة — وهي «وضعُ المطاعم» نفسُه.
  ///
  /// ── ولماذا ثابتٌ مُسمّى يُنادى مباشرة ────────────────────────────────
  /// نفسُ علاج [litePicpos] و`FeaturePolicy.litePicpos`.
  static List<ScreenId> litePicposWith(FeaturePolicy features) {
    if (!features.tablesEnabled) {
      if (!features.kitchenWithoutTables) return litePicpos;
      return [...litePicpos, ScreenId.kitchen];
    }
    return [
      ...litePicpos,
      ScreenId.tables,
      ScreenId.floorPlanDesigner,
      ScreenId.kitchen,
    ];
  }

  /// الشاشاتُ التي أسقطها المالكُ من PicPos 2026-09-12.
  ///
  /// ⚠️ ولا يكفي إخفاءُ مدخلِ القائمة (`kPicPosRetiredNavIndexes`): الشاشةُ
  /// تُبلَغ بالفهرس المباشر من كلّ اختصارٍ ومن `onNavigate`، والنطاقُ هو
  /// البوّابةُ التي تسبق الصلاحيةَ نفسَها. فالموضعان معاً أو لا شيء.
  /// ⚠️ **و«التكاليف المحمّلة» خرجت من هنا 2026-09-20 (المرحلة ٨)** بقرار
  /// المالك: «تُفعَّل وتعيش داخلها وحدَها — لا مدخلَ جانبيَّ لها». فهي
  /// الحالةُ الوحيدةُ التي **يُفترَق فيها الموضعان عمداً**:
  ///   • خرجت من هنا ⇒ يبلغها `ScreenId.importPurchases` بالفهرس.
  ///   • وبقي فهرسُها `41` في [kPicPosRetiredNavIndexes] ⇒ **لا مدخلَ
  ///     جانبيَّ لها**.
  ///
  /// 🔴 ولا تُعَدْ إلى هنا «توحيداً»: النطاقُ يسبق الصلاحية، فإعادتُها
  ///    تجعل زرَّ «التكاليف المحمّلة» داخلَ شاشة الاستيراد يفتح لا شيء.
  static const picposRetired = <ScreenId>{
    ScreenId.stockRequisitions, // طلبات الصرف
    ScreenId.cycleCounting, // الجرد الدوري
  };

  /// [src] بعد إسقاط [picposRetired].
  ///
  /// ⚠️ **المقارنةُ بالفهرس لا بقيمة `ScreenId`**: `cycleCounting` و
  /// `fieldAudit` قيمتان مختلفتان لفهرسٍ **واحدٍ** (42)، فـ`Set.contains`
  /// على القيمة يُبقي الشاشةَ حيّةً باسمها الآخر — وهي مدرجةٌ في خمسة
  /// نطاقاتٍ باسم `fieldAudit` وفي `unified` وحدَها باسم `cycleCounting`.
  static List<ScreenId> withoutPicposRetired(List<ScreenId> src) {
    final retired = {for (final s in picposRetired) s.navigationIndex};
    return [
      for (final s in src)
        if (!retired.contains(s.navigationIndex)) s,
    ];
  }

  static List<ScreenId> withPicposQuotations(List<ScreenId> screens) => [
        for (final screen in screens) ...[
          screen,
          if (screen == ScreenId.salesInvoices) ScreenId.quotations,
        ],
      ];

  /// «المؤشرات والنسب المالية» تتبع «القوائم المالية» في كلّ نطاقٍ يحملها
  /// (`unified` وحدَه)، فلا تظهر لنطاقٍ بلا دورة محاسبية. UralCash لا يمرّ
  /// من هنا.
  static List<ScreenId> withPicposFinancialIndicators(
    List<ScreenId> screens,
  ) =>
      [
        for (final screen in screens) ...[
          screen,
          if (screen == ScreenId.financialStatements)
            ScreenId.financialIndicators,
        ],
      ];

  /// «الأداء المالي» تلي لوحةَ التحكم في كلّ نطاقٍ يحملها. UralCash لا يمرّ
  /// من هنا.
  static List<ScreenId> withPicposFinancePerformance(
    List<ScreenId> screens,
  ) =>
      [
        for (final screen in screens) ...[
          screen,
          if (screen == ScreenId.dashboard) ScreenId.financePerformance,
        ],
      ];

  /// «المخزون والمستودعات» (PicPos وحدَها): «قوائم الأسعار» بعد «الأصناف»، و«بطاقة الصنف» بعد «المخزون»، و«سند
  /// إخراج» بعد «سند إدخال» مباشرةً، و«إدارة المستودعات والمواقع» و«بطاقة
  /// المستودع» بعد «سند تحويل اصناف» — في كلّ نطاقٍ يحمل الشاشةَ الأمّ فقط.
  static List<ScreenId> withPicposInventoryScreens(List<ScreenId> screens) => [
        for (final screen in screens) ...[
          screen,
          if (screen == ScreenId.products) ScreenId.priceLists,
          if (screen == ScreenId.inventory) ScreenId.itemCard,
          if (screen == ScreenId.inventoryBonds) ScreenId.inventoryIssueBond,
          if (screen == ScreenId.stockTransfer) ...[
            ScreenId.warehousesLocations,
            ScreenId.warehouseCard,
          ],
        ],
      ];

  static List<ScreenId> withPicposPartyScreens(List<ScreenId> screens) => [
        for (final screen in screens) ...[
          if (screen == ScreenId.parties) ...[
            ScreenId.customers,
            ScreenId.suppliers,
          ] else
            screen,
        ],
      ];

  /// المرحلة و — «إدارة المناديب والتوزيع» تتبع «التوزيع» في كلّ نطاقٍ
  /// يحمله (التجاريّ والموحَّد)، فلا تظهر لنشاطٍ لا توزيعَ فيه.
  ///
  /// E-fix ٤ب — و**تحلّ محلَّ** «التوزيع» القديمة (٢٤) في PicPos كما حلّت
  /// شاشتا العملاء والموردين محلَّ «الأطراف»: إخفاءُ المدخل وحدَه يُبقيها
  /// مبلوغةً بالفهرس. الصلاحيةُ والبياناتُ كما هي، وUralCash لا يمرّ من هنا.
  ///
  /// S3.1 — و«تقارير المندوبين» تتبع «إدارة المناديب والتوزيع» مباشرةً في كلّ
  /// نطاقٍ يحملها (رأس «إدارة المندوبين»، صلاحيّتُها `distribution_view`).
  static List<ScreenId> withPicposRepDistribution(List<ScreenId> screens) => [
        for (final screen in screens)
          if (screen == ScreenId.distribution) ...[
            ScreenId.repDistribution,
            ScreenId.repReports,
            ScreenId.deliveryNotes, // P3-ج1
          ] else
            screen,
      ];

  /// S3.1 — «الإهلاك الدوري» و«الاستبعاد والبيع» (رأس «الأصول الثابتة») تتبعان
  /// شاشةَ الأصول في كلّ نطاقٍ يحملها (`unified` وحدَه)، لأنّهما تبويبان فيها
  /// خرجا إلى مدخلَين. وUralCash لا يمرّ من هنا فنطاقُه بلا حرف.
  static List<ScreenId> withPicposFixedAssetsEntries(List<ScreenId> screens) => [
        for (final screen in screens) ...[
          screen,
          if (screen == ScreenId.fixedAssets) ...[
            ScreenId.fixedAssetsDepreciation,
            ScreenId.fixedAssetsDisposals,
          ],
        ],
      ];

  /// S4.1 — «فاتورة مبيعات» و«فاتورة مشتريات» (مدخلا الإنشاء) **تسبقان**
  /// أمَّيهما (الاستعلامَين) في كلّ نطاقٍ يحملهما، فلا تظهران لنشاطٍ بلا
  /// مبيعاتٍ أو مشتريات. وتسبقان لا تتبعان كي يبقى «عروض الأسعار» مباشرةً بعد
  /// الاستعلام في النطاق. UralCash لا يمرّ من هنا.
  static List<ScreenId> withPicposCreateEntries(List<ScreenId> screens) => [
        for (final screen in screens) ...[
          if (screen == ScreenId.salesInvoices) ScreenId.salesInvoiceCreate,
          if (screen == ScreenId.purchases) ScreenId.purchaseInvoiceCreate,
          screen,
        ],
      ];

  /// J4 — «سجل الموظفين» و«الأقسام والمسميات» تسبقان شاشةَ الموارد البشريّة
  /// القديمة (الحضور والرواتب) في كلّ نطاقٍ يحملها، فتتبعان `hrEnabled`
  /// وصلاحيّتَها. UralCash لا يمرّ من هنا. والجزءُ ٢ يضيف «الحضور
  /// والانصراف» و«الإجازات» و«الورديات» بعدهما.
  ///
  /// J4 (الجزء ٣) — و«الرواتب» و«السلف والجزاءات» و«عمولات المندوبين»
  /// **تحلّ محلَّ** الشاشة القديمة نفسِها: تاريخُ رواتبها نُقل إلى المسيّرات
  /// (‏`migrateLegacyPayroll`)، فلا يبقى `ScreenId.hr` في نطاق PicPos.
  static List<ScreenId> withPicposHr(List<ScreenId> screens) => [
        for (final screen in screens)
          if (screen == ScreenId.hr) ...[
            ScreenId.hrEmployees,
            ScreenId.hrOrganization,
            ScreenId.hrAttendance,
            ScreenId.hrLeave,
            ScreenId.hrShifts,
            ScreenId.hrPayroll,
            ScreenId.hrAdvances,
            ScreenId.hrCommissions,
          ] else
            screen,
      ];

  /// [features] اختياريٌّ عن قصد: تركُه `null` يعطي **بالضبط** ما كان
  /// يعطيه التوقيعُ القديم، فلا يتغيّر سلوكُ أيّ منادٍ لم يُحدَّث.
  static List<ScreenId> forProfile(
    BusinessProfile profile, {
    FeaturePolicy? features,
  }) {
    var base = _baseForProfile(profile, features: features);
    // «سفري وتوصيل بلا طاولات»: لا طاولاتَ ولا مصمّمَ قاعةٍ في أيّ ملف.
    if (features?.kitchenWithoutTables ?? false) {
      base = [
        for (final s in base)
          if (s != ScreenId.tables && s != ScreenId.floorPlanDesigner) s,
      ];
    }
    final all = withPicposHr(withPicposFixedAssetsEntries(
        withPicposRepDistribution(withPicposPartyScreens(
      withPicposFinancePerformance(withPicposFinancialIndicators(
        withPicposInventoryScreens(
          withPicposCreateEntries(
            withPicposQuotations(withoutPicposRetired(base)),
          ),
        ),
      )),
    ))));
    if (profile != BusinessProfile.lite) return all;
    return [
      for (final s in all)
        if (!liteExcluded.contains(s)) s,
    ];
  }

  static List<ScreenId> _baseForProfile(
    BusinessProfile profile, {
    FeaturePolicy? features,
  }) {
    switch (profile) {
      // المطعمُ والمقهى: PicPos يضيف شاشةَ الميزان — راجع [restaurantPicpos]
      // للقياس الذي أوجبها. و`cafe` اسمٌ آخرُ لـ`restaurant` فيتبعها.
      case BusinessProfile.restaurant:
      case BusinessProfile.cafe:
        return restaurantPicpos;
      case BusinessProfile.supermarket:
        return supermarket;
      case BusinessProfile.supermarketPro:
        return supermarketPro;
      case BusinessProfile.supermarketPlus:
        return supermarketPlus;
      case BusinessProfile.commercial:
        return commercial;
      case BusinessProfile.lite:
        // PicPos-lite adds the scale screen، ثم «وضعَ المطاعم» إن أُشعلت
        // رايتُه. [lite] يتيمٌ بلا مستهلك إنتاجي (يحذفه ع-3).
        return features == null ? litePicpos : litePicposWith(features);
      case BusinessProfile.unified:
        return unified;
    }
  }
}
