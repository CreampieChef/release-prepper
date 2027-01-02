# Torrent

A new section called **Torrent** is added to the release editor. It is not tied
to a release type: the tool takes a file or a folder, so the section works for
every type.

The section follows the Message section, in the order the page lists its
sections, for every type whose sections are stacked below Release Info — the
single video, the video pack and the two photoset types (`ai/doc.md` §2). The
image folder is the one type that is not stacked: its form is the poster box and
the column of the values its scan counted, and the section is the last thing in
that column, as it has always been for a type whose second column is the one
listing the release's files.

The section is at the shared 1000 px cap when the place it is in is wider, and
at the width of the column it is in when that column is narrower, because the cap
is a maximum rather than a fixed width.

## What it does

The app calls `mkbrr create` on what the user picked — the source, which is a
file or a directory — and writes the torrent in the release folder.

```
mkbrr create <release.source> --private=<the flag the release has> --output <release_dir>/<release_name>.torrent
```

The output name is the release name, not the source basename, so a torrent made
from a picked folder is named after the release. `--output` is passed explicitly
because the tool's default is `<source basename>.torrent` written in the working
directory, and `ToolRunner` does not set one (`ai/bundled_native_tools.md`).

The app passes no tracker or comment. It passes the piece length as the rule
§The rules a tracker has states, as 2^n — the one the size check found for the
release when the search raised it, and the tracker's maximum otherwise — and
passes nothing when the tracker has no rule for it, which is the tool's
unlimited. The two forms are never both stated, because the app passes one of
them: the value the check found, or the maximum. A run whose rules cannot be
read is not started at all. It does not retry.

The file is an output, not a record: nothing is written to `release.json` or
`images.json`, so the app keeps no state for it and a run writes over whatever
is there. Re-running is what a user expects after a file in the release changes.
The one thing the app does record for this feature is the Private flag, because
that is a choice the user makes rather than a result of a run (§The Private
flag). The other recorded value belongs to another feature: the path its post
wrote the tracker's file at, `trackerTorrentFile`, because a release opened
again cannot otherwise say which file the post wrote, and that path is what the
editor's heading opens (`ai/pornolab_upload.md` §6, §11).

## The rules a tracker has

Each tracker has its own rules for the file the app builds. PornoLab's are a
maximum piece length of 16 MiB and a maximum file size of 1 MiB. They are stored
in `tracker_config.json` in the app data directory (`ai/doc.md` §7), the app's
first file the user can change without building the app again, so a rule the
site changes is changed there rather than in the code.

The rules the app knows for the trackers it knows are in
`lib/service/tracker/tracker_config.dart`, and they are what the file is written
with when it is not there and what a file that can be read but does not name a
tracker falls back to: the file is an override rather than the whole answer. The
file changes the values of rules the app has; it cannot add one, so a block
lists only the keys the app knows for that tracker and every one of them has to
be there. A value is a whole number of bytes, and for the piece length key the
shape the format states is stricter: it has to be a power of two with an
exponent between 16 and 27, because that is the form the tool takes and a call
cannot state anything else. The two ends of that range are the constants the
values are built from, so a rule and the list of values it allows are one thing
rather than two, and the words for a value outside the range name the values it
could have been instead of describing the shape — a list is something a value
can be read out of, since the file is written as byte counts. The file size key
has no such rule, because nothing turns it into 2^n. A file that is missing a
key, or states a value the format cannot mean, or names a tracker this version
does not know, is rejected as a whole rather than read in part, and a rejected
file is left as the user wrote it rather than rewritten.

A rejected file is not read as the app's rules either, because a value it states
is not a value the app could act on: the run that needed the rules is refused,
and what is wrong is said as what it is — the case, and the key the file got
wrong. The reader states which case a file can fail to be, and the words for
each case are the section's, as the words for every result are. A config problem
is said in a popup rather than as a line in the section: no run happened, so
there is no bar a line could belong to, and what is wrong is a change the user
has to make to a file, which is what a popup is for. Nothing is kept in the
section after the popup is closed, because the popup is the answer.

The first read writes the file with the rules the app knows, so there is
something to change, and that is the only point the feature writes.

The rules are read once, on the first use, and the answer is kept for the life
of the app, so a change made to the file is what the next start uses rather
than what the next run uses, and a change needs a restart.

What the rules decide when a run is made:

- A piece length not above the tracker's maximum, asked for as 2^n with the
  exponent the value has, since the shape rule above is what makes a value one
  the tool can be asked for. No rule is no flag, which is the tool's unlimited.
