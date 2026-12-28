import 'package:flutter/material.dart';

import '../constants/constants.dart';
import '../models/selling_option.dart';
import '../utils/price_format.dart';

class SellingOptionCards extends StatelessWidget {
  const SellingOptionCards({
    super.key,
    required this.options,
    this.selectedId,
    this.onSelected,
  });

  final List<SellingOption> options;
  final int? selectedId;
  final ValueChanged<int>? onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Selling options',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in options) _buildCard(option),
          ],
        ),
      ],
    );
  }

  Widget _buildCard(SellingOption option) {
    const radius = BorderRadius.all(Radius.circular(10));
    final selected = option.id == selectedId;
    final soldOut = option.availableQuantity <= 0;
    final accent = soldOut ? Colors.grey.shade700 : AppColors.brandPrimary;
    final onTap = onSelected;
    return Semantics(
      button: onTap != null,
      selected: selected,
      child: Material(
        color: selected ? const Color(0xFFEFF2FB) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: selected ? AppColors.brandPrimary : Colors.grey.shade300,
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: soldOut || onTap == null ? null : () => onTap(option.id),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 120, minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    option.label,
                    style:
                        TextStyle(color: accent, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    formatPeso(option.price),
                    style:
                        TextStyle(color: accent, fontWeight: FontWeight.w800),
                  ),
                  if (soldOut)
                    Text('Sold out',
                        style: TextStyle(color: accent, fontSize: 12)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
