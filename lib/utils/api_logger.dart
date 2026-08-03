import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Centralized, safe, `PrettyDioLogger`-style logger for every outgoing HTTP
/// request and its response.
///
/// All app traffic is routed through `AppHttpClient.instance` (a
/// [http.BaseClient] wrapper), whose single `send()` override calls into this
/// logger — so this is the one place that formats the request/response flow.
///
/// Output looks like:
/// ```
/// ╔╣ Request ║ POST
/// ║  https://school.example/api/webservice/login
/// ╟┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄
/// ║  Headers:
/// ║    content-type: application/json
/// ║    authorization: ***
/// ╟┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄
/// ║  Body:
/// ║    {
/// ║      "email": "a@b.com",
/// ║      "password": "***"
/// ║    }
/// ╚══════════════════════════════════════════════════
/// ```
///
/// Design notes:
/// * Logging is enabled only in non-release builds by default ([enabled]) so
///   production stays silent and leaks nothing.
/// * Sensitive headers (auth tokens, cookies) and body fields (passwords,
///   tokens) are redacted before printing.
/// * JSON bodies are pretty-printed; large or binary bodies are summarized.
class ApiLogger {
  ApiLogger._();

  /// Master switch. Defaults to non-release builds. Set to `false` anywhere
  /// (e.g. from `main()`) to silence logging entirely.
  static bool enabled = !kReleaseMode;

  /// Request/response text bodies longer than this (in characters) are
  /// truncated in the log.
  static int maxBodyLength = 4000;

  /// Width of the box divider lines.
  static const int _boxWidth = 90;

  /// Response bodies larger than this (in bytes) are never decoded to text —
  /// they are summarized as `<N bytes, content-type>` to avoid loading huge
  /// downloads (PDFs, images) into a log line.
  static const int _maxLoggableBytes = 200 * 1024;

  static final String _solidLine = '═' * _boxWidth;
  static final String _dashedLine = '┄' * _boxWidth;

  static const Set<String> _sensitiveHeaders = {
    'authorization',
    'auth-key',
    'cookie',
    'set-cookie',
    'x-api-key',
  };

  static const Set<String> _sensitiveBodyKeys = {
    'password',
    'old_password',
    'new_password',
    'confirm_password',
    'current_password',
    'token',
    'access_token',
  };

  static const List<String> _textContentTypes = [
    'application/json',
    'application/xml',
    'text/',
    'application/x-www-form-urlencoded',
  ];

  /// Logs an outgoing request (line, headers, body).
  static void logRequest(http.BaseRequest request) {
    if (!enabled) return;
    final buffer = StringBuffer()
      ..writeln('╔╣ Request ║ ${request.method}')
      ..writeln('║  ${request.url}');

    if (request.headers.isNotEmpty) {
      buffer.writeln('╟$_dashedLine');
      buffer.writeln('║  Headers:');
      request.headers.forEach((key, value) {
        final shown =
            _sensitiveHeaders.contains(key.toLowerCase()) ? '***' : value;
        buffer.writeln('║    $key: $shown');
      });
    }

    final body = _describeRequestBody(request);
    if (body != null && body.trim().isNotEmpty) {
      buffer.writeln('╟$_dashedLine');
      buffer.writeln('║  Body:');
      for (final line in _formatBody(body)) {
        buffer.writeln('║    $line');
      }
    }

    buffer.write('╚$_solidLine');
    _emit(buffer.toString());
  }

  /// Logs a completed response (status, timing, body/summary).
  static void logResponse(
    http.BaseRequest request,
    http.StreamedResponse response,
    Uint8List bytes,
    Duration elapsed,
  ) {
    if (!enabled) return;
    final buffer = StringBuffer()
      ..writeln(
        '╔╣ Response ║ ${request.method} ║ Status: ${response.statusCode} '
        '║ ${elapsed.inMilliseconds}ms',
      )
      ..writeln('║  ${request.url}')
      ..writeln('╟$_dashedLine')
      ..writeln('║  Body:');

    final contentType = response.headers['content-type'] ?? '';
    if (_isTextContent(contentType) && bytes.length <= _maxLoggableBytes) {
      String decoded;
      try {
        decoded = utf8.decode(bytes);
      } catch (_) {
        decoded = '<${bytes.length} bytes, undecodable>';
      }
      for (final line in _formatBody(decoded)) {
        buffer.writeln('║    $line');
      }
    } else {
      final suffix = contentType.isEmpty ? '' : ', $contentType';
      buffer.writeln('║    <${bytes.length} bytes$suffix>');
    }

    buffer.write('╚$_solidLine');
    _emit(buffer.toString());
  }

  /// Logs a request that failed before a response was received
  /// (socket errors, timeouts, DNS failures).
  static void logError(
    http.BaseRequest request,
    Object error,
    Duration elapsed,
  ) {
    if (!enabled) return;
    final buffer = StringBuffer()
      ..writeln('╔╣ Error ║ ${request.method} ║ ${elapsed.inMilliseconds}ms')
      ..writeln('║  ${request.url}')
      ..writeln('╟$_dashedLine');
    for (final line in error.toString().split('\n')) {
      buffer.writeln('║  $line');
    }
    buffer.write('╚$_solidLine');
    _emit(buffer.toString());
  }

  static String? _describeRequestBody(http.BaseRequest request) {
    if (request is http.Request) {
      return request.body;
    }
    if (request is http.MultipartRequest) {
      final files = request.files
          .map((f) => '${f.field}=${f.filename ?? 'file'} (${f.length} bytes)')
          .toList();
      return 'fields: ${request.fields}\nfiles: $files';
    }
    // Streamed/other request types: nothing safe to read without consuming it.
    return null;
  }

  /// Redacts secrets, pretty-prints JSON, truncates, and splits into lines
  /// ready to be prefixed with the box border.
  static List<String> _formatBody(String raw) {
    var text = _redactBody(raw);
    text = _tryPrettyJson(text);
    if (text.length > maxBodyLength) {
      text = '${text.substring(0, maxBodyLength)}\n'
          '… (${text.length} chars total)';
    }
    return text.split('\n');
  }

  static String _tryPrettyJson(String text) {
    final trimmed = text.trim();
    if (!trimmed.startsWith('{') && !trimmed.startsWith('[')) return text;
    try {
      final decoded = jsonDecode(trimmed);
      return const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {
      return text;
    }
  }

  static String _redactBody(String body) {
    var result = body;
    for (final key in _sensitiveBodyKeys) {
      // JSON form: "key": "value"
      result = result.replaceAllMapped(
        RegExp('("$key"\\s*:\\s*")([^"]*)(")', caseSensitive: false),
        (m) => '${m[1]}***${m[3]}',
      );
      // Map.toString()/query form: key: value  or  key=value
      result = result.replaceAllMapped(
        RegExp('(\\b$key\\s*[:=]\\s*)([^,&}\\n]+)', caseSensitive: false),
        (m) => '${m[1]}***',
      );
    }
    return result;
  }

  static bool _isTextContent(String contentType) {
    final lower = contentType.toLowerCase();
    return _textContentTypes.any(lower.contains);
  }

  static void _emit(String message) {
    // debugPrint prints line-by-line (throttled) so long boxed output isn't
    // dropped by Android logcat's per-line limit.
    if (kDebugMode) {
      debugPrint(message);
    } else {
      developer.log(message, name: 'API');
    }
  }
}
