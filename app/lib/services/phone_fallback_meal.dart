/// One meal on its way through `PhoneFallbackRelay`.
library;

import 'dart:async';
import 'dart:developer' show log;

import 'package:diet_guard_app/services/claude_relay_client.dart';
import 'package:diet_guard_app/services/claude_relay_wire.dart';
import 'package:diet_guard_app/services/phone_fallback_relay.dart';
import 'package:diet_guard_app/services/phone_meal_estimate.dart';
import 'package:diet_guard_app/services/phone_meal_hints.dart';
import 'package:diet_guard_app/services/phone_meal_note.dart';
import 'package:phone_claude/phone_claude.dart';

/// Whose turn it is.
enum _Turn { pc, withdrawing, phone, over }

// The relay stopped following these; the PC said nothing.
const _noAnswer = {'request vanished', 'connection lost', 'no answer in time'};

/// Follows one request from the PC to the phone. The phone only offers an
/// estimate: the user logs it.
class PhoneFallbackMeal {
  /// Creates it; [onOver] runs when nothing more can happen.
  PhoneFallbackMeal(this._relay, this._request, {required this.onOver});

  final PhoneFallbackRelay _relay;
  final ClaudeRelayRequest _request;

  /// Tells the relay to forget this meal.
  final void Function() onOver;

  late final StreamController<ClaudeRelayEvent> _out =
      StreamController<ClaudeRelayEvent>(onListen: _sendToPc, onCancel: _left);
  StreamSubscription<ClaudeRelayEvent>? _pcEvents;
  final _held = <ClaudeRelayEvent>[];
  Future<bool>? _withdrawal;
  _Turn _turn = _Turn.pc;
  var _userLoggedIt = false;
  var _phoneTried = false;
  String? _hint;

  String get _rid => _request.requestId;

  bool get _mayAskPhone => _turn == _Turn.pc && !_userLoggedIt && !_phoneTried;

  /// What the screen follows.
  Stream<ClaudeRelayEvent> get events => _out.stream;

  void _sendToPc() => _pcEvents = _relay.pc.send(_request).listen(_onPc);

  void _onPc(ClaudeRelayEvent event) {
    if (_turn == _Turn.over) return;
    if (event is ClaudeRelayLogged) {
      unawaited(clearPhoneMealNote(_rid));
      if (_turn == _Turn.phone) unawaited(PhoneClaude.instance.cancel(_rid));
      _relay.stored.remove(_rid);
      return _finish(event);
    }
    if (_turn == _Turn.withdrawing) return _held.add(event);
    if (_turn == _Turn.phone) return; // the withdrawn request "vanished"
    switch (event) {
      case ClaudeRelaySent():
        _relay.stored.add(_rid);
        if (_phoneTried) unawaited(clearPhoneMealNote(_rid));
        _out.add(event);
      case ClaudeRelayQueued():
        _out.add(ClaudeRelayQueued(hint: _hint));
        unawaited(_whenQueued());
      case ClaudeRelayFailed(:final reason, pcOut: true):
        if (kPcGaveUp.contains(reason)) _relay.stored.remove(_rid);
        unawaited(_whenPcIsOut(event));
      case ClaudeRelayLocked():
        unawaited(_whenPcIsOut(event));
      case _:
        _finish(_hinted(event, _hint));
    }
  }

  Future<void> _whenQueued() async {
    for (final wait in _relay.waits) {
      await Future<void>.delayed(wait);
      if (!_mayAskPhone) return;
      final obstacle = await phoneObstacle(photo: _request.photoJpeg != null);
      if (!_mayAskPhone) return;
      if (obstacle != null) {
        final hint = phoneHint(obstacle);
        if (hint != null) _out.add(ClaudeRelayQueued(hint: hint));
        return;
      }
      // A photo is stored only in the request: it stays with the PC.
      if (_request.photoJpeg != null) return;
      if (await _withdraw()) return await _askPhone(withdrawn: true);
    }
  }

  /// The PC will not run this send; an earlier one may still be stored.
  Future<void> _whenPcIsOut(ClaudeRelayEvent event) async {
    if (!_mayAskPhone) return _finish(_hinted(event, _hint));
    final obstacle = await phoneObstacle(photo: _request.photoJpeg != null);
    if (_turn == _Turn.over) return;
    if (_userLoggedIt) return _finish(event);
    if (obstacle != null) return _finish(_hinted(event, phoneHint(obstacle)));
    if (_relay.stored.contains(_rid) && !await _withdraw()) {
      if (_turn == _Turn.over) return;
      return _finish(
        ClaudeRelayFailed(kPcMayHaveIt, hint: phoneHint(kPcMayHaveIt)),
      );
    }
    await _askPhone(withdrawn: false);
  }

