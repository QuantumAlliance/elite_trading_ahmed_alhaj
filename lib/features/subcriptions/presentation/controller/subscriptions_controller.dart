import 'package:elite_trading/core/routes/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/exceptions/app_exceptions.dart';
import '../../../authentication/presentation/controller/auth_controller.dart';
import '../../../bottom_nab_bar/presentation/controller/bottom_nav_controller.dart';
import '../../data/model/plan_model.dart';
import '../../data/model/subscription_models.dart';
import '../../data/subscription_repository.dart';
import '../../data/subscription_rules.dart';
import '../screen/payment_status_screen.dart';
import '../screen/stripe_webview_screen.dart';
import '../widget/plan_change_dialog.dart';

/// Where the post-checkout confirmation stands.
enum ActivationState { idle, verifying, success, delayed, failed }

/// Screen state for the whole subscription flow. All data comes from
/// [SubscriptionRepository], which caches it and merges duplicate requests,
/// so each screen just says what it needs when it opens:
///
/// | screen           | calls                                        |
/// |------------------|----------------------------------------------|
/// | Choose Plan      | plans, current                               |
/// | Payment          | trial status + trial config (trial offer)    |
/// | Stripe success   | verify/:sessionId (also refreshes current)   |
/// | My Subscription  | plans, current, purchases                    |
/// | Trial screens    | trial status + trial config                  |
class SubscriptionsController extends GetxController {
  SubscriptionsController({
    SubscriptionRepository? repository,
    DateTime Function()? clock,
    Future<bool> Function(PlanAction, SubscriptionPlan, DateTime)? confirm,
    this.pollInterval = const Duration(seconds: 3),
    this.pollTimeout = const Duration(seconds: 90),
  })  : _repo = repository ??
            (Get.isRegistered<SubscriptionRepository>()
                ? Get.find<SubscriptionRepository>()
                : SubscriptionRepository()),
        _now = clock ?? DateTime.now,
        _confirm = confirm ?? confirmPlanChange;

  final SubscriptionRepository _repo;
  final DateTime Function() _now;
  final Future<bool> Function(PlanAction, SubscriptionPlan, DateTime) _confirm;

  /// How often, and for how long, a paid checkout is checked after Stripe.
  final Duration pollInterval;
  final Duration pollTimeout;

  // ─── Step progress ────────────────────────────────────────────────────────

  final RxInt currentStep = 1.obs;
  final int totalSteps = 4;

  void onExplorePlansPressed() {
    currentStep.value = 2;
    Get.toNamed(AppRoutes.choosePlanScreen);
  }

  // ─── Screen entry points ──────────────────────────────────────────────────

  /// Choose Plan: plans and the user's current plan (for the switch rules).
  Future<void> onChoosePlanOpened() async {
    await Future.wait([_loadPlans(), _loadCurrent()]);
    _ensureSelection();
  }

  /// My Subscription: current plan, history, and plans for its features.
  Future<void> onMySubscriptionOpened() =>
      Future.wait([_loadPlans(), _loadCurrent(), _loadPurchases()]);

  /// Pull to refresh on My Subscription: always asks the server.
  Future<void> refreshMySubscription() => Future.wait([
        _loadPlans(),
        _loadCurrent(force: true),
        _loadPurchases(force: true),
      ]);

  /// Screens that show the free-trial offer.
  Future<void> onTrialOfferOpened() => _loadTrial();

  /// Retry button on the plan list.
  Future<void> loadPlans() async {
    await Future.wait([_loadPlans(force: true), _loadCurrent()]);
    _ensureSelection();
  }

  // ─── Plans ────────────────────────────────────────────────────────────────

  final RxList<SubscriptionPlan> plans = <SubscriptionPlan>[].obs;
  final RxBool isPlansLoading = false.obs;
  final RxString plansError = ''.obs;

