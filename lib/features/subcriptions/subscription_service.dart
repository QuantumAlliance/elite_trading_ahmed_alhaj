import '../../core/constants/api_endpoints.dart';
import '../../core/exceptions/app_exceptions.dart';
import '../../core/services/api_service.dart';
import 'data/model/subscription_models.dart';

/// Handles all subscription & payment API calls.
///
/// Maps 1-to-1 to backend routes in:
///   backend/src/modules/basic_modules/subscription/subscription.route.ts
class SubscriptionService {
  final ApiService _api;

  SubscriptionService({ApiService? apiService})
      : _api = apiService ?? ApiService();

  // ──────────────────────────────────────────────────────────────────────────
  // 1. GET ALL SUBSCRIPTION PLANS (public)
  // GET /api/v1/subscription
  // ──────────────────────────────────────────────────────────────────────────
  Future<List<SubscriptionPlan>> getPlans() async {
    final response = await _api.get(ApiEndpoints.getSubscriptions);
    _assertSuccess(response.data, 'Failed to load subscription plans.');
    final list = response.data['data'] as List? ?? [];
    return list
        .map((e) => SubscriptionPlan.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  // ──────────────────────────────────────────────────────────────────────────
  // 1b. GET ONE PLAN (public)
  // GET /api/v1/subscription/:id
  // ──────────────────────────────────────────────────────────────────────────
  Future<SubscriptionPlan> getPlanById(String id) async {
    final response = await _api.get(ApiEndpoints.getSubscriptionById(id));
    _assertSuccess(response.data, 'Failed to load the plan.');
    final data = response.data['data'];
    if (data is! Map<String, dynamic>) {
      throw ServerException('Plan not found.', null);
    }
    return SubscriptionPlan.fromJson(data);
  }

  // ──────────────────────────────────────────────────────────────────────────
  // 2. GET TRIAL CONFIG (public)
  // GET /api/v1/subscription/trial-config
  // ──────────────────────────────────────────────────────────────────────────
  Future<TrialConfigModel> getTrialConfig() async {
    final response = await _api.get(ApiEndpoints.trialConfig);
    _assertSuccess(response.data, 'Failed to load trial config.');
    final data = response.data['data'] as Map<String, dynamic>? ?? {};
    return TrialConfigModel.fromJson(data);
  }

  // ──────────────────────────────────────────────────────────────────────────
  // 3. GET USER TRIAL STATUS (protected)
  // GET /api/v1/subscription/user/trial-status
  // ──────────────────────────────────────────────────────────────────────────
  Future<TrialStatusModel> getTrialStatus() async {
    final response = await _api.get(ApiEndpoints.userTrialStatus);
    _assertSuccess(response.data, 'Failed to load trial status.');
    final data = response.data['data'] as Map<String, dynamic>? ?? {};
    return TrialStatusModel.fromJson(data);
  }

  // ──────────────────────────────────────────────────────────────────────────
  // 4. GET USER'S CURRENT ACTIVE SUBSCRIPTION (protected)
  // GET /api/v1/subscription/user/current
  // ──────────────────────────────────────────────────────────────────────────
  Future<PurchaseModel?> getCurrentSubscription() async {
    final response = await _api.get(ApiEndpoints.userCurrentSubscription);
    _assertSuccess(response.data, 'Failed to load current subscription.');
    final data = response.data['data'];
    if (data is! Map<String, dynamic>) return null;
    return PurchaseModel.fromJson(data);
  }

  // ──────────────────────────────────────────────────────────────────────────
  // 5. GET ALL USER PURCHASES (protected)
  // GET /api/v1/subscription/user/purchases
  // ──────────────────────────────────────────────────────────────────────────
  Future<List<PurchaseModel>> getUserPurchases() async {
    final response = await _api.get(ApiEndpoints.userPurchases);
    _assertSuccess(response.data, 'Failed to load purchases.');
    final list = response.data['data'] as List? ?? [];
    return list
        .map((e) => PurchaseModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  // ──────────────────────────────────────────────────────────────────────────
  // 6. INITIATE PURCHASE  (protected)
  // POST /api/v1/subscription/purchase/initiate
  // Body: { subscriptionId, isFreeTrial, couponCode?, billingCycle? }
  //
  // Returns:
  //   • isFreeTrial=true  → paymentRequired=false, subscription activated
  //   • paid w/ 100% coupon → paymentRequired=false, subscription activated
  //   • paid              → paymentRequired=true, checkoutUrl = Stripe URL
  // ──────────────────────────────────────────────────────────────────────────
  Future<PurchaseResult> initiatePurchase({
    required String subscriptionId,
    required bool isFreeTrial,
    String? couponCode,
    String billingCycle = 'monthly',
  }) async {
    final body = <String, dynamic>{
      'subscriptionId': subscriptionId,
      'isFreeTrial': isFreeTrial,
      'billingCycle': billingCycle,
    };
    if (couponCode != null && couponCode.isNotEmpty) {
      body['couponCode'] = couponCode;
    }

    final response = await _api.post(ApiEndpoints.initiatePurchase, data: body);
    _assertSuccess(response.data, 'Purchase initiation failed.');
    final data = response.data['data'] as Map<String, dynamic>? ?? {};
    return PurchaseResult.fromJson(data);
  }

  // ──────────────────────────────────────────────────────────────────────────
  // 6b. VERIFY CHECKOUT (protected)
  // GET /api/v1/subscription/purchase/verify/:sessionId
  //
  // Checks the session with Stripe and activates it immediately when paid,
  // so the app doesn't have to wait for the webhook.
  // ──────────────────────────────────────────────────────────────────────────
  Future<CheckoutVerification> verifyCheckout(String sessionId) async {
    final response = await _api.get(ApiEndpoints.verifyPurchase(sessionId));
    _assertSuccess(response.data, 'Could not verify the payment.');
    final data = response.data['data'];
    if (data is! Map<String, dynamic>) {
      throw ServerException('Could not verify the payment.', null);
    }
    return CheckoutVerification.fromJson(data);
  }

  // ──────────────────────────────────────────────────────────────────────────
  // 7. VALIDATE COUPON
  // POST /api/v1/coupon/validate   Body: { code }
  //
  // Responds 400 + success:false with the reason when the code is invalid,
  // exhausted or expired.
  // ──────────────────────────────────────────────────────────────────────────
  Future<CouponModel> validateCoupon(String code) async {
    final response = await _api.post(
      ApiEndpoints.validateCoupon,
      data: {'code': code.trim().toUpperCase()},
    );
    _assertSuccess(response.data, 'Invalid coupon code.');
    final data = response.data['data'] as Map<String, dynamic>?;
    if (data == null) {
      throw ServerException('Invalid coupon code.', null);
    }
    return CouponModel.fromJson(data);
  }

  // NOTE: Payment confirmation is done only by Stripe calling the backend's
  // /stripe/webhook with a signature made from the secret held on the server.
  // The app must never sign or send webhook events itself.

  // ──────────────────────────────────────────────────────────────────────────
  // Helper
  // ──────────────────────────────────────────────────────────────────────────
  void _assertSuccess(dynamic responseData, String fallback) {
    if (responseData is Map<String, dynamic>) {
      if (responseData['success'] == false) {
        final sources = responseData['errorSources'] ??
            responseData['errorSoures'] ??
            responseData['errorMessages'];
        if (sources is List && sources.isNotEmpty) {
          final messages = <String>[];
          for (final item in sources) {
            if (item is Map<String, dynamic>) {
              final msg = item['message'];
              if (msg is String && msg.trim().isNotEmpty) {
                messages.add(msg.trim());
              }
            } else if (item is String && item.trim().isNotEmpty) {
              messages.add(item.trim());
            }
          }
          if (messages.isNotEmpty) {
            throw ServerException(messages.join('. '), null);
          }
        }
        final msg = responseData['message'] as String?;
        throw ServerException(
            msg?.isNotEmpty == true ? msg! : fallback, null);
      }
    }
  }
}
