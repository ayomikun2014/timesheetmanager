import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:timesheetmanager/core/services/abstract_db_service.dart';
import 'package:timesheetmanager/features/notifications/models/app_notification_model.dart';
import 'package:timesheetmanager/features/notifications/providers/notification_provider.dart';
import 'package:timesheetmanager/features/notifications/widgets/notification_bell.dart';
import 'package:timesheetmanager/shared/utils/time_ago.dart';

/// Stands in for Firestore.
///
/// Only the notification methods are real; `noSuchMethod` absorbs the rest of
/// the interface so this stays readable instead of stubbing thirty unrelated
/// payroll and worker methods.
class _FakeDb implements AbstractDatabaseService {
  final Map<String, StreamController<List<AppNotificationModel>>> _controllers =
      {};

  /// Every (notificationId, viewerId) receipt written.
  final List<(String, String)> readReceipts = [];

  /// Recipients whose whole inbox was marked read.
  final List<String> markAllCalls = [];

  StreamController<List<AppNotificationModel>> controllerFor(String id) =>
      _controllers.putIfAbsent(
        id,
        () => StreamController<List<AppNotificationModel>>.broadcast(),
      );

  @override
  Stream<List<AppNotificationModel>> streamNotifications(String recipientId) =>
      controllerFor(recipientId).stream;

  @override
  Future<void> markNotificationRead(
    String notificationId,
    String viewerId,
  ) async {
    readReceipts.add((notificationId, viewerId));
  }

  @override
  Future<void> markAllNotificationsRead(
    String recipientId,
    String viewerId,
  ) async {
    markAllCalls.add(recipientId);
  }

