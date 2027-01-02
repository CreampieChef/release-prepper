# Picking photos from a pack

**Implemented.** The rule is `lib/service/photosets/photoset_picker.dart`; the writing is the
photosets controller, and the showing is the three parts §7 describes: the scan action at the end of
the Source folder section, the list of sets for the pack, and the section showing the picked photos.
The preview thumbnails the run writes for both photoset types are §8. `ai/photoset_pack.md` §6 is
the seam this fills, and the places in `ai/doc.md` that describe the feature — §2, the inventory
entries in §3, the runtime flow in §5, and the key list in §6 — were updated in the same change, as
the project rule requires.

## 1. How many

The number is the user's: the popup asks for it and the rule runs with what it was asked for. What
the rule holds is the value the popup's slider opens at, which is also the slider's minimum, so the
user can only raise it — and only as far as the smaller of 100 and what the pack has, because a row
cannot offer more than the pack has.

```
opens at = clamp(ceil(5% × total), 5, 50)
can be raised to = min(100, total)
```

- Below 100 photos the percentage is under 5, so the minimum shows: 5.
- Between 100 and 1000 the percentage shows.
- At 1000 or more the percentage reaches 50, so the cap shows.

The rule was described as three tiers, and they are the same curve at every point: at 100 the
percentage is 5, at 1000 it is 50. The curve is what the code should hold, because three branches
that agree everywhere are one rule written twice.

At the run the count is taken as far as the pack has, because the rule never promises more photos
than exist: a pack of 3 photos picks 3. That is where `min(total, …)` belongs — not on the curve,
because the curve is the number the row shows, and the row shows a number a user can be asked for.
The two are `PhotosetPicker.initialCount` and the clamping in `pick`.

The same two bounds say what happens at or below the minimum: there is nothing to choose, because the
value the row would open at is the whole of what exists, so the bounds are the same number and there
is no range to move in. The row is not drawn for a pack of 5 or fewer, and the run copies everything,
which is what the clamping already does. This is not a rule of its own — it is what the two bounds
give at 5 — so the code draws the row only when they differ, and the tests show the absence as that
case rather than as a fixed size.

The old floor — every set with photos gets at least one, so a pack of 20 sets picked at least 20
even though 5% of its photos is 5 — is gone. It only changed anything when a set's share was below
one photo, and when it did the total was no longer the number asked for. When the number is the
user's, the run copies exactly that number, so a set whose share is below one photo gets none: that
is what §2 describes as the skipping of the smaller galleries, and what a small set is shown as in
the post.

## 2. Which photos: the two strategies

The popup offers two, and the rule runs with the one it was answered with. Both are the same
arithmetic with the count the user chose; they differ only in what the count is divided across.

Strategy one divides the count across the sets in proportion to their size, by largest remainder:

1. Each set's share is `count × its size / total`. Its count is the floor of that share.
2. A set can never give more than it has, so a count is capped at the set's size — which the
   arithmetic already does, because the count is never above the total.
3. The picks left over — from rounding, and from sets that could not give what their share asked
   for — go to the sets that can still take more, in order of the largest fractional part of their
   share, until the total is the count.
4. A tie is broken by the order the source gives, so the same input gives the same output.

There is no floor per set, so a set whose share is below one photo gets none. That is the skipping
of the smaller galleries: not a step of its own, but what the division already does when the count
is smaller than the number of sets. The result is exactly the number the user asked for, which is
what the floor used to break.

Strategy two treats the whole pack as one set: the count is placed evenly across the whole array of
the photos, in the order the source gives the sets and, within a set, the order it gives the
photos. The positions come from the same formula as §3, applied to the whole array instead of to one
set; the result is still reported per set, in the order the source gives them, because the records
are written per set (`ai/photoset_pack.md` §4).

A set with no photos contributes nothing and is reported, as the scan reports what it cannot take.

Example, the pack it was described with — 5 sets, 1200 photos, sizes 300, 250, 200, 250, 200, and
the count 50 asked for:

- Shares: 12.5, 10.42, 8.33, 10.42, 8.33. Floors: 12, 10, 8, 10, 8 = 48.
- The two remaining picks go to the largest fractional parts: the 300 set and the first 250 set.
- Result: 13, 11, 8, 10, 8 = 50.

The same pack with 60 sets of 20 photos each is the case where sets are skipped: every share is
0.83, so the floors are all 0 and the 50 go to the largest fractional parts in the order the source
gives the sets — the first 50 sets get one photo each and the last 10 get none. The total is 50,
not 60, and that is the difference the floor used to make.

Two sets of 10 photos with the count 5 asked for, as strategy two: the positions of the whole array
of 20 are 2, 6, 10, 14, 18, so the first set gives photos 2 and 6 and the second gives 0, 4 and 8 —
2 and 3, which is not what strategy one gives for the same pack (3 and 2).

## 3. Which photos inside a group

Within the group a count is divided over, the picked photos are evenly spaced across it, so the group
is sampled from end to end rather than taken from its start. Each pick is at the centre of its own
interval: for a group of m photos giving k picks, the pick positions are

```
floor((i + 0.5) × m / k)   for i = 0 … k−1
```

which is evenly spaced, stays inside the group for every k, and starts at the middle of the first
interval rather than at the first photo. For k = 1 it is the middle photo of the group, which is what
the rule asks for when a set appears in the post with a single photo. The integer form the code uses
is the same value, `(2i + 1) × m ÷ 2k` with integer division, because `round` gives positions past
the end when a group gives every photo it has.

The two things the rule was given as — evenly spaced, and around the middle — agree on this
definition: the interval centres cover the group from end to end, and the middle is where a group that
contributes one photo is sampled from.

The same formula serves both strategies of §2, because strategy two is strategy one applied to the
whole array instead of to one set: under strategy one the group is a set, under strategy two it is the
pack, so the positions are read as positions in the whole array and then taken back per set. That is
the only place the two differ, and it is why the formula is written once.

The picked photos keep the order the source gives them. The picking chooses which photos, not what
order they are written in, so the records stay in the order the scan wrote them
(`ai/photoset_pack.md` §4).

## 4. What the rule reads, and the extremes it keeps

Counts. The resolutions are fields the scan fills and the post shows, and they do not decide which
photos are picked — except when the popup asks for the extremes, which is the one case where the rule
does read them. So the picker needs the scan to have run, for the counts, and the dimensions only for
what the checkbox asks for.

When the extremes are asked for, the rule keeps the smallest and the largest photo by pixel area
among the picks, on the same comparison the scan uses for the fields it writes — including the tie
that decides which of two equal photos the comparison prefers (`ai/photoset_pack.md` §3) — so the
rule agrees with what the post says. An extreme that is not among the picks replaces the pick
nearest to it, so the run copies exactly the count the user asked for: the guarantee is kept
without adding a photo, because the count is the number the user chose.

Three things make this deterministic, and they are what the tests check rather than rely on:

- An extreme put in this way is never put out again for the other one. Without that, a count of two
  would put the first extreme back out to make room for the second, and the guarantee would be kept
  for one extreme only. A count below three is the case the guarantee cannot keep at all, because two
  extremes need two picks; the popup's minimum is above three, so this is the guard, not the path.
- A photo whose header could not be read has no area, so it cannot be an extreme, and a pack with
  nothing measurable has nothing to guarantee.
- Of the picks that can be replaced, the first one at the nearest distance in the order the source
gives is the one replaced. Of the photos the comparison treats as equal — the same size and the
same shape — the first one the source gives is the extreme, and the comparison prefers the
landscape when the same size is present in both orientations, so the photo the rule keeps is the
photo the field names. So the same input gives the same output.

