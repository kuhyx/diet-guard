/// The relay's HTTP client on Android, and what a failed call tells.
library;

import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// A client that gives up connecting after 8 s: the user stands at a meal.
http.Client relayHttpClient() =>
    IOClient(HttpClient()..connectionTimeout = const Duration(seconds: 8));

/// Whether [error] means that no connection was made, so nothing was stored.
///
/// By message, not by errno: a read on an open connection can also end with
/// "no route to host", long after the request was stored.
bool neverConnected(Object error) =>
    error is SocketException &&
    (error.message.startsWith('Failed host lookup') ||
        error.message.startsWith('Connection failed') ||
        error.message.startsWith('Connection refused') ||
        error.message.startsWith('HTTP connection timed out'));
