/// Dart models matching backend subscription interfaces.
///
/// Backend source:
///   backend/src/modules/basic_modules/subscription/subscription.interface.ts
///   backend/src/modules/basic_modules/subscription/subscription.model.ts

// ─── Subscription Plan ────────────────────────────────────────────────────

class SubscriptionPlan {
  final String id;
  final String name;
  final String description;
  final double price;
  final String? monthly;
  final String? yearly;
  final bool yearlyEnabled;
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
  final String? emoji;
  final String? color;

  /// Yearly price from the backend. Null while the backend only has a monthly
  /// price (it ignores billingCycle 'yearly' and charges the monthly amount),
  /// so the app never shows a yearly price it can't charge.
  final double? yearlyPrice;

  const SubscriptionPlan({
    required this.id,
    required this.name,
    required this.description,
    required this.price,
    this.monthly,
    this.yearly,
    required this.yearlyEnabled,
    required this.features,
    required this.maxSignalsPerDay,
    required this.includesGoldSignals,
    required this.includesTechnicalAnalysis,
    required this.includesMarketSentiment,
    required this.includesEconomicCalendar,
    required this.support,
    required this.signalTypes,
    required this.allowedCategories,
    required this.isActive,
    this.emoji,
    this.color,
    this.yearlyPrice,
  });

  /// Accepts the likely names for the yearly amount: a number in
  /// yearlyPrice / priceYearly / yearly, or a nested { yearly: { price } }.
  static double? _parseYearlyPrice(Map<String, dynamic> json) {
    double? num_(dynamic v) {
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v.trim());
      if (v is Map) return num_(v['price'] ?? v['amount']);
      return null;
    }

    for (final key in ['yearlyPrice', 'priceYearly', 'annualPrice', 'yearly']) {
      final v = num_(json[key]);
      if (v != null && v > 0) return v;
    }
    final prices = json['prices'];
    if (prices is Map) {
      final v = num_(prices['yearly']);
      if (v != null && v > 0) return v;
    }
    return null;
  }

  factory SubscriptionPlan.fromJson(Map<String, dynamic> json) {
    return SubscriptionPlan(
      id: json['_id']?.toString() ?? '',
      name: json['name'] as String? ?? '',
      description: json['description'] as String? ?? '',
      price: (json['price'] as num?)?.toDouble() ?? 0.0,
      monthly: json['monthly']?.toString(),
      yearly: json['yearly']?.toString(),
      yearlyEnabled: json['yearlyEnabled'] as bool? ?? true,
      features: List<String>.from(json['features'] as List? ?? []),
      maxSignalsPerDay: json['maxSignalsPerDay'] as int? ?? 10,
      includesGoldSignals: json['includesGoldSignals'] as bool? ?? false,
      includesTechnicalAnalysis:
          json['includesTechnicalAnalysis'] as bool? ?? false,
      includesMarketSentiment:
          json['includesMarketSentiment'] as bool? ?? false,
      includesEconomicCalendar:
          json['includesEconomicCalendar'] as bool? ?? false,
      support: json['support'] as String? ?? 'basic',
      signalTypes: List<String>.from(json['signalTypes'] as List? ?? []),
      allowedCategories:
          List<String>.from(json['allowedCategories'] as List? ?? []),
      isActive: json['isActive'] as bool? ?? true,
      emoji: json['emoji'] as String?,
      color: json['color'] as String?,
      yearlyPrice: _parseYearlyPrice(json),
    );
  }

  /// Whether this plan can really be bought yearly.
  bool get hasYearly => yearlyEnabled && (yearlyPrice ?? 0) > 0;

  /// The amount charged for [cycle] ('monthly' | 'yearly').
  double priceFor(String cycle) =>
      cycle == 'yearly' && hasYearly ? yearlyPrice! : price;

  /// Yearly price spread over 12 months, for the "$x/mo" hint.
  double? get yearlyPerMonth => hasYearly ? yearlyPrice! / 12 : null;

  /// Whole-percent saving of yearly over 12 × monthly, or 0.
  int get yearlySavingsPercent {
    if (!hasYearly || price <= 0) return 0;
    final full = price * 12;
    final pct = ((full - yearlyPrice!) / full * 100).floor();
    return pct > 0 ? pct : 0;
  }

  /// Local emoji asset path based on plan name
  String get localEmojiAsset {
    switch (name.toLowerCase()) {
      case 'vip':
        return 'asset/icon/subscription/vip.png';
      case 'forex':
        return 'asset/icon/subscription/forex.png';
      case 'crypto':
        return 'asset/icon/subscription/crypto.png';
      default:
        return 'asset/icon/subscription/vip.png';
    }
  }

  bool get isPopular => name.toLowerCase() == 'vip';
}