The numbers — 5, 5%, 50, and the 100 the slider goes up to — are a posting convention for the
tracker, not a property of the pack. Whether they are constants in the code or values the tracker
config holds is the same decision `ai/photoset_pack.md` §7 already names as open. The rule itself does
not change either way, so the rule is written here as data: numbers, a distribution method, and the
extremes.

## 5. Where it lives

`lib/service/photosets/photoset_picker.dart`: a pure function that takes the scanned sets and the
options the popup answered with — the count, the strategy, the extremes — and returns the picks. No
UI, no `BuildContext` (rule 13), no writing — the controller copies what the rule chose and records
it, and the widget shows it. The popup owns the values as widget state, as the other sections own
their sliders, and hands them over as `PickOptions`; that is the whole interface between the two, and
it is why the rule can be called with what a test would answer rather than with what a widget shows.

The seam `ai/photoset_pack.md` §6 defines is unchanged: the selector takes the items and a rule and
returns the photos it picks; this document is the rule.

The rule is tested on its own, because its interesting cases are arithmetic rather than visual: the
curve at a pack below 100, at exactly 100 and exactly 1000, and a pack smaller than the number the
row asks for; a set smaller than its share and a pack with more sets than the count; the largest
remainder and the ties it breaks; the whole pack as one set; an extreme replacing its nearest pick,
an extreme that is already among the picks, a photo whose header cannot be read, and a count that
cannot hold both extremes; a set with no photos; and that the same input gives the same output twice.
What the popup shows is tested as a widget, separately, because that is a drawing rather than
arithmetic.

The numbers are constants on the class. If the tracker config decision goes the other way they become
values the config holds; the rule itself does not change either way.

## 6. Left open

- Whether the app copies the picked photos into the release or uploads them from the source.
  `ai/release_structure.md` §4 says copy, and the code copies. The cost is disk space and a source
  that may be gone later. This is `ai/photoset_pack.md` §9 and is not decided here.
- Whether the numbers are constants or tracker config (§4).

What re-running the picker does is no longer open: with the same answer the rule is deterministic, so
a re-pick with the same values recomputes the same picks and replaces the records it writes. It only
differs when the scan changed or the popup was answered differently — and the popup does not remember
the last answer, so a re-pick starts from the rule's values again (§7).

## 7. The section

The Photoset feature is the extended section, not a new section. Pick opens a popup, and the popup's
values are the popup's own widget state, as the other sections hold their slider values: the extremes
checkbox, the choice of strategy, and the slider for the count. The three are what the rule is called
with, and the rule is called with what the popup answered with — the feature does not show what the
rule decided on its own, because the rule no longer decides the number by itself.

Only a pack has the choice of strategy. For the type with one set the whole pack is that set, so the
two answers are the same and there is nothing to choose, so the strings for the choice are null for
that type and the popup draws no row for it (`ai/single_photoset.md` §6). The popup is one
implementation for both types, and what a type does not have is what is not drawn: null in the strings
resolved per type, as the words for a scan row counting items are. The answer for
that type carries the strategy the popup opens with, which is what both answers give for one set.

The values open at the rule's, on every open rather than remembered from the last popup: the count the
curve gives for the total the scan read (§1), the division per set, and the extremes kept. The count
can only be raised, because its minimum is the value the row opens at, and only as far as the smaller
of 100 and what the pack has (§1). At or below the minimum the two are the same number, so there is
nothing to move and the row for the count is not drawn: the answer carries the value the popup opened
at, and the run takes what exists. The run
happens on the popup's answer, and a popup dismissed without one — Cancel, or any other dismissal —
runs nothing, the same rule as the close popup (`ai/doc.md` §2). A widget test that is not about the
popup answers it with the extremes off, because the fixtures those tests build carry no dimensions and
the extremes are the only part of the rule that reads them (§4).