  ClaudeRelayEvent _hinted(ClaudeRelayEvent event, String? hint) =>
      event is ClaudeRelayFailed
      ? ClaudeRelayFailed(event.reason, pcOut: event.pcOut, hint: hint)
      : event;

  /// Takes the request back; true hands the meal to the phone.
  Future<bool> _withdraw() async {
    _turn = _Turn.withdrawing;
    final gone = await (_withdrawal = _takeBack());
    if (_turn == _Turn.over) return false;
    // The PC's answer deletes the request too: that is no withdrawal.
    final answered = _held.whereType<ClaudeRelayFailed>().any(
      (event) => !event.pcOut && !_noAnswer.contains(event.reason),
    );
    _turn = _Turn.pc;
    if (gone && !answered) {
      if (!_userLoggedIt) return true;
      _finish(null);
      return false;
    }
    await clearPhoneMealNote(_rid);
    final held = _held.toList();
    _held.clear();
    held.forEach(_onPc);
    if (!_out.hasListener) _finish(null);
    return false;
  }

  Future<bool> _takeBack() async {
    await savePhoneMealNote(_request);
    return await _relay.withdraw(_rid);
  }

  Future<void> _askPhone({required bool withdrawn}) async {
    if (_turn != _Turn.pc || _userLoggedIt) return;
    _turn = _Turn.phone;
    _phoneTried = true;
    _out.add(const ClaudeRelaySent());
    await savePhoneMealNote(_request);
    var claudeAnswered = false;
    try {
      final ask = await phoneMealAsk(_request);
      if (_turn != _Turn.phone) return;
      final answer = await PhoneClaude.instance.ask(ask);
      if (_turn != _Turn.phone) return;
      final meal = parseMealEstimate(answer.data, by: answer.by);
      if (meal != null) return _offer(meal, answer.by);
      claudeAnswered = answer.by == AnsweredBy.phoneClaude;
      _hint = phoneHint(claudeAnswered ? kNoFood : kBadAnswer);
    } on Object catch (error, stackTrace) {
      if (_turn == _Turn.over) return;
      log('phone estimate failed', error: error, stackTrace: stackTrace);
      _hint = error is PhoneClaudeException ? phoneHint(error.code) : null;
      // It may still be at work after it went silent.
      unawaited(PhoneClaude.instance.cancel(_rid));
    }
    if (withdrawn && !claudeAnswered && _turn == _Turn.phone) {
      return await _backToPc();
    }
    _fail();
  }

  /// The phone could not either: the meal waits for the PC again.
  Future<void> _backToPc() async {
    await _pcEvents?.cancel();
    if (_turn != _Turn.phone) return;
    _turn = _Turn.pc;
    _sendToPc();
  }

  /// Ends without an entry. The note stays: the form gets the text back.
  void _fail() =>
      _finish(ClaudeRelayFailed('the phone gave no estimate', hint: _hint));

  /// Never logs a model's numbers. With no screen to check them on, they are
  /// lost, and only the note with the typed text stays.
  void _offer(MealEstimate meal, AnsweredBy by) => _finish(
    ClaudeRelayEstimated(
      requestId: _rid,
      desc: meal.desc,
      nutrition: meal.nutrition,
      components: meal.components,
      by: by,
    ),
  );

  /// The user logged the meal himself. True when no estimate will follow.
  Future<bool> cancel() async {
    _userLoggedIt = true;
    if (_turn == _Turn.withdrawing && await _withdrawal!) return true;
    switch (_turn) {
      case _Turn.pc || _Turn.withdrawing:
        final gone = await _relay.withdraw(_rid);
        if (gone) _finish(null);
        return gone;
      case _Turn.phone:
        _finish(null);
        await PhoneClaude.instance.cancel(_rid);
        return true;
      case _Turn.over:
        return false;
    }
  }

  /// The screen is gone. A request the PC has comes back through the sync;
  /// what the phone began ends as a note.
  void _left() {
    if (_turn == _Turn.pc) _finish(null);
  }

  void _finish(ClaudeRelayEvent? last) {
    if (_turn == _Turn.over) return;
    _turn = _Turn.over;
    if (last != null) _out.add(last);
    unawaited(_pcEvents?.cancel());
    unawaited(_out.close());
    onOver();
  }
}
