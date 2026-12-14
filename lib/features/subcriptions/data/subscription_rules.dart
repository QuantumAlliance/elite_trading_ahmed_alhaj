import 'model/subscription_models.dart';

/// Subscription rules, free of GetX and widgets so they can be unit tested.
/// They mirror what the backend enforces on POST /purchase/initiate:
///
/// * The same plan on the same cycle can be renewed only in the last
///   [SubscriptionRules.renewWindowDays] days; a renewal is added on top of
///   the current end date.
/// * Any other plan or cycle is a switch: it starts on the payment date and
///   replaces the current plan (unused days are not carried over).
/// * Buying while on a trial or promo ends the free access at payment.

/// The plan the user can use right now, from GET /user/current.
class ActiveSubscription {
  final String planName;
  final String? planId;
  final bool isTrial;
  final DateTime startDate;
  final DateTime endDate;
  final double amount;
  final BillingCycle billingCycle;
  final bool autoRenew;
  final List<String> features;

  const ActiveSubscription({
    required this.planName,
    this.planId,
    this.isTrial = false,
    required this.startDate,
    required this.endDate,
    this.amount = 0,
    this.billingCycle = BillingCycle.monthly,
    this.autoRenew = false,
    this.features = const [],
  });

  bool get isPaid => !isTrial;

  /// Whole days left, never negative. 0 reads as "Ends today".
  int daysLeftAt(DateTime now) {
    final diff = endDate.difference(now);
    return diff.isNegative ? 0 : diff.inDays;
  }

  /// Share of the period already used, 0..1; null when the dates are unusable.
  double? progressAt(DateTime now) {
    if (!endDate.isAfter(startDate)) return null;
    final used = now.difference(startDate).inSeconds /
        endDate.difference(startDate).inSeconds;
    return used.clamp(0.0, 1.0);
  }

  bool matchesPlan(SubscriptionPlan plan) {
    final id = planId;
    if (id != null && id.isNotEmpty) return id == plan.id;
    return planName.toLowerCase() == plan.name.toLowerCase();
  }

  /// The user's access from /user/current, or null when they have none.
  static ActiveSubscription? resolve(PurchaseModel? current, DateTime now) {
    if (current == null || !current.grantsAccessAt(now)) return null;
    return ActiveSubscription(
      planName: current.subscriptionName,
      planId: current.subscriptionId.isEmpty ? null : current.subscriptionId,
      isTrial: current.isFreeAccess,
      startDate: current.startDate,
      endDate: current.endDate,
      amount: current.amount,
      billingCycle: current.billingCycle,
      autoRenew: current.autoRenew,
      features: current.features,
    );
  }
}

enum PlanActionType {
  /// No current access: a normal first purchase.
  subscribe,

  /// On a free trial or promo: buying ends the free access at payment.
  upgradeFromTrial,

  /// Same plan and cycle, inside the renewal window.
  renew,

  /// Same plan and cycle, too early to renew: blocked.
  currentPlan,

  /// Different plan costing more per month.
  upgrade,

  /// Different plan costing the same or less per month.
  downgrade,

  /// Same plan, moving between monthly and yearly billing.
  changeBilling,
}

class PlanAction {
  final PlanActionType type;
  final ActiveSubscription? active;
  final BillingCycle cycle;

  const PlanAction(this.type, this.cycle, [this.active]);

  bool get isBlocked => type == PlanActionType.currentPlan;

  bool get isSwitch =>
      type == PlanActionType.upgrade ||
      type == PlanActionType.downgrade ||
      type == PlanActionType.changeBilling;

  /// The user confirms first whenever the current plan is affected.
  bool get needsConfirmation =>
      isSwitch ||
      type == PlanActionType.upgradeFromTrial ||
      type == PlanActionType.renew;

  String buttonLabel(String planName) {
    switch (type) {
      case PlanActionType.changeBilling:
        return 'Switch to ${cycle.api} billing';
      case PlanActionType.subscribe:
        return 'Continue with $planName';
      case PlanActionType.upgradeFromTrial:
        return 'Upgrade to paid $planName';
      case PlanActionType.renew:
        return 'Renew $planName';
      case PlanActionType.currentPlan:
        return 'This is your current plan';
      case PlanActionType.upgrade:
        return 'Upgrade to $planName';
      case PlanActionType.downgrade:
        return 'Switch to $planName';
    }
  }
}

