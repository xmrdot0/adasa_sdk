import 'log.dart';

/// The same limits as Nabd, so an app that has both learns one set of rules.
const maxNameLength = 120;
const maxStringLength = 1024;
const maxEventProperties = 50;
const maxProfileProperties = 256;
const maxIdentityLength = 200;
const maxChargedItems = 50;
const maxItemProperties = 20;
const _maxListItems = 100;
const _maxListItemLength = 512;

/// Names of events the SDK makes itself. The first three match Nabd.
const appLaunchedEventName = 'App Launched';
const screenViewedEventName = 'Screen Viewed';
const chargedEventName = 'Charged';
const replayStartedEventName = 'Replay Started';
const replayStoppedEventName = 'Replay Stopped';
const errorEventName = 'Error';
const consentGivenEventName = 'Consent Given';
const consentWithdrawnEventName = 'Consent Withdrawn';
const rotationEventName = 'Rotation';
const backgroundEventName = 'Background';

/// Problems the SDK finds while it records. The plan's names and rules.
const rageTapEventName = 'Rage Tap';
const deadTapEventName = 'Dead Tap';
const uiFreezeEventName = 'UI Freeze';
const rageQuitEventName = 'Rage Quit';

/// Account IDs are part of each user's stored ID, so they are limited to
/// characters that need no encoding there.
bool isValidAccountId(String id) =>
    RegExp(r'^[A-Za-z0-9_.-]{1,64}$').hasMatch(id);

bool isValidEventName(String name) =>
    name.isNotEmpty &&
    name.length <= maxNameLength &&
    !name.startsWith(r'$') &&
    !name.contains('.') &&
    !name.contains(':');

/// The user's ID as a string, or null when it cannot be used.
String? parseIdentity(Object? value) {
  if (value is! String && value is! int) return null;
  final identity = value.toString().trim();
  if (identity.isEmpty || identity.length > maxIdentityLength) return null;
  return identity;
}

/// Keeps the properties that are within the limits and drops the rest.
///
/// Lists of strings are allowed on profiles only.
Map<String, Object> cleanProperties(
  Map<String, Object?> input, {
  required int maxCount,
  bool allowLists = false,
}) {
  final result = <String, Object>{};
  for (final MapEntry(:key, :value) in input.entries) {
    final clean = _cleanValue(value, allowLists: allowLists);
    if (!isValidPropertyKey(key) || clean == null) {
      adasaLog('Property "$key" dropped: unsupported name or value.');
    } else if (result.length == maxCount) {
      adasaLog('Property "$key" dropped: more than $maxCount properties.');
    } else {
      result[key] = clean;
    }
  }
  return result;
}

bool isValidPropertyKey(String key) =>
    key.isNotEmpty &&
    key.length <= maxNameLength &&
    !(key.startsWith('__') && key.endsWith('__')); // Reserved by Firestore.

Object? _cleanValue(Object? value, {required bool allowLists}) {
  return switch (value) {
    String s when s.length <= maxStringLength => s,
    num n when n.isFinite => n,
    bool b => b,
    DateTime d => d.toUtc(),
    List<Object?> l
        when allowLists &&
            l.length <= _maxListItems &&
            l.every((e) => e is String && e.length <= _maxListItemLength) =>
      List<String>.from(l),
    _ => null,
  };
}

/// The items of a charged event.
List<Map<String, Object>> cleanItems(List<Map<String, Object?>> items) => [
  for (final item in items.take(maxChargedItems))
    cleanProperties(item, maxCount: maxItemProperties),
];
