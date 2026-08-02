import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/money.dart';
import '../core/result.dart';
import '../data/entry_images.dart';
import '../data/ledger_repository.dart';
import '../data/models.dart';
import 'calculator_screen.dart';
import 'theme/ledger_colors.dart';
import 'theme/motion.dart';
import 'theme/tokens.dart';
import 'widgets/balance_text.dart';
import 'widgets/currency_selector.dart';
import 'widgets/direction_selector.dart';
import 'widgets/licence_sheet.dart';
import 'widgets/note_field.dart';

/// Create an account and, in the same pass, record its opening entry.
///
/// One question per screen rather than one long form. It used to ask everything
/// at once — name, phone, note, direction, amount, currency, note — which meant
/// the field nearly every visit is actually about, the amount, sat below the
/// fold behind three optional ones. The steps are:
///
///   1. **الاسم.** Who this is. Existing accounts matching what is typed
///      surface inline; picking one drops straight to the entry, so a second
///      أحمد cannot be created by accident. Ignoring them creates a new
///      account, which is explicitly allowed (FR-003).
///   2. **السجل.** Direction, amount, currency, note. Optional on a brand new
///      account — a shopkeeper sometimes adds a customer before they owe
///      anything — and required when adding to one that already exists.
///   3. **تفاصيل إضافية.** Phone and note for the person, offered last and
///      skippable, because they are worth having and never worth blocking on.
///
/// Opened against a known account — the quick-add on a ledger row, or the plus
/// on an account page — the whole thing collapses to step 2 alone.
class NewAccountScreen extends ConsumerStatefulWidget {
  const NewAccountScreen({super.key, this.addTo, this.currencyId});

  /// When set, the form opens locked to this account: the name is filled and
  /// disabled, and only a movement is recorded. Used by the quick-add button on
  /// each ledger row, so an entry can be added without opening the account.
  final PersonSummary? addTo;

  /// Which currency the movement should start in.
  ///
  /// Passed by whichever page opened this form, so adding from the dollar page
  /// starts in dollars and adding from the lira page starts in the denomination
  /// that page is being read in. Falling back to the global default meant the
  /// dollar page opened a lira form every time, and the user had to correct it
  /// on every entry.
  final String? currencyId;

  @override
  ConsumerState<NewAccountScreen> createState() => _NewAccountScreenState();
}

