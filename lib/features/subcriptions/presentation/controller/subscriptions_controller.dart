import 'package:elite_trading/core/routes/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/exceptions/app_exceptions.dart';
import '../../../authentication/auth_service.dart';
import '../../../authentication/presentation/controller/auth_controller.dart';
import '../../../bottom_nab_bar/presentation/controller/bottom_nav_controller.dart';
import '../../../profile/controller/profile_controller.dart';
import '../../data/model/plan_model.dart';
import '../../../authentication/data/user_model.dart';
import '../../data/model/subscription_models.dart';
import '../../data/subscription_rules.dart';
import '../../subscription_service.dart';
import '../screen/payment_status_screen.dart';
import '../screen/stripe_webview_screen.dart';
import '../widget/premium_widgets.dart';

/// Where the post-checkout confirmation stands.
enum ActivationState { idle, verifying, success, delayed }

class SubscriptionsController extends GetxController {
  SubscriptionsController({
    SubscriptionService? service,
    AuthService? authService,
    DateTime Function()? clock,
    this.pollInterval = const Duration(seconds: 3),
    this.pollTimeout = const Duration(seconds: 90),
  })  : _service = service ?? SubscriptionService(),
        _authService = authService ?? AuthService(),
        _now = clock ?? DateTime.now;

  // ─── Service ──────────────────────────────────────────────────────────────
  final SubscriptionService _service;
  final AuthService _authService;
  final DateTime Function() _now;

  /// How often, and for how long, the server is asked whether the Stripe
  /// webhook has activated the plan.
  final Duration pollInterval;
  final Duration pollTimeout;

  // ─── Step progress ────────────────────────────────────────────────────────
  final RxInt currentStep = 1.obs;
  final int totalSteps = 4;

  void onExplorePlansPressed() {
    currentStep.value = 2;
    Get.toNamed(AppRoutes.choosePlanScreen);
  }

  // ─── Plans (loaded from API) ──────────────────────────────────────────────
  final RxList<SubscriptionPlan> plans = <SubscriptionPlan>[].obs;
  final RxBool isPlansLoading = false.obs;
  final RxString plansError = ''.obs;

  /// Selected plan from the API list
  final Rx<SubscriptionPlan?> _selectedPlan = Rx<SubscriptionPlan?>(null);
  final RxString selectedPlanId = ''.obs;

  SubscriptionPlan? get selectedPlan => _selectedPlan.value;

  // ─── Trial status ────────────────────────────────────────────────────────
  final Rx<TrialStatusModel?> trialStatus = Rx<TrialStatusModel?>(null);
  final Rx<TrialConfigModel?> trialConfig = Rx<TrialConfigModel?>(null);
  final RxBool isTrialEligible = false.obs;
  final RxString trialStatusError = ''.obs;

  // ─── Comparison table (derived from the subscription API) ────────────────

  /// Every row is built from the plan documents returned by
  /// GET /api/v1/subscription, so the ticks always match the backend.
  List<PlanComparisonRow> get comparisonRows {
    final list = plans.toList();
    if (list.isEmpty) return const [];

    final rows = <PlanComparisonRow>[];

    PlanComparisonRow flagRow(
      String label,
      bool Function(SubscriptionPlan plan) hasFlag,
    ) =>
        PlanComparisonRow(
          label,
          list.map((p) => PlanComparisonCell(included: hasFlag(p))).toList(),
        );

    void addFlagRow(
      String label,
      bool Function(SubscriptionPlan plan) hasFlag,
    ) {
      if (list.any(hasFlag)) rows.add(flagRow(label, hasFlag));
    }

    // Signal categories, in the order the API lists them.
    for (final category in _distinctValues((p) => p.allowedCategories)) {
      addFlagRow(
        '$category signals',
        (plan) => plan.allowedCategories
            .any((c) => c.toLowerCase() == category.toLowerCase()),
      );
    }

    // Signal types (Scalp / Swing / Long-term).
    for (final type in _distinctValues((p) => p.signalTypes)) {
      addFlagRow(
        '$type signals',
        (plan) =>
            plan.signalTypes.any((t) => t.toLowerCase() == type.toLowerCase()),
      );
    }

    addFlagRow('Gold & metals', (plan) => plan.includesGoldSignals);
    addFlagRow('Technical analysis', (plan) => plan.includesTechnicalAnalysis);
    addFlagRow('Market sentiment', (plan) => plan.includesMarketSentiment);
    addFlagRow('Economic calendar', (plan) => plan.includesEconomicCalendar);

    rows.add(PlanComparisonRow(
      'Signals per day',
      list
          .map((p) => PlanComparisonCell(
                included: p.maxSignalsPerDay > 0,
                text: '${p.maxSignalsPerDay}',
              ))
          .toList(),
    ));

    rows.add(PlanComparisonRow(
      'Support',
      list
          .map((p) => PlanComparisonCell(
                included: p.support.isNotEmpty,
                text: _capitalize(p.support),
              ))
          .toList(),
    ));

    return rows;
  }

