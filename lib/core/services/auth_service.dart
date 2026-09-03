import 'package:shared_preferences/shared_preferences.dart';
import '../../features/auth/models/worker_model.dart';
import '../../features/auth/models/admin_config_model.dart';
import '../../features/notifications/models/app_notification_model.dart';
import '../../shared/utils/name_utils.dart';
import '../constants/app_constants.dart';
import 'abstract_db_service.dart';
import 'firestore_service.dart';
import 'crypto_service.dart';

class AuthService {
  final AbstractDatabaseService _db = FirestoreService();

  /// Checks if admin setup has been initialized
  Future<bool> isAdminInitialized() async {
    final config = await _db.getAdminConfig();
    return config?.initialized ?? false;
  }

  /// Initial setup for Admin Code (Hashes code using SHA256)
  Future<bool> initializeAdminCode(
    String rawCode, {
    String companyName = 'Time Sheet Manager',
  }) async {
    final hash = CryptoService.hashPassword(rawCode);
    final config = AdminConfigModel(
      initialized: true,
      adminCodeHash: hash,
      companyName: companyName,
      createdAt: DateTime.now(),
    );
    await _db.saveAdminConfig(config);
    return true;
  }

  /// Validates Admin Code against stored SHA256 hash
  Future<bool> loginAdmin(String rawCode) async {
    final config = await _db.getAdminConfig();
    if (config == null || !config.initialized) return false;

    final isValid = CryptoService.verifyPassword(rawCode, config.adminCodeHash);
    if (isValid) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(AppConstants.keyIsAdmin, true);
      // Admin and worker sessions are mutually exclusive, so drop any saved
      // worker alongside setting the admin flag.
      await prefs.remove(AppConstants.keyWorkerCode);
      await prefs.remove(AppConstants.keyUsername);
    }
    return isValid;
  }

  /// Whether a previously authenticated admin session is still saved, so the
  /// session survives a page reload instead of living only in memory.
  Future<bool> getSavedIsAdmin() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(AppConstants.keyIsAdmin) ?? false;
  }

  /// Changes Admin PIN after verifying current PIN
  Future<String?> changeAdminPin({
    required String currentPin,
    required String newPin,
  }) async {
    final cur = currentPin.trim();
    final nPin = newPin.trim();

    if (cur.isEmpty) return 'Please enter your current PIN.';
    if (nPin.isEmpty) return 'Please enter a new PIN.';
    if (nPin.length < 4) return 'New PIN must be at least 4 digits/characters.';

    final config = await _db.getAdminConfig();
    if (config == null || !config.initialized) {
      return 'Admin account is not initialized.';
    }

    if (!CryptoService.verifyPassword(cur, config.adminCodeHash)) {
      return 'Current PIN is incorrect.';
    }

    final newHash = CryptoService.hashPassword(nPin);
    final updatedConfig = AdminConfigModel(
      initialized: true,
      adminCodeHash: newHash,
      companyName: config.companyName,
      createdAt: config.createdAt,
    );

    await _db.saveAdminConfig(updatedConfig);
    return null;
  }

  /// Validates Worker Code and loads profile
  Future<WorkerModel?> loginWorkerByCode(String rawWorkerCode) async {
    final worker = await _db.getWorkerByCode(rawWorkerCode);
    if (worker != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConstants.keyWorkerCode, worker.workerCode);
      await prefs.setString(AppConstants.keyUsername, worker.username);

      // Update last login timestamp
      final updatedWorker = worker.copyWith(lastLogin: DateTime.now());
      await _db.updateWorker(updatedWorker);
    }
    return worker;
  }

  /// Logs in an existing worker, or registers a new one, using Name + Password.
  ///
  /// Names are case-insensitive and stored in a normalized (lowercase) form, so
  /// there is exactly one account per name. A brand-new name creates an account
  /// with the supplied password. Existing accounts require the matching
  /// password; legacy accounts with no password set adopt the password used on
  /// their next successful login.
  Future<Map<String, dynamic>> loginOrRegisterWorker(
    String inputName,
    String password,
  ) async {
    final cleanName = NameUtils.normalize(inputName);
    final pass = password.trim();

    if (cleanName.isEmpty) {
      return {
        'worker': null,
        'isNew': false,
        'error': 'Please enter your name.',
      };
    }
    if (pass.isEmpty) {
      return {
        'worker': null,
        'isNew': false,
        'error': 'Please enter your password.',
      };
    }

    var worker = await _db.getWorkerByUsername(cleanName);
    bool isNew = false;

    if (worker == null) {
      // A deleted account leaves no worker doc behind, so without this check
      // its old name would look free and quietly start a brand-new account.
      if (await _db.isUsernameDeleted(cleanName)) {
        return {
          'worker': null,
          'isNew': false,
          'error': 'This account has been deleted. Please contact your admin.',
        };
      }

      // Register a brand-new account with this password.
      final newWorker = WorkerModel(
        workerId: '',
        workerCode: cleanName,
        username: cleanName,
        active: true,
        passwordHash: CryptoService.hashPassword(pass),
        createdAt: DateTime.now(),
        lastLogin: DateTime.now(),
      );
      await _db.createWorker(newWorker);
      worker = await _db.getWorkerByUsername(cleanName);
      isNew = true;
    } else {
      if (!worker.active) {
        return {
          'worker': null,
          'isNew': false,
          'error': 'This account has been suspended. Please contact your admin.',
        };
      }

      if (worker.hasPassword) {
        // Verify against the stored password.
        if (!CryptoService.verifyPassword(pass, worker.passwordHash)) {
          return {
            'worker': null,
            'isNew': false,
            'error': 'Incorrect password. Please try again.',
          };
        }
      } else {
        // Legacy account without a password — set it on this login.
        worker = worker.copyWith(
          passwordHash: CryptoService.hashPassword(pass),
        );
        await _db.updateWorker(worker);
      }
    }

    if (worker == null) {
      return {
        'worker': null,
        'isNew': false,
        'error': 'Failed to log in or create account.',
      };
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.keyWorkerCode, worker.workerCode);
    await prefs.setString(AppConstants.keyUsername, worker.username);

    final updatedWorker = worker.copyWith(lastLogin: DateTime.now());
    await _db.updateWorker(updatedWorker);

    return {'worker': updatedWorker, 'isNew': isNew, 'error': null};
  }

  /// Renames the signed-in worker, enforcing that the new name is not already
  /// taken by another account. Passwords are changed separately via
  /// [changeWorkerPassword], which verifies the current one first.
  Future<WorkerModel> updateWorkerProfile({
    required WorkerModel current,
    required String newName,
  }) async {
    final normalized = NameUtils.normalize(newName);
    if (normalized.isEmpty) {
      throw Exception('Name cannot be empty.');
    }

    if (normalized != current.username) {
      final existing = await _db.getWorkerByUsername(normalized);
      if (existing != null && existing.workerId != current.workerId) {
        throw Exception(
          'The name "${NameUtils.display(normalized)}" is already taken.',
        );
      }
    }

    final updated = current.copyWith(
      username: normalized,
      workerCode: normalized,
    );

    await _db.updateWorker(updated);

    if (normalized != current.username) {
      await _notify(
        recipientId: AppNotificationModel.adminAudience,
        type: NotificationType.profileUpdated,
        title: 'Worker renamed',
        message:
            '${NameUtils.display(current.username)} is now '
            '${NameUtils.display(normalized)}.',
        referenceId: updated.workerId,
      );
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.keyWorkerCode, updated.workerCode);
    await prefs.setString(AppConstants.keyUsername, updated.username);

    return updated;
  }

  /// Updates the signed-in worker's profile photo.
  Future<WorkerModel> updateWorkerPhoto({
    required WorkerModel current,
    required String photoUrl,
    required String photoPath,
  }) async {
    final updated = current.copyWith(
      photoUrl: photoUrl,
      photoPath: photoPath,
    );
    await _db.updateWorker(updated);
    return updated;
  }

  /// Changes the signed-in worker's password, verifying the current one first
  /// so a walk-up on an unlocked session can't silently take over the account.
  ///
  /// Returns null on success, or a message describing what went wrong.
  Future<String?> changeWorkerPassword({
    required WorkerModel current,
    required String currentPassword,
    required String newPassword,
  }) async {
    final cur = currentPassword.trim();
    final next = newPassword.trim();

    if (next.isEmpty) return 'Please enter a new password.';
    if (next.length < 4) {
      return 'New password must be at least 4 characters.';
    }

    // Accounts created before passwords existed adopt one on first login, so
    // in practice there is always a hash to check against.
    if (current.hasPassword) {
      if (cur.isEmpty) return 'Please enter your current password.';
      if (!CryptoService.verifyPassword(cur, current.passwordHash)) {
        return 'Current password is incorrect.';
      }
      if (CryptoService.verifyPassword(next, current.passwordHash)) {
        return 'New password must be different from your current one.';
      }
    }

    await _db.updateWorker(
      current.copyWith(passwordHash: CryptoService.hashPassword(next)),
    );
    return null;
  }

  /// Sets a new password for [worker] on the admin's authority, without
  /// knowing the old one — passwords are hashed and cannot be recovered, so
  /// this is how a locked-out worker gets back in.
  ///
  /// Returns null on success, or a message describing what went wrong.
  Future<String?> resetWorkerPassword({
    required WorkerModel worker,
    required String newPassword,
  }) async {
    final next = newPassword.trim();
    if (next.isEmpty) return 'Please enter a new password.';
    if (next.length < 4) {
      return 'New password must be at least 4 characters.';
    }

    await _db.updateWorker(
      worker.copyWith(passwordHash: CryptoService.hashPassword(next)),
    );
    await _db.addAuditLog(
      'WORKER_PASSWORD_RESET',
      'Admin',
      'Reset password for ${NameUtils.display(worker.username)}',
      referenceId: worker.workerId,
    );
    await _notify(
      recipientId: worker.workerId,
      type: NotificationType.passwordReset,
      title: 'Password reset',
      message:
          'Your admin set a new password for your account. Use it on your '
          'next sign-in, then change it from your profile.',
      referenceId: worker.workerId,
    );
    return null;
  }

  /// Saves the payment details the admin needs in order to pay this worker.
  Future<WorkerModel> updateBankDetails({
    required WorkerModel current,
    required String accountName,
    required String accountNumber,
    required String bankName,
  }) async {
    final number = accountNumber.trim();
    if (number.isEmpty) {
      throw Exception('Account number cannot be empty.');
    }
    if (accountName.trim().isEmpty) {
      throw Exception('Account name cannot be empty.');
    }
    if (bankName.trim().isEmpty) {
      throw Exception('Bank name cannot be empty.');
    }

    final updated = current.copyWith(
      accountName: accountName.trim(),
      accountNumber: number,
      bankName: bankName.trim(),
    );
    await _db.updateWorker(updated);

    // Payment details changing is something the admin needs to see before the
    // next payout run, so it goes to the admin rather than back to the worker.
    final isFirstTime = current.accountNumber.trim().isEmpty;
    await _notify(
      recipientId: AppNotificationModel.adminAudience,
      type: NotificationType.bankDetailsUpdated,
      title: isFirstTime ? 'Bank details added' : 'Bank details changed',
      message:
          '${NameUtils.display(current.username)} '
          '${isFirstTime ? 'added' : 'updated'} their payment details '
          '(${updated.bankName}).',
      referenceId: updated.workerId,
    );
    return updated;
  }

  /// Saves the employment profile a worker must complete before a paystub can
  /// be issued for them (see [WorkerModel.hasEmploymentProfile]).
  Future<WorkerModel> updateEmploymentProfile({
    required WorkerModel current,
    required String fullLegalName,
    required String phone,
    required String email,
    required String address,
    required String city,
    required String state,
    required String country,
    String postalCode = '',
  }) async {
    if (fullLegalName.trim().isEmpty) {
      throw Exception('Full legal name cannot be empty.');
    }
    if (phone.trim().isEmpty) {
      throw Exception('Phone number cannot be empty.');
    }
    if (email.trim().isEmpty) {
      throw Exception('Email address cannot be empty.');
    }
    if (address.trim().isEmpty || city.trim().isEmpty) {
      throw Exception('Residential address and city cannot be empty.');
    }
    if (state.trim().isEmpty || country.trim().isEmpty) {
      throw Exception('State and country cannot be empty.');
    }

    final isFirstTime = !current.hasEmploymentProfile;
    final updated = current.copyWith(
      fullLegalName: fullLegalName.trim(),
      phone: phone.trim(),
      email: email.trim(),
      address: address.trim(),
      city: city.trim(),
      state: state.trim(),
      country: country.trim(),
      postalCode: postalCode.trim(),
    );
    await _db.updateWorker(updated);

    await _notify(
      recipientId: AppNotificationModel.adminAudience,
      type: NotificationType.profileUpdated,
      title: isFirstTime ? 'Employment profile completed' : 'Profile updated',
      message:
          '${NameUtils.display(current.username)} '
          '${isFirstTime ? 'completed' : 'updated'} their employment profile.',
      referenceId: updated.workerId,
    );
    return updated;
  }

  /// Fire-and-forget notification.
  ///
  /// Wrapped so a notification can never be the reason a real account write
  /// fails — the write above has already committed by this point.
  Future<void> _notify({
    required String recipientId,
    required NotificationType type,
    required String title,
    required String message,
    String referenceId = '',
  }) async {
    try {
      await _db.sendNotification(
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
      // Intentionally swallowed.
    }
  }

  /// Retrieves saved worker code from SharedPreferences
  Future<String?> getSavedWorkerCode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(AppConstants.keyWorkerCode);
  }

  /// Logs out worker or admin
  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppConstants.keyWorkerCode);
    await prefs.remove(AppConstants.keyUsername);
    await prefs.remove(AppConstants.keyIsAdmin);
  }
}
