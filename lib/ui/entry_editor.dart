import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/money.dart';
// ValidationErrorMessage is an extension; it must be imported to be in scope.
import '../core/result.dart';
import '../data/entry_images.dart';
import '../data/ledger_repository.dart';
import '../data/models.dart';
import 'calculator_screen.dart';
import 'widgets/currency_selector.dart';
import 'widgets/direction_selector.dart';
import 'widgets/note_field.dart';

/// Add or edit an entry against a person. Returns true when saved.
Future<bool?> showEntryEditor(
  BuildContext context, {
  required String personId,
  Entry? existing,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: _EntryEditor(personId: personId, existing: existing),
    ),
  );
}

class _EntryEditor extends ConsumerStatefulWidget {
  const _EntryEditor({required this.personId, this.existing});

  final String personId;
  final Entry? existing;

  @override
  ConsumerState<_EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends ConsumerState<_EntryEditor> {
  final _amount = TextEditingController();
  final _note = TextEditingController();

  var _direction = EntryDirection.credit;

  /// Never edited here any more -- an existing entry keeps the date it was
  /// recorded on, and a new one is stamped with now. The date is a fact about
  /// when the movement was written down, not a field to fill in.
  late DateTime _date;
  Currency? _currency;
  String? _error;
  var _saving = false;

  /// The attached photo as it stands: the stored one when the sheet opens, a
  /// freshly picked file after that, or null once removed.
  File? _image;

  /// Whether the attachment was touched at all.
  ///
  /// Without it, saving cannot tell an entry whose photo was deliberately
  /// removed from one whose photo simply had not finished loading off disk
  /// when the user pressed save — and the second would silently lose it.
  var _imageChanged = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _date = existing?.occurredOn ?? DateTime.now();
    if (existing != null) {
      _direction = existing.direction;
      _note.text = existing.note ?? '';
      _loadImage(existing.imageName);
    }
  }