  /// Unique, order-preserving values collected across every plan.
  List<String> _distinctValues(
    List<String> Function(SubscriptionPlan plan) selector,
  ) {
    final seen = <String, String>{};
    for (final plan in plans) {
      for (final raw in selector(plan)) {
        final value = raw.trim();
        if (value.isEmpty) continue;
        seen.putIfAbsent(value.toLowerCase(), () => _capitalize(value));
      }
    }
    return seen.values.toList();
  }

  String _capitalize(String value) =>
      value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';

  // ─── Billing cycle (Monthly / Yearly tab) ────────────────────────────────

  /// 'monthly' or 'yearly'.
  final RxString billingCycle = 'monthly'.obs;

  bool get isYearly => billingCycle.value == 'yearly';

  /// True when at least one plan has a real yearly price from the API.
  bool get anyYearlyAvailable => plans.any((p) => p.hasYearly);

  /// Why yearly can't be bought for [plan], or null when it can.
  String? yearlyUnavailableReason(SubscriptionPlan plan) {
    if (!isYearly || plan.hasYearly) return null;
    return plan.yearlyEnabled
        ? 'Yearly billing for ${plan.name} is coming soon. '
            'Choose Monthly for now.'
        : '${plan.name} is only available monthly.';
  }

  void setBillingCycle(String cycle) {
    if (billingCycle.value == cycle) return;
    billingCycle.value = cycle;
    // A coupon's discount depends on the price, so ask for it again.
    clearCoupon();
  }

  void selectPlan(String id) {
    selectedPlanId.value = id;
    _selectedPlan.value = plans.firstWhereOrNull((p) => p.id == id);
  }

  @override
  void onInit() {
    super.onInit();
    loadPlans();
  }

  // Calls already running. A second caller gets the same Future instead of
  // firing the same requests again (e.g. onInit + a screen's initState).
  Future<void>? _plansCall;
  Future<void>? _mySubscriptionCall;
  Future<void>? _trialCall;
  Future<void>? _quietCall;

  /// Fetches plans from /api/v1/subscription and trial status from
  /// /api/v1/subscription/user/trial-status
  Future<void> loadPlans() =>
      _plansCall ??= _loadPlans().whenComplete(() => _plansCall = null);

  Future<void> _loadPlans() async {
    isPlansLoading.value = true;
    plansError.value = '';
    try {
      final fetchedPlans = await _service.getPlans();
      plans.value = fetchedPlans;

      // Auto-select the first plan (or VIP if present)
      if (fetchedPlans.isNotEmpty) {
        final vip =
            fetchedPlans.firstWhereOrNull((p) => p.name.toLowerCase() == 'vip');
        final first = vip ?? fetchedPlans.first;
        selectedPlanId.value = first.id;
        _selectedPlan.value = first;
      }
    } on AppException catch (e) {
      plansError.value = e.message;
    } catch (_) {
      plansError.value = 'Failed to load plans. Please try again.';
    } finally {
      isPlansLoading.value = false;
    }

    await Future.wait([refreshTrialStatus(), loadMySubscription()]);
    _preferSelectableDefault();
  }

  /// My Subscription: full load the first time, then only the user's
  /// subscription data (plans rarely change).
  Future<void> refreshMySubscription() =>
      plans.isEmpty ? loadPlans() : loadMySubscription();

  /// Change Plan: shows the cached plans at once and refreshes plans, trial
  /// status and the current subscription in the background, without a
  /// loader and without changing the user's selection.
  Future<void> refreshPlansQuietly() {
    if (plans.isEmpty) return loadPlans();
    if (_plansCall != null) return _plansCall!;
    return _quietCall ??= Future.wait([
      _fetchPlansQuietly(),
      refreshTrialStatus(),
      loadMySubscription(silent: true),
    ]).whenComplete(() => _quietCall = null);
  }

  Future<void> _fetchPlansQuietly() async {
    try {
      final fresh = await _service.getPlans();
      if (fresh.isEmpty) return;
      final keep = selectedPlanId.value;
      plans.assignAll(fresh);
      final still = fresh.firstWhereOrNull((p) => p.id == keep);
      if (still != null) {
        _selectedPlan.value = still; // fresh price/features, same selection
      } else {
        selectPlan(fresh.first.id);
      }
    } catch (e) {
      // Keep showing the plans we have.
      debugPrint('quiet plan refresh failed: $e');
    }
  }