  final RxString selectedPlanId = ''.obs;
  SubscriptionPlan? get selectedPlan =>
      plans.firstWhereOrNull((p) => p.id == selectedPlanId.value);

  void selectPlan(String id) => selectedPlanId.value = id;

  Future<void> _loadPlans({bool force = false}) async {
    // Only show the loader when there is nothing to show yet.
    if (plans.isEmpty) isPlansLoading.value = true;
    plansError.value = '';
    try {
      plans.assignAll(await _repo.plans(force: force));
    } on AppException catch (e) {
      if (plans.isEmpty) plansError.value = e.message;
    } catch (_) {
      if (plans.isEmpty)
        plansError.value = 'Failed to load plans. Please try again.';
    } finally {
      isPlansLoading.value = false;
    }
  }

  /// Keeps the user's pick; otherwise picks the first plan, in API order,
  /// that can be bought on the selected cycle.
  void _ensureSelection() {
    final picked = selectedPlan;
    if (picked != null &&
        picked.offers(billingCycle.value) &&
        !actionFor(picked).isBlocked) {
      return;
    }
    final buyable = plans.firstWhereOrNull(
        (p) => p.offers(billingCycle.value) && !actionFor(p).isBlocked);
    final next = buyable ?? picked ?? plans.firstOrNull;
    if (next != null) selectedPlanId.value = next.id;
  }

  /// The plan the user is on, when it is in the plan list.
  SubscriptionPlan? get activePlan {
    final active = activeSubscription;
    return active == null ? null : plans.firstWhereOrNull(active.matchesPlan);
  }

  // ─── Billing cycle (Monthly / Yearly tab) ────────────────────────────────

  final Rx<BillingCycle> billingCycle = BillingCycle.monthly.obs;

  bool get isYearly => billingCycle.value == BillingCycle.yearly;

  /// Whether any plan can be bought on [cycle].
  bool anyOffered(BillingCycle cycle) => plans.any((p) => p.offers(cycle));

  /// Highest yearly saving across plans, for the "SAVE x%" tag.
  int get bestYearlySavingsPercent => plans
      .map((p) => p.offer(BillingCycle.yearly)?.savingsPercent ?? 0)
      .fold(0, (a, b) => b > a ? b : a);

  /// Why [plan] can't be bought on the selected cycle, or null when it can.
  String? cycleUnavailableReason(SubscriptionPlan plan) =>
      plan.offers(billingCycle.value)
          ? null
          : '${plan.name} is not available with ${billingCycle.value.api} '
              'billing.';

  void setBillingCycle(BillingCycle cycle) {
    if (billingCycle.value == cycle) return;
    billingCycle.value = cycle;
    clearCoupon(); // a coupon's discount depends on the price
    _ensureSelection();
  }

  /// Price of the selected plan on the selected cycle.
  double get planPrice => selectedPlan?.priceFor(billingCycle.value) ?? 0;

  // ─── Comparison table (built from the plan documents) ────────────────────

