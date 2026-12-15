import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';

import '../../constants/constants.dart';
import '../../services/api_service.dart';
import '../../services/farms_service.dart';
import '../../services/featured_service.dart';
import '../../services/favorite_services.dart';
import '../../services/shops_service.dart';
import '../../provider/provider.dart';
import '../../utils/auth_guard.dart';
import '../../utils/customer_nav.dart';
import '../../utils/gamefowl_item.dart';
import '../../widgets/login_dialog.dart';
import '../../widgets/user_profile_avatar.dart';
import '../../widgets/search_suggestions.dart';
import '../../models/catalog_search.dart';
import 'farmGamefowlListingDetailScreen.dart';

import 'messagesScreen.dart';
import 'conversationScreen.dart';
import 'cartScreenV2.dart';
import '../common/profileScreen.dart';
import 'klasrumScreen.dart';
import 'nearby_stores_screen.dart';
import 'shopScreen.dart';
import 'shippingAddressScreen.dart';
import 'farmDetailsScreen.dart';
import 'gamefowlProdDetail.dart';
import 'productDetailScreen.dart';
import '../../utils/price_format.dart';

class CustomerDashboardScreen extends StatefulWidget {
  const CustomerDashboardScreen({
    super.key,
    this.farmsService,
    this.featuredService,
  });

  final FarmsService? farmsService;
  final FeaturedService? featuredService;

  @override
  State<CustomerDashboardScreen> createState() =>
      _CustomerDashboardScreenState();
}

class _CustomerDashboardScreenState extends State<CustomerDashboardScreen> {
  // Toggle to restore the category bar and its original header spacing.
  static const bool _showDashboardCategories = false;

  String? _userName;
  String? _profileImageUrl;
  bool _isGuest = true;

  bool _isLoadingKlasrum = true;

  final _shopsService = ShopsService();
  late final AddressProvider _addressProvider;
  List<Map<String, dynamic>> _nearbyStores = [];
  ({int? id, double? latitude, double? longitude})? _storeAddress;
  int _storeRequest = 0;
  bool _storeAddressReady = false;
  bool _isLoadingStores = true;
  Object? _storeError;

  late final FarmsService _farmsService;
  List<Map<String, dynamic>> _farms = [];
  bool _isLoadingFarms = true;
  String? _farmError;
  String? _openingFarmChatId;

  bool _isLoadingProducts = true;
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _onSaleProducts = [];
  bool _isLoadingOnSaleProducts = true;

  late final FeaturedService _featuredService;
  List<Map<String, dynamic>> _featuredProducts = [];
  bool _isLoadingFeaturedProducts = true;
  List<Map<String, dynamic>> _categories = [];

  final PageController _storesPageController =
      PageController(viewportFraction: 0.84, keepPage: false);

  final PageController _farmsPageController =
      PageController(viewportFraction: 0.84);

  int _currentStorePage = 0;
  int _currentFarmPage = 0;

  final TextEditingController _searchController = TextEditingController();

  final FocusNode _searchFocus = FocusNode();

  Timer? _debounceTimer;
  Timer? _saleCountdownTimer;

  bool _showSearchResults = false;
  late final ItemsProvider _searchItemsProvider;
  int _searchGeneration = 0;
  bool _committingSearch = false;
  String _draftSearchQuery = '';
  String _submittedSearchQuery = '';
  String _suggestionQuery = '';
  CatalogSearchResponse _suggestionApiResults = const CatalogSearchResponse();
  CatalogSearchResponse _submittedApiResults = const CatalogSearchResponse();
  bool _isLoadingSuggestions = false;
  String? _suggestionError;
  String? _submittedSearchError;

  String _selectedCategory = 'All';
  dynamic _selectedCategoryId;

  final GlobalKey _productsSectionKey = GlobalKey();

  // FAVORITES
  final FavoriteService _favoriteService = FavoriteService();

  final Set<String> _favoriteProductIds = <String>{};

  final Map<String, String> _favoriteRecordIds = <String, String>{};

  final Set<String> _favoriteCardKeys = <String>{};

  final Map<String, String> _favoriteCardProductIds = <String, String>{};

  @override
  void initState() {
    super.initState();
    _farmsService = widget.farmsService ?? FarmsService();
    _featuredService = widget.featuredService ?? FeaturedService();

    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Color(0xFF1A2A5D),
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.black,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );

    _searchItemsProvider = context.read<ItemsProvider>();
    _addressProvider = context.read<AddressProvider>();
    _addressProvider.addListener(_onStoreAddressChanged);
    ApiService.sessionChanges.addListener(_onStoreSessionChanged);
    _searchController.addListener(_onSearchChanged);
    _searchFocus.addListener(_onSearchFocusChanged);

