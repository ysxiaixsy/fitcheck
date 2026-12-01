import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fitcheck/outfits/firestore_outfit_repository.dart';
import 'package:fitcheck/outfits/outfit_repository.dart';
import 'package:fitcheck/outfits/outfit_picker.dart';
import 'package:fitcheck/planner/plan.dart';
import 'package:fitcheck/wardrobe/wardrobe_models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'outfit_repository_test.dart' as fixtures;

/// Exercises the real repository's read/write decisions without Firebase setup.
/// Transactions stage writes, reject reads after writes, and can retry once.
class MemoryFirestore extends Fake implements FirebaseFirestore {
  final documents = <String, Map<String, dynamic>>{};

  /// What `FieldValue.serverTimestamp()` resolves to on commit.
  DateTime serverTime = DateTime(2026, 11, 2, 8);
  void Function()? beforeRetry;
  int commits = 0;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      MemoryCollection(path);

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    var transaction = MemoryTransaction(this);
    var result = await transactionHandler(transaction);
    final retry = beforeRetry;
    if (retry != null) {
      beforeRetry = null;
      retry();
      transaction = MemoryTransaction(this);
      result = await transactionHandler(transaction);
    }
    documents.addAll(transaction.pending);
    commits++;
    return result;
  }
}

// Firestore's sealed interfaces are replaced only at this test boundary.
// ignore: subtype_of_sealed_class
class MemoryCollection extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  MemoryCollection(this.path);
  @override
  final String path;
  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      MemoryDocument('${this.path}/$path');
}

// ignore: subtype_of_sealed_class
class MemoryDocument extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  MemoryDocument(this.path);
  @override
  final String path;
  @override
  String get id => path.split('/').last;
  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) =>
      MemoryCollection('$path/$collectionPath');
}

// ignore: subtype_of_sealed_class
class MemorySnapshot<T extends Object?> extends Fake
    implements DocumentSnapshot<T> {
  MemorySnapshot(this.id, this.value);
  @override
  final String id;
  final T? value;
  @override
  T? data() => value;
  @override
  bool get exists => value != null;
}

class MemoryTransaction extends Fake implements Transaction {
  MemoryTransaction(this.database);
  final MemoryFirestore database;
  final pending = <String, Map<String, dynamic>>{};

  /// Applies the sentinels the repository uses, as Firestore would.
  Map<String, dynamic> _resolve(Map<String, dynamic> data) => {
    for (final MapEntry(:key, :value) in data.entries)
      if (value != FieldValue.delete())
        key: value == FieldValue.serverTimestamp()
            ? Timestamp.fromDate(database.serverTime)
            : value,
  };

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> reference,
  ) async {
    if (pending.isNotEmpty) throw StateError('Read after transaction write');
    final value = database.documents[reference.path];
    return MemorySnapshot<T>(
      reference.id,
      value == null ? null : Map<String, dynamic>.from(value) as T,
    );
  }

  @override
  Transaction set<T>(
    DocumentReference<T> reference,
    T data, [
    SetOptions? options,
  ]) {
    pending[reference.path] = _resolve(Map<String, dynamic>.from(data as Map));
    return this;
  }

  @override
  Transaction update(DocumentReference reference, Map<Object, Object?> data) {
    pending[reference.path] = _resolve({
      ...database.documents[reference.path]!,
      for (final entry in data.entries) entry.key as String: entry.value,
    });
    return this;
  }
}