  /// Pre-selects a plan the user can actually buy: their current plan is
  /// skipped when it is blocked.
  void _preferSelectableDefault() {
    final plan = _selectedPlan.value;
    if (plan == null || !actionFor(plan).isBlocked) return;
    final other = plans.firstWhereOrNull((p) => !actionFor(p).isBlocked);
    if (other != null) selectPlan(other.id);
  }

  // ─── Current subscription & history ───────────────────────────────────────

  final Rx<PurchaseModel?> currentPurchase = Rx<PurchaseModel?>(null);
  final RxList<PurchaseModel> purchases = <PurchaseModel>[].obs;
  final Rx<UserModel?> _profile = Rx<UserModel?>(null);
  final RxBool isSubscriptionLoading = false.obs;
  final RxString subscriptionError = ''.obs;

  /// Plan details for the current subscription when it is not in [plans]
  /// (e.g. the plan was deactivated after purchase).
  final Rx<SubscriptionPlan?> currentPlanDetails = Rx<SubscriptionPlan?>(null);

  UserModel? get _user {
    if (Get.isRegistered<AuthController>()) {
      final u = Get.find<AuthController>().currentUser.value;
      if (u != null) return u;
    }
    return _profile.value;
  }

  /// Name printed on the membership card.
  String get memberName => _user?.displayName ?? 'Member';

  /// What the user has right now: a live paid purchase, or trial/promo access
  /// from their profile.
  ActiveSubscription? get activeSubscription => ActiveSubscription.resolve(
        current: currentPurchase.value,
        user: _user,
        plans: plans.toList(),
        now: _now(),
      );

  /// The most recent checkout that was started but never paid.
  PurchaseModel? get abandonedCheckout {
    final latest = purchases.isEmpty ? null : purchases.first;
    return latest != null && latest.isPending ? latest : null;
  }

  PlanAction actionFor(SubscriptionPlan plan) => SubscriptionRules.actionFor(
        plan,
        activeSubscription,
        now: _now(),
        cycle: billingCycle.value,
      );

  /// Loads GET /user/current, GET /user/purchases and the profile together.
  /// Failures in one source don't hide the others.
  Future<void> loadMySubscription({bool silent = false}) =>
      _mySubscriptionCall ??= _loadMySubscription(silent: silent)
          .whenComplete(() => _mySubscriptionCall = null);

  Future<void> _loadMySubscription({required bool silent}) async {
    if (!silent) isSubscriptionLoading.value = true;
    subscriptionError.value = '';
    try {
      final results = await Future.wait<Object?>([
        _service.getCurrentSubscription().catchError((Object e) {
          debugPrint('getCurrentSubscription failed: $e');
          return null;
        }),
        _service
            .getUserPurchases()
            .then<Object?>((v) => v)
            .catchError((Object e) {
          debugPrint('getUserPurchases failed: $e');
          subscriptionError.value = e is AppException
              ? e.message
              : 'Could not load your purchase history.';
          return null;
        }),
        _authService.myProfile().then<Object?>((v) => v).catchError((Object e) {
          debugPrint('myProfile failed: $e');
          return null;
        }),
      ]);

      currentPurchase.value = results[0] as PurchaseModel?;
      final history = results[1] as List<PurchaseModel>?;
      if (history != null) {
        history.sort((a, b) => (b.updatedAt ?? b.startDate)
            .compareTo(a.updatedAt ?? a.startDate));
        purchases.assignAll(history);
      }
      final user = results[2] as UserModel?;
      if (user != null) {
        _profile.value = user;
        if (Get.isRegistered<AuthController>()) {
          Get.find<AuthController>().currentUser.value = user;
        }
      }
      await _loadCurrentPlanDetails();
    } finally {
      isSubscriptionLoading.value = false;
    }
  }

  /// GET /subscription/:id for the active plan when the list doesn't have it.
  Future<void> _loadCurrentPlanDetails() async {
    final active = activeSubscription;
    final id = active?.planId ?? currentPurchase.value?.subscriptionId;
    if (id == null || id.isEmpty) {
      currentPlanDetails.value = null;
      return;
    }
    final known = plans.firstWhereOrNull((p) => p.id == id);
    if (known != null) {
      currentPlanDetails.value = known;
      return;
    }
    try {
      currentPlanDetails.value = await _service.getPlanById(id);
    } catch (e) {
      debugPrint('getPlanById failed: $e');
    }
  }

  /// Opens the plan list from My Subscription, with [planId] pre-selected.
  void openPlanList({String? planId}) {
    currentStep.value = 2;
    if (planId != null) selectPlan(planId);
    Get.toNamed(AppRoutes.choosePlanScreen);
  }

