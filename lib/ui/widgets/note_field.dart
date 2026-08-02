import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../theme/tokens.dart';
import 'image_viewer.dart';

/// A note field that offers back notes already used in the ledger.
///
/// A shop writes the same few words all day — دفعة, بضاعة, the name of a
/// supplier — and retyping them is exactly the friction that ends with entries
/// carrying no note at all. Typing `sh` offers `Sham Cash`; tapping it fills
/// the field.
///
/// Suggestions only ever appear once something has been typed, and nothing is
/// ever filled in on the user's behalf. A note that happens to match a previous
/// one is still whatever they typed, spelled their way.
class NoteField extends StatefulWidget {
  const NoteField({
    super.key,
    required this.controller,
    required this.suggestions,
    this.focusNode,
    this.label = 'ملاحظة',
    this.textInputAction,
    this.onSubmitted,
    this.image,
    this.onImageChanged,
  });

  final TextEditingController controller;

  /// Notes used before, newest first. Order is preserved in what is offered,
  /// so the most recently used matching note is the first one on the list.
  final List<String> suggestions;

  final FocusNode? focusNode;
  final String label;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  /// The photo attached to this entry, if any.
  ///
  /// A file rather than a path: the caller has already resolved it, and a field
  /// that went looking for files on disk while being typed into would be doing
  /// storage work on every keystroke.
  final File? image;

  /// Attaches, replaces or removes the photo. Null leaves the field text-only —
  /// which is what the person form wants, where a receipt has nothing to be
  /// attached to yet.
  final ValueChanged<File?>? onImageChanged;

  @override
  State<NoteField> createState() => _NoteFieldState();
}

/// The paperclip inside the note field, or the photo once there is one.
///
/// A thumbnail rather than a filled-in icon: the point of attaching a receipt
/// is being able to see at a glance that there *is* one, and which.
class _AttachButton extends StatelessWidget {
  const _AttachButton({
    required this.image,
    required this.onPick,
    required this.onRemove,
  });

  final File? image;
  final VoidCallback onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final file = image;

    if (file == null) {
      return IconButton(
        // A camera, not a paperclip. The clip is the generic "attach a file"
        // of an email client and says nothing about what this takes; what it
        // actually opens is the photo roll, and the glyph should say so before
        // it is pressed.
        icon: Icon(
          Icons.add_a_photo_outlined,
          size: 20,
          color: theme.colorScheme.primary,
        ),
        tooltip: 'إرفاق صورة',
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        onPressed: onPick,
      );
    }

    // Tap the picture to look at it properly; the cross takes it off. Removing
    // was a long press and nothing else, which is a hidden gesture on a
    // thumbnail this size — and it was the only way out of an attachment picked
    // by mistake.
    //
    // Sized to fit the slot a decorator gives a suffix, which is narrower than
    // the constraints asked for: a thumbnail and a button that each took the
    // room they wanted came to more than the field had, and overflowed it.
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: () => showImageViewer(context, file, onDelete: onRemove),
          child: ClipRRect(
            borderRadius: Corners.smAll,
            child: Image.file(
              file,
              width: 30,
              height: 30,
              fit: BoxFit.cover,
              // The file is gone from under us — deleted from the gallery, or
              // the copy lost. A broken-image glyph says so; a crash does not.
              errorBuilder: (context, _, _) => Icon(
                Icons.broken_image_outlined,
                size: 18,
                color: theme.colorScheme.outline,
              ),
            ),
          ),
        ),
        SizedBox(
          width: 28,
          height: 30,
          child: IconButton(
            icon: Icon(Icons.close, size: 15, color: theme.colorScheme.outline),
            tooltip: 'إزالة الصورة',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: onRemove,
          ),
        ),
      ],
    );
  }
}

class _NoteFieldState extends State<NoteField> {
  /// [RawAutocomplete] insists on owning both the controller and the focus
  /// node or neither, and the controller belongs to the form. So when the
  /// caller has no opinion about focus, one is kept here.
  FocusNode? _ownFocus;

