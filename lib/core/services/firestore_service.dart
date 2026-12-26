import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import '../../features/auth/models/worker_model.dart';
import '../../features/auth/models/admin_config_model.dart';
import '../../features/worker/models/job_submission_model.dart';
import '../../features/admin/models/audit_log_model.dart';
import '../../features/payroll/models/payroll_models.dart';
import '../../features/payroll/models/payment_record_model.dart';
import '../../features/payroll/models/paystub_model.dart';
import '../../features/payroll/utils/payroll_format.dart';
import '../../features/admin/models/company_profile_model.dart';
import '../../features/notifications/models/app_notification_model.dart';
import '../../features/schedule/models/shift_model.dart';
import '../../features/admin/models/broadcast_model.dart';
import '../../features/projects/models/project_model.dart';
import '../../features/payroll/models/payroll_scope.dart';
import '../constants/app_constants.dart';
import '../../shared/utils/name_utils.dart';
import 'abstract_db_service.dart';

class FirestoreService implements AbstractDatabaseService {
  FirebaseFirestore get _firestore => FirebaseFirestore.instance;

  // Multi-project Firestore namespace path: timesheet_manager -> app -> {subcollections}
  DocumentReference get _appDoc =>
      _firestore.collection('timesheet_manager').doc('app');

  CollectionReference get _adminRef => _appDoc.collection('admin');
  CollectionReference get _workersRef => _appDoc.collection('workers');
  CollectionReference get _submissionsRef =>
      _appDoc.collection('weekly_submissions');
  CollectionReference get _settingsRef => _appDoc.collection('settings');
  CollectionReference get _logsRef => _appDoc.collection('logs');

  /// One document per week holding the admin's in-progress payroll figures.
  CollectionReference get _payrollInputsRef =>
      _appDoc.collection('payroll_inputs');
  CollectionReference get _notificationsRef =>
      _appDoc.collection('notifications');
  CollectionReference get _deviceTokensRef =>
      _appDoc.collection('device_tokens');
  CollectionReference get _paymentStatusRef =>
      _appDoc.collection('payroll_payment_status');
  CollectionReference get _paystubsRef => _appDoc.collection('paystubs');
  CollectionReference get _deletedWorkersRef =>
      _appDoc.collection('deleted_workers');
  CollectionReference get _broadcastsRef => _appDoc.collection('broadcasts');
  CollectionReference get _broadcastViewsRef =>
      _appDoc.collection('broadcast_views');

  /// One document per project, holding its pay cycle. Doc id is the project
  /// slug, so a submission's project name resolves to its project without a
  /// lookup table.
  CollectionReference get _projectsRef => _appDoc.collection('projects');

  @override
  Future<AdminConfigModel?> getAdminConfig() async {
    final doc = await _adminRef.doc('config').get();
    if (!doc.exists || doc.data() == null) return null;
    return AdminConfigModel.fromMap(doc.data() as Map<String, dynamic>);
  }

  @override
  Future<void> saveAdminConfig(AdminConfigModel config) async {
    await _adminRef.doc('config').set(config.toMap(), SetOptions(merge: true));
  }

  @override
  Future<WorkerModel?> getWorkerByCode(String workerCode) async {
    // Codes and usernames are stored normalized (lowercase), so match in that
    // form — uppercasing here would miss the indexed lookup entirely and fall
    // through to scanning every worker on each session restore.
    final code = workerCode.trim().toLowerCase();

    // 1. Indexed lookup on the stored workerCode.
    final queryByCode = await _workersRef
        .where('workerCode', isEqualTo: code)
        .where('active', isEqualTo: true)
        .limit(1)
        .get();

    if (queryByCode.docs.isNotEmpty) {
      final doc = queryByCode.docs.first;
      return WorkerModel.fromMap(doc.data() as Map<String, dynamic>, doc.id);
    }

    // 2. Fallback for accounts saved before codes were normalized: compare
    //    usernames case-insensitively.
    final queryByName = await _workersRef
        .where('active', isEqualTo: true)
        .get();

    for (final doc in queryByName.docs) {
      final data = doc.data() as Map<String, dynamic>;
      final username = (data['username'] as String? ?? '').trim().toLowerCase();
      if (username == code) {
        return WorkerModel.fromMap(data, doc.id);
      }
    }

    return null;
  }

  @override
  Future<WorkerModel?> getWorkerByUsername(String username) async {
    final target = username.trim().toLowerCase();

    final queryByUsername = await _workersRef
        .where('username', isEqualTo: target)
        .limit(1)
        .get();
    if (queryByUsername.docs.isNotEmpty) {
      final doc = queryByUsername.docs.first;
      return WorkerModel.fromMap(doc.data() as Map<String, dynamic>, doc.id);
    }

    final snapshot = await _workersRef.get();
    for (final doc in snapshot.docs) {
      final data = doc.data() as Map<String, dynamic>;
      final name = (data['username'] as String? ?? '').trim().toLowerCase();
      if (name == target) {
        return WorkerModel.fromMap(data, doc.id);
      }
    }
    return null;
  }

  @override
  Future<List<WorkerModel>> getAllWorkers() async {
    final query = await _workersRef.get();
    return query.docs
        .map(
          (doc) =>
              WorkerModel.fromMap(doc.data() as Map<String, dynamic>, doc.id),
        )
        .toList();
  }

  @override
  Stream<List<WorkerModel>> streamAllWorkers() {
    return _workersRef.snapshots().map((snapshot) {
      return snapshot.docs
          .map(
            (doc) =>
                WorkerModel.fromMap(doc.data() as Map<String, dynamic>, doc.id),
          )
          .toList();
    });
  }