// ─── Purchase ─────────────────────────────────────────────────────────────

/// One purchase document from /subscription/user/current or /user/purchases.
///
/// The backend keeps a single purchase document per user and overwrites it on
/// every /purchase/initiate call, so a `pending` document is an unfinished
/// checkout, not a second subscription.
class PurchaseModel {
  final String id;
  final String userId;
  final String subscriptionId;
  final String subscriptionName;
  final DateTime startDate;
  final DateTime endDate;
  final bool isFreeTrial;
  final DateTime? freeTrialEndDate;
  final String paymentStatus;
  final double amount;
  final String billingCycle;
  final bool isActive;
  final bool autoRenew;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// Features captured when the plan was bought (planSnapshot), falling back
  /// to the populated plan document.
  final List<String> features;

  const PurchaseModel({
    required this.id,
    required this.userId,
    required this.subscriptionId,
    required this.subscriptionName,
    required this.startDate,
    required this.endDate,
    required this.isFreeTrial,
    this.freeTrialEndDate,
    required this.paymentStatus,
    required this.amount,
    required this.billingCycle,
    required this.isActive,
    this.autoRenew = false,
    this.createdAt,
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

    final planId = planDoc != null
        ? planDoc['_id']?.toString() ?? ''
        : rawPlan?.toString() ?? snapshot?['subscriptionId']?.toString() ?? '';

    final name = (json['subscriptionName'] as String?)?.trim();
    final featureSource = snapshot?['features'] ?? planDoc?['features'];

    return PurchaseModel(
      id: json['_id']?.toString() ?? '',
      userId: json['userId']?.toString() ?? '',
      subscriptionId: planId,
      subscriptionName: name != null && name.isNotEmpty
          ? name
          : (snapshot?['planName'] ?? planDoc?['name'] ?? '').toString(),
      startDate: _date(json['startDate']) ?? DateTime.now(),
      endDate: _date(json['endDate']) ?? DateTime.now(),
      isFreeTrial: json['isFreeTrial'] as bool? ?? false,
      freeTrialEndDate: _date(json['freeTrialEndDate']),
      paymentStatus: json['paymentStatus'] as String? ?? 'pending',
      amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
      billingCycle: json['billingCycle'] as String? ?? 'monthly',
      isActive: json['isActive'] as bool? ?? false,
      autoRenew: json['autoRenew'] as bool? ?? false,
      createdAt: _date(json['createdAt']),
      updatedAt: _date(json['updatedAt']),
      features: featureSource is List
          ? featureSource.map((e) => '$e').toList()
          : const [],
    );
  }

  static DateTime? _date(dynamic raw) =>
      raw == null ? null : DateTime.tryParse(raw.toString())?.toLocal();

  bool get isPaid => paymentStatus == 'completed';
  bool get isPending => paymentStatus == 'pending';

  /// Paid (or trial) and still inside its period.
  bool isLiveAt(DateTime now) => isActive && isPaid && endDate.isAfter(now);

  /// Label used in the purchase history list.
  String statusLabelAt(DateTime now) {
    if (isPending) return 'Awaiting confirmation';
    if (paymentStatus == 'failed') return 'Payment failed';
    if (paymentStatus == 'refunded') return 'Refunded';
    if (paymentStatus == 'cancelled') return 'Cancelled';
    if (paymentStatus == 'expired') return 'Checkout expired';
    if (isLiveAt(now)) return isFreeTrial ? 'Trial active' : 'Active';
    // Paid period that is over: ran out, or was replaced by a switch.
    return 'Ended';
  }
}

// ─── Checkout verification ────────────────────────────────────────────────

/// GET /subscription/purchase/verify/:sessionId
///
/// [paymentStatus] is the status of that checkout session ('pending',
/// 'completed', 'failed', 'expired'); [subscription] is the user's current
/// subscription after the check.
class CheckoutVerification {
  final String paymentStatus;
  final PurchaseModel? subscription;

  const CheckoutVerification({required this.paymentStatus, this.subscription});

