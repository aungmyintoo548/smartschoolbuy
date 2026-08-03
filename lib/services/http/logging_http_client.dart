import 'package:http/http.dart' as http;

import '../../utils/api_logger.dart';

/// An [http.BaseClient] that logs every request and response passing through it.
///
/// Every `http` convenience method (`get`, `post`, `put`, `delete`, `read`, …)
/// and every multipart `client.send(request)` funnels through [send], so
/// overriding this one method captures the full request/response flow for the
/// whole app in a single place. See [ApiLogger] for formatting/redaction.
class LoggingHttpClient extends http.BaseClient {
  LoggingHttpClient(this._inner);

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final stopwatch = Stopwatch()..start();

    ApiLogger.logRequest(request);

    http.StreamedResponse response;
    try {
      response = await _inner.send(request);
    } catch (error) {
      stopwatch.stop();
      ApiLogger.logError(request, error, stopwatch.elapsed);
      rethrow;
    }

    // The response body is a single-subscription stream. Buffer it so we can
    // log it, then hand the caller a fresh stream over the same bytes. This
    // matches what `http.Response`/`Response.fromStream` already do downstream,
    // so it adds no new behavior for callers.
    final bytes = await response.stream.toBytes();
    stopwatch.stop();

    ApiLogger.logResponse(request, response, bytes, stopwatch.elapsed);

    return http.StreamedResponse(
      Stream.value(bytes),
      response.statusCode,
      contentLength: bytes.length,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void close() => _inner.close();
}