  List<PlanComparisonRow> get comparisonRows {
    final list = plans.toList();
    if (list.isEmpty) return const [];
    final rows = <PlanComparisonRow>[];

    void addFlag(String label, bool Function(SubscriptionPlan p) has) {
      if (!list.any(has)) return;
      rows.add(PlanComparisonRow(
        label,
        list.map((p) => PlanComparisonCell(included: has(p))).toList(),
      ));
    }

    bool hasValue(List<String> values, String v) =>
        values.any((x) => x.toLowerCase() == v.toLowerCase());

    for (final c in _distinct((p) => p.allowedCategories)) {
      addFlag('$c signals', (p) => hasValue(p.allowedCategories, c));
    }
    for (final t in _distinct((p) => p.signalTypes)) {
      addFlag('$t signals', (p) => hasValue(p.signalTypes, t));
    }
    addFlag('Gold & metals', (p) => p.includesGoldSignals);
    addFlag('Technical analysis', (p) => p.includesTechnicalAnalysis);
    addFlag('Market sentiment', (p) => p.includesMarketSentiment);
    addFlag('Economic calendar', (p) => p.includesEconomicCalendar);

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

  List<String> _distinct(List<String> Function(SubscriptionPlan p) of) {
    final seen = <String, String>{};
    for (final p in plans) {
      for (final raw in of(p)) {
        final v = raw.trim();
        if (v.isNotEmpty)
          seen.putIfAbsent(v.toLowerCase(), () => _capitalize(v));
      }
    }
    return seen.values.toList();
  }

  String _capitalize(String v) =>
      v.isEmpty ? v : '${v[0].toUpperCase()}${v.substring(1)}';

  // ─── Current subscription & history ───────────────────────────────────────

  final Rx<PurchaseModel?> currentPurchase = Rx<PurchaseModel?>(null);
  final RxList<PurchaseModel> purchases = <PurchaseModel>[].obs;
  final RxBool isSubscriptionLoading = false.obs;
  final RxString subscriptionError = ''.obs;

  Future<void> _loadCurrent({bool force = false}) async {
    if (currentPurchase.value == null) isSubscriptionLoading.value = true;
    try {
      currentPurchase.value = await _repo.current(force: force);
    } catch (e) {
      debugPrint('Loading the current subscription failed: $e');
    } finally {
      isSubscriptionLoading.value = false;
    }
  }

  Future<void> _loadPurchases({bool force = false}) async {
    subscriptionError.value = '';
    try {
      purchases.assignAll(await _repo.purchases(force: force));
    } on AppException catch (e) {
      subscriptionError.value = e.message;
    } catch (_) {
      subscriptionError.value = 'Could not load your purchase history.';
    }
  }

  /// What the user has right now (paid, trial or promo), or null.
  ActiveSubscription? get activeSubscription =>
      ActiveSubscription.resolve(currentPurchase.value, _now());

  /// Name printed on the membership card.
  String get memberName {
    if (Get.isRegistered<AuthController>()) {
      final name = Get.find<AuthController>().currentUser.value?.displayName;
      if (name != null && name.trim().isNotEmpty) return name;
    }
    return 'Member';
  }

  /// The latest checkout that was started but never paid.
  PurchaseModel? get abandonedCheckout {
    final latest = purchases.firstOrNull;
    return latest != null && latest.isPending ? latest : null;
  }

  PlanAction actionFor(SubscriptionPlan plan) => SubscriptionRules.actionFor(
        plan,
        billingCycle.value,
        activeSubscription,
        now: _now(),
      );

  /// Opens the plan list from My Subscription with [planId] pre-selected and
  /// the tab on the cycle the user pays now.
  void openPlanList({String? planId}) {
    currentStep.value = 2;
    final active = activeSubscription;
    if (active != null && active.isPaid) {
      billingCycle.value = active.billingCycle;
    }
    if (planId != null) selectPlan(planId);
    Get.toNamed(AppRoutes.choosePlanScreen);
  }

  // ─── Plan list → payment step ─────────────────────────────────────────────

  Future<void> onContinuePressed() async {
    final plan = selectedPlan;
    if (plan == null) return _showError('Please select a plan to continue.');
    final reason = cycleUnavailableReason(plan);
    if (reason != null) return _showError(reason);

    final action = actionFor(plan);
    if (action.isBlocked) {
      return _showError(SubscriptionRules.blockedReason(action.active!));
    }
    if (action.needsConfirmation && !await _confirm(action, plan, _now())) {
      return;
    }
    clearCoupon();
    currentStep.value = 3;
    Get.toNamed(AppRoutes.addPrementScreen);
  }

  // ─── Free trial ───────────────────────────────────────────────────────────

  final Rx<TrialStatusModel?> trialStatus = Rx<TrialStatusModel?>(null);
  final Rx<TrialConfigModel?> trialConfig = Rx<TrialConfigModel?>(null);
  final RxBool isTrialEligible = false.obs;
  final RxBool isTrialStatusLoading = false.obs;
  final RxString trialStatusError = ''.obs;

  Future<void> _loadTrial({bool force = false}) async {
    if (trialStatus.value == null) isTrialStatusLoading.value = true;
    trialStatusError.value = '';
    await Future.wait([
      _repo.trialStatus(force: force).then((s) {
        trialStatus.value = s;
        isTrialEligible.value = s.canStartFreeTrial;
      }).catchError((Object e) {
        // Never offer a trial the server hasn't confirmed.
        isTrialEligible.value = false;
        trialStatusError.value = e is AppException
            ? e.message
            : 'Unable to verify free-trial eligibility.';
      }),
      _repo
          .trialConfig()
          .then((c) => trialConfig.value = c)
          .catchError((Object e) {
        debugPrint('Loading the trial config failed: $e');
        return trialConfig.value ?? const TrialConfigModel();
      }),
    ]);
    isTrialStatusLoading.value = false;
  }

  String get trialUnavailableReason => trialStatusError.value.isNotEmpty
      ? trialStatusError.value
      : trialStatus.value?.reason ??
          'Free trial is not available for this account.';

  /// Whether this account gets the launch promo rather than the normal trial.
  bool get isPromoTrial {
    final status = trialStatus.value;
    if (status?.accessType != null) return status!.isPromoEligible;
    return trialConfig.value?.isPromoStillOpen ?? false;
  }

  int get promoLimit {
    final fromStatus = trialStatus.value?.promoLimit ?? 0;
    return fromStatus > 0 ? fromStatus : trialConfig.value?.promoLimit ?? 0;
  }

  /// Free days for this account, or 0 while unknown.
  int get trialDays {
    final fromStatus = trialStatus.value?.trialDays ?? 0;
    if (fromStatus > 0) return fromStatus;
    final config = trialConfig.value;
    if (config == null) return 0;
    if (isPromoTrial) return config.promoDays;
    return config.trialOn ? config.trialDays : 0;
  }

  /// The admin's label for the offer, e.g. '1 Month (30 Days)'; empty while
  /// unknown.
  String get trialDurationLabel {
    final fromStatus = trialStatus.value?.trialDurationLabel?.trim() ?? '';
    if (fromStatus.isNotEmpty) return fromStatus;
    final config = trialConfig.value;
    if (config == null) return '';
    if (isPromoTrial) return config.promoDuration;
    return config.trialOn ? config.trialDuration : '';
  }

  /// '1 Month (30 Days)' → '1 Month'.
  String get trialDurationShortLabel {
    final label = trialDurationLabel;
    final short = label.replaceAll(RegExp(r'\s*\([^)]*\)'), '').trim();
    return short.isEmpty ? label : short;
  }

  String get trialHeadlineLabel {
    final label = trialDurationShortLabel;
    return label.isEmpty ? 'Free Trial' : '$label Free';
  }

  String get trialShortLabel {
    if (!isTrialEligible.value) return 'Not available';
    final label = trialDurationShortLabel;
    return label.isEmpty ? 'Available' : '$label free';
  }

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
    final text = StringBuffer(label.isEmpty
        ? 'No payment is taken today — billing starts when your free trial ends.'
        : 'You get $label free. No payment is taken today — billing starts '
            'when the trial ends.');
    final config = trialConfig.value;
    if (config != null && config.promoLimit > 0) {
      if (isPromoTrial) {
        final left = config.promoSeatsLeft;
        text.write(left > 0
            ? ' You are one of the first ${config.promoLimit} verified members'
                ' ($left ${left == 1 ? 'spot' : 'spots'} left).'
            : ' You are one of the first ${config.promoLimit} verified members.');
      } else if (config.promoOn && config.promoDuration.isNotEmpty) {
        text.write(' The ${config.promoDuration} launch offer for the first'
            ' ${config.promoLimit} members is now closed.');
      }
    }
    return text.toString();
  }

