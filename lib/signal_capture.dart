import 'dart:async';
import 'dart:ui' as ui;
import 'sign_samples.dart';
import 'signal_focus.dart';

class SignalSampler {
  int? _lastSeen, _lastSave;
  int _burstUntil = -1;
  final _known = <SignalDirection, String>{};
  final _arrows = <String>{};
  bool _yellow = false;
  String? observe(
    int ms,
    List<SignCandidate> signs,
    SignalFocus focus,
    num? speed,
  ) {
    if (signs.isEmpty) return null;
    final first = _lastSeen == null || ms - _lastSeen! > 2000;
    _lastSeen = ms;
    if (first) {
      _known.clear();
      _arrows.clear();
      _yellow = false;
      _burstUntil = -1;
    }
    final changed = focus.phases.entries.any(
      (e) => _known.containsKey(e.key) && _known[e.key] != e.value,
    );
    _known.addAll(focus.phases);
    final arrows = signs
        .where((s) => s.code.startsWith('GREEN_ARROW_'))
        .map((s) => s.code)
        .toSet();
    final newArrow = arrows.difference(_arrows).isNotEmpty;
    _arrows.removeWhere((code) => !signs.any((s) => s.code == code));
    _arrows.addAll(arrows);
    final yellow = signs.any((s) => s.code.startsWith('RED_YELLOW_SIGNAL'));
    final entering = yellow && !_yellow;
    _yellow = yellow;
    final interval = speed != null && speed.isFinite && speed >= 0 && speed < 3
        ? 10000
        : 1000;
    if (changed || newArrow || entering) _burstUntil = ms + 1000;
    final reason = first
        ? 'first'
        : newArrow
        ? 'arrow'
        : changed
        ? 'change'
        : yellow
        ? 'redYellow'
        : ms <= _burstUntil
        ? 'after'
        : ms - (_lastSave ?? 0) >= interval
        ? (interval == 10000 ? 'waiting' : 'approach')
        : null;
    if (reason != null) _lastSave = ms;
    return reason;
  }
}

class _Shot {
  _Shot(
    this.ms,
    this.image,
    this.signs,
    this.time,
    this.fix,
    this.duration,
    this.light,
  );
  final int ms, duration;
  final ui.Image image;
  final List<SignCandidate> signs;
  final DateTime time;
  final SampleLocation? fix;
  final String light;
}

// Retain only unsaved frames with traffic lights. The writer owns each queued clone.
class SignalCapture {
  SignalCapture(this.store, this.session, this.model, this.onFailure);
  final SignSamples store;
  final String session, model;
  final void Function() onFailure;
  final sampler = SignalSampler();
  final _buffer = <_Shot>[];
  Future<void> _writes = Future.value();
  int _pending = 0, saved = 0, bytes = 0, dropped = 0;
  bool failed = false;

  void add(
    int ms,
    ui.Image? image,
    List<SignCandidate> candidates,
    SignalFocus focus,
    DateTime time,
    SampleLocation? fix,
    int duration,
    String light,
  ) {
    while (_buffer.isNotEmpty && ms - _buffer.first.ms > 2000) {
      _buffer.removeAt(0).image.dispose();
    }
    final signs = candidates.where((s) => isSignal(s.code)).toList();
    if (failed || image == null || signs.isEmpty) return;
    final reason = sampler.observe(ms, signs, focus, fix?['speedKmh'] as num?);
    final shot = _Shot(ms, image.clone(), signs, time, fix, duration, light);
    if (reason == null) {
      _buffer.add(shot);
      return;
    }
    if (reason == 'change' || reason == 'arrow' || reason == 'redYellow') {
      for (final prior in _buffer) {
        _enqueue(prior, 'before');
      }
      _buffer.clear();
    }
    _enqueue(shot, reason);
  }

  void _enqueue(_Shot shot, String reason) {
    final full = reason == 'first' || reason == 'change' || reason == 'arrow';
    if (_pending >= (full ? 16 : 12)) {
      dropped++;
      shot.image.dispose();
      return;
    }
    _pending++;
    _writes = _writes.then((_) async {
      try {
        if (failed) return;
        await store.saveSignal(
          shot.image,
          shot.signs,
          full: full,
          reason: reason,
          session: session,
          started: shot.time,
          location: shot.fix,
          model: model,
          elapsedMs: shot.duration,
          lighting: shot.light,
        );
        saved++;
        bytes += store.lastBytes;
      } catch (_) {
        failed = true;
        onFailure();
      } finally {
        shot.image.dispose();
        _pending--;
      }
    });
  }

  Future<void> close() {
    for (final shot in _buffer) {
      shot.image.dispose();
    }
    _buffer.clear();
    return _writes;
  }
}
