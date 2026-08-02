import 'package:flutter/material.dart';

/// Asks before removing something, naming exactly what will go.
///
/// Constitution Principle II requires that a destructive action either be
/// recoverable or state plainly what will be lost. This does both: the text
/// names the target, and [showUndoBar] follows the deletion.
///
/// Returns true when the user confirmed.
Future<bool> confirmDelete(
  BuildContext context, {
  required String title,
  required String message,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('حذف'),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Confirmation text for deleting a person, stating how many entries go with
/// them (FR-010).
String personDeletionMessage(String name, int entryCount) {
  if (entryCount == 0) {
    return 'سيتم حذف الحساب "$name". لا توجد حركات مسجلة عليه.';
  }
  return 'سيتم حذف الحساب "$name" و${_entryCount(entryCount)} مسجلة عليه.';
}

/// Arabic for a number of entries, which does not pluralise the way English
/// does — 1, 2 and 3–10 each take their own form.
String _entryCount(int count) => switch (count) {
  1 => 'حركة واحدة',
  2 => 'حركتان',
  >= 3 && <= 10 => '$count حركات',
  _ => '$count حركة',
};

/// Confirmation text for deleting a selection of entries at once.
String entriesDeletionMessage(int count) =>
    'سيتم حذف ${_entryCount(count)} من هذا الحساب. يمكن التراجع مباشرة بعد الحذف.';

/// Confirmation text for deleting only one page's side of an account.
///
/// Says what stays, not just what goes. The whole point of this deletion is
/// that the other page is untouched, and a message that only names the losses
/// reads exactly like the one for deleting everything.
String pageDeletionMessage(
  String name, {
  required String pageLabel,
  required String otherLabel,
  required int onPage,
  required int elsewhere,
}) =>
    'سيتم حذف ${_entryCount(onPage)} من سجلات $pageLabel للحساب "$name".\n\n'
    'تبقى ${_entryCount(elsewhere)} في $otherLabel كما هي.';

/// Offers to undo the deletion that just happened.
///
/// Deliberately the only route back: FR-011b puts a browsable "recently
/// deleted" list out of scope for this feature.
void showUndoBar(
  BuildContext context, {
  required String message,
  required VoidCallback onUndo,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(label: 'تراجع', onPressed: onUndo),
      ),
    );
}