  @override
  Future<void> createWorker(WorkerModel worker) async {
    final docRef = _workersRef.doc();
    final newWorker = worker.copyWith(workerId: docRef.id);
    await docRef.set(newWorker.toMap());
    await addAuditLog(
      'WORKER_CREATED',
      'Admin',
      'Created worker ${worker.username} (${worker.workerCode})',
      referenceId: docRef.id,
    );
    await _notify(
      recipientId: AppNotificationModel.adminAudience,
      type: NotificationType.workerRegistered,
      title: 'New worker account',
      message: '${NameUtils.display(worker.username)} now has an account.',
      referenceId: docRef.id,
    );
  }

  @override
  Future<void> updateWorker(WorkerModel worker) async {
    await _workersRef.doc(worker.workerId).update(worker.toMap());
    await addAuditLog(
      'WORKER_UPDATED',
      'Admin',
      'Updated profile for ${worker.username}',
      referenceId: worker.workerId,
    );
  }

  @override
  Future<void> setWorkerActiveStatus(String workerId, bool active) async {
    await _workersRef.doc(workerId).update({'active': active});
    await addAuditLog(
      'WORKER_DISABLED',
      'Admin',
      'Set active = $active for $workerId',
      referenceId: workerId,
    );
    if (!active) {
      await _notify(
        recipientId: workerId,
        type: NotificationType.accountDisabled,
        title: 'Account suspended',
        message:
            'Your account has been suspended. Contact your admin if this '
            'is unexpected.',
        referenceId: workerId,
      );
    }
  }

  @override
  Future<void> deleteWorker(WorkerModel worker) async {
    final normalized = worker.username.trim().toLowerCase();

    // Written before the delete, not after — if the delete fails partway,
    // it is far safer for a re-login to be wrongly blocked (caught by a
    // support request) than to slip through unblocked.
    await _deletedWorkersRef.doc(normalized).set({
      'username': normalized,
      'deletedAt': FieldValue.serverTimestamp(),
    });
    await _workersRef.doc(worker.workerId).delete();
    await addAuditLog(
      'WORKER_DELETED',
      'Admin',
      'Deleted worker ${worker.username} (${worker.workerCode})',
      referenceId: worker.workerId,
    );
  }

  @override
  Future<bool> isUsernameDeleted(String normalizedUsername) async {
    final doc = await _deletedWorkersRef.doc(normalizedUsername).get();
    return doc.exists;
  }

  @override
  Future<void> createJobSubmission(JobSubmissionModel submission) async {
    final docRef = _submissionsRef.doc();
    final newSub = submission.copyWith(submissionId: docRef.id);
    await docRef.set(newSub.toMap());
    await addAuditLog(
      'WORK_SUBMITTED',
      newSub.username,
      'Submitted ${newSub.jobsCompleted} jobs for ${newSub.account}',
      referenceId: docRef.id,
    );
    await _notify(
      recipientId: AppNotificationModel.adminAudience,
      type: NotificationType.workSubmitted,
      title: 'New work submitted',
      message:
          '${NameUtils.display(newSub.username)} logged '
          '${newSub.jobsCompleted} job(s) for ${newSub.account}.',
      referenceId: newSub.weekId,
    );
  }

  @override
  Future<void> updateJobSubmission(JobSubmissionModel submission) async {
    await _submissionsRef
        .doc(submission.submissionId)
        .update(submission.toMap());
    await addAuditLog(
      'WORK_UPDATED',
      submission.username,
      'Updated submission for ${submission.account}',
      referenceId: submission.submissionId,
    );
    await _notify(
      recipientId: AppNotificationModel.adminAudience,
      type: NotificationType.workUpdated,
      title: 'Work submission edited',
      message:
          '${NameUtils.display(submission.username)} changed their entry for '
          '${submission.account}.',
      referenceId: submission.weekId,
    );
  }

  @override
  Future<void> deleteJobSubmission(String submissionId) async {
    // Read before deleting: once the document is gone there is no way to say
    // whose entry it was, and "a submission was deleted" is not actionable.
    JobSubmissionModel? deleted;
    try {
      final snapshot = await _submissionsRef.doc(submissionId).get();
      final data = snapshot.data() as Map<String, dynamic>?;
      if (data != null) {
        deleted = JobSubmissionModel.fromMap(data, snapshot.id);
      }
    } catch (_) {
      // Not worth blocking the delete over; the notification just gets the
      // generic wording below.
    }

    await _submissionsRef.doc(submissionId).delete();
    await addAuditLog(
      'WORK_DELETED',
      'User',
      'Deleted submission $submissionId',
      referenceId: submissionId,
    );
    await _notify(
      recipientId: AppNotificationModel.adminAudience,
      type: NotificationType.workDeleted,
      title: 'Work submission deleted',
      message: deleted == null
          ? 'A work submission was deleted.'
          : '${NameUtils.display(deleted.username)} deleted their '
                '${deleted.account} entry.',
      referenceId: deleted?.weekId ?? submissionId,
    );
  }

  @override
  Stream<List<JobSubmissionModel>> streamWorkerSubmissions(
    String workerId, {
    String? weekId,
  }) {
    Query query = _submissionsRef.where('workerId', isEqualTo: workerId);
    if (weekId != null && weekId.isNotEmpty) {
      query = query.where('weekId', isEqualTo: weekId);
    }
    return query.snapshots().map((snapshot) {
      final list = snapshot.docs
          .map(
            (doc) => JobSubmissionModel.fromMap(
              doc.data() as Map<String, dynamic>,
              doc.id,
            ),
          )
          .toList();
      list.sort((a, b) {
        final dateCmp = b.date.compareTo(a.date);
        if (dateCmp != 0) return dateCmp;
        return b.createdAt.compareTo(a.createdAt);
      });
      return list;
    });
  }