For a photoset the feature is three parts, and the same code serves both types: the action that asks
for a scan, the list of sets, and the section showing the picked photos. The scan action is drawn at
the end of the Source folder section, below the values the run writes, because a run belongs with
the values it counted, and the folder it reads is the path row the form has for every type
(`ai/doc.md` §2). The list is a section of its own and is placed only for the pack: one set is
nothing to list, so the words a list would need are null for the other type and nothing is placed or
drawn for what is null. The section showing the pictures is placed like the other sections, below
the form at the width the page gives, in the order the page lists its sections, and the list comes
before it because that is the order the rail lists them.
The state the three parts read — the controller, the generation the pictures are keyed with, the
records the run in progress has written, and the scan a pick needs — is the object the editor builds
and gives to all three (`AGENTS.md` §5). It is observable, because two of the three show what one
run does: the button that starts a scan is in one section and the pictures the same run wrote are in
another, so the state cannot be one widget's own. Rule 3 is not broken: the controller still owns no
`Listenable` and still reports through a plain callback, and the state does no work of its own. What
each run has reached is not part of it either: that is the shared runs state's, which the rows and
the panel read (`ai/progress_runs.md` §4), so a row is the same as the panel's block for the same
run and is still there when the tab is switched away and back. The values a run counted and the count a pick wrote go through the editor's
single write path at the end of the run, through the callbacks the editor gave the state when it
built it, rather than through the widget that shows the run (`ai/doc.md` §6). What a run could not
read is mapped to words by the widget that asked for the run,
because a state object cannot name a message (rule 13).
The section showing the pictures titles itself with the shared word the app uses for a release's
pictures, which is the same for both types; the list titles itself with the words naming a list of
sets, which only the pack has. The rail lists the same words for the same sections, so a type's
navigation and its sections
cannot disagree (`ai/doc.md` §2).
- Scan is the action at the end of the Source folder section, below the rows it writes, as the
Screenshots section asks for its run below the values it controls (`ai/doc.md` §2). Pick is the
first row below the title of the section showing the pictures, at the width a title-row action is
drawn at and at the left of its row, because that is the shape this section's layout gives its
button (`ai/doc.md` §2); it is not the title row's action, which is where a section's action is
drawn otherwise. Pick is disabled until a scan has run, because what the popup opens with is what
the scan read: the slider's value is the number the curve gives for the total, and a feature that
has not scanned has no total. The feature keeps no values of its own; it asks the rule what the
popup should open with, the way it asks the rule for the rest.
- Pick asks the popup, and the run happens on its answer. There is no preview of the rule before the
files are written: the feature shows what is on disk, as the Screenshots section does. The popup is
the asking rather than a preview — it decides the number, the method, and the extremes, and the run
  is the rule applied to what it decided, in one step.

- While a run is going its row is drawn below the button that asked for it: the bar and the count
next to it, with the shared `ProgressRow` (`lib/feature/progress_row.dart`), the same shape as the
bar the Upload section draws for each hoster (`ai/upload_images.md`), and the same numbers the panel
draws for the same run (`ai/progress_runs.md` §4). So the scan's row is at the
end of the Source folder section, and the pick's row is below the Pick button, which is the row
under that section's title. The row is drawn only while a run is going, as the Torrent
section's progress is (`ai/torrents.md`): before a run there is nothing to show, and after one
nothing is drawn, because the pictures a pick wrote are what the feature shows. The words around
the two numbers name what the run counts, so they are resolved per type and the row is given what
they say (`ai/doc.md` §6). The Video pack section draws the same row for its scan, below its title
row and above its sliders (`ai/video_pack.md` §5).
- Both counts are known before the run has done anything, because both are what the run can know
first: the scan decides which entries are items before it reads any of them, and the pick is the
rule's arithmetic before it copies a file. So a row has a measure from its first report. The scan
counts items, which is what a type's item is: for the type whose item is the folder the user picked
the item count is one, so a row counting items says nothing, its words for a scan row are null, and
  nothing is drawn for that type (`ai/image_folder_upload.md` §5).

