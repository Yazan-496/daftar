import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

const _uuid = Uuid();

/// Where photos attached to entries live, and how they get there.
///
/// Copied into the app's own folder rather than referenced where they were
/// picked. A gallery URI is a loan: the user deletes the photo, or Android
/// revokes the grant on the next launch, and the receipt attached to a movement
/// of money is gone. A copy is the app's to keep for as long as the entry is.
///
/// The database stores the file *name* only — see `Entries.imageName`.
class EntryImages {
  const EntryImages();

  static const _folder = 'entry_images';

  Future<Directory> _directory() async {
    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory(p.join(documents.path, _folder));
    if (!directory.existsSync()) await directory.create(recursive: true);
    return directory;
  }

  /// The file behind a stored name, or null when there is none — including
  /// when the name is there but the file is not, which is a picture the user
  /// removed from underneath us rather than an error worth throwing.
  Future<File?> resolve(String? name) async {
    if (name == null || name.isEmpty) return null;
    final directory = await _directory();
    final file = File(p.join(directory.path, name));
    return file.existsSync() ? file : null;
  }

  /// Copies a picked photo in and returns the name to store.
  Future<String?> adopt(String sourcePath) async {
    final source = File(sourcePath);
    if (!source.existsSync()) return null;

    final directory = await _directory();
    // A new name every time, so re-attaching the same gallery photo to two
    // entries cannot make them share a file that either could delete.
    final name = '${_uuid.v4()}${p.extension(sourcePath).toLowerCase()}';
    await source.copy(p.join(directory.path, name));
    return name;
  }

  /// Removes the file behind a name.
  ///
  /// Called when an attachment is replaced or taken off an entry — never on
  /// deleting the entry itself, which is a soft delete that can be undone, and
  /// an undo that restored a row pointing at a file we had erased would be a
  /// worse outcome than a few stray kilobytes.
  Future<void> discard(String? name) async {
    final file = await resolve(name);
    if (file != null) await file.delete();
  }
}

final entryImagesProvider = Provider<EntryImages>((ref) => const EntryImages());