  void dispose() {
    for (final c in _controllers.values) {
      c.close();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} not needed in tests');
}

AppNotificationModel _notification({
  required String id,
  String recipientId = AppNotificationModel.adminAudience,
  List<String> readBy = const [],
}) => AppNotificationModel(
  notificationId: id,
  recipientId: recipientId,
  type: NotificationType.workSubmitted,
  title: 'New work submitted',
  message: 'Yinka logged 3 job(s).',
  readBy: readBy,
  timestamp: DateTime(2026, 8, 1, 9),
);

void main() {
  group('AppNotificationModel', () {
    test('survives a round trip through Firestore-shaped data', () {
      final original = _notification(id: 'n1', readBy: const ['admin']);
      final restored = AppNotificationModel.fromMap(original.toMap(), 'n1');

      expect(restored.notificationId, 'n1');
      expect(restored.recipientId, AppNotificationModel.adminAudience);
      expect(restored.type, NotificationType.workSubmitted);
      expect(restored.title, original.title);
      expect(restored.message, original.message);
      expect(restored.readBy, const ['admin']);
      expect(restored.timestamp, original.timestamp);
    });

    test('an unknown type from a newer client reads as general', () {
      // Forward compatibility: an older tab must not crash on a type it has
      // never heard of.
      expect(
        NotificationType.fromString('somethingNew'),
        NotificationType.general,
      );
      expect(NotificationType.fromString(null), NotificationType.general);
    });

    test('a document missing every optional field still parses', () {
      final restored = AppNotificationModel.fromMap(const {}, 'n2');

      expect(restored.notificationId, 'n2');
      expect(restored.recipientId, AppNotificationModel.adminAudience);
      expect(restored.readBy, isEmpty);
      expect(restored.message, '');
      // Server timestamps read back null on the local echo, before the write
      // is confirmed; that must not crash or land in 1970.
      expect(
        restored.timestamp.difference(DateTime.now()).abs(),
        lessThan(const Duration(seconds: 5)),
      );
    });

    test('read receipts are per viewer, not global', () {
      // The admin inbox is shared, so one admin reading must not clear the
      // badge for another.
      final n = _notification(id: 'n1', readBy: const ['admin-a']);

      expect(n.isReadBy('admin-a'), isTrue);
      expect(n.isReadBy('admin-b'), isFalse);
    });
  });

  group('NotificationProvider', () {
    late _FakeDb db;
    late NotificationProvider provider;

    setUp(() {
      db = _FakeDb();
      provider = NotificationProvider(db: db);
    });

    tearDown(() {
      provider.dispose();
      db.dispose();
    });

    test('counts only the items this viewer has not read', () async {
      provider.bind(
        recipientId: AppNotificationModel.adminAudience,
        viewerId: 'admin',
      );

      db.controllerFor(AppNotificationModel.adminAudience).add([
        _notification(id: 'n1'),
        _notification(id: 'n2', readBy: const ['admin']),
        _notification(id: 'n3', readBy: const ['someone-else']),
      ]);
      await Future<void>.delayed(Duration.zero);

      expect(provider.items, hasLength(3));
      expect(provider.unreadCount, 2, reason: 'n2 is read by this viewer');
      expect(provider.hasUnread, isTrue);
      expect(provider.isLoading, isFalse);
    });

    test('switching accounts drops the previous inbox', () async {
      provider.bind(
        recipientId: AppNotificationModel.adminAudience,
        viewerId: 'admin',
      );
      db.controllerFor(AppNotificationModel.adminAudience).add([
        _notification(id: 'n1'),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(provider.items, hasLength(1));

      // A worker signing in on the same browser must not inherit the admin's
      // notifications.
      provider.bind(recipientId: 'worker-7', viewerId: 'worker-7');
      expect(provider.items, isEmpty);
      expect(provider.recipientId, 'worker-7');

      db.controllerFor(AppNotificationModel.adminAudience).add([
        _notification(id: 'n2'),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(
        provider.items,
        isEmpty,
        reason: 'the old subscription must be cancelled, not just ignored',
      );
    });

    test('rebinding the same session does not resubscribe', () async {
      provider.bind(
        recipientId: AppNotificationModel.adminAudience,
        viewerId: 'admin',
      );
      db.controllerFor(AppNotificationModel.adminAudience).add([
        _notification(id: 'n1'),
      ]);
      await Future<void>.delayed(Duration.zero);

      // Driven from a provider update, so this runs on every auth change.
      provider.bind(
        recipientId: AppNotificationModel.adminAudience,
        viewerId: 'admin',
      );

      expect(
        provider.items,
        hasLength(1),
        reason: 'an identical bind must not clear what is already loaded',
      );
    });

    test('unbind clears everything', () async {
      provider.bind(
        recipientId: AppNotificationModel.adminAudience,
        viewerId: 'admin',
      );
      db.controllerFor(AppNotificationModel.adminAudience).add([
        _notification(id: 'n1'),
      ]);
      await Future<void>.delayed(Duration.zero);

      provider.unbind();

      expect(provider.items, isEmpty);
      expect(provider.unreadCount, 0);
      expect(provider.recipientId, isNull);
    });

    test('a failing inbox empties the bell instead of throwing', () async {
      provider.bind(
        recipientId: AppNotificationModel.adminAudience,
        viewerId: 'admin',
      );
      db
          .controllerFor(AppNotificationModel.adminAudience)
          .addError(StateError('permission denied'));
      await Future<void>.delayed(Duration.zero);

      expect(provider.items, isEmpty);
      expect(provider.isLoading, isFalse);
      expect(provider.error, isNotNull);
    });

    test('marking one read skips items already read by this viewer', () async {
      provider.bind(
        recipientId: AppNotificationModel.adminAudience,
        viewerId: 'admin',
      );

      await provider.markRead(_notification(id: 'n1'));
      await provider.markRead(_notification(id: 'n2', readBy: const ['admin']));

      expect(db.readReceipts, [('n1', 'admin')]);
    });

    test('mark-all is a no-op when there is nothing unread', () async {
      provider.bind(
        recipientId: AppNotificationModel.adminAudience,
        viewerId: 'admin',
      );
      db.controllerFor(AppNotificationModel.adminAudience).add([
        _notification(id: 'n1', readBy: const ['admin']),
      ]);
      await Future<void>.delayed(Duration.zero);

      // Opening the bell calls this every time; it must not write on each open.
      await provider.markAllRead();
      expect(db.markAllCalls, isEmpty);

      db.controllerFor(AppNotificationModel.adminAudience).add([
        _notification(id: 'n2'),
      ]);
      await Future<void>.delayed(Duration.zero);

      await provider.markAllRead();
      expect(db.markAllCalls, [AppNotificationModel.adminAudience]);
    });

    test('an unbound provider never writes', () async {
      await provider.markAllRead();
      await provider.markRead(_notification(id: 'n1'));

      expect(db.markAllCalls, isEmpty);
      expect(db.readReceipts, isEmpty);
    });
  });

  group('NotificationBell widget', () {
    late _FakeDb db;
    late NotificationProvider provider;

    Future<void> pumpBell(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider<NotificationProvider>.value(
            value: provider,
            child: const Scaffold(
              appBar: null,
              body: Align(
                alignment: Alignment.topRight,
                child: NotificationBell(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    setUp(() {
      db = _FakeDb();
      provider = NotificationProvider(db: db);
      provider.bind(
        recipientId: AppNotificationModel.adminAudience,
        viewerId: 'admin',
      );
    });

    tearDown(() {
      provider.dispose();
      db.dispose();
    });

    testWidgets('shows no badge on an empty inbox', (tester) async {
      db.controllerFor(AppNotificationModel.adminAudience).add(const []);
      await pumpBell(tester);

      expect(find.byIcon(Icons.notifications_none_rounded), findsOneWidget);
      expect(find.text('1'), findsNothing);
    });

    testWidgets('badges the unread count', (tester) async {
      db.controllerFor(AppNotificationModel.adminAudience).add([
        _notification(id: 'n1'),
        _notification(id: 'n2'),
        _notification(id: 'n3', readBy: const ['admin']),
      ]);
      await pumpBell(tester);

      expect(find.byIcon(Icons.notifications_active_rounded), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    });

    testWidgets('caps the badge at 9+ rather than stretching', (tester) async {
      db.controllerFor(AppNotificationModel.adminAudience).add([
        for (var i = 0; i < 14; i++) _notification(id: 'n$i'),
      ]);
      await pumpBell(tester);

      expect(find.text('9+'), findsOneWidget);
    });

    testWidgets('opening the panel lists items and clears the badge', (
      tester,
    ) async {
      db.controllerFor(AppNotificationModel.adminAudience).add([
        _notification(id: 'n1'),
      ]);
      await pumpBell(tester);

      await tester.tap(find.byType(NotificationBell));
      await tester.pumpAndSettle();

      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('New work submitted'), findsWidgets);
      expect(find.text('Yinka logged 3 job(s).'), findsOneWidget);
      expect(db.markAllCalls, [
        AppNotificationModel.adminAudience,
      ], reason: 'opening the bell is the read signal');
    });

    testWidgets('a broken inbox is distinguished from an empty one', (
      tester,
    ) async {
      db
          .controllerFor(AppNotificationModel.adminAudience)
          .addError(StateError('missing index'));
      await pumpBell(tester);

      await tester.tap(find.byType(NotificationBell));
      await tester.pumpAndSettle();

      // A failed listener must not masquerade as a quiet week.
      expect(find.text("Can't load notifications"), findsOneWidget);
      expect(find.text('Nothing yet'), findsNothing);
    });

    testWidgets('an empty inbox says so instead of showing a blank panel', (
      tester,
    ) async {
      db.controllerFor(AppNotificationModel.adminAudience).add(const []);
      await pumpBell(tester);

      await tester.tap(find.byType(NotificationBell));
      await tester.pumpAndSettle();

      expect(find.text('Nothing yet'), findsOneWidget);
    });

    testWidgets('renders without overflow on a small phone', (tester) async {
      // The panel is width-constrained off MediaQuery; a narrow screen must
      // not push it past the edge.
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      db.controllerFor(AppNotificationModel.adminAudience).add([
        _notification(id: 'n1'),
      ]);
      await pumpBell(tester);

      await tester.tap(find.byType(NotificationBell));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });

  group('timeAgo', () {
    final now = DateTime.now();

    test('describes recent activity in relative terms', () {
      expect(timeAgo(now.subtract(const Duration(seconds: 20))), 'Just now');
      expect(timeAgo(now.subtract(const Duration(minutes: 12))), '12 mins ago');
      expect(timeAgo(now.subtract(const Duration(hours: 5))), '5 hrs ago');
      expect(timeAgo(now.subtract(const Duration(days: 3))), '3 days ago');
    });

    test('singular units are not pluralised', () {
      expect(timeAgo(now.subtract(const Duration(minutes: 1))), '1 min ago');
      expect(timeAgo(now.subtract(const Duration(hours: 1))), '1 hr ago');
      expect(timeAgo(now.subtract(const Duration(days: 1))), '1 day ago');
    });

    test('falls back to a date once relative wording stops helping', () {
      // Past a week, "9 days ago" is harder to place than the date itself.
      expect(
        timeAgo(now.subtract(const Duration(days: 9))),
        isNot(contains('ago')),
      );
    });

    test('a date from an earlier year keeps its year', () {
      expect(timeAgo(DateTime(2019, 3, 14)), '14 Mar 2019');
    });

    test('a timestamp slightly in the future reads as just now', () {
      // Clock skew between the writing device and this browser is normal; it
      // must not surface as "in 2 seconds".
      expect(timeAgo(now.add(const Duration(seconds: 30))), 'Just now');
    });
  });
}
