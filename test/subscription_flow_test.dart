import 'package:elite_trading/features/authentication/auth_service.dart';
import 'package:elite_trading/features/authentication/data/user_model.dart';
import 'package:elite_trading/features/subcriptions/data/model/subscription_models.dart';
import 'package:elite_trading/features/subcriptions/data/subscription_rules.dart';
import 'package:elite_trading/features/subcriptions/presentation/controller/subscriptions_controller.dart';
import 'package:elite_trading/features/subcriptions/subscription_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

// ── Fixtures shaped like the real backend responses (2026-12-13) ───────────

final now = DateTime(2026, 12, 13, 12);

SubscriptionPlan plan(String id, String name, double price) =>
    SubscriptionPlan.fromJson({
      '_id': id,
      'name': name,
      'description': '$name plan',
      'price': price,
      'features': ['$name feature'],
    });

final vip = plan('vip', 'VIP', 79);
final forex = plan('forex', 'Forex', 49);
final crypto = plan('crypto', 'Crypto', 39);

/// /subscription/user/purchases returns subscriptionId populated.
Map<String, dynamic> purchaseJson({
  String planId = 'vip',
  String name = 'VIP',
  String status = 'completed',
  bool active = true,
  required DateTime start,
  required DateTime end,
  DateTime? updated,
  bool trial = false,
  double amount = 79,
  bool populated = true,
}) =>
    {
      '_id': 'p1',
      'userId': 'u1',
      'subscriptionId': populated
          ? {'_id': planId, 'name': name, 'features': ['from plan']}
          : planId,
      'planSnapshot': {
        'planName': name,
        'subscriptionId': planId,
        'features': ['$name snapshot feature'],
      },
      'subscriptionName': name,
      'startDate': start.toUtc().toIso8601String(),
      'endDate': end.toUtc().toIso8601String(),
      'updatedAt': (updated ?? start).toUtc().toIso8601String(),
      'isFreeTrial': trial,
      'paymentStatus': status,
      'amount': amount,
      'billingCycle': 'monthly',
      'autoRenew': true,
      'isActive': active,
    };

UserModel user({
  String status = 'none',
  String? type,
  DateTime? end,
  DateTime? trialEnd,
  String role = 'user',
}) =>
    UserModel.fromJson({
      '_id': 'u1',
      'email': 'a@b.c',
      'role': role,
      'subscriptionStatus': status,
      'subscriptionType': type,
      'subscriptionEndDate': end?.toUtc().toIso8601String(),
      'freeTrialEndDate': trialEnd?.toUtc().toIso8601String(),
    });

ActiveSubscription paidActive(SubscriptionPlan p, {int daysLeft = 20}) =>
    ActiveSubscription.resolve(
      current: PurchaseModel.fromJson(purchaseJson(
        planId: p.id,
        name: p.name,
        amount: p.price,
        start: now.subtract(Duration(days: 30 - daysLeft)),
        end: now.add(Duration(days: daysLeft)),
      )),
      now: now,
    )!;

// ── Fakes for the controller ───────────────────────────────────────────────

class FakeSubscriptionService extends SubscriptionService {
  final List<PurchaseModel?> currentReplies;
  int currentCalls = 0;
  FakeSubscriptionService(this.currentReplies);

  /// Replies for GET /purchase/verify/:sessionId, in order.
  final List<String> verifyStatuses = [];
  int verifyCalls = 0;
  String? lastVerifiedSession;

  @override
  Future<CheckoutVerification> verifyCheckout(String sessionId) async {
    lastVerifiedSession = sessionId;
    final i = verifyCalls++;
    final status = verifyStatuses.isEmpty
        ? 'pending'
        : verifyStatuses[i < verifyStatuses.length ? i : verifyStatuses.length - 1];
    return CheckoutVerification.fromJson({
      'paymentStatus': status,
      'subscription': status == 'completed'
          ? purchaseJson(
              start: DateTime.now(),
              end: DateTime.now().add(const Duration(days: 30)),
              updated: DateTime.now())
          : null,
    });
  }

  @override
  Future<PurchaseModel?> getCurrentSubscription() async {
    final i = currentCalls++;
    return i < currentReplies.length ? currentReplies[i] : currentReplies.last;
  }

