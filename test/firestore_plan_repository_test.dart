import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fitcheck/planner/firestore_plan_repository.dart';
import 'package:fitcheck/planner/plan.dart';
import 'package:flutter_test/flutter_test.dart';

import 'firestore_outfit_repository_test.dart' show MemoryFirestore;

void main() {
  late MemoryFirestore database;
  late FirestorePlanRepository repository;
  const path = 'users/owner/plans/church-plan';
  // Stored with nanoseconds a DateTime cannot hold on every platform.
  final storedCreatedAt = Timestamp(1790000000, 123456789);

  Plan churchPlan({
    Iterable<String> skipDates = const [],
    DateTime? createdAt,
  }) => Plan(
    id: 'church-plan',
    occasionId: 'church',
    startDate: DateTime(2026, 10, 11),
    repeat: PlanRepeat.weekly,
    weekdays: const [DateTime.sunday],
    shoesId: 'sneakers',
    skipDates: skipDates,
    createdAt: createdAt,
  );

  setUp(() {
    database = MemoryFirestore();
    repository = FirestorePlanRepository('owner', database: database);
  });

  test(
    'restoring a deleted plan re-creates it with its creation time',
    () async {
      // The plan as read before "Every Sunday" deleted it; no document remains.
      final plan = churchPlan(createdAt: storedCreatedAt.toDate());

      await repository.restore(plan);

      expect(database.documents[path], {
        ...plan.toMap(),
        'createdAt': Timestamp.fromDate(plan.createdAt!),
      });
      expect(database.commits, 1);
    },
  );

  test('a deleted plan without a creation time gets the server time', () async {
    await repository.restore(churchPlan());

    expect(
      database.documents[path]!['createdAt'],
      Timestamp.fromDate(database.serverTime),
    );
    expect(
      Plan.fromMap('church-plan', database.documents[path]!).toMap(),
      churchPlan().toMap(),
    );
  });

  test('restoring a skipped day updates the plan and keeps its stored '
      'creation time', () async {
    final plan = churchPlan(createdAt: storedCreatedAt.toDate());
    // After "Only this day": the plan still exists, with the day skipped.
    database.documents[path] = {
      ...churchPlan(skipDates: ['2026-10-11']).toMap(),
      'createdAt': storedCreatedAt,
    };

    await repository.restore(plan);

    expect(database.documents[path]!['skipDates'], isEmpty);
    // The exact stored value, not one converted back from a DateTime.
    expect(database.documents[path]!['createdAt'], same(storedCreatedAt));
    expect(database.documents[path], {
      ...plan.toMap(),
      'createdAt': storedCreatedAt,
    });
  });

  test('an invalid plan is rejected before anything is written', () async {
    final invalid = Plan(
      id: 'church-plan',
      occasionId: 'church',
      startDate: DateTime(2026, 10, 11),
      repeat: PlanRepeat.weekly,
    );
    await expectLater(repository.restore(invalid), throwsA(isA<PlanFailure>()));
    expect(database.documents, isEmpty);
    expect(database.commits, 0);
  });
}
