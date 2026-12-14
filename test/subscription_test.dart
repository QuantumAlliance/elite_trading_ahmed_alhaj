import 'package:elite_trading/features/subcriptions/data/model/subscription_models.dart';
import 'package:elite_trading/features/subcriptions/data/subscription_repository.dart';
import 'package:elite_trading/features/subcriptions/data/subscription_rules.dart';
import 'package:elite_trading/features/subcriptions/presentation/controller/subscriptions_controller.dart';
import 'package:elite_trading/features/subcriptions/subscription_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

// ─── API fixtures (shapes copied from sabbir2004.ssh.bd) ─────────────────────

Map<String, dynamic> planJson(String id, String name, num monthly, num? yearly,
        {double? perMonth, num? savings, int? pct}) =>
    {
      '_id': id,
      'name': name,
      'description': '$name signals',
      'price': monthly,
      'yearlyEnabled': yearly != null,
      'billingCycle': 'monthly',
      'features': ['$name feature'],
      'maxSignalsPerDay': 5,
      'allowedCategories': ['Forex'],
      'signalTypes': ['Scalp'],
      'isActive': true,
      'pricing': {
        'currency': 'usd',
        'monthly': {
          'available': true,
          'billingCycle': 'monthly',
          'interval': 'month',
          'price': monthly
        },
        'yearly': {
          'available': yearly != null,
          'billingCycle': 'yearly',
          'interval': 'year',
          'price': yearly ?? 0,
          if (perMonth != null) 'pricePerMonth': perMonth,
          if (savings != null) 'savings': savings,
          if (pct != null) 'savingsPercent': pct,
        },
      },
    };

final vipJson =
    planJson('vip', 'VIP', 79, 790, perMonth: 65.83, savings: 158, pct: 17);
final forexJson =
    planJson('forex', 'Forex', 49, 490, perMonth: 40.83, savings: 98, pct: 17);
final cryptoJson = planJson('crypto', 'Crypto', 39, null);

final plans = [vipJson, forexJson, cryptoJson]
    .map(SubscriptionPlan.fromJson)
    .toList();

final now = DateTime(2026, 12, 13, 12);

PurchaseModel purchase({
  String plan = 'forex',
  String name = 'Forex',
  String status = 'completed',
  bool trial = false,
  BillingCycle cycle = BillingCycle.monthly,
  double amount = 49,
  int daysLeft = 30,
  bool active = true,
  DateTime? updatedAt,
}) =>
    PurchaseModel(
      id: 'p-$plan-$status',
      subscriptionId: plan,
      subscriptionName: name,
      startDate: now.subtract(const Duration(days: 1)),
      endDate: now.add(Duration(days: daysLeft)),
      isFreeTrial: trial,
      paymentStatus: status,
      amount: amount,
      billingCycle: cycle,
      isActive: active,
      updatedAt: updatedAt,
    );

// ─── Fake API that counts every call ─────────────────────────────────────────

class FakeApi extends SubscriptionService {
  final calls = <String, int>{};
  PurchaseModel? current;
  List<PurchaseModel> history = [];
  TrialStatusModel trial = const TrialStatusModel(canStartFreeTrial: false);
  PurchaseResult initiateResult = const PurchaseResult(
      paymentRequired: true,
      checkoutUrl: 'https://checkout.stripe.com/x',
      sessionId: 'cs_test_1',
      finalAmount: 49);
  final verifyReplies = <CheckoutVerification>[];
  Map<String, dynamic>? lastInitiate;

  Future<T> hit<T>(String name, T value) async {
    calls[name] = (calls[name] ?? 0) + 1;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return value;
  }

  int count(String name) => calls[name] ?? 0;
  int get total => calls.values.fold(0, (a, b) => a + b);

  @override
  Future<List<SubscriptionPlan>> getPlans() => hit('plans', plans);
  @override
  Future<PurchaseModel?> getCurrentSubscription() => hit('current', current);
  @override
  Future<List<PurchaseModel>> getUserPurchases() => hit('purchases', history);
  @override
  Future<TrialStatusModel> getTrialStatus() => hit('trial-status', trial);
  @override
  Future<TrialConfigModel> getTrialConfig() =>
      hit('trial-config', const TrialConfigModel(trialOn: true, trialDuration: '2 Days'));
  @override
  Future<PurchaseResult> initiatePurchase({
    required String subscriptionId,
    required BillingCycle billingCycle,
    bool isFreeTrial = false,
    String? couponCode,
  }) {
    lastInitiate = {
      'subscriptionId': subscriptionId,
      'billingCycle': billingCycle.api,
      'isFreeTrial': isFreeTrial,
    };
    return hit('initiate', initiateResult);
  }

