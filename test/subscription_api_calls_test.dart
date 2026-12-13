import 'package:elite_trading/features/authentication/auth_service.dart';
import 'package:elite_trading/features/authentication/data/user_model.dart';
import 'package:elite_trading/features/subcriptions/data/model/subscription_models.dart';
import 'package:elite_trading/features/subcriptions/presentation/controller/subscriptions_controller.dart';
import 'package:elite_trading/features/subcriptions/subscription_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

/// Counts every endpoint the subscription screens hit. Each call takes a
/// moment, like the network, so overlapping calls really overlap.
class CountingService extends SubscriptionService {
  final calls = <String, int>{};
  final List<SubscriptionPlan> planList;
  CountingService(this.planList);

  Future<T> _hit<T>(String name, T value) async {
    calls[name] = (calls[name] ?? 0) + 1;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return value;
  }

  @override
  Future<List<SubscriptionPlan>> getPlans() => _hit('GET /subscription', planList);
  @override
  Future<PurchaseModel?> getCurrentSubscription() =>
      _hit('GET /user/current', null);
  @override
  Future<List<PurchaseModel>> getUserPurchases() =>
      _hit('GET /user/purchases', <PurchaseModel>[]);
  @override
  Future<TrialStatusModel> getTrialStatus() => _hit('GET /user/trial-status',
      const TrialStatusModel(hasUsedFreeTrial: true, canStartFreeTrial: false));
  @override
  Future<TrialConfigModel> getTrialConfig() =>
      _hit('GET /trial-config', TrialConfigModel.fromJson({}));
  @override
  Future<SubscriptionPlan> getPlanById(String id) =>
      _hit('GET /subscription/:id', planList.first);
}

class CountingAuth extends AuthService {
  final CountingService counter;
  CountingAuth(this.counter);

  @override
  Future<UserModel> myProfile() => counter._hit(
      'GET /user/my-profile',
      UserModel.fromJson({
        '_id': 'u1',
        'email': 'a@b.c',
        'subscriptionStatus': 'active',
        'subscriptionType': 'Forex',
        'subscriptionEndDate':
            DateTime.now().add(const Duration(days: 30)).toIso8601String(),
      }));
}

final plans = [
  for (final (id, name, price) in [
    ('vip', 'VIP', 79),
    ('forex', 'Forex', 49),
    ('crypto', 'Crypto', 39)
  ])
    SubscriptionPlan.fromJson(
        {'_id': id, 'name': name, 'price': price, 'yearlyEnabled': true}),
];

void main() {
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 300));

  test('opening My Subscription for the first time calls each API once',
      () async {
    final service = CountingService(plans);
    // Get.put runs onInit, exactly like Get.find on the lazyPut binding.
    final c = Get.put(SubscriptionsController(
        service: service, authService: CountingAuth(service)));
    // What MySubscriptionScreen.initState does.
    c.refreshMySubscription();
    await settle();

    expect(service.calls, {
      'GET /subscription': 1,
      'GET /user/trial-status': 1,
      'GET /trial-config': 1,
      'GET /user/current': 1,
      'GET /user/purchases': 1,
      'GET /user/my-profile': 1,
    });
  });

  test('opening Change Plan refreshes in the background, once each', () async {
    final service = CountingService(plans);
    final c = Get.put(SubscriptionsController(
        service: service, authService: CountingAuth(service)));
    await settle();
    service.calls.clear();

    // What ChoosePlanScreen does when it opens (plans already loaded).
    c.refreshPlansQuietly();
    c.refreshPlansQuietly(); // a quick second open must not double up
    expect(c.isPlansLoading.value, isFalse,
        reason: 'no full-screen loader when plans are already shown');
    await settle();

    expect(service.calls, {
      'GET /subscription': 1,
      'GET /user/trial-status': 1,
      'GET /trial-config': 1,
      'GET /user/current': 1,
      'GET /user/purchases': 1,
      'GET /user/my-profile': 1,
    });
  });

  test('quiet refresh keeps the selected plan and trial state steady',
      () async {
    final service = CountingService(plans);
    final c = Get.put(SubscriptionsController(
        service: service, authService: CountingAuth(service)));
    await settle();
    c.selectPlan('crypto');

    final eligibleSeen = <bool>[];
    final sub = c.isTrialEligible.listen(eligibleSeen.add);
    c.refreshPlansQuietly();
    await settle();
    await sub.cancel();

    expect(c.selectedPlanId.value, 'crypto');
    expect(eligibleSeen.where((v) => v).isEmpty, isTrue);
  });
}
