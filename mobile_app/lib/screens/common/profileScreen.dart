import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../constants/constants.dart';
import '../../models/addressModel.dart';
import '../../provider/address_provider.dart';
import '../../provider/app_update_provider.dart';
import '../../provider/category_provider.dart';
import '../../provider/items_provider.dart';
import '../../provider/notification_alert_provider.dart';
import '../../provider/notification_provider.dart';
import '../../provider/order_status_provider.dart';
import '../../provider/orders_provider.dart';
import '../../provider/shops_provider.dart';
import '../../services/api_service.dart';
import '../../services/google_auth_service.dart';
import '../../widgets/skeletons/app_skeletons.dart';
import '../../widgets/user_profile_avatar.dart';
import 'loginScreen.dart';
import '../customer/customerDashboardScreen.dart';
import '../rider/riderDashboardScreen.dart';
import 'editProfileScreen.dart';
import 'changePasswordScreen.dart';
import 'myOrderScreen.dart';
import 'notificationScreen.dart';
import '../customer/shippingAddressScreen.dart';

class ProfileScreen extends StatefulWidget {
  final bool hideBottomNavigation;

  const ProfileScreen({super.key, this.hideBottomNavigation = false});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  static const Set<String> _riderRestrictedModules = {
    'My Orders',
    'Shipping Address',
  };

