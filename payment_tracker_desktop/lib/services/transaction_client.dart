// ignore_for_file: dangling_library_doc_comments
/// transaction_client.dart
///
/// HTTP client for:
///   GET  /api/transactions       — encrypted payload retrieval
///   PATCH /api/transactions/:id  — category override persistence

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';
import '../models/transaction_record.dart';

// ── Result types ──────────────────────────────────────────────────

sealed class FetchResult { const FetchResult(); }
final class FetchSuccess extends FetchResult {
  final List<TransactionRecord> records;
  final int total;
  const FetchSuccess(this.records, this.total);
}
final class FetchFailure extends FetchResult {
  final String reason;
  const FetchFailure(this.reason);
}

sealed class AckResult   { const AckResult(); }
final class AckSuccess   extends AckResult { final int deleted; const AckSuccess(this.deleted); }
final class AckFailure   extends AckResult { final String reason; const AckFailure(this.reason); }

sealed class PatchResult { const PatchResult(); }
final class PatchSuccess extends PatchResult { const PatchSuccess(); }
final class PatchFailure extends PatchResult {
  final String reason;
  const PatchFailure(this.reason);
}


// ── Client ────────────────────────────────────────────────────────

class TransactionClient {
  final http.Client _http;

  TransactionClient({http.Client? client}) : _http = client ?? http.Client();

  // ── GET /api/transactions ─────────────────────────────────────

  Future<FetchResult> fetchPage({int page = 1}) async {
    final uri = Uri.parse(AppConfig.transactionsEndpoint)
        .replace(queryParameters: {
      'page':  '$page',
      'limit': '${AppConfig.pageSize}',
    });

    try {
      final response = await _http
          .get(uri, headers: {'Accept': 'application/json'})
          .timeout(AppConfig.requestTimeout);

      if (response.statusCode == 200) {
        final body  = jsonDecode(response.body) as Map<String, dynamic>;
        final data  = (body['data'] as List<dynamic>)
            .map((j) => TransactionRecord.fromJson(j as Map<String, dynamic>))
            .toList();
        final total = (body['pagination']['total'] as int?) ?? data.length;
        return FetchSuccess(data, total);
      }
      return FetchFailure('HTTP ${response.statusCode}: ${response.reasonPhrase}');
    } on SocketException catch (e) {
      return FetchFailure('Network error: ${e.message}');
    } on TimeoutException {
      return FetchFailure('Request timed out');
    } catch (e) {
      debugPrint('[client] Unexpected: $e');
      return FetchFailure('Unexpected: $e');
    }
  }

  // ── PATCH /api/transactions/:id ───────────────────────────────

  /// Persists a category override to the SQLite backend.
  /// Returns [PatchSuccess] on 200, [PatchFailure] otherwise.
  /// Never throws — safe to call from UI callbacks.
  Future<PatchResult> patchCategory(String id, String category) async {
    final uri = Uri.parse(AppConfig.transactionPatchEndpoint(id));

    try {
      final response = await _http
          .patch(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Accept':       'application/json',
            },
            body: jsonEncode({'category': category}),
          )
          .timeout(AppConfig.requestTimeout);

      if (response.statusCode == 200) return const PatchSuccess();
      return PatchFailure('HTTP ${response.statusCode}: ${response.reasonPhrase}');
    } on SocketException catch (e) {
      return PatchFailure('Network error: ${e.message}');
    } on TimeoutException {
      return PatchFailure('Patch timed out');
    } catch (e) {
      debugPrint('[client] patchCategory error: $e');
      return PatchFailure('Unexpected: $e');
    }
  }

  // ── DELETE /api/transactions/bulk ──────────────────────────────

  /// Post-decryption archival call: purges successfully decrypted
  /// ciphertext records from the server to minimise the stored attack surface.
  Future<AckResult> acknowledgeRecords(List<String> ids) async {
    if (ids.isEmpty) return const AckSuccess(0);
    final uri = Uri.parse('${AppConfig.transactionsEndpoint}/bulk');
    try {
      final response = await _http
          .delete(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Accept':       'application/json',
            },
            body: jsonEncode({'ids': ids}),
          )
          .timeout(AppConfig.requestTimeout);
      if (response.statusCode == 200) {
        final body    = jsonDecode(response.body) as Map<String, dynamic>;
        final deleted = (body['deleted'] as int?) ?? 0;
        return AckSuccess(deleted);
      }
      return AckFailure('HTTP ${response.statusCode}');
    } on SocketException catch (e) {
      return AckFailure('Network error: ${e.message}');
    } on TimeoutException {
      return AckFailure('Ack timed out');
    } catch (e) {
      debugPrint('[client] acknowledgeRecords error: $e');
      return AckFailure('Unexpected: $e');
    }
  }


}
