import 'package:flutter_test/flutter_test.dart';

import 'package:release_prepper/service/photosets/display_name.dart';

void main() {
  // An extension is a segment one of the app's format lists contains, so an
  // archive is read by the rule and a name the user wrote is not
  // (`ai/photoset_pack.md` §2).
  test('the name is the path without its extension', () {
    expect(photosetDisplayName('set01.zip'), 'set01');
    expect(photosetDisplayName('set01'), 'set01');
  });

  // The dots in a date are part of the name, not an extension, so a set named
  // with a date keeps its whole name — the same name the line of the list
  // draws, the folder the copies are written to, and the block the post builds.
  test('a name with a date in it keeps the part after the dot', () {
    const name = '[oopsfamily.com] - 2023.11.10 - Chloe Rose (x160)';

    expect(photosetDisplayName(name), name);

    // The same set as an archive reads the same, because there the segment
    // after the last dot is a format the app reads.
    expect(photosetDisplayName('$name.zip'), name);
  });

  // A last segment that is not one of the formats is not an extension, and a
  // name that opens with a dot has none, so neither is cut.
  test('a name whose last segment is not a format is not cut', () {
    expect(photosetDisplayName('set.01'), 'set.01');
    expect(photosetDisplayName('.zip'), '.zip');
  });
}
