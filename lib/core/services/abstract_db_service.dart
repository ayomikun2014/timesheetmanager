import '../../features/auth/models/worker_model.dart';
import '../../features/auth/models/admin_config_model.dart';
import '../../features/worker/models/job_submission_model.dart';
import '../../features/admin/models/audit_log_model.dart';
import '../../features/payroll/models/payroll_models.dart';
import '../../features/payroll/models/payment_record_model.dart';
import '../../features/payroll/models/paystub_model.dart';
import '../../features/admin/models/company_profile_model.dart';
import '../../features/notifications/models/app_notification_model.dart';
import '../../features/schedule/models/shift_model.dart';
import '../../features/admin/models/broadcast_model.dart';
import '../../features/projects/models/project_model.dart';
import '../../features/payroll/models/payroll_scope.dart';

abstract class AbstractDatabaseService {
  // Admin Config
  Future<AdminConfigModel?> getAdminConfig();
  Future<void> saveAdminConfig(AdminConfigModel config);

  // Workers
  Future<WorkerModel?> getWorkerByCode(String workerCode);

  /// Case-insensitive lookup by username, INCLUDING inactive accounts.
  /// Used for authentication and enforcing one-account-per-name.
  Future<WorkerModel?> getWorkerByUsername(String username);
  Future<List<WorkerModel>> getAllWorkers();
  Stream<List<WorkerModel>> streamAllWorkers();
  Future<void> createWorker(WorkerModel worker);
  Future<void> updateWorker(WorkerModel worker);
  Future<void> setWorkerActiveStatus(String workerId, bool active);

  /// Permanently removes a worker's account (credentials and personal/bank
  /// details). Their timesheet and payroll history is left untouched — that
  /// is the business's financial record, not the worker's.
  ///
  /// Also leaves a tombstone under their normalized name so a later login
  /// attempt is told the account was deleted rather than silently creating a
  /// fresh one.
  Future<void> deleteWorker(WorkerModel worker);

  /// Whether [normalizedUsername] belongs to a deleted account — checked
  /// before auto-registration so a deleted worker sees a real message
  /// instead of unknowingly starting a new account.
  Future<bool> isUsernameDeleted(String normalizedUsername);

  // Job Submissions
  Future<void> createJobSubmission(JobSubmissionModel submission);
  Future<void> updateJobSubmission(JobSubmissionModel submission);
  Future<void> deleteJobSubmission(String submissionId);
  Stream<List<JobSubmissionModel>> streamWorkerSubmissions(
    String workerId, {
    String? weekId,
  });
  Stream<List<JobSubmissionModel>> streamAllSubmissionsForWeek(String weekId);
  Stream<List<JobSubmissionModel>> streamAllSubmissions();
  Future<List<JobSubmissionModel>> getSubmissionsForWorkerWeek(
    String workerId,
    String weekId,
  );

  /// Which workers the admin has marked paid for one payroll run, keyed by
  /// workerId. Kept separate from snapshots so the admin can track payouts
  /// without having to save a payroll run first.
  ///
  /// A run with nothing recorded yet falls back to the pre-split record for
  /// the same week, when there is one — see [setPaymentRecord].
  Stream<Set<String>> streamPaidWorkerIds(PayrollScope scope);

  /// Marks one worker paid/unpaid within [scope].
  Future<void> setWorkerPaid(PayrollScope scope, String workerId, bool paid);

  /// Full payment detail for every worker tracked in [scope] (status,
  /// method, reference, notes...), keyed by workerId. Sits alongside
  /// [streamPaidWorkerIds] — this is the richer record the "Mark as Paid"
  /// workflow writes; that boolean stream keeps being written too so nothing
  /// reading it needs to change.
  Stream<Map<String, PaymentRecordModel>> streamPaymentRecords(
    PayrollScope scope,
  );

  /// Saves one worker's payment record within [scope] and keeps
  /// [streamPaidWorkerIds] in sync with it.
  ///
  /// The first write for a run adopts whatever the pre-split week record
  /// held, so marks made before payroll was split by project are carried
  /// forward rather than appearing to vanish — and from then on this run's
  /// own record is the only authority, so a mark can be taken back.
  Future<void> setPaymentRecord(PayrollScope scope, PaymentRecordModel record);

