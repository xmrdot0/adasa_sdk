import 'dart:io';

import 'package:adasa_sdk/src/core/version.dart';
import 'package:flutter_test/flutter_test.dart';

/// Firebase is temporary. These keep it replaceable, as in Nabd.
void main() {
  test('only the Firebase folder knows about Firebase', () {
    const home = 'lib/src/backend/firebase/';
    const chooser = 'lib/src/backend/connect.dart';
    final offenders = <String>[];
    final files = Directory('lib').listSync(recursive: true).whereType<File>();
    for (final file in files) {
      final path = file.path.replaceAll(r'\', '/');
      if (!path.endsWith('.dart') || path.startsWith(home)) continue;
      for (final line in file.readAsLinesSync()) {
        if (!line.startsWith('import ') && !line.startsWith('export ')) {
          continue;
        }
        final firebase = line.contains(RegExp('package:(firebase|cloud_)'));
        final implementation = line.contains('firebase/') && path != chooser;
        if (firebase || implementation) offenders.add('$path: $line');
      }
    }

    expect(offenders, isEmpty);
  });

  test('recording code does not depend on widgets of the app', () {
    // The recorder talks to AdasaRoot through CaptureSurface only.
    final offenders = <String>[];
    final files = Directory(
      'lib/src/replay',
    ).listSync(recursive: true).whereType<File>();
    for (final file in files) {
      for (final line in file.readAsLinesSync()) {
        if (line.startsWith('import ') && line.contains('widgets/')) {
          offenders.add('${file.path}: $line');
        }
      }
    }

    expect(offenders, isEmpty);
  });

  test('the version sent with events is the package version', () {
    expect(
      File('pubspec.yaml').readAsLinesSync(),
      contains('version: $adasaSdkVersion'),
    );
  });
}
