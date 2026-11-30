import 'dart:async';

import 'package:flutter/foundation.dart';

import '../outfits/outfit_picker.dart';
import 'plan.dart';
import 'plan_repository.dart';
import 'plan_schedule.dart' as schedule;

/// Owns one account's plans for the Today, Wardrobe, and Planner screens.
class PlanStore extends ChangeNotifier {
  PlanStore(this.repository) {
    _listen();
  }

  final PlanRepository repository;
  List<Plan> _plans = const [];
  bool _loading = true, _disposed = false;
  String? _error;
  int _generation = 0;
  StreamSubscription<List<Plan>>? _subscription;

  List<Plan> get plans => _plans;
  bool get loading => _loading;
  String? get error => _error;

  List<Plan> plansOn(DateTime day) => schedule.plansOn(_plans, day);
  ItemReservations reservationsFrom(DateTime today) =>
      schedule.reservations(_plans, today);

  void _listen() {
    final generation = ++_generation;
    _subscription?.cancel().ignore();
    _loading = true;
    _error = null;
    _subscription = repository.watchPlans().listen(
      (plans) {
        if (_disposed || generation != _generation) return;
        _plans = List.unmodifiable(plans);
        _loading = false;
        _error = null;
        notifyListeners();
      },
      onError: (Object error) {
        if (_disposed || generation != _generation) return;
        _loading = false;
        _error = error is PlanFailure
            ? error.message
            : 'Could not load your plans. Check your connection and try again.';
        notifyListeners();
      },
    );
  }

  void retry() {
    if (_disposed) return;
    _listen();
    notifyListeners();
  }

  Future<Plan> create(PlanDraft draft) => repository.create(draft);
  Future<void> update(String id, PlanDraft draft) =>
      repository.update(id, draft);
  Future<void> delete(String id) => repository.delete(id);
  Future<void> skipDate(String id, DateTime day) =>
      repository.skipDate(id, day);
  Future<void> restore(Plan plan) => repository.restore(plan);

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _subscription?.cancel().ignore();
    super.dispose();
  }
}
