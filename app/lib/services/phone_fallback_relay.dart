/// The PC first, then the phone: Claude there, or its small model.
///
/// Wraps the relay to the PC. The phone is asked only when the PC certainly
/// will not run the request: it was never stored, the PC gave up on it, or it
/// was withdrawn. Whoever answers, the entry's id comes from the request's, so
/// a later sync can only find the same meal, never a second one.
library;

import 'dart:async';

import 'package:diet_guard_app/services/claude_relay_client.dart';
import 'package:diet_guard_app/services/phone_fallback_meal.dart';
import 'package:diet_guard_app/services/phone_meal_note.dart';
import 'package:flutter/foundation.dart';

/// Sends meals to the PC, and to the phone's own models when the PC is away.
class PhoneFallbackRelay implements ClaudeRelayClient {
  /// Creates the relay around [pc].
  PhoneFallbackRelay(
    this.pc, {
    this.waits = const [
      Duration(seconds: 3),
      Duration(seconds: 10),
      Duration(seconds: 30),
    ],
  });

  /// The relay to the PC.
  final ClaudeRelayClient pc;

  /// How long to wait before each try to withdraw a request that nobody
  /// claimed. After the last one it stays with the PC.
  final List<Duration> waits;

  /// Requests that may be stored on the relay. One of them needs a withdrawal
  /// before the phone may run it, also when a second send never got out.
  final Set<String> stored = {};

  final _meals = <String, PhoneFallbackMeal>{};

  @override
  Stream<ClaudeRelayEvent> send(ClaudeRelayRequest request) {
    final rid = request.requestId;
    late final PhoneFallbackMeal meal;
    meal = PhoneFallbackMeal(
      this,
      request,
      onOver: () {
        if (identical(_meals[rid], meal)) _meals.remove(rid);
      },
    );
    _meals[rid] = meal;
    return meal.events;
  }

  @override
  Future<void> warmUp() => pc.warmUp();

  @override
  Future<bool> cancel(String requestId) async {
    await clearPhoneMealNote(requestId);
    final meal = _meals[requestId];
    return meal == null ? await withdraw(requestId) : await meal.cancel();
  }

  /// Takes [requestId] back from the PC; false when the PC may have it.
  Future<bool> withdraw(String requestId) async {
    final gone = await pc.cancel(requestId);
    if (gone) stored.remove(requestId);
    return gone;
  }
}

/// [pc] with the phone behind it, where claude-phone can be: on Android.
ClaudeRelayClient withPhoneFallback(ClaudeRelayClient pc) =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
    ? PhoneFallbackRelay(pc)
    : pc;
