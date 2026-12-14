import '../../core/constants/api_endpoints.dart';
import '../../core/exceptions/app_exceptions.dart';
import '../../core/services/api_service.dart';
import 'data/model/subscription_models.dart';

/// Raw subscription API calls, one method per endpoint. No caching here: use
/// [SubscriptionRepository], which makes sure each call runs only when needed.
class SubscriptionService {
  final ApiService _api;

  SubscriptionService({ApiService? apiService})
      : _api = apiService ?? ApiService();

  /// GET /api/v1/subscription (public). Each plan carries `pricing` with
  /// both its monthly and yearly price, so one call serves both tabs.
  Future<List<SubscriptionPlan>> getPlans() async {
    final data =
        await _get(ApiEndpoints.getSubscriptions, 'Failed to load plans.');
    return data is List
        ? data
            .whereType<Map>()
            .map((e) => SubscriptionPlan.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : const [];
  }

  /// GET /api/v1/subscription/user/current: the plan the user has access to
  /// (paid, trial or promo), or null when they have none.
  Future<PurchaseModel?> getCurrentSubscription() async {
    final data = await _get(ApiEndpoints.userCurrentSubscription,
        'Failed to load your subscription.');
    return data is Map
        ? PurchaseModel.fromJson(Map<String, dynamic>.from(data))
        : null;
  }

  /// GET /api/v1/subscription/user/purchases: every purchase, newest first.
  Future<List<PurchaseModel>> getUserPurchases() async {
    final data = await _get(
        ApiEndpoints.userPurchases, 'Failed to load your purchases.');
    final list = data is List
        ? data
            .whereType<Map>()
            .map((e) => PurchaseModel.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <PurchaseModel>[];
    // Newest purchase first. Not by updatedAt: ending a plan on a switch
    // touches the old purchase and would put it above the new one.
    list.sort((a, b) => b.startDate.compareTo(a.startDate));
    return list;
  }

  /// GET /api/v1/subscription/user/trial-status
  Future<TrialStatusModel> getTrialStatus() async {
    final data = await _get(
        ApiEndpoints.userTrialStatus, 'Failed to load trial status.');
    return TrialStatusModel.fromJson(
        data is Map ? Map<String, dynamic>.from(data) : const {});
  }

  /// GET /api/v1/subscription/trial-config (public)
  Future<TrialConfigModel> getTrialConfig() async {
    final data =
        await _get(ApiEndpoints.trialConfig, 'Failed to load trial details.');
    return TrialConfigModel.fromJson(
        data is Map ? Map<String, dynamic>.from(data) : const {});
  }

  /// POST /api/v1/subscription/purchase/initiate
  ///
  /// Paid plans answer with a Stripe `checkoutUrl` and `sessionId`. A free
  /// trial or a 100% coupon answers with the purchase already active.
  Future<PurchaseResult> initiatePurchase({
    required String subscriptionId,
    required BillingCycle billingCycle,
    bool isFreeTrial = false,
    String? couponCode,
  }) async {
    final body = <String, dynamic>{
      'subscriptionId': subscriptionId,
      'billingCycle': billingCycle.api,
      'isFreeTrial': isFreeTrial,
      if (couponCode != null && couponCode.isNotEmpty) 'couponCode': couponCode,
    };
    final response = await _api.post(ApiEndpoints.initiatePurchase, data: body);
    final data = _data(response.data, 'Could not start the purchase.');
    return PurchaseResult.fromJson(
        data is Map ? Map<String, dynamic>.from(data) : const {});
  }

  /// GET /api/v1/subscription/purchase/verify/:sessionId
  ///
  /// Asks the backend to check the Stripe session. It activates the plan
  /// right away when paid, without waiting for Stripe's webhook.
  Future<CheckoutVerification> verifyCheckout(String sessionId) async {
    final data = await _get(ApiEndpoints.verifyPurchase(sessionId),
        'Could not verify the payment.');
    if (data is! Map) {
      throw ServerException('Could not verify the payment.', null);
    }
    return CheckoutVerification.fromJson(Map<String, dynamic>.from(data));
  }

  /// POST /api/v1/coupon/validate
  Future<CouponModel> validateCoupon(String code) async {
    final response = await _api.post(
      ApiEndpoints.validateCoupon,
      data: {'code': code.trim().toUpperCase()},
    );
    final data = _data(response.data, 'Invalid coupon code.');
    if (data is! Map) throw ServerException('Invalid coupon code.', null);
    return CouponModel.fromJson(Map<String, dynamic>.from(data));
  }

  // ─── Helpers ─────────────────────────────────────────────────────────────

  Future<Object?> _get(String path, String fallback) async {
    final response = await _api.get(path);
    return _data(response.data, fallback);
  }

  /// Returns `data` from `{ success, message, data }`, or throws the
  /// backend's message when success is false.
  Object? _data(Object? body, String fallback) {
    if (body is! Map) return null;
    if (body['success'] == false) {
      final sources = body['errorSources'];
      final messages = sources is List
          ? sources
              .map((e) => e is Map ? e['message']?.toString() : e?.toString())
              .whereType<String>()
              .map((m) => m.trim())
              .where((m) => m.isNotEmpty)
              .toSet()
          : const <String>{};
      final message = messages.isNotEmpty
          ? messages.join('. ')
          : body['message']?.toString() ?? '';
      throw ServerException(message.isNotEmpty ? message : fallback, null);
    }
    return body['data'];
  }
}
