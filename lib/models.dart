class Product {
  final int id; // 0 = not saved yet
  final String barcode, name, genericName, manufacturer;
  final double price, taxRate;
  final int reorderLevel;
  final bool requiresRx, controlled;

  const Product({
    this.id = 0,
    required this.barcode,
    required this.name,
    this.genericName = '',
    this.manufacturer = '',
    required this.price,
    this.taxRate = 0,
    this.reorderLevel = 10,
    this.requiresRx = false,
    this.controlled = false,
  });

  factory Product.fromMap(Map<String, Object?> m) => Product(
        id: m['id'] as int,
        barcode: m['barcode'] as String,
        name: m['name'] as String,
        genericName: (m['generic_name'] ?? '') as String,
        manufacturer: (m['manufacturer'] ?? '') as String,
        price: (m['price'] as num).toDouble(),
        taxRate: (m['tax_rate'] as num).toDouble(),
        reorderLevel: m['reorder_level'] as int,
        requiresRx: (m['requires_rx'] as int) == 1,
        controlled: (m['controlled'] as int) == 1,
      );
}

class CartItem {
  final Product product;
  int qty;
  CartItem(this.product, this.qty);
}
