import 'package:flutter_test/flutter_test.dart';
import 'package:timesheetmanager/features/projects/models/project_model.dart';

void main() {
  group('ProjectModel.slugify', () {
    test('lowercases and dashes a plain name', () {
      expect(ProjectModel.slugify('Project Hedgehog'), 'project-hedgehog');
      expect(ProjectModel.slugify('Diamond'), 'diamond');
    });

    test('collapses runs of punctuation and trims the edges', () {
      expect(ProjectModel.slugify('  Acme -- Corp!  '), 'acme-corp');
      expect(ProjectModel.slugify('R&D / Ops'), 'r-d-ops');
    });

    test('is stable across spacing and case, so old names still resolve', () {
      expect(
        ProjectModel.slugify('project hedgehog'),
        ProjectModel.slugify('Project  Hedgehog'),
      );
    });

    test('never produces an empty document id', () {
      expect(ProjectModel.slugify('***'), 'project');
      expect(ProjectModel.slugify(''), 'project');
    });
  });

  group('ProjectModel', () {
    test('normalises the anchor to the Monday of its week', () {
      final project = ProjectModel.create(
        name: 'Diamond',
        payCycle: PayCycle.biweekly,
        // A Thursday.
        anchorMonday: DateTime(2026, 7, 30),
      );

      expect(project.anchorMonday, DateTime(2026, 7, 27));
    });

    test('derives its id from the name', () {
      final project = ProjectModel.create(name: 'Project Hedgehog');
      expect(project.projectId, 'project-hedgehog');
      expect(project.payCycle, PayCycle.weekly);
      expect(project.active, isTrue);
    });

    test('keeps its id when renamed, so history is not orphaned', () {
      final project = ProjectModel.create(name: 'Diamond');
      final renamed = project.copyWith(name: 'Diamond Plus');

      expect(renamed.projectId, 'diamond');
      expect(renamed.name, 'Diamond Plus');
    });

    test('round-trips through a map', () {
      final project = ProjectModel.create(
        name: 'Diamond',
        payCycle: PayCycle.biweekly,
        anchorMonday: DateTime(2026, 7, 27),
        colorValue: ProjectModel.palette[2],
        createdAt: DateTime(2026, 7, 1),
      );

      final restored = ProjectModel.fromMap(
        project.toMap(),
        project.projectId,
      );

      expect(restored, project);
      expect(restored.payCycle, PayCycle.biweekly);
      expect(restored.anchorMonday, DateTime(2026, 7, 27));
    });
  });

  group('PayCycle.fromString', () {
    test('reads both the stored name and the label', () {
      expect(PayCycle.fromString('biweekly'), PayCycle.biweekly);
      expect(PayCycle.fromString('Bi-weekly'), PayCycle.biweekly);
      expect(PayCycle.fromString('weekly'), PayCycle.weekly);
    });

    test('falls back to weekly for anything unrecognised or missing', () {
      // Projects written before cycles existed paid weekly; reading them any
      // other way would silently rewrite what their history meant.
      expect(PayCycle.fromString(null), PayCycle.weekly);
      expect(PayCycle.fromString(''), PayCycle.weekly);
      expect(PayCycle.fromString('monthly'), PayCycle.weekly);
    });

    test('every cycle covers at least one week', () {
      for (final cycle in PayCycle.values) {
        expect(cycle.weeks, greaterThanOrEqualTo(1));
      }
    });
  });
}
