import 'package:flutter/widgets.dart';

import '../replay/masking.dart';

/// Hides [child] in recordings, whatever the mask level. Use it for anything
/// private the SDK cannot recognise, such as a name or an address:
///
/// ```dart
/// AdasaMask(child: Text(user.nationalId))
/// ```
///
/// Taps on it are left out of recordings too.
class AdasaMask extends SingleChildRenderObjectWidget {
  const AdasaMask({super.key, super.child});

  @override
  RenderAdasaMask createRenderObject(BuildContext context) =>
      RenderAdasaMask();
}

/// Shows [child] in recordings, but only with `MaskLevel.custom`, after a
/// review. Password fields, platform views and [AdasaMask] inside it stay
/// hidden.
class AdasaUnmask extends SingleChildRenderObjectWidget {
  const AdasaUnmask({super.key, super.child});

  @override
  RenderAdasaUnmask createRenderObject(BuildContext context) =>
      RenderAdasaUnmask();
}