  int _selectedIndex = 3; // Profile tab
  String? _userType;
  String? _userName;
  String? _userEmail;
  String? _userPhone;
  String? _userAddress;
  String? _profileImageUrl;
  AddressModel? _defaultAddress;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadUserData();
  }

  Future<void> _loadUserData() async {
    try {
      final userType = await ApiService.getUserType();
      final userName = await ApiService.getUserName();
      final userEmail = await ApiService.getUserEmail();
      final userPhone = await ApiService.getUserMobileNumber();
      final userAddress = await ApiService.getUserAddress();
      final profileImageUrl = await ApiService.getProfileImageUrl();

      // Fetch addresses from provider
      if (mounted) {
        final addressProvider = context.read<AddressProvider>();
        await addressProvider.fetchAddresses();
        _defaultAddress = addressProvider.defaultAddress;
      }

      if (mounted) {
        setState(() {
          _userType = userType?.toLowerCase();
          _userName = userName ?? 'User';
          _userEmail = userEmail ?? 'No email';
          _userPhone = userPhone ?? 'No phone number';
          _profileImageUrl = profileImageUrl;
          // Use default address from provider if available
          if (_defaultAddress != null) {
            _userAddress = _defaultAddress!.fullAddress;
          } else {
            _userAddress = userAddress ?? 'No address';
          }
          _isLoading = false;
        });
      }
    } catch (e) {
      print('Error loading user data: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  final List<Map<String, dynamic>> _menuItems = [
    {
      'title': 'My Orders',
      'icon': Icons.shopping_bag_outlined,
      'subtitle': 'View order history',
    },
    {
      'title': 'Payment Methods',
      'icon': Icons.payment_outlined,
      'subtitle': 'Manage payment options',
    },
    {
      'title': 'Shipping Address',
      'icon': Icons.location_on_outlined,
      'subtitle': 'Manage delivery addresses',
    },
    {
      'title': 'Notifications',
      'icon': Icons.notifications_outlined,
      'subtitle': 'View notification history',
    },
    {
      'title': 'Change Password',
      'icon': Icons.lock_outline,
      'subtitle': 'Manage your password',
    },
    {
      'title': 'Help & Support',
      'icon': Icons.help_outline,
      'subtitle': 'Get help and contact support',
    },
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceLight,
      appBar: widget.hideBottomNavigation
          ? null
          : AppBar(
              title: Text(
                'Profile',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey[900],
                ),
              ),
              backgroundColor: Colors.white,
              elevation: 0,
              iconTheme: IconThemeData(color: Colors.grey[700]),
              leading: IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: _navigateToCustomerHome,
              ),
            ),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Profile header
            _buildProfileHeader(),
            SizedBox(height: 24),

            // Account information
            _buildAccountSection(),
            SizedBox(height: 24),

            // Menu items
            _buildMenuSection(),
            SizedBox(height: 24),

            // App update
            if (!context.watch<AppUpdateProvider>().isForced) ...[
              _buildAppUpdateSection(),
              SizedBox(height: 24),
            ],

            // Logout button
            _buildLogoutButton(),
            SizedBox(height: 24),
          ],
        ),
      ),
      bottomNavigationBar: _shouldShowBottomNavigationBar()
          ? _buildBottomNavigationBar()
          : null,
    );
  }

  Widget _buildProfileHeader() {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey[300]!),
      ),
      child: Column(
        children: [
          // Profile avatar
          UserProfileAvatar(
            size: 100,
            imageUrl: _profileImageUrl,
            backgroundColor: AppColors.brandPrimary.withOpacity(0.1),
            iconColor: AppColors.brandPrimary,
            iconSize: 50,
            border: Border.all(
              color: AppColors.brandPrimary.withOpacity(0.3),
              width: 3,
            ),
          ),
          SizedBox(height: 16),
          _isLoading
              ? const AppSkeletonizer(
                  child: Column(
                    children: [
                      SkeletonBox(width: 140, height: 22),
                      SizedBox(height: 8),
                      SkeletonBox(width: 180, height: 14),
                    ],
                  ),
                )
              : Column(
                  children: [
                    Text(
                      _userName ?? 'User',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey[900],
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      _userEmail ?? 'No email',
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.grey[600],
                      ),
                    ),
                  ],
                ),
          SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: () async {
              // Navigate to edit profile screen
              final result = await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => EditProfileScreen(),
                ),
              );

              // Reload user data if profile was updated
              if (result == true) {
                _loadUserData();
              }
            },
            icon: Icon(Icons.edit, size: 18),
            label: Text('Edit Profile'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.brandPrimary,
              foregroundColor: Colors.white,
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              elevation: 0,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Account Information',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: Colors.grey[900],
          ),
        ),
        SizedBox(height: 16),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey[300]!),
          ),
          child: _isLoading
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: AppSkeletonizer(
                    child: Column(
                      children: [
                        SkeletonBox(width: double.infinity, height: 16),
                        SizedBox(height: 16),
                        SkeletonBox(width: double.infinity, height: 16),
                        SizedBox(height: 16),
                        SkeletonBox(width: double.infinity, height: 16),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    _buildInfoRow(Icons.email_outlined, 'Email',
                        _userEmail ?? 'No email'),
                    _buildDivider(),
                    _buildInfoRow(Icons.phone_outlined, 'Phone',
                        _userPhone ?? 'No phone number'),
                    _buildDivider(),
                    _buildInfoRow(Icons.location_on_outlined, 'Address',
                        _userAddress ?? 'No address'),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Padding(
      padding: EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.brandPrimary.withOpacity(0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              icon,
              color: AppColors.brandPrimary,
              size: 20,
            ),
          ),
          SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey[600],
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey[900],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDivider() {
    return Divider(
      height: 1,
      indent: 56,
      endIndent: 16,
      color: Colors.grey[200],
    );
  }

  Widget _buildMenuSection() {
    final alerts = context.watch<NotificationAlertProvider?>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Settings',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: Colors.grey[900],
          ),
        ),
        SizedBox(height: 16),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey[300]!),
          ),
          child: Column(
            children: _menuItems.asMap().entries.map((entry) {
              int index = entry.key;
              Map<String, dynamic> item = entry.value;
              bool isLast = index == _menuItems.length - 1;
              return Column(
                children: [
                  _buildMenuItem(item),
                  if (item['title'] == 'Notifications' &&
                      alerts != null &&
                      alerts.supported) ...[
                    _buildDivider(),
                    _buildNotificationSwitch(alerts),
                  ],
                  if (!isLast) _buildDivider(),
                ],
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildNotificationSwitch(NotificationAlertProvider alerts) {
    final onChanged = alerts.ready && !alerts.busy ? alerts.setEnabled : null;
    return MergeSemantics(
      child: _buildSettingsRow(
        title: 'Pop-up notifications',
        subtitle: alerts.error ??
            (alerts.optedIn && !alerts.enabled
                ? 'Allow notifications in your device settings.'
                : 'Show alerts and play a sound while the app is open.'),
        icon: Icons.notifications_active_outlined,
        onTap: onChanged == null ? null : () => onChanged(!alerts.optedIn),
        trailing: Padding(
          padding: const EdgeInsetsDirectional.only(start: 8),
          child: Switch(
            value: alerts.optedIn,
            onChanged: onChanged,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ),
    );
  }

  Widget _buildMenuItem(Map<String, dynamic> item) {
    final title = item['title'] as String;
    return _buildSettingsRow(
      title: title,
      subtitle: item['subtitle'] as String,
      icon: item['icon'] as IconData,
      trailing: Icon(
        Icons.chevron_right,
        color: Colors.grey[400],
      ),
      onTap: () async {
        final userType =
            _userType ?? (await ApiService.getUserType())?.trim().toLowerCase();

        if (!mounted) return;

        if (userType == 'rider' && _riderRestrictedModules.contains(title)) {
          final messenger = ScaffoldMessenger.of(context);
          messenger.hideCurrentSnackBar();
          messenger.showSnackBar(
            const SnackBar(
              content: Text(
                'This module is not available for rider accounts.',
              ),
              backgroundColor: AppColors.warning,
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }

        // Handle menu item tap
        if (title == 'My Orders') {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => MyOrderScreen(),
            ),
          );
        } else if (title == 'Change Password') {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => ChangePasswordScreen(),
            ),
          );
        } else if (title == 'Shipping Address') {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => ShippingAddressScreen(),
            ),
          );
        } else if (title == 'Notifications') {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => NotificationScreen(),
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$title functionality coming soon!'),
              backgroundColor: AppColors.brandPrimary,
            ),
          );
        }
      },
    );
  }

  Widget _buildSettingsRow({
    required String title,
    required String subtitle,
    required IconData icon,
    required Widget trailing,
    required VoidCallback? onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                padding: EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.brandPrimary.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  icon,
                  color: AppColors.brandPrimary,
                  size: 20,
                ),
              ),
              SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.grey[900],
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey[600],
                      ),
                    ),
                  ],
                ),
              ),
              trailing,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAppUpdateSection() {
    final updater = context.watch<AppUpdateProvider>();
    final release = updater.hasOptionalUpdate ? updater.latest : null;
    final hasUpdate = release != null;
    final currentVersion = updater.currentVersionName;

    final String title;
    final String subtitle;
    if (release != null) {
      title = 'Update available - v${release.versionName}';
      subtitle = [
        if (currentVersion != null) 'Current version v$currentVersion',
        if (release.formattedFileSize.isNotEmpty) release.formattedFileSize,
      ].join(' • ');
    } else {
      title = 'App Version';
      subtitle = currentVersion != null
          ? "v$currentVersion • You're on the latest version"
          : "You're on the latest version";
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'App Update',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: Colors.grey[900],
          ),
        ),
        SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: hasUpdate
                  ? AppColors.brandPrimary.withOpacity(0.4)
                  : Colors.grey[300]!,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.brandPrimary.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      hasUpdate ? Icons.system_update : Icons.verified_outlined,
                      color: AppColors.brandPrimary,
                      size: 20,
                    ),
                  ),
                  SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey[900],
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey[600],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (release?.releaseNotes?.isNotEmpty == true) ...[
                SizedBox(height: 12),
                Text(
                  release!.releaseNotes!,
                  style: TextStyle(fontSize: 13, color: Colors.grey[700]),
                ),
              ],
              if (updater.isDownloading) ...[
                SizedBox(height: 16),
                LinearProgressIndicator(
                  value: updater.progress > 0 ? updater.progress : null,
                  color: AppColors.brandPrimary,
                  backgroundColor: AppColors.brandPrimary.withOpacity(0.1),
                ),
                SizedBox(height: 8),
                Text(
                  'Downloading... ${(updater.progress * 100).toStringAsFixed(0)}%',
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                ),
              ],
              if (updater.error != null && !updater.isDownloading) ...[
                SizedBox(height: 12),
                Text(
                  updater.error!,
                  style: TextStyle(fontSize: 12, color: AppColors.error),
                ),
              ],
              SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: hasUpdate
                    ? ElevatedButton.icon(
                        onPressed:
                            updater.isDownloading ? null : updater.startUpdate,
                        icon: Icon(Icons.download, size: 18),
                        label: Text(
                          updater.isDownloading
                              ? 'Downloading...'
                              : updater.error != null
                                  ? 'Retry'
                                  : 'Update Now',
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.brandPrimary,
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          elevation: 0,
                        ),
                      )
                    : OutlinedButton.icon(
                        onPressed: updater.isChecking
                            ? null
                            : () => updater.checkForUpdate(force: true),
                        icon: updater.isChecking
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Icon(Icons.refresh, size: 18),
                        label: Text(updater.isChecking
                            ? 'Checking...'
                            : 'Check for updates'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.brandPrimary,
                          side: BorderSide(
                            color: AppColors.brandPrimary.withOpacity(0.4),
                          ),
                          padding: EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLogoutButton() {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.error.withOpacity(0.4)),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () async {
            // Show confirmation dialog
            final confirmed = await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: Text('Logout'),
                content: Text('Are you sure you want to logout?'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text('Cancel'),
                  ),
                  ElevatedButton(
                    onPressed: () => Navigator.pop(context, true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.error,
                    ),
                    child: Text('Logout'),
                  ),
                ],
              ),
            );

            if (confirmed == true) {
              // Show loading indicator
              showDialog(
                context: context,
                barrierDismissible: false,
                builder: (context) => Center(
                  child: CircularProgressIndicator(),
                ),
              );

              try {
                await GoogleAuthService.signOutFromGoogle();
                final logoutResult = await ApiService.logout();

                // Dismiss loading indicator
                if (context.mounted) {
                  Navigator.pop(context);
                }

                // Handle result
                if (logoutResult['success'] == true) {
                  // Clear all provider caches
                  if (context.mounted) {
                    context.read<AddressProvider>().clearCache();
                    context.read<CategoryProvider>().clearCache();
                    context.read<ItemsProvider>().clearCache();
                    context.read<NotificationProvider>().clearCache();
                    context.read<OrderStatusProvider>().clearCache();
                    context.read<OrdersProvider>().clearCache();
                    context.read<ShopsProvider>().clearCache();
                  }

                  // Show success message
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content:
                          Text(logoutResult['message'] ?? 'Logout successful!'),
                      backgroundColor: AppColors.success,
                    ),
                  );

                  // Navigate back to login screen
                  if (context.mounted) {
                    Navigator.pushAndRemoveUntil(
                      context,
                      MaterialPageRoute(builder: (context) => LoginScreen()),
                      (route) => false,
                    );
                  }
                } else {
                  // Show error message
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(logoutResult['message'] ??
                          'Logout failed. Please try again.'),
                      backgroundColor: AppColors.error,
                    ),
                  );
                }
              } catch (e) {
                // Dismiss loading indicator if still showing
                if (context.mounted) {
                  Navigator.pop(context);
                }

                // Show error message
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('An error occurred. Please try again.'),
                    backgroundColor: AppColors.error,
                  ),
                );
              }
            }
          },
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 16, horizontal: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.logout,
                  color: AppColors.error,
                ),
                SizedBox(width: 8),
                Text(
                  'Logout',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColors.error,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  bool _shouldShowBottomNavigationBar() {
    if (widget.hideBottomNavigation) return false;
    return _userType == 'rider';
  }

  void _navigateToCustomerHome() {
    if (_userType == 'rider') {
      Navigator.pushReplacement(
        context,
        _createFadeRoute(RiderDashboardScreen()),
      );
      return;
    }

    if (Navigator.canPop(context)) {
      Navigator.pop(context);
      return;
    }

    Navigator.pushReplacement(
      context,
      _createFadeRoute(const CustomerDashboardScreen()),
    );
  }

  PageRoute _createFadeRoute(Widget page) {
    return PageRouteBuilder(
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final curvedAnimation = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curvedAnimation,
          child: ScaleTransition(
            scale:
                Tween<double>(begin: 0.98, end: 1.0).animate(curvedAnimation),
            child: child,
          ),
        );
      },
      transitionDuration: Duration(milliseconds: 150),
      reverseTransitionDuration: Duration(milliseconds: 150),
    );
  }

  Widget _buildBottomNavigationBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          top: BorderSide(color: Colors.grey[300]!),
        ),
      ),
      child: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: (index) {
          setState(() {
            _selectedIndex = index;
          });

          // Handle navigation based on selected index and user type
          if (index == 0) {
            Navigator.pushReplacement(
              context,
              _createFadeRoute(RiderDashboardScreen()),
            );
          } else if (index == 1) {
            Navigator.pushReplacement(
              context,
              _createFadeRoute(RiderDashboardScreen()),
            );
          } else if (index == 2) {
            Navigator.pushReplacement(
              context,
              _createFadeRoute(RiderDashboardScreen()),
            );
          }
        },
        type: BottomNavigationBarType.fixed,
        selectedItemColor: AppColors.brandPrimary,
        unselectedItemColor: Colors.grey[600],
        backgroundColor: Colors.white,
        items: [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            activeIcon: Icon(Icons.home),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.local_shipping_outlined),
            activeIcon: Icon(Icons.local_shipping),
            label: 'Deliveries',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.history_outlined),
            activeIcon: Icon(Icons.history),
            label: 'History',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person_outline),
            activeIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}
