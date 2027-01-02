import 'dart:isolate';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../images/image_dimensions.dart';
import 'zip_reader.dart';

/// What one entry under the picked folder is (`ai/photoset_pack.md` §11): an
/// archive, or a folder with the images in it. It is read from the filesystem,
/// because the name is what the app records the item by, and a name does not
/// say what an entry is — a folder named `set01.zip` is a folder, and its
/// display name is derived from the name either way (`ai/photoset_pack.md` §2).
/// This is the same decision the scan makes when it chooses a reader for an
/// entry, so the page and the run cannot disagree about which kind a pack is.
enum ContainerKind { archive, folder }

/// Which way the pack as a whole can be converted. A pack whose items are not
/// all one kind has no single direction, so there is nothing to ask for it and
/// nothing is drawn for it (rule 14, `ai/doc.md` §2); converting a mixed pack
/// one item at a time is in `lib/TODO.MD`.
enum PackKind { archives, folders, mixed }

/// One item as the run is asked to convert it: the path the app records it by,
/// which is the record ID, and the name the display rule gives it
/// (`ai/photoset_pack.md` §2). The name is what the run writes the converted
/// container under, so it is given to the run rather than worked out here: the
/// display rule is the feature's, and this is the part that touches the
/// filesystem.
class ConversionItem {
  const ConversionItem({required this.itemPath, required this.displayName});

  /// The item path, relative to the picked folder.
  final String itemPath;

  final String displayName;
}

/// A photo inside an item that the run could not read or write, with the
/// reason. A name is not a reason, so the page names the photo and the log
/// keeps this, exactly as the scan's readers report a photo whose header cannot
/// be read (`ai/photoset_pack.md` §4).
class UnwrittenPhoto {
  const UnwrittenPhoto(this.name, this.error);

  final String name;
  final String error;
}

/// What the run did to one item: the name the new folder has it under, or the
/// reason the item could not be converted, and the photos inside it that could
/// not be taken. The reason travels with the item as data, because a run is a
/// container and cannot hold the log, and the controller is the place that
/// writes it, as the scan is (`ai/photoset_pack.md` §4). The page names the
/// item, which is what rule 13 leaves for the widget. A file the run could not
/// take does not stop the item, as one file does not fail a scan, so an item
/// written with some of its photos missing is converted.
class ConvertedItem {
  const ConvertedItem({
    required this.itemPath,
    required this.convertedPath,
    this.error,
    this.notWritten = const [],
  });

  /// The item path as the app held it before the run.
  final String itemPath;

  /// The name the new folder has this item under, with the extension of the
  /// form it became. That is the item path after the run, because the new
  /// folder is the path the app records the source as, so the ID moves to the
  /// name the run wrote (`ai/release_structure.md` §4).
  final String convertedPath;

  /// Why the item could not be converted, and null when it was. An entry that
  /// is not in the folder is the one case the run cannot answer for itself.
  final String? error;

  /// The photos inside this item that could not be read or written, in the
  /// order the source gives them.
  final List<UnwrittenPhoto> notWritten;

  bool get converted => error == null;
}

sealed class ConversionResult {
  const ConversionResult();
}

enum ConversionFailureKind {
  /// The picked folder is not there.
  sourceNotFound,

  /// The name the originals are renamed to is taken, so nothing was written. A
  /// second run in the same folder is this case, because the backup is what the
  /// first run left (`ai/photoset_pack.md` §11).
  backupExists,

  /// The folder the user picked could not be renamed, or the folder the run
  /// writes could not be created. Nothing was written.
  notCreated,
}

final class ConversionFailure extends ConversionResult {
  const ConversionFailure(this.kind, [this.error]);

  final ConversionFailureKind kind;

  /// What the filesystem answered, for the case the run cannot name without an
  /// exception. The log keeps it; the page shows the kind (rule 13).
  final String? error;
}

final class ConversionSuccess extends ConversionResult {
  const ConversionSuccess({required this.backupPath, required this.items});

  /// Where the originals are, as the run put them. Nothing records it; this is
  /// what the run did, and the only place the path is known.
  final String backupPath;

  /// The items, in the order the caller gave them, which is the order the scan
  /// wrote the records in (`ai/photoset_pack.md` §4).
  final List<ConvertedItem> items;
}

/// What the run reports while it works: the items converted over the items it
/// was asked to convert. An item it could not convert does not move [done], so
/// the count is what the run wrote — the same measure the shared `ProgressRow`
/// and the Upload section's bars follow (`ai/picking.md` §7,
/// `ai/upload_images.md`). [item] is the item this report is about; the first
/// report names none, because it only gives the total the run can know before
/// it touches a single file. The count is over items, because the work the user
/// asked for is the pack, and a set is the unit the run works in.
class ConversionProgress {
  const ConversionProgress({
    required this.done,
    required this.total,
    this.item,
  });

  final int done;
  final int total;