  factory CheckoutVerification.fromJson(Map<String, dynamic> json) {
    final sub = json['subscription'];
    return CheckoutVerification(
      paymentStatus: json['paymentStatus']?.toString() ?? 'pending',
      subscription: sub is Map<String, dynamic>
          ? PurchaseModel.fromJson(sub)
          : null,
    );
  }

  bool get isCompleted => paymentStatus == 'completed';
  bool get isDead => paymentStatus == 'expired' || paymentStatus == 'failed';
}

// ─── Purchase Initiation Result ───────────────────────────────────────────

class PurchaseResult {
  final PurchaseModel purchase;
  final String? checkoutUrl;
  final String? sessionId;
  final double finalAmount;
  final String? couponApplied;
  final bool paymentRequired;
  final String? accessType;
  final int? trialDays;
  final String? nextStep;

  const PurchaseResult({
    required this.purchase,
    this.checkoutUrl,
    this.sessionId,
    required this.finalAmount,
    this.couponApplied,
    required this.paymentRequired,
    this.accessType,
    this.trialDays,
    this.nextStep,
  });

  factory PurchaseResult.fromJson(Map<String, dynamic> json) {
    final purchaseJson = json['purchase'] as Map<String, dynamic>?;
    return PurchaseResult(
      purchase: purchaseJson != null
          ? PurchaseModel.fromJson(purchaseJson)
          : PurchaseModel(
              id: '',
              userId: '',
              subscriptionId: '',
              subscriptionName: '',
              startDate: DateTime.now(),
              endDate: DateTime.now(),
              isFreeTrial: false,
              paymentStatus: 'pending',
              amount: 0,
              billingCycle: 'monthly',
              isActive: false,
            ),
      checkoutUrl: json['checkoutUrl'] as String?,
      sessionId: json['sessionId'] as String?,
      finalAmount: (json['finalAmount'] as num?)?.toDouble() ?? 0.0,
      couponApplied: json['couponApplied'] as String?,
      paymentRequired: json['paymentRequired'] as bool? ?? false,
      accessType: json['accessType'] as String?,
      trialDays: json['trialDays'] as int?,
      nextStep: json['nextStep'] as String?,
    );
  }
}

// ─── Trial Status ─────────────────────────────────────────────────────────

class TrialStatusModel {
  final bool hasUsedFreeTrial;
  final bool? isTrialActive;
  final DateTime? trialEndDate;
  final bool canStartFreeTrial;
  final String? reason;

  /// Welcome-offer details resolved by the backend for this account:
  /// the promo window covers verified users up to [promoLimit].
  final int verificationOrder;
  final int promoLimit;
  final int promoClaimedCount;
  final bool isPromoEligible;
  final String? accessType; // 'promo' | 'trial'
  final int trialDays;
  final String? trialDurationLabel;

  const TrialStatusModel({
    required this.hasUsedFreeTrial,
    this.isTrialActive,
    this.trialEndDate,
    required this.canStartFreeTrial,
    this.reason,
    this.verificationOrder = 0,
    this.promoLimit = 0,
    this.promoClaimedCount = 0,
    this.isPromoEligible = false,
    this.accessType,
    this.trialDays = 0,
    this.trialDurationLabel,
  });

  factory TrialStatusModel.fromJson(Map<String, dynamic> json) {
    return TrialStatusModel(
      hasUsedFreeTrial: json['hasUsedFreeTrial'] as bool? ?? false,
      isTrialActive: json['isTrialActive'] as bool?,
      trialEndDate:
          DateTime.tryParse(json['trialEndDate']?.toString() ?? ''),
      canStartFreeTrial: json['canStartFreeTrial'] as bool? ?? true,
      reason: json['reason'] as String?,
      verificationOrder: (json['verificationOrder'] as num?)?.toInt() ?? 0,
      promoLimit: (json['promoLimit'] as num?)?.toInt() ?? 0,
      promoClaimedCount: (json['promoClaimedCount'] as num?)?.toInt() ?? 0,
      isPromoEligible: json['isPromoEligible'] as bool? ?? false,
      accessType: json['accessType'] as String?,
      trialDays: (json['trialDays'] as num?)?.toInt() ?? 0,
      trialDurationLabel: json['trialDurationLabel'] as String?,
    );
  }
}

// ─── Trial / Promo config ─────────────────────────────────────────────────

/// GET /api/v1/subscription/trial-config
///
/// Backend source: backend/src/utils/welcomeTrial.ts — the first [promoLimit]
/// verified users get [promoDuration]; everyone after that gets
/// [trialDuration], and no trial at all when [trialOn] is false.
class TrialConfigModel {
  final bool promoOn;
  final int promoLimit;
  final String promoDuration;
  final bool trialOn;
  final String trialDuration;
  final int verifiedUserCount;
  final int claimedCount;

