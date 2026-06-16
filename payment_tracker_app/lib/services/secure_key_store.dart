// ignore_for_file: dangling_library_doc_comments
/// secure_key_store.dart
///
/// Thin abstraction over flutter_secure_storage that decouples
/// production and test code from the platform-channel dependency.
///
/// Production code uses [FlutterSecureKeyStore].
/// Unit tests use [InMemoryKeyStore] — no platform channels required.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// ── Interface ────────────────────────────────────────────────────

/// Minimal key-value store interface for cryptographic material.
/// All operations are async to stay compatible with platform channels.
abstract interface class SecureKeyStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

// ── Production implementation ─────────────────────────────────────

/// [SecureKeyStore] backed by [FlutterSecureStorage].
///
/// On Android this uses the Android Keystore system (AES-256-GCM
/// hardware-backed encryption where available).
/// On iOS it uses the iOS Keychain.
class FlutterSecureKeyStore implements SecureKeyStore {
  final FlutterSecureStorage _storage;

  const FlutterSecureKeyStore([FlutterSecureStorage storage = const FlutterSecureStorage()])
      : _storage = storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

// ── In-memory implementation (TEST USE ONLY) ─────────────────────

/// Pure-Dart, in-memory [SecureKeyStore] for unit tests.
///
/// Requires no platform channels and therefore runs correctly in
/// the headless `flutter test` harness without any method-channel stubs.
///
/// **Never use this in production code.**
class InMemoryKeyStore implements SecureKeyStore {
  final Map<String, String> _data = {};

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async => _data[key] = value;

  @override
  Future<void> delete(String key) async => _data.remove(key);

  /// Convenience accessor for test assertions.
  String? peek(String key) => _data[key];

  /// Returns true if [key] exists in the in-memory store.
  bool contains(String key) => _data.containsKey(key);

  /// Clears all entries — useful between tests.
  void clear() => _data.clear();
}