  @override
  Future<List<PurchaseModel>> getUserPurchases() async => [];

  @override
  Future<SubscriptionPlan> getPlanById(String id) async => vip;

  @override
  Future<TrialStatusModel> getTrialStatus() async =>
      const TrialStatusModel(hasUsedFreeTrial: true, canStartFreeTrial: false);

  @override
  Future<TrialConfigModel> getTrialConfig() async => TrialConfigModel.fromJson({});
}

class FakeAuthService extends AuthService {
  UserModel profile;
  FakeAuthService(this.profile);

  @override
  Future<UserModel> myProfile() async => profile;
}

void main() {
  group('PurchaseModel parsing', () {
    test('reads the id from a populated subscriptionId', () {
      final p = PurchaseModel.fromJson(purchaseJson(
          start: now, end: now.add(const Duration(days: 30))));
      expect(p.subscriptionId, 'vip');
      expect(p.subscriptionName, 'VIP');
      expect(p.features, ['VIP snapshot feature']);
      expect(p.autoRenew, isTrue);
    });

    test('reads a plain string subscriptionId (initiate response)', () {
      final p = PurchaseModel.fromJson(purchaseJson(
          populated: false,
          start: now,
          end: now.add(const Duration(days: 30))));
      expect(p.subscriptionId, 'vip');
    });

    test('a pending purchase is an unfinished checkout, not live', () {
      final p = PurchaseModel.fromJson(purchaseJson(
          status: 'pending',
          active: false,
          start: now,
          end: now.add(const Duration(days: 30))));
      expect(p.isLiveAt(now), isFalse);
      expect(p.statusLabelAt(now), 'Awaiting confirmation');
    });

    test('completed but past end date is expired', () {
      final p = PurchaseModel.fromJson(purchaseJson(
          start: now.subtract(const Duration(days: 40)),
          end: now.subtract(const Duration(days: 10))));
      expect(p.isLiveAt(now), isFalse);
      expect(p.statusLabelAt(now), 'Ended');
    });
  });

  group('ActiveSubscription.resolve', () {
    test('prefers a live paid purchase', () {
      final a = paidActive(vip);
      expect(a.planName, 'VIP');
      expect(a.planId, 'vip');
      expect(a.isPaid, isTrue);
      expect(a.daysLeftAt(now), 20);
    });

    test('falls back to the promo trial on the profile (current is null)', () {
      final a = ActiveSubscription.resolve(
        current: null,
        user: user(
            status: 'trial',
            type: 'VIP',
            trialEnd: now.add(const Duration(days: 29))),
        plans: [vip, forex, crypto],
        now: now,
      )!;
      expect(a.isTrial, isTrue);
      expect(a.planId, 'vip');
      expect(a.amount, 0);
      expect(a.daysLeftAt(now), 29);
    });

    test('pending checkout + trial still resolves to the trial', () {
      final a = ActiveSubscription.resolve(
        current: PurchaseModel.fromJson(purchaseJson(
            planId: 'crypto',
            name: 'Crypto',
            status: 'pending',
            active: false,
            start: now,
            end: now.add(const Duration(days: 30)))),
        user: user(
            status: 'trial',
            type: 'VIP',
            trialEnd: now.add(const Duration(days: 29))),
        plans: [vip, crypto],
        now: now,
      )!;
      expect(a.planName, 'VIP');
      expect(a.isTrial, isTrue);
    });

    test('no access → null', () {
      expect(
          ActiveSubscription.resolve(user: user(), now: now), isNull);
      expect(
          ActiveSubscription.resolve(
              user: user(
                  status: 'active',
                  type: 'VIP',
                  end: now.subtract(const Duration(days: 1))),
              now: now),
          isNull);
    });
  });

  group('SubscriptionRules.actionFor', () {
    test('no plan → subscribe', () {
      expect(SubscriptionRules.actionFor(vip, null, now: now).type,
          PlanActionType.subscribe);
    });

    test('on a trial → any plan is an upgrade from trial', () {
      final trial = ActiveSubscription.resolve(
        user: user(
            status: 'trial',
            type: 'VIP',
            trialEnd: now.add(const Duration(days: 5))),
        plans: [vip],
        now: now,
      );
      for (final p in [vip, crypto]) {
        final a = SubscriptionRules.actionFor(p, trial, now: now);
        expect(a.type, PlanActionType.upgradeFromTrial);
        expect(a.needsConfirmation, isTrue);
      }
    });

    test('same paid plan with time left is blocked', () {
      final a = SubscriptionRules.actionFor(vip, paidActive(vip), now: now);
      expect(a.type, PlanActionType.currentPlan);
      expect(a.isBlocked, isTrue);
      expect(SubscriptionRules.blockedReason(a.active!, now),
          contains('Renewal opens on'));
    });

    test('same paid plan inside the 7-day window can be renewed', () {
      final a = SubscriptionRules.actionFor(
          vip, paidActive(vip, daysLeft: 7), now: now);
      expect(a.type, PlanActionType.renew);
      expect(a.isBlocked, isFalse);
    });

    test('higher price → upgrade, lower → downgrade, both confirmed', () {
      final up = SubscriptionRules.actionFor(vip, paidActive(crypto), now: now);
      final down =
          SubscriptionRules.actionFor(crypto, paidActive(vip), now: now);
      expect(up.type, PlanActionType.upgrade);
      expect(down.type, PlanActionType.downgrade);
      expect(up.needsConfirmation && down.needsConfirmation, isTrue);
      expect(SubscriptionRules.confirmationMessage(down, crypto, now),
          contains('not refunded or carried over'));
    });
  });

  group('activation check', () {
    final initiatedAt = now.subtract(const Duration(seconds: 30));

    PurchaseModel doc({
      String planId = 'vip',
      String status = 'completed',
      bool active = true,
      DateTime? updated,
    }) =>
        PurchaseModel.fromJson(purchaseJson(
          planId: planId,
          status: status,
          active: active,
          start: now,
          end: now.add(const Duration(days: 30)),
          updated: updated ?? now,
        ));

    test('fresh completed doc for the plan counts', () {
      expect(
          SubscriptionRules.isActivatedBy(doc(),
              planId: 'vip', initiatedAt: initiatedAt, now: now),
          isTrue);
    });

    test('pending, other plan, or stale doc does not count', () {
      bool check(PurchaseModel? p) => SubscriptionRules.isActivatedBy(p,
          planId: 'vip', initiatedAt: initiatedAt, now: now);
      expect(check(null), isFalse);
      expect(check(doc(status: 'pending', active: false)), isFalse);
      expect(check(doc(planId: 'crypto')), isFalse);
      expect(
          check(doc(updated: now.subtract(const Duration(days: 3)))), isFalse);
    });

    test('profile check needs a paid status on the same plan', () {
      bool check(UserModel u) =>
          SubscriptionRules.isProfileActivated(u, planName: 'VIP', now: now);
      expect(
          check(user(
              status: 'trial',
              type: 'VIP',
              trialEnd: now.add(const Duration(days: 9)))),
          isFalse);
      expect(
          check(user(
              status: 'active',
              type: 'Crypto',
              end: now.add(const Duration(days: 9)))),
          isFalse);
      expect(
          check(user(
              status: 'active',
              type: 'VIP',
              end: now.add(const Duration(days: 30)))),
          isTrue);
    });
  });

  group('SubscriptionsController.pollActivation', () {
    setUp(() => Get.testMode = true);
    tearDown(Get.reset);

    SubscriptionsController build(
      List<PurchaseModel?> replies, {
      UserModel? profile,
      Duration timeout = const Duration(milliseconds: 200),
    }) {
      final c = SubscriptionsController(
        service: FakeSubscriptionService(replies),
        authService: FakeAuthService(profile ??
            user(
                status: 'trial',
                type: 'VIP',
                trialEnd: DateTime.now().add(const Duration(days: 9)))),
        pollInterval: const Duration(milliseconds: 10),
        pollTimeout: timeout,
      );
      c.prepareActivation(
        plan: vip,
        initiatedAt: DateTime.now().subtract(const Duration(seconds: 5)),
        wasAlreadyOnPlan: false,
        amount: 79,
      );
      return c;
    }

    PurchaseModel liveVip() => PurchaseModel.fromJson(purchaseJson(
          start: DateTime.now(),
          end: DateTime.now().add(const Duration(days: 30)),
          updated: DateTime.now(),
        ));

    test('waits for the webhook, then shows success with the plan', () async {
      final c = build([null, null, liveVip()]);
      await c.pollActivation();
      expect(c.activationState.value, ActivationState.success);
      expect(c.activatedPurchase.value?.subscriptionName, 'VIP');
      expect(c.activationPlan.value?.name, 'VIP');
    });

    test('never activated within the timeout → delayed, not success',
        () async {
      final c = build([null]);
      await c.pollActivation();
      expect(c.activationState.value, ActivationState.delayed);
      expect(c.activatedPurchase.value, isNull);
    });

    test('profile switching from trial to paid also confirms', () async {
      final c = build([null],
          profile: user(
              status: 'active',
              type: 'VIP',
              end: DateTime.now().add(const Duration(days: 30))));
      await c.pollActivation();
      expect(c.activationState.value, ActivationState.success);
    });

    test('"check again" after a delay can still succeed', () async {
      final service = FakeSubscriptionService([null]);
      final c = SubscriptionsController(
        service: service,
        authService: FakeAuthService(user()),
        pollInterval: const Duration(milliseconds: 10),
        pollTimeout: const Duration(milliseconds: 50),
      )..prepareActivation(
          plan: vip,
          initiatedAt: DateTime.now(),
          wasAlreadyOnPlan: false,
          amount: 79);
      await c.pollActivation();
      expect(c.activationState.value, ActivationState.delayed);

      service.currentReplies
        ..clear()
        ..add(liveVip());
      await c.pollActivation();
      expect(c.activationState.value, ActivationState.success);
    });
  });

  group('Monthly / yearly billing', () {
    test('API without a yearly price → yearly unavailable (current backend)',
        () {
      // Exactly what /api/v1/subscription returns today.
      final p = SubscriptionPlan.fromJson({
        '_id': 'vip',
        'name': 'VIP',
        'price': 79,
        'yearlyEnabled': true,
        'billingCycle': 'monthly',
      });
      expect(p.hasYearly, isFalse);
      expect(p.priceFor('yearly'), 79, reason: 'never invent a yearly price');
      expect(p.yearlySavingsPercent, 0);
    });

    test('reads a yearly price once the backend adds one', () {
      for (final json in [
        {'yearlyPrice': 790},
        {'priceYearly': '790'},
        {'yearly': 790},
        {'yearly': {'price': 790}},
        {'prices': {'monthly': 79, 'yearly': 790}},
      ]) {
        final p = SubscriptionPlan.fromJson({
          '_id': 'vip',
          'name': 'VIP',
          'price': 79,
          'yearlyEnabled': true,
          ...json,
        });
        expect(p.hasYearly, isTrue, reason: '$json');
        expect(p.priceFor('yearly'), 790);
        expect(p.priceFor('monthly'), 79);
        expect(p.yearlySavingsPercent, 16); // 948 → 790
        expect(p.yearlyPerMonth!.toStringAsFixed(2), '65.83');
      }
    });

    test('yearlyEnabled false hides a yearly price', () {
      final p = SubscriptionPlan.fromJson({
        '_id': 'x',
        'name': 'X',
        'price': 10,
        'yearlyEnabled': false,
        'yearlyPrice': 100,
      });
      expect(p.hasYearly, isFalse);
    });

    SubscriptionPlan yearlyPlan(String id, String name, double m, double y) =>
        SubscriptionPlan.fromJson({
          '_id': id,
          'name': name,
          'price': m,
          'yearlyEnabled': true,
          'yearlyPrice': y,
        });

    test('same plan, other cycle → change billing (allowed, confirmed)', () {
      final a = SubscriptionRules.actionFor(
          yearlyPlan('vip', 'VIP', 79, 790), paidActive(vip),
          now: now, cycle: 'yearly');
      expect(a.type, PlanActionType.changeBilling);
      expect(a.isBlocked, isFalse);
      expect(a.needsConfirmation, isTrue);
      expect(a.buttonLabel('VIP'), 'Switch to yearly billing');
    });

    test('compares plans per month across cycles', () {
      // VIP monthly $79 vs Forex yearly $470 (~$39/mo) → downgrade.
      final down = SubscriptionRules.actionFor(
          yearlyPlan('forex', 'Forex', 49, 470), paidActive(vip),
          now: now, cycle: 'yearly');
      expect(down.type, PlanActionType.downgrade);
      expect(SubscriptionRules.confirmationMessage(down, forex, now),
          contains('a year'));
    });

    test('controller uses the cycle price and blocks yearly when missing',
        () {
      final c = SubscriptionsController(
        service: FakeSubscriptionService([null]),
        authService: FakeAuthService(user()),
      );
      final withYearly = yearlyPlan('vip', 'VIP', 79, 790);
      c.plans.assignAll([withYearly, forex]);

      c.selectPlan('vip');
      expect(c.planPrice, 79);
      c.setBillingCycle('yearly');
      expect(c.planPrice, 790);
      expect(c.dueToday, 790);
      expect(c.yearlyUnavailableReason(withYearly), isNull);

      // Forex has no yearly price from the API.
      expect(c.yearlyUnavailableReason(forex), contains('coming soon'));
      c.setBillingCycle('monthly');
      expect(c.yearlyUnavailableReason(forex), isNull);
    });
  });

  group('verify endpoint (GET /purchase/verify/:sessionId)', () {
    setUp(() => Get.testMode = true);
    tearDown(Get.reset);

    test('parses the real response shape', () {
      final v = CheckoutVerification.fromJson({
        'paymentStatus': 'pending',
        'subscription': purchaseJson(
            start: now, end: now.add(const Duration(days: 30))),
      });
      expect(v.isCompleted, isFalse);
      expect(v.subscription?.subscriptionName, 'VIP');
      expect(CheckoutVerification.fromJson({'paymentStatus': 'expired'}).isDead,
          isTrue);
    });

    test('session verified as paid → success without webhook polling',
        () async {
      final service = FakeSubscriptionService([null])
        ..verifyStatuses.addAll(['pending', 'completed']);
      final c = SubscriptionsController(
        service: service,
        authService: FakeAuthService(user()),
        pollInterval: const Duration(milliseconds: 10),
        pollTimeout: const Duration(milliseconds: 500),
      )..prepareActivation(
          plan: vip,
          initiatedAt: DateTime.now(),
          wasAlreadyOnPlan: false,
          amount: 79,
          sessionId: 'cs_test_123');
      await c.pollActivation();
      expect(c.activationState.value, ActivationState.success);
      expect(service.lastVerifiedSession, 'cs_test_123');
      expect(service.verifyCalls, 2);
      expect(c.activatedPurchase.value?.subscriptionName, 'VIP');
    });

    test('no session id → falls back to /user/current polling', () async {
      final service = FakeSubscriptionService([
        null,
        PurchaseModel.fromJson(purchaseJson(
            start: DateTime.now(),
            end: DateTime.now().add(const Duration(days: 30)),
            updated: DateTime.now())),
      ]);
      final c = SubscriptionsController(
        service: service,
        authService: FakeAuthService(user()),
        pollInterval: const Duration(milliseconds: 10),
        pollTimeout: const Duration(milliseconds: 500),
      )..prepareActivation(
          plan: vip,
          initiatedAt: DateTime.now(),
          wasAlreadyOnPlan: false,
          amount: 79);
      await c.pollActivation();
      expect(c.activationState.value, ActivationState.success);
      expect(service.verifyCalls, 0);
    });

    test('expired checkout shows as expired in history', () {
      final p = PurchaseModel.fromJson(purchaseJson(
          status: 'expired',
          active: false,
          start: now,
          end: now.add(const Duration(days: 30))));
      expect(p.statusLabelAt(now), 'Checkout expired');
    });

    test('renewal message says days are kept (backend adds to end date)', () {
      final a = SubscriptionRules.actionFor(
          vip, paidActive(vip, daysLeft: 5), now: now);
      expect(a.type, PlanActionType.renew);
      expect(SubscriptionRules.confirmationMessage(a, vip, now),
          contains('keep the days you have left'));
    });
  });
}