  FocusNode get _focusNode => widget.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  void dispose() {
    _ownFocus?.dispose();
    super.dispose();
  }

  /// Asks where the photo should come from, then takes it.
  ///
  /// Both ways in, because both happen: a receipt already photographed sits in
  /// the roll, and one still on the counter is quicker to shoot than to
  /// photograph, find and attach.
  ///
  /// Only ever photographs. The camera returns one by definition, and the
  /// gallery goes through Android's photo picker — see `main.dart` — so neither
  /// path can hand back a PDF or a spreadsheet.
  Future<void> _pick() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('التقاط صورة'),
              onTap: () => Navigator.pop(sheet, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('اختيار من المعرض'),
              onTap: () => Navigator.pop(sheet, ImageSource.gallery),
            ),
            const SizedBox(height: Insets.sm),
          ],
        ),
      ),
    );
    if (source == null) return;

    final picked = await ImagePicker().pickImage(
      source: source,
      // Downscaled on the way in. A modern phone photo is several megabytes,
      // and a ledger that grows by that much per receipt stops being something
      // anyone can back up.
      maxWidth: 1600,
      imageQuality: 82,
    );
    if (picked == null) return;
    widget.onImageChanged?.call(File(picked.path));
  }

  /// At most six. A longer list covers the form it is standing on, and past the
  /// first few the user finds it faster to finish typing.
  Iterable<String> _options(TextEditingValue value) {
    final query = value.text.trim().toLowerCase();
    if (query.isEmpty) return const Iterable<String>.empty();
    return widget.suggestions
        .where((note) {
          final candidate = note.toLowerCase();
          // A suggestion identical to what is already typed would be a row
          // that does nothing when tapped.
          return candidate != query && candidate.contains(query);
        })
        .take(6);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return RawAutocomplete<String>(
      textEditingController: widget.controller,
      focusNode: _focusNode,
      optionsBuilder: _options,
      onSelected: (_) => _focusNode.unfocus(),
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
        return TextField(
          controller: controller,
          focusNode: focusNode,
          textInputAction: widget.textInputAction,
          onSubmitted: (value) {
            // Lets the autocomplete take the highlighted option first, so the
            // keyboard's action key behaves the way the list looks.
            onFieldSubmitted();
            widget.onSubmitted?.call(value);
          },
          decoration: InputDecoration(
            labelText: widget.label,
            // The attachment lives in the field it belongs to. A photo of a
            // receipt is part of the note — what this movement was — and a
            // separate control elsewhere on the form would be one more thing
            // to find.
            // A floor only. A ceiling here is not a promise the decorator keeps
            // — it hands the suffix whatever room the field has left, which can
            // be less — so the attachment sizes itself to fit rather than
            // trusting a maximum it was never guaranteed.
            suffixIconConstraints: const BoxConstraints(
              minWidth: 40,
              minHeight: 40,
            ),
            suffixIcon: widget.onImageChanged == null
                ? null
                : _AttachButton(
                    image: widget.image,
                    onPick: _pick,
                    onRemove: () => widget.onImageChanged!(null),
                  ),
          ),
        );
      },
      optionsViewBuilder: (context, onSelected, options) {
        return Align(
          alignment: AlignmentDirectional.topStart,
          child: Material(
            elevation: Elevations.overlay,
            borderRadius: Corners.mdAll,
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 190),
              child: ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: options.length,
                itemBuilder: (context, index) {
                  final option = options.elementAt(index);
                  return InkWell(
                    onTap: () => onSelected(option),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Insets.md,
                        vertical: Insets.md,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.history,
                            size: 16,
                            color: theme.colorScheme.outline,
                          ),
                          const SizedBox(width: Insets.sm),
                          Expanded(
                            child: Text(
                              option,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