  /// Finds the stored photo on disk, if there is one.
  Future<void> _loadImage(String? name) async {
    final file = await ref.read(entryImagesProvider).resolve(name);
    if (mounted && !_imageChanged) setState(() => _image = file);
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  /// Fills the amount field once the currency is known, so an existing entry's
  /// amount is rendered with that currency's decimal places.
  void _primeAmount(Currency currency) {
    final existing = widget.existing;
    if (existing != null && _amount.text.isEmpty) {
      _amount.text = Money.format(
        existing.amountMinor,
        decimalPlaces: currency.decimalPlaces,
      ).replaceAll(',', '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final currencies = ref.watch(currenciesProvider);

    return currencies.when(
      loading: () => const SizedBox(
        height: 220,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => SizedBox(
        height: 220,
        child: Center(child: Text('تعذر تحميل العملات: $e')),
      ),
      data: (list) {
        // New entries start in the default currency, the new lira (FR-020).
        final existing = widget.existing;
        _currency ??= existing != null
            ? list.firstWhere(
                (c) => c.id == existing.currencyId,
                orElse: () => list.first,
              )
            : list.firstWhere((c) => c.isDefault, orElse: () => list.first);
        _primeAmount(_currency!);
        return _form(context, list);
      },
    );
  }

  Widget _form(BuildContext context, List<Currency> currencies) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.existing == null ? 'سجل جديد' : 'تعديل السجل',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
          // The same coloured pair the add form uses: this sheet edits the very
          // entries that list shows, and the two should not disagree about
          // what لك looks like.
          DirectionSelector(
            value: _direction,
            onChanged: (d) => setState(() => _direction = d),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _amount,
            autofocus: true,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineMedium,
            keyboardType: TextInputType.numberWithOptions(
              // A currency with no subunit never needs a decimal point, and
              // offering one invites an amount the app must then reject.
              decimal: _currency!.decimalPlaces > 0,
            ),
            inputFormatters: [
              // Latin, Eastern-Arabic and Persian digits are all accepted;
              // Android keyboards emit different sets by layout (FR-028).
              FilteringTextInputFormatter.allow(Money.allowedInput),
            ],
            decoration: InputDecoration(
              labelText: 'المبلغ',
              errorText: _error,
              // The same key as the add form: correcting an entry needs
              // arithmetic as often as writing one does.
              prefixIconConstraints: const BoxConstraints(
                minWidth: 38,
                minHeight: 38,
              ),
              prefixIcon: IconButton(
                icon: Icon(
                  Icons.calculate_rounded,
                  size: 21,
                  color: Theme.of(context).colorScheme.primary,
                ),
                tooltip: 'الآلة الحاسبة',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                onPressed: () async {
                  final result = await showCalculator(
                    context,
                    decimalPlaces: _currency!.decimalPlaces,
                    seed: _amount.text,
                  );
                  if (result == null || !mounted) return;
                  setState(() {
                    _amount.text = result;
                    _error = null;
                  });
                },
              ),
              suffixText: _currency!.code,
            ),
          ),
          const SizedBox(height: 12),
          // Currency selector. Old and new lira are distinct choices, never a
          // formatting toggle (Principle IV). Same pills as the add form: the
          // two screens record the same thing and should not look like two
          // different apps.
          CurrencySelector(
            currencies: currencies,
            value: _currency!.id,
            onChanged: (currency) {
              setState(() {
                _currency = currency;
                // The amount was typed for the previous currency's
                // precision; clear it rather than silently reinterpret it.
                _amount.clear();
                _error = null;
              });
            },
          ),
          const SizedBox(height: 12),
          // Same suggestions as the add form. An entry being corrected is the
          // likeliest place of all to want the note that was meant the first
          // time.
          NoteField(
            controller: _note,
            label: 'التفاصيل',
            suggestions: ref.watch(recentNotesProvider).valueOrNull ?? const [],
            image: _image,
            onImageChanged: (file) => setState(() {
              _image = file;
              // Marks the attachment as touched, so saving knows the difference
              // between "left alone" and "taken off".
              _imageChanged = true;
            }),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: const Text('حفظ'),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Future<void> _save() async {
    final currency = _currency;
    if (currency == null) return;

    setState(() {
      _saving = true;
      _error = null;
    });

    final parsed = Money.parse(
      _amount.text,
      decimalPlaces: currency.decimalPlaces,
    );
    final parseError = parsed.errorOrNull;
    if (parseError != null) {
      setState(() {
        _saving = false;
        _error = parseError.message;
      });
      return;
    }

    final repo = ref.read(ledgerRepositoryProvider);
    final images = ref.read(entryImagesProvider);
    final existing = widget.existing;

    // Untouched, the entry keeps whatever it had. Touched, whatever is on
    // screen now is the truth: a newly picked file is copied in, and nothing on
    // screen means the attachment was removed.
    final imageName = !_imageChanged
        ? existing?.imageName
        : _image == null
        ? null
        : await images.adopt(_image!.path);

    final result = existing == null
        ? await repo.addEntry(
            personId: widget.personId,
            currencyId: currency.id,
            amountMinor: parsed.valueOrNull!,
            direction: _direction,
            occurredOn: _date,
            note: _note.text,
            imageName: imageName,
          )
        : await repo.updateEntry(
            Entry(
              id: existing.id,
              createdAt: existing.createdAt,
              personId: existing.personId,
              currencyId: currency.id,
              amountMinor: parsed.valueOrNull!,
              direction: _direction,
              occurredOn: _date,
              note: _note.text,
              imageName: imageName,
            ),
          );

    // The old file goes only once the row that pointed at it no longer does.
    if (_imageChanged &&
        existing?.imageName != null &&
        existing!.imageName != imageName &&
        result.errorOrNull == null) {
      await images.discard(existing.imageName);
    }

    final error = result.errorOrNull;
    if (error != null) {
      setState(() {
        _saving = false;
        _error = error.message;
      });
      return;
    }

    // Refreshed by the sheet that wrote it, for the same reason the add form
    // does: a caller that forgets, or whose context has gone, leaves the ledger
    // showing a figure that is no longer true.
    ref
      ..invalidate(peopleProvider)
      ..invalidate(currencyTotalsProvider)
      ..invalidate(convertedTotalsProvider)
      ..invalidate(recentNotesProvider)
      ..invalidate(entriesProvider(widget.personId));

    if (mounted) Navigator.pop(context, true);
  }
}