  /// Date the trial ends, when known.
  String get firstChargeDate {
    final end = trialStatus.value?.trialEndDate;
    if (end != null) return SubscriptionRules.formatDate(end);
    return trialDays > 0
        ? SubscriptionRules.formatDate(_now().add(Duration(days: trialDays)))
        : '';
  }

  // ─── Coupon ───────────────────────────────────────────────────────────────

  final TextEditingController couponController = TextEditingController();
  final Rx<CouponModel?> appliedCoupon = Rx<CouponModel?>(null);
  final RxBool isCouponLoading = false.obs;
  final RxString couponError = ''.obs;

  double get couponDiscount =>
      appliedCoupon.value?.discountAmount(planPrice) ?? 0;

  double get dueToday =>
      appliedCoupon.value?.discountedPrice(planPrice) ?? planPrice;

  void clearCoupon() {
    couponController.clear();
    appliedCoupon.value = null;
    couponError.value = '';
  }

  Future<void> applyCoupon() async {
    final code = couponController.text.trim().toUpperCase();
    final plan = selectedPlan;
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
      final coupon = await _repo.validateCoupon(code);
      if (!coupon.appliesToPlan(plan.name)) {
        appliedCoupon.value = null;
        couponError.value =
            'This coupon is not applicable to the ${plan.name} plan.';
        return;
      }
      appliedCoupon.value = coupon;
      _showSuccess('Coupon applied — ${coupon.discountLabel} '
          '(-\$${coupon.discountAmount(planPrice).toStringAsFixed(2)})');
    } on AppException catch (e) {
      appliedCoupon.value = null;
      couponError.value = e.message;
    } catch (_) {
      appliedCoupon.value = null;
      couponError.value = 'Invalid coupon code.';
    } finally {
      isCouponLoading.value = false;
    }
  }

  // ─── Purchase ─────────────────────────────────────────────────────────────

  final RxBool isPurchaseLoading = false.obs;

  Future<void> onStartFreeTrialPressed() async {
    if (selectedPlan == null) return _showError('No plan selected.');
    if (!isTrialEligible.value) return _showError(trialUnavailableReason);
    await _purchase(isFreeTrial: true);
  }

  Future<void> onPaidPurchasePressed() async {
    final plan = selectedPlan;
    if (plan == null) return _showError('No plan selected.');
    final reason = cycleUnavailableReason(plan);
    if (reason != null) return _showError(reason);
    final action = actionFor(plan);
    if (action.isBlocked) {
      return _showError(SubscriptionRules.blockedReason(action.active!));
    }
    await _purchase(isFreeTrial: false);
  }

  Future<void> _purchase({required bool isFreeTrial}) async {
    if (isPurchaseLoading.value) return; // no double taps
    final plan = selectedPlan!;
    // A trial is always the monthly plan.
    final cycle = isFreeTrial ? BillingCycle.monthly : billingCycle.value;
    isPurchaseLoading.value = true;
    try {
      final startedAt = _now();
      final result = await _repo.initiatePurchase(
        planId: plan.id,
        cycle: cycle,
        isFreeTrial: isFreeTrial,
        couponCode: isFreeTrial ? null : appliedCoupon.value?.code,
      );

      if (result.paymentRequired) {
        final url = result.checkoutUrl;
        if (url == null || url.isEmpty) {
          throw ServerException(
              'The payment service did not return a checkout page.', null);
        }
        isPurchaseLoading.value = false;
        Get.to(
          () => StripeWebViewScreen(
            checkoutUrl: url,
            onSuccess: (sessionId) => _startActivationCheck(
              plan: plan,
              cycle: cycle,
              amount: result.finalAmount,
              startedAt: startedAt,
              sessionId: (sessionId != null && sessionId.isNotEmpty)
                  ? sessionId
                  : result.sessionId,
            ),
            onCancel: _returnToPlanList,
          ),
          transition: Transition.upToDown,
        );
        return;
      }

      // Free trial or 100% coupon: the server answers with it active.
      final purchase = result.purchase;
      if (purchase == null || !purchase.grantsAccessAt(_now())) {
        throw ServerException(
            'The server did not confirm the activation.', null);
      }
      currentPurchase.value = purchase;
      _showActivated(
        plan: plan,
        purchase: purchase,
        isTrial: isFreeTrial,
        trialDays: result.trialDays ?? trialDays,
      );
    } on AppException catch (e) {
      _showError(e.message);
    } catch (_) {
      _showError('Purchase failed. Please try again.');
    } finally {
      isPurchaseLoading.value = false;
    }
  }

  // ─── After Stripe: confirm the payment ────────────────────────────────────

  final Rx<ActivationState> activationState = ActivationState.idle.obs;
  final Rx<SubscriptionPlan?> activationPlan = Rx<SubscriptionPlan?>(null);
  final Rx<PurchaseModel?> activatedPurchase = Rx<PurchaseModel?>(null);
  final Rx<BillingCycle> activationCycle = BillingCycle.monthly.obs;
  final RxBool activationIsTrial = false.obs;
  final RxInt activationTrialDays = 0.obs;
  final RxDouble activationAmount = 0.0.obs;
  final RxInt activationElapsed = 0.obs;

  String? _sessionId;
  DateTime? _startedAt;
  int _run = 0;

  void _startActivationCheck({
    required SubscriptionPlan plan,
    required BillingCycle cycle,
    required double amount,
    required DateTime startedAt,
    String? sessionId,
  }) {
    prepareActivation(
      plan: plan,
      cycle: cycle,
      amount: amount,
      startedAt: startedAt,
      sessionId: sessionId,
    );
    currentStep.value = 4;
    Get.off(() => const PaymentStatusScreen(), transition: Transition.fadeIn);
    pollActivation();
  }

  @visibleForTesting
  void prepareActivation({
    required SubscriptionPlan plan,
    required BillingCycle cycle,
    required double amount,
    required DateTime startedAt,
    String? sessionId,
  }) {
    _sessionId = sessionId;
    _startedAt = startedAt;
    activationPlan.value = plan;
    activationCycle.value = cycle;
    activatedPurchase.value = null;
    activationIsTrial.value = false;
    activationAmount.value = amount;
  }

  /// Checks the checkout until it is confirmed, has failed, or [pollTimeout]
  /// passes. Also used by the "Check again" button.
  Future<void> pollActivation() async {
    final plan = activationPlan.value;
    if (plan == null) return;
    final run = ++_run;
    activationState.value = ActivationState.verifying;
    activationElapsed.value = 0;
    final watch = Stopwatch()..start(); // real time, whatever the clock says

    while (run == _run) {
      final outcome = await _checkOnce(plan);
      if (run != _run) return;
      if (outcome != null) {
        activationState.value =
            outcome ? ActivationState.success : ActivationState.failed;
        return;
      }
      final elapsed = watch.elapsed;
      activationElapsed.value = elapsed.inSeconds;
      if (elapsed >= pollTimeout) break;
      await Future.delayed(pollInterval);
    }
    if (run == _run) activationState.value = ActivationState.delayed;
  }

  /// true = active, false = the checkout failed or expired, null = not yet.
  Future<bool?> _checkOnce(SubscriptionPlan plan) async {
    try {
      final sessionId = _sessionId;
      if (sessionId != null && sessionId.isNotEmpty) {
        final v = await _repo.verifyCheckout(sessionId);
        if (v.isCompleted) {
          activatedPurchase.value = v.subscription;
          if (v.subscription != null) currentPurchase.value = v.subscription;
          return true;
        }
        return v.isDead ? false : null;
      }
      // No session id: watch the current plan instead.
      final current = await _repo.current(force: true);
      currentPurchase.value = current;
      if (SubscriptionRules.isActivatedBy(current,
          planId: plan.id, initiatedAt: _startedAt ?? _now(), now: _now())) {
        activatedPurchase.value = current;
        return true;
      }
    } catch (e) {
      debugPrint('Payment check failed: $e');
    }
    return null;
  }

  /// Free trial and 100%-coupon purchases come back already active.
  void _showActivated({
    required SubscriptionPlan plan,
    required PurchaseModel purchase,
    required bool isTrial,
    required int trialDays,
  }) {
    _run++;
    activationPlan.value = plan;
    activationCycle.value = purchase.billingCycle;
    activatedPurchase.value = purchase;
    activationIsTrial.value = isTrial;
    activationTrialDays.value = trialDays;
    activationAmount.value = purchase.amount;
    activationState.value = ActivationState.success;
    currentStep.value = 4;
    Get.to(() => const PaymentStatusScreen(), transition: Transition.fadeIn);
  }

  /// Leaves the status screen. While still checking this stops the polling;
  /// the plan still activates on the server when Stripe confirms it.
  void finishActivation({bool openMySubscription = false}) {
    _run++;
    final success = activationState.value == ActivationState.success;
    activationState.value = ActivationState.idle;
    _goHome(
      message: success ? _activationMessage() : null,
      thenOpen: openMySubscription ? AppRoutes.mySubscriptionScreen : null,
      planChanged: success,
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

  /// Back to the plan list after a checkout was left.
  void _returnToPlanList() {
    currentStep.value = 2;
    _repo.checkoutAbandoned();
    Get.until((route) =>
        route.settings.name == AppRoutes.choosePlanScreen || route.isFirst);
    _showInfo('Checkout cancelled', 'You have not been charged.');
  }

  /// Back to the home tabs. When the plan changed, the profile and the tabs
  /// reload so signal access matches the new plan.
  void _goHome({String? message, String? thenOpen, bool planChanged = false}) {
    if (Get.isSnackbarOpen) Get.closeAllSnackbars();
    Get.offAllNamed(AppRoutes.bottomNavScreen);

    Future.delayed(const Duration(milliseconds: 250), () async {
      if (planChanged) {
        try {
          if (Get.isRegistered<AuthController>()) {
            await Get.find<AuthController>().refreshCurrentUser();
          }
          if (Get.isRegistered<BottomNavController>()) {
            final nav = Get.find<BottomNavController>();
            nav.selectedIndex.value = 0;
            nav.refreshAllTabs();
          }
        } catch (_) {}
      }
      if (thenOpen != null) Get.toNamed(thenOpen);
      if (message != null) _showSuccess(message);
    });
  }

  // ─── Snackbars ────────────────────────────────────────────────────────────

  void _snack(
      String title, String msg, Color bg, IconData icon, Color iconColor,
      {int seconds = 3}) {
    if (Get.isSnackbarOpen) Get.closeAllSnackbars();
    Get.snackbar(
      title,
      msg,
      backgroundColor: bg,
      colorText: Colors.white,
      snackPosition: SnackPosition.TOP,
      margin: const EdgeInsets.all(16),
      borderRadius: 12,
      duration: Duration(seconds: seconds),
      icon: Icon(icon, color: iconColor),
    );
  }

  void _showError(String msg) => _snack('Error', msg, const Color(0xFF3A1010),
      Icons.error_outline, Colors.redAccent,
      seconds: 4);

  void _showInfo(String title, String msg) => _snack(title, msg,
      const Color(0xFF1E1840), Icons.info_outline, const Color(0xFF9B6BFF));

  void _showSuccess(String msg) => _snack('Success', msg,
      const Color(0xFF0F3A1A), Icons.check_circle_outline, Colors.greenAccent);

  @override
  void onClose() {
    couponController.dispose();
    super.onClose();
  }
}
