import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'constants/constants.dart';
import 'services/api_service.dart';
import 'services/rider_orders_realtime.dart';
import 'services/session_client.dart';
import 'utils/session_guard.dart';
import 'screens/common/loginScreen.dart';
import 'screens/customer/customerDashboardScreen.dart';
import 'screens/vendor/vendorDashboardScreen.dart';
import 'screens/rider/riderDashboardScreen.dart';
import 'screens/rider/riderPickupMap.dart';
import 'screens/rider/riderDeliveryMap.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'provider/provider.dart';
import 'models/order_status.dart';
import 'provider/notification_alert_provider.dart';
import 'widgets/app_update_gate.dart';
import 'widgets/session_realtime.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: ".env");

  // Initialize Hive
  await Hive.initFlutter();

  // Register Hive adapters
  Hive.registerAdapter(OrderStatusAdapter());

  // Open Hive boxes
  await Hive.openBox('delivery_photos');
  await Hive.openBox<OrderStatus>('order_statuses');

  // Warm the SVG cache for the bottom-nav icons so they paint
  // instantly on first render and never blank out during navigation.
  await _precacheNavIcons();

  SessionGuard.navigatorKey = navigatorKey;
  ApiService.onSessionRejected = SessionGuard.forceLogout;
  http.runWithClient(() => runApp(const MyApp()), () => SessionClient());
}

Future<void> _precacheNavIcons() async {
  const navIcons = [
    'assets/icons/home.svg',
    'assets/icons/favorite.svg',
    'assets/icons/chicken.svg',
    'assets/icons/klasrum.svg',
    'assets/icons/orders.svg',
    'assets/icons/notif.svg',
    'assets/icons/delivery.svg',
    'assets/icons/Pending.svg',
    'assets/icons/wallet.svg',
  ];
  for (final asset in navIcons) {
    try {
      final loader = SvgAssetLoader(asset);
      await svg.cache.putIfAbsent(
        loader.cacheKey(null),
        () => loader.loadBytes(null),
      );
    } catch (_) {
      // Ignore precache failures; icons will still load lazily on demand.
    }
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AddressProvider()),
        ChangeNotifierProvider(create: (_) => AppUpdateProvider()),
        ChangeNotifierProvider(create: (_) => BadgeProvider()),
        ChangeNotifierProvider(create: (_) => CategoryProvider()),
        ChangeNotifierProvider(create: (_) => ItemsProvider()),
        ChangeNotifierProvider(create: (_) => KlasrumProvider()),
        ChangeNotifierProvider(create: (_) => MessageProvider()),
        ChangeNotifierProvider(create: (_) => NotificationAlertProvider()),
        ChangeNotifierProvider(create: (_) => NotificationProvider()),
        ChangeNotifierProvider(create: (_) => OrderStatusProvider()),
        ChangeNotifierProvider(create: (_) => OrdersProvider()),
        ChangeNotifierProvider(create: (_) => PodProvider()),
        ChangeNotifierProvider(create: (_) => ShopsProvider()),
      ],
      child: MaterialApp(
        navigatorKey: navigatorKey,
        navigatorObservers: [riderOrdersRouteObserver],
        builder: (context, child) => SessionRealtime(
          navigatorKey: navigatorKey,
          child: AppUpdateGate(
            navigatorKey: navigatorKey,
            child: child ?? const SizedBox.shrink(),
          ),
        ),
        debugShowCheckedModeBanner: false,
        title: 'AgrifyConnect App',
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(
            seedColor: AppColors.brandPrimary,
            primary: AppColors.brandPrimary,
            secondary: AppColors.accentAmber,
            surface: Colors.white,
            error: AppColors.error,
          ),
          scaffoldBackgroundColor: AppColors.surfaceLight,
          appBarTheme: const AppBarTheme(
            backgroundColor: AppColors.brandPrimary,
            foregroundColor: Colors.white,
            elevation: 0,
          ),
          elevatedButtonTheme: ElevatedButtonThemeData(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.brandPrimary,
              foregroundColor: Colors.white,
            ),
          ),
          bottomNavigationBarTheme: const BottomNavigationBarThemeData(
            selectedItemColor: AppColors.brandPrimary,
            unselectedItemColor: AppColors.textSecondary,
            backgroundColor: Colors.white,
          ),
        ),
        initialRoute: '/customerDashboard',
        routes: {
          '/': (context) => const LoginScreen(),
          '/customerDashboard': (context) => const CustomerDashboardScreen(),
          '/vendorDashboard': (context) => const VendorDashboardScreen(),
          '/riderDashboard': (context) => const RiderDashboardScreen(),
          '/riderPickupMap': (context) => const RiderPickupMapScreen(),
          '/riderDeliveryMap': (context) => const RiderDeliveryMapScreen(),
        },
      ),
    );
  }
}
