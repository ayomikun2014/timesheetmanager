import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../models/pay_period.dart';
import '../models/project_model.dart';

/// The projects every other feature reads their pay cycle from.
///
/// Streamed rather than fetched: a cadence change has to reach the payroll
/// screen and the worker's submit dialog without either of them being
/// reopened, since both would otherwise keep computing periods on the old
/// grid.
class ProjectProvider extends ChangeNotifier {
  ProjectProvider({AbstractDatabaseService? db})
    : _db = db ?? FirestoreService() {
    _start();
  }

  final AbstractDatabaseService _db;
  StreamSubscription<List<ProjectModel>>? _subscription;

  List<ProjectModel> _projects = [];
  bool _isLoading = true;
  String? _errorMessage;

  /// Every project, active or not, ordered by name. Inactive ones are kept in
  /// the list because history still points at them — payroll and reports have
  /// to be able to name a project that is no longer being worked on.
  List<ProjectModel> get projects => List.unmodifiable(_projects);

  /// The projects a worker can currently log against.
  List<ProjectModel> get activeProjects =>
      _projects.where((p) => p.active).toList();

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get hasProjects => _projects.isNotEmpty;

  void _start() {
    _subscription?.cancel();
    _subscription = _db.streamProjects().listen(
      (list) {
        _projects = list;
        _isLoading = false;
        _errorMessage = null;
        notifyListeners();
      },
      onError: (e) {
        _errorMessage = 'Could not load projects. $e';
        _isLoading = false;
        notifyListeners();
      },
    );
  }

  ProjectModel? byId(String? projectId) {
    if (projectId == null || projectId.isEmpty) return null;
    for (final p in _projects) {
      if (p.projectId == projectId) return p;
    }
    return null;
  }

  /// The project called [name].
  ///
  /// Matches the current name first and only then the slug, because the two
  /// stop agreeing the moment a project is renamed: the id stays put so
  /// history is not orphaned, which means "Diamond Ltd" still lives at
  /// `diamond`. Slug matching alone would miss it and quietly file new work
  /// under a project that does not exist.
  ProjectModel? byName(String? name) {
    if (name == null || name.trim().isEmpty) return null;
    final target = name.trim().toLowerCase();
    for (final p in _projects) {
      if (p.name.trim().toLowerCase() == target) return p;
    }
    // A submission written before a rename still carries the old name, whose
    // slug is exactly the id the project kept.
    return byId(ProjectModel.slugify(name));
  }

  /// The project a record belongs to, given whatever it happens to carry.
  ///
  /// Submissions written before projects were real records have only a name,
  /// so the name is tried once the id misses. Returns null when neither
  /// matches — the caller decides whether that is worth surfacing, since an
  /// unmatched project usually means one that was deleted.
  ProjectModel? resolve({String? projectId, String? projectName}) =>
      byId(projectId) ?? byName(projectName);

  /// The current pay period on [projectId], or null when the project is
  /// unknown.
  PayPeriod? currentPeriodFor(String projectId) {
    final project = byId(projectId);
    return project == null ? null : PayPeriod.current(project);
  }

  /// Whether [name] is already taken, ignoring [exceptId] so a project can
  /// keep its own name while being edited.
  bool nameExists(String name, {String? exceptId}) {
    final slug = ProjectModel.slugify(name);
    return _projects.any(
      (p) => p.projectId == slug && p.projectId != exceptId,
    );
  }

  /// Saves a project. Returns false and sets [errorMessage] on failure, so
  /// the caller can tell the admin rather than silently appearing to succeed.
  Future<bool> save(ProjectModel project) async {
    try {
      await _db.saveProject(project);
      _errorMessage = null;
      return true;
    } catch (e) {
      _errorMessage = 'Could not save ${project.name}. $e';
      notifyListeners();
      return false;
    }
  }

  Future<bool> remove(String projectId) async {
    try {
      await _db.deleteProject(projectId);
      _errorMessage = null;
      return true;
    } catch (e) {
      _errorMessage = 'Could not delete the project. $e';
      notifyListeners();
      return false;
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
