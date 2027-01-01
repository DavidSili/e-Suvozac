import 'package:latlong2/latlong.dart';
import 'road_mark.dart';
import 'sign_samples.dart';
import 'sign_position.dart';

class SignProposal {
  SignProposal(
    this.mark,
    this.session,
    this.score, {
    this.sessions = 1,
    this.passes = const [],
  });
  final List<SignPass> passes;
  late final agreement = combinePositions(passes);
  LatLng get point => agreement?.point ?? mark.point;
  final RoadMark mark;
  final String session;
  final double? score;
  final int sessions;

  Map<String, dynamic> toJson() => {
    'mark': mark.toJson(),
    'session': session,
    'score': score,
    'sessions': sessions,
    'passes': passes.map((p) => p.toJson()).toList(),
  };

  factory SignProposal.fromJson(Map<String, dynamic> data) => SignProposal(
    RoadMark.fromJson(data['mark']),
    data['session'],
    (data['score'] as num?)?.toDouble(),
    sessions: data['sessions'],
    passes: [for (final p in data['passes'] ?? []) SignPass.fromJson(p)],
  );

  static SignProposal? observe(
    SignCandidate sign,
    SampleLocation fix,
    DateTime time,
    String session,
  ) {
    final stamp = DateTime.tryParse(fix['fixUtc'] as String? ?? '');
    final heading = (fix['headingDegrees'] as num?)?.toDouble();
    final accuracy = fix['accuracyMeters'] as num?;
    final speed = fix['speedKmh'] as num?;
    final lat = fix['latitude'] as num?, lon = fix['longitude'] as num?;
    if (stamp == null ||
        time.isBefore(stamp) ||
        time.difference(stamp) > const Duration(seconds: 3) ||
        heading == null ||
        !heading.isFinite ||
        heading < 0 ||
        heading >= 360 ||
        accuracy == null ||
        !accuracy.isFinite ||
        accuracy <= 0 ||
        accuracy > 15 ||
        speed == null ||
        !speed.isFinite ||
        speed < 6 ||
        lat == null ||
        lon == null ||
        !lat.isFinite ||
        !lon.isFinite ||
        lat.abs() > 90 ||
        lon.abs() > 180) {
      return null;
    }
    final kind = switch (sign.code) {
      'RS:II-30' => Kind.limit,
      'NO_OVERTAKING' => Kind.noPassing,
      'SCHOOL' || 'SCHOOL_END' => Kind.school,
      'STOP' => Kind.other,
      _ => null,
    };
    if (kind == null) return null;
    final value = sign.attributes['kmh'];
    if (kind == Kind.limit && (value is! int || value < 5 || value > 130)) {
      return null;
    }
    final school = switch (sign.code) {
      'SCHOOL' => SchoolSign.entry,
      'SCHOOL_END' => SchoolSign.exit,
      _ => null,
    };
    return SignProposal(
      RoadMark(
        LatLng(lat.toDouble(), lon.toDouble()),
        kind,
        kind == Kind.limit
            ? '$value'
            : kind == Kind.other
            ? 'STOP'
            : '',
        time,
        bearing: heading,
        sign: school,
      ),
      session,
      sign.confidence,
    );
  }

  SignProposal sampled(SignFrame first, [SignFrame? last]) => SignProposal(
    mark,
    session,
    (last?.score ?? -1) > (score ?? -1) ? last!.score : score,
    passes: [SignPass(session, first, last)],
  );

  bool matches(RoadMark other) {
    if (mark.kind != other.kind || mark.sign != other.sign) return false;
    if ((mark.kind == Kind.limit || mark.kind == Kind.other) &&
        mark.detail != other.detail) {
      return false;
    }
    if (other.bearing != null &&
        ((mark.bearing! - other.bearing! + 180) % 360 - 180).abs() > 35) {
      return false;
    }
    return const Distance()(mark.point, other.point) <= 35 ||
        const Distance()(point, other.point) <= 15;
  }

  // A continuous stream of frames counts as one camera session.
  bool mergeInto(List<SignProposal> proposals, List<RoadMark> confirmed) {
    if (confirmed.any(matches)) return false;
    final i = proposals.indexWhere((p) => p.matches(mark));
    if (i < 0) {
      proposals.add(this);
      return true;
    }
    final old = proposals[i];
    final same = old.session == session;
    final history = [...old.passes];
    final index = history.indexWhere((p) => p.session == session);
    if (same && passes.isEmpty) return false;
    if (passes.isNotEmpty) {
      final current = passes.single;
      if (index >= 0) {
        if (current.weight <= history[index].weight) return false;
        history[index] = current;
      } else {
        history.add(current);
        if (history.length > 12) history.removeAt(0);
      }
    }
    final next = SignProposal(
      old.mark,
      session,
      (score ?? -1) > (old.score ?? -1) ? score : old.score,
      sessions: old.sessions + (same ? 0 : 1),
      passes: history,
    );
    if (confirmed.any(next.matches)) {
      proposals.removeAt(i);
    } else {
      proposals[i] = next;
    }
    return true;
  }
}
