import 'package:flutter/material.dart';
import '../../../core/services/auth_service.dart';
import '../../../core/services/crypto_service.dart';
import '../../../core/services/push_notification_service.dart';
import '../models/worker_model.dart';

class AuthProvider extends ChangeNotifier {
  final AuthService _authService = AuthService();

  WorkerModel? _currentWorker;
  bool _isAdminLoggedIn = false;
  bool _isInitialized = false;
  bool _isBootstrapping = true;
  bool _isLoading = true;
  String? _errorMessage;

  WorkerModel? get currentWorker => _currentWorker;
  bool get isAdminLoggedIn => _isAdminLoggedIn;
  bool get isInitialized => _isInitialized;
  bool get isBootstrapping => _isBootstrapping;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  AuthProvider() {
    checkInitialState();
  }

  /// Helper to ensure loading indicator is smoothly visible for a minimum duration
  Future<T> _withLoading<T>(
    Future<T> Function() action, {
    int minDelayMs = 500,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    final stopwatch = Stopwatch()..start();
    try {
      final result = await action();
      final elapsed = stopwatch.elapsedMilliseconds;
      if (elapsed < minDelayMs) {
        await Future.delayed(Duration(milliseconds: minDelayMs - elapsed));
      }
      return result;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Initial boot check
  Future<void> checkInitialState() async {
    _isBootstrapping = true;
    _isLoading = true;
    notifyListeners();

    try {
      _isInitialized = await _authService.isAdminInitialized();

      _isAdminLoggedIn = await _authService.getSavedIsAdmin();

      if (!_isAdminLoggedIn) {
        final savedCode = await _authService.getSavedWorkerCode();
        if (savedCode != null && savedCode.isNotEmpty) {
          _currentWorker = await _authService.loginWorkerByCode(savedCode);
        }
      }
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isLoading = false;
      _isBootstrapping = false;
      notifyListeners();
    }
  }

  /// Initialize first-time Admin Code
  Future<bool> initializeAdminCode(
    String rawCode, {
    String companyName = 'Time Sheet Manager',
  }) async {
    return _withLoading(() async {
      try {
        final success = await _authService.initializeAdminCode(
          rawCode,
          companyName: companyName,
        );
        if (success) {
          _isInitialized = true;
          _isAdminLoggedIn = true;
        }
        return success;
      } catch (e) {
        _errorMessage = 'Failed to setup admin code: $e';
        return false;
      }
    });
  }

  /// Admin Login
  Future<bool> loginAdmin(String rawCode) async {
    return _withLoading(() async {
      try {
        final isValid = await _authService.loginAdmin(rawCode);
        if (isValid) {
          _isAdminLoggedIn = true;
          _currentWorker = null; // Clear worker session
        } else {
          _errorMessage = 'Invalid Admin Code. Please try again.';
        }
        return isValid;
      } catch (e) {
        _errorMessage = 'Login failed: $e';
        return false;
      }
    });
  }

  /// Change Admin PIN
  Future<String?> changeAdminPin({
    required String currentPin,
    required String newPin,
  }) async {
    return _withLoading(() async {
      try {
        final error = await _authService.changeAdminPin(
          currentPin: currentPin,
          newPin: newPin,
        );
        _errorMessage = error;
        return error;
      } catch (e) {
        _errorMessage = 'Failed to change PIN: $e';
        return _errorMessage;
      }
    });
  }

  /// Worker Login using Worker Code
  Future<bool> loginWorker(String rawWorkerCode) async {
    return _withLoading(() async {
      try {
        final worker = await _authService.loginWorkerByCode(rawWorkerCode);
        if (worker != null) {
          _currentWorker = worker;
          _isAdminLoggedIn = false;
          return true;
        } else {
          _errorMessage = 'Worker Code not found or account is inactive.';
          return false;
        }
      } catch (e) {
        _errorMessage = 'Login failed: $e';
        return false;
      }
    });
  }

  /// Worker Login or Auto-Registration by Name + Password
  Future<Map<String, dynamic>> loginOrRegisterWorker(
    String inputName,
    String password,
  ) async {
    return _withLoading(() async {
      try {
        final result = await _authService.loginOrRegisterWorker(
          inputName,
          password,
        );
        final worker = result['worker'] as WorkerModel?;
        if (worker != null) {
          _currentWorker = worker;
          _isAdminLoggedIn = false;
          return result;
        } else {
          _errorMessage = result['error'] as String? ?? 'Login failed.';
          return result;
        }
      } catch (e) {
        _errorMessage = 'Login failed: $e';
        return {'worker': null, 'isNew': false, 'error': _errorMessage};
      }
    });
  }

  /// Renames the signed-in worker.
  /// Returns null on success, or an error message on failure.
  Future<String?> updateProfile({required String newName}) async {
    if (_currentWorker == null) return 'No active session.';

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final updated = await _authService.updateWorkerProfile(
        current: _currentWorker!,
        newName: newName,
      );
      _currentWorker = updated;
      return null;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      _errorMessage = msg;
      return msg;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Updates the signed-in worker's profile photo.
  Future<String?> updateProfilePhoto({
    required String photoUrl,
    required String photoPath,
  }) async {
    if (_currentWorker == null) return 'No active session.';

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final updated = await _authService.updateWorkerPhoto(
        current: _currentWorker!,
        photoUrl: photoUrl,
        photoPath: photoPath,
      );
      _currentWorker = updated;
      return null;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      _errorMessage = msg;
      return msg;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Changes the signed-in worker's password after verifying the current one.
  /// Returns null on success, or an error message on failure.
  Future<String?> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    if (_currentWorker == null) return 'No active session.';

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final error = await _authService.changeWorkerPassword(
        current: _currentWorker!,
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      if (error != null) {
        _errorMessage = error;
        return error;
      }
      // Keep the in-memory session in step with the stored hash.
      _currentWorker = _currentWorker!.copyWith(
        passwordHash: CryptoService.hashPassword(newPassword.trim()),
      );
      return null;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      _errorMessage = msg;
      return msg;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Saves the worker's payment details.
  /// Returns null on success, or an error message on failure.
  Future<String?> updateBankDetails({
    required String accountName,
    required String accountNumber,
    required String bankName,
  }) async {
    if (_currentWorker == null) return 'No active session.';

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _currentWorker = await _authService.updateBankDetails(
        current: _currentWorker!,
        accountName: accountName,
        accountNumber: accountNumber,
        bankName: bankName,
      );
      return null;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      _errorMessage = msg;
      return msg;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Saves the worker's employment profile.
  /// Returns null on success, or an error message on failure.
  Future<String?> updateEmploymentProfile({
    required String fullLegalName,
    required String phone,
    required String email,
    required String address,
    required String city,
    required String state,
    required String country,
    String postalCode = '',
  }) async {
    if (_currentWorker == null) return 'No active session.';

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _currentWorker = await _authService.updateEmploymentProfile(
        current: _currentWorker!,
        fullLegalName: fullLegalName,
        phone: phone,
        email: email,
        address: address,
        city: city,
        state: state,
        country: country,
        postalCode: postalCode,
      );
      return null;
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      _errorMessage = msg;
      return msg;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Logout
  Future<void> logout() async {
    // Drop this browser's push registration first, so the next person to sign
    // in here does not inherit alerts meant for the previous user.
    await PushNotificationService.instance.unregister();
    await _authService.logout();
    _currentWorker = null;
    _isAdminLoggedIn = false;
    notifyListeners();
  }
}