  final ConvertedItem? item;
}

/// The run that turns a pack into the other form (`ai/photoset_pack.md` §11),
/// called only when the user asks: opening a release is a read and changes
/// nothing (`ai/release_structure.md` §4). The originals are never modified —
/// every photo is written as a copy — and the one thing the run changes about
/// what the user picked is the name of the folder, which is the exception the
/// rule that the app never alters the user's directories now states
/// (`ai/release_structure.md` §2). It writes nothing to a manifest and shows no
/// messages (rule 13).
///
/// Like the readers, it holds nothing between two items, so each item is
/// converted on another isolate: a real pack is tens of thousands of photos,
/// and work that cannot be interrupted on the UI isolate would freeze the page
/// until the last set was written (`ai/photoset_pack.md` §4).
class PhotosetConverter {
  const PhotosetConverter();

  /// The suffix the folder the user picked is renamed with. The run leaves the
  /// path the app records the source as for the folder it writes, so the record
  /// stays valid while the items are being read (`ai/photoset_pack.md` §11).
  static const backupSuffix = '_rp_backup';

  /// Where the originals are put, from the path the user picked. Nothing
  /// records it: the path is derived, as a preview thumbnail's path is derived
  /// from the record it belongs to (`ai/release_structure.md` §4).
  String backupPath(String sourcePath) =>
      p.join(p.dirname(sourcePath), p.basename(sourcePath) + backupSuffix);

  /// What one entry under the picked folder is on disk, or null when it is not
  /// there. The extension list is the format the app reads and writes, so the
  /// same file is not an archive here and something else there.
  ContainerKind? kindOf(String path) {
    final type = FileSystemEntity.typeSync(path);

    if (type == FileSystemEntityType.directory) {
      return ContainerKind.folder;
    }

    if (type == FileSystemEntityType.file && _isArchive(path)) {
      return ContainerKind.archive;
    }

    return null;
  }

  /// Which way the items the app holds can be converted, read from what each
  /// entry is on disk. Null when nothing has a kind, so there is nothing to
  /// decide. The widget asks while it builds, because the label and the button
  /// are what that answer draws — the same shape as the Upload section's
  /// `hasUploadableImages()` (`ai/upload_images.md`). An entry that is not
  /// there does not decide the direction; it is reported by the run, because
  /// the run is the place that says what the source contains.
  PackKind? packKind(String sourcePath, List<String> itemPaths) {
    final present = [
      for (final path in itemPaths)
        if (kindOf(p.join(sourcePath, path)) != null)
          kindOf(p.join(sourcePath, path))!,
    ];

    if (present.isEmpty) {
      return null;
    }

    if (present.every((kind) => kind == ContainerKind.archive)) {
      return PackKind.archives;
    }

    if (present.every((kind) => kind == ContainerKind.folder)) {
      return PackKind.folders;
    }

    return PackKind.mixed;
  }

  /// The items converted into the folder with the original name
  /// (`ai/photoset_pack.md` §11). The folder the user picked is renamed, the
  /// folder the run writes is created at the path the app records the source
  /// as, and every photo is written as a copy. A run that fails part way leaves
  /// the items it wrote and reports the ones it did not, as a scan that could
  /// not read one set leaves the rest. The order is the order the caller gives,
  /// which is the order the scan wrote the records in.
  Future<ConversionResult> convert(
    String sourcePath,
    List<ConversionItem> items, {
    required void Function(ConversionProgress progress) onProgress,
  }) async {
    if (!Directory(sourcePath).existsSync()) {
      return const ConversionFailure(ConversionFailureKind.sourceNotFound);
    }

    final backup = backupPath(sourcePath);

    if (FileSystemEntity.typeSync(backup) != FileSystemEntityType.notFound) {
      return const ConversionFailure(ConversionFailureKind.backupExists);
    }

    try {
      Directory(sourcePath).renameSync(backup);
      Directory(sourcePath).createSync();
    } catch (error) {
      return ConversionFailure(ConversionFailureKind.notCreated, '$error');
    }

    // The total is what the first report says, before any item is touched.
    onProgress(ConversionProgress(done: 0, total: items.length));

    final converted = <ConvertedItem>[];

    for (final item in items) {
      final result = await Isolate.run(
        () async => _convertItem(backup, sourcePath, item),
      );

      converted.add(result);

      onProgress(
        ConversionProgress(
          done: [
            for (final one in converted)
              if (one.converted) one,
          ].length,
          total: items.length,
          item: result,
        ),
      );
    }

    return ConversionSuccess(backupPath: backup, items: converted);
  }

