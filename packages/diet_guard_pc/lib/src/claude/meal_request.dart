/// What the phone sends with "send to Claude": the rules of its body.
///
/// The contract is docs/DOCS-claude-relay.md.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:python_compat/python_compat.dart';
import 'package:uuid/uuid.dart';

/// The most characters of a typed meal.
const int kTextMax = 2000;

/// The most base64 characters of a photo.
const int kPhotoMax = 600000;

/// How long a request waits for the PC.
const Duration kRequestExpiry = Duration(hours: 24);

const _entryNamespace = '5d9c1a40-6f0e-5c3e-9b57-d1e7a3c0b2f4';
final RegExp _base64 = RegExp(r'^[A-Za-z0-9+/]*={0,2}$');

/// The id of the meal that the request [rid] logs.
String entryIdOf(String rid) => const Uuid().v5(_entryNamespace, rid);

/// A body that breaks the contract.
class BadRequest implements Exception {
  /// Creates it with the rule that was broken.
  const new(this.message);

  /// For the log.
  final String message;
}

/// One meal to estimate.
class MealRequest {
  new _(this.text, this.photo, this.slot, {required this.isDue});

  /// Reads [body]; throws [BadRequest].
  factory from(Map<String, Object?> body) {
    final text = _textOf(body['text']);
    final photo = _photoOf(body['photo_jpeg_b64']);
    if (text == null && photo == null) {
      throw const BadRequest('neither text nor photo');
    }
    final slot = body['client_slot_min'];
    if (slot is! int || slot < 0 || slot >= 24 * 60) {
      throw const BadRequest('client_slot_min must be an int in 0..1439');
    }
    return switch (body['mode']) {
      'due' => MealRequest._(text, photo, slot, isDue: true),
      'normal' => MealRequest._(text, photo, slot, isDue: false),
      _ => throw const BadRequest("mode must be 'due' or 'normal'"),
    };
  }

  /// The meal as typed.
  final String? text;

  /// The photo, a JPEG.
  final Uint8List? photo;

  /// The slot that the phone would take, as a minute of the day.
  final int slot;

  /// Whether the meal is for the oldest due slot, and not for [slot].
  final bool isDue;

  static String? _textOf(Object? value) {
    if (value == null) return null;
    if (value is! String) throw const BadRequest('text is not a string');
    final text = pythonStrip(value);
    if (text.isEmpty || text.runes.length > kTextMax) {
      throw const BadRequest('text must be 1..$kTextMax characters');
    }
    return text;
  }

  static Uint8List? _photoOf(Object? value) {
    if (value == null) return null;
    if (value is! String || value.length > kPhotoMax) {
      throw const BadRequest(
        'photo_jpeg_b64 is not a base64 string within the size cap',
      );
    }
    final Uint8List bytes;
    try {
      if (!_base64.hasMatch(value)) throw const FormatException();
      bytes = base64.decode(value);
    } on FormatException {
      throw const BadRequest('photo_jpeg_b64 is not valid base64');
    }
    if (bytes.length < 2 || bytes[0] != 0xff || bytes[1] != 0xd8) {
      throw const BadRequest('photo_jpeg_b64 is not a JPEG');
    }
    return bytes;
  }
}

/// Whether a request of the server time [created] is too old at [now]; one
/// without a time is.
bool isExpired(Object? created, DateTime now) =>
    created is! num ||
    now.millisecondsSinceEpoch - created > kRequestExpiry.inMilliseconds;
