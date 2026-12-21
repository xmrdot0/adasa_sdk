import 'package:adasa_sdk/adasa_sdk.dart';
import 'package:flutter/material.dart';

import 'cart.dart';
import 'screens.dart';

class DemoApp extends StatefulWidget {
  const DemoApp({super.key});

  @override
  State<DemoApp> createState() => _DemoAppState();
}

class _DemoAppState extends State<DemoApp> {
  final _cart = Cart();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _askOnce());
  }

  /// Recording waits for this answer: `requireConsent` is on by default.
  Future<void> _askOnce() async {
    if (await Adasa.getConsent() == null) await Adasa.showConsentSheet();
  }

  @override
  void dispose() {
    _cart.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Adasa demo',
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF00796B),
        useMaterial3: true,
      ),
      // Named routes name the screens in recordings. "/payment" is hidden
      // whole by its name.
      navigatorObservers: [Adasa.navigatorObserver],
      initialRoute: '/',
      onGenerateRoute: (settings) => MaterialPageRoute<void>(
        settings: settings,
        builder: (_) => switch (settings.name) {
          '/product' => ProductScreen(
            cart: _cart,
            product: settings.arguments! as Product,
          ),
          '/cart' => CartScreen(cart: _cart),
          '/payment' => PaymentScreen(cart: _cart),
          '/done' => DoneScreen(order: settings.arguments! as String),
          '/privacy' => const PrivacyScreen(),
          _ => HomeScreen(cart: _cart),
        },
      ),
    );
  }
}
