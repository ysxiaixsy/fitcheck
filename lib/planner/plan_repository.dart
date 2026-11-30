import 'plan.dart';

abstract interface class PlanRepository {
  /// All of the user's plans. The count is small, so callers filter in memory.
  Stream<List<Plan>> watchPlans();

  /// Saves a new plan and returns it with its new ID.
  Future<Plan> create(PlanDraft draft);

  /// Replaces every field of plan [id] except its creation time.
  Future<void> update(String id, PlanDraft draft);
  Future<void> delete(String id);

  /// Removes one day from a plan ("Only this day").
  Future<void> skipDate(String id, DateTime day);

  /// Re-creates [plan] with its old ID and fields, for Undo.
  Future<void> restore(Plan plan);
}
