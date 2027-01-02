# The runs the state holds, and where they are shown

**Implemented.** The state is `lib/feature/progress/progress_controller.dart`, the
shape of one run is `progress_entry.dart`, the names of the runs are
`run_kind.dart`, the outcomes are `run_result.dart`, and the drawing is
`progress_panel.dart`, which the editor places at the bottom of the navigation rail
(`ai/doc.md` §2).
The rows the sections draw for their own runs are unchanged (`ProgressRow`,
`ai/picking.md` §7, `ai/image_folder_upload.md` §5, `ai/upload_images.md`,
`ai/torrents.md`, `ai/video_pack.md` §5); what changed is where their numbers
come from.

## 1. Why the state is app-level

A run belongs to a release, and its display is not the widget that asked for it:
a tab's page is built only while that tab is the selected one (`ai/doc.md` §5),
so a run that is still going has no widget left that could keep its numbers. The
state the runs report into is therefore in the provider scope, and the panel and
the rows read it. This is the same reason `PhotosetState` and
`RecentReleasesController` are observables (`ai/doc.md` §4): the state is shown in
more than one widget, so a plain callback cannot serve both. It is the fourth
Listenable in the app.

It is keyed by the release directory, not by the tab id, because one release is one
editor tab (`ai/recent_releases.md` §6): the runs of a release are the runs of the
tab that shows it. Keying by the path is also what keeps the state correct when a
tab is closed while its run is still going — the run is a run on a release, and a
tab is only the place it is shown.

An entry exists from the moment its run is recorded as started until the block that
shows it is closed. The end does not take the entry out: it records the outcome,
because how a run ended is what the user is shown — the block stays as the finished
one until the user closes it with the button at its top right. So the state holds
the runs that are going and the ones that ended, and "is this run going" is
answered by the outcome rather than by whether an entry exists. A row for a run that
is not going is not drawn, as every section already states (`ai/picking.md` §7,
`ai/torrents.md`), and the panel is not drawn at all when the release has no runs
(rule 14) — which is now the moment its last block is closed, since a finished run
is one the panel still draws.

## 2. Who reports

The widget that asks for a run records its start, each report, and its end. The
controllers are unchanged: they still report progress through a plain callback
(rule 3), and a controller builds no dependency of its own (rule 4) — it is not
given the state, because that would make every controller depend on it for a
display concern.

Two things follow, and both are what the code does:

- The end is recorded whatever the answer was, and before any `mounted` check,
  because the widget that showed the row may be gone when the run finishes. The
  `mounted` checks stay for the messages, which are shown by that widget.
- A report keeps what an earlier report had, because a tool's segment does not
  always carry all of its fields — mkbrr's rate appears only once it has a
  measurement (`ai/torrents.md`). A row that lost a rate it was shown would say
  less than the run has reported. A report that changes nothing does not notify,
  so a redraw is not caused by a number that did not move.
- A report for an entry that has already finished is the start of the same run
  again, so the outcome of the run that ended does not carry over: the numbers a
  report keeps are fields a segment may not carry, while how a run ended is a fact
  about a run that is over, and a run that began again has no answer yet.

What the end records is the answer the run produced. A run is `completed` when
nothing it was asked for failed, and `failed` when any item of it failed — the
lists each result reports — plus a run that could not be done as a whole. Files a
rule excluded are not items the run failed, because they were never part of it, and
sets with no photos contributed nothing. An Upload run is answered per hoster,
because each part has its own result and its own block. A duration is recorded only
when the widget that asked for the run has one, so a run the app cannot time is
recorded without it and is shown with the words that have no time in them. A call
that is refused before the run began has no outcome to have, so its entry from the
start is what goes rather than a recorded result — a run that never began is not
shown (rule 14).

A run that has parts is one entry per part, because one Upload run is several
hosters running at the same time and each has its own bar (`ai/upload_images.md`).

## 3. The block

The panel draws one block per run of the release the tab it belongs to shows, in
the order the runs started, so a row does not move while a run goes. A run that is
going is drawn as the five rows a run is read by:

1. The name of the work.
2. The rate, with the icon that names what the value is.
3. The time left, with its icon.
4. The numbers the run has reached at the left of its own row, and the percentage
   at its right edge, at a fixed width, so a number changing does not move it —
   the same rule the Screenshots section states for its count (`ai/doc.md` §2).
5. The bar, at the whole width of the block.

Only a row that has a part to draw is drawn: a run that counts nothing has no
counter, a tool that has no measurement yet has no rate, and a run that has
reported nothing draws only its name and an empty bar. A value is drawn inside an
`Expanded`, so a long tool string wraps inside the block rather than overflowing it,
since a block is the rail's width. There is no separator between the parts, because
each has its own row and the icon on it is what names it.

Only the name is centred, because a block is read as one thing rather than as a row
of a form; a section row is not centred because it is a row of a section, and the
percentage is at the right edge of its own row. The icons are the size and the gap
`StatusMark` uses for a mark and the text beside it, because a row of a block is the
same kind of line.

A finished run keeps its block, and the block is then the name with the button that
closes it at the top right, then the line saying how it ended. What the run had
reached is not drawn, because a run that is over is read by its result rather than
by a count that stopped moving. The button is the size the app draws an icon button
at, with the words naming what it closes (rule 11), and pressing it is what takes
the entry out of the state; the panel goes with the last block, because nothing is
drawn when the release has no runs (rule 14).

The line at the left border of a block is the colour of the outcome: the theme's
accent while the run goes, green when it completed, `colorScheme.error` when it
failed. There is no success role in `ColorScheme`, so the green is the one the app
already uses for a result that worked — `Colors.green`, the Settings page's for a
login that came back.

The names are resolved by the panel, as every widget resolves its words (rule 13),
from the kind of the run. A run with no name draws no block, which is the same rule
`photosetStrings` states for the type whose item is one folder: its scan has one
item, so a row counting items says nothing there and its words are null
(`ai/picking.md` §7). The hoster of an Upload run is data, like a tool name, so
the name is the word for the work with the hoster put into it.

The words are one set: `progressCounter` and `progressPercent`, which the panel and
the section rows both use. The per-feature words for a count (`imageFolderCopyProgress`,
`photosetConvertProgress`, `photosetPickProgress`, `videoScanProgress`) stay,
because they name what each run counts and that differs by feature; the panel does
not read them, because it shows the name of the work rather than a count in words.

The line saying how a run ended takes the name the panel resolves for the run as its
placeholder, so the finished block names the work with the same words its name row
does. A duration is a value the app has only when a run states it, so the outcome is
said with four keys: the two without a time and the two with one (`ai/doc.md` §6).

## 4. What the section rows show

Each row keeps the words it had. What changed is that the numbers come from the
shared state, so a section built again while its run is going shows the same
numbers the panel shows for the same run. Two features have a second source, and
both are existing behaviour kept as it was:

- The Upload section shows what each hoster has from the moment the release is
  opened, so a row reads the state read from `images.json` when that hoster has no
  run going (`ai/upload_images.md`).
- The Torrent section's bar is drawn once a run has started and stays after it,
  because nothing is recorded for a run's progress (`ai/torrents.md`). While the
  run is going the row reads the state; what it showed at the last report is what
  it keeps for after the run.

A busy flag that says a run is going reads the state too, for the same reason: the
run belongs to the release, so a section built again while a run it had started is
still going says the same thing. The flags and the rows answer from the outcome
rather than from whether an entry exists, because a run that ended is not one that
is going. `entryFor` answers for a running entry only: a finished run is what the
panel draws, not what a section reads, so a row goes back to what it read before its
run — the count read from `images.json`, or nothing where it had nothing.

## 5. What is not shown

What the panel fixes is the display of a run while it goes, and how it ended after:
both are the state's answer, so they are there when the tab comes back. The results
a run reports — a message, a table row, a count written through the write path — are
not shown when the run finished while its tab was closed, because the widget that
shows them is the one that asked for the run and it is gone. What a finished run
reports is `lib/TODO.MD`.

The generation runs (Screenshots, Video pack Generate) report nothing at all, so
they have nothing to show. Giving them progress reporting is the other item in
`lib/TODO.MD`. Until then they are not in `RunKind`, because a kind with nothing
to report would be a name for a run the state can never hold.
