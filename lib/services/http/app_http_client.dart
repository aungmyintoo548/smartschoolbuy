import 'package:http/http.dart' as http;

import 'logging_http_client.dart';

/// App-wide HTTP client.
///
/// Every network call in the app should go through [AppHttpClient.instance]
/// (instead of the top-level `http.get`/`http.post` helpers, which create a
/// fresh one-shot client per call and cannot be intercepted). Routing through
/// this shared [LoggingHttpClient] gives us one central point that logs all
/// requests and responses.
class AppHttpClient {
  AppHttpClient._();

  /// The shared, logging-enabled client used for all app requests.
  static final http.Client instance = LoggingHttpClient(http.Client());
}
