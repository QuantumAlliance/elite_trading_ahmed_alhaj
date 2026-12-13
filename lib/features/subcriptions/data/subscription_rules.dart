import '../../authentication/data/user_model.dart';
import 'model/subscription_models.dart';

/// Pure subscription rules, kept free of GetX and widgets so they can be unit
/// tested.
///
/// What the backend does (checked against api.elitetradersignals.com):
/// * One purchase document per user. Each POST /purchase/initiate overwrites
///   it with the new plan, a fresh startDate and paymentStatus `pending`.
///   The Stripe webhook then marks it `completed` + `isActive`.
/// * A paid switch starts the new plan from the payment date. Days left on
///   the old plan are not carried over.
/// * Promo/trial access lives on the user document (subscriptionStatus
///   `trial`). /subscription/user/current returns null for it.
/// * The trial can be used once. Trial attempts after that get a 400 with a
///   reason.

/// The plan the user can use right now, from whichever source has it.
class ActiveSubscription {
  final String planName;
  final String? planId;

  /// `active` (paid) or `trial`.
  final String status;
  final DateTime? startDate;
  final DateTime? endDate;
  final double amount;
  final String billingCycle;
  final bool autoRenew;
  final List<String> features;

  const ActiveSubscription({
    required this.planName,
    this.planId,
    required this.status,
    this.startDate,
    this.endDate,
    this.amount = 0,
    this.billingCycle = 'monthly',
    this.autoRenew = false,
    this.features = const [],
  });

  bool get isTrial => status == 'trial';
  bool get isPaid => status == 'active';

  /// Whole days left, never negative; null when there is no end date.
  int? daysLeftAt(DateTime now) {
    final end = endDate;
    if (end == null) return null;
    final diff = end.difference(now);
    if (diff.isNegative) return 0;
    return diff.inDays; // whole days; 0 reads as "Ends today"
  }

  /// Share of the period already used, 0..1; null when the dates are unknown.
  double? progressAt(DateTime now) {
    final start = startDate, end = endDate;
    if (start == null || end == null || !end.isAfter(start)) return null;
    final used = now.difference(start).inSeconds /
        end.difference(start).inSeconds;
    return used.clamp(0.0, 1.0);
  }

  bool matchesPlan(SubscriptionPlan plan) {
    if (planId != null && planId!.isNotEmpty) return planId == plan.id;
    return planName.toLowerCase() == plan.name.toLowerCase();
  }

  /// Uses the paid purchase when it is live, otherwise the trial or promo
  /// access recorded on the user. Returns null when the user has no access.
  static ActiveSubscription? resolve({
    PurchaseModel? current,
    UserModel? user,
    List<SubscriptionPlan> plans = const [],
    required DateTime now,
  }) {
    if (current != null && current.isLiveAt(now)) {
      return ActiveSubscription(
        planName: current.subscriptionName,
        planId: current.subscriptionId.isEmpty ? null : current.subscriptionId,
        status: current.isFreeTrial ? 'trial' : 'active',
        startDate: current.startDate,
        endDate: current.endDate,
        amount: current.amount,
        billingCycle: current.billingCycle,
        autoRenew: current.autoRenew,
        features: current.features,
      );
    }

    if (user == null || !user.isSubscriptionActive) return null;
    if (user.role.toLowerCase() == 'admin') return null;

    final name = (user.subscriptionType ?? '').trim();
    final plan = plans.where((p) => p.name.toLowerCase() == name.toLowerCase());
    final match = plan.isEmpty ? null : plan.first;
    final status = user.subscriptionStatus.toLowerCase() == 'trial'
        ? 'trial'
        : 'active';

    return ActiveSubscription(
      planName: name.isEmpty ? 'Premium' : name,
      planId: match?.id,
      status: status,
      endDate: status == 'trial'
          ? (user.freeTrialEndDate ?? user.subscriptionEndDate)
          : user.subscriptionEndDate,
      amount: status == 'trial' ? 0 : (match?.price ?? 0),
      features: match?.features ?? const [],
    );
  }
}

enum PlanActionType {
  /// No current access: a normal first purchase.
  subscribe,

  /// On a free trial or promo: buying any plan ends the trial now.
  upgradeFromTrial,

  /// Same paid plan, inside the renewal window.
  renew,

  /// Same paid plan, too early to renew: blocked.
  currentPlan,

  /// Different paid plan at a higher price.
  upgrade,

  /// Different paid plan at a lower or equal price.
  downgrade,

  /// Same paid plan, moving between monthly and yearly billing.
  changeBilling,
}

class PlanAction {
  final PlanActionType type;
  final ActiveSubscription? active;

  /// Billing cycle the action is for ('monthly' | 'yearly').
  final String cycle;

  const PlanAction(this.type, [this.active, this.cycle = 'monthly']);

  bool get isBlocked => type == PlanActionType.currentPlan;

  bool get isSwitch =>
      type == PlanActionType.upgrade ||
      type == PlanActionType.downgrade ||
      type == PlanActionType.changeBilling;