  Future<ConvertedItem> _convertItem(
    String backupPath,
    String targetRoot,
    ConversionItem item,
  ) async {
    final entryPath = p.join(backupPath, item.itemPath);
    final kind = kindOf(entryPath);

    if (kind == null) {
      return ConvertedItem(
        itemPath: item.itemPath,
        convertedPath: item.displayName,
        error: 'the entry is not in the folder',
      );
    }

    // The name the new folder has the item under is the display rule's name
    // with the extension of the form it becomes, so a run that moves an item
    // also gives it the name its own path says it has (`ai/photoset_pack.md`
    // §2).
    final targetName = kind == ContainerKind.archive
        ? item.displayName
        : '${item.displayName}.$zipExtension';

    return kind == ContainerKind.archive
        ? _unpack(backupPath, targetRoot, item, targetName)
        : _pack(backupPath, targetRoot, item, targetName);
  }

  /// One set unpacked: the entries directly at the archive root, in the order
  /// the archive lists them (`ai/photoset_pack.md` §4), written as files in the
  /// folder named by the display rule. A deflated entry is decoded here because
  /// a source archive may have compression, and the run does not assume it does
  /// not (`ai/photoset_pack.md` §5). An entry that cannot be read is reported
  /// for that entry, not for the set, as the reader reports a photo whose
  /// header it cannot read. Entries outside the photo list are not part of the
  /// item, so they are not written (`ai/photoset_pack.md` §4), and an archive
  /// with no entries is an empty folder rather than nothing.
  Future<ConvertedItem> _unpack(
    String backupPath,
    String targetRoot,
    ConversionItem item,
    String targetName,
  ) async {
    final target = Directory(p.join(targetRoot, targetName));
    final notWritten = <UnwrittenPhoto>[];

    try {
      target.createSync(recursive: true);
    } catch (error) {
      return ConvertedItem(
        itemPath: item.itemPath,
        convertedPath: targetName,
        error: '$error',
      );
    }

    final stream = InputFileStream(p.join(backupPath, item.itemPath));

    try {
      final archive = ZipDecoder().decodeStream(stream);

      for (final entry in archive) {
        if (!entry.isFile || !isPhotoExtension(entry.name)) {
          continue;
        }

        // A set is the files directly inside it, so an entry in a folder inside
        // the archive is not part of the item (`ai/photoset_pack.md` §9).
        if (p.dirname(entry.name) != '.') {
          continue;
        }

        final name = p.basename(entry.name);

        try {
          final bytes = entry.readBytes() ?? const <int>[];

          if (bytes.isEmpty) {
            notWritten.add(
              UnwrittenPhoto(name, 'the entry has no content to read'),
            );
            continue;
          }

          await File(p.join(target.path, name))
              .writeAsBytes(bytes, flush: true);
        } catch (error) {
          notWritten.add(UnwrittenPhoto(name, '$error'));
        }
      }
    } catch (error) {
      return ConvertedItem(
        itemPath: item.itemPath,
        convertedPath: targetName,
        error: '$error',
        notWritten: notWritten,
      );
    } finally {
      stream.closeSync();
    }

    return ConvertedItem(
      itemPath: item.itemPath,
      convertedPath: targetName,
      notWritten: notWritten,
    );
  }

  /// One set packed: the photos directly inside the folder, in the order a file
  /// manager shows them, written as entries with no compression
  /// (`ai/photoset_pack.md` §11). The entries are stored rather than deflated
  /// on purpose: the photos are already compressed, so a stored archive is the
  /// same bytes with nothing done to them, and a reader takes such an entry as
  /// it is. A file that cannot be read is reported for that file, and the rest
  /// of the set is written; a set with no photos is an empty archive rather
  /// than nothing. The memory one item costs is the set, because the package
  /// writes an archive from the entries it is given.
  Future<ConvertedItem> _pack(
    String backupPath,
    String targetRoot,
    ConversionItem item,
    String targetName,
  ) async {
    final folder = Directory(p.join(backupPath, item.itemPath));
    final notWritten = <UnwrittenPhoto>[];

    final names = [
      for (final entity in folder.listSync())
        if (entity is File && isPhotoExtension(entity.path))
          p.basename(entity.path),
    ]..sort();

    final archive = Archive();

    for (final name in names) {
      try {
        final bytes = await File(p.join(folder.path, name)).readAsBytes();
        final entry = ArchiveFile.bytes(name, bytes);
        entry.compression = CompressionType.none;
        archive.add(entry);
      } catch (error) {
        notWritten.add(UnwrittenPhoto(name, '$error'));
      }
    }

    final target = File(p.join(targetRoot, targetName));

    try {
      await target.create(recursive: true);
      await target.writeAsBytes(ZipEncoder().encode(archive), flush: true);
    } catch (error) {
      return ConvertedItem(
        itemPath: item.itemPath,
        convertedPath: targetName,
        error: '$error',
        notWritten: notWritten,
      );
    }

    return ConvertedItem(
      itemPath: item.itemPath,
      convertedPath: targetName,
      notWritten: notWritten,
    );
  }

  bool _isArchive(String name) =>
      zipExtensions.contains(name.split('.').last.toLowerCase());
}
