import 'package:cloud_firestore/cloud_firestore.dart';

import '../outfits/outfit_picker.dart';
import 'plan.dart';
import 'plan_repository.dart';

class FirestorePlanRepository implements PlanRepository {
  FirestorePlanRepository(String userId, {FirebaseFirestore? database})
    : this._(database ?? FirebaseFirestore.instance, userId);

  FirestorePlanRepository._(this._database, String userId)
    : _plans = _database.collection('users').doc(userId).collection('plans');

  final FirebaseFirestore _database;
  final CollectionReference<Map<String, dynamic>> _plans;

  static const _saveError =
      'Couldn’t save your plan. Check your connection and try again.';

  @override
  Stream<List<Plan>> watchPlans() async* {
    try {
      await for (final snapshot in _plans.snapshots()) {
        yield List.unmodifiable([
          for (final doc in snapshot.docs)
            // A pending server timestamp reads as null until it is written.
            _read(doc.id, doc.data()),
        ]);
      }
    } on PlanFailure {
      rethrow;
    } catch (_) {
      throw const PlanFailure(
        'Could not load your plans. Check your connection and try again.',
      );
    }
  }

  static Plan _read(String id, Map<String, dynamic> data) {
    final created = data['createdAt'];
    return Plan.fromMap(
      id,
      data,
      createdAt: created is Timestamp ? created.toDate() : null,
    );
  }

  @override
  Future<Plan> create(PlanDraft draft) async {
    draft.validate();
    final reference = _plans.doc();
    try {
      await reference.set({
        ...draft.toMap(),
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      throw const PlanFailure(_saveError);
    }
    return Plan.fromDraft(reference.id, draft, createdAt: DateTime.now());
  }

  @override
  Future<void> update(String id, PlanDraft draft) async {
    draft.validate();
    try {
      await _plans.doc(id).update(draft.toMap());
    } catch (_) {
      throw const PlanFailure(_saveError);
    }
  }

  @override
  Future<void> delete(String id) async {
    try {
      await _plans.doc(id).delete();
    } catch (_) {
      throw const PlanFailure(
        'Couldn’t delete your plan. Check your connection and try again.',
      );
    }
  }

  @override
  Future<void> skipDate(String id, DateTime day) async {
    try {
      await _plans.doc(id).update({
        'skipDates': FieldValue.arrayUnion([outfitDateKey(day)]),
      });
    } catch (_) {
      throw const PlanFailure(
        'Couldn’t remove this day. Check your connection and try again.',
      );
    }
  }

  @override
  Future<void> restore(Plan plan) async {
    plan.validate();
    final reference = _plans.doc(plan.id);
    try {
      // Check first rather than trying an update: the rules deny an update of
      // a missing plan (they compare its stored creation time), so the error
      // is permission-denied, not not-found.
      await _database.runTransaction((transaction) async {
        final snapshot = await transaction.get(reference);
        if (snapshot.exists) {
          // Undo of "Only this day": the plan keeps its stored creation time;
          // a converted DateTime can lose sub-millisecond precision.
          transaction.update(reference, plan.toMap());
        } else {
          // Undo of a delete: re-create the plan with its old creation time.
          transaction.set(reference, {
            ...plan.toMap(),
            'createdAt': plan.createdAt == null
                ? FieldValue.serverTimestamp()
                : Timestamp.fromDate(plan.createdAt!),
          });
        }
      });
    } catch (_) {
      throw const PlanFailure(
        'Couldn’t restore your plan. Check your connection and try again.',
      );
    }
  }
}
