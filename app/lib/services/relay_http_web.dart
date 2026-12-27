/// The relay's HTTP client in the browser, which tells nothing about a
/// failed call.
library;

import 'package:http/http.dart' as http;

/// The browser's client.
http.Client relayHttpClient() => http.Client();

/// Always false: the request may have been stored.
bool neverConnected(Object error) => false;
