import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../constants/constants.dart';

class OrderRequestMaintenanceDialog extends StatelessWidget {
  const OrderRequestMaintenanceDialog({super.key, this.message});

  final String? message;

  static Future<void> show(BuildContext context, {String? message}) async {
    if (ModalRoute.isCurrentOf(context) == false) return;
    await showDialog<void>(
      context: context,
      builder: (_) => OrderRequestMaintenanceDialog(message: message),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      backgroundColor: AppColors.surfaceMuted,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      icon: SvgPicture.asset(
        'assets/icons/Klasmeyt_Maintenance.svg',
        width: 106,
        height: 121,
        excludeFromSemantics: true,
      ),
      title: const Text(
        'Order placement is temporarily paused',
        textAlign: TextAlign.center,
      ),
      content: Text(
        message ??
            'Checkout is temporarily paused for maintenance. Please try again later.',
        textAlign: TextAlign.center,
      ),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(
            foregroundColor: AppColors.brandPrimary,
            minimumSize: const Size(64, 48),
          ),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
