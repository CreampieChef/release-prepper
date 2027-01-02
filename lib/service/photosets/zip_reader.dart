import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../images/image_dimensions.dart';
import 'photoset_scanner.dart';

/// The format this reader reads and the conversion writes: ZIP only
/// (`ai/photoset_pack.md` §5, §11). RAR and 7z need a real decoder, not a
/// container parser, so they would mean an external tool as a new required
/// native tool and are not in scope. The name is here because it is the format,
/// so the reader and the run cannot disagree about which extension is an
/// archive or which one the run writes.
const zipExtension = 'zip';

const zipExtensions = {zipExtension};

/// A photoset that is a ZIP archive.
///
/// This is the reader half of what rule 12 in `ai/doc.md` records for the
/// `archive` package — the writer half is `converter.dart` — and the reason the
/// package is used is not convenience: the parts a hand-written reader gets
/// wrong are the ones real archives have — zip64 sizes when the plain
/// end-of-central-directory record holds placeholders, data descriptors from a
/// streaming writer, encrypted entries.
///
/// The order is the order the archive lists its entries, which is what
/// `ai/photoset_pack.md` §4 says for an archive; a directory has no order of
/// its own, so the other reader sorts by name.
class ZipPhotosetReader implements PhotosetReader {
  const ZipPhotosetReader();

  @override
  bool canRead(SourceEntry entry) =>
      zipExtensions.contains(entry.name.split('.').last.toLowerCase());

  @override
  Future<List<ScannedPhoto>> read(String path) async {
    final stream = InputFileStream(path);

    try {
      // The archive is read through a stream over the file, so the entries are
      // windows into it rather than copies of it: a pack is not held in memory.
      final archive = ZipDecoder().decodeStream(stream);
      final photos = <ScannedPhoto>[];

      for (final entry in archive) {
        if (!entry.isFile || !isPhotoExtension(entry.name)) {
          continue;
        }

        final header = await _readHeader(entry);

        photos.add(
          ScannedPhoto(
            name: p.basename(entry.name),
            // The entry's size as the archive states it, uncompressed, which is
            // the size the file has there: the same kind of number as the size
            // on disk for a file in a folder (`ai/photoset_pack.md` §3).
            size: entry.size,
            dimensions: header.dimensions,
            readError: header.error,
          ),
        );
      }

      return photos;
    } finally {
      stream.closeSync();
    }
  }

  /// The whole entry, for the photo that is copied into the release. The
  /// central directory is read again here, because `read` closes the archive
  /// when it returns; the cost is one lookup per picked photo, and the rule
  /// picks at most [maximumPicks] plus one per set, so it is bounded by the
  /// picks rather than by the pack.
  @override
  Future<List<int>> photoBytes(String path, String name) async {
    final stream = InputFileStream(path);

    try {
      final archive = ZipDecoder().decodeStream(stream);

      for (final entry in archive) {
        // The name `read` reported is the basename of the entry, so this
        // matches what it produced.
        if (entry.isFile && p.basename(entry.name) == name) {
          // The whole entry, decompressed: copying needs the photo in full,
          // which is what reading only the header exists to avoid.
          return entry.readBytes() ?? const [];
        }
      }

      return const [];
    } on ArchiveException {
      // An encrypted entry has no password here, and a truncated one gives what
      // decoded. Either way the photo is not copied and the caller reports it.
      return const [];
    } finally {
      stream.closeSync();
    }
  }

  /// One entry's header, read as `HeaderBytes` says: from where its last answer
  /// ended, so the walk is not given the entry from its beginning again for
  /// every step. A stored entry is read as it is; a deflated one is decoded
  /// lazily, so only the bytes the header is made of are decoded. The package's
  /// own decode path would materialise the whole entry, which is what reading
  /// headers exists to avoid.
  ///
  /// The lazy path does decrypt, so an encrypted entry is read as well — but
  /// only with a password, which the app does not have. Entries stored with
  /// another method are not decoded here, because a ZIP of photos is stored or
  /// deflated: JPEG, PNG and WebP are already compressed.
  ///
  /// What cannot be read is answered with the reason for that entry, because
  /// one entry does not fail the set (`ai/photoset_pack.md` §4). A truncated
  /// entry gives what decoded, which is not a header, and an encrypted one
  /// throws because there is no password. The reason is what the log records.
  Future<HeaderRead> _readHeader(ArchiveFile entry) async {
    try {
      final stored = entry.rawContent?.getStream(decompress: false);

      if (stored == null) {
        // An entry with no content to read. This is where it says so.
        return const HeaderRead.failed('the entry has no content to read');
      }

      stored.setPosition(0);

      final bytes = entry.compression == CompressionType.deflate
          ? const ZLibDecoder().decodeLazy(stored, raw: true)
          : stored;

      return await readImageDimensionsFrom(
        (length) async => bytes.readBytes(length).toUint8List(),
      );
    } on ArchiveException catch (error) {
      return HeaderRead.failed('$error');
    }
  }
}
