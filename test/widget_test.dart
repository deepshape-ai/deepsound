import 'package:anker_recorder/main.dart';
import 'package:anker_recorder/state/recorder_controller.dart';
import 'package:anker_recorder/ui/screens/device_screen.dart';
import 'package:anker_recorder/ui/screens/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('app boots to home shell with 3-slot floating nav', (
    tester,
  ) async {
    final c = RecorderController(loadPersistedState: false);
    addTearDown(c.dispose);
    await tester.pumpWidget(SoundcoreManagerApp(controller: c));

    // Symmetrical 3-slot floating bar: Home | Record | Settings (no Device tab).
    expect(find.text('首页'), findsOneWidget);
    expect(find.text('设备'), findsNothing);
    expect(find.text('设置'), findsOneWidget);
    expect(find.byKey(const ValueKey('nav-home')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav-record')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav-settings')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('open-device-management')),
      findsOneWidget,
    );

    final nav = tester.widget<Container>(
      find.byKey(const ValueKey('bottom-navigation-bar')),
    );
    final decoration = nav.decoration! as BoxDecoration;
    expect(decoration.border, isNotNull);
    expect(decoration.borderRadius, isNotNull);

    final activeIndicator = find.byKey(const ValueKey('active-tab-indicator'));
    expect(activeIndicator, findsOneWidget);
    expect(
      tester.getCenter(activeIndicator).dy,
      greaterThan(tester.getCenter(find.text('首页')).dy),
    );
  });

  testWidgets(
    'device management opens from Home and Settings without bottom nav',
    (tester) async {
      final c = RecorderController(loadPersistedState: false);
      addTearDown(c.dispose);
      await tester.pumpWidget(SoundcoreManagerApp(controller: c));

      // Push DeviceScreen from Home top button.
      await tester.tap(find.byKey(const ValueKey('open-device-management')));
      await tester.pumpAndSettle();
      expect(find.byType(DeviceScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('bottom-navigation-bar')), findsNothing);

      // Back to Home restores bottom nav.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(DeviceScreen), findsNothing);
      expect(
        find.byKey(const ValueKey('bottom-navigation-bar')),
        findsOneWidget,
      );

      // Switch to Settings tab and verify Device entry + Minutes browser CTA.
      await tester.tap(find.byKey(const ValueKey('nav-settings')));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('open-minutes-browser')),
        200,
        scrollable: find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.byKey(const ValueKey('open-minutes-browser')), findsOneWidget);

      await tester.scrollUntilVisible(
        find.descendant(
          of: find.byType(SettingsScreen),
          matching: find.byKey(const ValueKey('open-device-management')),
        ),
        -200,
        scrollable: find
            .descendant(
              of: find.byType(SettingsScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(
        find.descendant(
          of: find.byType(SettingsScreen),
          matching: find.byKey(const ValueKey('open-device-management')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DeviceScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('bottom-navigation-bar')), findsNothing);
    },
  );
}
