@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Firebase is temporary. This keeps it replaceable.
void main() {
  test('only the Firebase folder knows about Firebase', () {
    const home = 'lib/data/firebase/';
    const chooser = 'lib/data/connect.dart';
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

  test('screens and widgets hold no playback logic', () {
    // Reading files and timing playback belongs in lib/replay/.
    final offenders = <String>[];
    for (final folder in ['lib/screens', 'lib/widgets']) {
      final files = Directory(
        folder,
      ).listSync(recursive: true).whereType<File>();
      for (final file in files) {
        final text = file.readAsStringSync();
        if (text.contains('decodeSegment(') || text.contains('Timer.')) {
          offenders.add(file.path);
        }
      }
    }
    expect(offenders, isEmpty);
  });
}