void main() {
  late MemoryFirestore database;
  late FirestoreOutfitRepository repository;
  const root = 'users/owner';
  const outfitPath = '$root/outfits/2026-11-02';
  final now = DateTime(2026, 11, 2, 8);

  setUp(() {
    database = MemoryFirestore();
    repository = FirestoreOutfitRepository(
      'owner',
      database: database,
      clock: () => now,
    );
    for (final piece in fixtures.suggestion().pieces) {
      database.documents['$root/clothes/${piece.id}'] = piece.toMap();
    }
  });

  test(
    'wear reads current clothes, updates all pieces, and is idempotent',
    () async {
      database.documents['$root/clothes/top']!['wearsSinceWash'] = 1;
      await repository.saveSuggestion(fixtures.suggestion());
      await repository.wear(fixtures.suggestion());
      await repository.wear(fixtures.suggestion());
      expect(database.documents[outfitPath]!['worn'], isTrue);
      expect(database.documents['$root/clothes/top']!['wearsSinceWash'], 2);
      expect(database.documents['$root/clothes/bottom']!['wearsSinceWash'], 1);
      expect(
        database.documents['$root/clothes/shoes']!['lastWorn'],
        now.toUtc().toIso8601String(),
      );
      expect(
        database.documents.keys.every((path) => path.startsWith('$root/')),
        isTrue,
      );
    },
  );

  test(
    'an Any outfit wears pieces tagged for other occasions or none',
    () async {
      database.documents['$root/clothes/top']!['occasionIds'] = ['church'];
      database.documents['$root/clothes/bottom']!['occasionIds'] = <String>[];
      final any = OutfitSuggestion(
        date: fixtures.suggestion().date,
        occasion: Occasion.any,
        top: fixtures.suggestion().top,
        bottom: fixtures.suggestion().bottom,
        shoes: fixtures.suggestion().shoes,
        reason: 'Clean pieces that match: all casual.',
      );
      await repository.saveSuggestion(any);
      await repository.wear(any);
      expect(database.documents[outfitPath]!['worn'], isTrue);
      expect(database.documents[outfitPath]!['occasionId'], 'any');
      expect(database.documents['$root/clothes/top']!['wearsSinceWash'], 1);
    },
  );

  test(
    'a School outfit wears an untagged piece but not a Church one',
    () async {
      database.documents['$root/clothes/bottom']!['occasionIds'] = <String>[];
      await repository.saveSuggestion(fixtures.suggestion());
      await repository.wear(fixtures.suggestion());
      expect(database.documents[outfitPath]!['worn'], isTrue);

      database.documents.remove(outfitPath);
      database.documents['$root/clothes/top']!['occasionIds'] = ['church'];
      await expectLater(
        repository.wear(fixtures.suggestion()),
        throwsA(isA<OutfitFailure>()),
      );
    },
  );

  test(
    'a dirty or deleted piece leaves every piece and daily outfit unchanged',
    () async {
      for (final deleted in [false, true]) {
        if (deleted) {
          database.documents.remove('$root/clothes/shoes');
        } else {
          database.documents['$root/clothes/shoes']!['wearsSinceWash'] = 2;
        }
        await expectLater(
          repository.wear(fixtures.suggestion()),
          throwsA(isA<OutfitFailure>()),
        );
        expect(database.documents['$root/clothes/top']!['wearsSinceWash'], 0);
        expect(
          database.documents['$root/clothes/bottom']!['wearsSinceWash'],
          0,
        );
        expect(database.documents[outfitPath], isNull);
        expect(database.commits, 0);
      }
    },
  );

  test(
    'a stale pick cannot record wear over another saved suggestion',
    () async {
      database.documents[outfitPath] = {
        ...fixtures.savedData(),
        'topId': 'another-top',
      };
      await expectLater(
        repository.wear(fixtures.suggestion()),
        throwsA(isA<OutfitFailure>()),
      );
      expect(database.documents[outfitPath]!['topId'], 'another-top');
      expect(database.documents['$root/clothes/top']!['wearsSinceWash'], 0);
    },
  );

  test(
    'save cannot replace an outfit already worn by another session',
    () async {
      database.documents[outfitPath] = {...fixtures.savedData(), 'worn': true};
      await expectLater(
        repository.saveSuggestion(fixtures.suggestion()),
        throwsA(isA<OutfitFailure>()),
      );
      expect(database.documents[outfitPath]!['worn'], isTrue);
    },
  );

  test(
    'transaction retry uses the latest counts rather than a stale suggestion',
    () async {
      database.beforeRetry = () {
        database.documents['$root/clothes/top']!['wearsSinceWash'] = 1;
      };
      await repository.wear(fixtures.suggestion());
      expect(database.documents['$root/clothes/top']!['wearsSinceWash'], 2);
      expect(database.documents['$root/clothes/bottom']!['wearsSinceWash'], 1);
      expect(database.commits, 1);
    },
  );

  test(
    'another session completing wear during a retry does not double count',
    () async {
      database.beforeRetry = () {
        database.documents[outfitPath] = {
          ...fixtures.savedData(),
          'worn': true,
        };
        for (final piece in fixtures.suggestion().pieces) {
          database.documents['$root/clothes/${piece.id}']!['wearsSinceWash'] =
              1;
        }
      };
      await repository.wear(fixtures.suggestion());
      for (final piece in fixtures.suggestion().pieces) {
        expect(
          database.documents['$root/clothes/${piece.id}']!['wearsSinceWash'],
          1,
        );
      }
    },
  );

  test('midnight during a transaction prevents recording yesterday', () async {
    var clockCalls = 0;
    repository = FirestoreOutfitRepository(
      'owner',
      database: database,
      clock: () => clockCalls++ == 0 ? now : now.add(const Duration(days: 1)),
    );
    await expectLater(
      repository.wear(fixtures.suggestion()),
      throwsA(isA<OutfitFailure>()),
    );
    expect(database.commits, 0);
    expect(database.documents[outfitPath], isNull);
  });

  test('period outfits are separate records and each wear counts', () async {
    await repository.saveSuggestion(
      fixtures.suggestion(),
      period: PlanPeriod.morning,
    );
    expect(database.documents[outfitPath], isNull);
    expect(database.documents['${outfitPath}_morning']!['period'], 'morning');

    // The user changed clothes: both period outfits record a wear.
    await repository.wear(fixtures.suggestion(), period: PlanPeriod.morning);
    await repository.wear(fixtures.suggestion(), period: PlanPeriod.evening);
    await repository.wear(fixtures.suggestion(), period: PlanPeriod.evening);
    expect(database.documents['${outfitPath}_morning']!['worn'], isTrue);
    expect(database.documents['${outfitPath}_evening']!['worn'], isTrue);
    expect(database.documents['$root/clothes/top']!['wearsSinceWash'], 2);

    // An All-day plan's outfit is the day's own record.
    await repository.saveSuggestion(
      fixtures.suggestion(),
      period: PlanPeriod.allDay,
    );
    expect(database.documents[outfitPath]!.containsKey('period'), isFalse);
  });

  group('undo wear', () {
    const earlier = '2026-10-30T07:00:00.000Z';
    Map<String, dynamic> item(String id) =>
        database.documents['$root/clothes/$id']!;

    setUp(() {
      item('top')
        ..['wearsSinceWash'] = 1
        ..['lastWorn'] = earlier;
    });

    test(
      'restores counts and last-worn dates and unwears the outfit',
      () async {
        await repository.wear(fixtures.suggestion());
        final worn = database.documents[outfitPath]!;
        expect(worn['wornAt'], Timestamp.fromDate(database.serverTime));
        expect(worn['undo'], {
          'top': {'lastWorn': earlier, 'wearsSinceWash': 2},
          'bottom': {'lastWorn': null, 'wearsSinceWash': 1},
          'shoes': {'lastWorn': null, 'wearsSinceWash': 1},
        });
        final saved = SavedOutfit.fromMap(worn, expectedId: '2026-11-02');
        expect(saved.canUndo, isTrue);
        expect(saved.wornAt, database.serverTime);

        await repository.undoWear(now);
        expect(item('top')['wearsSinceWash'], 1);
        expect(item('top')['lastWorn'], earlier);
        expect(item('bottom')['wearsSinceWash'], 0);
        expect(item('bottom')['lastWorn'], isNull);
        final undone = database.documents[outfitPath]!;
        expect(undone['worn'], isFalse);
        expect(undone.containsKey('wornAt'), isFalse);
        expect(undone.containsKey('undo'), isFalse);
        expect(undone['topId'], 'top');

        // The same outfit can be worn again and counts once.
        await repository.wear(fixtures.suggestion());
        expect(item('top')['wearsSinceWash'], 2);
      },
    );

    test(
      'a piece changed since the wear blocks undo and changes nothing',
      () async {
        await repository.wear(fixtures.suggestion());
        for (final change in <void Function()>[
          () => item('top')['wearsSinceWash'] = 0, // Marked washed.
          () => database.documents.remove('$root/clothes/shoes'),
        ]) {
          change();
          final before = {
            for (final MapEntry(:key, :value) in database.documents.entries)
              key: Map<String, dynamic>.from(value),
          };
          final commits = database.commits;
          await expectLater(
            repository.undoWear(now),
            throwsA(
              isA<OutfitFailure>().having(
                (error) => error.message,
                'message',
                undoChangedMessage,
              ),
            ),
          );
          expect(database.documents, before);
          expect(database.commits, commits);
        }
      },
    );

    test('only today, and only records that hold undo data', () async {
      await repository.wear(fixtures.suggestion());
      final tomorrow = FirestoreOutfitRepository(
        'owner',
        database: database,
        clock: () => now.add(const Duration(days: 1)),
      );
      await expectLater(tomorrow.undoWear(now), throwsA(isA<OutfitFailure>()));
      expect(database.documents[outfitPath]!['worn'], isTrue);

      database.documents[outfitPath] = {...fixtures.savedData(), 'worn': true};
      await expectLater(
        repository.undoWear(now),
        throwsA(
          isA<OutfitFailure>().having(
            (error) => error.message,
            'message',
            'This wear can’t be undone.',
          ),
        ),
      );
    });

    test('an unworn or missing record is left alone', () async {
      await repository.undoWear(now);
      expect(database.documents[outfitPath], isNull);
      await repository.saveSuggestion(fixtures.suggestion());
      await repository.undoWear(now);
      expect(database.documents[outfitPath]!['worn'], isFalse);
      expect(item('top')['wearsSinceWash'], 1);
    });

    test('undoing one period outfit leaves the others worn', () async {
      // Room for two more wears before the top needs washing.
      item('top')['washAfterWears'] = 3;
      await repository.wear(fixtures.suggestion(), period: PlanPeriod.morning);
      await repository.wear(fixtures.suggestion(), period: PlanPeriod.evening);
      expect(item('top')['wearsSinceWash'], 3);
      await repository.undoWear(now, period: PlanPeriod.evening);
      expect(database.documents['${outfitPath}_evening']!['worn'], isFalse);
      expect(database.documents['${outfitPath}_morning']!['worn'], isTrue);
      expect(item('top')['wearsSinceWash'], 2);
      // Undoing the morning wear now would hide the evening undo's change.
      await repository.undoWear(now, period: PlanPeriod.morning);
      expect(item('top')['wearsSinceWash'], 1);
      expect(item('top')['lastWorn'], earlier);
    });
  });
}