class _NewAccountScreenState extends ConsumerState<NewAccountScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _personNote = TextEditingController();
  final _amount = TextEditingController();
  final _entryNote = TextEditingController();

  /// Held rather than left to `autofocus`, which only fires the first time a
  /// field is built. Steps are walked forwards and backwards here, so each one
  /// has to be able to claim the keyboard on arrival however it got there.
  /// See [_focus].
  final _nameFocus = FocusNode();
  final _amountFocus = FocusNode();
  final _phoneFocus = FocusNode();

  /// Which question is on screen. See [_Step].
  var _step = _Step.name;

  var _direction = EntryDirection.credit;
  Currency? _currency;

  /// A photo picked for this entry, still where the picker left it. It is
  /// copied into the app's own folder only when the entry is saved — a form
  /// the user abandons should leave nothing behind.
  File? _image;

  /// Set when the user chooses an existing account instead of creating one.
  PersonSummary? _existing;

  List<PersonSummary> _matches = const [];
  Timer? _debounce;
  var _dismissedMatches = false;

  String? _nameError;
  String? _amountError;
  var _saving = false;

  /// True when the account was fixed by the caller and cannot be changed here.
  bool get _locked => widget.addTo != null;

  @override
  void initState() {
    super.initState();
    final fixed = widget.addTo;
    if (fixed != null) {
      _existing = fixed;
      _name.text = fixed.person.name;
      _phone.text = fixed.person.phone ?? '';
      _personNote.text = fixed.person.note ?? '';
      // Nothing to ask about the account: it was chosen before this screen
      // opened.
      _step = _Step.entry;
    }
    _name.addListener(_onNameChanged);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _name
      ..removeListener(_onNameChanged)
      ..dispose();
    _phone.dispose();
    _personNote.dispose();
    _amount.dispose();
    _entryNote.dispose();
    _nameFocus.dispose();
    _amountFocus.dispose();
    _phoneFocus.dispose();
    super.dispose();
  }

  void _onNameChanged() {
    // Debounced: the lookup runs on every keystroke otherwise, and it reads the
    // whole people list to normalise names.
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _lookup);
  }

  Future<void> _lookup() async {
    if (_existing != null) return; // already committed to an account
    final query = _name.text;
    if (query.trim().isEmpty) {
      if (mounted) setState(() => _matches = const []);
      return;
    }
    final found = await ref
        .read(ledgerRepositoryProvider)
        .searchPeopleByName(query);
    if (!mounted) return;
    setState(() {
      _matches = found;
      if (found.isEmpty) _dismissedMatches = false;
    });
  }

  void _useExisting(PersonSummary summary) {
    setState(() {
      _existing = summary;
      _name.text = summary.person.name;
      _phone.text = summary.person.phone ?? '';
      _personNote.text = summary.person.note ?? '';
      _matches = const [];
      _nameError = null;
      // The account question is answered, and an account that already exists
      // has nothing optional left to ask about -- the amount is the last
      // thing this form wants.
      _step = _Step.entry;
    });
    _focus(_amountFocus);
  }

  /// Commits to a brand new person under the typed name, and moves on.
  ///
  /// The match list offers exactly two ways out -- one of these accounts, or a
  /// new one -- and both are decisions, not filters. Dismissing the list and
  /// then asking the user to press التالي made "حساب جديد" mean "hide this",
  /// which is not what the words say.
  void _newAccount() {
    setState(() {
      _matches = const [];
      _dismissedMatches = true;
    });
    _next();
  }

  void _backToNew() {
    setState(() {
      _existing = null;
      _dismissedMatches = false;
      // These were copied off the account being abandoned. Left in place they
      // would be saved as a brand new person's phone and note -- someone
      // else's details, filed against a name that never had them.
      _phone.clear();
      _personNote.clear();
      _step = _Step.name;
    });
    _focus(_nameFocus);
    _lookup();
  }

  /// Works the amount out on the calculator, and brings the answer back.
  ///
  /// Opens on whatever is already typed, so a figure being corrected does not
  /// have to be entered twice, and leaves the field untouched if the user backs
  /// out.
  Future<void> _openCalculator() async {
    final result = await showCalculator(
      context,
      decimalPlaces: _currency?.decimalPlaces ?? 0,
      seed: _amount.text,
    );
    if (result == null || !mounted) return;
    setState(() {
      _amount.text = result;
      _amountError = null;
    });
    _focus(_amountFocus);
  }

  /// Focuses a field once the step holding it has actually been built.
  ///
  /// Every one of these calls sits next to the `setState` that changes the
  /// step, so at the moment focus is asked for the field does not exist yet:
  /// the node is unattached, the request is dropped, and the step arrives with
  /// no keyboard. A frame later it is there.
  void _focus(FocusNode node) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) node.requestFocus();
    });
  }

  /// The step this form opens on, and the one where back leaves the screen.
  _Step get _firstStep => _locked ? _Step.entry : _Step.name;

  /// How many questions this pass will ask, for the progress bar.
  ///
  /// An existing account is two at most and a locked one exactly one; only a
  /// genuinely new person is asked all three.
  int get _stepCount => _locked ? 1 : (_existing == null ? 3 : 2);

  int get _stepIndex => _step.index - _firstStep.index;

  /// True when the button in the bar saves rather than advances.
  bool get _isLastStep =>
      _step == _Step.details || (_step == _Step.entry && _existing != null);

  /// Advances, or saves if there is nothing left to ask.
  void _next() {
    if (_isLastStep) {
      _save();
      return;
    }

    if (_step == _Step.name) {
      // Checked here rather than left to the repository, so the user is told
      // on the step that can fix it instead of two screens later.
      if (_name.text.trim().isEmpty) {
        setState(() => _nameError = 'أدخل الاسم');
        _focus(_nameFocus);
        return;
      }
      setState(() {
        _nameError = null;
        _step = _Step.entry;
      });
      _focus(_amountFocus);
      return;
    }

    setState(() => _step = _Step.details);
    _focus(_phoneFocus);
  }

  /// One step back, or out of the form when there is nowhere left to go.
  void _back() {
    if (_step == _firstStep) {
      Navigator.pop(context);
      return;
    }
    if (_step == _Step.details) {
      setState(() => _step = _Step.entry);
      _focus(_amountFocus);
      return;
    }
    // Leaving the entry step means reopening the account question, and an
    // account picked off the match list has to be released for the name field
    // to mean anything again.
    if (_existing != null) {
      _backToNew();
      return;
    }
    setState(() {
      _step = _Step.name;
      // Coming back to the name is coming back to reconsider it, so the
      // suggestions that were dismissed on the way out are worth another look.
      _dismissedMatches = false;
    });
    _focus(_nameFocus);
    _lookup();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currencies =
        ref.watch(currenciesProvider).valueOrNull ?? const <Currency>[];
    if (currencies.isNotEmpty) {
      _currency ??= currencies.firstWhere(
        (c) => c.id == (widget.currencyId ?? ''),
        orElse: () => currencies.firstWhere(
          (c) => c.isDefault,
          orElse: () => currencies.first,
        ),
      );
    }

    return PopScope(
      // The system back gesture walks the steps rather than throwing away a
      // half-filled form.
      canPop: _step == _firstStep,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(switch (_step) {
            _Step.name => 'حساب جديد',
            _Step.entry => _existing == null ? 'الحركة الأولى' : 'سجل جديد',
            _Step.details => 'تفاصيل إضافية',
          }),
          centerTitle: true,
          elevation: 0,
          scrolledUnderElevation: 3,
          // Mirrors itself in the Arabic layout, unlike a hand-picked arrow.
          leading: _step == _firstStep ? null : BackButton(onPressed: _back),
          bottom: _stepCount < 2
              ? null
              : PreferredSize(
                  preferredSize: const Size.fromHeight(3),
                  // How much of this is left, without spending a row on a
                  // numbered stepper the user has to read.
                  child: LinearProgressIndicator(
                    value: (_stepIndex + 1) / _stepCount,
                    minHeight: 3,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
        ),
        bottomNavigationBar: _StepBar(
          saving: _saving,
          label: _isLastStep ? 'حفظ' : 'التالي',
          // arrow_forward carries matchTextDirection, so it points leftward in
          // the Arabic layout -- forward in the direction reading already
          // moves. arrow_back here would have pointed the user back the way
          // they came.
          icon: _isLastStep ? Icons.check : Icons.arrow_forward,
          onPressed: _next,
          // Only the optional step can be walked past. The name is required
          // and the amount is refused empty on an existing account, so a skip
          // on either would be a button that cannot work.
          onSkip: _step == _Step.details
              ? () => _save(skipDetails: true)
              : null,
        ),
        body: AnimatedSwitcher(
          duration: Motion.of(context, Motion.standard),
          transitionBuilder: fadeThroughBuilder,
          child: ListView(
            // Keyed by step so the switcher knows one question replaced
            // another; without it the list is the same widget throughout and
            // nothing animates.
            key: ValueKey(_step),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: switch (_step) {
              _Step.name => _nameStep(theme),
              _Step.entry => _entryStep(context, theme, currencies),
              _Step.details => _detailsStep(theme),
            },
          ),
        ),
      ),
    );
  }

  /// Step one: who this is.
  List<Widget> _nameStep(ThemeData theme) {
    return [
      _Prompt(
        icon: Icons.person_outline,
        title: 'لمن هذا الحساب؟',
        hint: 'اكتب الاسم، أو اختر حساباً موجوداً إن ظهر.',
      ),
      _Panel(
        child: TextField(
          controller: _name,
          focusNode: _nameFocus,
          autofocus: true,
          textInputAction: TextInputAction.next,
          onSubmitted: (_) => _next(),
          style: theme.textTheme.titleMedium,
          decoration: InputDecoration(
            labelText: 'الاسم',
            errorText: _nameError,
          ),
        ),
      ),
      // Appears only while there is something to warn about.
      AnimatedSize(
        duration: Motion.of(context, Motion.standard),
        curve: Motion.enterCurve,
        child: (_matches.isNotEmpty && !_dismissedMatches)
            ? _MatchList(
                matches: _matches,
                onPick: _useExisting,
                onCreateNew: _newAccount,
              )
            : const SizedBox.shrink(),
      ),
    ];
  }

  /// Step two: the movement.
  List<Widget> _entryStep(
    BuildContext context,
    ThemeData theme,
    List<Currency> currencies,
  ) {
    final existing = _existing;
    return [
      // Which account this is about. The name step is behind us now, so
      // without this the screen would not say who is being credited.
      _AccountBanner(
        icon: existing == null ? Icons.person_add_alt : Icons.link,
        label: existing == null ? 'حساب جديد' : 'حساب موجود',
        name: existing?.person.name ?? _name.text.trim(),
        // Locked by the caller: there is no "change account" here, because the
        // row the user tapped is the account.
        onChange: _locked ? null : _back,
      ),
      _Prompt(
        icon: Icons.swap_vert,
        title: 'كم المبلغ؟',
        hint: existing == null ? 'اتركه فارغاً إن لم يكن هناك مبلغ بعد.' : null,
      ),
      // Said before the movement is written, not after. Reopening is a
      // consequence of saving here, and a consequence the user meets only once
      // it has happened is one they did not agree to.
      if (existing?.isClosed ?? false)
        Padding(
          padding: const EdgeInsets.only(bottom: Insets.sm),
          child: Row(
            children: [
              Icon(
                Icons.lock_open_outlined,
                size: 18,
                color: theme.colorScheme.tertiary,
              ),
              const SizedBox(width: Insets.sm),
              Expanded(
                child: Text(
                  'هذا الحساب مغلق — سيُعاد فتحه عند حفظ هذا السجل، '
                  'وتبقى سجلات ما قبل الإغلاق كما هي.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.tertiary,
                  ),
                ),
              ),
            ],
          ),
        ),
      _Panel(child: _entryFields(context, theme, currencies)),
    ];
  }

  /// Step three: the details worth having and never worth blocking on.
  List<Widget> _detailsStep(ThemeData theme) {
    return [
      _AccountBanner(
        icon: Icons.person_add_alt,
        label: 'حساب جديد',
        name: _name.text.trim(),
      ),
      // A question, not a heading: the app bar already says تفاصيل إضافية, and
      // the point of this step is that answering it is optional.
      _Prompt(
        icon: Icons.info_outline,
        title: 'هل تريد إضافة رقم الهاتف؟',
        hint: 'يمكنك تخطيها الآن وإضافتها لاحقاً من صفحة الحساب.',
      ),
      _Panel(
        child: Column(
          children: [
            TextField(
              controller: _phone,
              focusNode: _phoneFocus,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              // A phone number reads left-to-right inside an RTL form.
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'رقم الهاتف',
                prefixIcon: Icon(Icons.phone_outlined),
              ),
            ),
            const SizedBox(height: Insets.md),
            TextField(
              controller: _personNote,
              maxLines: 2,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _saving ? null : _save(),
              decoration: const InputDecoration(
                // "الوصف" here, "ملاحظة" on an entry. They are different
                // things -- this one describes the person for good, that one
                // explains a single movement -- and one word for both made the
                // record form look like it was asking the same question twice.
                labelText: 'الوصف',
                alignLabelWithHint: true,
              ),
            ),
          ],
        ),
      ),
    ];
  }

  /// Direction beside the fields it governs: لك over عليك on the leading side,
  /// the amount over its note on the other, both columns the same height.
  ///
  /// The pair used to run full width above the amount, which gave the least
  /// typed part of the form the most space on it. Standing them on end costs a
  /// quarter of the row and puts the choice and the number it applies to in
  /// one glance.
  Widget _entryFields(
    BuildContext context,
    ThemeData theme,
    List<Currency> currencies,
  ) {
    return Column(
      children: [
        // The two columns are sized from the fields, not from a guess: an
        // amount showing an error message is taller than one that is not, and
        // the buttons beside it grow with it.
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 96,
                child: DirectionSelector(
                  axis: Axis.vertical,
                  value: _direction,
                  onChanged: (d) => setState(() => _direction = d),
                ),
              ),
              const SizedBox(width: Insets.md),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: _amount,
                      focusNode: _amountFocus,
                      // The field the user opened this form to fill, so the
                      // keyboard lands on it. Only when the account was
                      // already decided -- on a genuinely new account the name
                      // is the first question and the caret belongs there
                      // instead.
                      autofocus: _locked,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: LedgerColors.of(
                          context,
                        ).forDirection(_direction),
                      ),
                      keyboardType: TextInputType.numberWithOptions(
                        decimal: (_currency?.decimalPlaces ?? 0) > 0,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(Money.allowedInput),
                      ],
                      decoration: InputDecoration(
                        labelText: 'المبلغ',
                        // No '0' placeholder. In a field this size it reads as
                        // a value already entered, and the user either types
                        // beside it or clears it first.
                        errorText: _amountError,
                        // Beside the figure it produces. A sum worked out on
                        // another phone and copied across is a sum nobody
                        // checks — and a wrong one in a ledger is
                        // indistinguishable from a wrong one agreed with a
                        // customer.
                        //
                        // A bare IconButton here claims the 48pt hit box a
                        // button is entitled to, which is most of the width of
                        // a field standing in half a row. Its own constraints,
                        // its own size.
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 38,
                          minHeight: 38,
                        ),
                        // Tinted, because a grey glyph inside a field reads as
                        // decoration. This one is a door to another screen and
                        // has to look like something to press.
                        prefixIcon: IconButton(
                          icon: Icon(
                            Icons.calculate_rounded,
                            size: 21,
                            color: theme.colorScheme.primary,
                          ),
                          tooltip: 'الآلة الحاسبة',
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 38,
                            minHeight: 38,
                          ),
                          onPressed: _openCalculator,
                        ),
                        suffixText: _currency?.code,
                        // Without this the suffix inherits the field's own
                        // style, and an empty box reads as though "ل.س ج" had
                        // already been typed into it.
                        suffixStyle: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      onChanged: (_) {
                        if (_amountError != null) {
                          setState(() => _amountError = null);
                        }
                      },
                    ),
                    const SizedBox(height: Insets.sm),
                    // Offers back what this shop has been writing lately, so
                    // "Sham Cash" is typed once and picked from a list every
                    // time after.
                    NoteField(
                      controller: _entryNote,
                      suggestions:
                          ref.watch(recentNotesProvider).valueOrNull ??
                          const [],
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _saving ? null : _save(),
                      image: _image,
                      onImageChanged: (file) => setState(() => _image = file),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (currencies.isNotEmpty) ...[
          const SizedBox(height: Insets.md),
          CurrencySelector(
            currencies: currencies,
            value: _currency!.id,
            onChanged: (currency) => setState(() {
              _currency = currency;
              // The amount deliberately survives the switch. It used to be
              // cleared here "for safety", which meant anyone who typed the
              // amount before picking the currency -- the natural order,
              // since the amount field comes first -- silently lost it,
              // saved, and got an account with no movement on it and no
              // error to explain why. Nothing is reinterpreted: the text is
              // re-parsed at the new precision on save, and a figure that
              // genuinely cannot survive it, like 1.50 in a currency with no
              // subunit, is refused there with a message.
              _amountError = null;
            }),
          ),
        ],
      ],
    );
  }

  /// [skipDetails] saves without the phone and note, whatever is sitting in
  /// their fields. Anything else would make تخطي a lie on a step the user has
  /// already typed into and then thought better of.
  Future<void> _save({bool skipDetails = false}) async {
    final repo = ref.read(ledgerRepositoryProvider);

    // Resolved here as well as in build, because build only assigns it once
    // the currency list has loaded. Reading a stale null would take the "no
    // currency, so no entry" path below and quietly drop the amount.
    final currencies =
        ref.read(currenciesProvider).valueOrNull ?? const <Currency>[];
    final currency =
        _currency ??
        (currencies.isEmpty
            ? null
            : currencies.firstWhere(
                (c) => c.id == (widget.currencyId ?? ''),
                orElse: () => currencies.firstWhere(
                  (c) => c.isDefault,
                  orElse: () => currencies.first,
                ),
              ));

    setState(() {
      _saving = true;
      _nameError = null;
      _amountError = null;
    });

    // The amount is optional, but if something was typed it must be valid --
    // silently discarding it would lose money the user believed they recorded.
    final typedAmount = _amount.text.trim().isNotEmpty;

    if (typedAmount && currency == null) {
      // Should not happen, but the alternative is saving the account and
      // throwing the movement away without a word, which is the one outcome
      // this form must never produce.
      _failOnAmount('تعذر تحديد العملة');
      return;
    }

    int? amountMinor;
    if (typedAmount && currency != null) {
      final parsed = Money.parse(
        _amount.text,
        decimalPlaces: currency.decimalPlaces,
      );
      final error = parsed.errorOrNull;
      if (error != null) {
        _failOnAmount(error.message);
        return;
      }
      amountMinor = parsed.valueOrNull;
    }

    // Nothing new is written while the free version is spent — not an entry,
    // and not an account to put one in. Checked before anything is created, so
    // there is no half-made account to tidy up afterwards, and reported as a
    // sheet from the top rather than as a validation error on the amount: the
    // amount is fine, the app is not.
    if (await repo.isReadOnly()) {
      if (!mounted) return;
      showLicenceNotice(context);
      return;
    }

    String personId;
    if (_existing != null) {
      personId = _existing!.person.id;
      if (amountMinor == null) {
        _failOnAmount('أدخل المبلغ');
        return;
      }
    } else {
      final created = await repo.addPerson(
        name: _name.text,
        phone: skipDetails ? '' : _phone.text,
        note: skipDetails ? '' : _personNote.text,
      );
      final error = created.errorOrNull;
      if (error != null) {
        _failOnName(error.message);
        return;
      }
      personId = created.valueOrNull!.id;
    }

    if (amountMinor != null && currency != null) {
      // Copied in only now that there is an entry to attach it to.
      final image = _image;
      final imageName = image == null
          ? null
          : await ref.read(entryImagesProvider).adopt(image.path);

      final recorded = await repo.addEntry(
        personId: personId,
        currencyId: currency.id,
        amountMinor: amountMinor,
        direction: _direction,
        imageName: imageName,
        // Stamped, not asked for. The date of a movement is simply when it was
        // written down, and a date picker on the busiest form in the app is a
        // field nearly everyone would tab past. Correcting one is still
        // possible from the entry itself.
        occurredOn: DateTime.now(),
        note: _entryNote.text,
      );

      final error = recorded.errorOrNull;
      if (error != null) {
        // The account was created moments ago purely as somewhere to hang this
        // movement. With the movement refused it has no reason to exist, so it
        // goes back — better than leaving an empty account the user never asked
        // for and now has to find and delete. An account the user was adding
        // *to* is left alone; it was already theirs.
        if (_existing == null) await repo.deletePerson(personId);
        if (!mounted) return;

        if (error == ValidationError.limitReached) {
          showLicenceNotice(context);
        } else {
          _failOnAmount(error.message);
        }
        return;
      }
    }

    // Refreshed here, by the screen that did the writing.
    //
    // It used to be left to whoever pushed this form, and the quick-add on a
    // ledger row got it wrong: its callback is owned by a list item, and a list
    // item that has been rebuilt or scrolled away in the meantime fails its
    // `context.mounted` check and silently skips the refresh — so the entry was
    // saved and the ledger went on showing the old balance until the app was
    // restarted. The code that changes the data is the code that knows it
    // changed.
    ref
      ..invalidate(peopleProvider)
      ..invalidate(currencyTotalsProvider)
      ..invalidate(convertedTotalsProvider)
      ..invalidate(recentNotesProvider)
      ..invalidate(entriesProvider(personId));

    if (mounted) Navigator.pop(context, true);
  }

  /// Refuses the save and puts the user back on the step that owns the
  /// problem, with the caret in the field that has to change.
  ///
  /// A save can be triggered from the last step, which is not necessarily the
  /// step the bad field is on: leaving an error on a screen the user is no
  /// longer looking at is how a form ends up "not saving" for no visible
  /// reason.
  void _failOnAmount(String message) {
    setState(() {
      _saving = false;
      _amountError = message;
      _step = _Step.entry;
    });
    _focus(_amountFocus);
  }

  void _failOnName(String message) {
    setState(() {
      _saving = false;
      _nameError = message;
      _step = _Step.name;
    });
    _focus(_nameFocus);
  }
}