- A piece length large enough that the file the run writes is under the
  maximum file size. A file is the pieces' hashes plus the rest of the info
  dictionary, so for one release the cap on the file says a piece cannot be
  smaller than the release divided by the file — a minimum that belongs to one
  release rather than to the tracker, so it is not stored as a rule, and the app
  finds it by asking the tool for a plan (§The size check).
- A release that cannot meet both is said as what it is: a run that cannot
  make a file the tracker would accept is not a run that makes one anyway
  (§The size check).

The two are maxima, so a smaller piece is always allowed, and nothing here
chooses a length for a release that fits under both.

## The size check

Before a run the app asks the tool what the file would be, with `--plan`: the
tool walks and filters the source exactly as a create does, chooses a piece
length, and prints the plan as one JSON object instead of hashing content and
writing a file (`ai/bundled_native_tools.md` §Arguments). Nothing is written and
the output folder is not created, so a plan is not an output and has no progress
to show: it is an answer about the source, and the size is known before a run
that reads every byte.

```
mkbrr create <release.source> --private=<the flag the release has> --plan
```

The arguments are the same as a run's, with `--plan` and no `--output`, because
the first plan has to be the one a run would be built from: the piece length the
tool would choose for these files, capped at the tracker's maximum. What the
plan answers with for `tracker_size_limit` is 0, because the app passes no
tracker URL and the tool has no tracker rule to apply, so the only limits the
app knows are the ones in `tracker_config.dart`, and the comparison is the
app's.

An answer the tracker's maximum file size refuses is not an answer a run can be
built on, so the piece length is raised one exponent at a time through the range
`lib/service/torrent/piece_length.dart` states, and the search stops at the
first answer it accepts. The predicted size falls as the piece length rises — a
file is the pieces' hashes plus the rest of the info dictionary, so a bigger
piece means fewer pieces — so the first answer accepted is the smallest piece
length the app can be asked for, and the range is walked upward from the
exponent the tool chose. Its ends are:

- the upper one is the tracker's maximum when it has one, otherwise the largest
  exponent the tool can be asked for at all, 27;
- the lower one is the exponent above the tool's own choice, and never below the
  first exponent the tool accepts as an explicit value, 16, because its automatic
  choice can be below that range and a value it refused there cannot be
  asked for.

The acceptance rule and the range are pure functions over the answer and the
rules, as `tracker_config.dart` is over the decoded file, so they are testable
without running the tool (`test/piece_length_test.dart`). The range is the order
to ask in, not a list of sizes: a search cannot know a size without asking the
tool, because the rest of the info dictionary is the file names.

Nothing is chosen for a release that fits, as §The rules a tracker has states,
so a run for one states only the maximum, as it did before the check existed.

The check is asked for at the two points a source is chosen: when the user picks
one through the picker, and when a release is opened with a source already
recorded. Typing in the source row does not call the tool, because a path typed
one keystroke at a time is not something to walk once per character, so the pick
is the editor's own notice for the check, separate from the row's rebuild (rule
3).

Which types the check runs for is the release type's rule —
`FieldList.checksTorrentSize` in `lib/feature/release/release_fields.dart`, a
marker of the same shape the placeholder wordings are read from through
`sourceKind`, so the section does not decide it on its own — true for the four
types whose sections are stacked and false for the image folder. For a type it
does not run for, nothing about size is asked for or said, and its run is built
from the tracker's maximum alone.

What an answer is, and what it gates, is in §The section. For a type the check
runs for, a run is asked for only when the check has answered with an accepted
piece length: the refusal is the reason no run can make a file the tracker would
accept, and an answer that gives no piece length says nothing the app can act
on, so the app does not guess a length it cannot know. A run asked for the piece
length the search found states it as a value; one built from the tool's own
choice states the maximum, as above.

## Progress

The run takes time, so the section shows the progress as it arrives. The tool
reports a percentage in segments separated by carriage returns, with ANSI colour
codes even when its output is not a terminal, so the reader takes one segment at
a time and reads the fields in it; a segment with no percentage is not progress.
The reading is the wrapper's, because it is the tool's format; `ToolRunner` is
given an optional `onOutput` callback and does not interpret what it passes on.

A segment is the redrawn line: the description, the percentage, the bar, and the
elapsed and remaining pair. The rate is in a bracket before the percentage and
only appears once the tool has a measurement; the time left is the second half
of the first bracket with a colon after the percentage. A colour code is an
opening bracket that nothing closes, so a field cannot be read across one. A
segment that is only the spaces the tool writes to clear the line has neither,
and the last line has no pair at all.

The tool hashes pieces from every file at once, so it never names a current
file: the only names it prints are the list of files before the first segment.
There is nothing to show there.

A run that finishes in a few milliseconds reports only the final 100, so the bar
cannot assume the numbers arrive in steps.

