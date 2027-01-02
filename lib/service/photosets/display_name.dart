import 'package:path/path.dart' as p;

import 'zip_reader.dart';

/// The name a photoset is shown by (`ai/photoset_pack.md` §2): the last segment
/// of its path, with the extension removed when it has one.
///
/// The part after the last dot is an extension only when it is one of the
/// formats the app reads and writes — the same test the photo and the archive
/// readers use (`ai/photoset_pack.md` §4). A set name is a name the user wrote,
/// and it may have dots in it, such as a date: `2023.11.10` is part of the
/// name, not an extension, so a name like that is shown as it is. An archive
/// keeps the rule §2 states — `set01.zip` reads as `set01`, and so does a
/// folder named `set01.zip` (§11).
///
/// It is one rule because three places have to say the same name: a line of the
/// list of sets, the folder the copies are written to, and the list of sets the
/// post shows (`ai/picking.md` §7, `ai/photoset_pack.md` §7). It is pure: the
/// name is what the path says, not what the entry is on disk, so it is the same
/// before a run and while one is going.
String photosetDisplayName(String path) {
  final name = p.basename(path);
  final extension = p.extension(name);

  if (extension.isEmpty) {
    return name;
  }

  if (!zipExtensions.contains(extension.substring(1).toLowerCase())) {
    return name;
  }

  return name.substring(0, name.length - extension.length);
}
