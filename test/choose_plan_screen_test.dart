import 'dart:async';

import 'package:elite_trading/features/subcriptions/data/model/subscription_models.dart';
import 'package:elite_trading/features/subcriptions/data/subscription_repository.dart';
import 'package:elite_trading/features/subcriptions/presentation/controller/subscriptions_controller.dart';
import 'package:elite_trading/features/subcriptions/presentation/screen/choose_plan_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import 'subscription_test.dart' show FakeApi, now, purchase;

/// The Monthly / Yearly toggle on Choose Plan: pinned while the plans scroll,
/// solid once pinned so nothing shows through, and switching tabs calls no API.
void main() {
  late FakeApi api;
  late SubscriptionsController c;

  setUp(() {
    Get.testMode = true;
    GoogleFonts.config.allowRuntimeFetching = false;
    api = FakeApi()..current = purchase(); // on Forex monthly
    c = Get.put(SubscriptionsController(
      repository: SubscriptionRepository(
          service: api, clock: () => now, accountKey: () => 'token'),
      clock: () => now,
    ));
  });
  tearDown(Get.reset);

  Future<void> pumpScreen(WidgetTester tester) async {
    // Fonts are not bundled in tests: google_fonts reports the missing files,
    // and the stand-in test font draws every glyph as a wide square, so
    // "Yearly SAVE 17%" overflows here though it fits on devices. Ignore just
    // those two.
    final previous = FlutterError.onError;
    FlutterError.onError = (d) {
      final m = d.exceptionAsString();
      if (m.contains('google_fonts') || m.contains('RenderFlex overflowed')) {
        return;
      }
      previous?.call(d);
    };
    addTearDown(() => FlutterError.onError = previous);

    tester.view.physicalSize = const Size(1206, 2622); // iPhone, 3x
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(375, 812),
      builder: (_, __) => const GetMaterialApp(home: ChoosePlanScreen()),
    ));
    await tester.runAsync(c.onChoosePlanOpened);
    await tester.pumpAndSettle();
  }

  /// Runs [body] where google_fonts' "font not bundled" errors (thrown from
  /// its own async loads, outside the test's error hook) are ignored. Any
  /// other error, failed expectations included, still fails the test.
  Future<void> withoutFontErrors(Future<void> Function() body) {
    final done = Completer<void>();
    runZonedGuarded(() async {
      await body();
      if (!done.isCompleted) done.complete();
    }, (e, s) {
      if ('$e'.contains('allowRuntimeFetching')) return;
      if (!done.isCompleted) done.completeError(e, s);
    });
    return done.future;
  }

  Finder header() => find
      .descendant(
        of: find.byType(SliverPersistentHeader),
        matching: find.byType(AnimatedContainer),
      )
      .first;

  Color headerFill(WidgetTester tester) {
    final box = tester.widget<AnimatedContainer>(header());
    return (box.decoration! as BoxDecoration).color!;
  }

  Future<void> scrollBy(WidgetTester tester, double dy) async {
    await tester.drag(find.byType(CustomScrollView), Offset(0, -dy));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'toggle is clear at rest, pinned and opaque when scrolled',
      (tester) => withoutFontErrors(() async {
            await pumpScreen(tester);
            final restTop = tester.getTopLeft(find.text('Monthly')).dy;
            expect(headerFill(tester).a, 0, reason: 'clear before scrolling');

            for (final cycle in BillingCycle.values) {
              await tester.tap(find.textContaining(
                  cycle == BillingCycle.monthly ? 'Monthly' : 'Yearly'));
              await tester.pumpAndSettle();
              expect(c.billingCycle.value, cycle);

              // A short scroll: the toggle moves up with the title, not yet pinned,
              // so the page shows behind it as at rest.
              await scrollBy(tester, 150);
              final midTop = tester.getTopLeft(find.text('Monthly')).dy;
              expect(midTop, lessThan(restTop));
              expect(headerFill(tester).a, 0,
                  reason: 'not pinned yet ($cycle)');

              // Further: pinned at one spot, opaque, however far the plans go.
              double? pin;
              for (final step in [400.0, 900.0, 2000.0]) {
                await scrollBy(tester, step);
                final top = tester.getTopLeft(find.text('Monthly')).dy;
                pin ??= top;
                expect(top, lessThan(midTop));
                expect(top, pin, reason: 'stays at the pin ($cycle, +$step)');
                expect(top, greaterThan(0),
                    reason: 'never scrolls off ($cycle)');
                expect(headerFill(tester).a, 1,
                    reason: 'opaque while pinned ($cycle, +$step)');
              }
              final pinnedTop = tester.getTopLeft(find.text('Monthly')).dy;
              await scrollBy(tester, 300);
              expect(tester.getTopLeft(find.text('Monthly')).dy, pinnedTop,
                  reason: 'stays put at the pin');

              // Back to the top: clear again, at its original place.
              await tester.drag(
                  find.byType(CustomScrollView), const Offset(0, 6000));
              await tester.pumpAndSettle();
              expect(tester.getTopLeft(find.text('Monthly')).dy, restTop);
              expect(headerFill(tester).a, 0);
            }
          }));

  testWidgets(
      'switching tabs while scrolled calls no API',
      (tester) => withoutFontErrors(() async {
            await pumpScreen(tester);
            api.calls.clear();
            await scrollBy(tester, 600);
            for (var i = 0; i < 4; i++) {
              await tester
                  .tap(find.textContaining(i.isEven ? 'Yearly' : 'Monthly'));
              await tester.pumpAndSettle();
            }
            expect(api.total, 0);
            expect(headerFill(tester).a, 1);
          }));
}