- What a run shows while it is going is what it has done so far, not what it will do. While a scan
reads the folder, the widget that asked for the run draws its progress row, and the list section
draws the lines naming the sets the scan has read; a scan is a read, and what it finds is not shown
anywhere else. The items are replaced at
the report that only gives the total — the point the scan has decided what the source contains — so
a scan that cannot read the folder replaces nothing. A pick shows the photos in its grid as it
copies them, and the count the run answers with is what it wrote, so a photo it could not copy is
not in it, which is the rule the Upload section's bars follow. The run records what it wrote as it
goes — the cache is emptied for the path it wrote and the generation the pictures are keyed with
moves — so a tile appears when its file is written rather than after the run (`AGENTS.md` §5). The
notice the state gives the editor is for the end of a run, and only for a run that wrote something,
because the notice is the one the sections that read `images.json` register with the editor: a run
that records photos changes the counts the Upload section shows, and its placeholder is gated on a
photo being there, so without the notice a run that completes the pair it waits for leaves that
section saying what has to happen first (`ai/upload_images.md`).
- The picked photos are one grid, not one column per set. For both types the grid is split by kind
instead of being one set of columns: the portraits are drawn in columns of the portrait width and
the landscapes in columns of the landscape width, and the two never share a column. Within each kind
the order is the order the source gives the sets and, within a set, the order it gives the photos,
so the order across the whole grid is not the order the source gives — that is what grouping by kind
means. Nothing groups them by set, so each tile says which set its photo is from as well as its file
name. The line naming the set is drawn only where the grid mixes sets, which is what a pack's grid
does; a grid with one set — a single photoset's — labels its tiles with the file name alone, because
there is no other set to tell its photos from. The message still groups them by set
(`ai/photoset_pack.md` §7), because that is a list rather than a
  grid.

- The rows the feature used to draw are form rows, and they are the Source folder section's now, as
they are for every type whose source is a folder: the path the user picked, the counts the scan
took from the folder, and the count the pick wrote (`ai/doc.md` §2). The section showing the
pictures draws no form rows; what it draws is its title row, the row its run reports on, and the
grid. The list is a section of its own, and it takes the width the page gives, as the section
showing the pictures does; what this feature caps is the Source folder section's counts and the
scan action row drawn inside that capped block (`ai/doc.md` §2).

- The count of what a pick wrote is a field value, so the feature does not write it: the state hands
it to the editor's single write path at the end of the run, as the scan's counts are handed there,
for the same reason — the count is what the whole run did, not what it has done so far. It is the
count of the run rather than of one set, because the field is the release's total of what was
picked; for the type whose item is the folder the two are the same number. It is what the run wrote,
so a run that copied nothing answers 0: a run replaces the photo records it wrote, so the count
after it is the count that run wrote. The name is in both types' field lists, next to the count the
scan took, because the value is the same for either (`ai/photoset_pack.md` §3,
`ai/single_photoset.md` §3), and it is an app-filled field like those: the row shows what is on
disk, so it shows nothing until a run has written it. The count of what the scan read for one set is
recorded for each item, because that is what the model writes and what a per-item field is
(`ai/photoset_pack.md` §3); for the pack it is also what the right column of a line of the list
says, against the photos the run picked for that set, and for the single photoset it is shown
nowhere, because that type draws no list.

  The list the post shows is a different thing, and it is built in code, because the renderer has no
  iteration: it names the count the scan took with no picked half against it (`ai/photoset_pack.md`
  §7). It draws the sets in the order this list draws them in, and names each set the same way, by
  the rule above.
- The section showing the pictures titles itself with the shared word the app uses for a release's
pictures, the same word for both types, and the list titles itself with the words naming a list of
sets, which are null for the type with no list and so are not drawn. Both words are the same as the
rail rows that name those sections, so the two cannot disagree (`ai/doc.md` §2). The word for
several sets is still the label of the count field the Source folder section draws, because a count
of sets is a field; for a single photoset the count of one item is the item rather than a field, so
its word is a field label only (`ai/single_photoset.md` §3, §4). Nothing names a set above its
photos: the tile says which set its photo
  is from where the grid mixes sets, and a grid with one set has nothing to tell apart.

