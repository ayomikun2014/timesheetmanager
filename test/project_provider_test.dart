import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/core/services/abstract_db_service.dart';
import 'package:timesheetmanager/features/projects/models/project_model.dart';
import 'package:timesheetmanager/features/projects/providers/project_provider.dart';

/// Serves a fixed project list, so lookups can be checked without a backend.
class _FakeDb implements AbstractDatabaseService {
  _FakeDb(this.projects);

  final List<ProjectModel> projects;

  @override
  Stream<List<ProjectModel>> streamProjects() => Stream.value(projects);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ProjectModel _project(
  String name, {
  PayCycle cycle = PayCycle.weekly,
  bool active = true,
  String? id,
}) {
  final created = DateTime(2026, 1, 5);
  return ProjectModel(
    projectId: id ?? ProjectModel.slugify(name),
    name: name,
    payCycle: cycle,
    anchorMonday: created,
    active: active,
    createdAt: created,
  );
}

Future<ProjectProvider> loaded(List<ProjectModel> projects) async {
  final provider = ProjectProvider(db: _FakeDb(projects));
  // Let the stream's first event land.
  await Future<void>.delayed(Duration.zero);
  return provider;
}

void main() {
  group('Lookups', () {
    test('finds a project by id and by name', () async {
      final provider = await loaded([
        _project('Project Hedgehog'),
        _project('Diamond', cycle: PayCycle.biweekly),
      ]);

      expect(provider.isLoading, isFalse);
      expect(provider.byId('diamond')?.name, 'Diamond');
      expect(provider.byName('Diamond')?.payCycle, PayCycle.biweekly);
      expect(provider.byName('  diamond  ')?.projectId, 'diamond');
    });

    test('a renamed project is still found by its current name', () async {
      // The id never moves, so "Diamond Ltd" still lives at `diamond`.
      // Matching on the slug alone would miss it and file new work under a
      // project that does not exist.
      final provider = await loaded([
        _project('Diamond Ltd', id: 'diamond', cycle: PayCycle.biweekly),
      ]);

      expect(provider.byName('Diamond Ltd')?.projectId, 'diamond');
    });

    test('a submission carrying the old name still resolves', () async {
      final provider = await loaded([
        _project('Diamond Ltd', id: 'diamond', cycle: PayCycle.biweekly),
      ]);

      expect(provider.byName('Diamond')?.projectId, 'diamond');
      expect(
        provider
            .resolve(projectId: 'diamond', projectName: 'Diamond')
            ?.payCycle,
        PayCycle.biweekly,
      );
    });

    test('resolve prefers the id, then falls back to the name', () async {
      final provider = await loaded([_project('Diamond')]);

      expect(provider.resolve(projectId: 'diamond')?.name, 'Diamond');
      expect(provider.resolve(projectName: 'Diamond')?.projectId, 'diamond');
      expect(provider.resolve(projectId: 'gone'), isNull);
      expect(provider.resolve(), isNull);
    });

    test('an unknown project resolves to null rather than a guess', () async {
      final provider = await loaded([_project('Diamond')]);

      expect(provider.byId('deleted-project'), isNull);
      expect(provider.byName('Deleted Project'), isNull);
      expect(provider.currentPeriodFor('deleted-project'), isNull);
    });
  });

  group('Active projects', () {
    test('retired projects stay readable but are not offered', () async {
      final provider = await loaded([
        _project('Project Hedgehog'),
        _project('Old Thing', active: false),
      ]);

      expect(provider.projects.length, 2);
      expect(provider.activeProjects.map((p) => p.name), ['Project Hedgehog']);
      // History still has to be able to name it.
      expect(provider.byId('old-thing')?.name, 'Old Thing');
    });
  });

  group('Name collisions', () {
    test('nameExists catches a name that would reuse an id', () async {
      final provider = await loaded([_project('Diamond')]);

      expect(provider.nameExists('Diamond'), isTrue);
      expect(provider.nameExists('  diamond  '), isTrue);
      expect(provider.nameExists('Sapphire'), isFalse);
    });

    test('a project keeps its own name while being edited', () async {
      final provider = await loaded([_project('Diamond')]);

      expect(provider.nameExists('Diamond', exceptId: 'diamond'), isFalse);
    });
  });

  group('Current period', () {
    test('follows the project pay cycle', () async {
      final provider = await loaded([
        _project('Project Hedgehog'),
        _project('Diamond', cycle: PayCycle.biweekly),
      ]);

      expect(provider.currentPeriodFor('project-hedgehog')?.weeks, 1);
      expect(provider.currentPeriodFor('diamond')?.weeks, 2);
      expect(
        provider.currentPeriodFor('diamond')?.weekIds.length,
        2,
      );
    });
  });
}
