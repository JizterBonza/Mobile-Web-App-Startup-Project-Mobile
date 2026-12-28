import 'dart:async';
import 'dart:convert';

import 'package:agriconnect/provider/category_provider.dart';
import 'package:agriconnect/provider/shops_provider.dart';
import 'package:agriconnect/screens/customer/nearby_stores_screen.dart';
import 'package:agriconnect/screens/customer/shopScreen.dart';
import 'package:agriconnect/services/shops_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _firstShop = {
  'id': 2,
  'agrivet_id': null,
  'shop_name': 'Cebu Agrivet',
  'shop_address': 'Cebu City',
  'shop_lat': '10.3200000',
  'shop_long': '123.8900000',
  'average_rating': '4.50',
  'total_reviews': 12,
  'distance_km': 1.112,
};
const _secondShop = {
  'id': 1,
  'shop_name': 'Another Store',
  'distance_km': 1.45,
};
const _validation = {
  'success': false,
  'message': 'Validation error',
  'errors': {
    'lat': ['Check latitude.'],
  },
};

http.Response _jsonResponse(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

http.Response _nearbyResponse(List<Map<String, Object?>> stores) =>
    _jsonResponse({
      'success': true,
      'data': stores,
      'count': stores.length,
      'location': {'lat': 10.31, 'long': 123.89},
    });

Position _position(double latitude) => Position(
      latitude: latitude,
      longitude: 123.89,
      timestamp: DateTime(2026),
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );

class _Location extends GeolocatorPlatform {
  LocationPermission permission = LocationPermission.denied;
  LocationPermission permissionResponse = LocationPermission.whileInUse;
  bool enabled = true;
  int permissionRequests = 0;
  int positionRequests = 0;
  Future<Position> Function() getPosition = () async => _position(10.31);

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async {
    permissionRequests++;
    return permission = permissionResponse;
  }

  @override
  Future<bool> isLocationServiceEnabled() async => enabled;

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) {
    positionRequests++;
    return getPosition();
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    dotenv.testLoad(
      fileInput: 'TEST_URL=https://example.test/api/\n'
          'STAGING_URL=https://example.test/api/\n'
          'PROD_URL=https://example.test/api/',
    );
  });

  test('nearby request is public and maps stores in response order', () async {
    final requests = <http.Request>[];
    await http.runWithClient(() async {
      final stores = await ShopsService().fetchNearbyShops(
        latitude: 10.31,
        longitude: 123.89,
        radiusKm: 2,
        limit: 10,
      );
      expect(stores.map((store) => store['id']), [2, 1]);
      expect(stores.first, containsPair('shop_lat', '10.3200000'));
      expect(stores.first, containsPair('shop_long', '123.8900000'));
      expect(stores.first, containsPair('shop_rating', '4.50'));
      expect(stores.first, containsPair('distance_km', 1.112));
      expect(stores.first, containsPair('total_reviews', 12));
      expect(stores.first, containsPair('agrivet_id', null));
      expect(stores.first['shop_logo'],
          'https://example.test/storage/agrivets/cebu.png');
      expect(stores.first['shop_banner'],
          'https://example.test/storage/shops/cebu.png');
      expect(stores.last['shop_banner'], isNull);
    },
        () => MockClient((request) async {
              requests.add(request);
              return _nearbyResponse([
                {
                  ..._firstShop,
                  'logo_url': 'agrivets/cebu.png',
                  'banner_url': 'shops/cebu.png',
                },
                _secondShop,
              ]);
            }));

    final request = requests.single;
    expect(request.method, 'GET');
    expect(request.url.path, '/api/shops/nearby');
    expect(request.headers['accept'], 'application/json');
    expect(request.headers['authorization'], isNull);
    expect(request.url.queryParameters, {
      'lat': '10.31',
      'long': '123.89',
      'radius_km': '2.0',
      'limit': '10',
    });
  });

  test('nearby request checks inputs and exposes server validation', () async {
    var requestCount = 0;
    await http.runWithClient(() async {
      final shops = ShopsService();
      await expectLater(
        shops.fetchNearbyShops(
          latitude: double.nan,
          longitude: 181,
          radiusKm: 0,
          limit: 51,
        ),
        throwsA(isA<NearbyShopsValidationException>().having(
          (error) => error.errors.keys,
          'invalid parameters',
          unorderedEquals(['lat', 'long', 'radius_km', 'limit']),
        )),
      );
      expect(requestCount, 0);

      await expectLater(
        shops.fetchNearbyShops(latitude: 10.31, longitude: 123.89),
        throwsA(isA<NearbyShopsValidationException>().having(
          (error) => error.errors,
          'server errors',
          {
            'lat': ['Check latitude.']
          },
        )),
      );
      expect(requestCount, 1);
    },
        () => MockClient((request) async {
              requestCount++;
              expect(request.url.queryParameters,
                  {'lat': '10.31', 'long': '123.89'});
              return _jsonResponse(_validation, 422);
            }));
  });

  group('Nearby Stores', () {
    late _Location location;

    setUp(() {
      final original = GeolocatorPlatform.instance;
      location = _Location();
      GeolocatorPlatform.instance = location;
      addTearDown(() => GeolocatorPlatform.instance = original);
    });

    testWidgets('waits for coordinates, shows distance and opens the store',
        (tester) async {
      final fix = Completer<Position>();
      location.getPosition = () => fix.future;
      final paths = <String>[];

      await http.runWithClient(() async {
        await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ShopsProvider()),
            ChangeNotifierProvider(create: (_) => CategoryProvider()),
          ],
          child: const MaterialApp(home: NearbyStoresScreen()),
        ));
        await tester.pump();
        expect(location.permissionRequests, 1);
        expect(location.positionRequests, 1);
        expect(paths, isEmpty);

        fix.complete(_position(10.31));
        await tester.pumpAndSettle();
        expect(paths, ['/api/shops/nearby']);
        expect(find.text('1.112 km'), findsOneWidget);
        expect(tester.getTopLeft(find.text('Cebu Agrivet')).dy,
            lessThan(tester.getTopLeft(find.text('Another Store')).dy));

        await tester.tap(find.text('Cebu Agrivet'));
        await tester.pumpAndSettle();
        expect(tester.widget<ShopScreen>(find.byType(ShopScreen)).shopId, 2);
        expect(paths, contains('/api/shops/2'));
      },
          () => MockClient((request) async {
                final path = request.url.path;
                paths.add(path);
                if (path == '/api/shops/nearby') {
                  return _nearbyResponse([_firstShop, _secondShop]);
                }
                return _jsonResponse({
                  'success': true,
                  'data': path == '/api/shops/2' ? _firstShop : [],
                });
              }));
    });

    testWidgets('denied or disabled location can be retried', (tester) async {
      location.permissionResponse = LocationPermission.denied;
      location.enabled = false;
      final requests = <http.Request>[];

      await http.runWithClient(() async {
        await tester.pumpWidget(const MaterialApp(home: NearbyStoresScreen()));
        await tester.pumpAndSettle();
        expect(find.text('Allow location access to find nearby stores.'),
            findsOneWidget);
        expect(find.text('Search stores'), findsOneWidget);
        expect(location.positionRequests, 0);
        expect(requests, isEmpty);

        location.permissionResponse = LocationPermission.whileInUse;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(find.text('Turn on location services to find nearby stores.'),
            findsOneWidget);
        expect(location.positionRequests, 0);
        expect(requests, isEmpty);

        location.enabled = true;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(location.permissionRequests, 2);
        expect(requests, hasLength(1));
        expect(
            find.text('No stores deliver to your location.'), findsOneWidget);
      },
          () => MockClient((request) async {
                requests.add(request);
                return _nearbyResponse([]);
              }));
    });

    testWidgets('retries server and network failures with the same query',
        (tester) async {
      final urls = <Uri>[];
      await http.runWithClient(() async {
        await tester.pumpWidget(const MaterialApp(home: NearbyStoresScreen()));
        await tester.pumpAndSettle();

        for (var retry = 0; retry < 2; retry++) {
          expect(find.textContaining('Could not load nearby stores'),
              findsOneWidget);
          await tester.tap(find.text('Retry'));
          await tester.pumpAndSettle();
        }
        expect(urls, [urls.first, urls.first, urls.first]);
        expect(location.positionRequests, 1);
        expect(find.text('Cebu Agrivet'), findsOneWidget);
      },
          () => MockClient((request) async {
                urls.add(request.url);
                if (urls.length == 1) throw http.ClientException('offline');
                if (urls.length == 2) return http.Response('', 503);
                return _nearbyResponse([_firstShop]);
              }));
    });

    testWidgets('reacquires coordinates after validation fails',
        (tester) async {
      final latitudes = <String?>[];
      await http.runWithClient(() async {
        await tester.pumpWidget(const MaterialApp(home: NearbyStoresScreen()));
        await tester.pumpAndSettle();
        expect(find.text('Retry'), findsNothing);

        location.getPosition = () async => _position(10.32);
        await tester.tap(find.text('Update location'));
        await tester.pumpAndSettle();
        expect(latitudes, ['10.31', '10.32']);
        expect(location.positionRequests, 2);
        expect(find.text('Cebu Agrivet'), findsOneWidget);
      },
          () => MockClient((request) async {
                latitudes.add(request.url.queryParameters['lat']);
                return latitudes.length == 1
                    ? _jsonResponse(_validation, 422)
                    : _nearbyResponse([_firstShop]);
              }));
    });
  });
}