- A stacked form titles only its first column, the one with the fields the user writes, because the
  sections below it title themselves, and the two sections the photoset feature has are two of those
  (`ai/doc.md` §2, `ai/design_system.md` §3).
- The grid is the same for both types, at the three numbers `photoset_group.dart` gives it: as many
columns of `photosetColumnWidth` as fit in the space the section is placed in, and what those
columns cannot use is shared out rather than left as a strip at the right, so a column is that width
or a little more — except where the cap below bounds it. A landscape takes the number of those
columns that makes it `photosetLandscapeWidth` wide, worked out by `photoSpanCount`, because a grid
can only be a whole number of columns wide. The columns have no gap of their own, because a spanned
column must be exactly as many of them as the two numbers say: the space between two tiles is the
padding inside them.
  fitting is in `lib/service/images/masonry.dart` with the rest of the placement.

- The grid splits the columns by kind, for both types, and the counts decide the split.
  A kind with no photos has no columns; a kind with photos has at least one column — for a landscape
  that is one of its own, so the span — and never more than its photos need, which is one column per
  photo. What the two minimums do not take is shared in proportion to the counts, and a kind already
  at what its photos need gives its share to the other, so a few photos of one kind do not make
  columns for the other kind that nothing fills. A landscape can only be drawn across a whole span,
  so the columns a landscape zone gets are whole spans: the column rounding leaves over is one that
  kind cannot place a photo in, so it goes to the other, as a share it cannot take does, and when
  neither can take it the column is not counted at all, so the width is shared out among the
  columns that are rather than left as a strip at the right. Without this the assignment can never
  reach such a column, because a span only starts where both of its columns are free and a tie goes
  to the lower index, so a zone given an odd number puts every photo in its first pair and the last
  column is empty for the whole height of the grid. A zone capped at its photos cannot always use
  the space it is given, so this is the one place the share is bounded: `photosetColumnMaxWidth` is
  the widest a column is drawn at, twice the portrait width, and the width past it is left at the
  right rather than a column being made wider. It bounds the share for both types, because both are
  split, and a zone capped at its photos cannot always use the whole space. The two counts are a pure
  function, `photoZoneColumnCounts`, for the same reason the assignment is one.

- The two zones are drawn side by side, portraits first, each starting at the top of the grid,
  and each kind is packed inside its own columns. When the space cannot hold one column of both
  kinds — that is the least either can be given — or when only one kind of photo is present, the grid
  is not split at all and every photo is laid out as one grid with spans, as it was before. That is the
  case either type can be in.

- The section showing the pictures keeps the width the page gives it, because the grid it draws is
fitted from the space it is placed in, and nothing is capped here: the section is not a column of
the form. The list of sets is drawn at the width the page gives too, as the section showing the
pictures is: a list has no grid to fit, so nothing here needs the shared cap, which the Upload and
Torrent sections use, and the grid is fitted inside the width the pictures section is drawn at, as
it is for the other sections that show images (`ai/video_pack.md` §5, `ai/doc.md` §2). The scan
action is capped with the values the run writes, because it is the last row of that section rather
than a section of its own.

- A photo clearly wider than it is tall spans the number of columns the two widths give, because a
  landscape at one column width reads as a small tile rather than as a landscape. The line is a
  ratio of 1.2, which is 6:5, so the common 4:3, 3:2 and 16:9 are above it and a near—square is not:
  a near—square in two columns is only a square twice as wide. A span can only start where both of
  its columns are free, so it starts at the lower of the two and the other column keeps a gap until
  it is level. Filling that gap would mean putting a photo out of the order the source gives, which
  is the rule the section keeps, so the gaps are left: being efficient comes from the number of
  columns and from using the whole space, not from reordering. A span stays inside the columns of
  its own kind, so a tile is never drawn across the boundary between the two zones, and the same
  ratio is what decides which zone a photo is in — `isLandscape()` is the one line the drawing and
  the counts share. A photo whose header could not be read is the square the drawing lays it out as,
  and a square is a portrait.

