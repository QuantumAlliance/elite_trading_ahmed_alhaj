/// Models for the subscription API (/api/v1/subscription/...).
///
/// Every value shown to the user comes from these models, so prices, cycles,
/// savings and features always match what the backend will charge.

// ─── Billing cycle ────────────────────────────────────────────────────────

enum BillingCycle {
  monthly('monthly', 'month', 'mo'),
  yearly('yearly', 'year', 'yr');

  const BillingCycle(this.api, this.unit, this.short);

  /// Value sent to and received from the API.
  final String api;

  /// 'month' / 'year', for "per month" style labels.
  final String unit;

  /// 'mo' / 'yr', for "$79 /mo" style labels.
  final String short;

  static BillingCycle parse(Object? raw) =>
      raw?.toString().toLowerCase() == 'yearly' ? yearly : monthly;
}

// ─── Pricing ──────────────────────────────────────────────────────────────

/// One entry of a plan's `pricing` object, e.g. `pricing.yearly`.
class CyclePrice {
  final BillingCycle cycle;
  final bool available;
  final double price;

  /// Yearly only: the price spread over 12 months, the amount saved against
  /// 12 monthly payments, and that saving in percent.
  final double? pricePerMonth;
  final double? savings;
  final int? savingsPercent;

  const CyclePrice({
    required this.cycle,
    required this.available,
    required this.price,
    this.pricePerMonth,
    this.savings,
    this.savingsPercent,
  });

  factory CyclePrice.fromJson(BillingCycle cycle, Map<String, dynamic> json) {
    final price = _toDouble(json['price']) ?? 0;
    return CyclePrice(
      cycle: cycle,
      available: (json['available'] as bool? ?? true) && price > 0,
      price: price,
      pricePerMonth: _toDouble(json['pricePerMonth']),
      savings: _toDouble(json['savings']),
      savingsPercent: _toDouble(json['savingsPercent'])?.round(),
    );
  }

  /// Monthly-equivalent cost, used to compare plans across cycles.
  double get perMonth =>
      cycle == BillingCycle.yearly ? (pricePerMonth ?? price / 12) : price;
}

/// The `pricing` object of a plan.
class PlanPricing {
  final String currency;
  final CyclePrice? monthly;
  final CyclePrice? yearly;

  const PlanPricing({this.currency = 'usd', this.monthly, this.yearly});

  /// Reads `pricing`. Plans from a backend without it only have the top-level
  /// monthly `price`, so they are offered monthly only.
  factory PlanPricing.fromPlanJson(Map<String, dynamic> plan) {
    final raw = plan['pricing'];
    if (raw is Map) {
      final pricing = Map<String, dynamic>.from(raw);
      CyclePrice? read(BillingCycle c) {
        final v = pricing[c.api];
        return v is Map
            ? CyclePrice.fromJson(c, Map<String, dynamic>.from(v))
            : null;
      }

      return PlanPricing(
        currency: pricing['currency']?.toString() ?? 'usd',
        monthly: read(BillingCycle.monthly),
        yearly: read(BillingCycle.yearly),
      );
    }
    final price = _toDouble(plan['price']) ?? 0;
    return PlanPricing(
      monthly: CyclePrice(
        cycle: BillingCycle.monthly,
        available: price > 0,
        price: price,
      ),
    );
  }

  CyclePrice? of(BillingCycle cycle) =>
      cycle == BillingCycle.yearly ? yearly : monthly;
}

// ─── Subscription Plan ────────────────────────────────────────────────────

/// One plan from GET /api/v1/subscription.
class SubscriptionPlan {
  final String id;
  final String name;
  final String description;
  final List<String> features;
  final int maxSignalsPerDay;
  final bool includesGoldSignals;
  final bool includesTechnicalAnalysis;
  final bool includesMarketSentiment;
  final bool includesEconomicCalendar;
  final String support;
  final List<String> signalTypes;
  final List<String> allowedCategories;
  final bool isActive;
  final PlanPricing pricing;

  /// Highlighted with a badge only when the backend marks it.
  final bool isPopular;

  const SubscriptionPlan({
    required this.id,
    required this.name,
    this.description = '',
    this.features = const [],
    this.maxSignalsPerDay = 0,
    this.includesGoldSignals = false,
    this.includesTechnicalAnalysis = false,
    this.includesMarketSentiment = false,
    this.includesEconomicCalendar = false,
    this.support = '',
    this.signalTypes = const [],
    this.allowedCategories = const [],
    this.isActive = true,
    this.pricing = const PlanPricing(),
    this.isPopular = false,
  });