  const TrialConfigModel({
    required this.promoOn,
    required this.promoLimit,
    required this.promoDuration,
    required this.trialOn,
    required this.trialDuration,
    required this.verifiedUserCount,
    required this.claimedCount,
  });

  factory TrialConfigModel.fromJson(Map<String, dynamic> json) {
    return TrialConfigModel(
      promoOn: json['promoOn'] as bool? ?? false,
      promoLimit: (json['promoLimit'] as num?)?.toInt() ?? 0,
      promoDuration: json['promoDuration']?.toString().trim() ?? '',
      trialOn: json['trialOn'] as bool? ?? false,
      trialDuration: json['trialDuration']?.toString().trim() ?? '',
      verifiedUserCount: (json['verifiedUserCount'] as num?)?.toInt() ?? 0,
      claimedCount: (json['claimedCount'] as num?)?.toInt() ?? 0,
    );
  }

  /// Mirrors parseTrialDurationDays on the backend, except that an
  /// unreadable/empty label yields 0 so the UI can stay quiet about the length
  /// instead of inventing one. Prefers an explicit day count when the label
  /// carries both, e.g. '1 Month (30 Days)'.
  static int parseDurationDays(String duration) {
    final lower = duration.toLowerCase();
    final days = RegExp(r'(\d+)\s*day').firstMatch(lower);
    if (days != null) {
      final parsed = int.tryParse(days.group(1)!);
      if (parsed != null && parsed > 0) return parsed;
    }
    final months = RegExp(r'(\d+)\s*month').firstMatch(lower);
    if (months != null) {
      final parsed = int.tryParse(months.group(1)!);
      if (parsed != null && parsed > 0) return parsed * 30;
    }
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

/// Mirrors the coupon document returned by POST /api/v1/coupon/validate.
///
/// Backend source: backend/src/modules/basic_modules/coupon/coupon.interface.ts
class CouponModel {
  final String id;
  final String code;
  final double discount;
  final String discountType; // 'percentage' | 'fixed'
  final String status;
  final int limit;
  final int used;
  final DateTime? expiryDate;
  final List<String> applicablePlans;

  const CouponModel({
    required this.id,
    required this.code,
    required this.discount,
    required this.discountType,
    required this.status,
    required this.limit,
    required this.used,
    this.expiryDate,
    required this.applicablePlans,
  });

  factory CouponModel.fromJson(Map<String, dynamic> json) {
    final rawDiscount = json['discount'];
    return CouponModel(
      id: json['_id']?.toString() ?? '',
      code: json['code'] as String? ?? '',
      discount: rawDiscount is num
          ? rawDiscount.toDouble()
          : double.tryParse(rawDiscount?.toString() ?? '') ?? 0.0,
      discountType: json['discountType'] as String? ?? 'percentage',
      status: json['status'] as String? ?? 'Active',
      limit: (json['limit'] as num?)?.toInt() ?? 0,
      used: (json['used'] as num?)?.toInt() ?? 0,
      expiryDate: DateTime.tryParse(json['expiryDate']?.toString() ?? ''),
      applicablePlans:
          (json['applicablePlans'] as List? ?? []).map((e) => '$e').toList(),
    );
  }

  bool get isPercentage => discountType != 'fixed';

  /// Coupons with an empty [applicablePlans] list apply to every plan, which
  /// matches the check performed by initiateSubscriptionPurchase.
  bool appliesToPlan(String planName) =>
      applicablePlans.isEmpty || applicablePlans.contains(planName);

  /// Same maths as calculateDiscountedAmount on the backend.
  double discountedPrice(double price) {
    if (isPercentage) {
      return (price * (1 - discount / 100)).clamp(0.0, price);
    }
    return (price - discount).clamp(0.0, price);
  }

  double discountAmount(double price) => price - discountedPrice(price);

  String get discountLabel =>
      isPercentage ? '${discount.toStringAsFixed(0)}% off' : '\$${discount.toStringAsFixed(2)} off';
}