  @override
  Stream<List<JobSubmissionModel>> streamAllSubmissionsForWeek(String weekId) {
    return _submissionsRef.where('weekId', isEqualTo: weekId).snapshots().map((
      snapshot,
    ) {
      final list = snapshot.docs
          .map(
            (doc) => JobSubmissionModel.fromMap(
              doc.data() as Map<String, dynamic>,
              doc.id,
            ),
          )
          .toList();
      list.sort((a, b) {
        final dateCmp = b.date.compareTo(a.date);
        if (dateCmp != 0) return dateCmp;
        return b.createdAt.compareTo(a.createdAt);
      });
      return list;
    });
  }

  @override
  Stream<List<JobSubmissionModel>> streamAllSubmissions() {
    return _submissionsRef.snapshots().map((snapshot) {
      final list = snapshot.docs
          .map(
            (doc) => JobSubmissionModel.fromMap(
              doc.data() as Map<String, dynamic>,
              doc.id,
            ),
          )
          .toList();
      list.sort((a, b) {
        final dateCmp = b.date.compareTo(a.date);
        if (dateCmp != 0) return dateCmp;
        return b.createdAt.compareTo(a.createdAt);
      });
      return list;
    });
  }

  @override
  Future<List<JobSubmissionModel>> getSubmissionsForWorkerWeek(
    String workerId,
    String weekId,
  ) async {
    final query = await _submissionsRef
        .where('workerId', isEqualTo: workerId)
        .where('weekId', isEqualTo: weekId)
        .get();
    return query.docs
        .map(
          (doc) => JobSubmissionModel.fromMap(
            doc.data() as Map<String, dynamic>,
            doc.id,
          ),
        )
        .toList();
  }

  static Set<String> _paidIdsFrom(Map<String, dynamic>? data) {
    final paid = data?['paidWorkerIds'];
    if (paid is! List) return <String>{};
    return paid.whereType<String>().toSet();
  }

  static Map<String, PaymentRecordModel> _recordsFrom(
    Map<String, dynamic>? data,
  ) {
    final records = data?['records'];
    if (records is! Map) return <String, PaymentRecordModel>{};
    return records.map(
      (workerId, value) => MapEntry(
        workerId as String,
        PaymentRecordModel.fromMap(Map<String, dynamic>.from(value as Map)),
      ),
    );
  }