- A grid needs each photo's ratio before it draws, so the layout reads the header — the same reader
  the scan uses, read synchronously for the same reason `ImagesStore.loadSync` exists: a widget lays
  out while it builds. A photo whose header cannot be read takes a square tile and is reported as
  the scan reports what it cannot take. The ratio is read from the photo, not from the thumbnail
  (§8), so a tile is the same box whether or not a thumbnail exists; the thumbnail keeps the
  proportions, so nothing is cropped either way.

- A tile draws the thumbnail the run wrote for its photo when that file is on disk, and the photo
  itself when it is not (§8). The tile is the photo's: the key it is placed by and the name under
  it are the photo's, because the tile is the record and the thumbnail is only how the record is
  drawn.

- The assignment is a pure function, so it is tested on its own: each photo goes to the columns that
  are highest up when it is placed, ties to the lower index, and the order is the order the source
  gives within a zone. It is asked once for each zone, so a photo is only ever placed in its own
  kind's columns (`ai/picking.md` §7). The heights are in pixels rather than relative, because a
  tile is its image plus the lines under it and those are a fixed height rather than a share of the
  column width, so the same photos can be laid out differently in a window of a different width. The
  assignment counts the lines the drawing reserves — the file name, and the line naming the set
  where the grid draws one — so the two agree on a tile's height.

- Each label line is one line, cut with an ellipsis when the text is longer than the width the
  tile is drawn at. The height the assignment reserves for a tile counts one line for each label, so
  a name that wrapped would make the tile taller than the box the grid sized for it, and the two
  have to agree on the height. It is the shared tile that does this, because the three sections that
  show these files the same way can all reach a narrow column. Only what is painted is cut, not the
  text: a tile whose label is cut still says the whole name to a test that looks for it.

- Pick is the row below the title of the section showing the pictures, at the shared action width
and at the left of its row, because the layout puts this section's button under its label; a title
row is otherwise the row a section titles itself with, and its action is the action of the whole
section rather than of a row inside it. Scan is not drawn in a title row either: it is the action at
the end of the Source folder section, for the reason above. The list is a section of its own for the
nothing is placed for the single photoset, because one set is nothing to list: the words a list
would need are null for that type, and nothing is drawn for what its words are null
(`ai/single_photoset.md` §4).

- The list is a section of its own for the pack: the title it gives itself, the row naming its two
columns, and one line per set the scan read. A header for a list is not drawn above an empty one, so
what the section says when it has read nothing takes its place rather than sitting under the header,
and a list with nothing to name does not title itself either. The row naming the columns is drawn
only for the type that has a list, and nothing is put between it and the first line: the line's own
inset is the space, as a table's header row is followed by its rows, and the row carries that inset
so each header sits where its column's values sit. A line names a set by the name the display rule
gives its path and says the photos the run picked for that set against the count the scan recorded
for it; the key it is drawn with is the item's path, not the name, because two items whose display
names collide are still two sets (`ai/photoset_pack.md` §4). A set appears as the scan reads it
rather than when the run ends, because the list is read again for each report the run makes
(`ai/photoset_pack.md` §4).

- The lines of the list are tinted on alternate positions, so it reads as bands of text as the two
  tables do (`ai/video_pack.md` §5), with the inset that makes a band read as a band, and the parity
  is the position in the order the items are stored rather than anything the drawing decides, so a
  re-scan of the same folder does not change a line's colour. The row naming the columns is not a
  line, so it has no band of its own. Nothing else in the feature is tinted, because nothing else in
  it is a list or a table.

- A set with no photos is reported, as the scan reports what it cannot take, and the rule gives it
  nothing. For the pack it is a line of the list with 0 against 0, because the scan recorded the set
  and the run picked nothing for it; a grid has no column for a set with no photos in it. For the
  single photoset it is shown nowhere, because that type draws no list. A run that reaches no set is
  not a silent failure: the set is reported as what it is, and the count the run hands to the write
  path is 0 — a share below one photo under strategy one, no position inside it under strategy two,
  or a set the scan could not read.
