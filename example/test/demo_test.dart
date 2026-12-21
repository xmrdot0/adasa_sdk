import 'package:adasa_example/cart.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the cart adds up and empties on checkout', () {
    final cart = Cart()
      ..add(menu[0])
      ..add(menu[0])
      ..add(menu[1]);
    expect(cart.count, 3);
    expect(cart.total, 6 * 2 + 12);

    cart.remove(menu[0]);
    expect(cart.count, 2);

    expect(cart.checkout(), startsWith('A-'));
    expect(cart.lines, isEmpty);
  });
}