  factory SubscriptionPlan.fromJson(Map<String, dynamic> json) {
    List<String> strings(Object? v) =>
        v is List ? v.map((e) => '$e').toList() : const [];

    return SubscriptionPlan(
      id: json['_id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      features: strings(json['features']),
      maxSignalsPerDay: _toDouble(json['maxSignalsPerDay'])?.toInt() ?? 0,
      includesGoldSignals: json['includesGoldSignals'] as bool? ?? false,
      includesTechnicalAnalysis:
          json['includesTechnicalAnalysis'] as bool? ?? false,
      includesMarketSentiment:
          json['includesMarketSentiment'] as bool? ?? false,
      includesEconomicCalendar:
          json['includesEconomicCalendar'] as bool? ?? false,
      support: json['support']?.toString() ?? '',
      signalTypes: strings(json['signalTypes']),
      allowedCategories: strings(json['allowedCategories']),
      isActive: json['isActive'] as bool? ?? true,
      pricing: PlanPricing.fromPlanJson(json),
      isPopular: json['isPopular'] == true || json['popular'] == true,
    );
  }

  /// Price entry for [cycle] when the plan can be bought on it, else null.
  CyclePrice? offer(BillingCycle cycle) {
    final p = pricing.of(cycle);
    return p != null && p.available ? p : null;
  }

  bool offers(BillingCycle cycle) => offer(cycle) != null;

  /// What [cycle] costs, or 0 when the plan isn't offered on it.
  double priceFor(BillingCycle cycle) => offer(cycle)?.price ?? 0;

  /// Monthly price, for places that need a single headline number.
  double get monthlyPrice => priceFor(BillingCycle.monthly);

  /// Icon bundled with the app for this plan.
  String get localEmojiAsset {
    switch (name.toLowerCase()) {
      case 'forex':
        return 'asset/icon/subscription/forex.png';
      case 'crypto':
        return 'asset/icon/subscription/crypto.png';
      default:
        return 'asset/icon/subscription/vip.png';
    }
  }
}

// ─── Purchase ─────────────────────────────────────────────────────────────

/// One purchase from /user/current, /user/purchases or the verify endpoint.
class PurchaseModel {
  final String id;
  final String subscriptionId;
  final String subscriptionName;
  final DateTime startDate;
  final DateTime endDate;
  final bool isFreeTrial;

  /// 'pending' | 'completed' | 'failed' | 'expired' | 'refunded' | 'cancelled'
  final String paymentStatus;
  final double amount;
  final BillingCycle billingCycle;
  final bool isActive;
  final bool autoRenew;

  /// 'paid' | 'trial' | 'promo', when the backend sends it.
  final String? accessType;
  final DateTime? updatedAt;

  /// Features captured when the plan was bought (planSnapshot), falling back
  /// to the populated plan document.
  final List<String> features;

  const PurchaseModel({
    required this.id,
    required this.subscriptionId,
    required this.subscriptionName,
    required this.startDate,
    required this.endDate,
    this.isFreeTrial = false,
    this.paymentStatus = 'pending',
    this.amount = 0,
    this.billingCycle = BillingCycle.monthly,
    this.isActive = false,
    this.autoRenew = false,
    this.accessType,
    this.updatedAt,
    this.features = const [],
  });

  factory PurchaseModel.fromJson(Map<String, dynamic> json) {
    // subscriptionId is a plain id on /purchase/initiate but a populated plan
    // document on /user/purchases and /user/current.
    final rawPlan = json['subscriptionId'];
    final planDoc = rawPlan is Map ? Map<String, dynamic>.from(rawPlan) : null;
    final snapshot = json['planSnapshot'] is Map
        ? Map<String, dynamic>.from(json['planSnapshot'] as Map)
        : null;

    final planId = planDoc?['_id']?.toString() ??
        (rawPlan is String ? rawPlan : null) ??
        snapshot?['subscriptionId']?.toString() ??
        '';
    final name = json['subscriptionName']?.toString().trim() ?? '';
    final featureSource = snapshot?['features'] ?? planDoc?['features'];

    final start = _date(json['startDate']) ?? DateTime.now();
    final end = _date(json['endDate']) ?? DateTime.now();

    return PurchaseModel(
      id: json['_id']?.toString() ?? '',
      subscriptionId: planId,
      subscriptionName: name.isNotEmpty
          ? name
          : (snapshot?['planName'] ?? planDoc?['name'] ?? '').toString(),
      startDate: start,
      endDate: end,
      isFreeTrial: json['isFreeTrial'] as bool? ?? false,
      paymentStatus: json['paymentStatus']?.toString() ?? 'pending',
      amount: _toDouble(json['amount']) ?? 0,
      billingCycle: _cycleOf(json, snapshot, start, end),
      isActive: json['isActive'] as bool? ?? false,
      autoRenew: json['autoRenew'] as bool? ?? false,
      accessType: json['accessType']?.toString(),
      updatedAt: _date(json['updatedAt']),
      features: featureSource is List
          ? featureSource.map((e) => '$e').toList()
          : const [],
    );
  }

