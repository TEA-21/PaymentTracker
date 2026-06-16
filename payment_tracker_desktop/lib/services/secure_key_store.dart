// ignore_for_file: dangling_library_doc_comments
/// secure_key_store.dart — Storage abstraction (mirrors mobile)
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class SecureKeyStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class FlutterSecureKeyStore implements SecureKeyStore {
  static const _storage = FlutterSecureStorage();

  @override Future<String?> read(String key) => _storage.read(key: key);
  @override Future<void> write(String key, String value) => _storage.write(key: key, value: value);
  @override Future<void> delete(String key) => _storage.delete(key: key);
}

/// In-memory store — unit test use only.
class InMemoryKeyStore implements SecureKeyStore {
  final Map<String, String> _d = {};
  @override Future<String?> read(String key) async => _d[key];
  @override Future<void> write(String key, String value) async => _d[key] = value;
  @override Future<void> delete(String key) async => _d.remove(key);
  String? peek(String key) => _d[key];
}
