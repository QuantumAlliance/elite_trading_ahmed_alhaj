import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/model/subscription_models.dart';
import '../../data/subscription_rules.dart';
import 'premium_widgets.dart';

/// Asks the user to confirm a switch, renewal or trial upgrade before
/// checkout. Resolves to true when they continue.
Future<bool> confirmPlanChange(
  PlanAction action,
  SubscriptionPlan plan,
  DateTime now,
) async {
  final ok = await Get.dialog<bool>(
    Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24),
      child: Container(
        padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
        decoration: BoxDecoration(
          color: const Color(0xFF17112E),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Premium.gold.withValues(alpha: 0.35)),
          boxShadow: [
            BoxShadow(
              color: Premium.purple.withValues(alpha: 0.3),
              blurRadius: 40,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: Premium.goldGradient,
              ),
              child: Icon(
                action.isSwitch
                    ? Icons.swap_horiz_rounded
                    : Icons.workspace_premium_outlined,
                color: const Color(0xFF2A1A00),
                size: 28,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              action.buttonLabel(plan.name),
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              SubscriptionRules.confirmationMessage(action, plan, now),
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 13,
                color: Colors.white70,
                height: 1.55,
              ),
            ),
            const SizedBox(height: 22),
            PremiumButton(
              text: 'Continue',
              gold: true,
              icon: Icons.arrow_forward_rounded,
              onTap: () => Get.back(result: true),
            ),
            const SizedBox(height: 10),
            PremiumButton(
              text: 'Keep current plan',
              primary: false,
              onTap: () => Get.back(result: false),
            ),
          ],
        ),
      ),
    ),
  );
  return ok == true;
}
