import 'dart:async';

import 'package:fitcheck/outfits/outfit_picker.dart';
import 'package:fitcheck/planner/plan.dart';
import 'package:fitcheck/planner/plan_repository.dart';

class MemoryPlanRepository implements PlanRepository {
  MemoryPlanRepository([Iterable<Plan> initial = const []]) {
    for (final plan in initial) {
      plans[plan.id] = plan;
    }
  }

  final plans = <String, Plan>{};
  final _changes = StreamController<List<Plan>>.broadcast();
  int _nextId = 0;

  /// When set, the next write throws this failure instead of saving.
  PlanFailure? failNextWrite;

  void _fail() {
    final failure = failNextWrite;
    if (failure != null) {
      failNextWrite = null;
      throw failure;
    }
  }

  void _emit() => _changes.add(List.unmodifiable(plans.values));

  @override
  Stream<List<Plan>> watchPlans() async* {
    yield List.unmodifiable(plans.values);
    yield* _changes.stream;
  }

  @override
  Future<Plan> create(PlanDraft draft) async {
    draft.validate();
    _fail();
    final plan = Plan.fromDraft(
      'plan-${_nextId++}',
      draft,
      createdAt: DateTime(2026, 1, 1).add(Duration(seconds: _nextId)),
    );
    plans[plan.id] = plan;
    _emit();
    return plan;
  }

  @override
  Future<void> update(String id, PlanDraft draft) async {
    draft.validate();
    _fail();
    plans[id] = Plan.fromDraft(id, draft, createdAt: plans[id]?.createdAt);
    _emit();
  }

  @override
  Future<void> delete(String id) async {
    _fail();
    plans.remove(id);
    _emit();
  }

  @override
  Future<void> skipDate(String id, DateTime day) async {
    _fail();
    final plan = plans[id];
    if (plan == null) return;
    plans[id] = Plan.fromDraft(
      id,
      plan.copyWith(skipDates: {...plan.skipDates, outfitDateKey(day)}),
      createdAt: plan.createdAt,
    );
    _emit();
  }

  @override
  Future<void> restore(Plan plan) async {
    _fail();
    // Like Firestore: a plan that still exists keeps its stored creation time;
    // a deleted one comes back with the plan's own.
    final existing = plans[plan.id];
    plans[plan.id] = existing == null
        ? plan
        : Plan.fromDraft(plan.id, plan, createdAt: existing.createdAt);
    _emit();
  }

  Future<void> dispose() => _changes.close();
}
