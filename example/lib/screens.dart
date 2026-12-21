import 'package:adasa_sdk/adasa_sdk.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'cart.dart';

class _CartButton extends StatelessWidget {
  const _CartButton({required this.cart});

  final Cart cart;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: cart,
      builder: (context, _) => IconButton(
        tooltip: 'Cart',
        onPressed: () => Navigator.pushNamed(context, '/cart'),
        icon: Badge.count(
          count: cart.count,
          isLabelVisible: cart.count > 0,
          child: const Icon(Icons.shopping_bag_outlined),
        ),
      ),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.cart});

  final Cart cart;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  var _query = '';

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final product in menu)
        if (product.name.toLowerCase().contains(_query.toLowerCase())) product,
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Adasa Café'),
        actions: [
          IconButton(
            tooltip: 'Privacy',
            onPressed: () => Navigator.pushNamed(context, '/privacy'),
            icon: const Icon(Icons.privacy_tip_outlined),
          ),
          _CartButton(cart: widget.cart),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Every text field is hidden in recordings.
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search the menu',
              border: OutlineInputBorder(),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
          const SizedBox(height: 16),
          for (final product in shown)
            Card(
              child: ListTile(
                leading: Text(
                  product.emoji,
                  style: const TextStyle(fontSize: 28),
                ),
                title: Text(product.name),
                subtitle: Text('${product.price.toStringAsFixed(0)} SAR'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pushNamed(
                  context,
                  '/product',
                  arguments: product,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class ProductScreen extends StatelessWidget {
  const ProductScreen({super.key, required this.cart, required this.product});

  final Cart cart;
  final Product product;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(product.name),
        actions: [_CartButton(cart: cart)],
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              product.emoji,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 96),
            ),
            const SizedBox(height: 16),
            Text(product.name, style: theme.textTheme.headlineSmall),
            Text(
              '${product.price.toStringAsFixed(0)} SAR',
              style: theme.textTheme.titleMedium,
            ),
            const Spacer(),
            FilledButton.icon(
              onPressed: () {
                cart.add(product);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('${product.name} added')),
                );
              },
              icon: const Icon(Icons.add_shopping_cart),
              label: const Text('Add to cart'),
            ),
          ],
        ),
      ),
    );
  }
}

class CartScreen extends StatelessWidget {
  const CartScreen({super.key, required this.cart});

  final Cart cart;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Your cart')),
      body: ListenableBuilder(
        listenable: cart,
        builder: (context, _) {
          if (cart.lines.isEmpty) {
            return const Center(child: Text('Your cart is empty'));
          }
          return Column(
            children: [
              Expanded(
                child: ListView(
                  children: [
                    for (final MapEntry(key: product, value: n)
                        in cart.lines.entries)
                      ListTile(
                        leading: Text(
                          product.emoji,
                          style: const TextStyle(fontSize: 24),
                        ),
                        title: Text(product.name),
                        subtitle: Text('$n × ${product.price.toStringAsFixed(0)} SAR'),
                        trailing: IconButton(
                          tooltip: 'Remove one',
                          onPressed: () => cart.remove(product),
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pushNamed(context, '/payment'),
                    child: Text(
                      'Checkout · ${cart.total.toStringAsFixed(0)} SAR',
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Named "/payment", so recordings show it as one grey block, whatever is on
/// it. Its fields would be hidden anyway.
class PaymentScreen extends StatelessWidget {
  const PaymentScreen({super.key, required this.cart});

  final Cart cart;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Payment')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Total ${cart.total.toStringAsFixed(0)} SAR',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
          const TextField(
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Card number',
              hintText: '4111 1111 1111 1111',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          const Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    labelText: 'MM/YY',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              SizedBox(width: 12),
              Expanded(
                child: TextField(
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'CVV',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () {
              final order = cart.checkout();
              Navigator.pushReplacementNamed(context, '/done', arguments: order);
            },
            child: const Text('Pay (demo)'),
          ),
        ],
      ),
    );
  }
}

class DoneScreen extends StatelessWidget {
  const DoneScreen({super.key, required this.order});

  final String order;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Thank you')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.check_circle, size: 72, color: Colors.green),
            const SizedBox(height: 16),
            Text('Order $order placed'),
            const SizedBox(height: 24),
            OutlinedButton(
              onPressed: () =>
                  Navigator.popUntil(context, (route) => route.isFirst),
              child: const Text('Back to the menu'),
            ),
          ],
        ),
      ),
    );
  }
}

/// What a user and a tester can control. The profile shows how sensitive text
/// is hidden: turn on the mask overlay to see it.
class PrivacyScreen extends StatefulWidget {
  const PrivacyScreen({super.key});

  @override
  State<PrivacyScreen> createState() => _PrivacyScreenState();
}

class _PrivacyScreenState extends State<PrivacyScreen> {
  bool? _consent;
  var _overlay = false;
  var _signedIn = false;
  String? _link;

  @override
  void initState() {
    super.initState();
    Adasa.getConsent().then((value) {
      if (mounted) setState(() => _consent = value);
    });
  }

  Future<void> _setConsent(bool value) async {
    await Adasa.setConsent(value);
    setState(() => _consent = value);
  }

  Future<void> _showLink() async {
    final link = await Adasa.getReplayUrl() ?? await Adasa.getReplayId();
    setState(() => _link = link ?? 'Nothing is being recorded');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy')),
      body: ListView(
        children: [
          SwitchListTile(
            title: const Text('Record my sessions'),
            subtitle: const Text('Helps us find and fix problems'),
            value: _consent ?? false,
            onChanged: _setConsent,
          ),
          if (kDebugMode)
            SwitchListTile(
              title: const Text('Show what is hidden'),
              subtitle: const Text('Debug builds only. Never recorded.'),
              value: _overlay,
              onChanged: (value) {
                Adasa.showMaskOverlay(value);
                setState(() => _overlay = value);
              },
            ),
          ListTile(
            title: Text(_signedIn ? 'Log out' : 'Log in as Sara'),
            leading: const Icon(Icons.person_outline),
            onTap: () {
              if (_signedIn) {
                Adasa.logout();
              } else {
                Adasa.onUserLogin({'Identity': 'demo-42', 'Plan': 'Gold'});
              }
              setState(() => _signedIn = !_signedIn);
            },
          ),
          const Divider(),
          const ListTile(
            title: Text('Sara Ahmed'),
            // Recognised as a phone number and an email: hidden.
            subtitle: Text('0501234567 · sara@example.com'),
          ),
          const ListTile(
            title: Text('Delivery address'),
            // The SDK cannot recognise an address, so the app hides it.
            subtitle: AdasaMask(child: Text('King Fahd Road, Riyadh 12345')),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.link),
            title: const Text('Link to this moment of the recording'),
            subtitle: _link == null ? null : SelectableText(_link!),
            onTap: _showLink,
            onLongPress: _link == null
                ? null
                : () => Clipboard.setData(ClipboardData(text: _link!)),
          ),
          ListTile(
            leading: const Icon(Icons.bug_report_outlined),
            title: const Text('Throw an error'),
            subtitle: const Text('It shows on the recording\'s timeline'),
            onTap: () => throw StateError('Demo error from the privacy screen'),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Delete recordings on this phone'),
            onTap: () async {
              await Adasa.deleteLocalData();
              setState(() => _consent = null);
            },
          ),
        ],
      ),
    );
  }
}
