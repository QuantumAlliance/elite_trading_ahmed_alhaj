import 'package:get/get.dart';

import '../../../core/services/storage_service.dart';
import '../subscription_service.dart';
import 'model/subscription_models.dart';

/// One cached API result.
///
/// * A call already running is shared: asking twice fires one request.
/// * A result younger than [maxAge] is reused without a request.
/// * [force] skips the age check (pull to refresh) but still shares a
///   request that is already running.
class _Cached<T> {
  _Cached(this.maxAge);

  final Duration maxAge;
  T? _value;
  bool _has = false;
  DateTime? _at;
  Future<T>? _running;
  int _generation = 0;

  bool get hasValue => _has;
  T? get value => _value;

  Future<T> get(
    Future<T> Function() fetch, {
    required DateTime now,
    bool force = false,
  }) {
    final running = _running;
    if (running != null) return running;
    if (!force && _has && now.difference(_at!) < maxAge) {
      return Future.value(_value as T);
    }
    final gen = _generation;
    final call = fetch().then((v) {
      if (gen == _generation) set(v, now); // ignore results from before reset()
      return v;
    });
    _running = call;
    call.whenComplete(() {
      if (identical(_running, call)) _running = null;
    }).ignore();
    return call;
  }

  void set(T value, DateTime now) {
    _value = value;
    _has = true;
    _at = now;
  }

  /// Next [get] asks the server again; the last value stays readable.
  void expire() => _at = DateTime.fromMillisecondsSinceEpoch(0);

  void reset() {
    _generation++;
    _value = null;
    _has = false;
    _at = null;
    _running = null;
  }
}

/// The one place the app gets subscription data from. It decides when an API
/// call is really needed, so screens can ask freely without causing
/// duplicate requests.
///
/// | data         | endpoint                 | reused for |
/// |--------------|--------------------------|------------|
/// | plans        | GET /subscription        | 5 min      |
/// | trial config | GET /trial-config        | 5 min      |
/// | current plan | GET /user/current        | 30 s       |
/// | purchases    | GET /user/purchases      | 30 s       |
/// | trial status | GET /user/trial-status   | 30 s       |
///
/// User data is cleared when the logged-in account changes, and expired
/// after any purchase so the next read is fresh.
class SubscriptionRepository {
  SubscriptionRepository({
    SubscriptionService? service,
    DateTime Function()? clock,
    String? Function()? accountKey,
  })  : _service = service ?? SubscriptionService(),
        _now = clock ?? DateTime.now,
        _accountKey = accountKey ?? _tokenOfLoggedInUser;

  static const catalogMaxAge = Duration(minutes: 5);
  static const userMaxAge = Duration(seconds: 30);

  final SubscriptionService _service;
  final DateTime Function() _now;
  final String? Function() _accountKey;

  final _plans = _Cached<List<SubscriptionPlan>>(catalogMaxAge);
  final _trialConfig = _Cached<TrialConfigModel>(catalogMaxAge);
  final _current = _Cached<PurchaseModel?>(userMaxAge);
  final _purchases = _Cached<List<PurchaseModel>>(userMaxAge);
  final _trialStatus = _Cached<TrialStatusModel>(userMaxAge);

  String? _account;

  static String? _tokenOfLoggedInUser() {
    try {
      return Get.find<StorageService>().authToken;
    } catch (_) {
      return null;
    }
  }

  /// Drops user data that belongs to a different (or no) account.
  void _checkAccount() {
    final key = _accountKey();
    if (key == _account) return;
    _account = key;
    clearUserData();
  }

  // ─── Reads ───────────────────────────────────────────────────────────────

  Future<List<SubscriptionPlan>> plans({bool force = false}) =>
      _plans.get(_service.getPlans, now: _now(), force: force);

  Future<TrialConfigModel> trialConfig({bool force = false}) =>
      _trialConfig.get(_service.getTrialConfig, now: _now(), force: force);

  Future<PurchaseModel?> current({bool force = false}) {
    _checkAccount();
    return _current.get(_service.getCurrentSubscription,
        now: _now(), force: force);
  }

  Future<List<PurchaseModel>> purchases({bool force = false}) {
    _checkAccount();
    return _purchases.get(_service.getUserPurchases, now: _now(), force: force);
  }

  Future<TrialStatusModel> trialStatus({bool force = false}) {
    _checkAccount();
    return _trialStatus.get(_service.getTrialStatus, now: _now(), force: force);
  }

  /// Last loaded values, without a request.
  List<SubscriptionPlan> get cachedPlans => _plans.value ?? const [];
  PurchaseModel? get cachedCurrent => _current.value;

  // ─── Writes ──────────────────────────────────────────────────────────────

  Future<PurchaseResult> initiatePurchase({
    required String planId,
    required BillingCycle cycle,
    bool isFreeTrial = false,
    String? couponCode,
  }) async {
    _checkAccount();
    final result = await _service.initiatePurchase(
      subscriptionId: planId,
      billingCycle: cycle,
      isFreeTrial: isFreeTrial,
      couponCode: couponCode,
    );
    // A new purchase exists (pending, or already active for a trial).
    _purchases.expire();
    if (!result.paymentRequired) {
      final p = result.purchase;
      if (p != null && p.grantsAccessAt(_now())) {
        _current.set(p, _now());
      } else {
        _current.expire();
      }
      _trialStatus.expire();
    }
    return result;
  }

  /// Checks a Stripe checkout. When it is paid, the current subscription it
  /// returns is kept, so no separate /user/current call is needed.
  Future<CheckoutVerification> verifyCheckout(String sessionId) async {
    _checkAccount();
    final v = await _service.verifyCheckout(sessionId);
    if (v.isCompleted) {
      final sub = v.subscription;
      if (sub != null) {
        _current.set(sub, _now());
      } else {
        _current.expire();
      }
      _purchases.expire();
      _trialStatus.expire();
    }
    return v;
  }

  Future<CouponModel> validateCoupon(String code) =>
      _service.validateCoupon(code);

  /// After a checkout was left: a pending purchase was added to the history.
  void checkoutAbandoned() => _purchases.expire();

  void clearUserData() {
    _current.reset();
    _purchases.reset();
    _trialStatus.reset();
  }
}