  /// The pre-split payment record for [scope]'s week, if there is one.
  ///
  /// Payment status used to be filed by week alone, covering every project at
  /// once. Those marks are still true, that money was paid, so a run that has
  /// never been touched shows them rather than claiming nobody was paid. The
  /// first write to a run copies them in and takes over (see
  /// [_writePaymentStatus]), which is what makes a mark revocable again.
  Future<DocumentSnapshot?> _legacyStatusDoc(PayrollScope scope) async {
    final legacyKey = scope.legacyKey;
    if (legacyKey == null) return null;
    try {
      final doc = await _paymentStatusRef.doc(legacyKey).get();
      return doc.exists ? doc : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<Set<String>> streamPaidWorkerIds(PayrollScope scope) {
    return _paymentStatusRef.doc(scope.storageKey).snapshots().asyncMap((
      doc,
    ) async {
      if (doc.exists) return _paidIdsFrom(doc.data() as Map<String, dynamic>?);
      final legacy = await _legacyStatusDoc(scope);
      return _paidIdsFrom(legacy?.data() as Map<String, dynamic>?);
    });
  }

  @override
  Stream<Map<String, Set<String>>> streamAllPaidWorkerIdsPerWeek() {
    return _paymentStatusRef.snapshots().map((snapshot) {
      final result = <String, Set<String>>{};
      for (final doc in snapshot.docs) {
        final data = doc.data() as Map<String, dynamic>?;
        // Runs are filed per project now, so several documents can describe
        // the same period. Unioned: this feeds a company-wide "paid out"
        // total, which does not care which project the money came from.
        final periodId = PayrollScope.parseKey(doc.id).periodId;
        final paid = _paidIdsFrom(data);
        if (paid.isEmpty) continue;
        result.update(
          periodId,
          (existing) => existing..addAll(paid),
          ifAbsent: () => paid,
        );
      }
      return result;
    });
  }

  /// Applies one change to a run's payment status, adopting the pre-split
  /// week record first if this is the run's first write.
  ///
  /// Done in a transaction rather than with `arrayUnion` so the adoption and
  /// the change land together. Two admins marking different people paid at
  /// the same moment still cannot clobber each other, because a conflicting
  /// transaction retries against the committed state.
  Future<void> _writePaymentStatus(
    PayrollScope scope, {
    required String workerId,
    required bool paid,
    PaymentRecordModel? record,
  }) async {
    final ref = _paymentStatusRef.doc(scope.storageKey);
    final legacy = await _legacyStatusDoc(scope);

    await _firestore.runTransaction((txn) async {
      final snapshot = await txn.get(ref);
      final data = snapshot.exists
          ? snapshot.data() as Map<String, dynamic>?
          : (legacy?.data() as Map<String, dynamic>?);

      final paidIds = _paidIdsFrom(data);
      if (paid) {
        paidIds.add(workerId);
      } else {
        paidIds.remove(workerId);
      }

      final records = <String, dynamic>{};
      final existing = data?['records'];
      if (existing is Map) {
        records.addAll(Map<String, dynamic>.from(existing));
      }
      if (record != null) records[workerId] = record.toMap();

      txn.set(ref, {
        'weekId': scope.periodId,
        'periodId': scope.periodId,
        'projectId': scope.projectId,
        'paidWorkerIds': paidIds.toList(),
        'records': records,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    });
  }

  @override
  Future<void> setWorkerPaid(
    PayrollScope scope,
    String workerId,
    bool paid,
  ) async {
    await _writePaymentStatus(scope, workerId: workerId, paid: paid);

    // Only once the status has actually committed. Telling someone they have
    // been paid and then failing the write is the wrong way round.
    if (paid) {
      await _notify(
        recipientId: workerId,
        type: NotificationType.paymentMade,
        title: 'Salary paid',
        message:
            'Your ${scope.projectName} salary for ${scope.period.shortLabel} '
            'has been paid. You can now download your paystub.',
        referenceId: scope.periodId,
      );
    }
  }

  @override
  Stream<Map<String, PaymentRecordModel>> streamPaymentRecords(
    PayrollScope scope,
  ) {
    return _paymentStatusRef.doc(scope.storageKey).snapshots().asyncMap((
      doc,
    ) async {
      if (doc.exists) return _recordsFrom(doc.data() as Map<String, dynamic>?);
      final legacy = await _legacyStatusDoc(scope);
      return _recordsFrom(legacy?.data() as Map<String, dynamic>?);
    });
  }

  @override
  Future<void> setPaymentRecord(
    PayrollScope scope,
    PaymentRecordModel record,
  ) async {
    await _writePaymentStatus(
      scope,
      workerId: record.workerId,
      paid: record.status.isPaid,
      record: record,
    );
  }

  @override
  Future<PaymentRecordModel?> getPaymentRecord(
    PayrollScope scope,
    String workerId,
  ) async {
    final doc = await _paymentStatusRef.doc(scope.storageKey).get();
    var data = doc.data() as Map<String, dynamic>?;
    if (!doc.exists) {
      data = (await _legacyStatusDoc(scope))?.data() as Map<String, dynamic>?;
    }
    return _recordsFrom(data)[workerId];
  }

  @override
  Future<void> savePaystub(PaystubModel paystub) async {
    await _paystubsRef.add(paystub.toMap());

    final payDateStr = DateFormat('d MMMM yyyy').format(paystub.payDate);
    final rawAccount = paystub.employeeSnapshot.accountNumber.trim();
    final maskedAccount = rawAccount.length >= 4
        ? '***${rawAccount.substring(rawAccount.length - 4)}'
        : '***';

    // Names the amount and where it landed, then points at the one screen
    // that can act on it. The account number is masked because notifications
    // surface on a lock screen.
    final amount = PayrollFormat.money(
      paystub.payrollSnapshot.netPay,
      paystub.companySnapshot.currency,
    );
    final friendlyMessage =
        '$amount was paid into your account ending $maskedAccount on '
        '$payDateStr. Open Payment History to view or download your paystub.';

    await _notify(
      recipientId: paystub.workerId,
      type: NotificationType.paystubReady,
      title: 'Payment received',
      message: friendlyMessage,
      referenceId: paystub.weekId,
    );
  }

  @override
  Future<PaystubModel?> getPaystub(String paystubId) async {
    final doc = await _paystubsRef.doc(paystubId).get();
    final data = doc.data() as Map<String, dynamic>?;
    if (data == null) return null;
    return PaystubModel.fromMap(data, doc.id);
  }

  @override
  Stream<List<PaystubModel>> streamWorkerPaystubs(String workerId) {
    return _paystubsRef.where('workerId', isEqualTo: workerId).snapshots().map((
      snap,
    ) {
      final list = snap.docs
          .map(
            (d) => PaystubModel.fromMap(d.data() as Map<String, dynamic>, d.id),
          )
          .toList();
      list.sort((a, b) => b.generatedAt.compareTo(a.generatedAt));
      return list;
    });
  }

  @override
  Stream<List<PaystubModel>> streamAllPaystubs() {
    return _paystubsRef.snapshots().map((snap) {
      final list = snap.docs
          .map(
            (d) => PaystubModel.fromMap(d.data() as Map<String, dynamic>, d.id),
          )
          .toList();
      list.sort((a, b) => b.generatedAt.compareTo(a.generatedAt));
      return list;
    });
  }

  @override
  Future<PaystubModel?> getLatestPaystubFor(
    PayrollScope scope,
    String workerId,
  ) async {
    final snap = await _paystubsRef
        .where('weekId', isEqualTo: scope.periodId)
        .where('workerId', isEqualTo: workerId)
        .get();
    if (snap.docs.isEmpty) return null;

    final list = snap.docs
        .map(
          (d) => PaystubModel.fromMap(d.data() as Map<String, dynamic>, d.id),
        )
        .toList();
    list.sort((a, b) => b.generatedAt.compareTo(a.generatedAt));

    // Narrowed in memory rather than with a third equality filter, because a
    // paystub issued before payroll was split by project carries no project
    // at all and would be excluded by the query outright.
    final ownProject = list.where((p) => p.projectId == scope.projectId);
    if (ownProject.isNotEmpty) return ownProject.first;

    final preSplit = list.where((p) => p.projectId.isEmpty);
    return preSplit.isEmpty ? null : preSplit.first;
  }

  @override
  Future<List<PaystubModel>> getWorkerPaystubsInYear(
    String workerId,
    int year,
  ) async {
    // Filtered on one indexed equality and then narrowed in memory: the year
    // lives inside a nested map (paymentSnapshot.paymentDate) with a fallback
    // to generatedAt, which is not something Firestore can express as a
    // range query. One worker's paystubs are ~52 a year at most, so pulling
    // them all is cheaper than the composite index this would otherwise need.
    final snap = await _paystubsRef
        .where('workerId', isEqualTo: workerId)
        .get();

    final list =
        snap.docs
            .map(
              (d) =>
                  PaystubModel.fromMap(d.data() as Map<String, dynamic>, d.id),
            )
            .where((p) => p.payDate.year == year)
            .toList()
          ..sort((a, b) => a.payDate.compareTo(b.payDate));
    return list;
  }

  // ── Work schedule ─────────────────────────────────────────────────────────

  CollectionReference get _shiftsRef => _appDoc.collection('schedules');

  @override
  Stream<List<ShiftModel>> streamAllShifts() {
    // No filter at all — the whole roster is small enough to hold in memory,
    // and every screen that reads it (the admin board, each worker's card)
    // needs a different slice, so filtering happens client-side.
    return _shiftsRef.snapshots().map((snapshot) {
      final list = snapshot.docs
          .map(
            (doc) =>
                ShiftModel.fromMap(doc.data() as Map<String, dynamic>, doc.id),
          )
          .toList();
      list.sort(ShiftModel.byStart);
      return list;
    });
  }

  @override
  Stream<List<ShiftModel>> streamWorkerShifts(String workerId) {
    return _shiftsRef.where('workerId', isEqualTo: workerId).snapshots().map((
      snapshot,
    ) {
      final list = snapshot.docs
          .map(
            (doc) =>
                ShiftModel.fromMap(doc.data() as Map<String, dynamic>, doc.id),
          )
          .toList();
      list.sort(ShiftModel.byStart);
      return list;
    });
  }

  @override
  Future<void> assignShifts(List<ShiftModel> shifts) async {
    if (shifts.isEmpty) return;

    final batch = _firestore.batch();
    for (final shift in shifts) {
      final docRef = shift.shiftId.isNotEmpty
          ? _shiftsRef.doc(shift.shiftId)
          : _shiftsRef.doc();
      batch.set(docRef, shift.toMap(), SetOptions(merge: true));
    }
    await batch.commit();

    await addAuditLog(
      'SHIFTS_ASSIGNED',
      'Admin',
      'Assigned ${shifts.length} shift(s) for ${shifts.first.workerName}',
      referenceId: shifts.first.workerId,
    );

    // One notification per worker, after the batch has committed — nobody is
    // told about a shift that failed to save.
    for (final shift in shifts) {
      await _notify(
        recipientId: shift.workerId,
        type: NotificationType.shiftScheduled,
        title: 'New shift added to your schedule',
        message:
            'You now cover ${shift.account}, ${shift.timeLabel} '
            '(${shift.durationLabel}), every day until this changes.',
        referenceId: shift.shiftId,
      );
    }
  }

  @override
  Future<void> cancelShift(ShiftModel shift) async {
    await _shiftsRef.doc(shift.shiftId).delete();
    await addAuditLog(
      'SHIFT_CANCELLED',
      'Admin',
      'Removed ${shift.workerName} from ${shift.account} '
          '(${shift.timeLabel})',
      referenceId: shift.shiftId,
    );
    await _notify(
      recipientId: shift.workerId,
      type: NotificationType.shiftCancelled,
      title: 'Shift removed from your schedule',
      message:
          'Your ${shift.account} shift (${shift.timeLabel}) has been '
          'removed from your standing schedule.',
      referenceId: shift.shiftId,
    );
  }

  // ── Notifications ─────────────────────────────────────────────────────────

  @override
  Stream<List<AppNotificationModel>> streamNotifications(String recipientId) {
    // Capped and ordered server-side; an inbox only ever shows the recent tail.
    return _notificationsRef
        .where('recipientId', isEqualTo: recipientId)
        .orderBy('timestamp', descending: true)
        .limit(50)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(
                (doc) => AppNotificationModel.fromMap(
                  doc.data() as Map<String, dynamic>,
                  doc.id,
                ),
              )
              .toList(),
        );
  }

  @override
  Future<void> sendNotification(AppNotificationModel notification) async {
    await _notificationsRef.add({
      ...notification.toMap(),
      // Server clock, not the writer's. A worker whose laptop clock is off by
      // hours would otherwise stamp "3 hrs ago" on work they just submitted,
      // and sort into the wrong place in the admin's inbox.
      'timestamp': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> markNotificationRead(
    String notificationId,
    String viewerId,
  ) async {
    // arrayUnion so two admins reading at once cannot clobber each other.
    await _notificationsRef.doc(notificationId).set({
      'readBy': FieldValue.arrayUnion([viewerId]),
    }, SetOptions(merge: true));
  }

  @override
  Future<void> markAllNotificationsRead(
    String recipientId,
    String viewerId,
  ) async {
    final snapshot = await _notificationsRef
        .where('recipientId', isEqualTo: recipientId)
        .limit(50)
        .get();

    final batch = _firestore.batch();
    for (final doc in snapshot.docs) {
      batch.set(doc.reference, {
        'readBy': FieldValue.arrayUnion([viewerId]),
      }, SetOptions(merge: true));
    }
    await batch.commit();
  }

  // ── Push device tokens ────────────────────────────────────────────────────

  @override
  Future<void> saveDeviceToken({
    required String token,
    required String recipientId,
  }) async {
    if (token.trim().isEmpty) return;
    // The token is the document id: the same browser re-registering overwrites
    // its own row instead of leaving a trail of duplicates that would each get
    // their own copy of every push.
    await _deviceTokensRef.doc(token).set({
      'token': token,
      'recipientId': recipientId,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  @override
  Future<void> deleteDeviceToken(String token) async {
    if (token.trim().isEmpty) return;
    await _deviceTokensRef.doc(token).delete();
  }

  /// Convenience for the triggers below.
  Future<void> _notify({
    required String recipientId,
    required NotificationType type,
    required String title,
    required String message,
    String referenceId = '',
  }) async {
    try {
      await sendNotification(
        AppNotificationModel(
          notificationId: '',
          recipientId: recipientId,
          type: type,
          title: title,
          message: message,
          referenceId: referenceId,
          timestamp: DateTime.now(),
        ),
      );
    } catch (_) {
      // A notification must never be the reason a real write fails.
    }
  }

  // ── Company profile ───────────────────────────────────────────────────────

  /// Single document, so it streams cheaply and every screen can watch it for
  /// branding without extra reads.
  DocumentReference get _companyDoc => _adminRef.doc('company_profile');

  @override
  Stream<CompanyProfileModel> streamCompanyProfile() {
    return _companyDoc.snapshots().map((doc) {
      final data = doc.data() as Map<String, dynamic>?;
      if (data == null) return const CompanyProfileModel();
      return CompanyProfileModel.fromMap(data);
    });
  }

  @override
  Future<CompanyProfileModel> getCompanyProfile() async {
    final doc = await _companyDoc.get();
    final data = doc.data() as Map<String, dynamic>?;
    if (data == null) return const CompanyProfileModel();
    return CompanyProfileModel.fromMap(data);
  }

  @override
  Future<void> saveCompanyProfile(CompanyProfileModel profile) async {
    await _companyDoc.set(
      profile.copyWith(updatedAt: DateTime.now()).toMap(),
      SetOptions(merge: true),
    );
    await addAuditLog(
      'COMPANY_PROFILE_UPDATED',
      'Admin',
      'Updated company profile',
    );
  }

  // ── Projects ──────────────────────────────────────────────────────────────

  static List<ProjectModel> _projectsFrom(QuerySnapshot snapshot) {
    final list = snapshot.docs
        .map(
          (doc) =>
              ProjectModel.fromMap(doc.data() as Map<String, dynamic>, doc.id),
        )
        .toList();
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  @override
  Stream<List<ProjectModel>> streamProjects() {
    return _projectsRef.snapshots().asyncMap((snapshot) async {
      if (snapshot.docs.isEmpty) {
        // Seeds on the first emission rather than only in [getProjects], so a
        // screen that watches the stream without ever reading once still gets
        // the migrated list instead of sitting empty.
        final seeded = await _seedProjectsFromSettings();
        if (seeded.isNotEmpty) return seeded;
      }
      return _projectsFrom(snapshot);
    });
  }

  @override
  Future<List<ProjectModel>> getProjects() async {
    final snapshot = await _projectsRef.get();
    if (snapshot.docs.isEmpty) {
      final seeded = await _seedProjectsFromSettings();
      if (seeded.isNotEmpty) return seeded;
    }
    return _projectsFrom(snapshot);
  }

  @override
  Future<void> saveProject(ProjectModel project) async {
    await _projectsRef
        .doc(project.projectId)
        .set(project.toMap(), SetOptions(merge: true));
    await _syncProjectsListSetting();
    await addAuditLog(
      'PROJECT_SAVED',
      'Admin',
      '${project.name} — ${project.payCycle.label}'
          '${project.active ? '' : ' (inactive)'}',
      referenceId: project.projectId,
    );
  }

  @override
  Future<void> deleteProject(String projectId) async {
    await _projectsRef.doc(projectId).delete();
    await _syncProjectsListSetting();
    await addAuditLog(
      'PROJECT_DELETED',
      'Admin',
      'Removed project $projectId',
      referenceId: projectId,
    );
  }

  /// Creates a project document for every name in the old `projectsList`
  /// setting, once, the first time the collection is found empty.
  ///
  /// Everything is seeded weekly: that is how the app paid before cycles
  /// existed, so it is the only reading that leaves already-saved payroll runs
  /// meaning what they meant when they were saved. The admin changes a cadence
  /// afterwards, deliberately.
  ///
  /// Returns the seeded projects, or an empty list if there was nothing to
  /// seed or the write failed.
  Future<List<ProjectModel>> _seedProjectsFromSettings() async {
    try {
      final settings = await getAppSettings();
      final names = settings['projectsList'] ?? const <String>[];
      if (names.isEmpty) return const [];

      final batch = _firestore.batch();
      final seeded = <ProjectModel>[];
      final seenIds = <String>{};

      for (final name in names) {
        final trimmed = name.trim();
        if (trimmed.isEmpty) continue;
        final project = ProjectModel.create(name: trimmed);
        // Two names slugging to the same id would overwrite each other in the
        // batch; the first one written wins and the duplicate is dropped.
        if (!seenIds.add(project.projectId)) continue;
        batch.set(_projectsRef.doc(project.projectId), project.toMap());
        seeded.add(project);
      }

      if (seeded.isEmpty) return const [];
      await batch.commit();
      return seeded;
    } catch (_) {
      // A failed migration must not leave the app without projects: callers
      // fall back to whatever the collection currently holds, and the next
      // read retries.
      return const [];
    }
  }

  /// Mirrors project names back into the legacy `projectsList` setting.
  ///
  /// The worker submit dialog and its provider still read that string list.
  /// Keeping it in step means projects can be managed as real records now
  /// without every screen having to move in the same release.
  Future<void> _syncProjectsListSetting() async {
    try {
      final snapshot = await _projectsRef.get();
      final names =
          snapshot.docs
              .map(
                (doc) =>
                    ((doc.data() as Map<String, dynamic>)['name'] as String?)
                        ?.trim() ??
                    '',
              )
              .where((name) => name.isNotEmpty)
              .toList()
            ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      if (names.isEmpty) return;
      await _settingsRef.doc('app').set({
        'projectsList': names,
      }, SetOptions(merge: true));
    } catch (_) {
      // Best effort. The projects collection is the source of truth; a stale
      // mirror only affects the not-yet-migrated dropdowns.
    }
  }

  // ── Settings ──────────────────────────────────────────────────────────────

  @override
  Future<Map<String, List<String>>> getAppSettings() async {
    final doc = await _settingsRef.doc('app').get();
    if (!doc.exists || doc.data() == null) {
      return {
        'clientNames': List.from(AppConstants.defaultAccounts),
        'projectsList': List.from(AppConstants.defaultProjects),
      };
    }
    final map = doc.data() as Map<String, dynamic>;
    return {
      'clientNames': List<String>.from(
        map['clientNames'] ?? AppConstants.defaultAccounts,
      ),
      'projectsList': List<String>.from(
        map['projectsList'] ?? AppConstants.defaultProjects,
      ),
    };
  }

  @override
  Future<void> saveAppSettings({
    required List<String> clientNames,
    required List<String> projectsList,
  }) async {
    await _settingsRef.doc('app').set({
      'clientNames': clientNames,
      'projectsList': projectsList,
    }, SetOptions(merge: true));
    await addAuditLog('SETTINGS_UPDATED', 'Admin', 'Updated app categories');
  }

  @override
  Stream<PayrollInput> streamPayrollInputFor(PayrollScope scope) {
    return _payrollInputsRef.doc(scope.storageKey).snapshots().map((doc) {
      final data = doc.data() as Map<String, dynamic>?;
      if (data == null) return const PayrollInput();
      return PayrollInput.fromMap(data);
    });
  }

  @override
  Future<PayrollInput> getPayrollInputFor(PayrollScope scope) async {
    final doc = await _payrollInputsRef.doc(scope.storageKey).get();
    final data = doc.data() as Map<String, dynamic>?;
    if (data != null) return PayrollInput.fromMap(data);

    // Nothing saved for this run. Anything filed under the bare week is from
    // before payroll was split by project and is offered to the admin
    // explicitly rather than adopted here, so one run's pool cannot silently
    // become every project's pool.
    return const PayrollInput();
  }

  @override
  Future<PayrollInput?> getLegacyPayrollInputFor(PayrollScope scope) async {
    final legacyKey = scope.legacyKey;
    if (legacyKey == null) return null;

    try {
      // Only offered while the run itself is untouched: once the admin has
      // typed anything, pre-split figures are no longer a useful suggestion.
      final scoped = await _payrollInputsRef.doc(scope.storageKey).get();
      if (scoped.exists) return null;

      final doc = await _payrollInputsRef.doc(legacyKey).get();
      final data = doc.data() as Map<String, dynamic>?;
      if (data == null) return null;
      return PayrollInput.fromMap(data);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> savePayrollInputFor(
    PayrollScope scope,
    PayrollInput input,
  ) async {
    // Not merged: removing a fixed deduction has to actually remove it, and a
    // merge would leave the old array element behind.
    await _payrollInputsRef.doc(scope.storageKey).set({
      ...input.toMap(),
      'projectId': scope.projectId,
      'periodId': scope.periodId,
    });
  }

  @override
  Future<void> clearPayrollInputFor(PayrollScope scope) async {
    await _payrollInputsRef.doc(scope.storageKey).delete();
  }

  // ── Maintenance ───────────────────────────────────────────────────────────

  CollectionReference _collectionFor(ClearableData kind) => switch (kind) {
    ClearableData.submissions => _submissionsRef,
    ClearableData.payrollInputs => _payrollInputsRef,
    ClearableData.paymentRecords => _paymentStatusRef,
    ClearableData.paystubs => _paystubsRef,
    ClearableData.schedules => _shiftsRef,
    ClearableData.notifications => _notificationsRef,
    ClearableData.broadcasts => _broadcastsRef,
    ClearableData.auditLogs => _logsRef,
  };

  @override
  Future<Map<ClearableData, int>> clearData(Set<ClearableData> kinds) async {
    final deleted = <ClearableData, int>{};

    for (final kind in kinds) {
      deleted[kind] = await _deleteAll(_collectionFor(kind));
    }

    // Logged last, and only if the trail itself survived — writing it first
    // would just delete it again, and writing it into a wiped log would be
    // the only entry left standing.
    if (!kinds.contains(ClearableData.auditLogs)) {
      final summary = deleted.entries
          .map((e) => '${e.key.label}: ${e.value}')
          .join(', ');
      await addAuditLog('DATA_CLEARED', 'Admin', 'Cleared — $summary');
    }

    return deleted;
  }

  /// Deletes every document in [ref], in batches.
  ///
  /// Firestore caps a write batch at 500 operations, so a collection with
  /// more documents than that has to be walked in chunks rather than deleted
  /// in one commit.
  Future<int> _deleteAll(CollectionReference ref) async {
    const chunkSize = 400;
    var total = 0;

    while (true) {
      final snapshot = await ref.limit(chunkSize).get();
      if (snapshot.docs.isEmpty) break;

      final batch = _firestore.batch();
      for (final doc in snapshot.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
      total += snapshot.docs.length;

      if (snapshot.docs.length < chunkSize) break;
    }

    return total;
  }

  // ── Broadcasts ─────────────────────────────────────────────────────────────

  @override
  Future<void> createBroadcast(BroadcastModel broadcast) async {
    final ref = _broadcastsRef.doc();
    final model = broadcast.copyWith(id: ref.id);
    await ref.set(model.toMap());
    await addAuditLog(
      'BROADCAST_CREATED',
      broadcast.createdBy,
      'Created broadcast "${broadcast.title}"',
    );

    if (broadcast.isActive) {
      try {
        final workers = await getAllWorkers();
        for (final worker in workers) {
          if (worker.active) {
            await _notify(
              recipientId: worker.workerId,
              type: NotificationType.general,
              title: '📢 Broadcast: ${broadcast.title}',
              message: broadcast.content,
              referenceId: ref.id,
            );
          }
        }
      } catch (e) {
        debugPrint('Push: error sending broadcast notifications — $e');
      }
    }
  }

  @override
  Future<void> updateBroadcast(BroadcastModel broadcast) async {
    await _broadcastsRef
        .doc(broadcast.id)
        .update(broadcast.copyWith(updatedAt: DateTime.now()).toMap());
    await addAuditLog(
      'BROADCAST_UPDATED',
      broadcast.createdBy,
      'Updated broadcast "${broadcast.title}"',
    );
  }

  @override
  Future<void> deleteBroadcast(String broadcastId) async {
    await _broadcastsRef.doc(broadcastId).delete();
    await addAuditLog(
      'BROADCAST_DELETED',
      'Admin',
      'Deleted broadcast $broadcastId',
    );
  }

  @override
  Stream<List<BroadcastModel>> streamAllBroadcasts() {
    return _broadcastsRef
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs
              .map(
                (doc) => BroadcastModel.fromMap(
                  doc.data() as Map<String, dynamic>,
                  doc.id,
                ),
              )
              .toList();
        });
  }

  @override
  Future<List<BroadcastModel>> getEligibleBroadcastsForWorker(
    String workerId,
  ) async {
    final activeQuery = await _broadcastsRef
        .where('isActive', isEqualTo: true)
        .get();

    if (activeQuery.docs.isEmpty) return [];

    final activeBroadcasts = activeQuery.docs
        .map(
          (doc) => BroadcastModel.fromMap(
            doc.data() as Map<String, dynamic>,
            doc.id,
          ),
        )
        .toList();

    final todayStr = DateTime.now().toIso8601String().substring(0, 10);
    final eligible = <BroadcastModel>[];

    for (final broadcast in activeBroadcasts) {
      final viewDocId = '${broadcast.id}_$workerId';
      final viewDoc = await _broadcastViewsRef.doc(viewDocId).get();

      if (!viewDoc.exists || viewDoc.data() == null) {
        eligible.add(broadcast);
        continue;
      }

      final data = viewDoc.data() as Map<String, dynamic>;

      if (broadcast.isOneTime) {
        final isDismissed = data['isDismissed'] as bool? ?? false;
        if (!isDismissed) {
          eligible.add(broadcast);
        }
      } else if (broadcast.isOncePerDay) {
        final seenDates = List<String>.from(data['seenDates'] as List? ?? []);
        if (!seenDates.contains(todayStr)) {
          eligible.add(broadcast);
        }
      }
    }

    return eligible;
  }

  @override
  Future<void> recordBroadcastDismissal(
    String broadcastId,
    String workerId,
    String displayType,
  ) async {
    final viewDocId = '${broadcastId}_$workerId';
    final docRef = _broadcastViewsRef.doc(viewDocId);
    final todayStr = DateTime.now().toIso8601String().substring(0, 10);

    if (displayType == BroadcastDisplayType.oneTime) {
      await docRef.set({
        'broadcastId': broadcastId,
        'workerId': workerId,
        'isDismissed': true,
        'lastSeenAt': Timestamp.now(),
      }, SetOptions(merge: true));
    } else {
      await docRef.set({
        'broadcastId': broadcastId,
        'workerId': workerId,
        'lastSeenAt': Timestamp.now(),
        'seenDates': FieldValue.arrayUnion([todayStr]),
      }, SetOptions(merge: true));
    }
  }

  @override
  Future<int> getBroadcastAcknowledgmentCount(String broadcastId) async {
    final query = await _broadcastViewsRef
        .where('broadcastId', isEqualTo: broadcastId)
        .get();
    return query.docs.length;
  }

  @override
  Future<void> resetBroadcastViewHistory(String broadcastId) async {
    final query = await _broadcastViewsRef
        .where('broadcastId', isEqualTo: broadcastId)
        .get();

    final batch = _firestore.batch();
    for (final doc in query.docs) {
      batch.delete(doc.reference);
    }
    await batch.commit();
    await addAuditLog(
      'BROADCAST_VIEWS_RESET',
      'Admin',
      'Reset view history for broadcast $broadcastId',
    );
  }

  // ── Audit log ─────────────────────────────────────────────────────────────

  @override
  Future<void> addAuditLog(
    String action,
    String performedBy,
    String details, {
    String? referenceId,
  }) async {
    final docRef = _logsRef.doc();
    final log = AuditLogModel(
      logId: docRef.id,
      action: action,
      performedBy: performedBy,
      details: details,
      timestamp: DateTime.now(),
    );
    await docRef.set(log.toMap());
  }

  @override
  Stream<List<AuditLogModel>> streamAuditLogs() {
    return _logsRef
        .orderBy('timestamp', descending: true)
        .limit(50)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs
              .map(
                (doc) => AuditLogModel.fromMap(
                  doc.data() as Map<String, dynamic>,
                  doc.id,
                ),
              )
              .toList();
        });
  }
}
