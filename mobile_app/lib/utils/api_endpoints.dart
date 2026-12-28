import 'url.dart';

/// API Endpoints
class ApiEndpoints {
  // Base URL - loaded from .env file via Url class
  static String get baseUrl => Url.getUrl();

  // Public web pages
  static String get termsAndConditions => '$baseUrl/terms-and-conditions';
  static String get privacyPolicy => '$baseUrl/privacy-policy';
  static String get refundPolicy => '$baseUrl/refund-policy';

  // Authentication endpoints
  static String get register => '$baseUrl/api/register';
  static String get login => '$baseUrl/api/login';
  static String get refresh => '$baseUrl/api/refresh';
  static String get googleToken => '$baseUrl/api/auth/google/token';
  static String get logout => '$baseUrl/api/logout';
  static String get forgotPassword => '$baseUrl/api/forgot-password';
  static String get resetPassword => '$baseUrl/api/reset-password';
  static String get updateProfile => '$baseUrl/api/profile/update';
  static String get changePassword => '$baseUrl/api/profile/change-password';

  // Customer endpoints
  static String get getCategories => '$baseUrl/api/categories';
  static String get getProducts => '$baseUrl/api/products';
  static String get getProductDetails => '$baseUrl/api/products/{id}';
  static String get addToCart => '$baseUrl/api/carts/add';
  static String get getCart => '$baseUrl/api/carts/user/{id}';
  static String get updateCart => '$baseUrl/api/carts/{id}';
  static String get deleteCart => '$baseUrl/api/carts/delete/{id}';
  static String get getItems => '$baseUrl/api/items';
  static String get getItemsRandom => '$baseUrl/api/items/random';
  static String get getItemReviews => '$baseUrl/api/items/{id}/reviews';
  static String get getSearchItem => '$baseUrl/api/search';
  static String get getItemsByCategory => '$baseUrl/api/items';
  static String get getItemsOnSale => '$baseUrl/api/items/on-sale';

  // Order endpoints
  static String get createOrder => '$baseUrl/api/orders/create';
  static String get getOrders => '$baseUrl/api/orders';
  static String get getOrderById => '$baseUrl/api/orders/{id}';
  static String get getOrdersByUserId => '$baseUrl/api/orders/user/{user_id}';
  static String get updateOrderStatus => '$baseUrl/api/orders/{id}/status';
  static String get cancelOrder => '$baseUrl/api/orders/{id}';
  static String get getOrderHistory => '$baseUrl/api/orders/history';
  static String get readyForDelivery =>
      '$baseUrl/api/orders/ready-for-delivery';
  static String get acceptReadyForDeliveryOrder =>
      '$baseUrl/api/orders/{orderId}/accept';
  static String get activeDeliveries => '$baseUrl/api/rider/active-deliveries';
  static String get riderDeliveries => '$baseUrl/api/rider/deliveries';
  static String riderDeliveryByOrderId(int orderId) =>
      '$baseUrl/api/rider/deliveries/$orderId';
  static String activeDeliveryByOrderId(int orderId) =>
      '$baseUrl/api/rider/active-deliveries/$orderId';
  static String get getOrdersByRiderId =>
      '$baseUrl/api/orders/rider/{rider_id}';
  static String get calculateOrder => '$baseUrl/api/orders/calculate-fee';
  static String get getOrderedItemsByUserId =>
      '$baseUrl/api/items/ordered/user/{user_id}';
  static String get validateVoucher => '$baseUrl/api/vouchers/validate';

  // Favorite endpoints
  static String get getFavorites => '$baseUrl/api/favorites';
  static String get getFavoritesByUserId => '$baseUrl/api/favorites/user/{id}';
  static String get addToFavorites => '$baseUrl/api/favorites/add';
  static String get removeFromFavorites => '$baseUrl/api/favorites/delete/{id}';

  // Address endpoints
  static String get getAddresses => '$baseUrl/api/addresses';
  static String get getAddressesByUserId => '$baseUrl/api/addresses/user/{id}';
  static String get addAddress => '$baseUrl/api/addresses';
  static String get updateAddress => '$baseUrl/api/addresses/{id}';
  static String get deleteAddress => '$baseUrl/api/addresses/{id}';
  static String get setDefaultAddress =>
      '$baseUrl/api/addresses/{id}/set-default';

  // Shop endpoints
  static String get getShops {
    final base = baseUrl.replaceFirst(RegExp(r'/+$'), '');
    return base.endsWith('/api') ? '$base/shops' : '$base/api/shops';
  }

  static String get getNearbyShops => '$getShops/nearby';
  static String get getShopById => '$getShops/{id}';
  static String get getShopItems => '$getShopById/items';
  static String get getShopReviews => '$getShopById/reviews';
  static String get checkZoneCoverage =>
      '$baseUrl/api/shops/check-zone-coverage';