/// The questions this form asks, in order.
///
/// [details] is never reached when the account already exists: there is
/// nothing optional left to learn about a person who is already in the ledger.
enum _Step { name, entry, details }

/// The question a step is asking, in words.
///
/// A step used to open with its fields and nothing else, which left the whole
/// upper half of the screen empty and the user to work out from a label what
/// was wanted. A line of plain language costs one row and answers it.
class _Prompt extends StatelessWidget {
  const _Prompt({required this.icon, required this.title, this.hint});

  final IconData icon;
  final String title;

  /// The part that is guidance rather than the question itself. Omitted when
  /// there is nothing to add — a hint that repeats the title is noise.
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Insets.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 18, color: theme.colorScheme.primary),
          ),
          const SizedBox(width: Insets.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (hint != null)
                  Text(
                    hint!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The surface a step's fields sit on.
///
/// Tinted, not outlined. The fields are already filled boxes, so a border here
/// would be a second frame saying what the fill already says; a quiet change of
/// surface is enough to read the group as one thing and stops each step looking
/// like loose controls dropped onto a blank page.
class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(Insets.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: Corners.lgAll,
      ),
      child: child,
    );
  }
}

/// Existing accounts matching the typed name.
///
/// Every row here, and the button under them, moves the form on. Nothing in
/// this list is a filter to be cleared -- each one is an answer to "which
/// account is this?", and answering it is the only reason the list appeared.
class _MatchList extends StatelessWidget {
  const _MatchList({
    required this.matches,
    required this.onPick,
    required this.onCreateNew,
  });

