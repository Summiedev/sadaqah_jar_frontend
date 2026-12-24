import 'package:flutter/material.dart';

import '../core/haptics.dart';
import '../core/theme/design_tokens.dart';
import '../core/theme/theme_extensions.dart';

/// One interaction language for Mizan.
///
/// * **Sheets** confirm something the user is *doing* (complete a goal, replace
///   it, discard an edit, apply a change). They stay in the flow.
/// * **Dialogs** (`showDialog`) are reserved for *destroying* something —
///   deleting a reflection, leaving a family, deleting an account — where the
///   interruption is the point.
///
/// Using a dialog for a creative step made ordinary flows feel like warnings,
/// which is why this helper exists.
Future<bool> showMizanConfirmSheet(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  bool isDestructive = false,
}) async {
  await MizanHaptics.tap();
  final colors = context.colors;
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: colors.surface,
    showDragHandle: true,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(MizanRadii.sheet),
      ),
    ),
    builder: (sheetContext) {
      final tokens = sheetContext.colors;
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 2, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontFamily: 'MizanSerif',
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                style: TextStyle(
                  color: tokens.textSecondary,
                  height: 1.45,
                  fontSize: 13.5,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(sheetContext).pop(false),
                      child: Text(cancelLabel),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      style:
                          isDestructive
                              ? FilledButton.styleFrom(
                                backgroundColor: tokens.error,
                                foregroundColor: tokens.onPrimary,
                              )
                              : null,
                      onPressed: () => Navigator.of(sheetContext).pop(true),
                      child: Text(confirmLabel),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
  return result ?? false;
}
