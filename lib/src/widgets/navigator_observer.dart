import 'package:flutter/widgets.dart';

import '../replay/surface.dart';

/// Names screens from their routes: `MaterialApp(navigatorObservers:
/// [Adasa.navigatorObserver])`.
///
/// A route needs a name (`RouteSettings.name`, a named route or a go_router
/// route name); call `Adasa.tagScreen` for the others. Dialogs and sheets are
/// not screens. An observer serves one navigator, so make another
/// `AdasaNavigatorObserver()` for each nested navigator.
class AdasaNavigatorObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _show(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) _show(previousRoute);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _show(newRoute);

  void _show(Route<dynamic>? route) {
    if (route is! PageRoute) return;
    final name = route.settings.name;
    if (name == null || name.isEmpty) return;
    adasaScreenListener?.call(name);
  }
}
