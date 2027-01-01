import 'dart:convert';
import 'package:e_suvozac/sign_proposal.dart';
import 'package:e_suvozac/road_mark.dart';
import 'package:e_suvozac/sign_samples.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:e_suvozac/proposal_review.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Potvrda škole zahteva izbor naselja i čuva smer', (
    tester,
  ) async {
    final mark = RoadMark.fromJson({
      'lat': 46.1,
      'lon': 19.65,
      'kind': 'school',
      'detail': '',
      'checked': '2027-01-01',
      'bearing': 95,
      'sign': 'entry',
    });
    ReviewResult? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showDialog<ReviewResult>(
                  context: ctx,
                  builder: (_) => ProposalReview(SignProposal(mark, 'a', .8)),
                );
              },
              child: const Text('Pregled'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Pregled'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.ensureVisible(find.byType(DropdownButtonFormField<bool>));
    await tester.tap(find.byType(DropdownButtonFormField<bool>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('U naselju').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Potvrdi'));
    await tester.pumpAndSettle();
    expect(result?.accepted?.bearing, 95);
    expect(result?.accepted?.inTown, true);
    expect(result?.accepted?.sign, SchoolSign.entry);
  });
  final now = DateTime.utc(2027);
  final fix = <String, Object?>{
    'latitude': 46.1,
    'longitude': 19.65,
    'accuracyMeters': 8,
    'headingDegrees': 355,
    'speedKmh': 28,
    'fixUtc': now.toIso8601String(),
  };
  SignProposal? read({
    String code = 'RS:II-30',
    int? limit = 30,
    String session = 'a',
    double score = .75,
    SampleLocation changes = const {},
  }) => SignProposal.observe(
    (
      code: code,
      attributes: <String, Object?>{'kmh': limit},
      confidence: score,
      rawText: null,
      box: const Rect.fromLTWH(1, 1, 20, 20),
    ),
    {...fix, ...changes},
    now,
    session,
  );

  test('Odbacuje stare i nepouzdane pozicije, stajanje i nepoznat smer', () {
    for (final entry in <String, Object?>{
      'fixUtc': now.subtract(const Duration(seconds: 4)).toIso8601String(),
      'accuracyMeters': 20,
      'headingDegrees': null,
      'speedKmh': 0,
    }.entries) {
      expect(read(changes: {entry.key: entry.value}), isNull);
    }
    expect(read(limit: null), isNull);
    expect(read(code: 'RED_SIGNAL'), isNull);
  });

  test(
    'Ista vožnja se broji jednom i posle čuvanja, sever prelazi preko 0°',
    () {
      final list = <SignProposal>[];
      expect(read()!.mergeInto(list, []), isTrue);
      list[0] = SignProposal.fromJson(jsonDecode(jsonEncode(list.single)));
      expect(read()!.mergeInto(list, []), isFalse);
      expect(
        read(
          session: 'b',
          score: .9,
          changes: {'headingDegrees': 5, 'latitude': 46.1001},
        )!.mergeInto(list, []),
        isTrue,
      );
      expect(list.single.sessions, 2);
      expect(list.single.score, .9);
      expect(read()!.mergeInto([], [list.single.mark]), isFalse);
    },
  );

  test('Razdvaja različite brojeve, smerove, lokacije i vrste znakova', () {
    final list = <SignProposal>[];
    for (final p in [
      read(),
      read(limit: 50),
      read(changes: {'headingDegrees': 175}),
      read(changes: {'longitude': 19.66}),
      read(code: 'SCHOOL'),
      read(code: 'SCHOOL_END'),
      read(code: 'NO_OVERTAKING'),
      read(code: 'STOP'),
    ]) {
      p!.mergeInto(list, []);
    }
    expect(list.length, 8);
    expect(list[4].mark.sign, SchoolSign.entry);
    expect(list[5].mark.sign, SchoolSign.exit);
    expect(list[6].mark.kind, Kind.noPassing);
    expect(list[7].mark.label, 'STOP');
  });
}
