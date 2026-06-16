// ignore_for_file: dangling_library_doc_comments
/// telemetry_envelope.dart
///
/// Wire-transfer model for the encrypted telemetry payload.
/// This object maps 1:1 to the Zod TelemetryEnvelopeSchema on
/// the backend — field names and base64 encoding are intentional.
///
/// Backend validation constraints (from Zod schema):
///   encryptedData : any valid base64 string, minLen 4
///   iv            : base64, minLen 16 chars (12 raw bytes)
///   authTag       : base64, minLen 24 chars (16 raw bytes)

import 'dart:convert';

/// Immutable, wire-ready representation of an AES-256-GCM
/// encrypted transaction envelope.
///
/// All fields are base64-encoded so the object can be directly
/// serialised to JSON for the POST /api/ingest request body.
class TelemetryEnvelope {
  /// Base64-encoded AES-256-GCM ciphertext.
  /// Contains the full serialised [ParsedSmsData] JSON payload.
  final String encryptedData;

  /// Base64-encoded 12-byte GCM initialisation vector (nonce).
  /// MUST be unique for every encryption operation with the same key.
  /// Raw length: 12 bytes → 16 base64 characters.
  final String iv;

  /// Base64-encoded 16-byte GCM authentication tag.
  /// Used by the recipient to verify ciphertext integrity.
  /// Raw length: 16 bytes → 24 base64 characters.
  final String authTag;

  const TelemetryEnvelope({
    required this.encryptedData,
    required this.iv,
    required this.authTag,
  });

  // ── Serialisation ──────────────────────────────────────────────

  /// Serialises to a JSON map suitable for the POST /api/ingest body.
  Map<String, dynamic> toJson() => {
        'encryptedData': encryptedData,
        'iv': iv,
        'authTag': authTag,
      };

  /// Deserialises from a JSON map (e.g. from an HTTP response).
  factory TelemetryEnvelope.fromJson(Map<String, dynamic> json) =>
      TelemetryEnvelope(
        encryptedData: json['encryptedData'] as String,
        iv: json['iv'] as String,
        authTag: json['authTag'] as String,
      );

  /// Returns the JSON-encoded string for this envelope.
  String toJsonString() => jsonEncode(toJson());

  // ── Byte-level accessors (used in tests) ──────────────────────

  /// Decodes [iv] back to raw bytes.
  List<int> get ivBytes => base64.decode(iv);

  /// Decodes [authTag] back to raw bytes.
  List<int> get authTagBytes => base64.decode(authTag);

  /// Decodes [encryptedData] back to raw bytes.
  List<int> get cipherBytes => base64.decode(encryptedData);

  @override
  String toString() => 'TelemetryEnvelope(iv: $iv, '
      'cipherLen: ${cipherBytes.length}B, '
      'authTagLen: ${authTagBytes.length}B)';
}
