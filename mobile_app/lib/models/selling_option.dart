import '../utils/item_display_price.dart';

class SellingOption {
  const SellingOption._({
    required this.id,
    required this.label,
    required this.price,
    required this.availableQuantity,
    this.regularPrice,
  });

  final int id;
  final String label;
  final double price;
  final int availableQuantity;
  final double? regularPrice;

  static List<SellingOption> forItem({
    Map<String, dynamic>? product,
    Map<String, dynamic>? details,
  }) {
    final source =
        details?.containsKey('selling_options') == true ? details : product;
    final options = source?['selling_options'];
    if (options is! List) return const [];

    final result = <SellingOption>[];
    for (final option in options.whereType<Map>()) {
      final id = int.tryParse(option['id'].toString());
      final label = option['label'];
      final price = ItemDisplayPrice.fromItem(option);
      final amount = price.price;
      if (id == null ||
          label is! String ||
          label.trim().isEmpty ||
          amount == null) {
        continue;
      }
      result.add(SellingOption._(
        id: id,
        label: label.trim(),
        price: amount,
        regularPrice: price.strikethrough,
        availableQuantity:
            int.tryParse(option['available_quantity'].toString()) ?? 0,
      ));
    }
    return result;
  }
}