  /// The purchase's billing cycle: `billingCycle` on the purchase, else on
  /// its plan snapshot. Older purchases may carry neither; then the paid
  /// period decides (a year-long period is yearly, anything shorter monthly),
  /// so a yearly plan is never mistaken for monthly.
  static BillingCycle _cycleOf(
    Map<String, dynamic> json,
    Map<String, dynamic>? snapshot,
    DateTime start,
    DateTime end,
  ) {
    for (final raw in [json['billingCycle'], snapshot?['billingCycle']]) {
      final v = raw?.toString().toLowerCase();
      if (v == 'yearly' || v == 'monthly') return BillingCycle.parse(v);
    }
    return end.difference(start).inDays >= 180
        ? BillingCycle.yearly
        : BillingCycle.monthly;
  }

  bool get isPaid => paymentStatus == 'completed';
  bool get isPending => paymentStatus == 'pending';

  /// Free access (trial or launch promo) rather than a paid plan.
  bool get isFreeAccess =>
      isFreeTrial || accessType == 'trial' || accessType == 'promo';

  /// Gives access right now: active, inside its period, and paid or free.
  bool grantsAccessAt(DateTime now) =>
      isActive && endDate.isAfter(now) && (isPaid || isFreeAccess);

  /// Label used in the purchase history list.
  String statusLabelAt(DateTime now) {
    switch (paymentStatus) {
      case 'pending':
        return 'Awaiting confirmation';
      case 'failed':
        return 'Payment failed';
      case 'refunded':
        return 'Refunded';
      case 'cancelled':
        return 'Cancelled';
      case 'expired':
        return 'Checkout expired';
    }
    if (grantsAccessAt(now)) return isFreeAccess ? 'Trial active' : 'Active';
    // A period that is over: it ran out, or a switch replaced it.
    return 'Ended';
  }
}

// ─── Checkout verification ────────────────────────────────────────────────

/// GET /subscription/purchase/verify/:sessionId
///
/// [paymentStatus] is the status of that checkout; [subscription] is the
/// user's current subscription after the check.
class CheckoutVerification {
  final String paymentStatus;
  final PurchaseModel? subscription;

  const CheckoutVerification({required this.paymentStatus, this.subscription});

  factory CheckoutVerification.fromJson(Map<String, dynamic> json) {
    final sub = json['subscription'];
    return CheckoutVerification(
      paymentStatus: json['paymentStatus']?.toString() ?? 'pending',
      subscription: sub is Map
          ? PurchaseModel.fromJson(Map<String, dynamic>.from(sub))
          : null,
    );
  }

  bool get isCompleted => paymentStatus == 'completed';

  /// The checkout can no longer be paid.
  bool get isDead => paymentStatus == 'expired' || paymentStatus == 'failed';
}

// ─── Purchase initiation result ───────────────────────────────────────────

/// POST /subscription/purchase/initiate
class PurchaseResult {
  final PurchaseModel? purchase;
  final String? checkoutUrl;
  final String? sessionId;
  final double finalAmount;
  final bool paymentRequired;
  final int? trialDays;

  const PurchaseResult({
    this.purchase,
    this.checkoutUrl,
    this.sessionId,
    this.finalAmount = 0,
    this.paymentRequired = false,
    this.trialDays,
  });

  factory PurchaseResult.fromJson(Map<String, dynamic> json) {
    final p = json['purchase'];
    final url = json['checkoutUrl']?.toString();
    return PurchaseResult(
      purchase: p is Map
          ? PurchaseModel.fromJson(Map<String, dynamic>.from(p))
          : null,
      checkoutUrl: url,
      sessionId: json['sessionId']?.toString(),
      finalAmount: _toDouble(json['finalAmount']) ?? 0,
      // A checkout URL always means Stripe has to take the payment.
      paymentRequired:
          json['paymentRequired'] as bool? ?? (url != null && url.isNotEmpty),
      trialDays: _toDouble(json['trialDays'])?.toInt(),
    );
  }
}

// ─── Trial status ─────────────────────────────────────────────────────────

/// GET /subscription/user/trial-status
class TrialStatusModel {
  final bool hasUsedFreeTrial;
  final bool canStartFreeTrial;
  final DateTime? trialEndDate;
  final String? reason;
  final bool isPromoEligible;
  final int promoLimit;

  /// 'promo' | 'trial', when the backend resolved the offer for this account.
  final String? accessType;
  final int trialDays;
  final String? trialDurationLabel;

  const TrialStatusModel({
    this.hasUsedFreeTrial = false,
    this.canStartFreeTrial = false,
    this.trialEndDate,
    this.reason,
    this.isPromoEligible = false,
    this.promoLimit = 0,
    this.accessType,
    this.trialDays = 0,
    this.trialDurationLabel,
  });

