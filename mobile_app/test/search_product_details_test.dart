import 'dart:async';
import 'dart:convert';

import 'package:agriconnect/provider/badge_provider.dart';
import 'package:agriconnect/provider/category_provider.dart';
import 'package:agriconnect/provider/items_provider.dart';
import 'package:agriconnect/screens/customer/gamefowlProdDetail.dart';
import 'package:agriconnect/screens/customer/productDetailScreen.dart';
import 'package:agriconnect/services/items_services.dart';
import 'package:agriconnect/widgets/selling_option_cards.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Details extends ItemsService {
  final requests = <Completer<Map<String, dynamic>>>[];
  @override
  Future<Map<String, dynamic>> fetchItemReviews(String itemId) {
    expect(itemId, '42');
    final response = Completer<Map<String, dynamic>>();
    requests.add(response);
    return response.future;
  }
}

class _Categories extends CategoryProvider {
  @override
  List<Map<String, dynamic>> get categories => [
        {'id': 1, 'name': 'Feeds'}
      ];
}

const _summary = {
  'id': 42,
  'item_name': 'Kelso Gamefowl Feed',
  'item_price': 850
};
const _details = {
  'id': 42,
  'item_name': 'Full Feed Details',
  'item_description': 'Full description',
  'item_price': '1000.10',
  'item_quantity': 4,
  'category': 1,
  'reviews': <dynamic>[]
};

