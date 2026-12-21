/// Unzipping, which the browser and the Dart VM (tests) do differently.
library;

export 'gunzip_io.dart' if (dart.library.js_interop) 'gunzip_web.dart';