  /// Whether the user has to confirm first because they lose time on the
  /// plan they have now.
  bool get needsConfirmation =>
      isSwitch || type == PlanActionType.upgradeFromTrial ||
      type == PlanActionType.renew;

  String buttonLabel(String planName) {
    switch (type) {
      case PlanActionType.changeBilling:
        return cycle == 'yearly'
            ? 'Switch to yearly billing'
            : 'Switch to monthly billing';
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

  /// A paid plan can be renewed by hand this many days before it ends.
  static const int renewWindowDays = 7;

  static PlanAction actionFor(
    SubscriptionPlan target,
    ActiveSubscription? active, {
    required DateTime now,
    String cycle = 'monthly',
  }) {
    final type = _typeFor(target, active, now: now, cycle: cycle);
    return PlanAction(type, active, cycle);
  }

  static PlanActionType _typeFor(
    SubscriptionPlan target,
    ActiveSubscription? active, {
    required DateTime now,
    required String cycle,
  }) {
    if (active == null) return PlanActionType.subscribe;
    if (active.isTrial) {
      return PlanActionType.upgradeFromTrial;
    }

    if (active.matchesPlan(target)) {
      if (active.billingCycle != cycle) {
        return PlanActionType.changeBilling;
      }
      final left = active.daysLeftAt(now);
      if (left != null && left <= renewWindowDays) {
        return PlanActionType.renew;
      }
      return PlanActionType.currentPlan;
    }

    // Compare what each costs per month so monthly and yearly line up.
    double perMonth(double amount, String c) => c == 'yearly' ? amount / 12 : amount;
    final current = perMonth(active.amount, active.billingCycle);
    final next = perMonth(target.priceFor(cycle), cycle);
    return next > current ? PlanActionType.upgrade : PlanActionType.downgrade;
  }

  /// Why [PlanActionType.currentPlan] is blocked.
  static String blockedReason(ActiveSubscription active, DateTime now) {
    final end = active.endDate;
    if (end == null) {
      return 'You are already subscribed to ${active.planName}.';
    }
    final opens = end.subtract(const Duration(days: renewWindowDays));
    return 'You are already on ${active.planName} until ${formatDate(end)}. '
        'Renewal opens on ${formatDate(opens)}.';
  }

  /// Body of the confirmation dialog shown before checkout.
  static String confirmationMessage(
    PlanAction action,
    SubscriptionPlan target,
    DateTime now,
  ) {
    final active = action.active;
    final left = active?.daysLeftAt(now);
    final leftText = left == null
        ? ''
        : ' (${left == 1 ? '1 day' : '$left days'} left)';

    switch (action.type) {
      case PlanActionType.upgradeFromTrial:
        return 'Your free ${active!.planName} access$leftText ends as soon as '
            'the payment is confirmed. ${target.name} then runs for '
            '${period(action.cycle)} from the payment date.';
      case PlanActionType.renew:
        return 'Your ${target.name} plan$leftText is extended by another '
            '${action.cycle == 'yearly' ? 'year' : 'month'}, added on top of '
            'its current end date, so you keep the days you have left.';
      case PlanActionType.changeBilling:
        return 'You are on ${target.name} with ${active!.billingCycle} '
            'billing$leftText. ${target.name} switches to ${action.cycle} '
            'billing from the payment date. Unused days on the current '
            'period are not refunded or carried over.';
      case PlanActionType.upgrade:
      case PlanActionType.downgrade:
        return 'You are on ${active!.planName}$leftText. ${target.name} '
            'replaces it as soon as the payment is confirmed and runs for '
            '${period(action.cycle)} from the payment date. Unused days on '
            '${active.planName} are not refunded or carried over.';
      case PlanActionType.subscribe:
      case PlanActionType.currentPlan:
        return '';
    }
  }

  static String period(String cycle) => cycle == 'yearly' ? 'a year' : 'a month';

  /// Whether [current] shows the checkout started at [initiatedAt] for
  /// [planId] as paid and active.
  ///
  /// The single purchase document already exists before payment, so a live
  /// document only counts when it is for this plan and was written by this
  /// checkout, not left over from an earlier period.
  static bool isActivatedBy(
    PurchaseModel? current, {
    required String planId,
    required DateTime initiatedAt,
    required DateTime now,
  }) {
    if (current == null || !current.isLiveAt(now)) return false;
    if (current.subscriptionId != planId) return false;
    final since = initiatedAt.subtract(const Duration(minutes: 2));
    final touched = current.updatedAt ?? current.startDate;
    return !touched.isBefore(since);
  }

  /// Same check against the user profile.
  static bool isProfileActivated(
    UserModel? user, {
    required String planName,
    required DateTime now,
  }) {
    if (user == null) return false;
    return user.subscriptionStatus.toLowerCase() == 'active' &&
        (user.subscriptionType ?? '').toLowerCase() == planName.toLowerCase() &&
        (user.subscriptionEndDate == null ||
            user.subscriptionEndDate!.isAfter(now));
  }

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];

  static String formatDate(DateTime d) {
    final l = d.toLocal();
    return '${_months[l.month - 1]} ${l.day}, ${l.year}';
  }
}
