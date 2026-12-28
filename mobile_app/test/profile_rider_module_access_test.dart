import 'package:agriconnect/provider/address_provider.dart';
import 'package:agriconnect/provider/app_update_provider.dart';
import 'package:agriconnect/provider/notification_alert_provider.dart';
import 'package:agriconnect/screens/common/myOrderScreen.dart';
import 'package:agriconnect/screens/common/profileScreen.dart';
import 'package:agriconnect/screens/customer/shippingAddressScreen.dart';
import 'package:agriconnect/services/local_notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const unavailableMessage = 'This module is not available for rider accounts.';

  setUp(() {
    SharedPreferences.setMockInitialValues({
      'user_type': 'rider',
      'user_name': 'Test Rider',
    });
  });

  Future<void> pumpProfile(
    WidgetTester tester, {
    NotificationAlertProvider? alerts,
    Size size = const Size(800, 1400),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => AddressProvider()),
          ChangeNotifierProvider(create: (_) => AppUpdateProvider()),
          if (alerts != null) ChangeNotifierProvider.value(value: alerts),
        ],
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('blocks riders from opening My Orders', (tester) async {
    await pumpProfile(tester);

    await tester.tap(find.text('My Orders'));
    await tester.pump();

    expect(find.text(unavailableMessage), findsOneWidget);
    expect(find.byType(MyOrderScreen), findsNothing);
  });

  testWidgets('blocks riders from opening Shipping Address', (tester) async {
    await pumpProfile(tester);

    await tester.tap(find.text('Shipping Address'));
    await tester.pump();

    expect(find.text(unavailableMessage), findsOneWidget);
    expect(find.byType(ShippingAddressScreen), findsNothing);
  });

  testWidgets('pop-up notification switch follows the Settings row layout',
      (tester) async {
    final alerts = NotificationAlertProvider(service: _LocalNotifications());
    addTearDown(alerts.dispose);
    await alerts.refreshPermission();
    await pumpProfile(tester, alerts: alerts, size: const Size(390, 1240));

    final alertTitle = find.text('Pop-up notifications');
    final menuTitle = find.text('Notifications');
    final alertIcon = find.byIcon(Icons.notifications_active_outlined);
    final menuIcon = find.byIcon(Icons.notifications_outlined);
    final toggle = find.byType(Switch);

    expect(tester.getTopLeft(alertTitle).dx, tester.getTopLeft(menuTitle).dx);
    expect(tester.getTopLeft(alertIcon).dx, tester.getTopLeft(menuIcon).dx);
    expect(tester.widget<Icon>(alertIcon).size,
        tester.widget<Icon>(menuIcon).size);
    expect(tester.widget<Text>(alertTitle).style,
        tester.widget<Text>(menuTitle).style);
    expect(tester.widget<Switch>(toggle).value, isFalse);

    await tester.ensureVisible(alertTitle);
    await tester.tap(alertTitle);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).value, isTrue);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).value, isFalse);
  });
}

class _LocalNotifications extends LocalNotificationService {
  @override
  bool get isSupported => true;

  @override
  Future<bool> permissionGranted() async => true;

  @override
  Future<void> clearDelivered() async {}
}
