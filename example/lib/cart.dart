import 'package:adasa_sdk/adasa_sdk.dart';
import 'package:flutter/foundation.dart';

class Product {
  const Product(this.id, this.name, this.price, this.emoji);

  final String id;
  final String name;
  final double price;
  final String emoji;
}

const menu = [
  Product('tea', 'Karak tea', 6, '🍵'),
  Product('coffee', 'Saudi coffee', 12, '☕'),
  Product('kunafa', 'Kunafa', 24, '🍰'),
  Product('shawarma', 'Chicken shawarma', 18, '🌯'),
  Product('dates', 'Sukkari dates', 35, '🌴'),
];

/// What the user is buying. Sends the shop's events to Adasa, so they show
/// on the recording's timeline.
class Cart extends ChangeNotifier {
  final _lines = <Product, int>{};

  Map<Product, int> get lines => Map.unmodifiable(_lines);
  int get count => _lines.values.fold(0, (a, b) => a + b);
  double get total =>
      _lines.entries.fold(0, (sum, line) => sum + line.key.price * line.value);

  void add(Product product) {
    _lines.update(product, (n) => n + 1, ifAbsent: () => 1);
    Adasa.recordEvent('Added to Cart', {
      'Product': product.id,
      'Price': product.price,
    });
    notifyListeners();
  }

  void remove(Product product) {
    final n = _lines[product];
    if (n == null) return;
    if (n <= 1) {
      _lines.remove(product);
    } else {
      _lines[product] = n - 1;
    }
    notifyListeners();
  }

  /// A demo: no payment really happens. Returns the order number.
  String checkout() {
    final order = 'A-${DateTime.now().millisecondsSinceEpoch % 100000}';
    Adasa.recordChargedEvent(
      {'Amount': total, 'Currency': 'SAR', 'Order': order},
      [
        for (final MapEntry(key: product, value: n) in _lines.entries)
          {'Product': product.id, 'Price': product.price, 'Quantity': n},
      ],
    );
    _lines.clear();
    notifyListeners();
    return order;
  }
}