abstract class SubscriptionRules {
  SubscriptionRules._();

  /// A plan can be renewed this many days before it ends.
  static const int renewWindowDays = 7;

  static PlanAction actionFor(
    SubscriptionPlan target,
    BillingCycle cycle,
    ActiveSubscription? active, {
    required DateTime now,
  }) =>
      PlanAction(_typeFor(target, cycle, active, now), cycle, active);

  static PlanActionType _typeFor(
    SubscriptionPlan target,
    BillingCycle cycle,
    ActiveSubscription? active,
    DateTime now,
  ) {
    if (active == null) return PlanActionType.subscribe;
    if (active.isTrial) return PlanActionType.upgradeFromTrial;

    if (active.matchesPlan(target)) {
      if (active.billingCycle != cycle) return PlanActionType.changeBilling;
      return active.daysLeftAt(now) <= renewWindowDays
          ? PlanActionType.renew
          : PlanActionType.currentPlan;
    }

    // Compare monthly-equivalent cost so monthly and yearly line up.
    final currentPerMonth = active.billingCycle == BillingCycle.yearly
        ? active.amount / 12
        : active.amount;
    final nextPerMonth = target.offer(cycle)?.perMonth ?? 0;
    return nextPerMonth > currentPerMonth
        ? PlanActionType.upgrade
        : PlanActionType.downgrade;
  }

  /// Why [PlanActionType.currentPlan] is blocked.
  static String blockedReason(ActiveSubscription active) {
    final opens =
        active.endDate.subtract(const Duration(days: renewWindowDays));
    return 'You are already on ${active.planName} until '
        '${formatDate(active.endDate)}. Renewal opens on ${formatDate(opens)}.';
  }

  /// Body of the confirmation dialog shown before checkout.
  static String confirmationMessage(
    PlanAction action,
    SubscriptionPlan target,
    DateTime now,
  ) {
    final active = action.active;
    final left = active?.daysLeftAt(now);
    final leftText =
        left == null ? '' : ' (${left == 1 ? '1 day' : '$left days'} left)';
    final period = 'a ${action.cycle.unit}';

    switch (action.type) {
      case PlanActionType.upgradeFromTrial:
        return 'Your free ${active!.planName} access$leftText ends as soon as '
            'the payment is confirmed. ${target.name} then runs for $period '
            'from the payment date.';
      case PlanActionType.renew:
        return 'Your ${target.name} plan$leftText is extended by another '
            '${action.cycle.unit}, added on top of its current end date, so '
            'you keep the days you have left.';
      case PlanActionType.changeBilling:
        return 'You are on ${target.name} with ${active!.billingCycle.api} '
            'billing$leftText. It switches to ${action.cycle.api} billing from '
            'the payment date. Unused days on the current period are not '
            'refunded or carried over.';
      case PlanActionType.upgrade:
      case PlanActionType.downgrade:
        return 'You are on ${active!.planName}$leftText. ${target.name} '
            'replaces it as soon as the payment is confirmed and runs for '
            '$period from the payment date. Unused days on ${active.planName} '
            'are not refunded or carried over.';
      case PlanActionType.subscribe:
      case PlanActionType.currentPlan:
        return '';
    }
  }

  /// Fallback check when no Stripe session id is known: [current] shows a
  /// live [planId] written after the checkout started.
  static bool isActivatedBy(
    PurchaseModel? current, {
    required String planId,
    required DateTime initiatedAt,
    required DateTime now,
  }) {
    if (current == null || !current.grantsAccessAt(now)) return false;
    if (current.subscriptionId != planId) return false;
    final touched = current.updatedAt ?? current.startDate;
    return !touched.isBefore(initiatedAt.subtract(const Duration(minutes: 2)));
  }

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec'
  ];

  static String formatDate(DateTime d) {
    final l = d.toLocal();
    return '${_months[l.month - 1]} ${l.day}, ${l.year}';
  }
}