The bar is drawn only once a run has started: before a run there is nothing to
show. The numbers are the shared runs state's while the run is going, so the row
is the same as the panel's block for it and is still there when the tab is
switched away and back (`ai/progress_runs.md` §4). What the last report said is
kept as widget state for after the run, because the app records nothing for a
run's progress and the row stays after the run, as this section has always done.
The outcome is widget state for the same reason: the app records nothing for the
torrent file, and the section is the only place the run's outcome exists.

## The section

Its title row has no action. The **Create** button is the last thing in the
section, below the lines it draws, so the answer about the size is what the user
reads before the action that is gated on it. The whole section is capped at 1000
px when it is full width. The button is disabled while a call is going, and
while the size check has answered with something a run cannot be built from: the
tool cannot run twice at the same time, and a run that cannot make a file the
tracker would accept is not a run that makes one anyway (§The rules a tracker
has, §The size check).

With no source picked there is nothing to hash, so the title row is drawn with
nothing on the right — the same row as one with an action — and the section says
what has to happen first instead: "Pick a file first" or "Pick a folder first".
Which of the two is the release type's rule (`FieldList.sourceKind` in
`lib/feature/release/release_fields.dart`), not something the section can know
on its own. What a file that is already there says is still shown, because
picking a source would not change it, so the placeholder is only what the
section says when it has nothing else to say.

The source is not state this section holds, and typing in the source row does
not rebuild the editor, so the section registers its rebuild with the editor —
the widget that owns that row — and the editor calls it when the row is written
to. A plain callback, not a listener (rule 3). The pick is a separate notice for
the same reason: the size check is asked for at a pick, not at every keystroke,
so the two are two callbacks.

The check's answer is widget state, as the run's outcome is, because the app
records nothing for a plan either. It is keyed by the path it was computed for,
so an answer is not shown for a different source until the tool has walked that
one: an answer is the answer for the files the tool walked. A check has no bar,
because `--plan` reports no progress; the line is the whole answer.

Both of this feature's runs write a file: a create makes one, a flag change
rewrites one that is already there. So a run ends by telling the editor what it
wrote, as an upload run ends by telling it what it wrote to `images.json`. The
Upload draft section gates its publish action on the file being there, and that
gate is read while it builds, so a file made here is not something it can see
without building again (rule 3). A run that wrote nothing says nothing, because
the notice is about what a run wrote.

Below the title row is the Private flag row, drawn only when the flag applies to
something (§The Private flag), then the bar and the percentage, then the rate
and the time left as two labelled lines, then what the run ended with — the path
written, or the reason it did not. A line is drawn only when the tool reported
that field. Then the size check's line for the source it was computed for (§The
size check): the estimate — the size the file would be and the piece length it
was predicted at — when the answer fits, and the reason Create is disabled when
no piece length the rules allow gives a file the tracker would accept. The
numbers are the human form, as a size is shown elsewhere
(`lib/feature/release/file_size.dart`), and a piece length is 2^n, the form the
tool takes it in. The refusal is drawn in the error colour, because it is the
reason the button is disabled; a plan the tool could not answer is the plain
line a run's failure is, because it is not a rule the app applied but a size the
app does not know. Then the **Create** button, as the last thing in the section,
below the lines, so the answer about the size is what is read before the action
that is gated on it. The outcome is said in the section rather than in a
snackbar, because the section is already the thing that shows the run. A config
problem is the exception: no call happened, so there is no bar a line could
belong to, and what is wrong is a change the user has to make to a file, which
is what a popup is for — the same popup whether the rules were needed by the
check or by a run, since both build their arguments from them, and it is what
the check shows when the section opens. Nothing in the section keeps them after
the popup is closed. The popup is capped at `popupMaxWidth`, as the rule
`ai/doc.md` §2 states: a dialog given no constraints of its own is limited only
by the screen, and the list of values one case names is longer than the cap, so
it is shown as lines.

A release opened again can already have the file. The app records nothing for
it, so the file on disk is the only thing that says a run happened, and the
section says what it finds before any run. It is the file the app would write,
not any `.torrent` in the folder: one left under an older release name is not
the one this release would write, and a run would write over it. The check is
synchronous, because the widget asks while it builds, the same way the poster
box asks for its file.

The name is one rule, in `lib/service/torrent/torrent_path.dart`, because two
features need it: this one writes the file, and the Upload draft feature sends
it (`ai/pornolab_upload.md` §7). After a post the release holds both — the file
this feature wrote under the release name, and the tracker's copy named by the
topic id, which is what the site says the account must seed — because nothing in
the app deletes a file. The path the section shows is still the first, because
that is the name this feature writes and the one a run would write over.

