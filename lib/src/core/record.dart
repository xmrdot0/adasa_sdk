import 'device_info.dart';

/// The same types as Nabd's records.
enum AdasaRecordType { event, login, profile }

/// One thing to send to the backend, independent of which backend it is.
/// Nabd's record, plus where on the recording it happened.
class AdasaRecord {
  const AdasaRecord({
    required this.id,
    required this.type,
    required this.ts,
    required this.anonId,
    required this.deviceId,
    required this.device,
    this.identity,
    this.name,
    this.props = const {},
    this.items,
    this.session,
    this.replayId,
    this.replayMs,
  });

  /// Unique, so that a retried send is not counted twice.
  final String id;
  final AdasaRecordType type;
  final DateTime ts;

  /// `a-` and 32 hex. New after logout or a change of user.
  final String anonId;

  /// Random, made on first launch and kept until the app is uninstalled.
  final String deviceId;
  final AdasaDeviceInfo device;
  final String? identity;

  /// Event name. Set only for [AdasaRecordType.event].
  final String? name;

  /// Event properties, or profile fields for a login or profile change.
  final Map<String, Object> props;

  /// What was bought, for the "Charged" event.
  final List<Map<String, Object>>? items;

  /// Random ID of the app session (visit) this happened in.
  final String? session;

  /// The recording running when this happened, and how far into it, so the
  /// player can put the event on its timeline.
  final String? replayId;
  final int? replayMs;
}