Future<void> _show(
  WidgetTester tester,
  ItemsService service, {
  Widget screen = const ProductDetailScreen(
    productId: 42,
    productData: _summary,
    loadFullDetails: true,
  ),
}) async {
  tester.view.physicalSize = const Size(390, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MultiProvider(providers: [
    ChangeNotifierProvider<ItemsProvider>(
        create: (_) => ItemsProvider(itemsService: service)),
    ChangeNotifierProvider<CategoryProvider>(create: (_) => _Categories()),
    ChangeNotifierProvider<BadgeProvider>(create: (_) => BadgeProvider()),
  ], child: MaterialApp(home: screen)));
  await tester.pump();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('search summaries hydrate full fields before enabling purchases',
      (tester) async {
    final service = _Details();
    await _show(tester, service);
    expect(find.text('Kelso Gamefowl Feed'), findsOneWidget);
    expect(find.text('Loading product details...'), findsOneWidget);
    expect(find.text('Add to Crate'), findsNothing);
    expect(find.text('Gamefowl is available to view only'), findsNothing);
    service.requests.single.complete(Map.of(_details));
    await tester.pumpAndSettle();
    expect(find.text('Full Feed Details'), findsOneWidget);
    expect(find.text('Kelso Gamefowl Feed'), findsNothing);
    expect(find.text('₱1,000.10'), findsOneWidget);
    expect(find.text('Loading product details...'), findsNothing);
    expect(find.byType(SellingOptionCards), findsNothing);
    final add = find
        .ancestor(of: find.text('Add to Crate'), matching: find.byType(InkWell))
        .first;
    expect(tester.widget<InkWell>(add).onTap, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'detail failure preserves summary and retry enables purchases only after success',
      (tester) async {
    final service = _Details();
    await _show(tester, service);
    service.requests.first.completeError(Exception('offline'));
    await tester.pumpAndSettle();
    expect(find.text('Kelso Gamefowl Feed'), findsOneWidget);
    expect(find.text('Could not load product details'), findsOneWidget);
    expect(find.text('Add to Crate'), findsNothing);
    await tester.tap(find.text('Retry product details'));
    await tester.pump();
    expect(service.requests, hasLength(2));
    expect(find.text('Loading product details...'), findsOneWidget);
    service.requests.last.complete(Map.of(_details));
    await tester.pumpAndSettle();
    expect(find.text('Add to Crate'), findsOneWidget);
    expect(find.text('Retry product details'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('missing or wrong full details never enable purchase',
      (tester) async {
    final service = _Details();
    await _show(tester, service);
    service.requests.first.complete({});
    await tester.pumpAndSettle();
    expect(find.text('Retry product details'), findsOneWidget);
    await tester.tap(find.text('Retry product details'));
    await tester.pump();
    service.requests.last.complete({..._details, 'id': 99});
    await tester.pumpAndSettle();
    expect(find.text('Add to Crate'), findsNothing);
    expect(find.text('Retry product details'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'leaving before detail loading completes causes no notifications after disposal',
      (tester) async {
    final service = _Details();
    await _show(tester, service);
    await tester.pumpWidget(const SizedBox());
    service.requests.single.complete(Map.of(_details));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('reviews response displays priced and selectable option cards',
      (tester) async {
    dotenv.testLoad(
      fileInput: 'TEST_URL=https://example.test\n'
          'STAGING_URL=https://example.test\n'
          'PROD_URL=https://example.test',
    );
    addTearDown(dotenv.clean);
    final response = Completer<http.Response>();
    final client = MockClient((request) {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/items/42/reviews');
      return response.future;
    });
    addTearDown(client.close);
    await _show(
      tester,
      ItemsService(httpClient: client),
      screen: const ProductDetailScreen(
        productId: 42,
        productData: {
          'id': 42,
          'item_name': 'Selling Options Demo Chicken Feed',
          'item_price': 85,
        },
      ),
    );
    expect(find.byType(SellingOptionCards), findsNothing);

    response.complete(http.Response(
      jsonEncode({
        'success': true,
        'data': {
          ..._details,
          'requires_selling_option': true,
          'selling_options': [
            {
              'id': 1,
              'label': 'Demo 1 kg bag',
              'effective_price': 85,
              'list_price': 90,
              'available_quantity': 50,
            },
            {
              'id': 2,
              'label': 'Demo 5 kg bag',
              'effective_price': '390.00',
              'list_price': 400,
              'available_quantity': 10,
            },
            {
              'id': 3,
              'label': 'Demo 10 kg bag',
              'list_price': 700,
              'available_quantity': 0,
            },
          ],
        },
      }),
      200,
    ));
    await tester.pumpAndSettle();

    Finder card(String label) => find
        .ancestor(of: find.text(label), matching: find.byType(InkWell))
        .first;
    final add = card('Add to Crate');
    final small = card('Demo 1 kg bag');
    final large = card('Demo 5 kg bag');
    final soldOut = card('Demo 10 kg bag');
    expect(
        find.descendant(of: small, matching: find.text('₱85')), findsOneWidget);
    expect(find.descendant(of: large, matching: find.text('₱390')),
        findsOneWidget);
    expect(find.descendant(of: soldOut, matching: find.text('₱700')),
        findsOneWidget);
    expect(tester.widget<InkWell>(soldOut).onTap, isNull);
    expect(tester.widget<InkWell>(add).onTap, isNull);

    await tester.ensureVisible(large);
    await tester.tap(large);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<SellingOptionCards>(find.byType(SellingOptionCards))
            .selectedId,
        2);
    expect(find.text('₱390'), findsNWidgets(2));
    expect(tester.widget<InkWell>(add).onTap, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('gamefowl details display option cards for browsing',
      (tester) async {
    final service = _Details();
    await _show(
      tester,
      service,
      screen: const gamefowlProdDetail(productId: 42, productData: _summary),
    );
    service.requests.single.complete({
      ..._details,
      'selling_options': [
        {
          'id': 1,
          'label': 'Single bird',
          'effective_price': 1000,
          'available_quantity': 1
        },
      ],
    });
    await tester.pumpAndSettle();

    final cards = find.byType(SellingOptionCards);
    expect(find.descendant(of: cards, matching: find.text('Single bird')),
        findsOneWidget);
    expect(find.descendant(of: cards, matching: find.text('₱1,000')),
        findsOneWidget);
    expect(tester.widget<SellingOptionCards>(cards).onSelected, isNull);
    expect(tester.takeException(), isNull);
  });
}