- Re—picking writes the same names, so the feature needs the cache eviction and a key that changes
on each rewrite, as `AGENTS.md` §5 requires. This is the case the poster does not have and the
picked photos do. Eviction alone is not enough: the widget that shows a picture resolves its
provider once, and the key is the file path, so a picture written under the same name is shown as
the one decoded the first time. So the state the three parts are given carries the generation, both
paths a run writes are emptied, and every tile is keyed with that generation, so a picture resolves
against the empty cache; the widgets that show the pictures build again when that state reports what
a run wrote. The generation is the state's counter rather than a widget's, because the drawing
helpers read the same state
  and more than one widget shows what a run reports.

- The picked photos are `kind: photo` records with `item` set to the set's path, so the Upload
  section's progress bars count them unchanged.

## 8. Preview thumbnails

The grid shows what is on disk, so a tile for a large photo decodes the whole file before it is
drawn at the width of a column. For a pack with dozens of high-res photos that is what makes the
grid slow to build. The run therefore writes a small copy of each photo it copies, next to it, and
the tile draws that copy. Nothing here is a new kind of state: the tile still reads what is on disk.
- Both photoset types write them: nothing in the rule branches on the type, so a run for one set
asks the tool for the same copies, with the same names and the same cap. An image folder has no run
of its own, so its tiles take the fallback path, which is what it does today. - The file lives in
the same folder as the photo it is a copy of. Its name is `_rp_thumb_` followed by the photo's own
name with the extension `.jpg`, and the extension is not added to a name that is already a JPEG:
`001.jpg` gives `_rp_thumb_001.jpg` and `001.png` gives `_rp_thumb_001.png.jpg`. Keeping the whole
name is what makes the names unique — two photos in one set cannot reach the same thumbnail. - The
biggest side is capped at 800 px, through `Ffmpeg.resizeImage`, which keeps the proportions. A photo
already within the cap is not written, because the tool would write the same picture again and the
only thing gained would be a process. A photo whose header cannot be read has no dimensions, so the
rule cannot know whether it is within the cap and writes one for it: the rule skips what it can
know, never what it guesses. - The cost is one tool call per photo above the cap — the same kind of
cost the header reader exists to avoid (§4). It is paid once, while the run copies, and what it buys
is a tile that decodes an 800 px file instead of the whole photo every time the section builds. A
run of photos already within the cap pays nothing, which is why the skip is part of the rule rather
than an optimisation left out. - Nothing is recorded in `images.json`. The path is derived from the
photo, as the video thumbnail's is (`ai/doc.md` §2), and that is what makes a thumbnail never
uploaded: the Upload section sends records, and there is no record for a thumbnail. The message, the
counts and the order of the manifest are unchanged. - A thumbnail is written from the file the run
copied into the release, not from the file in the source, because the source may be gone later and
the release folder is what the tile reads. - A missing thumbnail is not an empty tile and not
something the user is told about: the tile draws the photo. A tool that is not installed, or a call
that fails, does not stop the run, because a thumbnail is an optimisation rather than a file the
post uses. The progress row still counts photos, not files written, and a photo whose thumbnail
failed still counts as copied. - A run rewrites a thumbnail under the same name, so `AGENTS.md` §5
applies to it as it does to the photo: the cache is emptied for the thumbnail path too, and the
picture is keyed with the
  generation so it resolves against the empty cache.

The name rule, the cap, the skip, and the derived path are in `PhotosetController`; drawing the
thumbnail is in `photoset_group.dart`. What the tests cover is the name rule, a run that writes and
a run that skips, a run whose tool is not installed, a call that fails, the tile resolving to the
thumbnail when that file is there and to the photo when it is not, and a tile re-resolving a
rewritten thumbnail (`test/photosets_test.dart`).

