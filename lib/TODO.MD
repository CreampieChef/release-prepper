* Tracker icons: the registry (`lib/feature/tracker_icon.dart`) has one entry,
  for PornoLab, and `Tracker` has one value, so there is no other tracker to add
  an icon for yet. A tracker with no asset draws a placeholder, so this is
  actionable only when another tracker is added.
* Open Release: a folder that does not exist, or a `release.json` that cannot be
  read, is reported as the file not being there. The content of the manifest is
  checked and reported as a failure of its own; what is left is to tell the two
  apart, and to give the menu item a busy or disabled state while the picker and
  the load are in flight.
* Validation for the subsite and site fields: the shape of the two domains. The
  rule engine reports an unfilled required field and the date shape only, so
  this needs a problem kind of its own.
* Renamed files: the record ID is the relative path, so a rename loses the
  record and its URLs. Moving the data to the new name is not built; the app
  accepts the data is gone.
* Multiple posters in Release Info: single video keeps its placeholder-only
  second slot, and a video pack can add more placeholder slots, each with its
  own remove button. Real additional poster records, equal-priority posters,
  and backup links for both are not built.
* Validation for the other release types, per tracker, and how many posters a
  release may have. Only the single video field list states rules, so nothing is
  checked for the others, and the required set a tracker wants is not known
  until more release types are covered.
* bbcode in description and additional information. The renderer emits the value
  as it is; bbcode appears only because the `text` style rule is empty.
* Validation of description templates and style files: every style slot a
  template uses is defined, and every bbcode tag a style rule uses is in the
  tracker's whitelist. A style that does not define a slot renders its content
  unchanged, and there is no whitelist.
* An image with no `thumb_url` is skipped by the message block, which is the
  right behaviour only when it cannot happen. Showing an error for it is not
  built.
* Lock the source folder field once records exist, so re-picking a folder cannot
  change the paths that are the record IDs. Re-picking the same folder does
  nothing; a different folder loses the records and their URLs.
* Editor: a button that fills the release-level tags from the items.
  One-directional on purpose — editing a release field must not overwrite the
  items it was built from.
* Converting a pack that is not one kind: the run needs one direction for the
  whole pack, so a pack with both archives and folders has no run to ask for and
  the page says there is none. Converting such a pack one item at a time is what
  is left, and it needs the label to say what each item becomes rather than what
  the pack is (`ai/photoset_pack.md` §11).
* Extra files in a set: the conversion writes only the files the scan counts as
  photos, so a set with a text file, a subfolder, or an archive entry outside
  the photo extension list is written without them. Whether a set may hold those
  at all is the open question `ai/photoset_pack.md` §9 keeps, so the rules about
  files outside the photo list have to be reviewed there before the run says
  something different from the scan.
* Runs that end while their tab is closed: the numbers of a run in progress, and how
  it ended, are shown from the shared state (`ai/progress_runs.md`), so they are
  there when the user comes back to the tab. What a run reports after it ends — the
  message, the lines a table draws, the count handed to the write path — is shown by
  the widget that asked for the run, and that widget is not built while another tab
  is selected. Showing what a finished run reported is what is left: the outcome the
  run had is in the state, but the results it produced are not.
* Progress reporting for the generation runs: the Screenshots section and the Video
  pack section's Generate run write files one at a time but report nothing, so
  there is nothing for the panel or a row to show (`ai/progress_runs.md` §5). The
  run needs a report of what it has written against what it was asked to write;
  the drawing then follows the rule the sections already follow.
* Window size on macOS: the Linux and Windows runners read `window_size.txt`
  before they create the window, so a run starts at the size the last one had.
  The macOS runner does not read it — `macos/Runner/MainFlutterWindow.swift`
  uses the frame the storyboard gives it — so on macOS the record is written and
  never applied. Adding it there is the same reading as the other two in Swift,
  with `path_provider`'s macOS directory rule reproduced, which is what
  `ai/doc.md` §7 keeps as one rule with three implementations.