  final List<PersonSummary> matches;
  final ValueChanged<PersonSummary> onPick;

  /// None of these: carry on with the name as typed.
  final VoidCallback onCreateNew;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.info_outline,
                size: 18,
                color: theme.colorScheme.onSecondaryContainer,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  matches.length == 1
                      ? 'يوجد حساب بهذا الاسم'
                      : 'توجد ${matches.length} حسابات بهذا الاسم',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Shown with balances: the user picks "the أحمد who owes me 5,000",
          // not by name alone.
          for (final match in matches.take(4))
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: CircleAvatar(
                  radius: 16,
                  child: Text('${match.entryCount}'),
                ),
                title: Text(match.person.name),
                subtitle: match.person.phone == null
                    ? null
                    : Text(
                        match.person.phone!,
                        textDirection: TextDirection.ltr,
                      ),
                trailing: match.balances.isEmpty
                    ? const Text('—')
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final b in match.balances.take(2))
                            BalanceText(
                              balance: b,
                              style: theme.textTheme.labelSmall,
                            ),
                        ],
                      ),
                onTap: () => onPick(match),
              ),
            ),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(
                child: Text(
                  'اضغط على الحساب المطلوب، أو تابع بحساب جديد.',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
              // Filled, not a text button: it is one of two equal answers
              // here, not the quiet way out of the other one.
              FilledButton.tonal(
                onPressed: onCreateNew,
                child: const Text('حساب جديد'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Which account the step on screen is about.
///
/// Carries its own weight now that the name is a step of its own: past the
/// first screen, this line is the only thing saying whose account is being
/// written to.
class _AccountBanner extends StatelessWidget {
  const _AccountBanner({
    required this.icon,
    required this.label,
    required this.name,
    this.onChange,
  });

  final IconData icon;
  final String label;
  final String name;
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: Insets.lg),
      padding: const EdgeInsets.all(Insets.md),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: Corners.mdAll,
      ),
      child: Row(
        children: [
          Icon(icon, color: theme.colorScheme.onPrimaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ],
            ),
          ),
          if (onChange != null)
            TextButton(onPressed: onChange, child: const Text('تغيير')),
        ],
      ),
    );
  }
}

/// The one action bar the form has, whatever step is showing.
///
/// Advancing and saving share a button on purpose: there is only ever one way
/// forward, and the user should not have to work out which control they are
/// meant to press this time. [onSkip] adds the second way past a step that is
/// genuinely optional.
class _StepBar extends StatelessWidget {
  const _StepBar({
    required this.saving,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.onSkip,
  });

  final bool saving;
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) {
    final skip = onSkip;
    return Material(
      elevation: Elevations.raised,
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(Insets.md),
          child: SizedBox(
            height: 50,
            child: Row(
              children: [
                if (skip != null) ...[
                  TextButton(
                    onPressed: saving ? null : skip,
                    child: const Text('تخطي'),
                  ),
                  const SizedBox(width: Insets.sm),
                ],
                Expanded(
                  child: FilledButton.icon(
                    onPressed: saving ? null : onPressed,
                    icon: saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(icon),
                    label: Text(label),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
