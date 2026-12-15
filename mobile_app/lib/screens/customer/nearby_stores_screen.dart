import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../services/shops_service.dart';
import 'shopScreen.dart';

class NearbyStoresScreen extends StatefulWidget {
  const NearbyStoresScreen({super.key});

  @override
  State<NearbyStoresScreen> createState() => _NearbyStoresScreenState();
}

class _NearbyStoresScreenState extends State<NearbyStoresScreen> {
  final _shopsService = ShopsService();
  List<Map<String, dynamic>>? _stores;
  Object? _error;
  Position? _position;

  @override
  void initState() {
    super.initState();
    _loadStores();
  }

  Future<Position?> _readLocation() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (!mounted) return null;
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.unableToDetermine) {
        permission = await Geolocator.requestPermission();
      }
      if (!mounted) return null;
      if (permission == LocationPermission.deniedForever) {
        throw const _LocationUnavailable(
          'Nearby Stores needs your location. Allow location access in '
          'your device settings, then retry.',
        );
      }
      if (permission == LocationPermission.denied) {
        throw const _LocationUnavailable(
          'Allow location access to find nearby stores.',
        );
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const _LocationUnavailable(
          'Turn on location services to find nearby stores.',
        );
      }
      if (!mounted) return null;
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          timeLimit: Duration(seconds: 15),
        ),
      );
    } on _LocationUnavailable {
      rethrow;
    } catch (_) {
      throw const _LocationUnavailable(
        'Nearby Stores needs your location. Your location is unavailable '
        'right now.',
      );
    }
  }

  Future<void> _loadStores() async {
    try {
      final position = _position ?? await _readLocation();
      if (!mounted || position == null) return;
      _position = position;
      final stores = await _shopsService.fetchNearbyShops(
        latitude: position.latitude,
        longitude: position.longitude,
      );
      if (mounted) setState(() => _stores = stores);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  void _retry({bool refreshLocation = false}) {
    if (_error == null) return;
    if (refreshLocation) _position = null;
    setState(() => _error = null);
    _loadStores();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nearby Stores')),
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    final error = _error;
    if (error is _LocationUnavailable) {
      return _buildMessage(error.message, retry: _retry);
    }
    if (error is NearbyShopsValidationException) {
      return _buildMessage(
        'Could not use this location to find nearby stores.',
        retryLabel: 'Update location',
        retry: () => _retry(refreshLocation: true),
      );
    }
    if (error != null) {
      return _buildMessage(
        'Could not load nearby stores. Check your connection and retry.',
        retry: _retry,
      );
    }

    final stores = _stores;
    if (stores == null) {
      return const Center(
        child: CircularProgressIndicator(
          semanticsLabel: 'Finding nearby stores',
        ),
      );
    }
    if (stores.isEmpty) {
      return _buildMessage('No stores deliver to your location.');
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: stores.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) => _buildStore(stores[index]),
    );
  }

  Widget _buildMessage(
    String message, {
    VoidCallback? retry,
    String retryLabel = 'Retry',
  }) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            if (retry != null)
              FilledButton(onPressed: retry, child: Text(retryLabel)),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Search stores'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStore(Map<String, dynamic> store) {
    final name = store['shop_name'] as String? ?? 'Store';
    final address = (store['shop_address'] as String?)?.trim();
    final imageUrl = (store['shop_logo'] ?? store['shop_banner']) as String?;
    final distance = store['distance_km'] as num?;
    const fallback = Icon(Icons.storefront_outlined);

    return ListTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox.square(
          dimension: 48,
          child: imageUrl == null
              ? fallback
              : Image.network(
                  imageUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => fallback,
                ),
        ),
      ),
      title: Text(name),
      subtitle: address != null && address.isNotEmpty ? Text(address) : null,
      trailing:
          distance == null ? null : Text('${distance.toStringAsFixed(3)} km'),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ShopScreen(shopId: store['id'], shopName: name),
        ),
      ),
    );
  }
}

class _LocationUnavailable implements Exception {
  const _LocationUnavailable(this.message);

  final String message;
}