Next to the path the section shows a link whose text is the release directory
itself — a path is data, not a string, so it needs no key of its own — and which
opens that folder in the file manager the OS uses. Flutter cannot do this on its
own, so this is the app's use of `url_launcher` for a path, behind `PathOpener`
(`lib/service/launcher/path_opener.dart`) as a provider entry with a typed
result; a failure is shown as a message rather than swallowed. It also opens a
file with the handler the OS registers for its type, which is what the editor's
heading does for the file a post wrote (`ai/pornolab_upload.md` §11). The link
is drawn only when the section has a path to be next to.

The section has no dirty flag and is not part of Ctrl+S: it does not edit a
field. The Private flag row is not a field either, but it is part of the record,
so it does mark the tab dirty (§The Private flag).

## The Private flag

The flag is the value stored as `torrentPrivate` in `release.json`
(`ai/release_structure.md` §3), and its row is the first thing under the section
title, because the flag is what the section's run is asked for. The default is
private, because that is the flag every manifest the app has written carries.

The row is drawn only when there is something the flag applies to (rule 14): a
source a run would hash, or a file whose flag it is. With neither there is no run
the value could be asked for and no file it describes, so the row is not drawn at
all — the section says what has to happen first instead. A file that is already
there is such a thing on its own, so the row is drawn for it even when no source
has been picked, because the flag describes it whatever else the section can do.
Not drawing the row is not changing the value: what the record holds stays as it
is, and the row shows it again when it is drawn.

The file is the thing the flag describes, so when one is on disk the row shows
what the file states rather than what the record says; the record is what a run
would write, so it is what the row shows when there is no file. The flag is read
from the file's bencode — the top-level dictionary and its `info` entry, the
only two places it can be — by a pure function over the bytes
(`lib/service/torrent/torrent_file.dart`), so the rule is testable without a
file. It is a read, not a change: opening a release writes nothing. A file that
cannot be read as a bencoded torrent is reported as such rather than guessed at,
and a row cannot show a flag it has not read, so it is inactive in that case. A
file whose `info` dictionary has no `private` key is not private: that is what
the format means by the flag being absent.

Changing the flag while a file is there is a run, not a value, so the section
asks first with a popup naming the value it would change. The row shows what the
user picked while the popup is open, and goes back to what the file states when
the change is not made; a dismissed popup is not an agreement, the same rule as
the close popup. On agreement the app runs the tool on the file it already has:

```
mkbrr modify <release_dir>/<release_name>.torrent --private=<new flag> --output <release_name> --output-dir <release_dir>
```

`--output` is a name without an extension, so `--output-dir` is needed for the
file to be written where the release is (`ai/bundled_native_tools.md`). The
result is typed like the create one, and the reason a failed change gives is the
line the tool printed, because a modify that cannot process the file still exits
0. A successful change has nothing to say for itself: the row showing the new
flag is the answer. The flag is part of `release.json`, so the write is the
editor's, as the Message section does with the two flags it owns, but which of
its two paths is the right one is which case the section is in. With no file the
value is only what a run would be asked for, so it is a change like a field and
the tab becomes dirty. With a file the run has already changed the thing the flag
describes, so the record has to agree with it at once: the value is written there
and then, and the tab does not become dirty, because there is nothing left to
save. A manifest that could not be written is not reported, the same rule as the
stamp: the file is the thing the flag describes, and the next write puts the
record right.

The row is inactive while a run is going, because the tool cannot be run twice
on the same file at the same time. Changing the flag changes the info dictionary,
so the info hash changes with it — the file is a different torrent to the
trackers, which is what a user changing the flag on an existing file expects.

## Results

The wrapper returns typed results and the widget maps them to localized text
(rule 13):

* * ran and wrote the file — the path * a flag change that worked — nothing,
  because the row showing the new flag is the answer * a flag change the tool
  could not make — the reason it printed, which is the only thing a modify
  failure says, because the exit code is 0 * not in the bundle — the
  installation is incomplete * exited with a non-zero code — the code, including
  the case where the source no longer exists * timed out — the call ran past the
  60 minute window the app gives a create call * a plan that printed nothing
  that can be read as one — the size is not known. The tool writes a plan as one
  JSON object, so no object, or one without the two fields the app reads, is
  this case; the exit code is 0 for it, so the exit code is not what says
  whether a plan answered

The controller's results are typed the same way, and the cases are shared by a
check and a run, because the same rule applies to both: the config gate comes
first — a call whose arguments cannot be built from rules that cannot be read is
not started — then the tool's answer, then for a check the accepted piece length
and the refusal (`lib/feature/torrent/torrent_controller.dart`). The words for
each are the section's, as the words for every result are (rule 13).

The tool is on the System Check page as the fifth row, checked with the
`version` subcommand (`ai/bundled_native_tools.md`).