  @override
  Future<CheckoutVerification> verifyCheckout(String sessionId) => hit(
      'verify',
      verifyReplies.length > 1
          ? verifyReplies.removeAt(0)
          : verifyReplies.first);
}

void main() {
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  // ─── Models ────────────────────────────────────────────────────────────────

  group('pricing from the API', () {
    test('reads monthly and yearly prices, per-month and savings', () {
      final vip = plans.first;
      expect(vip.priceFor(BillingCycle.monthly), 79);
      expect(vip.priceFor(BillingCycle.yearly), 790);
      final y = vip.offer(BillingCycle.yearly)!;
      expect(y.pricePerMonth, 65.83);
      expect(y.savings, 158);
      expect(y.savingsPercent, 17);
    });

    test('a cycle marked unavailable is not offered', () {
      final crypto = plans.last;
      expect(crypto.offers(BillingCycle.monthly), isTrue);
      expect(crypto.offers(BillingCycle.yearly), isFalse);
      expect(crypto.priceFor(BillingCycle.yearly), 0);
    });

    test('a backend without pricing is monthly only, from price', () {
      final old = SubscriptionPlan.fromJson(
          {'_id': 'x', 'name': 'VIP', 'price': 79, 'yearlyEnabled': true});
      expect(old.priceFor(BillingCycle.monthly), 79);
      expect(old.offers(BillingCycle.yearly), isFalse);
    });

    test('current plan reads billingCycle, trial and accessType', () {
      final p = PurchaseModel.fromJson({
        '_id': 'p1',
        'subscriptionId': {'_id': 'vip', 'name': 'VIP'},
        'subscriptionName': 'VIP',
        'billingCycle': 'yearly',
        'paymentStatus': 'completed',
        'isActive': true,
        'isFreeTrial': false,
        'accessType': 'paid',
        'amount': 790,
        'startDate': '2026-12-13T00:00:00Z',
        'endDate': '2027-12-13T00:00:00Z',
      });
      expect(p.subscriptionId, 'vip');
      expect(p.billingCycle, BillingCycle.yearly);
      expect(p.grantsAccessAt(now), isTrue);
      expect(p.isFreeAccess, isFalse);
    });

    test('missing billingCycle: snapshot, then the paid period decides', () {
      Map<String, dynamic> j(String start, String end, [Map? snap]) => {
            '_id': 'p',
            'subscriptionId': 'forex',
            'paymentStatus': 'completed',
            'startDate': start,
            'endDate': end,
            if (snap != null) 'planSnapshot': snap,
          };
      // A year-long period with no cycle anywhere → yearly, not monthly.
      expect(
        PurchaseModel.fromJson(
          j('2026-12-13T00:00:00Z', '2027-12-13T00:00:00Z'),
        ).billingCycle,
        BillingCycle.yearly,
      );
      expect(
        PurchaseModel.fromJson(
          j('2026-12-13T00:00:00Z', '2027-01-13T00:00:00Z'),
        ).billingCycle,
        BillingCycle.monthly,
      );
      // The snapshot's cycle wins over the period length.
      expect(
        PurchaseModel.fromJson(
          j('2026-12-13T00:00:00Z', '2027-01-13T00:00:00Z',
              {'billingCycle': 'yearly'}),
        ).billingCycle,
        BillingCycle.yearly,
      );
    });

    test('a trial from /user/current gives access without payment', () {
      final p = purchase(trial: true, status: 'pending', amount: 0);
      expect(p.grantsAccessAt(now), isTrue);
      expect(ActiveSubscription.resolve(p, now)!.isTrial, isTrue);
    });

    test('initiate result: checkoutUrl means payment is required', () {
      final r = PurchaseResult.fromJson({
        'checkoutUrl': 'https://checkout.stripe.com/c/pay/cs_test_1',
        'sessionId': 'cs_test_1',
        'finalAmount': 490,
      });
      expect(r.paymentRequired, isTrue);
      expect(r.sessionId, 'cs_test_1');
      expect(r.finalAmount, 490);
    });

    test('trial status never assumes a trial is allowed', () {
      expect(TrialStatusModel.fromJson({}).canStartFreeTrial, isFalse);
    });
  });

  // ─── Rules ─────────────────────────────────────────────────────────────────

  group('purchase rules', () {
    final vip = plans[0], forex = plans[1], crypto = plans[2];
    ActiveSubscription? on(PurchaseModel p) => ActiveSubscription.resolve(p, now);
    PlanActionType type(SubscriptionPlan t, BillingCycle c, PurchaseModel? p) =>
        SubscriptionRules.actionFor(t, c, p == null ? null : on(p), now: now)
            .type;

    test('no plan → subscribe', () {
      expect(type(vip, BillingCycle.yearly, null), PlanActionType.subscribe);
    });

    test('same plan and cycle is blocked until 7 days before the end', () {
      expect(type(forex, BillingCycle.monthly, purchase()),
          PlanActionType.currentPlan);
      expect(type(forex, BillingCycle.monthly, purchase(daysLeft: 6)),
          PlanActionType.renew);
    });

    test('same plan on the other cycle → change billing', () {
      expect(type(forex, BillingCycle.yearly, purchase()),
          PlanActionType.changeBilling);
    });

    test('plans are compared per month across cycles', () {
      // Forex monthly $49 → VIP yearly $65.83/mo is an upgrade.
      expect(type(vip, BillingCycle.yearly, purchase()), PlanActionType.upgrade);
      // VIP yearly $790 ($65.83/mo) → Forex monthly $49 is a downgrade.
      final vipYearly = purchase(
          plan: 'vip', name: 'VIP', cycle: BillingCycle.yearly, amount: 790);
      expect(type(forex, BillingCycle.monthly, vipYearly),
          PlanActionType.downgrade);
      expect(type(crypto, BillingCycle.monthly, purchase()),
          PlanActionType.downgrade);
    });

    test('on a trial, any purchase upgrades from the trial', () {
      expect(type(forex, BillingCycle.monthly, purchase(trial: true)),
          PlanActionType.upgradeFromTrial);
    });

    test('the confirmation text names the cycle', () {
      final a = SubscriptionRules.actionFor(
          vip, BillingCycle.yearly, on(purchase()),
          now: now);
      expect(SubscriptionRules.confirmationMessage(a, vip, now),
          contains('runs for a year'));
    });
  });

  // ─── Repository: caching and shared requests ───────────────────────────────

  group('repository', () {
    late FakeApi api;
    late DateTime clock;
    late String? account;
    late SubscriptionRepository repo;

    setUp(() {
      api = FakeApi();
      clock = now;
      account = 'token-a';
      repo = SubscriptionRepository(
          service: api, clock: () => clock, accountKey: () => account);
    });

    test('parallel requests share one call', () async {
      await Future.wait([repo.plans(), repo.plans(), repo.plans()]);
      await Future.wait([repo.current(), repo.current()]);
      expect(api.count('plans'), 1);
      expect(api.count('current'), 1);
    });

    test('results are reused until they are old', () async {
      await repo.plans();
      await repo.current();
      clock = now.add(const Duration(seconds: 20));
      await repo.plans();
      await repo.current();
      expect(api.count('plans'), 1);
      expect(api.count('current'), 1);

      clock = now.add(const Duration(seconds: 40));
      await repo.current(); // user data is reused for 30 s
      await repo.plans(); // plans for 5 min
      expect(api.count('current'), 2);
      expect(api.count('plans'), 1);
    });

    test('force asks again', () async {
      await repo.purchases();
      await repo.purchases(force: true);
      expect(api.count('purchases'), 2);
    });

    test('another account never sees the previous account\'s data', () async {
      api.current = purchase();
      expect(await repo.current(), isNotNull);
      account = 'token-b';
      api.current = null;
      expect(await repo.current(), isNull);
      expect(api.count('current'), 2);
    });

    test('a paid verify keeps its subscription: no extra /current call',
        () async {
      await repo.current();
      final paid = purchase(plan: 'vip', name: 'VIP');
      api.verifyReplies.add(
          CheckoutVerification(paymentStatus: 'completed', subscription: paid));
      await repo.verifyCheckout('cs_test_1');
      expect((await repo.current())!.subscriptionId, 'vip');
      expect(api.count('current'), 1);
    });

    test('starting a checkout makes the purchase list stale', () async {
      await repo.purchases();
      await repo.initiatePurchase(planId: 'forex', cycle: BillingCycle.yearly);
      await repo.purchases();
      expect(api.count('purchases'), 2);
      expect(api.lastInitiate!['billingCycle'], 'yearly');
    });
  });

  // ─── Controller: what each screen calls ────────────────────────────────────

  group('screens call each API once, only when needed', () {
    late FakeApi api;
    late SubscriptionsController c;

    setUp(() {
      api = FakeApi();
      final repo = SubscriptionRepository(
          service: api, clock: () => now, accountKey: () => 'token');
      c = SubscriptionsController(
        repository: repo,
        clock: () => now,
        confirm: (_, __, ___) async => true,
        pollInterval: const Duration(milliseconds: 10),
        pollTimeout: const Duration(milliseconds: 200),
      );
    });

    test('creating the controller calls nothing', () {
      expect(api.total, 0);
    });

    test('Choose Plan: plans + current', () async {
      await c.onChoosePlanOpened();
      expect(api.calls, {'plans': 1, 'current': 1});
    });

    test('Monthly/Yearly toggle calls nothing', () async {
      await c.onChoosePlanOpened();
      api.calls.clear();
      c.setBillingCycle(BillingCycle.yearly);
      c.setBillingCycle(BillingCycle.monthly);
      c.setBillingCycle(BillingCycle.yearly);
      expect(api.total, 0);
      expect(c.planPrice, 790);
    });

    test('My Subscription right after Choose Plan only adds purchases',
        () async {
      await c.onChoosePlanOpened();
      api.calls.clear();
      await c.onMySubscriptionOpened();
      expect(api.calls, {'purchases': 1});
    });

    test('opening both screens at once still calls each API once', () async {
      await Future.wait([c.onChoosePlanOpened(), c.onMySubscriptionOpened()]);
      expect(api.calls, {'plans': 1, 'current': 1, 'purchases': 1});
    });

    test('trial screens: trial status + config, once', () async {
      await Future.wait([c.onTrialOfferOpened(), c.onTrialOfferOpened()]);
      expect(api.calls, {'trial-status': 1, 'trial-config': 1});
    });

    test('pull to refresh asks for user data again, not for plans', () async {
      await c.onMySubscriptionOpened();
      api.calls.clear();
      await c.refreshMySubscription();
      expect(api.calls, {'current': 1, 'purchases': 1});
    });
  });

  // ─── Controller: purchase and confirmation ────────────────────────────────

  group('purchase flow', () {
    late FakeApi api;
    late SubscriptionsController c;

    setUp(() async {
      api = FakeApi();
      final repo = SubscriptionRepository(
          service: api, clock: () => now, accountKey: () => 'token');
      c = SubscriptionsController(
        repository: repo,
        clock: () => now,
        confirm: (_, __, ___) async => true,
        pollInterval: const Duration(milliseconds: 10),
        pollTimeout: const Duration(milliseconds: 200),
      );
      await c.onChoosePlanOpened();
    });

    test('default pick is the first buyable plan in API order', () {
      expect(c.selectedPlan!.name, 'VIP');
    });

    test('switching to yearly moves off a plan not offered yearly', () {
      c.selectPlan('crypto');
      c.setBillingCycle(BillingCycle.yearly);
      expect(c.selectedPlan!.offers(BillingCycle.yearly), isTrue);
    });

    test('a plan not offered on the cycle explains why', () {
      c.billingCycle.value = BillingCycle.yearly;
      expect(c.cycleUnavailableReason(plans.last),
          'Crypto is not available with yearly billing.');
      expect(c.cycleUnavailableReason(plans.first), isNull);
    });

    test('paid checkout is confirmed with ONE verify call', () async {
      final paid = purchase(
          plan: 'vip', name: 'VIP', cycle: BillingCycle.yearly, amount: 790);
      api.verifyReplies.add(
          CheckoutVerification(paymentStatus: 'completed', subscription: paid));
      api.calls.clear();

      c.prepareActivation(
          plan: plans.first,
          cycle: BillingCycle.yearly,
          amount: 790,
          startedAt: now,
          sessionId: 'cs_test_1');
      await c.pollActivation();

      expect(c.activationState.value, ActivationState.success);
      expect(api.calls, {'verify': 1});
      expect(c.activeSubscription!.planName, 'VIP');
      expect(c.activeSubscription!.billingCycle, BillingCycle.yearly);
    });

    test('verify keeps checking while Stripe is still pending', () async {
      api.verifyReplies.addAll([
        const CheckoutVerification(paymentStatus: 'pending'),
        const CheckoutVerification(paymentStatus: 'pending'),
        CheckoutVerification(
            paymentStatus: 'completed', subscription: purchase()),
      ]);
      api.calls.clear();
      c.prepareActivation(
          plan: plans[1],
          cycle: BillingCycle.monthly,
          amount: 49,
          startedAt: now,
          sessionId: 'cs_test_1');
      await c.pollActivation();
      expect(c.activationState.value, ActivationState.success);
      expect(api.calls, {'verify': 3});
    });

    test('a failed or expired checkout stops at once', () async {
      api.verifyReplies.add(const CheckoutVerification(paymentStatus: 'expired'));
      c.prepareActivation(
          plan: plans[1],
          cycle: BillingCycle.monthly,
          amount: 49,
          startedAt: now,
          sessionId: 'cs_test_1');
      await c.pollActivation();
      expect(c.activationState.value, ActivationState.failed);
      expect(api.count('verify'), 1);
    });

    test('still pending after the timeout → delayed', () async {
      api.verifyReplies.add(const CheckoutVerification(paymentStatus: 'pending'));
      c.prepareActivation(
          plan: plans[1],
          cycle: BillingCycle.monthly,
          amount: 49,
          startedAt: now,
          sessionId: 'cs_test_1');
      await c.pollActivation();
      expect(c.activationState.value, ActivationState.delayed);
    });
  });
}