  /// One worker's payment record for one run, if any — used to regenerate a
  /// paystub from the payment detail already on file, without re-asking the
  /// admin for it.
  Future<PaymentRecordModel?> getPaymentRecord(
    PayrollScope scope,
    String workerId,
  );

  // Paystubs
  /// Saves a generated paystub. Paystub IDs are never reused — regenerating
  /// one creates a new document so earlier downloads keep working.
  Future<void> savePaystub(PaystubModel paystub);

  Future<PaystubModel?> getPaystub(String paystubId);

  // No single-paystub delete: the worker profile's lifetime earnings are the
  // sum of these records, so removing one erases money that was actually paid.
  // Bulk removal for a fresh start still exists via clearData(paystubs).

  /// One worker's own paystubs, newest first.
  Stream<List<PaystubModel>> streamWorkerPaystubs(String workerId);

  /// Every paystub ever issued, newest first (admin only).
  Stream<List<PaystubModel>> streamAllPaystubs();

  /// The most recently generated paystub for one worker's payroll run, if
  /// any — used to decide whether "Download" or "Generate" should show.
  Future<PaystubModel?> getLatestPaystubFor(
    PayrollScope scope,
    String workerId,
  );

  /// Every paystub already issued to [workerId] whose pay date falls in
  /// [year] — the running total a new payslip's year-to-date column builds
  /// on. Ordered oldest first.
  Future<List<PaystubModel>> getWorkerPaystubsInYear(
    String workerId,
    int year,
  );

  // Company profile
  /// The employer details shown on paystubs, reports and app branding.
  Stream<CompanyProfileModel> streamCompanyProfile();
  Future<CompanyProfileModel> getCompanyProfile();
  Future<void> saveCompanyProfile(CompanyProfileModel profile);

  /// Map of weekId -> Set of workerIds marked as paid for that week.
  Stream<Map<String, Set<String>>> streamAllPaidWorkerIdsPerWeek();

  // Projects
  //
  // A project owns its pay cycle, so this is config rather than accumulated
  // data — never wiped by [clearData], same as the account list.
  //
  // Both reads seed themselves from the old `projectsList` string setting the
  // first time they run against an app that predates this collection, so an
  // upgrade never lands on an empty project list.
  Stream<List<ProjectModel>> streamProjects();
  Future<List<ProjectModel>> getProjects();

  /// Creates or updates one project. Merged, so a caller holding a partially
  /// stale copy cannot blank fields it did not mean to touch.
  Future<void> saveProject(ProjectModel project);

  /// Permanently removes a project. Submissions, payroll runs and paystubs
  /// already recorded against it are left alone — deactivating is what the UI
  /// offers, and this exists for a project created by mistake.
  Future<void> deleteProject(String projectId);

  // Settings
  Future<Map<String, List<String>>> getAppSettings();
  Future<void> saveAppSettings({
    required List<String> clientNames,
    required List<String> projectsList,
  });

  // Payroll input — one saved set of figures per payroll run.
  //
  // Scoped to a project and one of its pay periods rather than held globally:
  // the exchange rate, salary pool, uncleared hours and per-worker fixed
  // deductions all describe one specific run, and sharing a document let one
  // run's figures follow the admin into the next.
  //
  // Stored server-side, so a part-finished run survives logging out, clearing
  // browser data, or moving to another device.
  Stream<PayrollInput> streamPayrollInputFor(PayrollScope scope);
  Future<PayrollInput> getPayrollInputFor(PayrollScope scope);
  Future<void> savePayrollInputFor(PayrollScope scope, PayrollInput input);
  Future<void> clearPayrollInputFor(PayrollScope scope);

  /// Figures saved for [scope]'s week before payroll was split by project, if
  /// any are still there and this run has none of its own.
  ///
  /// Deliberately not adopted automatically. A pre-split run covered every
  /// project at once, so there is no way to know which project should inherit
  /// its pool — handing the same figures to all of them would invent money.
  /// The admin is offered them and picks.
  Future<PayrollInput?> getLegacyPayrollInputFor(PayrollScope scope);

