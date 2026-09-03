import 'package:flutter/material.dart';

import '../../../core/services/abstract_db_service.dart';
import '../../../core/services/firestore_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/custom_button.dart';
import '../../../shared/widgets/web_alert_dialog.dart';

/// Permanently deletes chosen categories of app data.
///
/// Four deliberate guards, because nothing here is recoverable:
/// * nothing is selected by default — the admin has to say what goes;
/// * the word DELETE has to be typed, so the button cannot be reached by a
///   stray click or a muscle-memory Enter;
/// * a security key has to be entered on top of that, so someone left in
///   front of an unlocked admin session cannot wipe the data;
/// * account and configuration data (workers, company profile, admin PIN,
///   account/project lists) is not offered at all, so this can never lock the
///   admin out of their own app.
///
/// The key is a deterrent against a mistaken or casual wipe, not a security
/// boundary: it ships in the client bundle and anyone who can read the app's
/// JavaScript can read it. Anything stronger needs a server-side check.
class ClearDataDialog extends StatefulWidget {
  const ClearDataDialog({super.key});

  /// Returns true if anything was actually deleted.
  static Future<bool> show(BuildContext context) async {
    final cleared = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const ClearDataDialog(),
    );
    return cleared ?? false;
  }

  @override
  State<ClearDataDialog> createState() => _ClearDataDialogState();
}

class _ClearDataDialogState extends State<ClearDataDialog> {
  /// Both of these have to be typed exactly to arm the delete button.
  static const String _confirmWord = 'DELETE';
  static const String _securityKey = '0987';

  final AbstractDatabaseService _db = FirestoreService();
  final TextEditingController _confirmController = TextEditingController();
  final TextEditingController _keyController = TextEditingController();

  final Set<ClearableData> _selected = {};
  bool _busy = false;

  bool get _wordMatches =>
      _confirmController.text.trim().toUpperCase() == _confirmWord;

  bool get _keyMatches => _keyController.text.trim() == _securityKey;

  bool get _isArmed => _selected.isNotEmpty && _wordMatches && _keyMatches;

  @override
  void dispose() {
    _confirmController.dispose();
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _clear() async {
    setState(() => _busy = true);

    try {
      final deleted = await _db.clearData(_selected);
      if (!mounted) return;

      final total = deleted.values.fold<int>(0, (sum, n) => sum + n);
      final lines = deleted.entries
          .map((e) => '${e.key.label}: ${e.value} removed')
          .join('\n');

      Navigator.pop(context, true);
      await showWebAlert(
        context,
        title: total > 0 ? 'Data Cleared' : 'Nothing to Clear',
        message: total > 0
            ? lines
            : 'The selected categories were already empty.',
        type: total > 0 ? AlertType.success : AlertType.info,
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      await showWebAlert(
        context,
        title: 'Could Not Clear Data',
        message:
            'Some data may already have been deleted before this failed.\n\n$e',
        type: AlertType.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 640),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.danger.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.delete_forever_rounded,
                      color: AppTheme.danger,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Clear Data',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                  if (!_busy)
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(context, false),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppTheme.danger.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppTheme.danger.withValues(alpha: 0.25),
                        ),
                      ),
                      child: const Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.warning_amber_rounded,
                            size: 18,
                            color: AppTheme.danger,
                          ),
                          SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Whatever you tick is deleted permanently. '
                              'There is no undo and no backup.',
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.35,
                                color: AppTheme.danger,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    for (final kind in ClearableData.values)
                      _DataCheckbox(
                        kind: kind,
                        checked: _selected.contains(kind),
                        enabled: !_busy,
                        onChanged: (on) => setState(() {
                          if (on) {
                            _selected.add(kind);
                          } else {
                            _selected.remove(kind);
                          }
                        }),
                      ),

                    const SizedBox(height: 6),
                    const Text(
                      'Worker accounts, the company profile, your PIN and '
                      'the account/project lists are never touched by this.',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.35,
                        color: AppTheme.textMuted,
                      ),
                    ),
                    const SizedBox(height: 18),

                    Text(
                      'Type $_confirmWord to confirm',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _confirmController,
                      enabled: !_busy,
                      autocorrect: false,
                      enableSuggestions: false,
                      textCapitalization: TextCapitalization.characters,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: _confirmWord,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),

                    // Revealed only once DELETE is typed, so the second step
                    // reads as a deliberate extra gate rather than one more
                    // box to fill in on the way past.
                    if (_wordMatches) ...[
                      const SizedBox(height: 16),
                      const Text(
                        'Enter the security key',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12.5,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _keyController,
                        enabled: !_busy,
                        autocorrect: false,
                        enableSuggestions: false,
                        obscureText: true,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: 'Security key',
                          isDense: true,
                          errorText:
                              _keyController.text.isNotEmpty && !_keyMatches
                              ? 'Incorrect security key'
                              : null,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.all(24),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => Navigator.pop(context, false),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: CustomButton(
                      label: _selected.isEmpty
                          ? 'Delete'
                          : 'Delete ${_selected.length} Selected',
                      icon: Icons.delete_forever_rounded,
                      isLoading: _busy,
                      // Null while unarmed — the button is visibly present
                      // but inert until both guards are satisfied.
                      onPressed: _isArmed ? _clear : null,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DataCheckbox extends StatelessWidget {
  final ClearableData kind;
  final bool checked;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const _DataCheckbox({
    required this.kind,
    required this.checked,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        onTap: enabled ? () => onChanged(!checked) : null,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 34,
                height: 34,
                child: Checkbox(
                  value: checked,
                  activeColor: AppTheme.danger,
                  onChanged: enabled ? (v) => onChanged(v ?? false) : null,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 6),
                    Text(
                      kind.label,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    Text(
                      kind.description,
                      style: const TextStyle(
                        fontSize: 11.5,
                        height: 1.3,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