  Future<void> onContinuePressed() async {
    final plan = _selectedPlan.value;
    if (plan == null) {
      _showError('Please select a plan to continue.');
      return;
    }
    final yearlyBlock = yearlyUnavailableReason(plan);
    if (yearlyBlock != null) {
      _showError(yearlyBlock);
      return;
    }
    final action = actionFor(plan);
    if (action.isBlocked) {
      _showError(SubscriptionRules.blockedReason(action.active!, _now()));
      return;
    }
    if (action.needsConfirmation) {
      final ok = await _confirmAction(action, plan);
      if (ok != true) return;
    }
    _openCheckout();
  }

  Future<bool?> _confirmAction(PlanAction action, SubscriptionPlan plan) {
    final title = action.buttonLabel(plan.name);
    return Get.dialog<bool>(
      Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
          decoration: BoxDecoration(
            color: const Color(0xFF17112E),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Premium.gold.withValues(alpha: 0.35)),
            boxShadow: [
              BoxShadow(
                color: Premium.purple.withValues(alpha: 0.3),
                blurRadius: 40,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: Premium.goldGradient,
                ),
                child: Icon(
                  action.isSwitch
                      ? Icons.swap_horiz_rounded
                      : Icons.workspace_premium_outlined,
                  color: const Color(0xFF2A1A00),
                  size: 28,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                SubscriptionRules.confirmationMessage(action, plan, _now()),
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  color: Colors.white70,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 22),
              PremiumButton(
                text: 'Continue',
                gold: true,
                icon: Icons.arrow_forward_rounded,
                onTap: () => Get.back(result: true),
              ),
              const SizedBox(height: 10),
              PremiumButton(
                text: 'Keep current plan',
                primary: false,
                onTap: () => Get.back(result: false),
              ),
            ],
          ),
        ),
      ),
    );
  }


  void _openCheckout() {
    clearCoupon();
    currentStep.value = 3;
    // Trial eligibility decides which buttons the payment step shows, so make
    // sure it reflects the server before the screen is built.
    refreshTrialStatus();
    Get.toNamed(AppRoutes.addPrementScreen);
  }

  // ─── Trial eligibility ────────────────────────────────────────────────────

  final RxBool isTrialStatusLoading = false.obs;

  /// Reason the trial button is unavailable, straight from the backend
  /// eligibility check (already used trial, active paid plan, trial disabled).
  String get trialUnavailableReason => trialStatusError.value.isNotEmpty
      ? trialStatusError.value
      : trialStatus.value?.reason ??
          'Free trial is not available for this account.';

  Future<void> refreshTrialStatus() =>
      _trialCall ??= _refreshTrialStatus().whenComplete(() => _trialCall = null);

  Future<void> _refreshTrialStatus() async {
    isTrialStatusLoading.value = true;
    trialStatusError.value = '';
    try {
      final status = await _service.getTrialStatus();
      trialStatus.value = status;
      isTrialEligible.value = status.canStartFreeTrial;
      final config = await _loadTrialConfigOrNull();
      if (config != null) trialConfig.value = config;
    } on AppException catch (e, s) {
      debugPrint('refreshTrialStatus failed: $e\n$s');
      trialStatusError.value = e.message;
      isTrialEligible.value = false; // never offer a trial we couldn't confirm
    } catch (e, s) {
      debugPrint('refreshTrialStatus failed: $e\n$s');
      trialStatusError.value = 'Unable to verify free-trial eligibility.';
      isTrialEligible.value = false;
    } finally {
      isTrialStatusLoading.value = false;
    }
  }

  Future<TrialConfigModel?> _loadTrialConfigOrNull() async {
    try {
      return await _service.getTrialConfig();
    } catch (e, s) {
      debugPrint('getTrialConfig failed: $e\n$s');
      return null;
    }
  }

  // ─── Welcome offer (promo vs standard trial) ──────────────────────────────
  //
  // Backend rule (backend/src/utils/welcomeTrial.ts): a verified user whose
  // verificationOrder is within promoLimit gets promoDuration; everyone after
  // the promo window gets trialDuration. Both durations and the limit are
  // admin-editable through trial-config, so every label below comes from the
  // API — never from a value baked into the app.

  /// True when this account falls inside the promo window.
  bool get isPromoTrial {
    final status = trialStatus.value;
    if (status != null && status.accessType != null) {
      return status.isPromoEligible;
    }
    // Older backends don't return the offer fields, so fall back to whether
    // promo seats are still open.
    return trialConfig.value?.isPromoStillOpen ?? false;
  }

  /// How many verified members the promo window covers, or 0 when unknown.
  int get promoLimit {
    final status = trialStatus.value;
    if (status != null && status.promoLimit > 0) return status.promoLimit;
    return trialConfig.value?.promoLimit ?? 0;
  }

  /// Free days this account gets, or 0 while the config is unknown.
  int get trialDays {
    final status = trialStatus.value;
    if (status != null && status.trialDays > 0) return status.trialDays;

    final config = trialConfig.value;
    if (config == null) return 0;
    if (isPromoTrial) return config.promoDays;
    return config.trialOn ? config.trialDays : 0;
  }

  /// The admin-authored label for the offer exactly as configured, e.g.
  /// '1 Month (30 Days)' or '3 Days'. Empty while it is still unknown.
  String get trialDurationLabel {
    final serverLabel = trialStatus.value?.trialDurationLabel?.trim();
    if (serverLabel != null && serverLabel.isNotEmpty) return serverLabel;

    final config = trialConfig.value;
    if (config == null) return '';
    if (isPromoTrial) return config.promoDuration;
    return config.trialOn ? config.trialDuration : '';
  }

  /// Same label without any parenthetical, so headlines stay short:
  /// '1 Month (30 Days)' → '1 Month'.
  String get trialDurationShortLabel {
    final label = trialDurationLabel;
    final trimmed = label.replaceAll(RegExp(r'\s*\([^)]*\)'), '').trim();
    return trimmed.isEmpty ? label : trimmed;
  }

  /// Compact headline form, e.g. '1 Month Free' or '3 Days Free'.
  String get trialHeadlineLabel {
    final label = trialDurationShortLabel;
    return label.isEmpty ? 'Free Trial' : '$label Free';
  }

  /// Short form used in tight summary rows, e.g. '3 Days free'.
  String get trialShortLabel {
    if (!isTrialEligible.value) return 'Not available';
    final label = trialDurationShortLabel;
    return label.isEmpty ? 'Available' : '$label free';
  }

  /// Explains which offer applies and why.
  String get trialOfferHeadline {
    if (!isTrialEligible.value) return 'Free trial unavailable';
    final label = trialDurationShortLabel;
    if (label.isEmpty) return 'Free Trial Available';
    return isPromoTrial
        ? 'Launch Offer — $label Free'
        : '$label Free Trial Available';
  }

  String get trialOfferDetail {
    if (!isTrialEligible.value) return trialUnavailableReason;

    final label = trialDurationShortLabel;
    final buffer = StringBuffer(
      label.isEmpty
          ? 'No payment is taken today — billing starts when your free trial ends.'
          : 'You get $label free. No payment is taken today — billing starts '
              'when the trial ends.',
    );

    final config = trialConfig.value;
    if (config != null && config.promoLimit > 0) {
      if (isPromoTrial) {
        final seatsLeft = config.promoSeatsLeft;
        buffer.write(
          seatsLeft > 0
              ? ' You are one of the first ${config.promoLimit} verified members'
                  ' ($seatsLeft ${seatsLeft == 1 ? 'spot' : 'spots'} left).'
              : ' You are one of the first ${config.promoLimit} verified members.',
        );
      } else if (config.promoOn && config.promoDuration.isNotEmpty) {
        buffer.write(
          ' The ${config.promoDuration} launch offer for the first'
          ' ${config.promoLimit} members is now closed.',
        );
      }
    }

    return buffer.toString();
  }

  // ─── Payment / Coupon ─────────────────────────────────────────────────────

  final TextEditingController couponController = TextEditingController();
  final Rx<CouponModel?> appliedCoupon = Rx<CouponModel?>(null);
  final RxBool isCouponLoading = false.obs;
  final RxString couponError = ''.obs;

  double get couponDiscount {
    final coupon = appliedCoupon.value;
    return coupon == null ? 0.0 : coupon.discountAmount(planPrice);
  }

  void clearCoupon() {
    couponController.clear();
    appliedCoupon.value = null;
    couponError.value = '';
  }

  /// Validates the code through POST /api/v1/coupon/validate and mirrors the
  /// backend's plan-applicability rule so the discount shown here matches what
  /// initiateSubscriptionPurchase will charge.
  Future<void> applyCoupon() async {
    final code = couponController.text.trim().toUpperCase();
    final plan = _selectedPlan.value;
    if (code.isEmpty) {
      couponError.value = 'Please enter a coupon code.';
      return;
    }
    if (plan == null) {
      couponError.value = 'Please select a plan first.';
      return;
    }

    isCouponLoading.value = true;
    couponError.value = '';
    try {
      final coupon = await _service.validateCoupon(code);

      final price = plan.priceFor(billingCycle.value);
      if (!coupon.appliesToPlan(plan.name)) {
        appliedCoupon.value = null;
        couponError.value =
            'This coupon is not applicable to the ${plan.name} plan.';
        return;
      }

      appliedCoupon.value = coupon;
      _showSuccess(
        'Coupon applied — ${coupon.discountLabel} '
        '(-\$${coupon.discountAmount(price).toStringAsFixed(2)})',
      );
    } on AppException catch (e) {
      appliedCoupon.value = null;
      couponError.value = e.message;
    } catch (e, s) {
      debugPrint('applyCoupon failed: $e\n$s');
      appliedCoupon.value = null;
      couponError.value = 'Invalid coupon code.';
    } finally {
      isCouponLoading.value = false;
    }
  }

  /// Price of the selected plan for the selected billing cycle.
  double get planPrice =>
      _selectedPlan.value?.priceFor(billingCycle.value) ?? 0.0;

  double get dueToday {
    final coupon = appliedCoupon.value;
    return coupon == null ? planPrice : coupon.discountedPrice(planPrice);
  }

  // ─── Confirm Trial / Purchase ─────────────────────────────────────────────

  final RxBool isPurchaseLoading = false.obs;

  /// First charge date, projected from the configured trial length. Empty when
  /// the trial length isn't known yet, so screens can omit the date rather than
  /// show a guessed one.
  String get firstChargeDate {
    final ts = trialStatus.value;
    if (ts != null && ts.trialEndDate != null) {
      return SubscriptionRules.formatDate(ts.trialEndDate!);
    }
    final days = trialDays;
    if (days <= 0) return '';
    return SubscriptionRules.formatDate(_now().add(Duration(days: days)));
  }

  /// Starts the free trial through POST /subscription/purchase/initiate with
  /// isFreeTrial: true — the backend activates it without any payment.
  Future<void> onStartFreeTrialPressed() async {
    if (_selectedPlan.value == null) {
      _showError('No plan selected.');
      return;
    }
    if (!isTrialEligible.value) {
      _showError(trialUnavailableReason);
      return;
    }
    await _purchase(isFreeTrial: true);
  }

  /// Called from AddPrementScreen "Continue" button for paid plans.
  Future<void> onPaidPurchasePressed() async {
    final plan = _selectedPlan.value;
    if (plan == null) {
      _showError('No plan selected.');
      return;
    }
    // Re-check: the plan may have changed since the plan list was shown.
    final yearlyBlock = yearlyUnavailableReason(plan);
    if (yearlyBlock != null) {
      _showError(yearlyBlock);
      return;
    }
    final action = actionFor(plan);
    if (action.isBlocked) {
      _showError(SubscriptionRules.blockedReason(action.active!, _now()));
      return;
    }
    await _purchase(isFreeTrial: false);
  }

  Future<void> _purchase({required bool isFreeTrial}) async {
    if (isPurchaseLoading.value) return; // no double taps
    final plan = _selectedPlan.value!;
    isPurchaseLoading.value = true;
    try {
      final initiatedAt = _now();
      final wasOnPlan = activeSubscription?.matchesPlan(plan) == true &&
          activeSubscription?.isPaid == true;
      final result = await _service.initiatePurchase(
        subscriptionId: plan.id,
        isFreeTrial: isFreeTrial,
        couponCode: isFreeTrial ? null : appliedCoupon.value?.code,
        billingCycle: isFreeTrial ? 'monthly' : billingCycle.value,
      );

      if (result.paymentRequired) {
        if (result.checkoutUrl == null ||
            result.checkoutUrl!.isEmpty ||
            result.purchase.id.isEmpty) {
          throw ServerException(
            'The payment service returned an incomplete checkout response.',
            null,
          );
        }
        // ── Paid plan → open Stripe checkout in-app ──────────────────────
        isPurchaseLoading.value = false;
        Get.to(
          () => StripeWebViewScreen(
            checkoutUrl: result.checkoutUrl!,
            onSuccess: (sessionId) => _startActivationCheck(
              plan: plan,
              result: result,
              initiatedAt: initiatedAt,
              wasAlreadyOnPlan: wasOnPlan,
              sessionId: (sessionId is String && sessionId.isNotEmpty)
                  ? sessionId
                  : result.sessionId,
            ),
            // The checkout screen pops itself; step back to the plan list so
            // another plan can be picked.
            onCancel: _returnToPlanList,
          ),
          transition: Transition.upToDown,
        );
      } else {
        if (!result.purchase.isActive ||
            result.purchase.paymentStatus != 'completed') {
          throw ServerException(
            'The server did not confirm subscription activation.',
            null,
          );
        }
        // ── Free trial or 100% coupon → already activated ────────────────
        _showActivated(
          plan: plan,
          purchase: result.purchase,
          isTrial: isFreeTrial,
          trialDays: result.trialDays ?? trialDays,
        );
      }
    } on AppException catch (e) {
      _showError(e.message);
    } catch (_) {
      _showError('Purchase failed. Please try again.');
    } finally {
      isPurchaseLoading.value = false;
    }
  }

  // ─── Post-checkout activation ─────────────────────────────────────────────
  //
  // Stripe redirects to the success URL as soon as the card is charged, but
  // the plan is only activated when Stripe's webhook reaches the backend.
  // The status screen polls until the server confirms it. Nothing is granted
  // locally.

  final Rx<ActivationState> activationState = ActivationState.idle.obs;
  final Rx<SubscriptionPlan?> activationPlan = Rx<SubscriptionPlan?>(null);
  final Rx<PurchaseModel?> activatedPurchase = Rx<PurchaseModel?>(null);
  final RxBool activationIsTrial = false.obs;
  final RxInt activationTrialDays = 0.obs;
  final RxDouble activationAmount = 0.0.obs;
  final RxInt activationElapsed = 0.obs;

  DateTime? _activationInitiatedAt;
  String? _activationSessionId;
  bool _activationWasOnPlan = false;
  int _activationRun = 0;

  void _startActivationCheck({
    required SubscriptionPlan plan,
    required PurchaseResult result,
    required DateTime initiatedAt,
    required bool wasAlreadyOnPlan,
    String? sessionId,
  }) {
    prepareActivation(
      plan: plan,
      initiatedAt: initiatedAt,
      wasAlreadyOnPlan: wasAlreadyOnPlan,
      sessionId: sessionId,
      amount:
          result.finalAmount > 0 ? result.finalAmount : result.purchase.amount,
    );
    currentStep.value = 4;
    Get.off(() => const PaymentStatusScreen(), transition: Transition.fadeIn);
    pollActivation();
  }

  /// Sets up the state [pollActivation] checks against.
  @visibleForTesting
  void prepareActivation({
    required SubscriptionPlan plan,
    required DateTime initiatedAt,
    required bool wasAlreadyOnPlan,
    required double amount,
    String? sessionId,
  }) {
    _activationSessionId = sessionId;
    activationPlan.value = plan;
    activatedPurchase.value = null;
    activationIsTrial.value = false;
    activationAmount.value = amount;
    _activationInitiatedAt = initiatedAt;
    _activationWasOnPlan = wasAlreadyOnPlan;
  }

  /// Polls until the webhook has activated the plan or [pollTimeout] passes.
  /// Also used by the "Check again" button.
  Future<void> pollActivation() async {
    final plan = activationPlan.value;
    final initiatedAt = _activationInitiatedAt;
    if (plan == null || initiatedAt == null) return;

    final run = ++_activationRun;
    activationState.value = ActivationState.verifying;
    activationElapsed.value = 0;
    final started = _now();

    while (run == _activationRun) {
      if (await _isActivated(plan, initiatedAt)) {
        if (run != _activationRun) return;
        activationState.value = ActivationState.success;
        _afterActivation();
        return;
      }
      final elapsed = _now().difference(started);
      activationElapsed.value = elapsed.inSeconds;
      if (elapsed >= pollTimeout) break;
      await Future.delayed(pollInterval);
    }
    if (run == _activationRun) {
      activationState.value = ActivationState.delayed;
    }
  }

  Future<bool> _isActivated(SubscriptionPlan plan, DateTime initiatedAt) async {
    // 1. Ask the backend to check this exact Stripe session. It activates the
    //    plan straight away when paid, without waiting for the webhook.
    final sessionId = _activationSessionId;
    if (sessionId != null && sessionId.isNotEmpty) {
      try {
        final v = await _service.verifyCheckout(sessionId);
        if (v.isCompleted) {
          final sub = v.subscription;
          if (sub != null) {
            activatedPurchase.value = sub;
            currentPurchase.value = sub;
          }
          return true;
        }
      } catch (e, s) {
        debugPrint('verifyCheckout failed: $e\n$s');
      }
    }

    // 2. Fall back to the current subscription and the profile.
    try {
      final current = await _service.getCurrentSubscription();
      if (SubscriptionRules.isActivatedBy(current,
          planId: plan.id, initiatedAt: initiatedAt, now: _now())) {
        activatedPurchase.value = current;
        currentPurchase.value = current;
        return true;
      }
      // When renewing, the profile already said "active" on this plan
      // before paying, so it can't prove anything.
      if (_activationWasOnPlan) return false;
      final profile = await _authService.myProfile();
      _profile.value = profile;
      if (SubscriptionRules.isProfileActivated(profile,
          planName: plan.name, now: _now())) {
        if (Get.isRegistered<AuthController>()) {
          Get.find<AuthController>().currentUser.value = profile;
        }
        return true;
      }
    } catch (e, s) {
      debugPrint('Subscription activation check failed: $e\n$s');
    }
    return false;
  }

  /// Free trial and 100%-coupon purchases come back already active.
  void _showActivated({
    required SubscriptionPlan plan,
    required PurchaseModel purchase,
    required bool isTrial,
    required int trialDays,
  }) {
    _activationRun++;
    activationPlan.value = plan;
    activatedPurchase.value = purchase;
    activationIsTrial.value = isTrial;
    activationTrialDays.value = trialDays;
    activationAmount.value = purchase.amount;
    activationState.value = ActivationState.success;
    currentStep.value = 4;
    Get.to(() => const PaymentStatusScreen(), transition: Transition.fadeIn);
    _afterActivation();
  }

  /// Refreshes everything that depends on the plan once it is live.
  void _afterActivation() {
    loadMySubscription();
    refreshTrialStatus();
    if (Get.isRegistered<ProfileController>()) {
      Get.find<ProfileController>().loadProfile(silent: true);
    }
  }

  /// Leaves the status screen. While still verifying this stops the polling;
  /// the plan still activates on the server when the webhook arrives.
  void finishActivation({bool openMySubscription = false}) {
    _activationRun++;
    final success = activationState.value == ActivationState.success;
    activationState.value = ActivationState.idle;
    _goHome(
      message: success ? _activationMessage() : null,
      thenOpen: openMySubscription ? AppRoutes.mySubscriptionScreen : null,
    );
  }

  String _activationMessage() {
    final name = activationPlan.value?.name ?? 'your plan';
    if (!activationIsTrial.value) return '$name is now active.';
    final d = activationTrialDays.value;
    return d > 0
        ? 'Free trial activated! Enjoy $d ${d == 1 ? 'day' : 'days'} of $name.'
        : 'Free trial of $name activated!';
  }

  /// Sends the user back to the plan list after an abandoned checkout.
  ///
  /// The predicate also stops at the first route, so this can never empty the
  /// stack if the plan screen isn't below us.
  void _returnToPlanList() {
    currentStep.value = 2;
    Get.until((route) =>
        route.settings.name == AppRoutes.choosePlanScreen || route.isFirst);
    _showInfo('Checkout cancelled', 'You have not been charged.');
    // The backend overwrote the purchase with a pending one; reload so the
    // screens show the real state.
    loadMySubscription();
  }

  /// Resets the stack to the home tabs and refreshes every tab.
  void _goHome({String? message, String? thenOpen}) {
    if (Get.isSnackbarOpen) Get.closeAllSnackbars();
    Get.offAllNamed(AppRoutes.bottomNavScreen);

    Future.delayed(const Duration(milliseconds: 250), () async {
      try {
        if (Get.isRegistered<AuthController>()) {
          await Get.find<AuthController>().refreshCurrentUser();
        }
      } catch (_) {}

      try {
        if (Get.isRegistered<BottomNavController>()) {
          final nav = Get.find<BottomNavController>();
          nav.selectedIndex.value = 0; // Home screen (SignalScreen)
          nav.refreshAllTabs();
        }
      } catch (_) {}

      if (thenOpen != null) Get.toNamed(thenOpen);
      if (message != null) _showSuccess(message);
    });
  }

  // ─── Snackbar helpers ────────────────────────────────────────────────────

  void _showError(String msg) {
    if (Get.isSnackbarOpen) Get.closeAllSnackbars();
    Get.snackbar(
      'Error',
      msg,
      backgroundColor: const Color(0xFF3A1010),
      colorText: Colors.white,
      snackPosition: SnackPosition.TOP,
      margin: const EdgeInsets.all(16),
      borderRadius: 12,
      duration: const Duration(seconds: 4),
      icon: const Icon(Icons.error_outline, color: Colors.redAccent),
    );
  }

  void _showInfo(String title, String msg) {
    if (Get.isSnackbarOpen) Get.closeAllSnackbars();
    Get.snackbar(
      title,
      msg,
      backgroundColor: const Color(0xFF1E1840),
      colorText: Colors.white,
      snackPosition: SnackPosition.TOP,
      margin: const EdgeInsets.all(16),
      borderRadius: 12,
      duration: const Duration(seconds: 3),
      icon: const Icon(Icons.info_outline, color: Color(0xFF9B6BFF)),
    );
  }

  void _showSuccess(String msg) {
    if (Get.isSnackbarOpen) Get.closeAllSnackbars();
    Get.snackbar(
      'Success',
      msg,
      backgroundColor: const Color(0xFF0F3A1A),
      colorText: Colors.white,
      snackPosition: SnackPosition.TOP,
      margin: const EdgeInsets.all(16),
      borderRadius: 12,
      duration: const Duration(seconds: 3),
      icon: const Icon(Icons.check_circle_outline, color: Colors.greenAccent),
    );
  }

  // ─── Dispose ─────────────────────────────────────────────────────────────

  @override
  void onClose() {
    couponController.dispose();
    super.onClose();
  }
}