    // Refresh countdown labels only for products with a timed sale.
    _saleCountdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && [..._products, ..._onSaleProducts, ..._featuredProducts]
              .any(_hasActiveTimedSale)) {
        setState(() {});
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initializeDashboard();
    });
  }

  Future<void> _initializeDashboard() async {
    if (!mounted) return;
    await Future.wait([
      _loadUserName(),
      _loadStoreAddress(),
      _loadFarms(),
      _loadKlasrumFeatured(),
      _loadProducts(),
      _loadOnSaleProducts(),
      _loadFeaturedProducts(),
      _loadCategories(),
      _loadFavoriteState(),
    ]);

    _applyInitialFavoriteCardStates();
  }

  Future<void> _loadUserName() async {
    try {
      final token = await ApiService.getToken();
      final name = await ApiService.getUserName();

      final isGuest = token == null || token.isEmpty;

      String? profileImageUrl;

      if (!isGuest) {
        profileImageUrl = await ApiService.getProfileImageUrl();
      }

      if (!mounted) return;

      setState(() {
        _userName = name;
        _isGuest = isGuest;
        _profileImageUrl = profileImageUrl;
      });

      if (!_isGuest) {
        await _fetchBadges();
        await _fetchMessageUnread();
      } else {
        _clearBadges();
      }
    } catch (e) {
      debugPrint(
        'Error loading user name: $e',
      );

      if (!mounted) return;

      try {
        final token = await ApiService.getToken();

        setState(() {
          _isGuest = token == null || token.isEmpty;

          if (_isGuest) {
            _profileImageUrl = null;
          }
        });
      } catch (_) {
        if (!mounted) return;

        setState(() {
          _isGuest = true;
          _profileImageUrl = null;
        });
      }
    }
  }

  Future<void> _refreshAfterLogin() async {
    await _loadUserName();
    await _loadFavoriteState();

    if (!_isGuest) {
      await _fetchBadges();
      await _fetchMessageUnread();
    }

    _applyInitialFavoriteCardStates();
  }

  Future<void> _fetchBadges() async {
    if (!mounted) return;

    await Provider.of<BadgeProvider>(
      context,
      listen: false,
    ).fetchBadges();
  }

  Future<void> _fetchMessageUnread() async {
    if (!mounted) return;

    final messages = Provider.of<MessageProvider>(
      context,
      listen: false,
    );

    await messages.fetchUnreadCount();
  }

  void _clearBadges() {
    if (!mounted) return;

    Provider.of<BadgeProvider>(
      context,
      listen: false,
    ).clear();

    Provider.of<MessageProvider>(
      context,
      listen: false,
    ).clear();
  }

  // FAVORITES
  Future<void> _loadFavoriteState() async {
    try {
      final token = await ApiService.getToken();

      if (token == null || token.isEmpty) {
        if (!mounted) return;

        setState(() {
          _favoriteProductIds.clear();
          _favoriteRecordIds.clear();
          _favoriteCardKeys.clear();
          _favoriteCardProductIds.clear();
        });

        return;
      }

      final userId = await ApiService.getUserId();

      if (userId == null || userId.isEmpty) {
        return;
      }

      final favorites = await _favoriteService.fetchFavoritesFromAPI(userId);

      final favoriteProductIds = <String>{};
      final favoriteRecordIds = <String, String>{};

      for (final favorite in favorites) {
        final itemId = favorite['item_id'];
        final favoriteId = favorite['id'];

        if (itemId != null) {
          final itemIdString = itemId.toString();

          favoriteProductIds.add(itemIdString);

          if (favoriteId != null) {
            favoriteRecordIds[itemIdString] = favoriteId.toString();
          }
        }
      }

      if (!mounted) return;

      setState(() {
        _favoriteProductIds
          ..clear()
          ..addAll(favoriteProductIds);

        _favoriteRecordIds
          ..clear()
          ..addAll(favoriteRecordIds);
      });
    } catch (e) {
      debugPrint(
        'Error loading favorites: $e',
      );
    }
  }

  bool _isProductFavorite(
    dynamic productId,
  ) {
    if (productId == null) {
      return false;
    }

    return _favoriteProductIds.contains(
      productId.toString(),
    );
  }

  String _getFavoriteCardKey(
    String section,
    int index,
  ) {
    return '$section:$index';
  }

  void _applyInitialFavoriteCardStates() {
    if (!mounted) return;

    final newFavoriteCardKeys = <String>{};
    final newFavoriteCardProductIds = <String, String>{};

    final alreadyAssignedProducts = <String>{};

    void registerSection(
      String section,
      List<Map<String, dynamic>> products,
    ) {
      for (int index = 0; index < products.length; index++) {
        final product = products[index];

        final productId = product['id'] ?? product['item_id'];

        if (productId == null) {
          continue;
        }

        final itemId = productId.toString();

        if (!_favoriteProductIds.contains(itemId)) {
          continue;
        }

        if (alreadyAssignedProducts.contains(itemId)) {
          continue;
        }

        final cardKey = _getFavoriteCardKey(
          section,
          index,
        );

        alreadyAssignedProducts.add(itemId);
        newFavoriteCardKeys.add(cardKey);
        newFavoriteCardProductIds[cardKey] = itemId;
      }
    }

    final filteredProducts = _getFilteredProducts();

    registerSection(
      'best_offers',
      _onSaleProducts.where(_hasActiveDiscount).take(6).toList(),
    );

    registerSection(
      'featured',
      filteredProducts.take(4).toList(),
    );

    registerSection(
      'products',
      filteredProducts.take(6).toList(),
    );

    final gamefowl = _products.where(_isGamefowlProduct).take(6).toList();

    registerSection(
      'gamefowl',
      gamefowl,
    );

    final buyAgain = filteredProducts
        .skip(
          filteredProducts.length > 6 ? 6 : 0,
        )
        .take(6)
        .toList();

    registerSection(
      'buy_again',
      buyAgain,
    );

    setState(() {
      _favoriteCardKeys
        ..clear()
        ..addAll(newFavoriteCardKeys);

      _favoriteCardProductIds
        ..clear()
        ..addAll(newFavoriteCardProductIds);
    });
  }

  Future<void> _toggleProductFavorite(
    Map<String, dynamic> product, {
    String? favoriteCardKey,
  }) async {
    if (_isGuest) {
      showLoginDialog(
        context,
        onLoginSuccess: () async {
          await _refreshAfterLogin();
        },
      );
      return;
    }

    final productId = product['id'] ?? product['item_id'];

    if (productId == null) {
      return;
    }

    final itemId = productId.toString();

    final isCardFavorite = favoriteCardKey != null
        ? _favoriteCardKeys.contains(
            favoriteCardKey,
          )
        : _favoriteProductIds.contains(
            itemId,
          );

    if (isCardFavorite) {
      if (favoriteCardKey != null) {
        setState(() {
          _favoriteCardKeys.remove(
            favoriteCardKey,
          );

          _favoriteCardProductIds.remove(
            favoriteCardKey,
          );
        });
      }

      final anotherCardUsesProduct = _favoriteCardProductIds.entries.any(
        (entry) => entry.value == itemId && entry.key != favoriteCardKey,
      );

      if (anotherCardUsesProduct) {
        return;
      }

      final favoriteRecordId = _favoriteRecordIds[itemId];

      if (favoriteRecordId == null) {
        await _loadFavoriteState();
        return;
      }

      try {
        final result = await _favoriteService.removeFromFavorites(
          favoriteRecordId,
        );

        if (!mounted) return;

        if (result['success'] == true) {
          setState(() {
            _favoriteProductIds.remove(itemId);
            _favoriteRecordIds.remove(itemId);
          });

          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('Removed from favorites'),
                duration: Duration(seconds: 2),
              ),
            );
        } else {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(
                  result['message'] ?? 'Failed to remove from favorites',
                ),
                duration: const Duration(seconds: 2),
              ),
            );
        }
      } catch (e) {
        if (!mounted) return;

        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                'Error removing favorite: $e',
              ),
              duration: const Duration(seconds: 2),
            ),
          );
      }

      return;
    }

    if (favoriteCardKey != null) {
      setState(() {
        _favoriteCardKeys.add(
          favoriteCardKey,
        );

        _favoriteCardProductIds[favoriteCardKey] = itemId;
      });
    }

    if (_favoriteProductIds.contains(itemId)) {
      return;
    }

    try {
      final userId = await ApiService.getUserId();

      if (userId == null || userId.isEmpty) {
        if (!mounted) return;

        if (favoriteCardKey != null) {
          setState(() {
            _favoriteCardKeys.remove(
              favoriteCardKey,
            );

            _favoriteCardProductIds.remove(
              favoriteCardKey,
            );
          });
        }

        showLoginDialog(
          context,
          onLoginSuccess: () async {
            await _refreshAfterLogin();
          },
        );

        return;
      }

      final result = await _favoriteService.addToFavorites(
        userId: userId,
        itemId: itemId,
      );

      if (!mounted) return;

      if (result['success'] == true) {
        setState(() {
          _favoriteProductIds.add(itemId);
        });

        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Added to favorites'),
              duration: Duration(seconds: 2),
            ),
          );
      } else {
        if (favoriteCardKey != null) {
          setState(() {
            _favoriteCardKeys.remove(
              favoriteCardKey,
            );

            _favoriteCardProductIds.remove(
              favoriteCardKey,
            );
          });
        }

        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                result['message'] ?? 'Failed to add to favorites',
              ),
              duration: const Duration(seconds: 2),
            ),
          );
      }
    } catch (e) {
      if (!mounted) return;

      if (favoriteCardKey != null) {
        setState(() {
          _favoriteCardKeys.remove(
            favoriteCardKey,
          );

          _favoriteCardProductIds.remove(
            favoriteCardKey,
          );
        });
      }

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Error adding favorite: $e',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
    }
  }

  Future<void> _loadKlasrumFeatured() async {
    if (!mounted) return;

    setState(() {
      _isLoadingKlasrum = true;
    });

    try {
      final provider = Provider.of<KlasrumProvider>(
        context,
        listen: false,
      );

      await provider.fetchFeatured();
    } catch (e) {
      debugPrint(
        'Error loading Klasrum: $e',
      );
    }

    if (!mounted) return;

    setState(() {
      _isLoadingKlasrum = false;
    });
  }

  void _onStoreSessionChanged() {
    ++_storeRequest;
    _storeAddressReady = false;
    setState(() {
      _storeAddress = null;
      _nearbyStores = [];
      _currentStorePage = 0;
      _storeError = null;
      _isLoadingStores = !ApiService.sessionChanging;
    });
    if (ApiService.sessionChanging) {
      _addressProvider.clearCache();
    } else {
      unawaited(_loadStoreAddress());
    }
  }

  Future<void> _loadStoreAddress() async {
    if (ApiService.sessionChanging) {
      setState(() => _isLoadingStores = false);
      return;
    }
    final revision = ApiService.sessionRevision;
    bool isCurrent() => mounted && revision == ApiService.sessionRevision;
    final token = await ApiService.getToken();
    if (!isCurrent()) return;
    if (token == null || token.isEmpty) {
      setState(() => _isLoadingStores = false);
      return;
    }
    await _addressProvider.fetchAddresses();
    if (!isCurrent()) return;
    _storeAddressReady = true;
    await _loadNearbyStores();
  }

  ({int? id, double? latitude, double? longitude})? get _selectedStoreAddress {
    final address = _addressProvider.selectedAddress;
    if (address == null) return null;
    final latitude = address.latitude;
    final longitude = address.longitude;
    return (
      id: address.id,
      latitude: latitude != null && latitude >= -90 && latitude <= 90
          ? latitude
          : null,
      longitude: longitude != null && longitude >= -180 && longitude <= 180
          ? longitude
          : null,
    );
  }

  bool get _hasStoreCoordinates =>
      _storeAddress?.latitude != null && _storeAddress?.longitude != null;

  void _onStoreAddressChanged() {
    if (_storeAddressReady && _storeAddress != _selectedStoreAddress) {
      unawaited(_loadNearbyStores());
    }
  }

  Future<void> _loadNearbyStores() async {
    if (!_storeAddressReady) return;
    final request = ++_storeRequest;
    final address = _selectedStoreAddress;
    final latitude = address?.latitude;
    final longitude = address?.longitude;
    final hasCoordinates = latitude != null && longitude != null;
    setState(() {
      _storeAddress = address;
      _nearbyStores = [];
      _currentStorePage = 0;
      _storeError = null;
      _isLoadingStores = hasCoordinates;
    });
    if (_storesPageController.hasClients) _storesPageController.jumpToPage(0);
    if (!hasCoordinates) return;

    try {
      final stores = await _shopsService.fetchNearbyShops(
        latitude: latitude,
        longitude: longitude,
        radiusKm: AppConfig.nearbyAgrivetRadiusKm,
      );
      if (!mounted || _storeRequest != request) return;
      setState(() {
        _nearbyStores = stores;
        _isLoadingStores = false;
      });
    } catch (error) {
      if (!mounted || _storeRequest != request) return;
      setState(() {
        _isLoadingStores = false;
        _storeError = error;
      });
    }
  }

  Future<void> _openNearbyStores() async {
    final searchStores = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const NearbyStoresScreen()),
    );
    if (mounted && searchStores == true) _searchFocus.requestFocus();
  }

  Future<void> _chooseStoreAddress() async {
    if (_isGuest) {
      await showLoginDialog(context, onLoginSuccess: _refreshAfterLogin);
      return;
    }
    final revision = ApiService.sessionRevision;
    final result = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (_) => const ShippingAddressScreen(isSelectionMode: true),
      ),
    );
    if (!mounted || revision != ApiService.sessionRevision || result == null) {
      return;
    }
    final id = result['id'];
    if (id is! int) return;
    final address = _addressProvider.getAddressById(id);
    if (address != null) _addressProvider.selectAddress(address);
  }

  Future<void> _loadFarms() async {
    if (!mounted) return;

    setState(() {
      _isLoadingFarms = true;
      _farmError = null;
    });

    try {
      final farms = await _farmsService.fetchFarms();
      if (!mounted) return;

      final resetPage = _currentFarmPage >= farms.length;
      setState(() {
        _farms = farms;
        _isLoadingFarms = false;
        if (resetPage) _currentFarmPage = 0;
      });
      if (resetPage && _farmsPageController.hasClients) {
        _farmsPageController.jumpToPage(0);
      }
    } catch (e) {
      debugPrint('Error loading farms: $e');
      if (!mounted) return;
      setState(() {
        _isLoadingFarms = false;
        _farmError = e.toString();
      });
    }
  }

  Future<void> _loadProducts({
    bool useCache = true,
  }) async {
    if (!mounted) return;

    setState(() {
      _isLoadingProducts = true;
    });

    try {
      final itemsProvider = Provider.of<ItemsProvider>(
        context,
        listen: false,
      );

      await itemsProvider.fetchItems(
        useCache: useCache,
      );

      if (!mounted) return;

      final loadedItems = List<Map<String, dynamic>>.from(
        itemsProvider.items,
      );

      setState(() {
        _products = loadedItems;
        _isLoadingProducts = false;
      });
    } catch (e) {
      debugPrint(
        'Error loading products: $e',
      );

      if (!mounted) return;

      setState(() {
        _products = [];
        _isLoadingProducts = false;
      });
    }
  }

  Future<void> _loadOnSaleProducts() async {
    if (!mounted) return;
    setState(() => _isLoadingOnSaleProducts = true);
    try {
      final provider = context.read<ItemsProvider>();
      await provider.fetchItemsOnSale();
      if (!mounted) return;
      setState(() {
        _onSaleProducts = List<Map<String, dynamic>>.from(provider.onSaleItems);
        _isLoadingOnSaleProducts = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoadingOnSaleProducts = false);
      debugPrint('Error loading on-sale products: $e');
    }
  }

  Future<void> _loadFeaturedProducts() async {
    if (!mounted) return;
    setState(() => _isLoadingFeaturedProducts = true);
    try {
      final products = await _featuredService.fetchFeaturedProducts();
      if (!mounted) return;
      setState(() {
        _featuredProducts = products;
        _isLoadingFeaturedProducts = false;
      });
    } catch (e) {
      debugPrint('Error loading featured products: $e');
      if (!mounted) return;
      setState(() {
        _featuredProducts = [];
        _isLoadingFeaturedProducts = false;
      });
    }
  }

  Future<void> _loadCategories() async {
    final provider = context.read<CategoryProvider>();
    await provider.fetchCategories();
    if (!mounted) return;
    setState(() {
      _categories = provider.categories
          .where((category) => !isGamefowlItem({
                'category_name': category['name'],
              }))
          .toList();
    });
  }

  void _onSearchChanged() {
    final query = _searchController.text.trim();
    if (query == _draftSearchQuery) return;
    _draftSearchQuery = query;
    _debounceTimer?.cancel();
    ++_searchGeneration;
    _committingSearch = false;
    _searchItemsProvider.clearSearch();
    setState(() {
      _suggestionQuery = '';
      _suggestionApiResults = const CatalogSearchResponse();
      _suggestionError = null;
      _isLoadingSuggestions = query.length >= 2;
      if (query.isEmpty) {
        _showSearchResults = false;
        _submittedSearchQuery = '';
        _submittedApiResults = const CatalogSearchResponse();
        _submittedSearchError = null;
      }
    });
    if (query.length < 2) return;
    _debounceTimer = Timer(const Duration(milliseconds: 500), () {
      if (_searchFocus.hasFocus) _performSearch(query);
    });
  }

  void _onSearchFocusChanged() {
    if (_searchFocus.hasFocus && _searchController.text.trim().length >= 2) {
      final query = _searchController.text.trim();
      if (_suggestionQuery != query) {
        _debounceTimer?.cancel();
        setState(() => _isLoadingSuggestions = true);
        _debounceTimer = Timer(const Duration(milliseconds: 500), () {
          _performSearch(query);
        });
      }
    }
  }

  void _dismissSuggestionSearch() {
    if (_committingSearch) return;
    _debounceTimer?.cancel();
    ++_searchGeneration;
    _searchItemsProvider.clearSearch();
    if (mounted) {
      setState(() {
        _isLoadingSuggestions = false;
        _suggestionQuery = '';
        _suggestionApiResults = const CatalogSearchResponse();
        _suggestionError = null;
      });
    }
  }

  Future<void> _performSearch(String query, {bool submit = false}) async {
    if (!mounted) return;
    final generation = ++_searchGeneration;
    final categoryId = _selectedCategoryId;
    // Even category-like queries may match product names outside the loaded catalog.
    final results = await _searchItemsProvider.searchCatalog(query);
    final error = _searchItemsProvider.searchError == null
        ? null
        : 'Could not load online suggestions. Showing local matches.';
    if (!mounted ||
        generation != _searchGeneration ||
        categoryId != _selectedCategoryId) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
      setState(() {
        _isLoadingSuggestions = false;
        if (submit) _committingSearch = false;
      });
      return;
    }
    setState(() {
      _suggestionQuery = query;
      _suggestionApiResults = results;
      _suggestionError = error;
      _isLoadingSuggestions = false;
      if (submit) {
        _submittedApiResults = results;
        _submittedSearchError = error;
        _committingSearch = false;
      }
    });
  }

  void _submitSearch(String value) {
    final query = value.trim();
    _debounceTimer?.cancel();
    if (query.length < 2) {
      _clearSearch();
      _searchFocus.unfocus();
      return;
    }
    final ready = _suggestionQuery == query && !_isLoadingSuggestions;
    _committingSearch = true;
    setState(() {
      _submittedSearchQuery = query;
      _submittedApiResults =
          ready ? _suggestionApiResults : const CatalogSearchResponse();
      _submittedSearchError = ready ? _suggestionError : null;
      _showSearchResults = true;
    });
    _searchFocus.unfocus();
    // Commit a separate snapshot; later draft searches never replace this list.
    _performSearch(query, submit: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final targetContext = _productsSectionKey.currentContext;
      if (targetContext == null) return;
      Scrollable.ensureVisible(targetContext,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeInOut,
          alignment: 0.05);
    });
  }

  void _clearSearch() {
    _searchController.clear();
    _debounceTimer?.cancel();
    ++_searchGeneration;
    _committingSearch = false;
    _searchItemsProvider.clearSearch();
    if (!mounted) return;
    setState(() {
      _showSearchResults = false;
      _submittedSearchQuery = '';
      _submittedApiResults = const CatalogSearchResponse();
      _suggestionQuery = '';
      _suggestionApiResults = const CatalogSearchResponse();
      _isLoadingSuggestions = false;
      _suggestionError = null;
      _submittedSearchError = null;
    });
  }

  void _openSearchResult(SearchSuggestion suggestion) {
    _searchFocus.unfocus();
    final data = suggestion.data;
    final Widget screen;
    switch (suggestion.type) {
      case SearchResultType.product:
        final id = data['item_id'] ?? data['id'];
        if (id == null) return;
        screen = ProductDetailScreen(
            productId: id, productData: data, loadFullDetails: true);
      case SearchResultType.shop:
        screen = ShopScreen(
            shopId: data['shop_id'] ?? data['id'], shopName: suggestion.title);
      case SearchResultType.farm:
        screen = FarmDetailsScreen(
            farmId: data['farm_id'] ?? data['id'],
            farmName: suggestion.title,
            farmsService: _farmsService);
      case SearchResultType.gamefowl:
        screen = FarmGamefowlListingDetailScreen(
            listingId: data['listing_id'] ?? data['id'],
            farmsService: _farmsService);
    }
    Navigator.push(context, _createFadeRoute(screen));
  }

  void _onAuthenticatedTap(
    VoidCallback action,
  ) {
    if (!requireAuthOrShowLogin(
      context,
      isGuest: _isGuest,
    )) {
      return;
    }

    action();
  }

  PageRoute _createFadeRoute(
    Widget page,
  ) {
    return PageRouteBuilder(
      pageBuilder: (
        context,
        animation,
        secondaryAnimation,
      ) =>
          page,
      transitionsBuilder: (
        context,
        animation,
        secondaryAnimation,
        child,
      ) {
        return FadeTransition(
          opacity: animation,
          child: child,
        );
      },
      transitionDuration: const Duration(milliseconds: 160),
      reverseTransitionDuration: const Duration(milliseconds: 160),
    );
  }

  void _navigateToCart() {
    if (_isGuest) {
      showLoginDialog(
        context,
        onLoginSuccess: _refreshAfterLogin,
      );
      return;
    }

    Navigator.push(
      context,
      _createFadeRoute(
        CartScreenV2(),
      ),
    ).then((_) {
      if (!mounted) return;
      _fetchBadges();
    });
  }

  void _openProfile() {
    _onAuthenticatedTap(() {
      Navigator.push(
        context,
        _createFadeRoute(
          const ProfileScreen(),
        ),
      ).then((_) {
        if (!mounted) return;
        _loadUserName();
      });
    });
  }

  Future<void> _onRefresh() async {
    await Future.wait([
      _loadUserName(),
      if (_storeAddressReady) _loadNearbyStores(),
      _loadFarms(),
      _loadKlasrumFeatured(),
      _loadProducts(
        useCache: false,
      ),
      _loadOnSaleProducts(),
      _loadFeaturedProducts(),
      _loadCategories(),
      _loadFavoriteState(),
    ]);

    _applyInitialFavoriteCardStates();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Color(0xFF27489A),
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.black,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        backgroundColor: const Color(0xFFF7F7F7),
        body: Column(
          children: [
            _buildFixedHeader(),
            Expanded(
              child: Stack(
                children: [
                  RefreshIndicator(
                    color: AppColors.brandPrimary,
                    onRefresh: _onRefresh,
                    child: CustomScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        SliverPersistentHeader(
                          pinned: true,
                          delegate: _RoosterCoverHeaderDelegate(
                            searchWidget: _buildSearchBar(),
                            categoriesWidget: _buildCategoryButtons(),
                            cover: _buildRoosterCover(),
                            maxHeight: _showDashboardCategories ? 324 : 280,
                            minHeight: _showDashboardCategories ? 112 : 68,
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.only(
                              top: 18,
                            ),
                            child: _buildHomeSections(),
                          ),
                        ),
                        const SliverToBoxAdapter(
                          child: SizedBox(
                            height: 120,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: _buildBottomNavigationBar(),
        ),
      ),
    );
  }

  Widget _buildFixedHeader() {
    final topPadding = MediaQuery.of(context).padding.top;

    return Container(
      height: 76 + topPadding,
      padding: EdgeInsets.only(
        top: topPadding,
        left: 16,
        right: 16,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF1A2A5D),
            Color(0xFF203A78),
            Color(0xFF294A91),
          ],
          stops: [
            0.0,
            0.55,
            1.0,
          ],
        ),
      ),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.only(
            bottom: 10,
          ),
          child: _buildUserHeader(),
        ),
      ),
    );
  }

  Widget _buildUserHeader() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        GestureDetector(
          onTap: _openProfile,
          child: UserProfileAvatar(
            size: 42,
            imageUrl: _isGuest ? null : _profileImageUrl,
            backgroundColor: Colors.white,
            iconColor: Colors.grey.shade600,
            iconSize: 23,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Kumusta!',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                ),
              ),
              Text(
                _isGuest ? 'Guest' : (_userName ?? 'Customer'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        Consumer<BadgeProvider>(
          builder: (
            context,
            badges,
            child,
          ) {
            return _buildHeaderAction(
              iconWidget: SvgPicture.asset(
                'assets/icons/Crate.svg',
                width: 25,
                height: 25,
                colorFilter: const ColorFilter.mode(
                  Colors.white,
                  BlendMode.srcIn,
                ),
              ),
              badgeCount: _isGuest
                  ? null
                  : BadgeProvider.formatBadgeCount(
                      badges.cartCount,
                    ),
              onTap: _navigateToCart,
            );
          },
        ),
        const SizedBox(width: 14),
        Consumer<MessageProvider>(
          builder: (
            context,
            messages,
            child,
          ) {
            return _buildHeaderAction(
              iconWidget: SvgPicture.asset(
                'assets/icons/chat.svg',
                width: 25,
                height: 25,
                colorFilter: const ColorFilter.mode(
                  Colors.white,
                  BlendMode.srcIn,
                ),
              ),
              badgeCount: _isGuest
                  ? null
                  : BadgeProvider.formatBadgeCount(
                      messages.unreadCount,
                    ),
              onTap: () {
                _onAuthenticatedTap(
                  () {
                    Navigator.push(
                      context,
                      _createFadeRoute(
                        const MessagesScreen(),
                      ),
                    ).then((_) {
                      if (!mounted || _isGuest) {
                        return;
                      }
                      Provider.of<MessageProvider>(
                        context,
                        listen: false,
                      ).fetchUnreadCount();
                    });
                  },
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _buildHeaderAction({
    required Widget iconWidget,
    required VoidCallback onTap,
    String? badgeCount,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          SizedBox(
            width: 30,
            height: 30,
            child: Center(
              child: iconWidget,
            ),
          ),
          if (badgeCount != null)
            Positioned(
              right: -6,
              top: -7,
              child: Container(
                constraints: const BoxConstraints(
                  minWidth: 15,
                  minHeight: 15,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 3,
                  vertical: 1,
                ),
                decoration: BoxDecoration(
                  color: Colors.red,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Colors.white,
                    width: 1,
                  ),
                ),
                child: Text(
                  badgeCount,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 8,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRoosterCover() {
    return ClipRRect(
      borderRadius: const BorderRadius.only(
        bottomLeft: Radius.circular(28),
        bottomRight: Radius.circular(28),
      ),
      child: SizedBox(
        height: 280,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              'assets/images/cover.png',
              fit: BoxFit.cover,
              alignment: Alignment.center,
              errorBuilder: (
                context,
                error,
                stackTrace,
              ) {
                return Container(
                  color: const Color(0xFF3155B7),
                  child: const Center(
                    child: Icon(
                      Icons.image_outlined,
                      color: Colors.white,
                      size: 40,
                    ),
                  ),
                );
              },
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.transparent,
                      Colors.black.withOpacity(0.15),
                      Colors.black.withOpacity(0.65),
                    ],
                    stops: const [
                      0.0,
                      0.40,
                      0.72,
                      1.0,
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStickySearchAndCategories() {
    return Material(
      color: Colors.transparent,
      child: Container(
        color: const Color(0xFFF7F7F7),
        padding: const EdgeInsets.only(
          top: 6,
          bottom: 8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 32,
              ),
              child: _buildSearchBar(),
            ),
            if (_showDashboardCategories) const SizedBox(height: 8),
            _buildCategoryButtons(),
          ],
        ),
      ),
    );
  }

  Widget _buildStickySearchOnly() {
    return _buildStickySearchAndCategories();
  }

  Widget _buildSearchBar() {
    final query = _searchController.text.trim();
    final results = _suggestionQuery == query
        ? _suggestionApiResults
        : const CatalogSearchResponse();
    final suggestions = _matchProducts(query, remoteResults: results.itemData);
    return SearchSuggestions(
      controller: _searchController,
      focusNode: _searchFocus,
      minimumLength: 2,
      isLoading: _isLoadingSuggestions || _isLoadingDisplayedProducts,
      error: _suggestionError,
      grouped: true,
      emptyText: 'No matches found',
      suggestions: [
        ...suggestions
            .where((item) => item['id'] != null || item['item_id'] != null)
            .map(SearchSuggestion.fromItem),
        ...results.shops.map(SearchSuggestion.fromHit),
        ...results.farms.map(SearchSuggestion.fromHit),
        ...results.gamefowl.map(SearchSuggestion.fromHit),
      ],
      onDismissed: _dismissSuggestionSearch,
      onSelected: _openSearchResult,
      child: Container(
        height: 40,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.10),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: TextField(
          controller: _searchController,
          focusNode: _searchFocus,
          textInputAction: TextInputAction.search,
          onSubmitted: _submitSearch,
          textAlignVertical: TextAlignVertical.center,
          style: const TextStyle(
            fontSize: 11,
            color: Colors.black87,
          ),
          decoration: InputDecoration(
            border: InputBorder.none,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              vertical: 0,
            ),
            hintText: 'Search items or store...',
            hintStyle: TextStyle(
              color: Colors.grey.shade500,
              fontSize: 10,
            ),
            prefixIcon: Icon(
              Icons.search,
              size: 17,
              color: Colors.grey.shade500,
            ),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 40,
              minHeight: 40,
            ),
            suffixIcon: _searchController.text.isNotEmpty
                ? IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 35,
                      minHeight: 35,
                    ),
                    icon: Icon(
                      Icons.close,
                      size: 15,
                      color: Colors.grey.shade500,
                    ),
                    onPressed: _clearSearch,
                  )
                : null,
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryButtons() {
    final categories = <Map<String, dynamic>>[
      {'id': null, 'name': 'All'},
      ..._categories,
    ];

    return Visibility(
      visible: _showDashboardCategories,
      maintainState: true,
      child: SizedBox(
        height: 40,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(
            horizontal: 12,
          ),
          physics: const BouncingScrollPhysics(),
          itemCount: categories.length,
          separatorBuilder: (
            context,
            index,
          ) =>
              const SizedBox(width: 7),
          itemBuilder: (
            context,
            index,
          ) {
            final category = categories[index];
            final categoryName = category['name']?.toString() ?? 'Category';

            final isSelected =
                _selectedCategoryId?.toString() == category['id']?.toString();

            return GestureDetector(
              onTap: () => _selectCategory(category),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                ),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFF3155B7)
                      : const Color(0xFFFFF6D8),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: isSelected
                        ? const Color(0xFF3155B7)
                        : const Color(0xFFEAD37A),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(isSelected ? 0.10 : 0.03),
                      blurRadius: isSelected ? 4 : 2,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
                child: Text(
                  categoryName,
                  style: TextStyle(
                    color: isSelected ? Colors.white : const Color(0xFF214766),
                    fontSize: 12,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _selectCategory(Map<String, dynamic> category) async {
    if (!mounted) return;

    final id = category['id'];
    _committingSearch = false;
    _dismissSuggestionSearch();
    setState(() {
      _submittedApiResults = const CatalogSearchResponse();
      _submittedSearchError = null;
      _selectedCategoryId = id;
      _selectedCategory = category['name']?.toString() ?? 'All';
    });

    final itemsProvider = context.read<ItemsProvider>();
    if (id == null) {
      itemsProvider.clearCategorySelection();
    } else {
      await itemsProvider.fetchItemsByCategory(id);
      if (!mounted || _selectedCategoryId?.toString() != id.toString()) {
        return;
      }
      setState(() {});
    }

    WidgetsBinding.instance.addPostFrameCallback(
      (_) {
        if (!mounted) return;

        final targetContext = _productsSectionKey.currentContext;

        if (targetContext == null) {
          return;
        }

        Scrollable.ensureVisible(
          targetContext,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeInOut,
          alignment: 0.05,
        );
      },
    );
  }

  Widget _buildHomeSections() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildKlasrumSection(),
        const SizedBox(height: 22),
        _buildStoresSection(),
        const SizedBox(height: 22),
        _buildLocalFarmsSection(),
        const SizedBox(height: 22),
        _buildBestOffersSection(),
        const SizedBox(height: 14),
        _buildFeaturedProductsSection(),
        const SizedBox(height: 14),
        Container(
          key: _productsSectionKey,
          child: _buildProductsSection(),
        ),
        const SizedBox(height: 14),
        _buildAvailableGamefowlSection(),
        const SizedBox(height: 14),
        _buildBuyAgainSection(),
      ],
    );
  }

  Widget _buildKlasrumSection() {
    return Consumer<KlasrumProvider>(
      builder: (
        context,
        provider,
        child,
      ) {
        final featured = provider.featuredContent;

        final title = featured?['title']?.toString().trim();

        final description = featured?['description']?.toString().trim();

        final coverUrl = _getImageUrl(
          featured,
          [
            'cover_url',
            'cover_photo',
            'cover_image',
            'banner_url',
            'image_url',
            'image',
          ],
        );

        final displayTitle = title != null && title.isNotEmpty
            ? title
            : 'Your First Gamefowl: A Complete Beginner\'s Guide';

        final displayDescription = description != null && description.isNotEmpty
            ? description
            : 'Everything you need before raising your first rooster — housing, feeding, and health checks.';

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildSectionTitle(
              title: 'Learn with Klasmeyt',
              iconPath: 'assets/icons/klasrum-icon.svg',
              iconColor: const Color(0xFF334FA1),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
              ),
              child: _buildKlasrumCard(
                title: displayTitle,
                description: displayDescription,
                coverUrl: coverUrl,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildKlasrumCard({
    required String title,
    required String description,
    String? coverUrl,
  }) {
    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          _createFadeRoute(
            const KlasrumScreen(),
          ),
        );
      },
      child: Container(
        height: 172,
        width: double.infinity,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(17),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.16),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(17),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildNetworkOrAssetImage(
                coverUrl,
                fallback: 'assets/images/manok.png',
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withOpacity(0.12),
                        Colors.black.withOpacity(0.82),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 14,
                right: 95,
                bottom: 92,
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    height: 1.05,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Positioned(
                left: 14,
                right: 85,
                bottom: 55,
                child: Text(
                  description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.90),
                    fontSize: 8.5,
                    height: 1.1,
                  ),
                ),
              ),
              Positioned(
                left: 10,
                bottom: 8,
                child: Container(
                  height: 31,
                  padding: const EdgeInsets.only(
                    left: 11,
                    right: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFC107),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Learn More',
                        style: TextStyle(
                          color: Color(0xFF684F00),
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        width: 23,
                        height: 23,
                        decoration: const BoxDecoration(
                          color: Color(0xFFFFB900),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.chevron_right,
                          size: 17,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle({
    required String title,
    required String iconPath,
    required Color iconColor,
    Widget? action,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
      ),
      child: Row(
        children: [
          SvgPicture.asset(
            iconPath,
            width: 19,
            height: 19,
            fit: BoxFit.contain,
            colorFilter: ColorFilter.mode(
              iconColor,
              BlendMode.srcIn,
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: Color(0xFF242424),
              ),
            ),
          ),
          if (action != null) action,
        ],
      ),
    );
  }

  Widget _buildStoresSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle(
          title: 'Stores Near You',
          iconPath: 'assets/icons/near-stores.svg',
          iconColor: const Color(0xFF4D9D45),
          action: TextButton(
            onPressed: _openNearbyStores,
            child: const Text('Use my location'),
          ),
        ),
        const SizedBox(height: 10),
        if (_isLoadingStores)
          _buildStoreLoading()
        else if (!_hasStoreCoordinates)
          _buildStoreState(
            'Select or pin a delivery address to find nearby stores.',
            actionLabel: 'Select delivery address',
            onPressed: _chooseStoreAddress,
          )
        else if (_storeError is NearbyShopsValidationException)
          _buildStoreState('Check your delivery address to find nearby stores.')
        else if (_storeError != null)
          _buildStoreState(
            'Could not load nearby stores.',
            actionLabel: 'Retry',
            onPressed: _loadNearbyStores,
          )
        else if (_nearbyStores.isEmpty)
          _buildStoreState('No stores found near this delivery address.')
        else
          Column(
            children: [
              _buildStoreCarousel(
                controller: _storesPageController,
                onPageChanged: (index) {
                  if (!mounted) {
                    return;
                  }

                  setState(() {
                    _currentStorePage = index;
                  });
                },
              ),
              const SizedBox(height: 8),
              _buildCarouselIndicator(
                currentIndex: _currentStorePage,
              ),
            ],
          ),
      ],
    );
  }

  // ============================================================
  // LOCAL FARMS
  // ============================================================

  Widget _buildLocalFarmsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle(
          title: 'Partner Gamefarms',
          iconPath: 'assets/icons/near-stores.svg',
          iconColor: const Color(0xFF4D9D45),
        ),
        const SizedBox(height: 10),
        if (_isLoadingFarms && _farms.isEmpty)
          _buildStoreLoading()
        else if (_farms.isEmpty)
          _buildFarmEmptyState()
        else
          Column(
            children: [
              SizedBox(
                height: 184,
                child: PageView.builder(
                  controller: _farmsPageController,
                  padEnds: false,
                  itemCount: _farms.length,
                  onPageChanged: (index) {
                    if (!mounted) return;
                    setState(() => _currentFarmPage = index);
                  },
                  itemBuilder: (context, index) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: _buildFarmCard(_farms[index]),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              _buildLocalFarmCarouselIndicator(
                currentIndex: _currentFarmPage,
                itemCount: _farms.length,
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildFarmEmptyState() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        height: 140,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          _farmError == null ? 'No farms available' : 'Failed to load farms',
          style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
        ),
      ),
    );
  }

  Widget _buildFarmCard(Map<String, dynamic> farm) {
    final farmId = farm['id'];
    final name = farm['name']?.toString().trim();
    final city = farm['city']?.toString().trim() ?? '';
    final province = farm['province']?.toString().trim() ?? '';
    final location =
        [city, province].where((part) => part.isNotEmpty).join(', ');
    final address = farm['address']?.toString().trim() ?? '';
    final imageUrl = _getImageUrl(farm, [
      'cover_url',
      'banner_url',
      'logo_url',
    ]);

    return GestureDetector(
      onTap: farmId == null
          ? null
          : () => Navigator.push(
                context,
                _createFadeRoute(FarmDetailsScreen(
                  farmId: farmId,
                  farmName: name,
                )),
              ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.14),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildNetworkOrAssetImage(
                imageUrl,
                fallback: 'assets/images/farmer_image.png',
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Colors.black.withOpacity(0.10),
                      Colors.black.withOpacity(0.80),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 12,
                right: 70,
                bottom: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name == null || name.isEmpty ? 'Unnamed Farm' : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (location.isNotEmpty || address.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          const Icon(Icons.location_on,
                              color: Colors.white, size: 10),
                          const SizedBox(width: 2),
                          Expanded(
                            child: Text(
                              location.isNotEmpty ? location : address,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 9),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Positioned(
                right: 10,
                bottom: 10,
                child: GestureDetector(
                  onTap: farmId == null || _openingFarmChatId != null
                      ? null
                      : () => _onAuthenticatedTap(
                            () => _openFarmConversation(
                              farmId,
                              name == null || name.isEmpty ? 'Farm' : name,
                            ),
                          ),
                  child: Container(
                    height: 31,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3155C5),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_openingFarmChatId == farmId?.toString())
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        else
                          SvgPicture.asset(
                            'assets/icons/chat.svg',
                            width: 14,
                            height: 14,
                            colorFilter: const ColorFilter.mode(
                              Colors.white,
                              BlendMode.srcIn,
                            ),
                          ),
                        const SizedBox(width: 5),
                        const Text(
                          'Chat',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openFarmConversation(dynamic farmId, String farmName) async {
    if (_openingFarmChatId != null) return;
    setState(() => _openingFarmChatId = farmId.toString());
    final provider = Provider.of<MessageProvider>(context, listen: false);
    final success = await provider.startOrResumeFarmConversation(
      farmId: farmId,
      farmName: farmName,
    );
    if (!mounted) return;
    final conversationId = provider.activeThread?.conversation.id;
    if (!success || conversationId == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(provider.error ?? 'Failed to start farm chat'),
      ));
      setState(() => _openingFarmChatId = null);
      return;
    }
    await Navigator.push(
      context,
      _createFadeRoute(ConversationScreen(
        conversationId: conversationId,
        farmId: farmId,
        shopName: farmName,
      )),
    );
    if (mounted) setState(() => _openingFarmChatId = null);
  }

  Widget _buildLocalFarmCarouselIndicator({
    required int currentIndex,
    required int itemCount,
  }) {
    if (itemCount <= 1) {
      return const SizedBox(
        height: 5,
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(
        itemCount,
        (index) {
          final active = currentIndex == index;

          return AnimatedContainer(
            duration: const Duration(
              milliseconds: 220,
            ),
            margin: const EdgeInsets.symmetric(
              horizontal: 2,
            ),
            width: active ? 25 : 6,
            height: 5,
            decoration: BoxDecoration(
              color: active ? const Color(0xFF496BC1) : const Color(0xFFD1D4DC),
              borderRadius: BorderRadius.circular(5),
            ),
          );
        },
      ),
    );
  }

  Widget _buildStoreCarousel({
    required PageController controller,
    required ValueChanged<int> onPageChanged,
  }) {
    return SizedBox(
      height: 180,
      child: PageView.builder(
        controller: controller,
        padEnds: false,
        itemCount: _nearbyStores.length,
        onPageChanged: onPageChanged,
        itemBuilder: (
          context,
          index,
        ) {
          return Padding(
            padding: const EdgeInsets.only(
              left: 16,
              right: 16,
            ),
            child: _buildStoreCard(
              _nearbyStores[index],
            ),
          );
        },
      ),
    );
  }

  Widget _buildStoreCard(Map<String, dynamic> store) {
    final bannerUrl = _getImageUrl(
      store,
      [
        'rooster_photo',
        'roster_photo',
        'rooster_image',
        'roster_image',
        'rooster_photo_url',
        'roster_image_url',
        'roster',
        'rooster',
        'shop_banner',
        'cover_photo',
        'cover_image',
        'banner_url',
        'banner',
        'farm_image',
        'shop_image',
        'image_url',
        'image',
        'shop_logo',
      ],
    );

    final shopName = (store['shop_name'] ??
            store['farm_name'] ??
            store['name'] ??
            'Unknown Store')
        .toString();

    final rating = _formatRating(
      store['shop_rating'] ?? store['rating'],
    );

    final location = store['shop_address']?.toString().trim() ?? '';

    final shopId = store['id'] ?? store['shop_id'];

    return GestureDetector(
      onTap: () {
        if (shopId == null) {
          return;
        }

        Navigator.push(
          context,
          _createFadeRoute(
            ShopScreen(
              shopId: shopId,
              shopName: shopName,
            ),
          ),
        );
      },
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.14),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildNetworkOrAssetImage(
                bannerUrl,
                fallback: 'assets/images/store_sample.png',
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Colors.black.withOpacity(0.10),
                        Colors.black.withOpacity(0.80),
                      ],
                    ),
                  ),
                ),
              ),
              const Positioned(
                top: 8,
                right: 9,
                child: Icon(
                  Icons.more_horiz,
                  color: Colors.white,
                  size: 19,
                ),
              ),
              Positioned(
                left: 12,
                right: 70,
                bottom: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      shopName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const Icon(
                          Icons.location_on,
                          color: Colors.white,
                          size: 9,
                        ),
                        const SizedBox(width: 2),
                        Flexible(
                          child: Text(
                            location.isNotEmpty
                                ? location
                                : 'Location unavailable',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 8,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Icon(
                          Icons.star,
                          color: Colors.white,
                          size: 9,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          rating,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 8,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Positioned(
                right: 10,
                bottom: 10,
                child: GestureDetector(
                  onTap: () {
                    if (shopId == null) {
                      return;
                    }

                    _onAuthenticatedTap(
                      () {
                        Navigator.push(
                          context,
                          _createFadeRoute(
                            ConversationScreen(
                              shopId: shopId,
                              shopName: shopName,
                            ),
                          ),
                        );
                      },
                    );
                  },
                  child: Container(
                    height: 31,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF3155C5),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SvgPicture.asset(
                          'assets/icons/chat.svg',
                          width: 14,
                          height: 14,
                          colorFilter: const ColorFilter.mode(
                            Colors.white,
                            BlendMode.srcIn,
                          ),
                        ),
                        const SizedBox(width: 5),
                        const Text(
                          'Chat',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBestOffersSection() {
    if (_isLoadingOnSaleProducts) {
      return _buildProductLoading(
        'Best Offers',
      );
    }

    final products = _onSaleProducts
        .where(_hasActiveDiscount)
        .toList();

    if (products.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 16,
          ),
          child: Text(
            'Best Offers',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: Color(0xFF242424),
            ),
          ),
        ),
        const SizedBox(height: 10),
        _buildHorizontalProducts(
          products.take(6).toList(),
          sectionKey: 'best_offers',
          showOfferCountdown: true,
        ),
      ],
    );
  }

  Widget _buildFeaturedProductsSection() {
    if (_isLoadingFeaturedProducts) {
      return _buildProductLoading(
        'Featured Products',
      );
    }

    final products = _featuredProducts;

    if (products.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 16,
          ),
          child: Text(
            'Featured Products',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: Color(0xFF242424),
            ),
          ),
        ),
        const SizedBox(height: 10),
        _buildHorizontalProducts(
          products,
          sectionKey: 'featured',
        ),
      ],
    );
  }

  Widget _buildProductsSection() {
    if (!_showSearchResults) return _buildProductMatchesSection();
    final products = _getFilteredProducts(applySearch: true);
    final results = _submittedApiResults;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_submittedSearchError != null)
          Padding(
              padding: const EdgeInsets.all(16),
              child: Text(_submittedSearchError!)),
        if (_committingSearch) const LinearProgressIndicator(),
        if (products.isNotEmpty) _buildProductMatchesSection(),
        if (results.shops.isNotEmpty)
          _buildSearchHitSection(SearchResultType.shop, results.shops),
        if (results.farms.isNotEmpty)
          _buildSearchHitSection(SearchResultType.farm, results.farms),
        if (results.gamefowl.isNotEmpty)
          _buildSearchHitSection(SearchResultType.gamefowl, results.gamefowl),
        if (!_committingSearch &&
            products.isEmpty &&
            results.shops.isEmpty &&
            results.farms.isEmpty &&
            results.gamefowl.isEmpty)
          Padding(
              padding: const EdgeInsets.all(16),
              child: Text('No matches found for "$_submittedSearchQuery".')),
      ],
    );
  }

  Widget _buildSearchHitSection(
      SearchResultType type, List<CatalogSearchHit> hits) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(searchGroupLabel(type),
            style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: Color(0xFF242424))),
        for (final hit in hits)
          SearchSuggestionTile(
            key: ValueKey('search-result-${type.name}-${hit.id}'),
            suggestion: SearchSuggestion.fromHit(hit),
            onTap: () => _openSearchResult(SearchSuggestion.fromHit(hit)),
          ),
      ]),
    );
  }

  Widget _buildProductMatchesSection() {
    if (_isLoadingDisplayedProducts) {
      return _buildProductLoading(
        'Products',
      );
    }

    final products = _getFilteredProducts(applySearch: true);
    final searchQuery = _showSearchResults ? _submittedSearchQuery : '';

    if (products.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 16,
            ),
            child: Text(
              'Products',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: Color(0xFF242424),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: Text(
              searchQuery.isNotEmpty
                  ? 'No products found for "$searchQuery".'
                  : 'No products found for $_selectedCategory.',
              style: TextStyle(
                color: Colors.grey.shade600,
                fontSize: 11,
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
          ),
          child: Text(
            searchQuery.isNotEmpty
                ? 'Products matching "$searchQuery"'
                : _selectedCategory == 'All'
                    ? 'Products'
                    : '$_selectedCategory Products',
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: Color(0xFF242424),
            ),
          ),
        ),
        const SizedBox(height: 10),
        _buildHorizontalProducts(
          _showSearchResults ? products : products.take(6).toList(),
          sectionKey: 'products',
        ),
      ],
    );
  }

  Widget _buildHorizontalProducts(
    List<Map<String, dynamic>> products, {
    required String sectionKey,
    bool showOfferCountdown = false,
  }) {
    return SizedBox(
      height: showOfferCountdown ? 294 : 268,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(
          horizontal: 16,
        ),
        itemCount: products.length,
        itemBuilder: (
          context,
          index,
        ) {
          final cardKey = _getFavoriteCardKey(
            sectionKey,
            index,
          );

          return Padding(
            padding: const EdgeInsets.only(
              right: 8,
            ),
            child: _buildProductCard(
              products[index],
              favoriteCardKey: cardKey,
              showOfferCountdown: showOfferCountdown,
            ),
          );
        },
      ),
    );
  }

  Widget _buildAvailableGamefowlSection() {
    if (_isLoadingProducts) {
      return _buildProductLoading(
        'Available Gamefowl',
      );
    }

    final gamefowl = _products
        .where(
          _isGamefowlProduct,
        )
        .take(6)
        .toList();
    if (gamefowl.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 16,
          ),
          child: Text(
            'Available Gamefowl',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: Color(0xFF242424),
            ),
          ),
        ),
        const SizedBox(height: 10),
        _buildHorizontalProducts(
          gamefowl,
          sectionKey: 'gamefowl',
        ),
      ],
    );
  }

  bool _isGamefowlProduct(
    Map<String, dynamic> product,
  ) {
    if (product['_search_result_type'] == 'product') return false;
    return isGamefowlItem(
      product,
      categories: context.read<CategoryProvider>().categories,
    );
  }

  Widget _buildBuyAgainSection() {
    if (_isLoadingDisplayedProducts) {
      return _buildProductLoading(
        'Buy Again',
      );
    }

    final products = _getFilteredProducts();

    if (products.isEmpty) {
      return const SizedBox.shrink();
    }

    final buyAgain = products
        .skip(
          products.length > 6 ? 6 : 0,
        )
        .take(6)
        .toList();

    if (buyAgain.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 16,
          ),
          child: Text(
            'Buy Again',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: Color(0xFF242424),
            ),
          ),
        ),
        const SizedBox(height: 10),
        _buildHorizontalProducts(
          buyAgain,
          sectionKey: 'buy_again',
        ),
      ],
    );
  }

  // Read only values that are included in the product/shop/category response.
  String? _cardText(dynamic value) {
    if (value is Map) {
      for (final key in ['name', 'shop_name', 'category_name', 'title']) {
        final text = _cardText(value[key]);
        if (text != null) return text;
      }
      return null;
    }
    final text = value?.toString().trim();
    return text == null || text.isEmpty || text.toLowerCase() == 'null'
        ? null
        : text;
  }

  String? _productCategoryName(Map<String, dynamic> product) {
    // API responses can use `category` for either an ID or a name.
    // Resolve numeric IDs against the categories fetched from the API.
    final categoryValue = product['category'];
    final categoryMap = categoryValue is Map ? categoryValue : null;
    final categoryId = product['category_id'] ??
        product['item_category_id'] ??
        categoryMap?['id'] ??
        categoryMap?['category_id'] ??
        categoryValue;

    final knownCategories = context.read<CategoryProvider>().categories;
    if (categoryId != null) {
      for (final category in knownCategories) {
        if (category['id']?.toString() == categoryId.toString()) {
          return _cardText(category['name']);
        }
      }
    }

    // Some endpoints provide the actual category label directly.
    for (final value in [
      product['category_name'],
      product['item_category_name'],
      product['categoryName'],
      categoryMap?['name'],
      categoryMap?['category_name'],
      categoryValue,
    ]) {
      final label = _cardText(value);
      if (label != null && num.tryParse(label) == null) return label;
    }

    // Do not display database IDs as if they were category names.
    return null;
  }

  String? _productShopName(Map<String, dynamic> product) {
    for (final key in ['shop_name', 'store_name', 'seller_name', 'shop', 'store']) {
      final value = _cardText(product[key]);
      if (value != null) return value;
    }
    final id = product['shop_id'] ?? product['store_id'];
    if (id != null) {
      for (final store in _nearbyStores) {
        if ((store['id'] ?? store['shop_id'])?.toString() == id.toString()) {
          return _cardText(store['shop_name'] ?? store['name']);
        }
      }
    }
    return null;
  }

  double? _cardAmount(dynamic value) {
    if (value is num) return value.toDouble();
    final cleaned = value?.toString().replaceAll(RegExp(r'[^0-9.]'), '');
    return cleaned == null ? null : double.tryParse(cleaned);
  }

  DateTime? _cardDate(dynamic value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    if (value is num) {
      final n = value.toInt();
      return DateTime.fromMillisecondsSinceEpoch(n < 100000000000 ? n * 1000 : n);
    }
    final text = value.toString().trim();
    final numeric = int.tryParse(text);
    if (numeric != null) return _cardDate(numeric);
    return DateTime.tryParse(text);
  }

  DateTime? _saleEnd(Map<String, dynamic> product) {
    final sale = product['sale'];
    final discount = product['discount'];
    for (final map in [product, if (sale is Map) sale, if (discount is Map) discount]) {
      for (final key in [
        'discount_expires_at', 'sale_end_at', 'sale_ends_at', 'sale_end_date', 'sale_end',
        'discount_end_at', 'discount_end_date', 'discount_end',
        'end_date', 'ends_at', 'end_at', 'end_time',
      ]) {
        final date = _cardDate(map[key]);
        if (date != null) return date;
      }
    }
    return null;
  }

  double? _salePrice(Map<String, dynamic> product) {
    for (final key in ['effective_price', 'discounted_price', 'discount_price', 'sale_price', 'promo_price']) {
      final amount = _cardAmount(product[key]);
      if (amount != null) return amount;
    }
    final sale = product['sale'];
    if (sale is Map) {
      for (final key in ['discounted_price', 'discount_price', 'sale_price', 'price']) {
        final amount = _cardAmount(sale[key]);
        if (amount != null) return amount;
      }
    }
    return null;
  }

  /// Marked-up list price before discounts; `item_price` excludes the markup.
  double? _regularPrice(Map<String, dynamic> product) => _cardAmount(
        product['list_price'] ??
            product['item_price'] ??
            product['price'] ??
            product['selling_price'],
      );

  // Only products with a current, real price reduction belong in Best Offers.
  bool _hasActiveDiscount(Map<String, dynamic> product) {
    final regular = _regularPrice(product);
    final discounted = _salePrice(product);
    final end = _saleEnd(product);
    return regular != null &&
        discounted != null &&
        discounted >= 0 &&
        discounted < regular &&
        (end == null || end.isAfter(DateTime.now()));
  }

  bool _hasActiveTimedSale(Map<String, dynamic> product) {
    final end = _saleEnd(product);
    if (end == null || !end.isAfter(DateTime.now())) return false;
    return _hasActiveDiscount(product);
  }

  String _saleTimeRemaining(DateTime end) {
    final remaining = end.difference(DateTime.now());
    if (remaining <= Duration.zero) return 'Sale ended';
    final days = remaining.inDays;
    final hours = remaining.inHours.remainder(24).toString().padLeft(2, '0');
    final minutes = remaining.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = remaining.inSeconds.remainder(60).toString().padLeft(2, '0');
    return days > 0 ? '${days}d $hours:$minutes:$seconds' : '$hours:$minutes:$seconds';
  }

  // Best Offers countdown: uses the end time returned by the discount API.
  Widget _buildBestOfferCountdown(DateTime end) {
    final remaining = end.difference(DateTime.now());
    if (remaining <= Duration.zero) return const SizedBox.shrink();

    final days = remaining.inDays;
    final hours = (remaining.inHours % 24).toString().padLeft(2, '0');
    final minutes = (remaining.inMinutes % 60).toString().padLeft(2, '0');
    final seconds = (remaining.inSeconds % 60).toString().padLeft(2, '0');

    Widget digit(String value) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xFFD32F2F),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              height: 1,
            ),
          ),
        );

    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Ends in:', style: TextStyle(
          color: Color(0xFFD32F2F), fontSize: 10, fontWeight: FontWeight.w700,
        )),
        const SizedBox(width: 4),
        if (days > 0) ...[
          digit('${days}d'),
          const SizedBox(width: 2),
        ],
        digit(hours),
        const Text(' : ', style: TextStyle(color: Color(0xFFD32F2F), fontSize: 10)),
        digit(minutes),
        const Text(' : ', style: TextStyle(color: Color(0xFFD32F2F), fontSize: 10)),
        digit(seconds),
      ],
      ),
    );
  }

  Widget _buildProductCard(
    Map<String, dynamic> product, {
    String? favoriteCardKey,
    bool showOfferCountdown = false,
  }) {
    final name = (product['item_name'] ??
            product['name'] ??
            product['product_name'] ??
            'Product')
        .toString();

    final image = _getImageUrl(
      product,
      [
        'item_images',
        'images',
        'image_url',
        'image',
        'product_image',
      ],
    );

    final categoryName = _productCategoryName(product);
  final shopName = _productShopName(product);
  final regularPrice = _regularPrice(product) ?? 0;
  final discountPrice = _salePrice(product);
  final saleEnd = _saleEnd(product);
  final isOnSale = _hasActiveDiscount(product);
  final displayPrice = _cardAmount(product['effective_price']) ??
      (isOnSale ? discountPrice! : regularPrice);
  final showCountdown = isOnSale && saleEnd != null;

  final productId = product['id'] ?? product['item_id'];

    final isFavorite = favoriteCardKey != null
        ? _favoriteCardKeys.contains(
            favoriteCardKey,
          )
        : _isProductFavorite(productId);

    return SizedBox(
      width: 165,
      height: showOfferCountdown ? 294 : 268,
      child: GestureDetector(
        onTap: () {
          if (productId == null) {
            return;
          }

          Navigator.push(
            context,
            _createFadeRoute(
              _isGamefowlProduct(product)
                  ? gamefowlProdDetail(
                      productId: productId,
                      productData: product,
                      shopId: product['shop_id'],
                      shopName: product['shop_name']?.toString(),
                    )
                  : ProductDetailScreen(
                      productId: productId,
                      productData: product,
                      loadFullDetails: product['_search_result_type'] == 'product'),
            ),
          );
        },
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(13),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.08),
                blurRadius: 7,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(13),
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: 130,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      _buildProductImage(image),
                      Positioned(
                        top: 8,
                        right: 8,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            _toggleProductFavorite(
                              product,
                              favoriteCardKey: favoriteCardKey,
                            );
                          },
                          child: Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.95),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(
                                    0.15,
                                  ),
                                  blurRadius: 5,
                                  offset: const Offset(
                                    0,
                                    2,
                                  ),
                                ),
                              ],
                            ),
                            child: Icon(
                              isFavorite
                                  ? Icons.favorite
                                  : Icons.favorite_border,
                              color: isFavorite
                                  ? Colors.red
                                  : Colors.grey.shade700,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    10,
                    9,
                    10,
                    8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                    if (categoryName != null) ...[
                      Text(
                        categoryName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF388E3C),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (shopName != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        shopName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Text(
                          _formatPrice(displayPrice),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF3155B7),
                          ),
                        ),
                        if (isOnSale) ...[
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              _formatPrice(regularPrice),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.grey.shade500,
                                fontSize: 11,
                                decoration: TextDecoration.lineThrough,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (showCountdown) ...[
                      const SizedBox(height: 4),
                      if (showOfferCountdown)
                        _buildBestOfferCountdown(saleEnd!)
                      else
                        Text(
                          'Ends in: ${_saleTimeRemaining(saleEnd!)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFD32F2F),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProductImage(
    String? image,
  ) {
    if (image != null && image.isNotEmpty) {
      return Image.network(
        image,
        fit: BoxFit.cover,
        errorBuilder: (
          context,
          error,
          stackTrace,
        ) {
          return _productPlaceholder();
        },
      );
    }

    return _productPlaceholder();
  }

  Widget _productPlaceholder() {
    return Container(
      color: const Color(0xFFF0F1F4),
      child: const Center(
        child: Icon(
          Icons.shopping_bag_outlined,
          color: Color(0xFFB0B4BD),
          size: 40,
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _getFilteredProducts({bool applySearch = false}) {
    final categories = context.read<CategoryProvider>().categories;
    if (categories.isEmpty) return [];
    final provider = context.read<ItemsProvider>();
    final source =
        _selectedCategoryId == null ? _products : provider.categoryItems;
    final baseProducts = source
        .where((item) => !isGamefowlItem(item, categories: categories))
        .toList();
    if (!applySearch || !_showSearchResults) return baseProducts;

    return _matchProducts(_submittedSearchQuery,
        remoteResults: _submittedApiResults.itemData);
  }

  List<Map<String, dynamic>> _matchProducts(String value,
      {List<Map<String, dynamic>> remoteResults = const []}) {
    final categories = context.read<CategoryProvider>().categories;
    final baseProducts = _getFilteredProducts();
    final query = value.trim().toLowerCase();
    if (query.isEmpty) return baseProducts;

    // Rank local/name matches first, but never discard matches returned by the server.
    List<Map<String, dynamic>> withServerResults(
        Iterable<Map<String, dynamic>> matches) {
      if (_selectedCategoryId != null) return matches.toList();
      final seenIds = <String>{};
      return [...matches, ...remoteResults].where((item) {
        if (item['_search_result_type'] != 'product' &&
            isGamefowlItem(item, categories: categories)) return false;
        final id = (item['id'] ?? item['item_id'])?.toString();
        return id == null || seenIds.add(id);
      }).toList();
    }

    final seenNameIds = <String>{};
    final nameMatches = [
      if (_selectedCategoryId == null) ...remoteResults,
      ...baseProducts,
    ].where((item) {
      if (item['_search_result_type'] != 'product' &&
          isGamefowlItem(item, categories: categories)) return false;
      final matches = ['item_name', 'product_name', 'name'].any((key) =>
          item[key]?.toString().toLowerCase().contains(query) ?? false);
      if (!matches) return false;
      final id = (item['id'] ?? item['item_id'])?.toString();
      return id == null || seenNameIds.add(id);
    }).toList();
    if (nameMatches.isNotEmpty) return withServerResults(nameMatches);

    final matchingCategories = categories.where((category) {
      final name = category['name']?.toString().trim().toLowerCase() ?? '';
      return name.isNotEmpty && name.contains(query);
    }).toList();
    if (matchingCategories.isNotEmpty) {
      return withServerResults(baseProducts.where((item) => matchingCategories
          .any((category) => itemMatchesCategory(item, category))));
    }

    final localMatches = baseProducts.where((item) {
      final searchableText = [
        item['item_name'],
        item['product_name'],
        item['name'],
        item['item_description'],
        item['description'],
        item['brand'],
        item['brand_name'],
        item['item_brand'],
      ].whereType<Object>().join(' ').toLowerCase();
      return searchableText.contains(query);
    });

    if (_selectedCategoryId != null) return localMatches.toList();

    return withServerResults([...remoteResults, ...localMatches]);
  }

  bool get _isLoadingDisplayedProducts =>
      _isLoadingProducts ||
      context.read<CategoryProvider>().isLoading ||
      (_selectedCategoryId != null &&
          context.read<ItemsProvider>().isCategoryLoading);

  String? _getImageUrl(
    Map<String, dynamic>? data,
    List<String> keys,
  ) {
    if (data == null) {
      return null;
    }

    for (final key in keys) {
      final value = data[key];

      if (value == null) {
        continue;
      }

      if (value is String && value.trim().isNotEmpty) {
        return value.trim();
      }

      if (value is List && value.isNotEmpty) {
        final first = value.first;

        if (first != null && first.toString().trim().isNotEmpty) {
          return first.toString().trim();
        }
      }

      if (value is Map) {
        final nested = value['url'] ?? value['path'] ?? value['image_url'];

        if (nested != null && nested.toString().trim().isNotEmpty) {
          return nested.toString().trim();
        }
      }
    }

    return null;
  }

  Widget _buildNetworkOrAssetImage(
    String? imageUrl, {
    required String fallback,
  }) {
    if (imageUrl != null && imageUrl.isNotEmpty) {
      return Image.network(
        imageUrl,
        fit: BoxFit.cover,
        errorBuilder: (
          context,
          error,
          stackTrace,
        ) {
          return Image.asset(
            fallback,
            fit: BoxFit.cover,
            errorBuilder: (
              context,
              error,
              stackTrace,
            ) {
              return Container(
                color: const Color(0xFFCCCCCC),
              );
            },
          );
        },
      );
    }

    return Image.asset(
      fallback,
      fit: BoxFit.cover,
      errorBuilder: (
        context,
        error,
        stackTrace,
      ) {
        return Container(
          color: const Color(0xFFCCCCCC),
          child: const Center(
            child: Icon(
              Icons.image_outlined,
              size: 42,
              color: Colors.white,
            ),
          ),
        );
      },
    );
  }

  String _formatRating(
    dynamic rating,
  ) {
    if (rating == null) {
      return '0.0';
    }

    if (rating is num) {
      return rating.toStringAsFixed(1);
    }

    final parsed = double.tryParse(
      rating.toString(),
    );

    return parsed != null ? parsed.toStringAsFixed(1) : '0.0';
  }

  String _formatPrice(dynamic price) => formatPeso(price);

  Widget _buildProductLoading(
    String title,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 16,
          ),
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: Color(0xFF242424),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 250,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(
              horizontal: 16,
            ),
            itemCount: 3,
            itemBuilder: (
              context,
              index,
            ) {
              return Container(
                width: 165,
                height: 250,
                margin: const EdgeInsets.only(
                  right: 12,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(13),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildStoreLoading() {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
      ),
      child: Container(
        height: 180,
        decoration: BoxDecoration(
          color: const Color(0xFFE0E0E0),
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }

  Widget _buildStoreState(
    String message, {
    String? actionLabel,
    VoidCallback? onPressed,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
      ),
      child: Container(
        constraints: const BoxConstraints(minHeight: 140),
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
              ),
              if (actionLabel != null)
                TextButton(onPressed: onPressed, child: Text(actionLabel)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCarouselIndicator({
    required int currentIndex,
  }) {
    if (_nearbyStores.length <= 1) {
      return const SizedBox(
        height: 5,
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(
        _nearbyStores.length,
        (index) {
          final active = currentIndex == index;

          return AnimatedContainer(
            duration: const Duration(
              milliseconds: 220,
            ),
            margin: const EdgeInsets.symmetric(
              horizontal: 2,
            ),
            width: active ? 25 : 6,
            height: 5,
            decoration: BoxDecoration(
              color: active ? const Color(0xFF496BC1) : const Color(0xFFD1D4DC),
              borderRadius: BorderRadius.circular(5),
            ),
          );
        },
      ),
    );
  }

  Widget _buildBottomNavigationBar() {
    return buildCustomerBottomNavigationBar(
      context: context,
      currentIndex: CustomerNavIndex.home,
      isGuest: _isGuest,
      onLoginSuccess: _refreshAfterLogin,
    );
  }

  @override
  void dispose() {
    ApiService.sessionChanges.removeListener(_onStoreSessionChanged);
    _addressProvider.removeListener(_onStoreAddressChanged);
    ++_searchGeneration;
    _searchItemsProvider.invalidateSearch();
    _debounceTimer?.cancel();
    _saleCountdownTimer?.cancel();
    _searchFocus.removeListener(_onSearchFocusChanged);

    _searchController.removeListener(
      _onSearchChanged,
    );

    _searchController.dispose();
    _searchFocus.dispose();

    _storesPageController.dispose();
    _farmsPageController.dispose();

    super.dispose();
  }
}

class _RoosterCoverHeaderDelegate extends SliverPersistentHeaderDelegate {
  final Widget searchWidget;
  final Widget categoriesWidget;
  final Widget cover;
  final double maxHeight;
  final double minHeight;

  const _RoosterCoverHeaderDelegate({
    required this.searchWidget,
    required this.categoriesWidget,
    required this.cover,
    required this.maxHeight,
    required this.minHeight,
  });

  @override
  double get minExtent => minHeight;

  @override
  double get maxExtent => maxHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final collapseRange = maxExtent - minExtent;

    final progress = collapseRange <= 0
        ? 1.0
        : (shrinkOffset / collapseRange).clamp(0.0, 1.0);

    const coverHeight = 280.0;
    const searchHeight = 40.0;
    const categoryHeight = 36.0;
    const spacing = 8.0;

    final expandedSearchTop = coverHeight - searchHeight - 10.0;

    final expandedCategoryTop = coverHeight + spacing;

    const collapsedSearchTop = 12.0;
    const collapsedCategoryTop = 60.0;

    final searchTop = expandedSearchTop -
        ((expandedSearchTop - collapsedSearchTop) * progress);

    final categoryTop = expandedCategoryTop -
        ((expandedCategoryTop - collapsedCategoryTop) * progress);

    final backgroundColor = Color.lerp(
      Colors.transparent,
      const Color(0xFFF7F7F7),
      progress,
    )!;

    return Material(
      color: Colors.transparent,
      elevation: progress >= 0.98 ? 3 : 0,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: -(progress * coverHeight),
            height: coverHeight,
            child: cover,
          ),
          Positioned(
            left: 0,
            right: 0,
            top: coverHeight,
            bottom: 0,
            child: Container(
              color: backgroundColor,
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: searchTop,
            height: searchHeight,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 32,
              ),
              child: searchWidget,
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: categoryTop,
            height: categoryHeight,
            child: categoriesWidget,
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(
    covariant _RoosterCoverHeaderDelegate oldDelegate,
  ) {
    return oldDelegate.searchWidget != searchWidget ||
        oldDelegate.categoriesWidget != categoriesWidget ||
        oldDelegate.cover != cover ||
        oldDelegate.maxHeight != maxHeight ||
        oldDelegate.minHeight != minHeight;
  }
}







