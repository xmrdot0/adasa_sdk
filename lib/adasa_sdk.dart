/// Session replay for Flutter: records what users see and tap in your app,
/// with sensitive data hidden on the device before anything leaves it.
library;

export 'src/adasa.dart' show Adasa;
export 'src/core/region.dart' show AdasaRegion;
export 'src/replay/options.dart' show AdasaOptions, MaskLevel;
export 'src/widgets/adasa_root.dart' show AdasaRoot;
export 'src/widgets/consent_sheet.dart' show defaultConsentTextVersion;
export 'src/widgets/mask_widgets.dart' show AdasaMask, AdasaUnmask;
export 'src/widgets/navigator_observer.dart' show AdasaNavigatorObserver;