  factory TrialStatusModel.fromJson(Map<String, dynamic> json) {
    return TrialStatusModel(
      hasUsedFreeTrial: json['hasUsedFreeTrial'] as bool? ?? false,
      // Never assume a trial is allowed when the server doesn't say so.
      canStartFreeTrial: json['canStartFreeTrial'] as bool? ?? false,
      trialEndDate: _date(json['trialEndDate']),
      reason: json['reason']?.toString(),
      isPromoEligible: json['isPromoEligible'] as bool? ?? false,
      promoLimit: _toDouble(json['promoLimit'])?.toInt() ?? 0,
      accessType: json['accessType']?.toString(),
      trialDays: _toDouble(json['trialDays'])?.toInt() ?? 0,
      trialDurationLabel: json['trialDurationLabel']?.toString(),
    );
  }
}

// ─── Trial / promo config ─────────────────────────────────────────────────

/// GET /api/v1/subscription/trial-config: the first [promoLimit] verified
/// users get [promoDuration]; everyone after that gets [trialDuration], and no
/// trial at all when [trialOn] is false.
class TrialConfigModel {
  final bool promoOn;
  final int promoLimit;
  final String promoDuration;
  final bool trialOn;
  final String trialDuration;
  final int claimedCount;

  const TrialConfigModel({
    this.promoOn = false,
    this.promoLimit = 0,
    this.promoDuration = '',
    this.trialOn = false,
    this.trialDuration = '',
    this.claimedCount = 0,
  });

  factory TrialConfigModel.fromJson(Map<String, dynamic> json) {
    return TrialConfigModel(
      promoOn: json['promoOn'] as bool? ?? false,
      promoLimit: _toDouble(json['promoLimit'])?.toInt() ?? 0,
      promoDuration: json['promoDuration']?.toString().trim() ?? '',
      trialOn: json['trialOn'] as bool? ?? false,
      trialDuration: json['trialDuration']?.toString().trim() ?? '',
      claimedCount: _toDouble(json['claimedCount'])?.toInt() ?? 0,
    );
  }

  /// '1 Month (30 Days)' → 30, '2 Days' → 2, unreadable → 0. An explicit day
  /// count wins over months.
  static int parseDurationDays(String duration) {
    final lower = duration.toLowerCase();
    final days = RegExp(r'(\d+)\s*day').firstMatch(lower);
    if (days != null) return int.tryParse(days.group(1)!) ?? 0;
    final months = RegExp(r'(\d+)\s*month').firstMatch(lower);
    if (months != null) return (int.tryParse(months.group(1)!) ?? 0) * 30;
    return 0;
  }

  int get promoDays => parseDurationDays(promoDuration);
  int get trialDays => parseDurationDays(trialDuration);

  int get promoSeatsLeft => promoOn && promoLimit > 0
      ? (promoLimit - claimedCount).clamp(0, promoLimit)
      : 0;

  bool get isPromoStillOpen => promoOn && promoSeatsLeft > 0;
}

// ─── Coupon ───────────────────────────────────────────────────────────────

/// POST /api/v1/coupon/validate
class CouponModel {
  final String code;
  final double discount;
  final String discountType; // 'percentage' | 'fixed'
  final List<String> applicablePlans;

  const CouponModel({
    required this.code,
    required this.discount,
    this.discountType = 'percentage',
    this.applicablePlans = const [],
  });

  factory CouponModel.fromJson(Map<String, dynamic> json) {
    return CouponModel(
      code: json['code']?.toString() ?? '',
      discount: _toDouble(json['discount']) ?? 0,
      discountType: json['discountType']?.toString() ?? 'percentage',
      applicablePlans: json['applicablePlans'] is List
          ? (json['applicablePlans'] as List).map((e) => '$e').toList()
          : const [],
    );
  }

  bool get isPercentage => discountType != 'fixed';

  /// An empty list means every plan, as the backend checks it.
  bool appliesToPlan(String planName) =>
      applicablePlans.isEmpty || applicablePlans.contains(planName);

  /// Same maths as calculateDiscountedAmount on the backend.
  double discountedPrice(double price) => isPercentage
      ? (price * (1 - discount / 100)).clamp(0.0, price)
      : (price - discount).clamp(0.0, price);

  double discountAmount(double price) => price - discountedPrice(price);

  String get discountLabel => isPercentage
      ? '${discount.toStringAsFixed(0)}% off'
      : '\$${discount.toStringAsFixed(2)} off';
}

// ─── Helpers ──────────────────────────────────────────────────────────────

double? _toDouble(Object? v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim());
  return null;
}

DateTime? _date(Object? raw) =>
    raw == null ? null : DateTime.tryParse(raw.toString())?.toLocal();