  // Featured endpoints (GET). Listed only; not called yet.
  /// Products, Agrivet stores, and farms together.
  static String get getFeatured => '$baseUrl/api/featured';

  /// Featured products only.
  static String get getFeaturedProducts => '$baseUrl/api/featured/products';

  /// Featured Agrivet stores.
  static String get getFeaturedAgrivetStores =>
      '$baseUrl/api/featured/agrivet-stores';

  /// Featured farms.
  static String get getFeaturedFarms => '$baseUrl/api/featured/farms';

  // Farm endpoints
  static String get getFarms => '$baseUrl/api/farms';
  static String get getFarmById => '$baseUrl/api/farms/{id}';
  static String get getFarmListings => '$baseUrl/api/farms/{id}/listings';
  static String get getFarmBloodlines => '$baseUrl/api/farms/{id}/bloodlines';
  static String get getFarmGamefowlListing =>
      '$baseUrl/api/farm-gamefowl-listings/{id}';

  // Review endpoints
  static String get submitReview => '$baseUrl/api/shops/{id}/reviews';

  // Delivery Method endpoints
  static String get getDeliveryMethods => '$baseUrl/api/delivery-methods';

  // Notification endpoints
  static String get getNotifications => '$baseUrl/api/notifications';
  static String get getNotificationsByCategory =>
      '$baseUrl/api/notifications/by-category';
  static String get getUnreadNotificationCount =>
      '$baseUrl/api/notifications/unread-count';
  static String get markNotificationAsRead =>
      '$baseUrl/api/notifications/{id}/read';
  static String get markAllNotificationsAsRead =>
      '$baseUrl/api/notifications/read-all';
  static String get deleteNotification => '$baseUrl/api/notifications/{id}';
  static String get clearReadNotifications =>
      '$baseUrl/api/notifications/clear-read';

  // Messaging endpoints
  static String get getConversations => '$baseUrl/api/messages';
  static String get getUnreadMessageCount =>
      '$baseUrl/api/messages/unread-count';
  static String get startShopConversation =>
      '$baseUrl/api/shops/{shopId}/messages';
  static String get startFarmConversation =>
      '$baseUrl/api/farms/{farmId}/messages';
  static String get getConversation => '$baseUrl/api/messages/{conversationId}';
  static String get sendMessage => '$baseUrl/api/messages/{conversationId}';
  static String get getShopMessageProducts =>
      '$baseUrl/api/shops/{shopId}/messages/products';
  static String get broadcastingAuth => '$baseUrl/api/broadcasting/auth';

  // Badge endpoints
  static String get getBadges => '$baseUrl/api/badges';

  static String get breederPosts => '$baseUrl/api/breeder-posts';
  static String get myBreederPosts => '$breederPosts/mine';
  static String breederPost(String id) =>
      '$breederPosts/${Uri.encodeComponent(id)}';
  static String breederPostLike(String id) => '${breederPost(id)}/like';
  static String breederPostComments(String id) => '${breederPost(id)}/comments';
  static String breederPostComment(String postId, String commentId) =>
      '${breederPostComments(postId)}/${Uri.encodeComponent(commentId)}';
  static String breederFollow(String id) =>
      '$baseUrl/api/breeders/${Uri.encodeComponent(id)}/follow';

  // Klasrum endpoints
  static String get getKlasrumCategories => '$baseUrl/api/klasrum/categories';
  static String get getKlasrum => '$baseUrl/api/klasrum';
  static String get getKlasrumContents => '$baseUrl/api/klasrum/contents';
  static String getKlasrumArticle(dynamic id) => '$baseUrl/api/klasrum/$id';

  /// Proof of Delivery endpoints
  static String get uploadProofOfDelivery => '$baseUrl/api/pod/upload';
  static String get showProofOfDelivery => '$baseUrl/api/pod/show/{order_id}';
  static String get getProofOfDelivery => '$baseUrl/api/pod/get/{order_id}';
  static String get deleteProofOfDelivery => '$baseUrl/api/pod/delete/{id}';
  static String get getProofOfDeliveryByOrderId =>
      '$baseUrl/api/pod/order/{order_id}';

  // Order Status endpoints
  static String get getOrderStatus => '$baseUrl/api/order-statuses';

  // Payment endpoints
  static String get getPaymentMethods => '$baseUrl/api/payment-methods/active';
  static String get paymentCheckout => '$baseUrl/api/payment/checkout';
  static String get paymentCheckoutUrl =>
      '$baseUrl/api/payment/checkout-url/{orderId}';
  static String get paymentStatus => '$baseUrl/api/payment/status/{orderId}';

  // App Release endpoints
  static String get getLatestAppRelease => '$baseUrl/api/app-releases/latest';
  static String get downloadAppRelease =>
      '$baseUrl/api/app-releases/{release}/download';
}
