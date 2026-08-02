import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// ValidationErrorMessage is an extension; it must be imported to be in scope.
import '../core/result.dart';
import '../data/ledger_repository.dart';
import '../data/models.dart';

/// Add or edit a person. Returns true when something was saved.
Future<bool?> showPersonEditor(
  BuildContext context, {
  Person? existing,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: _PersonEditor(existing: existing),
    ),
  );
}

class _PersonEditor extends ConsumerStatefulWidget {
  const _PersonEditor({this.existing});

  final Person? existing;

  @override
  ConsumerState<_PersonEditor> createState() => _PersonEditorState();
}

class _PersonEditorState extends ConsumerState<_PersonEditor> {
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _note;
  String? _error;
  var _saving = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.existing?.name ?? '');
    _phone = TextEditingController(text: widget.existing?.phone ?? '');
    _note = TextEditingController(text: widget.existing?.note ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isEdit ? 'تعديل الحساب' : 'حساب جديد',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            autofocus: true,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: 'الاسم',
              errorText: _error,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            // A phone number reads left-to-right even inside an RTL layout.
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              labelText: 'رقم الهاتف (اختياري)',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            decoration: const InputDecoration(
              // Matches the label the account was created under. A field that
              // renames itself between the two screens that write it looks
              // like two different fields.
              labelText: 'الوصف (اختياري)',
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(isEdit ? 'حفظ التعديل' : 'حفظ'),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });

    final repo = ref.read(ledgerRepositoryProvider);
    final existing = widget.existing;

    final result = existing == null
        ? await repo.addPerson(
            name: _name.text,
            phone: _phone.text,
            note: _note.text,
          )
        : await repo.updatePerson(Person(
            id: existing.id,
            name: _name.text,
            phone: _phone.text,
            note: _note.text,
          ));

    final error = result.errorOrNull;
    if (error != null) {
      setState(() {
        _saving = false;
        _error = error.message;
      });
      return;
    }

    if (mounted) Navigator.pop(context, true);
  }
}