  // Work schedule
  /// The whole standing roster, for the admin's schedule board. Not scoped to
  /// a week — a shift here recurs daily until removed or changed.
  Stream<List<ShiftModel>> streamAllShifts();

  /// One worker's own shifts, newest week first.
  Stream<List<ShiftModel>> streamWorkerShifts(String workerId);

  /// Saves a batch of shifts and tells each affected worker.
  ///
  /// Batched because the admin assigns a slot to several people at once —
  /// either the whole assignment lands or none of it does.
  Future<void> assignShifts(List<ShiftModel> shifts);

  /// Removes a shift and notifies the worker it was taken off them.
  Future<void> cancelShift(ShiftModel shift);

  // Notifications
  /// Notifications for one viewer: their own, newest first. Pass
  /// [AppNotificationModel.adminAudience] for the admin inbox.
  Stream<List<AppNotificationModel>> streamNotifications(String recipientId);

  Future<void> sendNotification(AppNotificationModel notification);

  /// Marks one notification read for [viewerId] only — the admin inbox is
  /// shared, so reads are tracked per viewer rather than as a single flag.
  Future<void> markNotificationRead(String notificationId, String viewerId);

  Future<void> markAllNotificationsRead(String recipientId, String viewerId);

  // Push device tokens
  /// Registers one browser/device for push, against the audience it should
  /// receive. Keyed by the token itself so re-registering the same browser
  /// updates rather than duplicates.
  Future<void> saveDeviceToken({
    required String token,
    required String recipientId,
  });

  /// Drops a token — on logout, or when the browser reports it as stale.
  Future<void> deleteDeviceToken(String token);

  // Maintenance
  /// Permanently deletes every document in the chosen [kinds].
  ///
  /// Returns how many documents each kind actually lost, so the caller can
  /// report what happened rather than claim a blanket success.
  Future<Map<ClearableData, int>> clearData(Set<ClearableData> kinds);

  // Broadcasts
  Future<void> createBroadcast(BroadcastModel broadcast);
  Future<void> updateBroadcast(BroadcastModel broadcast);
  Future<void> deleteBroadcast(String broadcastId);
  Stream<List<BroadcastModel>> streamAllBroadcasts();
  Future<List<BroadcastModel>> getEligibleBroadcastsForWorker(String workerId);
  Future<void> recordBroadcastDismissal(
    String broadcastId,
    String workerId,
    String displayType,
  );
  Future<int> getBroadcastAcknowledgmentCount(String broadcastId);
  Future<void> resetBroadcastViewHistory(String broadcastId);

  // Audit Logs
  Future<void> addAuditLog(
    String action,
    String performedBy,
    String details, {
    String? referenceId,
  });
  Stream<List<AuditLogModel>> streamAuditLogs();
}

/// A category of operational data an admin can wipe from Admin Settings.
///
/// Deliberately excludes anything that is *configuration* or an *account*
/// rather than accumulated data: worker accounts, the company profile, the
/// admin PIN, the account list, the projects and their pay cycles, push
/// tokens and deleted-name
/// tombstones all survive a clear. Those have their own targeted controls
/// (a worker is deleted one at a time, with its own warning) and wiping them
/// wholesale would lock the admin out of their own app.
enum ClearableData {
  submissions(
    'Timesheet submissions',
    'Every logged job and its hours, for all workers and all weeks.',
  ),
  payrollInputs(
    'Payroll figures',
    'The saved exchange rate, salary pool, uncleared hours and fixed '
        'deductions for every week.',
  ),
  paymentRecords(
    'Payment records',
    'Which workers were marked paid, and the payment details captured.',
  ),
  paystubs(
    'Issued paystubs',
    "Workers lose access to every payslip already in their history.",
  ),
  schedules(
    'Working schedule',
    'Every standing shift on the schedule board.',
  ),
  notifications(
    'Notifications',
    'The admin and worker notification inboxes.',
  ),
  broadcasts(
    'Broadcasts',
    'All broadcast messages and user view history.',
  ),
  auditLogs('Audit logs', 'The activity trail of who did what, and when.');

  final String label;
  final String description;
  const ClearableData(this.label, this.description);
}
