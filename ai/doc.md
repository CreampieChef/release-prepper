# Release Prepper — Project Reference

Reference for agents working on this repository. Read this before changing code.
It describes what the project is, how it is structured, the rules the current
architecture follows, and which parts of the tree are **not live code**.

---

## 1. What the project is

**Release Prepper** is a Flutter **desktop** application (Linux is the primary
target; `linux/`, `windows/`, `macos/` runner directories exist) for preparing
media releases.

The user creates a release folder through a wizard, the app writes a
`release.json` manifest inside that folder, and the release is then shown in a
per-release editor tab. Releases are opened later by picking the folder through
**File → Open Release**, or through **File → Recent releases**, which lists the
folders the app has already opened and the folders inside the default release
directory (`ai/recent_releases.md`).

UI is localized (English + Russian) and uses a browser-style tab strip plus a
menu bar.

- Package name: `release_prepper`
- Version: `0.0.1` — the `appVersion` const in `app/app_info.dart`, kept equal to
  `pubspec.yaml`. Both are written by the release workflow from the version it
  is given, the name of a file under `changelog/` (§9).
- SDK: `sdk: ^3.13.5`
- Dependencies: `file_picker`, `path`, `path_provider`, `intl`,
  `flutter_localizations`, `provider`, `flutter_svg`, `window_manager`,
  `flutter_secure_storage`, `archive`, `url_launcher`, `enough_convert`; dev:
  `flutter_lints`
- `provider` is the third-party package used for dependency injection only (see
  §4). `flutter_svg` is the only other one and is used solely to render the
  tracker icon assets, because Flutter has no built-in SVG renderer.
  `window_manager` is the first exception to rule 12: it is used to receive the
  native window-close event, which Flutter cannot intercept on its own, so the
  app can run the per-tab unsaved-changes popup before closing, to set the
  native window title in `main.dart`, which `MaterialApp.title` does not set on
   the desktop runners, and to read the size the window has and be told when it
   changes. The runners apply the recorded size and state before the window
   exists, and the plugin is asked for a size at one point only, the
   un-maximize (§7). `flutter_secure_storage` is the second: it is used only to
   reach the OS credential store, which Flutter cannot
  reach on its own, and only for the values the Integration section stores (see
  §7). `archive` is the third: it is used only to read ZIP archives in the
  photoset scan, because the parts a hand-written reader gets wrong are the ones
  real archives have (see §5 and rule 12). `url_launcher` is the fourth: it is
  used only to open a path with the handler the OS uses for it — a folder in the
  file manager, a file in the application registered for its type — and to open
  a link in the browser, which Flutter cannot do on its own, and only for the
  link the Torrent section shows next to the path it wrote, the draft link the
  Upload draft section shows, and the three buttons the editor's heading has
  (see §5 and rule 12).
  `enough_convert` is the fifth: it is used only to read a response in the
  charset the site declares, because `dart:convert` has UTF-8 and Latin-1 and
  the pages of this site are in neither (see §5 and rule 12). No routing,
  logging, networking, analytics, or testing packages. Everything else is plain
  Flutter + `dart:io`.

---

## 2. Current state — read this first

The toolchain installed on this machine, and what it can build, are recorded in
`ai/environment.md`, which is not published with the sources.

The earlier non-compiling version of `app.dart` (state members written at top
level) is on branch `borked` (commit `93550ca`); it was removed from `main`.

What is left unfinished is not a compile error but missing behaviour:

- The main menu is File (`New Release`, `Open Release`, `Clone Release`, `Save`,
  `Close tab`,
  `Settings`, `Recent releases`) and Help (`About`, `System Check`). The four
  that have a keybinding show hotkey
  hints (Ctrl+N, Ctrl+O, Ctrl+S, Ctrl+W), drawn by `MainMenu` itself — gray,
  right-aligned with a minimum gap — because
  `MenuItemButton` renders its own shortcut label with the item's text style and
  a fixed spacing that cannot be styled from outside, and it only shows a hint:
  the keys are handled by `AppShortcuts`, and the items and the keys call the
  same callbacks. `Settings`, `Recent releases` and `System Check` show no hint,
  because there is no key for any of them, and `Clone Release` shows none for
  the same reason.
  Save writes the selected tab through
  the same path the close
  popup uses; it is disabled when the selected tab is not an editor tab, because
  a wizard has no release to save. Close tab closes the selected tab through the
  shared close flow, so a dirty tab gets the popup first; it is disabled when no
  tab is open. Clone Release acts on the selected tab and is enabled only when
  that tab is a single-video editor tab, because that is the only type the clone
  feature covers.
- The Ctrl keys are answered at the app level, by `AppShortcuts` placed in
  `MaterialApp.builder`, so it is an ancestor of every focus scope in the app, a
  popup route's included, and a key reaches it from wherever the focus is — one
  map for the whole app, where the same behaviour used to be patched one widget
  at a time. A handler nearer in the focus chain is asked first, so the editor's
  own Ctrl+S keeps its fields and this map is the fallback for the rest. PageUp,
  PageDown, Home and End move the page the content area shows: one page height,
  or its top and its bottom, with the move a browser's smooth scrolling makes —
  a fraction of a second, stopping gently rather than all at once. A press that
  arrives during a move starts from where the page is, so pressing the key
  several times reads as one continuous move. They belong to the content area
  rather than to a page, because a page has no controller of its own —
  `TabNavigation` owns the one the pages resolve to, and asks for the
  inheritance on every platform, which a desktop app needs since that is on by
  default only for the mobile ones. A focused text input keeps these keys for
  its caret, and a key with a modifier is the field's too. A focus on the menu
  bar or the tab strip is outside the content area, so nothing moves, as it is
  today. A key reaches a handler only through the focus chain, so
  `TabNavigation` is the default focus of its subtree — a page with nothing
  focusable in it, such as the recent list, has no node below it to be asked
  from — and it is not a stop for traversal, so Tab still reaches the first
  field. Being the default focus is only the start of it, because that is
  decided at the first build: a field that takes focus keeps it, so these keys
  stay the field's until something asks for them back. A tap inside the content
  area that no widget of its own claims — the empty space of a page — is what
  asks, the same as a click on an empty part of a browser page. A tap on a field
  is that field's, because the nearer recognizer in the arena is asked first, so
  the field keeps its focus and the caret stays with it. The handler is
  translucent, because the gap between two rows is part of the page as well as
  the rows are.
- Open Release covers the happy path and the invalid-folder error (error popup
  with
  `Close` / `Choose another folder`, which repeats the pick). Cancel is not
  treated
  as an error. There is no busy/disabled state on the menu item, and the folder
  is
  not validated beyond `ReleaseStore.load()` finding `release.json` — a missing
  or
  unreadable folder currently reports `releaseManifestNotFound`.
- Clone Release (`Icons.content_copy` in the tab strip) is the wizard for making
  a second
  release out of one that is already open, for the case where the user publishes
  the same scene
  at another resolution: the same description and tags, a different video. It is
  a tab of its
  own kind, and several of them may be open at once, two of them for the same
  source, because
  one release per resolution means cloning the same source more than once. The
  form asks for
  the name the clone is created under and the folder it goes in, prefilled with
  the source's
  name and the folder the source is in, so the clone is its neighbour unless the
  user picks
  another one. The name must differ from the source's, because two releases with
  the same name
  are two rows of the recent list that cannot be told apart; the folder-name
  rules are the
  new-release wizard's. The tracker and the type are the source's and are not
  chosen here,
  because a clone is the same release with a different video; the same is true
  of the two flags, so the clone is created with the source's Private flag and
  the source's signature line rather than with the settings' defaults, because
  the post it writes and the torrent it builds are expected to be like the
  source's. On Create the app makes the release as the new-release wizard does
  and then copies what the user wrote — every field the user fills, including
  the scene link — and the poster: the primary poster record with its URLs, and
  its file when it is on disk. The six fields the app fills from the movie file
  are not copied, because they describe a different video, and no other record
  is copied, because the clone generates and uploads its own images. A copy that
  cannot be written is a failed create, and the folder the create made is
  removed, so a half-copied release is not left behind. The create is given the
  source's two flags, not the settings' defaults, so the clone starts as the
  source is. The form warns when the source has no poster, and warns separately
  when it has one that has not been uploaded, because the point of uploading the
  poster first is that the same poster is not uploaded twice for two releases.
- The editor is the Single video field form (`ai/release_editor.md`). The
  release name is the heading, with a tracker badge (its icon and name) and a
  release-type badge after it at a gap, because they say what the name is for,
  and the three buttons that open what a post recorded — the topic, the file the
  run wrote, and the folder that file is in — at the right edge of the same row,
  because the row is the page's title and what is at its right is what can be
  done with the release, the same way a section puts its action at the right of
  its title row. A button is drawn disabled while the record has no value for
  it, because the record is the only thing that says a post happened. The row is
  one line when its parts fit and the buttons are the line below when they do
  not, because the point where a row stops is what its parts need rather than a
  page breakpoint, the same rule §3 states for the settings page's rows; the
  widths, including each badge's border, are measured with `TextPainter`, which
  is the shared helper in `lib/feature/text_width.dart`. A failed open is said
  in a snackbar, because
  the heading is the page's title and has no body to say an outcome in.
  The heading has 12 px below it before Release Info. The types whose sections
  are stacked below Release Info — the single video, the two photoset types and
  the video pack — use a fixed two-column Release Info. The image folder is the
  only type that is not stacked: its form has no fields the user writes, and its
  section is a masonry that cannot be read at one column width, so it keeps the
  whole width below the form (`ai/image_folder_upload.md` §5). Its form is as
  many columns of at least 430 px as the window has room for, and stops at two,
  because a masonry is read at the whole width rather than at one column. The
  page uses the whole window width with the margins it has always had; there is
  no maximum width, because a form capped at 1000 px could not be. The minimum
  column width and the gap between columns are constants in
  `lib/service/images/masonry.dart`, so that a section drawn as the page's
  columns draws exactly those columns rather than its own — the photoset grid is
  the exception, because it lays its own columns out from the two widths
  `photoset_group.dart` gives it (§7).
  For the stacked types there are no columns after the form's: each section is
  kept whole below it, in the order its navigation lists them, at the width the
  page gives. A section that is not one of the page's columns is capped at the
  shared 1000 px section width, and that cap is a maximum rather than a fixed
  width, so a section takes the width of the place it is in when that is
  narrower. Nothing branches on the release type except which section a type
  has, and the order the page stacks is the order the navigation lists, so the
  two cannot disagree (`ai/picking.md` §7).
  Popups are capped at `popupMaxWidth`, the second of the two widths named in
  `lib/feature/section_layout.dart`, for the same reason: a dialog given no
  constraints of its own is limited only by the screen, so text longer than the
  cap is lines rather than a popup as wide as the window. That is the width a
  popup is capped at, and a popup is made wider than it only when the user asks
  for it. The question popups that show one short line are not capped, because
  nothing they show is longer than the question, and a popup that shows a form
  is capped narrower.
  The order a stacked page stacks is: Release Info, then the Source folder
  section for the types whose source is a folder, then the section that shows
  what that scan read, then Upload images, Message, Torrent, and Upload draft
  when that section exists. Single video has no Source folder section, because
  its source is one file, and what shows what it read is its Video section
  followed by the Screenshots section. A video pack has its combined Videos and
  screenshots section, with no separate Screenshots entry. A photoset pack puts
  the list of sets between the Source folder section and the section showing the
  pictures, because a pack is the type with a list, and its rail has a row for
  it; a single photoset is one set, so it has no list and no such row. The two
  photoset types share the rail key and the rest of the rows, because the same
  code draws both, and the row for the pictures reads the same word that section
  titles itself with (`ai/picking.md` §7, `ai/single_photoset.md` §4). The
  Message section is at the whole width: in the stack of sections for a stacked
  type, and below the form and the sections for the image folder, and the Upload
  draft section follows it in both. Each column is titled by what it holds, with
  the same title style the sections use. A stacked form titles its two columns
  with one shared title above them, "Release Info", because the two are one
  section; a section below the form titles itself, and the Source folder
  section, the list of sets and the section showing the picked photos are three
  of those. The image folder is not stacked, so the column that is the poster
  box and nothing else has no title, and the column of the values its scan
  counted is titled "Images". A video pack's second column holds only
  description and additionalInfo, so it has no title either. The section showing
  the pictures titles itself with the word the app uses for a release's
  pictures, which is the same for every type that shows pictures, and that word
  is the same as the navigation row for the section, so a type's title row and
  its navigation cannot disagree. The list of sets titles itself with the words
  naming a list, and it is drawn only for the pack: a single photoset is one
  set, so it has no list to name and the words a list would need are null for it
  (`ai/picking.md` §7, `ai/single_photoset.md` §3, §4). A section titles itself
  with `lib/feature/section_title.dart`: the title at the left and the button
  runs in that section at the right, because the button is the action of the
  whole section and not of one row inside it. The action is drawn at least
  `SectionTitle.actionMinWidth` wide, so a short label is the same shape as a
  longer one; that is the width of the action, not of each button inside it. A
  form column has no such button, so it draws its title without that row. The
  gap a title has to the first row of a form column is 4 px, not the 12 px a
  section uses, because the first row of a form column is an image box whose
  label row has its own space above its label.
  A button that a section draws as a row rather than as its title-row action
  keeps that same width at the left of its row, because a row stretches a
  control it does not fill. That is how the three photoset run buttons are
  drawn, and Pick is the row below its section's title rather than the title
  row's action, which is the shape that section's layout gives it
  (`ai/picking.md` §7). The third is the Convert row, between the row naming
  the columns of the list of sets and the lines, because that is where a pack
  is read as a list of sets and the conversion is the work on the whole list
  (`ai/photoset_pack.md` §11). It is drawn only for a pack with one
  direction, read from what the entries are on disk: a pack with nothing on
  disk draws no row at all, and a pack that mixes the two states that there
  is nothing to choose, because the absence of a button would otherwise be
  nothing the page says (rule 14). The row is kept for the run it started:
  while that run goes the folder the direction is read from is the empty one
  the run made, so while it works the row draws from what that run was asked
  for (`ai/photoset_pack.md` §11).
  Single video's Release Info columns have no image box inside them in the new
  layout; the Video section below Release Info keeps the thumbnail's 4 px gap.
  The poster box shows the image the user chose; the video thumbnail shows the
  frame ffmpeg writes for the video, and clicking that
  box picks the video, as clicking the poster box picks an image. Neither is
  recorded in `release.json`. The poster is a record in
  `images.json`, so its path comes from that record; the video thumbnail is not
  recorded at all, and its path is derived from the
  release directory and the item path. Both boxes show the file itself rather
  than a separate smaller copy of it, and the frame is
  written at the source resolution. The path the user picked is its own row, not
  a field, because the item is the file
  (`ai/release_structure.md` §2). release directory. The poster box also takes a
  link from the clipboard and processes the image it
  points at the same way as a picked file; pasting the image itself is not
  implemented (see §10). The displayed poster image is capped at 35% of the
  screen height; the label row and its gap are additional. The inner image and
  label row share a narrower width inside the full-width slot, without changing
  image processing. Fields are editable text boxes
  except the six the app fills from the movie file (items 8, 9, 11, 12, 13, 16),
  which are read-only, and except `sceneUrl`, whose
  row is the Stash row below the poster area in the first column for single
  video, and under the poster box for the other types, and `parentForum`, whose
  row is the Upload draft
  section's, because a field is where the action that uses it is. Field state
  lives in `ReleaseEditorController`; the form is filled
  from `release.json` on open, Ctrl+S saves it back — a handler nearer in the
  focus chain is asked first, so this one wins while
  focus is inside the editor and the app-level `AppShortcuts` is the fallback
  for the rest — and a change marks the tab with an
  unsaved-changes dot in the tab strip. The form does not validate a field
  before the user asks for a message; the fields a message
  reads are checked when they ask, for the type whose rules are known, and after
  a generation is refused the rows the user can fill
  show the rule as it stands, so an error goes away when the field is filled
  (`ai/description_template.md` §Validation).
- Every type that is stacked below Release Info draws a sticky left navigation
  rail: the single video, the two photoset types and the video pack. It is a
  simple vertical list of the section titles, reusing the titles the sections
  already draw, in the same order as the content stack, so a type's rail and its
  page cannot disagree; the list is a switch over the type, like the other
  per-type rules. The two photoset types share one rail key and the same rows,
  because they are one feature; the pack lists one row more, for the list of
  sets it is the type that has. Single video's order is Release Info, Video,
  Screenshots, Upload images, Message, Torrent, and Upload draft when that
  section exists. A video pack's order is Release Info, Source folder, Videos
  and screenshots, Upload images, Message, Torrent, and Upload draft when that
  section exists; its second entry is Source folder and its third uses
  `videoPackSectionTitle`, with no separate Screenshots entry. A photoset's
  order is Release Info, Source folder, the section showing the pictures, Upload
  images, Message, Torrent, and Upload draft when that section exists, with the
  list of sets named before the pictures for the pack only. A
  click calls `Scrollable.ensureVisible` on the section's keyed target, with the
  same 200 ms ease-out move as the page's keyboard navigation. The rail has its
  own `ScrollController`, is capped to the content area's height (and the window
  height when the layout is unbounded), and scrolls its own list when the window
  is short or the page is long. The content keeps its existing
  `SingleChildScrollView` and column placement, so the page keyboard controller
  still moves that content; the rail does not inherit that controller. Every type
  draws the rail, the image folder included: its page is not stacked, but the panel
  at the bottom of the rail is where a run is shown and the run this type can be
  asked for is its copy, so its rail lists the rows its page has — its section,
  Message, and the draft where the type has one — and its section is keyed for the
  rail like the sections every other type's rail names.
- The bottom of the rail holds the panel: one block per run the release the tab
  shows has, going or ended (`ai/progress_runs.md`). The rows of the rail scroll
  and the panel does not, so a long rail does not push a run away, and nothing
  is drawn when the release has no runs (rule 14). A running block is the five
  rows `ai/progress_runs.md` §3 states, each drawn only when it has a part to
  draw, and a finished one is its name with the button that closes it and the
  line saying how the run ended. Only the name is centred, because a block is
  read as one thing rather than as a row of a form, and the percentage stays at
  the right edge of its own row. The line at the left border of a block is the
  colour of the outcome. The rows the sections draw for their own runs keep the
  words they had and read the same numbers.
- Single video's Release Info uses a fixed two-column layout. The poster area
  is above the field columns: the existing poster or its placeholder starts
  centered, and the plus button adds a placeholder-only second slot above the
  other column. The first column keeps the other fields; the second starts with
  `videoQuality`, followed by `description` and `additionalInfo`. The shared
  Release Info title is above both columns, so the second column starts on the
  first column's StashDB row when there is one; otherwise the first fields start
  together without moving fields between columns. The Video section moves below
  Release Info at the full width: its thumbnail is on the left, video specs are
  on the right, and the wide path row is below both. The thumbnail has no label
  row; its height matches the specs column, lowering when its width requires a
  shorter 16:9 box. Screenshots, Message, and Upload draft remain full-width;
  Upload images and Torrent use the shared 1000 px section cap. Poster slots
  are capped at 35% of the screen height, with their label rows and gaps
  additional. Real second-poster records, equal-priority posters, and backup
  links for both remain in `lib/TODO.MD`.
- A video pack uses the same stacked Release Info and poster treatment. Its first
  column keeps `subsiteAndSite`, `cast`, `period` and `genreTags`; the second
  contains only `description` and `additionalInfo`. The Source folder section
  follows Release Info: its path row is full width, and `totalSize`, `videoCount`,
  `videoResolutions` and `videoFormats` are below it in a 1000 px-capped block. The
  combined Videos and screenshots section follows the Source folder section, then
  Upload images, Message, Torrent and Upload draft when present. Upload images and
  Torrent use the shared 1000 px cap; Message and Upload draft remain full width.
  The poster slots retain the 35% display cap. Single video keeps its
  placeholder-only second slot; a video pack can add more placeholder slots,
  each with its own remove button. The shared Release Info title is above the
  field row, so the first fields start at the same height without moving fields
  between columns. Real additional poster records remain in `lib/TODO.MD`.
- The StashDB row is the first row of the first column below the poster area for
  single video, and under the poster box for the other types, for the types whose
  field list names the scene link field — a single
  video and a single photoset (`ai/single_photoset.md` §9) — because the row is
  the widget that field has, so the field list is what decides whether it is
  drawn: the field for
  the scene URL or ID, with a Fetch button, as the other rows that have one have
  theirs. What a
  fetch gives is not shown in the form but in a popup: each value with a
  checkbox — checked when
  there is something to apply — and Cancel and Apply. Applying writes through
  the editor's single
  write path, so the tab becomes dirty and Ctrl+S saves it; the row has no write
  path of its own.
  The popup owns the selection while it is open, so closing it without applying
  — by Cancel or by
  any other means — discards what it offered, and fetching again is what shows
  it again. Its title
  is "Import from Stash DB" and it is capped at `popupMaxWidth`, the width §2
  names for popups. The poster row shows
  its link and the
  image below it, at the width the row has and 240 px tall, fitted and kept at
  the left rather
  than centred, so a landscape poster fills the box and a portrait one does not
  sit in the middle
  of it: the app shows no image it has not read from a file, so the popup asks
  the controller to
  fetch the poster into a temporary file named after the scene, which is what
  makes an `Image`
  resolve it again (`AGENTS.md` rule 5), and removes the file when the popup
  closes. A poster
  that cannot be fetched shows its link only. Below the poster the popup has its
  "Import notes"
  subsection: the values the import changed rather than copied, each one the
  message that says
  what was done to it followed by the value as the scene reported it, with the
  part it cut
  struck through. A value it copied as it came is not listed, and a note has no
  checkbox,
  because it is not something to apply. The subsection titles itself with
  `SectionTitle`, the
  row every section uses. There are two kinds: the title rule, whose message
  says the title
  contained the site number so it was stripped from it, and a domain read from a
  URL outside the
  Primary sources category, whose message says the domain was read from another
  link and is
  followed by that link. The second kind can appear twice for the one field,
  once for each of
  the two studios, so a note's key includes its place in the list rather than
  the field alone.
  The row owns the focus of its input and takes it back when the popup closes,
  because the popup is a route and its focus scope is outside the row's: what
  the framework gives back is whatever had focus before the popup, not the row's
  input. The save key reaches the editor from wherever the focus is, so this is
  not what the key depends on; it is what owning the input's focus means here.
  The values it offers are the names the type's field list has, in the order
  that list lists them, which is the order the popup shows them in and the order
  its notes are in (`ai/single_photoset.md` §9). For a single video those are
  cast, video title, site number, subsite and site, production date, tags and
  description; for a single photoset the model, the set name, the site, the
  date, the tags and the description — the same values, written under the names
  that type has. The poster is offered for both. The fields the app fills are
  not StashDB's to fill, and additional information has no StashDB value at all.
  Cast is the credit as the scene shows it, the alias when the scene uses one;
  subsite and site is the domain of the studio, and the parent's after it when
  it has one, the two separated by " / ", and the same value is what a single
  photoset's site field gets, because the two names are one value written under
  the name the type has. The domain is the host of the URL the app reads the
  studio as being on, without `www.`: the URLs in the "Primary sources" category
  are the candidates, because a studio's URL list is not only its own site and
  the links to other databases are often listed first. Within that category the
  URL whose host is named for the studio is its own site — a studio with a
  parent can have a URL there that is the parent's page, so the order the
  response lists them in does not say which is which — and when nothing in the
  category is named for the studio, the first is what is read. Then the URL
  recorded under the site named "Studio", which is what a studio URL is put
  under when it does not match a site StashDB knows; and when there is neither,
  the first URL with a host. A URL with no host is not a domain, so it is not a
  candidate at any step. The same comparison writes the domain and decides which
  URL is named for the studio, so the two cannot disagree about which host a
  name is the same word as. A host is lowercase, so the brand part keeps the
  studio name's capitalization when the name is the same word as the host, and
  otherwise the host is written as the URL gives it. A domain that
  `assets/stashdb/domain_map.json` has is what
  the field gets
  before any of this, because the file is the list of the domains the app writes
  in a form the
  rule cannot give — a host is lowercase, so the capitals a studio uses for its
  own domain are not
  something it can recover — and the value is used exactly as the file writes
  it. The file is read
  from the bundle when the values are built, which is why building them is the
  one async part of
  the feature. A studio with no URL with a host has no domain to read, so the
  name as StashDB
  reports it is what the field gets — nothing is invented; a domain read from a
  URL outside the
  Primary sources category is what the popup lists as an import note, with the
  URL it was read
  from; tags are the names as StashDB holds them, which are always in English;
  the date field is
  the scene's release date, because StashDB has a production date only when
  someone entered one,
  so the production date is the fallback; the poster is the first image the
  scene has, the same
  rule as `images.json`. The scene itself is stored as field `sceneUrl`, the
  canonical URL built
  from the scene id — never the text the user pasted — and the input shows that
  stored URL when
  the scene was not fetched in this session. `sceneUrl` is one of the two field
  names whose row is
  another widget's — the other is `parentForum`, the Upload draft section's —
  and neither is a
  value a template reads. It is applied on its own without a checkbox, so Apply
  works for any
  scene the popup is showing even when none of its values are selected.
  The poster
  is not a field, so it does not go through the field write path: it goes
  through the editor's
  poster path, the same one a pasted link uses. The app asks for one scene by ID
  over
  `https://stashdb.org/graphql` with the key from the Integration section. There
  is no GraphQL
  package: a GraphQL call is one POST with a JSON body, and the `HttpClient` the
  image downloader
  already uses is the client. The key is not a dependency of the client — the
  widget reads it from
  `SettingsController` and passes it to the call, so the client does not hold a
  value that can
  change while the app is open.
- The Screenshots section is the width of one form column,
  which is what lets it be one of the form's columns; when there is no room for
  it as a
  column it is below the form instead (§2). Its title is followed by the label,
  the slider and the count on one line, with the Generate button below the
  slider. The shared 1000 px cap limits the controls, not the image grid, and
  the count text has a fixed width so the row does not move while a run goes.
  On click the
  app runs
  ffmpeg once per screenshot, each at an evenly spread seek time, at the
  original resolution, as a JPEG, evenly spread along the duration (the centre
  of
  each equal segment), then one `mtn` call for the screenlist: 4 columns, one
  frame
  per minute of video, at least 16 and at most 96 frames, so the row count is
  that
  frame count rounded up to a whole row, and with blank skipping off so every
  cell of
  the grid is a frame rather than an empty space. A seek-mode screenlist call
  that fails without writing a file is retried once with non-seek decoding
  (`-Z`); a call that writes a file is accepted even when mtn exits with a
  warning. Files are named
  `_rp_screenshotNN.jpg`
  and `_rp_screenlist.jpg` in `images/<item path>/`, the same folder the
  thumbnail
  uses, and the section shows them in as many columns as its width fits, packed
  as a masonry (§7), with each tile capped at 500 px and the screenlist first
  so it is the top of the left column. Nothing spans in that grid: every frame
  is above the span ratio, so each tile stays in one column. With no video
  picked the section shows
  the
  placeholder saying what has to happen first, rather than controls that cannot
  run, and its title row
  has no button for the same reason. It shows
  them as the run writes them,
  not only when it ends: the service reports each file as it writes it, the
  controller turns each
  report into a record, and the widget adds that record to what it shows while
  the run is going.
  A run that does not finish still records what it wrote, so a screenlist that
  failed does not
  hide the screenshots that succeeded. The generated images are tracked in
  `images.json`
  at the release directory root, for their photo-hosting links later.
  The rules that write the files — the key-frame times, the names, the rows, the
  tool calls — are the
  service's (`lib/service/videos/image_generator.dart`), and it reports the
  files it wrote, as it
  writes them, rather than records, because a record is a file plus the item it
  belongs to, which is
  the feature's. What the
  controller keeps is the record, the manifest write and the stamp. The slider
  minimum is the section's,
  not the generation's: 3 here, because the number is the set of frames a post
  shows, and 0 for the
  Video pack section, because a run there can write only the screenlist. Both
  sections read the images
  through `imagesFor(item)`, so one rule decides what a section shows: the
  records of one item whose
  files are on disk. When a run ends the section calls the function the editor
  passed it, because the
  count the Upload section shows is the count the release has and the two
  sections cannot see each
  other; the editor is the widget that places them, so it is where they meet
  (rule 3: a plain
  callback, not a listener). The editor keeps the rebuilds the sections register
  with it and calls
  them when something one of them shows changes: a run that writes images.json,
  or the source the
  Torrent section runs on, or the file a run of that section writes — the Upload
  draft section's publish action is gated on that file being there, and the gate
  is read while the section builds, so the notice is what lets that section see
  a file it could not otherwise. Writing or removing a poster is such a change,
  because the poster is a
  record in that file, so the poster path calls the same notice: without it a
  poster added after a
  generation is not an image the Upload section counts, and one removed is still
  counted. A section
  that is itself what changes such a state calls the same notice when its run
  writes something, so there is one path for the notice and one place where the
  rebuilds happen: at the end of a run that wrote files, for the sections that
  show their own images, including the section showing the picked photos, whose
  pictures are its own rather than another widget's (`AGENTS.md` §5,
  `ai/picking.md` §7).
- For a photoset, either type, the feature is three parts
  (`ai/photoset_pack.md`, `ai/picking.md` §7): the scan action at the end of the
  Source folder section, the list of sets for the type that has one, and the
  section showing the picked photos as one grid, at the width the page gives it.
  Pick is the first row below that section's title, at the width a title-row
  action is drawn at and at the left of the row (`ai/doc.md` §2). Pick opens
  the popup the picking is asked through: the count, the way it is divided, and
  whether the extremes must be kept (`ai/picking.md` §1, §4, §7). The state the
  runs report into is the object the editor builds and gives to all three, and
  it is observable because two of them show what one run reports (`AGENTS.md`
  §5); the
  popup's values are the popup's own widget state, as the other sections hold
  theirs. The rows the feature used to draw are form rows and are the Source
  folder section's now, as they are for every type whose source is a folder: the
  path the user picked, the counts the scan took, and the count the pick wrote;
  the scan is asked for at the end of that section, below the rows it writes.
  What differs between the types is only the words and whether there is a list:
  a pack draws the list of sets — the title it gives itself, the row naming its
  two columns, and one line per set the scan read, tinted as the tables tint
  their rows (`ai/picking.md` §7) — and a single photoset has no list, because
  one set is nothing to list and the words a list would need are null for that
  type. The grid is the one this feature fits from the two widths it gives: the
  photos of every set together, grouped by kind — the portraits in the columns
  of the portrait width and the landscapes in the columns of the landscape
  width, never mixed, with the counts deciding how many columns each kind gets
  (`ai/picking.md` §7) — so within a kind the order is the order the source
  gives and across the grid it is not. Each tile says which set its photo is
  from as well as its file name, except in a grid with one set, which has no
  other set to tell its photos from (`ai/picking.md` §7), and draws the run's
  preview thumbnail for that photo when its file is on disk and the photo itself
  when it is not (`ai/picking.md` §8): the pick run writes one beside each photo
  it copies, capped at 800 px on the biggest side, skipped for a photo already
  within the cap, and recorded nowhere, so the Upload section has nothing to
  send for it. Nothing is shown before a run, because opening a release is a
  read and changes nothing. For the pack a scan shows the sets as it reads them,
  as lines of the list; for a single photoset a scan shows nothing, because that
  type draws no list: what it read is said only by the values it writes and by
  the report lines. A set the scan could not read, or one the chosen count did
  not reach — a share below one photo, or no position inside it — is reported as
  what it is, and for the pack it is a line with 0 against 0; a run that copied
  nothing answers 0 for the count the write path is handed. With nothing
  grouping the photos there is no column in the grid for a set with none in it.
  The scan decides which entries under the picked folder are items, counts the
  photos in each, and reads their dimensions from the file headers rather than
  by decoding the image; the minimum and the maximum are decided by pixel area
  across all photos, on the same comparison the picker uses, where an equal area
  is answered in favour of the landscape (`ai/photoset_pack.md` §3); what the
  scan could not take is reported rather than guessed at. Each part draws only
  the row of the run its own widget asked for, with the count that run has
  reached, and the values the runs counted are handed to the editor's write path
  at the end of a run through the two callbacks the state was given, because no
  part of the feature writes a field itself (`ai/picking.md` §7).
- A single photoset (`ai/single_photoset.md`) is that same section with one
  item: the picked folder is the set itself, so the scan reads the photos
  directly inside it and records one item named by the folder. It is the same
  feature with the same drawing, because nothing in the widget or the placement
  branches on the type (`ai/single_photoset.md` §7). Only the strings are
  branched on the type, because "photosets" and "the folder with the photosets"
  read wrong for one set. Its fields are names the other types already have — a
  model
  is the same value
  as a cast, a set name the same value as a title — so only the words differ,
  and `fieldLabel`
  resolves those two per type. The one name it has of its own is the list of
  image formats, built
  by the same rule as the video formats. A value for a name the type does not
  have is not written,
  so the controller keeps the values it returns to the names its field list has.
- For an image folder upload the section below the form is the Image folder
  section
  (`ai/image_folder_upload.md`): its title row with the Scan button at the
  right, the images as a
  masonry, the count line, and what the run could not take. The picked folder is
  the item, and the
  images are copied into the release rather than
  uploaded from where they were picked, because a record path is relative to the
  release directory and the
  Upload section resolves it there. There is no Pick button and no slider,
  because for this type the scan and
  the copy are the same action and the number is what the folder contains, not a
  choice. The field list has no
  field the user writes, so the form is the poster box and the four values the
  scan counted, in the right
  column only; the three photo names are worded as image names for this type,
  and the source row says
  *Folder with the images*. The images shown are the ones the run has copied so
  far, so a tile appears
  when its file is written, and while a run is going the section draws the
  shared progress row with the
  count it has reached (`ai/image_folder_upload.md` §5). A file that is not an
  image is not counted and is reported by the feature rather
  than by the scan, because the reader reports nothing it skipped and changing
  it would change what the
  photoset types report. The message is the image block alone.
- For a video pack the Video pack section (`ai/video_pack.md`) is below Release
  Info and the Source folder section at full width, in the stacked layout shared
  with single video. Its title, the Number of screenshots slider, and the Scan and
  Generate buttons below the slider, the videos as a table with one row each, and
  what the two runs could not do, listed by name. Only the controls are capped at
  1000 px; the table keeps the full width.
  Nothing is shown before a scan, for the same reason, but a release opened from
  a manifest shows the items its file records, because those are what the file
  holds. The table has a header row and one row per video; a row shows
  the name, the size,
  the duration, whether the item has a screenlist and how many screenshots it
  has, and clicking it shows
  the values the row does not. The name is the path relative to the source
  rather than a bare file name,
  because two files in different subfolders can share a file name and the path
  is the record ID. The
  columns are named by the labels their fields have, so the table and the form
  above it use the same
  words, and the size in a cell is the human form alone, because a fixed-width
  cell cannot hold the
  byte count as well. The value columns are right-aligned so the numbers line
  up, and a header follows
  its own column; the name is not a number, so it is not aligned as one. A flag
  column shows a checkmark
  or a count, and a count of 0 is shown as nothing, because a flag column that
  says 0 reads as an error
  rather than as an absence; the two flag columns read the same records the
  Single video section shows,
  so a column and a tile cannot disagree. The detail shows the values the row
  does not — the resolution,
  the format and the two stream lines, each with the label its field has,
  because the stream lines are
  long and cannot be columns — and does not repeat the ones the row already
  shows. The detail also shows the images the run wrote for that item as one
  grid, capped at 500 px at their own ratios, with the screenlist as its first
  tile so it is the top of the left column and a frame can share that row; the
  block is as tall as the tallest column the packing produced, so nothing is
  drawn past the box it reserved, and the image rule is in full. The values are
  shown
  as the model holds them, so a value the user corrected shows as corrected, and
  a value the model does
  not have is shown as nothing, because a file the probe could not read has none
  and the report line says
  which files those are. Which rows are open is widget state, keyed by the item
  path, because the path is
  the record ID and stays the same across a re-scan of the same folder. The
  column for the additional
  data is not built, because it belongs to the feature that fills it. The
  section shows these values
  without editing them: the per-item form that edits them is not implemented
  yet.
  The slider here allows 0 to 20 and starts at 0, because a run over many files
  can be asked to write
  only the screenlist; the button is disabled while the release has no items,
  and there is no
  "Regenerate" variant, because the run replaces what it writes either way.
  A run generates for every item, in the order the scan recorded them, and
  records what it wrote in
  `images.json` once for the whole run, because a pack is tens of items and one
  write per item would be
  tens of writes for one action the user asked for once. A tool that is not
  available stops the run,
  because it does not become installed while the app is open; a file that failed
  does not stop the next
  one, as one file does not fail the scan. What the run could not do to
  individual files is a report
  line, with the scan's lines, because a run that did most of them is not an
  error; what it could not do
  as a whole — a tool not installed, a manifest that could not be written — is a
  message, the same text
  the Single video section shows. A re-scan replaces the items, so the lines
  naming files that are no
  longer items are cleared with it.
  The scan walks the picked folder and takes every file with one of the video
  extensions as an item wherever it is, including the ones in subfolders, and
  probes each one with
  the existing `Ffprobe`, one call per item; a file it cannot probe is still an
  item with its fields
  empty. The files outside the extension list, the files it could not probe, the
  subfolders with no
  video in them and the folders the walk could not read are reported rather than
  guessed at, and the
  walk continues past a folder it could not read — as the photoset scan does
  with an unreadable set.
  Such a folder is not counted as an empty one, because the scan cannot say
  whether it had a video in
  it, so the values it counts are known to be incomplete when that list is not
  empty; only the picked
  folder itself is a failure, because there is nothing to report when it cannot
  be read. The three
  values it counts — the count, the distinct resolutions sorted by height, the
  distinct extensions —
  go through the editor's single write path, and the items it records are the
  scan's own output, as
  with a photoset pack. Videos are never copied into the release, so a video
  pack depends on the
  picked folder staying where it is. The per-item form that edits these values
  and the message for this
  type are not implemented yet (`ai/video_pack.md` §8).
- The Upload images section (`ai/upload_images.md`) follows the type's Videos and
  screenshots or Screenshots section. For single video and video pack both sections
  are below Release Info, with Upload capped at the shared 1000 px section width.
  For the other types they retain their existing placement: the width of one form
  column where the layout allows it, or the whole width below the form. With room
  for four columns the Upload section is the fourth, and without room for it as a
  column it is below the type's section (§2). The hoster list with a checkbox each, every hoster the app has
  checked at first — the real ones, or the mock ones when the app was started
  with `--dev` — and the Upload button below the hoster progress bars. A
  hoster whose script reads a credential is not
  selectable while that value is empty: its checkbox is inactive and says where
  to set it.
  It uploads the poster, the screenlist, and every
  screenshot — not the video thumbnail — through the bundled `uptooda`, one
  image per call,
  one image at a time per hoster, several hosters at the same time, no retry. A
  credential
  goes to the tool through the environment variable `UPTOODA_HOSTER_API_KEY`,
  never as an
  argument, and only for the hosters whose script reads one
  (`ai/bundled_native_tools.md`).
  An image already uploaded to a hoster is skipped; one that failed is tried
  again, and an
  unselected hoster is never attempted. The work list is in the order
  `images.json` lists the
  records, because order is
data (`ai/release_structure.md` §4). The URLs are stored per image and per
  hoster in
`images.json`, under the
  field names the tool reports. A progress bar is drawn for every hoster in the
  list,
  whether or not it can run, and shows the images uploaded to that hoster over
  the images
  in the release: the bar is the share of the release's images that hoster has,
  so a hoster
  with none of them shows an empty bar while the count next to it reads 0 / 0.
  Until the
  release has the poster and an image of the kind its type produces there is
  nothing it could
  upload, so the section shows the placeholder saying what has to happen first
  instead of the list,
  and its title row has no button for the same reason. The kind is a per-type
  rule: a screenshot
  for a single video, a screenlist for a video pack, since a run over a pack can
  be asked to write
  only that, and a photo for the two photoset types and the image folder, which
  record photos rather
  than screenshots. The words name the kind for a pack; the other types keep the
  wording that names
  screenshots, which for the photoset types and the image folder is not what the
  gate requires.
  The state is read
  from `images.json` when the release is opened, so a release with everything
  uploaded
  shows full bars before anything runs. A run continues from that
  state rather than starting a new count. The count is the count the release
  has, so a generation run
  that adds images changes it, and the counters are read again when such a run
  ends: the section
  registers its rebuild with the editor, which calls it, because the two
  sections cannot see each
  other (rule 3). A run here is itself such a change, because it writes
  images.json, so it calls the
  editor's notice at the end of one too, and that notice rebuilds every
  registered section, this one
  included. A bar below full is the only error display: a
  per-image failure is what the bar shows and the log records, so it is not
  shown as a
  message. Only the cases where nothing can happen at all — the tool is not in
  the bundle,
  or `images.json` could not be written — get a message.
- The tool the Upload section calls is the one the app ships
  (`native/uptooda/`), because its upload scripts are the modified ones;
  `ToolLocator` reads a bundled tool from the bundle and never from PATH.
  ffmpeg, ffprobe and mtn are read from the bundle first and fall back to PATH
  when nothing is there. Only Linux and Windows binaries are committed rather
  than built from source; macOS is not provided. The three media tools are
  committed for Windows in one directory they share, because they load one set
  of DLLs; on the other platforms nothing is committed for them, so there a copy
  is put in the bundle by hand (`ai/bundled_native_tools.md`). The font the
  screenlist draws with is the app's own, and it is the same one the app's UI
  text uses: the theme asks for it by name, because `Typography` picks the
  family by platform. fontconfig cannot be pointed at the asset bundle, so the
  font is written into the app data directory on first use and the tool is given
  the path of the file (`lib/service/fonts/font_store.dart`,
  `ai/bundled_native_tools.md`).
- The Torrent section (`ai/torrents.md`) follows the Message section, in the
  order the page lists its sections, for every type whose sections are stacked
  below Release Info — the single video, the two photoset types and the video
  pack — at the shared 1000 px section cap. The image folder is the only type
  that is not stacked, so for it the section is the last thing in the column of
  the values its scan counted.
  runs the tool on whatever the user picked — a file or a folder, which is what
  the tool accepts — and writes `<release_dir>/<release_name>.torrent`. The
  output is passed as `--output`, because the tool's default is the source
  basename written in the working directory, which `ToolRunner` does not set.
  The file is an output, not a record: nothing is written to `release.json` or
  `images.json`, and a run writes over what is there, so when a release is
  opened again the file on disk is the only thing that says a run happened, and
  the section reports what it finds. The Private flag is the one thing the app
  does record for this feature, as `torrentPrivate`, because it is a choice the
  user makes rather than a result of a run, and its row is the first thing under
  the section title, because the flag is what the run is asked for. The file is
  the thing the flag describes, so when one is on disk the row shows what it
  states rather than what the record says; the record is what a run would write,
  so it is what the row shows when there is no file. The row is drawn only when
  the
  flag applies to something (rule 14): a source a run would hash, or a file
  whose
  flag it is. With neither the value belongs to no run and no file, so the row
  is
  not drawn at all rather than shown inactive. Reading the flag is the
  bencode read in `lib/service/torrent/torrent_file.dart`, and it is a read, not
  a change, so opening a release writes nothing. Changing the flag while a file
  is
  there is a run — `mkbrr modify` on that file — so the section asks first with
  a
  popup and runs only on the answer; a dismissed popup is not an agreement, the
  same rule as the close popup. The row is inactive while a run is going and
  when
  the file cannot be read, because a row cannot show a flag it has not read. The
  flag is part of the record, so the write is the editor's and the section
  reports the change to it, as the Message section does with the two flags it
  owns. With no file the value is only what a run would be asked for, so the
  write is a change and marks the tab dirty like a field does; with a file the
  run
  has already changed the thing the flag describes, so the record is written at
  once and the tab does not become dirty, because there is nothing left to save.
  With no source picked there is nothing to hash, so the title row has no action
  and the section says what has to happen first instead — "Pick a file first" or
  "Pick a folder first", which of the two is the release type's rule
  (`FieldList.sourceKind`), not something the section can know on its own. What
  a
  file that is already there says is still shown, because picking a source would
  not change it, so the placeholder is only what the section says when it has
  nothing else to say. The source is not state this section holds, and typing in
  the source row does not rebuild the editor, so the section registers its
  rebuild
  with the editor, which calls it when that row is written to (rule 3).
  The pick is its own notice for the same reason: the size check is asked for
  when a source is chosen — at a pick, and when a release is opened with a
  source already recorded — not at every keystroke, because a path typed one
  character at a time is not something the tool should be asked to walk once per
  character. The size check (`ai/torrents.md` §The size check) asks the tool for
  a plan, which is the same call with `--plan` and no output: the tool walks and
  filters the source as a run does and prints what the file would be instead of
  hashing and writing, so the size is known before a run that reads every byte.
  The first plan is the one a run would be built from; when its answer is over
  the tracker's maximum file size the piece length is raised one exponent at a
  time through the range `lib/service/torrent/piece_length.dart` states, and the
  search stops at the first answer the rules accept — that being the smallest
  length the app can be asked for, because the predicted size falls as the piece
  length rises. The acceptance rule and the range are pure functions over the
  answer and the rules, so they are testable without running the tool. What an
  answer is, and what a run is built from, is what the check gates: for a type
  it runs for, a run is not asked for without an accepted piece length, and
  Create is disabled for an answer the app cannot act on. Whether it runs at all
  is the release type's rule (`FieldList.checksTorrentSize`), and the image
  folder is the type it does not run for, so its run is built from the tracker's
  maximum alone, as it was before the check existed. A check has no bar, because
  a plan reports no progress: the line above the Create button — the estimate
  when the file fits, and the reason Create is disabled when nothing does — is
  the whole answer, and it is keyed to the source it was computed for, so it is
  not shown for another one. The refusal is drawn in the error colour, because
  it is the reason the button is disabled.
  The section shows what the tool reports while it works: the percentage, the
  rate in the bracket before it, and the time left in the pair after it, so
  `ToolRunner` has an optional `onOutput` callback; the wrapper reads those
  fields from the carriage-return-separated segments, because that is the tool's
  format, and the widget shows the bar and the two lines. The tool hashes pieces
  from every file at once, so it never names a current file and there is no name
  to show. Only a Linux binary is provided, so on the other systems the tool is
  reported as not present.
  Next to the path the section shows a link whose text is the release directory
  and which opens it in the file manager, through `FolderOpener`, the app's only
  use of `url_launcher`; a failure is shown as a message rather than swallowed.
- Below the Upload section is the Message section
  (`ai/description_template.md`) — the
  fourth column when there is room for four, otherwise the whole width below
  everything
  (§2): its title, the app signature checkbox, the screenshot layout option when
  the type has one, the Generate button below that row, the title line, and a large
  text box in a scrollable viewport capped at 1000 px high; the last two each have a copy
  button. The checkbox is on by default and decides whether the message ends
  with
  the app signature (`ai/description_template.md` §App signature). Its
  state is the release's, as `includeAppSignature` in `release.json`, so a
  release shows the same answer wherever the app is reopened, and changing it
  marks the record dirty like a field does. Only what
  there is to show is drawn: an empty title draws no row, and while nothing has
  been generated the
  section is its title row and the placeholder — the same shape the Screenshots
  section
  has when it has no images. The two flag rows are not drawn in that state
  (rule 14): before any image the message reads is uploaded there is no render,
  so the signature has nothing to be part of and a shape nothing to shape. They
  appear with the gate, and the values they show are unchanged by the rows not
  being drawn. The Generate button is drawn only once every image
  the message reads has been uploaded to the poster hoster: the message is made
  of
  those URLs, so before any upload there is nothing it could say, and the
  placeholder says what has to happen first instead. The title row with nothing
  on
  its right is the same row as one with an action. The check is per record — a
  record with no entry for the poster hoster is an upload that did not happen —
  and an empty manifest is nothing uploaded rather than all uploaded. It is a
  synchronous method on the controller, like the Upload section's
  `hasUploadableImages()`, because the widget asks while it builds. The run
  that writes images.json is the Upload section, so this one is updated only
  through the rebuild it registers with the editor (rule 3). The consequence is
  that a message can only be
  typed after something has been generated, because while the box is not drawn
  there is nowhere to type.
  The copy button for the box is at its top, level with the first line, not in
  its middle:
  `InputDecorator` centres a suffix icon in the input area whatever the
  decoration takes, so the field
  uses the suffix slot with its text aligned to the top instead. Clicking it
  reads the templates and the style for the tracker from the app bundle, builds
  the values they
  read (the fields as `release.json` writes them, the release record, and the
  image variables),
  renders the post text and the title, and writes them to `message.txt` and
  `title.txt` at the
  release directory root with no trailing newline. The section shows what the
  files contain when
  the release is opened. An edit in the box writes the file immediately, so the
  message is not
  part of the save and does not take part in the dirty flag. Regenerating
  replaces what is in the
  box: the render is the source of truth. The title is read-only, and a tracker
  without a title
  template produces an empty title rather than a failure. A type that has no
  title at all
  (`hasTitle` in `release_type.dart`) reads no title file, writes no
  `title.txt`, and the section
  draws no title line for it, because a row that holds nothing is noise — the
  same is true for a type
  that has a title while there is none, so the title line appears only when a
  title exists; the image folder
  is such a type (`ai/image_folder_upload.md` §6). A file the bundle does not
  have is read as absent rather
  than as a crash: the bundle reports a key it does not have with
  `FlutterError`, which is an
  `Error` and not an `Exception`, so `on Exception` alone lets a missing file
  escape as an
  unhandled exception in the running app.
  What the box shows is a render of the values the template reads, so a change
  to
  those values makes it no longer what a render would produce, and the section
  goes
  back to its placeholder: the title line and the box are cleared, and the two
  files
  go with them, because the files always match what the section shows. The two
  things
  that change the values are outside this widget — the form and the Upload
  section —
  so the editor tells it through a second plain callback the section registers,
  called
  from the single write path and from the end of an upload run (rule 3). A field
  is
  any field, including the ones the app fills, because the message reads the
  values
  and not the rows. The choice of the shape the block has goes through the same
  notice,
  because it is part of what a render would produce, the same as a field. An
  image is a
  change only when the run added a URL the message
  reads: a run that wrote nothing, and a generation run that wrote files without
  URLs,
  change what the render would produce by nothing, so neither clears the box.
  Nothing
  is cleared when there is nothing to clear, and the reset is silent — it is not
  an
  error, and the section is already the thing that shows the message; hand-typed
  text
  is lost with it. The rule is about the values a template reads rather than
  about a
  form, so it applies to every release type.
  The controller holds the values the last render read and says whether the
  current
  ones are still those: a generation records them only when the write succeeded,
  since
  a failed write leaves the box and the files as they were, and opening a
  section takes
  the values as they are then, because nothing says what generated the text it
  read
  from the files. `MessageStore.delete` removes one of the two files, and a file
  that
  is not there is not an error, because a reset removes files that may already
  be gone.
  A reset answers with `MessageCleared`, which reports nothing back because the
  widget
  has already cleared the box.
  The screenshot block is the one part of the message whose shape is not data —
  the
  spoiler wrapper, the item tags and the titles are written in
  `MessageController`: one spoiler
  per hoster holding the photos, screenshots and screenlist uploaded to it — a
  photo is an image in
  the post like a screenshot is — then the backup poster for
  the poster links on the other hosters. The images of a hoster are on one line
  with nothing
  between them, so the site renders them as one block.
  For the video pack the block groups per item as well, in one of the two shapes
  the release
  chooses with a row of radio buttons at the top of the Message section: the
  hoster's group with
  one group per item inside it, or the item's group with the hosters inside it.
  An item's group is
  titled with the file name, the duration, the resolution and the size, and
  holds the two stream
  lines before its images. The shape is stored on the release as
  `screenshotLayout`, and a file
  without the key reads as the first shape, so a release written before the
  choice existed is not
  an error. The row is drawn only for that type; the other types keep the flat
  block,
  because the two shapes name a video and they have no video to name. Choosing a
  shape is written
  through the editor's single write path,
  so it marks the tab dirty and sends the notice that clears the box with the
  two files: the choice
  is part of what a render would produce.
- Below the Message section is the Upload draft section
  (`ai/uploading_draft.md`),
  in whichever place that one is: the fourth column when there is room for four,
  the
  whole width otherwise (§2). It is the section that sends what the Message
  section
  shows, so it is drawn only for the four types whose field list has the parent
  forum
  — the single video, the two photoset types and the video pack — and not for
  the image
  folder, which has no title to send. Its row is the section's own, as the Stash
  row is
  the Stash section's (`ai/release_editor.md`), because the field is where the
  action is
  and the row and the button are read together. `parentForum` and `draftUrl` are
  the two
  names with no row of the form besides the scene link, and the only two no
  template
  reads, so writing one does not make a rendered message stale.
  What is drawn is what there is: with nothing generated the section says what
  has to
  happen first, and the parent forum row with the Upload button below it appear
  only when a message exists — the
  subject and the message a run sends are the two files the Message section
  owns, read with
  `MessageStore.loadSync`, not the text in the box. Whether a message exists is
  state that
  section changes, so this one registers its rebuild with the editor (rule 3).
  The file is state the same way, because another feature's run writes it, so a
  run that wrote a file tells the editor, which builds this section again and
  reads the gate again. A
  link the
  release already holds is shown even when the row is not: it is the result a
  run wrote, not
  something a reset takes away.
  The button is disabled while a run cannot be made, and its tooltip says which
  of the
  three is missing in the order a run needs them: the message first, then the
  two
  credentials, then the parent forum. The gate is the credentials rather than
  the cookie,
  because a run can obtain the cookie from them (`ai/pornolab_login.md` §1). The
  value is
  accepted only as a full URL on the site with an `f` parameter, because the
  request is
  built from the id in it; it is stored as the user wrote it, because a forum
  URL is not
  one shape — a subsite forum, a mirror, a URL with parameters — and the app
  cannot know
  which one was meant. The row shows the shape rule with the same words the
  form's rows
  use, and the words for a result are one set shared with the settings row,
  which is the
  exception to rule 13 recorded in §4, so the gate and the message cannot
  disagree.
  A run is not retried for a failure it cannot act on, and the app does not make
  a login from one: a run with nothing stored says where to make the login, and
  a
  cookie the site did not accept says what it was and where to log in again
  (`ai/pornolab_login.md` §7). The reason is the captcha: the site asks for one
  after a few login attempts from the same address, a login the app made on its
  own would use up the limit the user needs, and a run has no user to read an
  image. The one case a run acts on is a stored draft the site says is gone: the
  answer names what to do, so the run asks for a new draft once and the link it
  stores is the new one's (`ai/uploading_draft.md` §6).
  A run writes the link it gets back through the editor's single write path, so
  the tab
  becomes dirty and Ctrl+S saves it; the link is the result of the run, so there
  is no
  "draft saved" string, except the line for the run that had to make a new
  draft, which
  says why the link changed. A link the release already has is shown whenever it
  has one, even
  after the Message box was reset, following the Torrent section's precedent: a
  stored link
  is not something a reset takes away. Its text is the link and it opens the
  browser
  through `UrlOpener`; a failure is shown as a message rather than swallowed
  (rule 13).
  The copy button next to it copies the text: the same call the Message
  section's copy
  buttons make, and nothing is said when it works, as they do. The label above
  the link
  says what it is, because the link's text is the link itself. Both labels of
  this
  section are the words of the fields it owns, resolved through `fieldLabel` as
  the
  form's rows are, and the title names the tracker the draft goes to, because
  the app
  can talk to more than one.
- The Settings tab (`File` → `Settings`, `Icons.settings` in the tab strip) is a
  two-pane page:
  the section list on the left, the selected section on the right, with every
  field capped at
  400 px. General has the app language selector (System language / English /
  Русский). Releases is what the app does with a release it has not made yet:
  the default release directory, which is what the new-release wizard prefills
  its save path with, and the two flags a new release is built with — the
  torrent Private flag and the app signature line, both on by default, because
  that is the state the app has always created a release with. The folder button
  is on the same line as the field, to its right. The field is capped at the
  same 400 px as every other field on the page, so the row does not make it
  wider than the rest of the page; what the row does is put the two controls on
  one line when they fit and one control per line when they do not, because a
  field cannot show its label at a width the label does not fit in. The point
  where they stop fitting is what the two controls need, with the button's part
  measured from the label the app shows, so it moves with the language, as the
  login row's does. What this section holds are defaults, not rules: they are
  what a release the app has not made yet is built with, and a release that
  exists keeps what its own manifest holds, so changing a default here does not
  rewrite a release, and the editor, the Message section and the Torrent section
  still change the flags per release. Integration holds the credentials for
  external services, with one field each for StashDB, Postimages and the two
  PornoLab credentials. Which field is obscured is a flag on the field entry
  rather than a rule of the section: every entry here is stored in the
  credential store the same way, and the username is the one shown plainly. The
  two credential fields and the button that runs the login are one row. The
  row's fields are capped at the same 400 px as every other field on the page,
  so the row does not make a field wider than the rest of the page; what it does
  is put the three controls on one line when they fit and one control per line
  when they do not, because a field cannot show its label at a width the label
  does not fit in. The width where it stops is what the three controls need,
  with the button's part measured from the label the app shows, so it moves with
  the language. The fields are disabled while a session exists, because a
  credential cannot change during one. The button is Log in when no cookie is
  stored and Log out when one is, the second in the error colour the page
  already uses for a failed write. When an answer asks for a code the section
  shows the image the code is read from and a field for it, capped at the same
  400 px, and the same button sends what is typed; the code is not a stored
  value and is not committed as the fields are, because it belongs to the page
  that asked for it (`ai/pornolab_login.md` §3). The cookie a login gives is
  stored under the key `pornolabCookie`, and it is not a field the page draws:
  the value the user used to paste is not read any more, and nothing was
  migrated. Those values are not in `settings.json` — they live in the OS
  credential store (Keychain, Credential Manager, the Secret Service), which is
  per machine, so a fresh machine has no keys. When that store cannot be reached
  the section says what to enable and offers storing the values plainly in
  `settings.json`, marked as not recommended; a value is stored plainly only
  when the user allows it, and the field then says where the value is — once for
  the row rather than once for each field in it, because the note describes the
  row as a whole. The StashDB field is read by the Stash section and the
  Postimages field by the Upload section, which is what makes them real: the
  Upload section passes the Postimages value to the tool through the environment
  variable `UPTOODA_HOSTER_API_KEY`, only for the hosters whose script reads one
  (`ai/bundled_native_tools.md`), and the two credentials are what the login the
  app makes itself is built from. Settings are written as they change, so the
  settings tab has no dirty flag, is not part of Ctrl+S, and closes without the
  unsaved-changes popup. A text field commits on submit, when it loses focus,
  and when the tab closes: with no save step there is nothing that could hold
  unsaved text, so a field that still has text when the tab closes writes it.
  The language applies live, which is why `SettingsController` is a
  `ChangeNotifier` (see §4). The tab is opened once: the menu item selects the
  one already open, because settings are app-level and a second tab would show
  the same thing twice. Which section the settings tab shows is remembered
  while that tab is open, so coming back to it from another tab shows the
  section the user was on: the selection is the tab's state, not the page's,
  because the content area builds only the active tab and the page is thrown
  away on a switch. It is not stored in settings.json, because it is what the
  user was looking at and not a setting, and a settings tab that was closed
  shows the first section again, because the record the choice was on is gone.
- The app remembers the record it keeps of the window: the size it had, and
  whether it was maximized (`ai/doc.md` §7). It is the app's second app-level
  record and the only one with no page: nothing on the Settings page writes
  it, because the value is not something the app takes from a form — the
  window is what writes it. It is recorded at the points the app is told the
  window changed — its size, or its state — and at the point the app closes
  for real, which is the only moment the app knows what the window was for a
  whole run. The same record as the one already recorded is not written again.
  What the size half means is the size the user chose by dragging: a maximized
  window reports the size the desktop gave it, and the size a window has at
  the un-maximize is the one the desktop chose to restore it to, so neither
  changes the size and only the state is written. The case that cannot be kept
  is a record with nothing in it yet, where the size the window has is the
  only size there is. Position is not recorded, because a size is what the
  user chose by dragging and the app has one window. A write that fails is not
  reported: there is no widget left that could say it, so it shows up on the
  next run, as the file the runners read and as the record this feature
  compares against. The runners read the record before they create the window,
  so a window is created at the size and in the state the last run had rather
  than being resized to them after it appeared: the size a window is created
  with is what its toolkit says at creation, and a size asked for afterwards
  is a request the desktop may ignore, which is the difference between a
  window that opens at the remembered size and one that jumps to it. The app
  asks for a size at one point, the un-maximize, because on Linux nothing
  returns to the remembered size by itself (§7). A record that is not there is
  nothing, so a first run takes the size a runner starts with. The macOS
  runner does not read it (`lib/TODO.MD`).
- The Recent releases tab (`File` → `Recent releases`, `Icons.schedule` in the
  tab strip) is a table of
  the releases the app has opened, so the user can go back to one without
  picking the folder again
  (`ai/recent_releases.md`). It is opened at startup, as the first tab, and
  opened once like the
  settings tab, because the list is app-level and a second tab would show the
  same table twice. It
  holds nothing the user edits, so it has no dirty flag, is not part of Ctrl+S,
  and closes without the
  unsaved-changes popup. One entry per release directory, keyed by the path; the
  entry opened least
  recently leaves when the list reaches 50, and there is no per-row remove,
  because the cap is what
  decides what leaves. An entry is recorded by the open, create and save paths,
  and only when one of
  them succeeds. The dates are what the app read the last time it touched the
  release rather than a
  live read of `release.json`, because the table would otherwise be fifty file
  reads for one screen. Which column the
  table is ordered by is
  widget state, as the Video pack table's open rows are; the order the file
  lists is data and a sort
  does not rewrite it. An entry whose folder or `release.json` is not there is
  not shown, and it is dropped
  from the file as well when the tab opens, so a row always names a folder the
  app can open
  (`ai/recent_releases.md` §4). Clicking a row opens the release
  through the shared open
  flow, or focuses the editor tab already open for that directory: the
  single-instance rule the settings
  tab uses, applied per release, which is a change to the open flow — before it
  the same release could
  be in two tabs. The popup a failed row click shows has only Close, because the
  row names a folder the
  app has already read and there is nothing to choose again. The table also
  lists the immediate
  subdirectories of the default release directory that hold a `release.json`
  (`ai/recent_releases.md` §5).
  Those are not entries: nothing was read about them, so a row shows the name
  and the path and nothing
  else and nothing is written from them, and a folder that is in both is one row
  with the values the
  index holds, because the index is the record and the scan only says the folder
  is there. A directory
  that is not there reads as nothing found, as a store that cannot be reached,
  and the scan has no cap,
  because the 50 is a rule about the stored list rather than about what a folder
  holds.
- The System Check tab (`Help` → `System Check`, `Icons.monitor_heart` in the
  tab strip) is one row per native tool the app calls — ffmpeg, ffprobe, mtn,
  uptooda-cli, mkbrr — showing the version the tool reported, or the reason it
  could not be run. It is opened once, like the settings tab, because the check
  is app-level and a second tab would show the same list twice. The check runs
  when the tab opens and not again after that, because a tool does not become
  installed while the app is open; reopening the tab runs it again. The calls
  run at the same time and each result is reported through a callback as it
  arrives, so a tool that hangs does not hold up the rows of the tools that
  answered; a row shows a spinner until its own result arrives. That is the rule
  3 pattern for a controller that reports while it works, as the screenshot and
  upload controllers do, and the page keeps the results by tool name rather than
  by position, because they do not arrive in the order of the list. The version
  is the first line of the tool's output as the tool wrote it, so nothing is
  parsed per tool, and the arguments are the ones each wrapper names: `-version`
  for ffmpeg and ffprobe, `-v -P` for mtn (`--version` is not an option mtn
  accepts, and `-P` is on every call to mtn, because without it mtn pauses at
  the end of a run and does not exit on Windows), `--version` for uptooda-cli,
  `version` for mkbrr, because the bare command prints its banner and its usage
  without a version. mtn is the one tool
  whose version call does not exit 0: `-v` is verbose mode and a run with no
  input file is an error to it, so it prints the version to stderr and exits
  255; for that tool the line it printed is the result, since the exit code
  says nothing about the check, and a run that printed nothing is still reported
  as no output. A tool that cannot be started is shown as not found, and a run
  that failed, timed out or printed nothing is its own message, so the page
  reports what happened rather than guessing at a version.
  Tool names are proper nouns shown from `NativeTool.name`, as tracker names
  are, so they are not l10n keys. The results are widget state; the controller
  owns the tool list and the calls (rule 13), and the widget maps a result to
  localized text and to a status icon. The page is a two-column list with a
  header, drawn with the shapes the recent table already uses — the odd rows
  take the container colour — so it reads as a report rather than as a stack of
  lines. Its block is capped at 1200 px and centred in the tab, and the title
  is the page title style the release name uses, centred with the block; the
  text inside the table stays at the start. The page holds nothing the user
  edits, so it has no dirty flag, is not part of Ctrl+S, and closes without the
  unsaved-changes popup. Its calls are
  logged in the app data directory, because `ToolRunner` needs a directory per
  call and outside a release there is no release directory, and the store check
  writes its entry to the same place, because a check that is not a tool call
  has no release either.
- The credential store section of the page, drawn on Linux, is its own section
  rather than a sixth row, because the store is not one of the tools the app
  calls: the name column and its header are `Tool`, so a store row would sit
  under a header that does not name it, and its result is not one of the tool
  results — there is no version line, no exit code and no timeout here, only
  whether the store answered. It has its own name and its own result type, and
  it titles itself with `SectionTitle`, the row every section titles itself
  with, which the table does not use because its title is a page title. Its
  text is a localized string, as every user-visible string is, and only the
  tool names are proper nouns.
- The check the section makes writes a value under `systemCheckProbe` and
  deletes it again: it is the one thing the page writes to the store, so it
  reads no setting value and leaves the store as it found it. Writing is what
  shows the store answers, because nothing can be asked whether a store is
  running — every call to a store that is not there answers with an exception.
  The row shows only the state, the store is working or it is not available, and
  what the store answered with is not shown on the page, so the log is where the
  reason is read back: both outcomes are written as a `check` entry, which keeps
  the log a record of what the app checked rather than only of what failed, and
  names what was checked in the place that names a tool, as its request entries
  name the site.
- The section is drawn only on Linux, the platform this project targets (§1),
  and on another platform the check is not made, so nothing is written there.
  The platform is a flag the controller is given rather than one it reads, for
  the same reason `ToolLocator.isWindows` is a parameter: a rule that reads the
  platform can only be tested on the platform it reads. The check is made when
  the section is built, which is the same moment the page starts its calls, so
  it runs with them rather than after them, and its row is the mark as a spinner
  until the answer arrives, as a tool row is. The mark is the one in
  `status_mark.dart`, shared with the tool rows, so a check that answered and a
  check that is waiting read the same way in both, and which result is an error
  is decided by whoever draws the row, because the two kinds of check have
  different results. A failure is drawn with `colorScheme.error`, as an error
  row is.
- The two dropdowns' options are the enum values, `ReleaseType` and `Tracker`,
  so an option cannot exist without the field list and label behind it. A
  template is not required to create a release, so a type whose message is not
  implemented can still be chosen, and generating its message is what fails, not
  opening it. Every type has a template now, so nothing is refused for that
  reason; a photoset pack's post names the release as its field list states it
  rather than what each set has, because iteration over a list is not built
  (`ai/photoset_pack.md` §7). The labels are the display names:
  `releaseTypeLabel` for a type, `Tracker.displayName` for a tracker.

---

## 3. Layout

```
lib/
  main.dart entry point: reads `--dev`, which is what makes the app use
                              the mock hosters instead of the real ones
                              (`ai/upload_images.md`), and `--dev-tracker-stub`,
                              which is what makes the tracker client build its
                              requests and its links from the stub
                              (`ai/pornolab_upload.md` §10), and
                              `--unsafe-verbose-tracker-logging`, which decides
                              whether the plain text copy of the tracker's calls
                              is written at all (`ai/uploading_draft.md` §8). All
                              three are flags read here and nowhere else, before
                              the app is built, for the reason rule 10 gives;
                              then runApp(const App())
  app/app.dart App + AppRoot (MaterialApp, the theme, the l10n delegates,
                              the app locale) + TabsPage. Composition only:
  installs the
                              provider scope and places MainMenu + TabStrip +
  TabView.
                              AppRoot is the one place app.dart reads from the
  provider
                              scope, for the locale (see §4).
  app/app_providers.dart        Composition root: the whole object graph, one
                                provider entry per feature.
  app/app_info.dart appName and appVersion, the single source of truth
                                 for both, used by main.dart, app.dart and
                                 about.dart. The name is a proper noun and the
                                 version a number, so neither is an l10n key.
  feature/
    tab/
      tab_manager.dart          AppTab, AppTabKind, TabManager (ChangeNotifier).
                                addSettings(), addRecentReleases() and
                                addSystemCheck() open the app-level tabs, or
                                select the one already open; addReleaseEditor()
                                does the same per release directory, because one
                                release is one row of the recent list and one
                                tab. addCloneWizard(source) always adds a tab:
                                the clone feature is one release per resolution,
                                so the same source is cloned more than once and
                                two of its tabs are not the same thing.
      tab_strip.dart            TabStrip + _TabCard: the browser tab strip (no
                                press ripple; the hover tint is painted from the
                                card's own state so it follows the selection,
                                and only unselected cards get it; the middle
                                button closes a tab; the card icon is a
                                TrackerIcon for an editor tab, an IconData for a
                                wizard, which has no release yet — the clone
                                wizard has a source, but the release it will
  make
                                does not exist — so `Icons.new_releases` for the
                                new-release wizard and `Icons.content_copy` for
                                the clone wizard, `Icons.settings`
                                for the settings tab, Icons.schedule for the
                                recent releases tab, and Icons.monitor_heart for
                                the system check tab)
      tab_view.dart             TabView: content area for the active tab + empty
                                state. The page for the active tab is resolved
                                by switching on `AppTabKind`, including
                                `SystemCheckPage`. The clone wizard is given the
                                source its tab carries, which is the only thing
  a
                                clone tab holds. Keying the content by tab id is
                                why state that has to survive a switch is on the
                                tab record and not in the page: the page for a
                                tab is built only while that tab is active.
      tab_close_controller.dart TabCloseController: the side effects of closing
  a
                                  tab (select it, save its release, or close
  it);
                                  typed result, no listener, no context. A save
  that wrote the
                                  manifest also refreshes the recent entry with
  the date it
                                  stamped, because that date is what the recent
  table orders by
      tab_close.dart            the shared close flow: the three-option popup
                                for a dirty tab (Close without saving / Save and
                                close / Cancel), used by the strip, Ctrl-W, and
                                closing the app; the popup stays open and shows
                                the error when the write fails; tabTitle is
                                shared with the strip, and the system check tab
                                is named by the `systemCheck` key, as the other
                                app-level tabs are, and the two wizards by their
                                menu keys, because a wizard has no release to
  name
                                it
      app_shortcuts.dart        AppShortcuts: the app's Ctrl keys — Ctrl+N
                                creates a new release, Ctrl-O opens a release
                                through the shared open flow, Ctrl+S saves the
                                current tab through the shared save flow, Ctrl-W
                                closes the current tab through the shared close
                                flow. Placed by `AppRoot` in
                                `MaterialApp.builder`, so it is an ancestor of
                                every focus scope in the app and the keys reach
                                it from a popup route too; a widget that handles
                                a key itself is nearer in the focus chain, so it
                                keeps what it does.
      tab_navigation.dart TabNavigation: PageUp, PageDown, Home and End
                                move the page the content area shows — one page
                                height, or its top and its bottom, with the move
                                a browser's smooth scrolling makes, and a press
                                during a move starting from where the page is.
                                It owns the `ScrollController` the pages resolve
                                to (a deviation from rule 2 and rule 7, recorded
                                below) and asks for the inheritance on every
                                platform, which a desktop app needs. It is the
                                default focus of its subtree, because a key
                                reaches a handler only through the focus chain
                                and a page with nothing focusable has nothing
                                below it; it is not a stop for traversal. It
                                declines a key when a text input is focused or
                                when the key has a modifier, and it is not asked
                                at all when the focus is outside the content
                                area. It owns the node its keys are read
                                through, and a tap inside the content area that
                                no widget claims asks focus back for it; a tap
                                on a field is the field's, since the nearer
                                recognizer wins the arena. It is translucent,
                                because a gap between rows is part of the page.
      app_close.dart            AppCloseHandler: keeps the window open when the
                                close button is pressed (prevent-close), runs
                                the popup once per dirty tab, and closes the app
                                only if none is cancelled (window_manager). On
                                the answer that closes, it records the window
                                size through `WindowController` before the
                                window is destroyed, because that is the only
                                point at which the app knows what the window was
                                for a whole run (`ai/doc.md` §7)
    main_menu.dart              MenuBar: File (New Release, Open Release, Clone
                                Release, Save, Close tab, Settings, Recent
                                releases), Help
                                (System Check, About), with gray right-aligned
                                hotkey hints (Ctrl+N, Ctrl+O, Ctrl+S, Ctrl+W, 60
                                px minimum gap) drawn by `_itemLabel`. Settings,
                                Recent releases and System Check show no hint,
                                because there is no key for any of them. Save
                                acts on the selected tab and is disabled when it
                                is not an editor tab; Close tab is disabled when
                                no tab is open; Clone Release is enabled only
                                for a single-video editor tab, the only type the
                                feature covers. `saveCurrentTab` is the shared
                                save flow, used by the menu item and by Ctrl+S.
    main_menu_controller.dart   MainMenuController: dispatches menu commands,
                                including Save, which delegates the write to
                                `TabCloseController.saveTab`, Settings, Recent
                                releases and the System Check, which ask
                                TabManager to open or focus the app-level tab,
                                and the open commands, which record the release
                                they read before opening its tab. Recording is
                                the recent feature's side effect, so this only
                                puts it and the tab in the order the user sees:
                                the list first, then the tab. `onCloneRelease()`
                                asks `TabManager` for a clone tab for the
  release
                                the selected editor tab shows, and does nothing
                                for a tab the feature does not cover, so a call
                                from anywhere cannot open a wizard for a release
                                it has no rules for.
    about.dart                AboutPopup (AlertDialog shown with showDialog)
    tracker_icon.dart         trackerIconAssets (Tracker -> asset path) and
                              TrackerIcon, the widget that draws one at a given
                              size; shared by the wizard, the tab strip and the
                              editor. Renders `.svg` with flutter_svg and any
                              other extension with Image.asset, so PNG icons
  work
                              without changing call sites. Presentational only:
                              no state, so no controller.
    image_tile.dart ImageTile, the bordered box with a picture and its file name
                              centered under it, and the line naming the group
  the file is
                              from above that when the caller gives one. Shared
  by the
                              Screenshots, Photosets and Video pack sections,
  because they
                              show the same files the same way. With it
  `imageFromFile` and
                              `evictCachedImages`, the two halves of the rule in
                              AGENTS.md §5: the key that changes on each
  rewrite, and the
                              cache entry dropped for the path the app writes.
  The
                              generation counter stays each widget's own state,
  so it is
                              passed in rather than held here; the box height is
  a
                              parameter because the photoset packing sizes the
  box, not the
                              picture inside it. `fit` and `alignment` are the
  caller's,
                              because nothing is known about the picture before
  it is
                              decoded: the box is the caller's and the picture
  is fitted
                              into it. Presentational only: no state, so no
  controller.
    section_title.dart SectionTitle, the title row a section begins with: the
  title at the left
                              and the action that runs in that section at the
  right. Shared by the six
                              sections, because every section titles itself the
  same way and the button
                              that belongs to a section is the same shape in all
  of them. The row is as
                              tall as the action and the title is centred
  against it, because a button is
                              taller than the title text and the two read as one
  line only when their
                              centres align. The action is drawn at least
  `actionMinWidth` wide, so a
                              short label is the same shape as a longer one; it
  is the width of the
                              action, not each button inside it. Presentational
  only: no state, so no
                              controller; the gap below the row is the caller's,
  because the widget is
                              the row and not the section.
    section_layout.dart sectionMaxWidth, capSectionWidth, and popupMaxWidth, the
                              two shared widths §2 states: the maximum for
                              sections without page columns, and the maximum a
                              popup is capped at, which a popup is only made
                              wider than when the user asks. The helper caps and
                              left-aligns its child, leaving any unused width
                              outside. Screenshots caps only its controls;
                              Upload and Torrent cap the whole section.
                              Message is not capped yet.
    progress/
      run_kind.dart             The runs that report progress, named by what they do.
                                The key the state holds a run under and the name the
                                panel resolves its words from, so nothing here is text
                                a widget shows (rule 13). The generation runs are not
                                in it, because they report nothing
                                (`ai/progress_runs.md` §5).
      run_result.dart           How a run ended, from what the app knows, and
                                what the state holds while a run goes. Nothing
                                here is text a widget shows (rule 13); the words
                                for a finished run are the panel's keys, and the
                                colour of a block's line comes from the outcome
                                (`ai/progress_runs.md` §2, §3).
      progress_entry.dart        One run as the state holds it: what it is, on
                                which release, what it has reported, and how it
                                ended. Only what a run can report is here, so a
                                field is null when the run has nothing for it
                                and the drawing shows what exists. Equal to
                                what the same run reported before, so a report
                                that says the same numbers is not a change
                                (`ai/progress_runs.md` §2).
      progress_controller.dart   The runs the state holds, in the provider
                                scope. Keyed by the release and the run, plus
                                the part when a run has several; the order
                                entries were added in is what the panel draws,
                                and an entry is kept until the block that shows
                                it is closed. A `ChangeNotifier`, the fourth
                                Listenable, for the reason §4 gives; it owns
                                nothing but the runs and does no work of its
                                own — every entry is what a feature reported
                                (`ai/progress_runs.md` §1).
      progress_panel.dart        ProgressPanel, the block the rail draws at its
                                bottom: one block per run the release the tab
                                shows has, the rows `ai/progress_runs.md` §3
                                states, and nothing drawn when it has none.
                                Presentational only: no state, so no
                                controller; it resolves the words for what it
                                draws, as every widget does (rule 13), and its
                                close button asks the state to take its entry
                                out.
    progress_row.dart         ProgressRow, the row a section draws while one of
                              its runs is going: the bar and the count next to
                              it. Shared by the two widgets a photoset run is
                              asked from, the Image folder section and the Video
                              pack section, because all show a run the same way,
                              with the same bar the Upload section draws for
                              each hoster. Drawn only while a run is going, as
                              the Torrent section's progress is: before a run
                              there is nothing to show, and after one the
                              results the run produced are what the section
                              shows. The words for the count are per release
                              type, so the caller resolves them and passes what
                              they say; the two numbers are the shared runs state's
                              (`ai/progress_runs.md` §4). Presentational only: no state,
                              so no controller.
    pornolab_results.dart pornolabResultText, the words for a result the site
  gave. It is the
                              one mapping the settings row and the Upload draft
  section share, so
                              the same result cannot be said two ways; this is
  the exception to
                              rule 13, with `field_validation.dart` as the
  precedent for a shared
                              mapping. It is total over the result kinds,
  including the two a
                              field's own rule gives, which are unreachable from
  the settings page
                              because a login has no field to fail. The word for
  a login that
                              worked is not in this mapping, because only the
  settings page shows
                              it — a run has nothing to show for one, its
  success is the link it
                              was given — so that word is the page's own string.
                              `postFileText` is the same shape for a post: the
  words for what a post ended with are only the file, and the two cases are said
  apart, because the topic exists either way and the user needs to know which of
  the two the release has. The file is named by the path it was written at
  rather than by its name, because that path is what the record holds and a name
  alone would not say which folder the file is in.
    text_width.dart           measuredTextWidth(): the width a string needs at a
                              style. Two widgets decide where a row stops
                              fitting from it — the settings page's login row
                              and the editor's heading — so the measurement is
                              one function rather than a copy in each.
    release/
      release.dart              Release (name, directoryPath, tracker,
                                releaseType, source, fields, items, createdDate,
                                lastEditDate, includeAppSignature,
                                torrentPrivate) + ReleaseItem (path, type,
                                fields) + markEdited() + toJson() +
                                schemaVersion
      release_store.dart        ReleaseStore (create/load/save/touchLastEdit) +
                                the two exceptions. create() takes the two flags
                                as parameters rather than deciding them: the
                                store writes what it is given, which is the
                                settings' defaults for a release made through
                                the wizard and the source's own flags for a
                                clone
      release_open_controller.dart sealed ReleaseOpenResult + openRelease(),
  which opens the
                                picker at the default release directory the
  widget gives it,
                                and openPath(), the same load for a folder the
  recent list
                                names with no picker, so a row click reports a
  failure the
                                same way the menu item does
      release_open_flow.dart       The shared Open Release flow: pick -> load ->
                                error popup (Close / Choose another folder),
                                used by the menu item and by Ctrl-O. For a
  recent row the
                                popup has only Close, because the row names a
  folder the
                                app has already read and there is nothing to
  choose again.
      release_wizard_controller.dart   wizard state, name validation, create().
                                       The default save path and the two flags a
                                       new release is built with are passed in
                                       from the settings by the widget rather
                                       than looked up here, so a release is
                                       created with the values it was given. A
                                       create that succeeded is recorded in the
                                       recent list, as an open is.
      release_wizard.dart wizard form UI (selects use DropdownMenuFormField)
      clone_wizard_controller.dart   clone state: the fields the copy takes, the
                                     poster state, the default save path, and
                                     create(). The name rules are the
  new-release
                                     wizard's plus one: the name must differ
  from
                                     the source's, because two releases with the
                                     same name are two rows of the recent list
  that
                                     cannot be told apart. A create that
  succeeded
                                     is recorded in the recent list, as an open
  is;
                                     a copy that failed removes the folder the
                                     create made, so a half-copied release is
  not
                                     left behind.
      clone_wizard.dart clone form UI: the source it names, the name and
                                     the folder it prefills, and the warning the
                                     poster state decides
      release_fields.dart FieldValues, the field value model keyed by field
  name, + FieldSpec
                                 and FieldList, the per-type field lists behind
  one model + the
                                 values a new release starts with + the marker
  for the fields the
                                 app fills + the item types + the field names
  with no form row
                                 (`sceneUrl`, the four names the Upload
  draft feature stores (`parentForum`, `draftUrl`, `topicUrl`,
  `trackerTorrentFile`), the one whose value is a path, recorded relative to the
  release directory (`ai/release_structure.md` §2), and a video
  pack's
  item fields until
                                 the per-item form exists) + the marker for a
  field no template
                                 reads, which is what decides whether writing
  one sends the notice
                                 that clears the Message box + the marker for a
  field a clone does
                                 not copy, because a run wrote it + the item
  boundary the scan is
                                 given per type + whether a name is in a list,
  so a value for a
                                 type that does not have it is not written +
  whether a field may be
                                 empty when a message is generated, and which
  type states its rules
                                 at all + the marker for whether the size check
                                 runs for the type, which is what says whether
                                 the section asks for a plan and gates its
                                 button on the answer, as the labels the widgets
                                 resolve through
  AppLocalizations,
                                 per type where a name is worded differently
      field_validation.dart the value rules a field list states, as a pure
  function over the
                                 list and the values: a required field with no
  value, and the shape
                                 a value must have — the date, and the parent
  forum URL the request
                                 is built from. Answers with field names rather
  than text,
                                 writes nothing and shows nothing.
  fieldProblemText is the words for
                                 a problem, from the words fieldLabel gives the
  name, and both
                                 widgets that report one use it, so a problem
  cannot be said two
                                 ways. fieldProblem is the rule for one field,
  which is what a
                                 section that owns its row asks for: the shape
  is its gate, and the
                                 required set of its type is not known
      tag_sort.dart             the order a tag line is put in, as a pure rule
                               over the value: the parts between the commas,
                               the spaces around a part and an empty part
                               dropped, in alphabetical order and joined as
                               the app writes a tag line, a tag already in
                               the line written once. Writes nothing and shows
                               nothing; the link under the tag row calls it and
                               writes the answer through the single write path.
      release_type.dart ReleaseType, the release types the app knows: the enum
  value is the
                                technical name, so the manifest value, the
  template file name and
                                the field list key are the same string +
  releaseTypeLabel, the one
                                place a type becomes an AppLocalizations key, as
  fieldLabel is for
                                a field name, + hasTitle, the per-type rule for
  whether a type has
                                a post title at all + the order, which is the
  order the wizard
                                lists the types, because its option list is
  ReleaseType.values
      tracker.dart Tracker, the trackers the app knows: the enum value is the
  technical
                                name, so the manifest value and the template
  folder are the same
                                string + displayName, what the app shows in
  every language, so it
                                is not an AppLocalizations key
      file_size.dart            the size field's display: the stored byte count
                                as `9.5 GiB (10737418240 bytes)`, and the human
  form alone
                                for a fixed-width cell, as the Video pack
  table's size
                                column shows it
      release_editor_controller.dart editor state: the field values, the shape
  of the
                                screenshot block, the source and the item it
                                is, the dirty flag, save(), the flag write
  paths: the
                                change path for a value with no file, and the
  write path for a
                                flag whose file a run changed, which writes the
  manifest and does
                                not mark the tab dirty, probeMovieFile(), the
  thumbnail
                                path and writing it, the poster record and its
  path, the
                                format check, writing and removing a poster, and
  a poster
                                from a pasted link
                                + the two openers the heading's three buttons
                                call, and the three opens: the link the record
                                holds, the path it holds joined with the release
                                directory, and the folder that path is in
      release_editor.dart      editor UI: the title with the tracker and
                               release-type badges after it, the field form
                               built from the release type's field list, in as
                               many columns of at least 430 px as the window has
                               room for, for the type that is not stacked; the
                               types that are stacked use the fixed two columns,
                               and their sections are kept whole below the form,
                               in the order the navigation lists them, which is
                               also the rail the stacked types draw (`ai/doc.md`
                               §2). Each form column is titled by what its rows
                               are: the image folder titles the column of the
                               values its scan counted and not its poster
                               column, and a stacked form titles only the shared
                               Release Info header above its two columns — with
                               the scene row at the top of the left column, the
                               source row and the poster box, Ctrl+S saves, the
                               sections the type has, the Source folder section
                               for the types whose source is a folder, and the
                               photoset feature as its three parts, where the
                               list of sets is drawn only for the pack
                               (`ai/picking.md` §7) — the Stash row is drawn for
                               the types whose field list names the scene link,
                               single video and the single photoset; the
                               Screenshots section is single-video only, the
                               Photosets feature is the two photoset types', the
                               Video pack section is the video pack's and the
                               Image folder section is the image folder type's,
                               and the Upload draft section is the four types
                               whose field list has the parent forum, because it
                               is the section that sends what the Message
                               section shows — the single write path the
                               sections use for the values they do not write
                               themselves, which is how the two draft names are
                               written, the notice it passes to the section that
                               gates on whether a message exists, the function
                               the Screenshots and Video pack sections call when
                               a generation run ends, and the same notice the
                               poster path calls when a poster is written or
                               removed, because the poster is a record in
                               images.json and the Upload section shows what
                               that file holds: without it a poster added after
                               a generation is not counted, and one removed is
                               still counted. Those sections cannot see each
                               other and the widget that places both is where
                               they meet, and the source row label, which is per
                               type because a folder with videos is a different
                               thing to pick than a folder with photosets. A row
                               shows the words for a problem the last generation
                               refused, and only a row the user can type into
                               shows it: the rows the app fills are not
                               something the user can fix here. The problems
                               reach this widget from the Message section
                               through a plain callback, because the section
                               cannot mark a row it does not build (rule 3). A
                               column is empty for a type with no field the user
                               writes, so the image folder form is the poster
                               box and the right column. The three buttons the
                               heading row has open what a post recorded: the
                               link the record holds, the path it holds joined
                               with the release directory, and the folder that
                               path is in. Each is drawn disabled while the
                               record has no value for it, and the row puts them
                               at its right edge when its parts fit and on the
                               line below when they do not, the point measured
                               with `text_width.dart` above. screenshots/
      images.dart ImageKind + ImageRecord (the item it belongs to, the kind, the
                                file path relative to the release directory, the
                                photo-hosting urls per hoster and per URL type)
  +
                                ImagesManifest, the contents of images.json as
  one flat
                                record list, in the order the file lists them +
                                generatedImageKinds, the kinds a generation run
  writes, so a run that
                                regenerates replaces only those and never a
  poster or a copied photo,
                                and primaryPoster(), the first poster record,
  which is the one with
                                no item — the rule is the manifest's, because
  order is data, so the
                                editor and the clone feature read it through
  this rather than each
                                keeping its own copy, and `withItem`, the same
  record with a
                                different item: the item path is the ID the
  records link to, so the
                                records that point at a converted item move with
  it (`ai/photoset_pack.md` §11)
      images_store.dart ImagesStore (load/loadSync/save) for images.json at
                                the release directory root; a missing or
  unreadable
                                file reads as an empty manifest
      screenshots_controller.dart ScreenshotsController: the item it works on,
  the records its run's
                                files become as it writes them — reported
  through a
                                callback the widget passes in, so a frame can be
  shown
                                before the run ends — writing images.json for
  that item,
                                and the stamp. The generation rules are the
  service's,
                                so this is the thin half: a service reports
  files, and a
                                record is a file plus the item it belongs to.
                                `imagesFor(item)` is what the section shows: the
  records
                                of this item whose files are on disk.
  `aspectRatio(path)` is the
                                ratio a tile is laid out at, read from the
  header of the file the
                                section shows, or null for one whose header
  cannot be read. Typed
                                result, no
                                listener, no context
      screenshots_section.dart ScreenshotsSection: the title, the Generate
  button below the slider, the slider (3-20; the minimum is the section's, not
  the generation's, and the Video pack section allows 0) for the count. The shared
  1000 px cap limits the controls, not the full-width image grid. The label and
  count stay on the same row, and generated images are a masonry in as many
  columns as the section width fits, with each tile capped at 500 px, packed by
  the shared `masonryPositions` with the screenlist first, so it is the top of
  the left column, and with the span capped at 1 so each frame stays in one
  column. The label area is measured at the current text scale, including its
  4 px gap, so scaled text does not overflow the bottom of the tiles.
  With no item it shows the
                                placeholder saying to select a video first and
  shows no controls. It shows the
                                records of the item plus the ones the run in
  progress has reported, so a frame
                                appears as it is written rather than when the
  run ends, and it calls the
                                function the editor passed it when a run ends,
  because the count the Upload
                                section shows reads the records. The tiles are
  the shared `ImageTile`, each at
                                the shape its file reports, so nothing is
  cropped, and the gap is
                                between the columns as well as between the rows.
    photosets/
      photosets_controller.dart PhotosetController: runs the scan with the item
                                boundary its type has, records the items it
                                found and the per-item counts, and returns the
                                values the scan counted for the editor's single
                                write path, kept to the names the type's field
                                list has; typed result, no listener, no context.
                                What the scan could not read is written to the
                                app's log here, one entry per photo or a
                                container, in the order the scan read them: the
                                page names the photo, and a name is not a
                                reason, so the log is where a run is read back
                                from. Nothing is written for what was read
                                (`ai/photoset_pack.md` §4).
                                Copies the photos the rule picked into the
                                release and records them as `kind: photo`,
                                replacing the records this run writes
                                (`ai/picking.md` §7), and returns the count it
                                wrote as a value for the same write path,
                                because nothing in the feature shows a list of
                                counts (`ai/picking.md` §7). The name a set is
                                shown by is the shared rule in
                                `display_name.dart`, and it is the name the
                                folder the copied photos are written under
                                (`ai/photoset_pack.md` §2). `aspectRatio()`
                                is the ratio a tile is laid out at, from the
                                header of the file shown. The scan and the pick
                                report what they have done through a callback
                                the widget passes, so the controller records an
                                item as the scan reads it and reports a photo as
                                it copies it (`ScanProgress` from the service,
                                `CopyProgress` here, shared with the Image
                                folder controller); the count is what the run
                                wrote, so a photo it could not write does not
                                move it, and a run that copied nothing returns 0
                                (`ai/picking.md` §7). The run writes a preview
                                thumbnail beside each photo it copies, for both
                                photoset types, and the name rule, the 800 px
                                cap, the skip for a photo already within it, and
                                the path a tile resolves when that file is on
                                disk and the photo when it is not are here
                                (`ai/picking.md` §8). The conversion is a
                                controller's write as well: it records the item
                                paths the run moved, because a converted item has
                                the name the form it became says it has, and the
                                records that point at an item move with it
                                (`ai/photoset_pack.md` §11,
                                `ai/release_structure.md` §4). It marks the tab
                                for those writes, and writes what the run could
                                not do to the log as the scan does; there is
                                nothing to hand to the editor's write path,
                                because a run counts the same photos.
      photoset_group.dart      PhotosetState: the observable state the three
                               parts read — the controller they all use, the
                               generation the pictures are keyed with, the
                               records the run in progress has written, what
                               each run reports, the direction a conversion was
                               asked for while that run is going, because the run
                               empties the folder that answer is read from
                               (`ai/photoset_pack.md` §11), the scan a pick needs,
                               and the
                               editor's write path and the notice a run sends,
                               both given to it by the editor when it builds it.
                               It is not a widget's counter, because the drawing
                               helpers read the same state, the controller comes
                               from the app's dependency injection, and the runs
                               are shown in more than one widget, so the state
                               is the object the three are given (`AGENTS.md`
                               §5). It is a `ChangeNotifier` for that same
                               reason, which is the agreed exception to rule 3:
                               the controller still owns no `Listenable`, and
                               the state does no work of its own — every run it
                               holds is the controller's, and it keeps only what
                               the controller reports. What a run wrote is
                               recorded here as the run reports it, so the cache
                               is emptied for the photo and for its thumbnail,
                               and the generation moves at that moment rather
                               than at the end of the run; the records are
                               cleared when the run ends, because from then on
                               the manifest is what the widgets read
                               (`ai/picking.md` §7). Also the button a run's
                               widget draws, since the three runs are in three
                               different widgets — the scan's action is the
                               Source folder section's, the pick's is the one
                               showing the pictures', and the conversion's is
                               the list of sets' — drawn at the shared action
                               width at the left of its row rather than
                               stretched to the width the section gives it
                               (`ai/doc.md` §2), and the strings resolved per
                               type: the words naming the list of sets and the
                               two columns its lines draw, all null for the type
                               that has no list, the two lines a run's progress
                               is said with, and the labels of the strategy
                               choice. The title of the section showing the
                               pictures is not one of these, because it is the
                               shared word the app uses for a release's pictures
                               and is the same for both types. And one set as
                               the feature lays it out. The tile, which draws
                               the run's thumbnail when its file is on disk and
                               the photo when it is not, while the key it is
                               placed by and the name under it stay the photo's
                               (`ai/picking.md` §8); the one grid shape, and the
                               four numbers the grid is built from: the width a
                               portrait's column is, the width a landscape's is,
                               which is the number of columns a landscape spans,
                               and the widest a column of the grid may be
                               stretched to, twice the portrait width, because a
                               zone capped at the columns its photos need cannot
                               always use the space it is given. Also the zones
                               the grid is drawn as, for both types: the photos
                               of one kind with the columns that kind gets and
                               the column the zone starts at, so each kind is
                               packed inside its own columns and the drawing
                               places the zones side by side (`ai/picking.md`
                               §7). The numbers are here because a private
                               helper in one file cannot be read from the other.
                               Reading the sets as the feature lays them out is
                               `photosetGroups`, which reads the manifest once
                               for the whole list rather than once per set,
                               because a run rebuilds the list for every set it
                               has already read, and it merges the records the
                               run in progress has reported with the manifest's
                               (`ai/picking.md` §7).
      photoset_list_section.dart PhotosetListSection: the list of sets as its
                                 own section, placed for the pack only, since a
                                 single photoset is one set and the words a list
                                 would need are null for it. It is placed
                                 between the Source folder section and the
                                 section showing the pictures, in the order the
                                 rail lists it, and it draws at the width the
                                 page gives, as the section showing the pictures
                                 does (`ai/doc.md` §2, `ai/picking.md` §7). The
                                 title it gives itself, the row naming its two
                                 columns, and one
                                 line per set the scan read, tinted as the two
                                 tables tint their rows (`ai/video_pack.md` §5).
                                 A header is not drawn above an empty list, so
                                 what the section says when it has read nothing
                                 takes its place, and a list with nothing to
                                 name does not title itself either. A line is
                                 keyed by the item's path rather than by the
                                 display name, because two items whose names
                                 collide are still two sets, and a set appears
                                 as the scan reads it rather than when the run
                                 ends. The run that fills it is asked for from
                                 the Source folder section, and it reads the
                                 state the whole feature shares
                                 (`ai/picking.md` §7, `ai/photoset_pack.md` §4).
                                 The one control it draws is the Convert row,
                                 between the row naming its columns and the
                                 lines, because that is where a pack is read as
                                 a list of sets and the conversion is the work
                                 on the whole list (`ai/photoset_pack.md` §11).
                                 Its label is the words for the direction, which
                                 is what the entries are on disk rather than a
                                 rule of the release type, so it is not one of
                                 the strings resolved per type; a pack with
                                 nothing on disk draws no row at all, and a pack
                                 that mixes the two states that there is nothing
                                 to choose (rule 14). The row is kept for the run
                                 it started, because that run empties the folder
                                 the direction is read from, so while it works
                                 the row draws from what that run was asked for
                                 (`ai/photoset_pack.md` §11). What a run could
                                 not do is reported here, by the widget that asked
                                 for it (rule 13). Keyed `photosetListSection` and
                                 `photosetListHeader`, the row
                                 `photosetConvertRow` with its button
                                 `photosetConvertButton` and its progress row
                                 `photosetConvertProgress`, and a line is
                                 `('setLine', path)`.
      photoset_scan_action.dart PhotosetScanAction: the action at the end of the
                                Source folder section for the two photoset
                                types, below the values the run writes, because
                                a run belongs with what it counted and the
                                folder it reads is the path row the form has for
                                every type (`ai/picking.md` §7, `ai/doc.md` §2).
                                The button, and the row the scan reports on
                                while it is going: keyed `photosetScanAction`,
                                `photosetScanButton` and `photosetScanProgress`.
                                It is not a section of its own, so it is capped
                                with the values the same section draws, and the
                                button is drawn at the shared action width, at
                                the left of its row rather than the width the
                                cap gives it (`ai/doc.md` §2). What the run read
                                is drawn by the other two parts, and what it
                                could not read is reported here as a
                                message, by the widget that asked for the run,
                                since a state object cannot name one (rule 13).
      photoset_section.dart    PhotosetSection: the section showing the picked
                               photos, the same widget for both types, placed
                               below the form at the width the page gives, in
                               the order the navigation lists it (`ai/doc.md`
                               §2): its title row — the title is the shared word
                               the app uses for a release's pictures, and the
                                Pick button is the first row below it, at the
                                width a title-row action is drawn at and at the
                                left of the row, rather than the title row's
                                action, because this section's layout puts its
                                button under its label (`ai/doc.md` §2). Then
                                the row its own run reports on, then the photos
                                as the grid this feature fits from the two
                                widths it gives, split by kind. The lines naming
                                the sets are another widget's, so this reads the
                                same groups only for the grid (`ai/picking.md`
                                §7).
                               Pick is disabled until a scan has run, because
                               what the popup opens with is what the scan read:
                               the value is the number the rule's curve gives
                               for the total, and a section that has not scanned
                               has no total. Pick opens the popup
                               (`ai/picking.md` §7) — the extremes checkbox, the
                               choice of strategy, and the slider for the count
                               — and the run happens on the popup's answer, so
                               Cancel and any other dismissal run nothing, as
                               the close popup is not an agreement (`ai/doc.md`
                               §2). The values are the popup's own widget state,
                               opened at the rule's on every open rather than
                               remembered from the last popup, and the count can
                               only be raised because its minimum is the value
                               it opens at, and only as far as the smaller of
                               the cap and what the pack has. At or below the
                               rule's minimum the two are the same number, so
                               there is nothing to move and the count row is not
                               drawn (`ai/picking.md` §1). The choice of
                               strategy is drawn only for the type that has one:
                               for a single photoset both answers give the same
                               picks, so the strings for the choice are null
                               there and no row is drawn
                               (`ai/single_photoset.md` §6). The popup's strings
                               are resolved per type, as the strings this
                               feature resolves are. The popup is keyed
                               `pickOptionsDialog`, `pickExtremesRow`,
                               `pickExtremesCheckbox`, `pickStrategy` with one
                               radio per strategy, `pickCountRow`,
                               `pickCountSlider`, `pickCancel` and
                               `pickConfirmButton`. The section is keyed
                               `photosetSection`, the grid `photosetGrid`, and
                               the tiles `photoTile` by the path each is shown
                               from. The rows the feature used to draw are form
                               rows and are the Source folder section's, where
                               the scan is asked for as well (`ai/doc.md` §2).
                               What the pick could not do is reported here as a
                               message, by the widget that asked for the run,
                               since a state object cannot name one (rule 13).
                               While its run is going the section draws the
                               shared `ProgressRow` with the count it has
                               reached, keyed `photosetPickProgress`, below the
                               Pick button. The values its runs counted are
                               handed to the editor's write path at the end of a
                               run, through the callbacks the state was given
                               when the editor built it, because no part of the
                               feature writes a field itself. Re-picking writes
                               the same names, so a tile is keyed with the
                               generation the state carries, which moves on each
                               photo the run writes and empties the cache for
                               the file it wrote (`AGENTS.md` §5), and the
                               widgets build again when that state reports what
                               a run wrote, so a picture resolves against the
                               emptied cache.
      video_pack_controller.dart VideoPackController: runs the scan, records the
  items it
                                  found and the values the probe reported for
  each,
                                  returns the values the scan counted for the
  editor's
                                  write path, and reads the items back for the
  section.
                                  Runs the generation service for every item,
  reports
                                  each record as its file is written so the
  section can
                                  show a frame before the run ends, and writes
                                  images.json once for the whole run;
  `imagesFor(item)`
                                  is what the table's two flag columns read.
  `aspectRatio(path)` reads the image header for the open row's tile layout.
  Typed
                                  result, no listener, no context. Copies
  nothing,
                                  because a video pack copies nothing into the
  release
                                  (`ai/video_pack.md` §2); what it writes is the
                                  manifest and the stamp for the files the run
  wrote
      video_pack_section.dart     VideoPackSection: the title, the Number of
                                  screenshots slider (0-20), the Scan and
                                  Generate buttons below the slider at the
                                  shared 1000 px controls cap; the videos as a
                                  table with one row each, and what the two runs
                                  could not do, listed by name. Nothing is shown
                                  before a scan, because opening a release is a
                                  read and changes nothing; a release opened
                                  from a manifest shows the items it recorded. A
                                  row shows the name, the size, the duration,
                                  and the two flags the generation writes, and
                                  clicking it shows the values the row does not,
                                  and the images the run wrote for that item as
                                  one grid capped at 500 px at their own ratios,
                                  with the screenlist as its first tile so a
                                  frame can share its row, built only for the
                                  row that is open. It shows the records of the
                                  item plus the ones the run in progress has
                                  reported, so a frame appears as it is written,
                                  and it calls the function the editor passed it
                                  when a run ends, because the count the Upload
                                  section shows reads the records. The value
                                  columns are right-aligned and a header follows
                                  its own column, and every other row is tinted
                                  so the table reads as bands, with the padding
                                  that makes a band read as a band; the tint is
                                  the row's, so it covers the detail as well,
                                  and it is on the row's own `Material` because
                                  the hover highlight is painted on the canvas
                                  of the nearest `Material` ancestor
                                  (`ai/video_pack.md` §5) Draws the shared
                                  progress row for its scan, below its title
                                  row, as the photoset feature's scan action
                                  does at the end of the Source folder section
                                  (`ai/picking.md` §7), and the table during a
                                  scan is the items reported so far: a row is
                                  drawn as its item is reported, so a video
                                  shows before the run ends. image_folder/
      image_folder_controller.dart ImageFolderController: runs the scan with the
  source as the item,
                                    copies every image it counted into the
  release in filename order and
                                    records them as `kind: photo` for that item,
  writes images.json, stamps the
                                    last edit for a run that copied, and returns
  the values the scan counted for
                                    the editor's single write path, kept to the
  names the type's field list has.
                                    Reports the files it did not count, because
  the reader reports nothing it
                                    skipped (`ai/image_folder_upload.md` §3).
  Typed result, no listener, no
                                    context. No provider entry: the widget
  builds its own controller from the
                                    scope, as the other sections do. The item is
  recorded as the scan
                                    reads it, and each image is reported as it
  is copied through the
                                    callback the widget passes, so the section
  shows an image when its
                                    file is written rather than when the run
  ends; the count is what the
                                    run copied, so an image it could not copy
  does not move it
                                    (`ai/image_folder_upload.md` §5).
      image_folder_section.dart ImageFolderSection: the title row with the Scan
  button at the right, the
                                    images as a masonry, the count line, and
  what the run could not take
                                    reported as a message. No Pick button
                                    and no slider, because for this type the
  scan and the copy are the same
                                    action and the number is what the folder
  contains. The tiles are the shared
                                    `ImageTile`, at the box height the packing
  worked out for each image, with a
                                    key that changes on each run because a
  re-scan writes the same names
                                    (`AGENTS.md` §5). While the run is going the
  section draws the shared
                                    progress row with the count it has reached,
  and the images shown are
                                    the records it has copied so far, so a tile
  appears when its file is
                                    written (`ai/image_folder_upload.md` §5);
  the row is not drawn after
                                    the run, and then the manifest is what the
  section reads. The row
                                    is keyed `imageFolderCopyProgress`, as the
  section's other parts
                                    are keyed.
    upload/
      hosters.dart the hoster registry: the names `--server` takes, in the
                                order the section lists them, each with its icon
  asset and
                                the settings service whose value its script
  reads. Two
                                lists, the real hosters and the mock ones that
  call
                                `testing-tools/test-hoster/`, chosen between
  by the
                                `--dev` flag `main()` sets. The mock hosters
  have no icon
                                asset, so they are drawn with the placeholder
      hoster_icon.dart the icon for one hoster as `Image.asset`, with a neutral
                                placeholder when the asset is not there
      upload_controller.dart UploadController: the skip rule, one image at a
  time per
                                hoster with the hosters running at the same
  time, the state
                                the bars show read from images.json, the
  progress reports
                                through a callback the widget passes in, writing
  images.json
                                after each upload, and the environment a call
  gets — only
                                for a hoster whose script reads a credential;
  typed result,
                                no listener, no context
      upload_section.dart UploadSection: the title row, with the Upload button
  below the hoster progress bars. The section is capped at the shared 1000 px
  width. The
                                hoster list with checkboxes (every
                                hoster checked at first, inactive for a hoster
                                whose credential is missing, with a tooltip
  saying
                                where to set it), and a
                                progress bar for every hoster, drawn from the
                                state read when the section is opened. Until the
                                release has both a poster and a screenshot there
                                is nothing it could upload, so the section shows
                                the placeholder saying what has to happen first
                                instead of the list, and that condition is read
                                again with the counters. The
                                counters are read again when a generation run
                                ends: the section registers its rebuild with the
                                editor, which calls it, because the count is the
                                count the release has and the two sections
  cannot
                                see each other; a run here ends by calling the
                                editor's notice, which rebuilds every registered
                                section, this one included
                                drawn from the state read when the section is
  opened
    torrent/
      torrent_controller.dart   TorrentController: the paths — the
                                source as the user picked it, and
                                `<release name>.torrent` in the release
                                directory — and the call, with the progress
                                reported through a callback the widget passes
                                in; typed result, no listener, no context.
                                The file is an output, not a record, so
                                nothing is written to images.json or
                                release.json and a run writes over what is
                                there. It also says whether the file is already
                                on disk — a synchronous check, because the
                                widget asks while it builds, the same way the
                                poster box asks for its file — and opens the
                                folder through FolderOpener for the link the
                                section shows. The flag is read through
                                service/torrent/torrent_file.dart, and the
  modify
                                call is given the file the app writes, so the
  one
                                the run changes is the one the section shows.
                                The calls read the store at the point of the
                                call and pass the maximum piece length as the
                                rules answer with it for the release's tracker;
                                the conversion to 2^n is the wrapper's, so the
                                controller passes the byte count, and no rule is
                                passed as nothing. A file the reader rejects
                                gates a call, so its result is the case the
                                reader states. The size check is the plan call:
                                the first answer is the one a run would be built
                                from, and when the rules refuse it the piece
                                length is raised through the range
                                service/torrent/piece_length.dart states,
                                stopping at the first answer they accept. The
                                results are one shared set for a check and a
                                run, because the gate and the tool's failure are
                                the same rule for both: the case the reader
                                states, the tool's answer, the accepted piece
                                length, and the refusal. A run is built from the
                                answer the check gave for the source it was
                                asked for; an answer that is not an accepted
                                piece length is not a run, and for a type the
                                check does not run for the run is built from the
                                maximum alone.
      torrent_section.dart      the title, the Private flag checkbox row under
                                it, then the progress bar and the percentage,
                                the rate and the time left as the tool reports
                                them, then what the run ended with, then the
                                size check's line, and the Create button as the
                                last thing in the section, below the lines,
                                capped at the shared 1000 px section cap. The
                                bar is drawn only once a run has
                                started, because before a run there is nothing
                                to show; the percentage and the outcome are
                                widget state, because the app records nothing
                                for the file and the section is the only place
                                the run's outcome exists. A release opened
                                again can already have the file, so the section
                                says what it finds before any run. The path it
                                shows is a link that opens the release folder,
                                and a failure to open it is said rather than
                                swallowed. The outcome is said in the section
                                rather than in a snackbar, because the section
                                is already the thing that shows the run. With no
                                source picked the title row has no action and
  the
                                section says what has to be picked first, the
                                wording decided by the release type's
  sourceKind;
                                what a file already on disk says is still shown,
                                so the placeholder only stands for the case
  where
                                there is nothing else to say. The source is not
                                state this section holds, so it registers its
                                rebuild with the editor, which calls it when
  that
                                row is written to. The pick is its own notice,
                                because the size check is asked for at a pick
                                and at the section opening with a source already
                                recorded, not at every keystroke. The check's
                                answer is widget state too, keyed by the path it
                                was computed for, so it is not shown for a
                                different source. A check has no bar, because a
                                plan reports no progress: the line at the end of
                                the section is the whole answer — the estimate
                                when the file the source would make fits, and
                                the reason Create is disabled when no piece
                                length can make one that fits. The refusal is
                                the error colour, because it is the reason the
                                button is disabled; a plan the tool could not
                                answer is the plain line a run's failure is,
                                because it is not a rule the app applied but a
                                size it does not know. The flag row shows what
                                the
                                file states when one is on disk, and the value
                                in release.json only when there is none, as the
                                file is what the flag describes. The row is not
                                drawn when there is neither a source nor a file
                                (rule 14), because with neither nothing can use
                                the value. Changing it
                                while a file is there is a run, so the section
                                asks first and runs only on the answer, and a
                                dismissed popup is not an agreement. The row is
                                inactive while a run is going and when the file
                                cannot be read, as a row cannot show a flag it
                                has not read. The flag is in the record, so the
                                write is the editor's: the section reports the
                                change path for a value with no file, and the
                                write path for a flag whose file a run changed
                                there: then there is nothing left to save. A run
                                that wrote a file tells the editor at the end of
                                it, because the Upload draft section's publish
                                action is gated on the file being there, and the
                                gate is read while that section builds. It is
                                also where the words for a config problem are:
                                the reader states which case a file can fail to
                                be, and the section maps each case to its words
                                and shows them in the error popup, capped at
                                1000 px as the other popups are, not as a line
                                in the section, because no run happened and
                                there is no bar a line could belong to, and the
                                fix is a change the user makes to the file (rule
                                13). Nothing is kept after the popup is closed.
                                No dirty flag of its own, not part of Ctrl+S
    message/
      message_store.dart MessageStore (load/loadSync/save/delete) for the two
                                text files the section owns — message.txt and
                                title.txt — at the release directory root, with
  no
                                trailing newline. A file that is not there is
  not an
                                error, because a reset removes files that may
  already
                                be gone
      screenshot_layout.dart ScreenshotLayout: the two shapes the block can
  have, by
                                hoster or by item. It is stored on the release,
  in
                                `release.json`, because `message.txt` holds a
  block built
                                with one of the two, so a release opened again
  shows the
                                shape its post was written with. Only the type
  with more
                                than one item can choose, and a file without the
  key reads
                                as the shape the block has always had
      message_controller.dart MessageController: builds the values the template
  reads, and the values it builds
                                from them: the resolution line, and the
  formats as the post lists them,
                                nothing when every format is jpg, and nothing
  when neither end was written
                                (`ai/description_template.md` §Variables), the
                                screenshot block, in the shape the release chose
  or the flat block
                                for the types that cannot group, the list of
   sets for the
                                type that has one, and the app signature block
   when the release
                                asks for it, calls the renderer,
  writes both
                                files; typed result, no listener, no context.
  Says whether every
                                image the message reads has been uploaded to the
                                poster hoster — a synchronous check, because the
                                widget asks while it builds. Validates the
  fields
                                before it reads anything, so a release that
  cannot
                                say what the template reads is a typed result
  with
                                the field names rather than a render. Holds the
  values
                                the last render read and says whether the
  current ones
                                are still those, which is what a reset is
  decided from:
                                a generation records them only when the write
  succeeded,
                                and opening a section takes the values as they
  are then,
                                because nothing says what generated the text it
  read from
                                the files. Removes the two files for a reset and
  answers
                                with `MessageCleared`, which reports nothing
  back
      message_section.dart MessageSection: the title, the app signature checkbox,
  the screenshot layout option when present, the Generate button below that row,
  the title line, and a large text box in a scrollable viewport capped at 1000 px
  high, showing
                                the post text, each with a copy button. The
  checkbox row is drawn first,
                                and the row of radio buttons that chooses the
  shape of the block is drawn
                                before the title line, for the type that can
  choose, and only while
                                 the generation gate is open (rule 14): before
  an upload there is no
                                 render for either flag to affect, and both show
  what the
                                release holds and both are part of
  `release.json`, so the section reports
                                them to the editor, which is the widget with the
  write path. The radio
                                row is a `RadioGroup` with `Radio` children,
  because `Radio`'s own `groupValue`
                                and `onChanged` are deprecated in the Flutter
  version this project uses.
                                The
                                button for the box is at its top rather than in
  its middle, through
                                the decoration's suffix slot with the text
  aligned to the top, because
                                a suffix icon is centred by `InputDecorator`.
  Only what there is to show
                                is drawn: no title line while there is no title,
  and the placeholder
                                instead of the box while nothing has been
  generated; the button in the
                                title row is drawn only when every image the
  message
                                reads is uploaded to the poster hoster, and the
                                placeholder says what has to happen first while
  it is
                                not. That is state the Upload section changes,
  so
                                this one registers its rebuild with the editor.
  The
                                title line is drawn only for a type that has a
  title
                                (`hasTitle`). A generation refused by validation
  is
                                shown as one line per problem, in the order the
  field
                                list lists the fields, with the words the name
  has,
                                because the controller answers with names rather
  than
                                text. The same problems are given to the editor,
                                which is the widget that builds the rows and
                                marks the ones the user can type into, because
                                a section cannot mark a row it does not build
                                (rule 3). What the box shows is a render of the
  values
                                the template reads, so a change to them makes it
  stale
                                and the section goes back to its placeholder,
  taking the
                                two files with it, because the files always
  match what the
                                section shows. The form and the Upload section
  are outside
                                this widget, so the notices reach it, and the
  Upload draft
                                section that gates on whether a message exists,
  through plain
                                callbacks it registers with the editor: the
  single field
                                write path and the end of an upload run, and the
  notice this
                                widget itself calls when the box changes — a
  generation, a
                                reset, or an edit the user typed. A field is any
                                field, including the ones the app fills; an
  image is a
                                change only when the run added a URL the message
  reads.
                                The reset is silent, and nothing is cleared when
  there is
                                nothing to clear
    draft/
      draft_controller.dart DraftController: the two text files the Message
  section owns are
                                what a run sends, so the box is not read; the
  shape rule for the one
                                field this feature owns, asked for that field
  rather than for the
                                whole list, because the required set of its type
  is not known and
                                the URL shape is the gate whatever the type is;
  and the run, with
                                the same checks the widget gates the button on,
  so a run is not
                                reached with a value they refuse. Typed result,
  no listener, no
                                context. It holds nothing that can change while
  the app is running
                                except the settings feature it is given: the
  cookie is read from it
                                per call, and a run does not log in — the login
  is the settings
                                page's action, because the site asks for a
  captcha after a few
                                logins and the app cannot read one
  (`ai/pornolab_login.md` §7). The second action is the post
  (`ai/pornolab_upload.md`): the same checks with the file added, in the order
  a run can be missing them. The file a post carries is the one the app's own
  run wrote, so its name is read through service/torrent/torrent_path.dart
  rather than written again here.
      draft_section.dart DraftSection: the title row with the Publish action, the
                                parent forum row with the Upload button below it,
                                and the link the release holds
  as a link that
                                opens the browser. Only what there is to show is
  drawn: the row and
                                the button only when a message exists, and the
  placeholder in place
                                of the row while nothing has been generated; a
  link the release
                                already holds is still shown, because it is what
  a run wrote. The
                                button is disabled while a run cannot be made
  and its tooltip says
                                which of the four is missing, in the order a
  run needs them: the
                                message, a stored cookie, the forum, and — for
  the publish action, the
                                only one that needs it — a file to send. The row
  shows the shape rule
                                with the words the form's rows use, and the
  words for a result are
                                the mapping the settings page reads them from
  too (§4), so the gate
                                and the message cannot disagree. What a run said
  is shown as text,
                                including the line for the run that had to make
  a new draft, because
                                the link the release holds changed and the user
  cannot see why
                                otherwise; a run that updated the stored draft
  says nothing. The link
                                the site answered with is written through the
  editor's
                                single write path, because this section has the
  field and the editor
                                is the widget with the write path (rule 3). The
  link is also copied:
                                the copy button next to it is the same call the
  Message section's
                                copy buttons make, and nothing is said when it
  works, as they do.
                                The label above the link says what it is,
  because the link's text is
                                the link itself, and both labels of this section
  are resolved
                                through `fieldLabel` as the form's rows are. It
  reads the settings
                                feature through the provider, because the gate
  is the credentials
                                rather than the cookie. The publish button is
  drawn only for a release with a stored draft link, and not for one that
  already has a topic, because a second post would be a second topic for the
  same text. Its popup names the forum and the title the post is made from, and
  is capped at `popupMaxWidth`, the width §2 names for popups, so a title longer
  than the cap is lines rather than a popup as wide as the window. Its confirm
  is gated by a checkbox whose words
  are the user's own statement about the draft: that it has been verified and is
  to be uploaded unchanged. The result cannot be taken back, so the answer is
  asked for as an agreement rather than as a click, and a dismissed popup is not
  one. The row shows the name the site
  gives for the forum the value names — what a page said, so widget state
  and nothing stored — and nothing is asked for a value the shape rule
  refuses. A post says the file, because that is the part of a run the link
  cannot show (`ai/pornolab_upload.md` §8). A gate that is read while the
  section builds is read again only when the editor builds it, so the section
  registers its rebuild for the message and for the file: the file is what a
  Torrent run ends by telling the editor about (rule 3).
    settings/
      settings.dart               AppLanguage + SettingsField + Settings (the
                                  app language, the default release directory,
                                  the two release defaults, the plain-storage
                                  flag, the values stored plainly) + toJson() —
                                  the app's first app-level state — plus
                                  resolveUserPath, for a stored path that starts
                                  with ~; it takes the path context as a
                                  parameter, because the context is what decides
                                  the separator and a rule that reads the
                                  platform can only be tested on the platform it
                                  reads
                                  SettingsSection is the sections the page has,
  in
                                  the order its left side lists them. It is not
                                  private to the page, because the section a
                                  settings tab shows is the tab's state, held on
                                  the `AppTab` record, so the selection is still
                                  there when the user comes back to the tab from
                                  another one.
                                  SettingsField is the fields the Integration
                                  section has, named by the key the credential
                                  store uses, with the flag that says which of
                                  them the page obscures: a display rule, not a
                                  storage rule, because every entry is stored
                                  the same way and the username is the one shown
                                  plainly. `pornolabCookieKey` is the key the
                                  cookie a login gives is written under; it is
                                  not a field, so nothing on the page writes it
      settings_store.dart SettingsStore (load/save) for settings.json in the app
  data
                                  directory; a missing or unreadable file reads
  as the defaults.
                                  The directory is a constructor parameter as a
  function, because
                                  path_provider is async and a store builds no
  dependency of its
                                  own
      secret_store.dart SecretStore (readAll/write/delete) for the OS credential
  store,
                                  plus PluginSecretStore over the plugin. It is
  an interface because
                                  the plugin is a method channel and cannot be
  exercised in a test,
                                  so the settings feature is tested against a
  fake
      settings_controller.dart    SettingsController (ChangeNotifier): the
                                  settings, the locale the app is given, the
                                  default directory with ~ expanded with the
                                  path context it is given, the values the
                                  Integration section shows, load() at startup,
                                  setLanguage(), setDefaultReleaseDirectory(),
                                  setDefaultTorrentPrivate(),
                                  setDefaultIncludeAppSignature(),
                                  setAllowPlainSecrets() and setSecret() writing
                                  immediately; typed result. setSecret() takes a
                                  key rather than a field, because a field is
                                  what the page draws and a key is what the
                                  store holds. It is the second Listenable in
                                  the app (see §4). It is also the feature that
                                  owns the login, because the login is a call
                                  and the value it obtains is a stored value: it
                                  takes the client and the app directory as
                                  constructor parameters, login() writes the
                                  cookie the answer gives under
                                  `pornolabCookieKey`, and `cookie` is what a
                                  run reads. login() takes the captcha and the
                                  code; a run calls it with neither, which is
                                  the shape the first login is, because a run
                                  has no user to read an image. It is the first
                                  controller another controller depends on (see
                                  §4)
      settings_page.dart          SettingsPage: the section list on the left and
                                  the selected section on the right, with every
                                  field capped at 400 px. Which section is
                                  shown is the tab's state, read from the
                                  `AppTab` record and written back through
                                  `TabManager`, the way the editor reports its
                                  dirty flag: the content area builds only the
                                  active tab, so the page is thrown away on a
                                  switch and a value it held itself would not
                                  be there when the user comes back; the page
                                  is given the tab id for that. The sections
                                  are private widgets of this page because they
                                  share its controller. The page owns the field
                                  controllers and their focus nodes, and commits
                                  a field on submit, on focus loss, and when it
                                  is disposed, which is what closing the tab
                                  does. Releases is the default release
                                  directory and the two release defaults as
                                  checkbox rows, and the checkbox row is one
                                  helper the page's three checkboxes share, so a
                                  checkbox is drawn the same way wherever it is
                                  on the page. The folder button is to the right
                                  of the field, and the two rows on the page
                                  treat width the same way: a field is capped at
                                  the same 400 px as every other field on the
                                  page, and a row puts its controls on one line
                                  when they fit and one control per line when
                                  they do not, because a field cannot show its
                                  label at a width the label does not fit in, so
                                  where a row stops fitting is what its controls
                                  need measured from the labels the app shows,
                                  which moves with the language, measured with
                                  the shared helper `text_width.dart`, the same
                                  one the editor's heading uses for its three
                                  buttons. The Integration
                                  section obscures a field from the flag on its
                                  entry rather than masking every field in its
                                  loop, and the two credentials and the button
                                  that runs the login are one row. The row's
                                  fields are capped at the same 400 px as every
                                  other field on the page, so the row does not
                                  make a field wider than the rest of it; what
                                  the row does is put the three controls on one
                                  line when they fit and one control per line
                                  when they do not, because a field cannot show
                                  its label at a width the label does not fit
                                  in. The button's width is measured, so the
                                  point where the three stop fitting is that
                                  point in the language the app is in. The
                                  button is Log in when no cookie is stored and
                                  Log out when one is, in the error colour; it
                                  is disabled while a credential is empty or a
                                  call runs, and the fields are disabled while a
                                  session exists. The page rebuilds when a
                                  field's text changes, because whether the
                                  button can be pressed is read from the fields,
                                  and when the controller changes, because a
                                  login a run made is a change the row has to
                                  show. The note that says where a value lives
                                  is emitted once for the row rather than once
                                  per field. The outcome of the last login is
                                  said next to the row, in the colour that says
                                  which it was: the error colour the page
                                  already uses for a value that was not written,
                                  and a green for a login that worked. The green
                                  is the only colour in the app that is not the
                                  theme's, because `ColorScheme` has no success
                                  role. The words for a failure are the set the
                                  two features share; the word for a login that
                                  worked is this page's, because a run has
                                  nothing to show for one — its success is the
                                  link it was given. The space says the outcome
                                  of the last action, so a logout takes the word
                                  away. When the answer asks for a code the page
                                  shows it: the word, the image the code is read
                                  from, and a field for the code capped at the
                                  same 400 px as the other fields. The same
                                  button is the second half of the login, so it
                                  is gated on the code as well, because a login
                                  with an empty code is the same answer again
                                  and there is nothing to send. The code is not
                                  a stored value and is not committed as the
                                  fields are: it belongs to the page that asked
                                  for it, so a new captcha is a new code and the
                                  text typed for the previous one is cleared. A
                                  captcha is widget state, like the outcome the
                                  row shows is, and is kept only for the answer
                                  that asked for it — logging out cannot be
                                  showing one, because the button is Log out
                                  only when a cookie is stored and an answer
                                  that asks for a code stores none. The image is
                                  shown from its URL and not stored anywhere;
                                  each captcha is a different URL, so the
                                  widget's key changes on its own and the rule
                                  in §5 about an image rewritten under the same
                                  name does not apply here
    recent_releases/
      recent_releases.dart RecentRelease (the directory path as the key, the
  technical
                                        names, the source, the three dates) +
  RecentReleases (the entry
                                        list, the record rule, the cap) + the
  date comparison and the
                                        sort, which stays pure because the
  comparator it is given is
                                        what the widget builds for a localized
  column + the display
                                        names for a stored tracker and type, or
  the string the file
                                        holds when the app does not know them +
  the row the scan found,
                                        which has nothing but the path because
  nothing was read about it
      recent_releases_store.dart RecentReleasesStore (load/save) for
  recent_releases.json in the
                                        app data directory; a missing or
  unreadable file reads as an
                                        empty list. The directory is a
  constructor parameter as a
                                        function, for the same reason
  SettingsStore's is
      recent_releases_controller.dart RecentReleasesController (ChangeNotifier):
  the list, the record
                                        rule, the check that drops the entries
  whose folders are not there, the scan
                                        of the default release directory, the
  merged view the table draws, the
                                        startup read and the tab it opens as
  the first tab; the third Listenable
                                        in the app (see §4). Writes as the list
  changes, so the tab has no
                                        dirty flag, and a failed write is a flag
  the page shows as a line
      recent_releases_page.dart RecentReleasesPage: the table, one row per entry
  or found
                                        folder, with the header that sorts.
  Which column and which
                                        direction are widget state, as the Video
  pack table's open rows
                                        are; a column that was not the sorted
  one starts in its natural
                                        direction. The rows are drawn in the
  sorted order and the order
                                        the file lists is not changed. The rows
  scroll inside the tab
                                        while the header stays fixed, because
  the header is the control
                                        the table is sorted through and the list
  can be longer than the
                                        tab (the scan has no cap); the
  write-failure line stays outside
                                        the scroll so it is always visible. Only
  a folder the check found is drawn
                                        as a row; a row click goes through the
  shared open flow. It asks for the
                                        check that drops the entries whose
  folders are not there and the scan
                                        when it opens, and passes the default
  directory to the scan
    window/
      window_record.dart        WindowRecord (the size the window had at the
                                end of a run, and whether it was maximized) —
                                the app's record of what the window was
                                (`ai/doc.md` §7) — + encode() and decode() for
                                the line the format is + the rule that a line
                                no reader can read is read as nothing
      window_record_store.dart  WindowRecordStore (load/save) for
                                `window_size.txt` in the app data directory; a
                                missing or unreadable file reads as nothing.
                                The app is the only writer: the Linux and
                                Windows runners read the same line, so the
                                rules are the format's, not the store's, and
                                this class does the file and not the
                                interpretation. The directory is a constructor
                                parameter as a function, for the same reason
                                SettingsStore's is
      window_size.dart          WindowSize, the size half of the record, with
                                the rule about what a size is; the two halves
                                of the record mean different things (see §7)
      window_gateway.dart       WindowGateway (currentRecord(), requestSize(),
                                addEventListener()) + PluginWindowGateway over
                                window_manager + WindowEvent, what changed
                                about the window: its size, its state, or that
                                the app is closing. It is an interface because
                                the plugin is a method channel and cannot be
                                exercised in a test, the same reason
                                SecretStore is one; the instance is read at the
                                composition root. The record is applied by the
                                runners before the window exists, so the app
                                reads the window and is told when it changes,
                                and asks for a size only at the un-maximize
                                (see §7)
                                record the window is and write it when the app
                                can store it and it is not the record already
                                recorded. At the un-maximize the window is then
                                asked for the size the record holds. Typed
                                result, no state, no context, no widget, not a
                                Listenable (see §4). It is called from the
                                flow, the only place that knows the app is
                                closing for real, and from the window's events,
                                which the composition root registers on it
    stashdb/
      stash_controller.dart StashController: the scene ID from what the user
  pasted, the
                                  request, which form field each value goes
  into for the type it is given, so the values offered are the names that type's
  field list has, the URL the domain
                                  is read from and the domain its host gives or
  the bundled mapping
                                  has, the title with the site number cut off
  every occurrence of
                                  it, the values the import changed rather than
  copied as what was
                                  done to them and as the parts the app keeps
  and the parts it cuts,
                                  the canonical scene URL from the scene ID, the
  poster, and the file
                                  the popup shows the poster from; typed result,
  no listener, no
                                  context. The values are read asynchronously
  because the mapping is
                                  an asset the app reads; the notes are not,
  because the mapping
                                  changes a value rather than which URL a value
  came from.
      stash_section.dart StashSection: the row that is the scene link field —
  the URL or
                                  ID input with the Fetch button — and the popup
  a successful fetch
                                  shows, with each value and its checkbox and
  Cancel and Apply; the
                                  popup owns the selection while it is open, and
  the poster row
                                  shows its link with the image below it, at the
  width the row has
                                  and 240 px tall, from the file the controller
  writes. Below the
                                  poster it has the "Import notes" subsection,
  titled with
                                  `SectionTitle` like every section, where each
  value the import
                                  changed is the message that says what was done
  to it followed by
                                  the value with the parts it cut struck
  through; a note has no
                                  checkbox because it is not something to apply,
  and its key
                                  includes its place in the list because the
  same field can have one
                                  note per studio. The values are not there on
  the first frame,
                                  because the mapping is an asset the app reads,
  and the popup shows
                                  them when the read completes. The row owns the
  focus of its input and takes it
                                  back when the popup closes, so the save key
  reaches the editor
                                  again. Writes the fields through the editor's
  single write path,
                                  the poster through its poster path, and the
  scene URL field on its
                                  own
    system_check/
      system_check_controller.dart SystemCheckController: the tools the app
                                   calls, in the order the page lists them, each
                                   with the version call its wrapper names — the
                                   one place the tools are named, so a new
                                   wrapper is added here and the page needs no
                                   change, because it draws one row per entry;
                                   typed result, no listener, no context. It is
                                   a provider entry because the check is
                                   app-level. The app data directory is given as
                                   a function, for the same reason
                                   SettingsStore's is: ToolRunner needs a
                                   directory per call, and outside a release
                                   there is no release directory. mtn is the one
                                   exception in the mapping: its version call
                                   prints to stderr and exits 255, so for that
                                   tool the line it printed is the result, and
                                   the exit code is not a failure of the check.
                                   The calls run at the same time and each
  result
                                   is passed to a callback the page gives it, so
                                   a tool that hangs does not hold up the rows
  of
                                   the tools that answered. The store check is
                                   not one of these calls, because it is not a
                                   call to a tool: it is its own method with its
                                   own result type. The store, the log, and the
                                   platform flag are given to it as parameters,
                                   so the check and the branch the page draws it
                                   on are testable on one machine
      system_check_page.dart    SystemCheckPage: its title, then a header and
                                one row per tool, showing the version the tool
                                reported or the reason it could not be run. The
                                title is the page title style the release name
                                uses, not `SectionTitle`, because that is the
                                row every section titles itself with. The block
                                is capped at 1200 px and centred in the tab, the
                                title with it; the text inside the table stays
                                at the start. The check runs when the page opens
                                and the results are its own widget state, kept
  by
                                tool name rather than by position, because the
                                results arrive in the order the tools answer,
  not
                                the order of the list. A row whose result has
  not
                                come back yet shows the tool name and a spinner
                                in the icon column, so the row keeps the shape
  it
                                has when the result arrives, and each row
  updates
                                as its own result arrives rather than waiting
  for
                                the others. An error row is drawn with
                                colorScheme.error. Tool names are shown from
                                NativeTool.name, not from l10n keys. The name
                                column is a fixed width, because the names are
                                short and the same in every row, and the odd
                                rows take surfaceContainerHigh as the recent
                                table does. A status icon is the state at a
                                glance: a check for a tool that reported a
                                version, the same mark for each reason, taken
                                from status_mark.dart so the tool rows and the
                                store section show one shape. Below the table
                                the page draws the credential store section, and
                                only when the platform flag it was given says
                                Linux: the page decides nothing about that check
                                but whether it is drawn, because the section
                                makes the call itself
      secret_store_section.dart  SecretStoreSection: the section the page draws
                                on Linux — its title row, then the state the
                                check ended with. It is a section rather than a
                                row of the table because the store is not a
                                tool, so it has its own name, its own result
                                type, and its own title row. The check is made
                                when the section is built, the result is its own
                                widget state, and the row is the shared mark as
                                a spinner until the answer arrives. A failure is
                                drawn with colorScheme.error, as an error row
                                is. It holds nothing the user edits, so it is
                                not part of Ctrl+S and closes without the
                                unsaved-changes popup, as the page does
      status_mark.dart           StatusMark: the mark a check row begins with,
                                the icon for a result that has come back or the
                                spinner for one that has not. The tool rows and
                                the store section draw it, so the cell and the
                                sizes are one place rather than the same numbers
                                written out twice. Which result is an error is
                                decided by the caller, because the two kinds of
                                check have different results
  service/
    fonts/
      font_store.dart FontStore: the font the app ships, written into the app
  data
                                directory so the tool can open it by path
                                (`ai/bundled_native_tools.md`). libgd resolves a
  font name
                                only through fontconfig's own configuration, the
  one that
                                names the system font directories, so the tool
  is given a
                                path. The font is written once: a file whose
  length
                                already matches the asset is left alone, so a
  run that
                                generates screenlists does not rewrite 170 KB
  for every
                                video. Only the weight the tool draws with is
  written; the
                                app's own text gets the same font from the asset
  bundle.
                                `fontPath()` is what a tool call needs: the path
  of the
                                file. The asset bundle and the app data
  directory are
                                constructor parameters, so the service reads no
  static.
    images/
      image_dimensions.dart ImageDimensions + readImageDimensions(): the
  dimensions a photo
                                reports, read from its header — JPEG's
  start-of-frame marker,
                                PNG's IHDR, WebP's chunks — without decoding the
  image, and the
                                photo extension list that is the same set of
  formats. The header
                                bytes come through a function rather than a
  path, so a file and an
                                archive entry read through the same format
  dispatch.
                                The header is read forward, so the walk takes
                                only the bytes its markers reach, not the whole
                                photo; the walk is written for both paths,
                                paths, because one of them cannot await. What it
                                answers with is the dimensions, or the reason
                                there are none, because a photo whose header
                                cannot be read is counted either way, and the
                                reason is what the log records
                                (`ai/photoset_pack.md` §4). The cases the reader
                                can name without an exception are named
                                separately, because they are not the same
                                problem: the header is not a format it
                                understands, its fields are not complete in the
                                bytes it was given, or the photo ended before
                                its frame marker — the only case the walk can
                                reach, and the only one that says the photo
                                itself is broken. A read that could not happen
                                is recorded as the exception reported it.
                                readImageDimensionsSync() is the same header
  read synchronously, so
                                a widget can lay a grid out while it builds —
  the same reason
                                ImagesStore.loadSync exists. `area` is what the
  extremes
                                are compared by, and `isLandscape` is the shape
  the
                                dimensions give, which is what a resolution
  field states
                                (`ai/photoset_pack.md` §3). Neither is the
  grid's 1.2
                                line, which decides which zone a tile is in
                                (`ai/picking.md` §7).
      masonry.dart minColumnWidth and columnGap: the column width the page is
  built
                                from and the gap between its columns, shared
  because a section
                                drawn as the page's columns has to draw exactly
  those
                                (`ai/picking.md` §7). `photoColumnCount()` is as
  many columns as
                                fit at the width it is given, and
  `photoColumnWidth()` is the
                                share of the space, so the space is used up
  rather than leaving a
                                strip at the right narrower than a column; the
  share may be
                                bounded by a maximum the caller gives, which is
  what a zone
                                capped at its photos needs, and then the width
  past the bound is
                                left at the right. `photoSpanCount()` is the
  number of columns a
                                landscape takes, the number that makes it as
  wide as the
                                landscape width it is given, because a grid can
  only be a whole
                                number of columns wide. `isLandscape()` is the
  line the placement
                                and the counts of each kind share, so they agree
  on what a zone
                                is, and a photo whose header could not be read
  is the square the
                                drawing lays it out as.
  `photoZoneColumnCounts()` is the columns
                                each zone of the grid gets, for both photoset
  types, from the
                                two counts: a kind
                                with no photos has none, a kind with photos has
  at least one
                                column and never more than its photos need, and
  what the two
                                minimums do not take is shared in proportion to
  the counts, with
                                a zone already at its need giving its share to
  the other. A
                                landscape zone is given whole spans, since a
  photo of that kind
                                cannot be placed in one column, so a column the
  rounding leaves
                                over is not one it can use: `wholeSpanCount()`
  is the number it
                                can, and the odd column goes to the other kind,
  or is not
                                counted when neither can take it, so the width
  is shared out
                                among the columns that are. It returns nothing
  when the space
                                cannot hold a column of both kinds, which is the
  case where the
                                grid is not split.
                                pictureHeight() and tileHeight() are what a tile
  takes in a
                                column of a given width, tileHeight with the gap
  that is its own
                                padding. `masonryPositions()`: the placement for
  a grid of
                                columns of equal width — each photo goes to the
  columns that are
                                highest at the point it is added, ties to the
  lower index, and
                                the order is the order the source gives. A photo
  at or above
                                `landscapeSpanRatio` spans as many columns as
  the caller allows,
                                and a span starts where all of its columns are
  free, so the
                                others keep a gap. The Screenshots grid asks for
  a span of one,
                                because every file there is a frame at the same
  ratio and spans
                                would make the grid one column. Heights are in
  pixels, because a
                                tile is its image plus the lines under it, so
  the placement does
                                depend on the column width. Pure, and tested on
  its own.
      tool_locator.dart         ToolLocator: where a tool's executable is — the
                                app bundle first, then PATH. A tool with a
                                bundle directory and no path fallback is
                                bundled-only, so a system install of it is not
                                used; one with the fallback is read from PATH
                                when the bundle has nothing there. A file in the
                                bundle is accepted on the same terms as one on
                                PATH: the execute bits. On Windows the name with
                                the `.exe` extension is tried first, because
                                that is what an executable there is named as.
                                `NativeTool` says which case a tool is: the
                                name, the optional bundle directory, and the
                                optional path fallback. The PATH and the
                                platform are constructor parameters, so the rule
                                can be tested on either platform.
      tool_runner.dart          ToolRunner: the only code that runs an external
                                process, + the typed ToolRunResult. It reads the
  output
                                as it arrives, writes every line to the tool
  log, stops a
                                call at the window it was given — 60s by
  default, or the
                                one the call asks for, which mkbrr does — and
  adds to the
                                child's environment the entries a call is given,
  which is
                                where a credential goes, because the log records
  the
                                arguments
      ffmpeg.dart               Ffmpeg: the commands the app uses (version(),
                                resizeImage() — an image resized to at most
                                maxSize px and written as a JPEG, screenshot() —
                                one key frame at the source resolution, written
  as
                                a JPEG, which is the call both the Screenshots
                                section and the video thumbnail use)
      ffprobe.dart              Ffprobe: probe() — one call for a file's
                                metadata, + the typed MediaProbeResult, and
                                version() — the version line the System Check
                                tab shows
      mtn.dart                  Mtn: screenlist() — one call that writes the
                                frame grid as `_rp_screenlist.jpg`, with blank
                                skipping off so no cell is left empty, and
                                version() — the version line the System Check
                                tab shows. `-v` is the option mtn accepts,
                                `--version` is not; `-v` prints the version to
                                stderr and exits 255, because a run with no
                                input file is an error to mtn. `-P` is on every
                                call, this one included, for the reason the
                                screenlist section gives
      media_info.dart           MediaInfo: the six values the editor shows,
                                formatted as ai/release_editor.md specifies,
  plus
                                the duration in seconds the thumbnail seeks to
      uptooda.dart              Uptooda: one image to one hoster, with the
                                arguments the spec fixes, + the typed upload
                                result. The result is decided by the `success`
                                field, not by the exit code, because a failed
                                upload and an unknown hoster both look like a
                                success to the exit code. version() is the
                                version line the System Check tab shows
      mkbrr.dart                Mkbrr: create() — one call that writes a torrent
                                for a file or a folder, + the typed result, and
                                version() — the version line the System Check
  tab
                                shows. The bare command prints its banner
  without
                                a version, so the check uses the `version`
                                subcommand. create() is given the progress
                                callback and reads the percentage, the rate and
  the
                                time left out of the carriage-return-separated
                                segments, because that is the tool's format, and
  it
                                asks for a 60 minute window rather than the
                                runner's default (`ai/torrents.md`). A maximum
                                piece length is asked for as 2^n, with the
                                exponent the value has, and no rule is no flag:
                                the reader is what makes a value one the tool
                                can be asked for. modify()
                                changes the flag of a file that is already
  there;
                                the reason a failed one prints is read from the
                                output, because a modify that cannot process the
                                file still exits 0
  (`ai/bundled_native_tools.md`)
                                plan() is the size check's call: the same
                                arguments as create() with `--plan` and no
                                output, at the runner's default window because
                                nothing is hashed, and the two fields of the
                                JSON object the tool prints are read — the
                                exponent it chose and the size the file would
                                be. A run that prints no object, or one without
                                those two fields, is its own case, because a
                                plan that answered nothing still exits 0
                                (`ai/bundled_native_tools.md` §What a plan
                                prints). An exponent the search raised to is
                                stated as a value, and the maximum is stated
                                only when the tool's own choice was the one
                                accepted.
    photosets/
      photoset_scanner.dart PhotosetScanner: reads the picked folder, decides
  which entries
                                are items — the rule is given to it per type as
  `ItemBoundary`,
                                because a pack is the entries under the source
  and a single
                                photoset is the source itself
  (`ai/single_photoset.md` §5) —
                                counts and measures the photos in each, and
  lists the formats among them,
                                and reports what the folder has rather than
  what the post lists — that is the
                                message's rule, not the scan's
  (`ai/description_template.md`
                                §Variables). `isSmallerExtreme` and
  `isLargerExtreme` are the two
                                comparisons an extreme photo is decided by, and
  the picker uses
                                the same two, so the field and the pick name one
  photo
                                (`ai/photoset_pack.md` §3, `ai/picking.md` §4).
  The readers are
                                behind an interface, so a format can be added
  without changing
                                the scan (`ai/photoset_pack.md` §5); the
  interface also gives the
                                whole photo, for the photo the picker copies. A
                                photo whose header could not be read is kept
                                with the reason, and a container a reader cannot
                                read at all is kept with what it failed with,
                                because a reader is a container and not an
                                object with state, so it cannot answer for that:
                                it throws, and the scan keeps what it failed
                                with, since the scan is the place that reports
                                what it found (`ai/photoset_pack.md` §4). The
                                feature writes the reasons to the app's log, and
                                nothing is written for what was read.
  Each reader is
                                called on another isolate, so reading a large
  archive does not
                                hold up the isolate the UI runs on, and a reader
  therefore holds
                                nothing from one call to the next
  (`ai/photoset_pack.md` §4).
                                The items the entries give are decided before
  any reading, so the
                                count it reports is known before the first item
  is read: it
                                reports that count, and then each item as it
  reads it, through the
                                optional callback the caller passes — the same
  shape as
                                `ToolRunner`'s `onOutput`, so a caller that
  reports nothing takes
                                no callback (`ai/picking.md` §7). + the typed
  scan result, and the
                                progress report. Called only when the user asks.
      directory_reader.dart DirectoryPhotosetReader: a photoset that is a
  directory — the files
                                directly inside it, in name order. A photo whose
                                header could not be read is answered with the
                                reason for that entry, and the one case a reader
                                cannot answer for itself — a folder it cannot
                                list — is left to the scan, which is the place
                                that reports what it found
                                (`ai/photoset_pack.md` §4).
                                the place that reports what it found
                                (`ai/photoset_pack.md` §4).
      zip_reader.dart ZipPhotosetReader: a photoset that is a ZIP archive — its
  entries,
                                in the order the archive lists them. Reads the
  central directory
                                through the `archive` package, the one place
  rule 12 is set aside,
                                because the parts a hand-written reader gets
  wrong are the ones real
                                archives have: zip64 sizes, data descriptors,
  encrypted entries.
                                Reads only the bytes a header is made of, not
  the entry; the whole
                                entry is read separately, for the photo the
  picker copies. An entry
                                whose header could not be read is answered with
                                the reason for that entry, and a file with no
                                central directory is an empty archive, not a
                                failure.
      converter.dart PhotosetConverter: the run that turns a photoset pack
                                into the other form (`ai/photoset_pack.md`
                                §11), called only when the user asks. The
                                direction is read from what each entry is on
                                disk, not from its name, so the page and the
                                run cannot disagree about which kind a pack
                                is: it is the same decision the scan makes
                                when it chooses a reader. The folder the user
                                picked is renamed with `_rp_backup`, and a
                                folder with the original name is created at
                                the path the app records the source as. The
                                originals are never modified: every photo is
                                written as a copy, and the rename is the one
                                exception to the rule that the app never
                                alters the user's directories
                                (`ai/release_structure.md` §2). What a run
                                could not do travels with the item as data,
                                so the controller is the place that writes
                                the log (`ai/photoset_pack.md` §4), and each
                                item is converted on another isolate, as the
                                readers are.
      photoset_picker.dart PhotosetPicker: the picking rule (`ai/picking.md`) —
  the count the
                                popup asked for, the two ways the count is
  divided, and the extremes
                                it was asked to keep. Pure: takes the scanned
  sets and the options the
                                popup answered with, returns the picks, writes
  nothing, and shows no
                                messages. + `PickOptions`, what the popup owns
  as widget state and
                                hands over, the four numbers its slider is built
  from, and the function
                                that gives the top of its range for a total —
  the cap, taken as far as
                                the pack has (`ai/picking.md` §1).
      display_name.dart          photosetDisplayName(): the name a photoset is
                                 shown by, the last segment of its path without
                                 its extension. An extension is a segment one of
                                 the app's format lists contains, the same test
                                 the readers use, so the part after a dot in a
                                 name the user wrote — a date — is not one, and
                                 the name is shown as it is. One rule, because
                                 the places that say the name have to say the
                                 same one: a line of the list of sets, the
                                 folder the copies are written to, and the block
                                 the post builds (`ai/photoset_pack.md` §2, §7).
                                 Pure: the name is what the path says, not what
                                 the entry is on disk.
    videos/
      image_generator.dart ImageGenerator: the rules that turn one video file
  into the images the
                                 app writes — the key-frame times, the file
  names, the screenlist rows,
                                 the ffmpeg and mtn calls. It writes the files
  and reports each one as
                                 it writes it, as paths relative to the release
  directory, so the caller
                                 can show a frame before the run ends; it does
  not record them, because
                                 a record is a file plus the item it belongs to,
  which is the feature's.
                                 + the typed per-item result and the failure
  vocabulary both sections
                                 map to text, including the `stopsRun` rule.
  Called only when the user
                                 asks (`ai/doc.md` §2).
      video_scanner.dart VideoScanner: walks the picked folder, decides which
  files are
                                items by the extension list, takes the size each
  has on disk, and
                                probes each one with the existing Ffprobe, one
  call per item; a file
                                it cannot probe is still an item, reported by
  name. + the typed scan
                                result. Called only when the user asks. No
  reader interface, because
                                there is no container format here
  (`ai/video_pack.md` §4).
                                + `VideoScanProgress`, the shape a report is.
                                The two phases are what a progress report needs:
                                the listing decides which entries are items
                                before any file is read, so the total is known
                                at the first report, and each item is reported
                                after its own probe, in the order the listing
                                gives the files (`ai/picking.md` §7).
    torrent/
      piece_length.dart         piece_length.dart planIsAccepted(): whether the
                                file a plan predicts is one the tracker would
                                accept, and searchExponents(): the exponents a
                                search can ask for, in the order it tries them.
                                A pure function over the answer and the rules,
                                like `tracker_config.dart` is over the decoded
                                file, so the rule can be tested without running
                                the tool. The predicted size falls as the piece
                                length rises, so the range is walked upward from
                                the exponent the tool chose and the first answer
                                accepted is the smallest the app can be asked
                                for; its ends are the tracker's maximum when it
                                has one, otherwise the tool's 27, and never
                                below the first exponent the tool accepts as an
                                explicit value, 16, because its own automatic
                                choice can be below that range. A range is the
                                order to ask in, not a list of sizes: a search
                                cannot know a size without asking the tool,
                                because the rest of the info dictionary is the
                                file names. + pieceLengthBytes(): 2^n, the piece
                                length an exponent is, which is what the
                                section's line names.
      torrent_file.dart         readPrivateFlag(): the Private flag as a torrent
                                file states it — the two dictionaries it can be
  in
                                are walked, the file's top-level one and its
                                `info` entry, and the integer value there is the
                                flag. A value that is not the flag is skipped
                                rather than decoded, because the pieces are the
                                largest part of a real torrent and nothing here
                                needs them. A file whose `info` has no `private`
                                key is not private, which is what the format
  means
                                by the flag being absent; bytes that are not a
                                bencoded dictionary are reported as unreadable
                                rather than guessed at. A pure function over the
                                bytes, like `image_dimensions.dart` is over a
  file
                                header, so the rule can be tested without a
  file.
                                + the typed read result.
      torrent_path.dart         torrentPath(): the name the app writes a
                                release's torrent under, and
                                existingTorrentFile(): the same file when it is
                                already there. One rule because two features
                                need it: this one writes the file, the Upload
                                draft feature sends it (`ai/pornolab_upload.md`
                                §7), and a second copy of the name would be a
                                second rule.
    tracker/
      tracker_config.dart       TrackerConfig: the rules one tracker has for the
                                torrent the app builds, as the key the format
                                writes and the byte count it states. It is a map
                                of key to value rather than two fields, because
                                the reading is a rule about keys: the file is
                                asked for the keys the app has a rule for, and a
                                value has to be put back on the key it was read
                                from. + the rules the app knows for each
                                tracker, which are what the file is written with
                                when it is not there and what a file that names
                                no tracker falls back to, never what a rejected
                                file is read as + isExpressiblePieceLength, with
                                the two ends of the exponent range it applies as
                                constants, + the values those constants allow,
                                which is what the words for a value outside the
                                range list: built from the same constants, so
                                the rule and the list it shows cannot disagree
                                + the pure reader over the decoded JSON, so the
                                rule can be tested without a file + the typed
                                result, where rules are what only the read case
                                answers with, since a rejected file answers with
                                the case it is.
      tracker_config_store.dart Reads and writes `tracker_config.json` in the
                                app data directory (`ai/doc.md` §7). The first
                                read writes the file with the rules the app
                                knows, so there is something for the user to
                                change, and that is the only point the feature
                                writes: a read does not put a file right, and a
                                file the reader rejects is left as the user
                                wrote it. A file that is there but cannot be
                                read is its own case, because the words for it
                                name the file rather than what it says. The
                                rules are read once per application run, on the
                                use, and the answer is kept for the life of the
                                app, so a change made to the file is what the
                                next start uses rather than what the next run
                                uses. The generation call is what reads them,
                                and it is what the provider entry is for
                                (`ai/torrents.md` §The rules a tracker has).
    template/
      style.dart Style: a parsed style file — key = value, one rule per
                                line, `{content}` as the slot body, `{token}` as
  another
                                key, no inheritance.
  `ai/description_template.md`.
      template_renderer.dart TemplateRenderer: the mustache subset the message
  uses —
                                variables, conditional and inverted sections,
  style slots,
                                `{{blank}}`, block variables. Line-based: one
  template line
                                produces one output line, a line that renders to
  nothing is
                                dropped, consecutive blanks collapse, leading
  and trailing
                                blanks are trimmed, no trailing newline. Written
  by hand
                                because rule 12 allows no third-party packages.
      template_store.dart TemplateStore: reads the template and the style for a
                                tracker and release type from the app bundle.
  The title
                                is read per release type first, and the
  tracker's
                                `title.txt` is the fallback when that type has
  no file of
                                its own (`ai/single_photoset.md` §8); a type
  with no title
                                reads neither (`hasTitle`). The app signature is
  one
                                file per tracker, `appSignature.txt`, read as
  text with
                                its trailing newline kept
  (`ai/description_template.md`
                                §App signature). A key the bundle does not have
                                is read as absent, not as a crash, because the
  bundle throws
                                `FlutterError`, an `Error` and not an
  `Exception`. The asset
                                bundle is a constructor parameter, so the
  service reads no
                                static.
    logging/
      tool_log.dart           ToolLog: the JSON Lines log under
                              `<release_dir>/_rp_logs/`, one entry per output
                              line, named with the date of the first entry,
                              writes serialized with a lock. The folder is the
                              app's own, so it carries the app's prefix as the
                              app's files inside a release do. The directory is
                              the one the caller gives per call, so the System
                              Check writes to the app data directory, where
                              there is no release.
      tool_log_entry.dart the shape of one entry: date, tool, the input repeated
                                on every entry, stream, line — and the exit
  entry that
                                closes a call with its exit code, and the three
  entries a
                                network call is recorded with: the request, the
  response, and
                                the failure that closes a call with no answer,
                                and the entry a check that is neither a tool run
                                nor a request is recorded with: what was
                                checked, whether it passed, and what it failed
                                with. And the entry the photoset scan records a
                                photo or a container it could not read with: the
                                source and the item the reason belongs to, and
                                the reason — the exception as it reported it, or
                                the case the reader names when nothing threw.
                                Nothing is written for what the scan read,
                                because a real pack is tens of thousands of
                                photos and a line for each would not be
                                readable.
                                The page shows only the state, so the log
                                is where the reason is read back. A value that
                                does not belong in a log file is written as the
  redacted
                                marker, which is what the cookie is recorded as.
  The response
                                entry carries the headers too, as the rule that
  says which of
                                them belong in a log file left them
      debug_text_log.dart       DebugTextLog: the plain text copy of the same
                                calls, written only for a run started with
                                `--unsafe-verbose-tracker-logging`, so a normal
                                run writes nothing (`ai/uploading_draft.md` §8):
                                the cookie as its value, and a page in full,
                                which the app's log keeps as markers for the
                                reason the flag is called unsafe. Writes
                                serialized, as there. Its own service, so that
                                the decision to write is one place and the call
                                sites stay with the client, and the shape of a
                                block is its own: the marker 80 times, then 10
                                of it with the date, then 10 of it with the
                                line the block is about, then a blank line,
                                then the headers as `name: value` and what was
                                sent or answered, with one entry point per kind
                                of block.
    network/
      image_downloader.dart ImageDownloader: downloads one file, + the typed
  DownloadResult
                                that says what the response called the file. One
  of the two
                                Dart paths that make a network request; uptooda
  makes its own
                                requests, but it is a process the app runs, not
  Dart code
      stash_client.dart StashClient: one GraphQL query to StashDB over the same
  client,
                                + the typed result and the scene as the schema
  describes it, and
                                the studio as the schema has it — the name and
  the URLs, because
                                the domain is read from those. No GraphQL
  package: a GraphQL
                                call is one POST with a JSON body, and the key
  goes in the
                                ApiKey header. parseResponse is the part the
  tests exercise,
                                because the transport cannot be
      pornolab_client.dart PornolabClient: the three requests
  `ai/uploading_draft.md` and
                                `ai/pornolab_login.md` describe — the login, the
  page that gives the
                                form token, then the call that saves a draft —
  over the same client,
                                + the typed result. An interface, as StashClient
  is, so the feature
                                is tested against a fake; the rules it applies
  (a forum id read from
                                a URL, the form body, a token read from a page,
  a response read as
                                JSON, a `Cookie` value read from the
  `Set-Cookie` headers, and
                                whether an answer means a login was accepted)
  are functions on the
                                interface, so a test exercises them without a
  request. A `gone`
                                answer is read as the stored draft not being
  there, and the client
                                answers it by asking for a new draft once,
  because `draft_id` 0 is
                                the call that creates one
  (`ai/uploading_draft.md` §6). The login
                                form is encoded in Windows-1251 as the site's
  own form sends it,
                                which is the one request that does not use the
  app's UTF-8 rule.
                                Two of its fields are the form's own rather than
  data the app
                                chose: the hidden redirect field, and the submit
  button whose
                                value is the word the site uses, so both are
  constants rather
                                than translatable strings. A character the
  codepage cannot
                                represent is sent as its UTF-8 bytes, as a
  browser sends it, so
                                a password with one is a refused login rather
  than an exception.
                                A redirect means the
                                login was accepted, a 200 login page means it
  was not, and the
                                login page that asks for a code is a refused
  login the user can
                                still answer, so that is the one result that
  carries what the page
                                gave. A `Set-Cookie` alone is not proof, because
  the site sets one
                                for an anonymous visitor too. The three parts of
  a captcha are read
                                out of the page that asks for it, including the
  name of the code
                                field, which is a hash that changes with the
  page and so cannot be
                                a constant; a page with only some of the three
  is the refused login,
                                because a code the app cannot show is a code the
  user cannot type.
                                The token cache is the only state any service
                                holds, and it is dropped on a login and on a
  token the site does not
                                accept. A run is made once, and the app does not
  make a login from
                                one (`ai/pornolab_login.md` §7). A redirect on
  the page the token is
                                read from is read by where it would have gone:
  the login page is the
                                cookie the site did not accept, and any other
  answer is the request
                                failing. That rule is a function on the
  interface as the others are,
                                and the location the site sends is a full URL
  while a relative one
                                names the same page. The User-Agent is built
  from `app_info.dart`
                                rather than a generic client string, with the
  name as one word
                                because a product token is one word. The limit
  is the 60 s one
                                ToolRunner has, redirects are not followed, and
  the request and the
                                response are logged with the cookie redacted —
  no cookie is ever
                                recorded, and the first login request sends no
  `Cookie` header at
                                all, the one exception being the request with a
  code, which sends the
                                cookie the captcha page gave as a browser would
  —
                                and so is a request that got no answer, recorded
  as the failure
                                entry. A response is read as the charset its
  Content-Type declares,
                                since the site's pages are not UTF-8; a charset
  the app has no codec
                                for, or none declared, is read as Latin-1, which
  cannot fail, and
                                the response headers it logs are the ones that
  carry no credential.
                                The login's response body is read for the
  judgement, because the
                                judgement has a third shape, and is not
  recorded: what the entry
                                records as what was read is the cookie, which is
  never recorded as
                                its value. The base the requests and the links
                                are built from is the stub's when the flag
                                `main()` read was passed, and the site's
                                otherwise: one value, because a run and the link
                                it shows have to agree (`ai/pornolab_upload.md`
                                §10). The flag that chooses it is the second
                                exception to rule 10. The page a name is read
                                from is asked for at that base, as the other
                                requests are, so a run against the stub shows
                                the name the stub's page carries.
                                The length of the body is declared as a browser
                                declares it, because a server that is not a
                                browser reads that header rather than the body.
    stashdb/
      domain_map.dart DomainMap: the domains the app writes in a form of its
  own,
                                read from `assets/stashdb/domain_map.json`. The
  domain rule
                                writes a host as the host gives it, and a host
  is lowercase,
                                so a studio that capitalizes its own domain
  cannot be
                                recovered from it; the file is the list of the
  domains the app
                                writes differently, and a value is used exactly
  as it is
                                written. A key is read as the app computes the
  domain —
                                lowercase, without `www.` — so the file can be
  written as a
                                person sees it rather than as the rule would
  produce it. A
                                file the bundle does not have, or that is not an
  object, is
                                read as an empty mapping rather than a crash,
  because the
                                mapping is optional data. The asset bundle is a
  constructor
                                parameter, so the service reads no static.
    launcher/
      path_opener.dart          PathOpener: opens a path with the handler the OS
                                uses for it — a folder in the file manager, a
                                file in the application registered for its type
                                — + the typed result. One of the two uses of
                                url_launcher, and one of the two services that
  call a
                                platform plugin rather than a process or the
  filesystem
                                (`ai/torrents.md`)
      url_opener.dart UrlOpener: opens a link in the browser the OS uses, + the
                                typed result. The second use of url_launcher
                                (`ai/uploading_draft.md`); it shows no messages,
  so the widget
                                maps a failure to localized text (rule 13)
  l10n/
    app_en.arb                  template (arb-dir == output-dir == lib/l10n)
    app_ru.arb
    app_localizations.dart      generated
    app_localizations_en.dart   generated
    app_localizations_ru.dart   generated
  TODO.MD                       open items

test/                           tests (§10): widget tests + native tool tests
  fixtures/stashdb/               committed test data, one file per case: the response as StashDB
                                  gave it, trimmed to the fields the subsite rule reads, with the
                                  values the case expects. The loop described in §10 reads them,
                                  one case per file; a case that is the same shape as another is
                                  not kept twice, so the files are the set the rule is guarded
                                  against, and they grow as users report more incorrect cases.
  heavy/                        the two 4K media cases, tagged `heavy`; ordinary
                                  local runs exclude the tag, CI runs all tests
    video_metadata_test.dart       real ffmpeg/ffprobe probe and editor values
    screenshot_generation_test.dart real ffmpeg frame and image dimensions
testing-tools/                    the tools that are run by hand and are not part of the
                                app; what each one produces while it is used is
                                gitignored, and the `README.md` next to each says how to
                                run it.
  test-hoster/                    `rp_test_hoster.py`, an HTTP server the `rptest-a` and
                                `rptest-b` hosters call, with the upload latency and the
                                success rate given on the command line — serving is not
                                simulated, so what it stores is served back at once; the
                                images go under `photos/<tag>/`.
  stash-db-import/                `rp_stash_capture.py` serves a form that takes an API
                                key, a scene URL and the subsite and site the values
                                should come out as; on a click it asks StashDB for that
                                scene as the app does, records the response as one file
                                per scene, and reports what the rule gives for the same
                                data so the difference is visible. The rule and the query
                                are copies of the app's, and the app's are the ones that
                                count. The files are what the subsite and site test cases
                                are built from. The rules are in
                                `ai/bundled_native_tools.md`.
  pornolab-stub/                `rp_pornolab_stub.py` answers as the site for
                                the requests the app makes through the tracker
                                client: the three a post is made of, and the
                                page a forum name is read from. It keeps the
                                file a POST is given under `posted/`, because
                                the file that comes back is what the feature
                                writes; what the server invents rather than
                                reproduces is listed in its `README.md`. Its
                                own checks, `test_stub.py`, are its own tests
                                and are run by hand with python3. The app is
                                pointed at it with `--dev-tracker-stub`. The
                                rules are in `ai/pornolab_upload.md`.
tools/                           the scripts that are run by hand on the
                                repository and are not part of the app; standard
                                library only, and the `README.md` here says how
                                each one is run. `wrap_comments.py` is the check
                                for the house width, the part of `AGENTS.md`
                                rule 6 the formatter cannot check: it reports
                                the comment paragraphs in Dart files with a line
                                over 80, writes nothing unless given `--fix`,
                                and leaves a paragraph that already fits in the
                                shape it was given. It runs with the formatter
                                before a change is committed (§9).
assets/icons/                   tracker icon assets; declared under
                                `flutter: assets:` in pubspec.yaml, so they are
                                bundled. `assets/icons/pornolab.svg` is the one
                                entry `trackerIconAssets` maps to.
assets/icons/hosters/           the hoster icons, PNG, also declared under
                                `flutter: assets:`. `hosters.dart` maps each hoster to a
                                file here.

assets/stashdb/                   the domains the app writes in a form of its own, one entry
                                per domain, read by `DomainMap` (§2). Declared under
                                `flutter: assets:` in pubspec.yaml, so it is bundled.

assets/templates/pornolab/      the description template, the title template and the default
                                style, read by `TemplateStore` (`ai/description_template.md`).
                                The folder is the tracker's technical name and the template file is
                                the release type's, so `singleVideo.txt` is what
                                `ReleaseType.singleVideo` names. Declared under
                                `flutter: assets:` in pubspec.yaml, so they are
                                bundled.

assets/fonts/                   Roboto Regular and Bold, the font the app ships,
                                 declared under `flutter: fonts:` in pubspec.yaml and
                                 asked for by name in the theme, so the app's UI text
                                 resolves to them on every platform and the
                                 screenlist draws with the same font
                                 (`ai/bundled_native_tools.md`). `Roboto_LICENSE.txt`
                                 (Apache 2.0) is committed with them. Only Regular is
                                 written to the app data directory, because that is the
                                 weight the tool draws with; the store that writes it is
                                 `lib/service/fonts/font_store.dart`.

native/uptooda/                 the tool the app ships: `Data/` plus one binary per OS,
                                plus three files only the Windows build needs: its CA
                                bundle, the MIME database, and the WebView2 loader
                                (`ai/bundled_native_tools.md`). The install step copies
                                them next to the app, and the tool reads `Data/` from its
                                own directory, so the layout has to be preserved.
                                `native/uptooda/uptooda-cli` is a gitignored working copy
                                placed beside `Data/` so the tool can be run from the repo.
                                The rules are in `ai/bundled_native_tools.md`, including
                                that changing a script needs a full app restart: a running
                                app reads the copy the install step made at build time, so
                                hot reload and hot restart are not enough.
                                `Data/Scripts/rptest_a.nut` and `rptest_b.nut` are the test
                                hoster scripts, which call the test hoster under
                                `testing-tools/test-hoster/` — a server that is not part
                                of the bundle and is run by
                                hand.

native/mkbrr/                   the other tool the app ships: one binary per OS, no data
                                files. It is committed with the executable bit and installed
                                with `install(PROGRAMS)` in its own directory next to the app
                                executable. A Linux and a Windows binary are committed; macOS
                                is not, so there the resolver reports the tool as not present
                                (`ai/bundled_native_tools.md`).

native/media/                   the Windows build of ffmpeg, ffprobe and mtn with
                                the DLLs the three load. One directory, because the
                                three share one set of DLLs and the loader looks in
                                the executable's own directory first, so the whole
                                closure has to be beside the binaries. Installed as
                                `<app directory>/media/`, which is the bundle
                                directory the three tools name
                                (`ai/bundled_native_tools.md`).

ai/doc.md                       this document
linux/ windows/ macos/          platform runner directories
linux/assets/                   the app icon, `app_icon_512.png`. It is not under
                                `assets/`, because that folder is the Flutter asset
                                bundle and the icon is read as a file, not as an asset
                                entry. The install step copies it into the icon theme
                                under the application id, which is the name the runner
                                and the .desktop file both use.
linux/desktop/                  `com.example.release_prepper.desktop`, the file a
                                desktop environment matches a running app to through
                                its application id. Its Icon line names the icon
                                through the theme rather than by a path, so the icon
                                has to be in a theme directory under that name.
linux/runner/                   the GTK runner. It sets the window icon by the
                                application id through the icon theme, the same
                                name the .desktop file uses. On Wayland a window
                                has no icon of its own, so the icon there comes
                                from the .desktop file; the runner's call is
                                what an X11 session reads. An application id
                                with no icon in the theme is reported with a
                                warning rather than left as the default icon. It
                                also reads `window_size.txt` before it creates
                                the window, so the window is created at the
                                size and in the state the last run had
                                (`ai/doc.md` §7), and takes its own default
                                when the line is not one it can read. The
                                maximize is asked for before the window is
                                shown, which is what makes it appear maximized
                                rather than jump to it, and it is a request a
                                window manager may refuse.
windows/runner/                 the Win32 runner. `window_record.cpp` reads the
                                same line as the Linux runner does, from the
                                directory `path_provider_windows` names, and
                                `main.cpp` creates the window at the size and
                                in the state it states; a recorded size is in
                                physical pixels, so it is not scaled to the
                                monitor, which is the `scale_size` argument
                                `Win32Window::Create` has for this. It then
                                places the window, because position is not
                                recorded: the runner centres it on the primary
                                monitor's work area (`ai/doc.md` §7). A window
                                the record says maximized is created that way,
                                and `Show()` shows it that way too, since
                                `ShowWindow` with `SW_SHOWNORMAL` would restore
                                it, which is why the class keeps the state.
windows/runner/resources/       `app_icon.ico`, the icon the Windows runner shows in
                                the titlebar and the taskbar. It is the app's own
                                icon, the same artwork as
                                `linux/assets/app_icon_512.png`, at the sizes Windows
                                reads, 16 to 256 px. `Runner.rc` names
                                it as `IDI_APP_ICON`, and the runner loads that for the
                                window class, so a window with no icon there takes the
                                default Windows one.
changelog/                      one `<version>.md` per release, the notes a
                                release publishes. The file is the notes and
                                nothing else, so its contents go to the release
                                as they are; the version is the file name, which
                                the three-component form pub requires, which is
                                why the workflow takes the version rather than
                                the notes. It is committed before the run, so
                                the commit the workflow makes is the version
                                bump and nothing else (§9).
.github/workflows/              three files. `release.yml` and the Windows
                                build are run by hand from the Actions tab.
                                `release.yml` commits the bump, calls the two
                                build workflows for the commit it made, and
                                opens the GitHub Release with their artifacts.
                                The Linux build also runs for pull requests
                                targeting `main` and pushes to `main`, including
                                the tests for those events (§9). Neither build
                                publishes anything, so what a build produces is
                                left as a build artifact named for the version
                                the tree at the commit it builds carries (§9).
.widget_preview/                generated `flutter widget-preview` scaffold (gitignored)
```

Naming conventions in use:
- Widgets: `snake_case.dart` (`release_wizard.dart`, `tab_strip.dart`).
- Controllers: `<widget>_controller.dart`, one per widget, co-located.
- Feature code lives under `lib/feature/<feature>/`; shared UI under
  `lib/feature/`.
- Services (no widgets, no controllers) live under `lib/service/<service>/`. They
  are plain classes with required constructor parameters and typed results, and
  they never show a message — the widget maps the result to localized text.
- Widgets used across module boundaries are public (`TabStrip`, `TabView`,
  `MainMenu`); widgets private to a module stay `_PascalCase` (`_TabCard`,
  `_ReleaseEditorState`).
- JSON keys are camelCase, the same shape as the Dart fields they come from
  (`releaseType`, `createdDate`, `lastEditDate`), not snake_case. The values of `tracker` and
  `releaseType` are the enum names, so the ID follows the same convention as the keys and is one
  name in the file, the enum and the asset path.

---

## 4. Architecture rules (the invariants)

Rules 1-3, 7, 8 and 13 come from the refactor spec that produced this layout;
rules 4-6, 12 and 14 are the project's own decisions about dependency injection and
about what a widget draws. Keep
them, except where the current code already deviates (listed after the rules — do
not treat those rules as describing the code as it is today).

1. **Feature-first layout.** Shared UI in `lib/feature/`; feature-specific code
   in `lib/feature/<feature>/`. Non-UI services live in `lib/service/<service>/`
   (added for the native-tool seam).
2. **One widget = one controller.** A widget gets a co-located
   `<widget>_controller.dart`. The widget owns layout; the controller owns
   state, validation, and side effects.
3. **Controllers do not own `Listenable` instances.** They expose plain
   callbacks; the widget subscribes to them. A controller may depend on
   `TabManager`, but it must not create its own listener.
4. **Controllers take required constructor parameters and never build their own
   dependencies.** No optional default that quietly creates a real object — that
   hides the dependency and makes substitution impossible.
5. **The object graph is built in one place: `lib/app/app_providers.dart`.**
   Adding a feature means adding one provider entry there plus the feature's own
   files. `app.dart` does not change.
6. **Widgets resolve dependencies from the provider scope** (`context.read` /
   `context.watch`), never from a static and never by constructing them.
7. **`TabManager` is the sole global tab-state owner and the only `Listenable`
   in the app.** Widgets observe it with `context.watch<TabManager>()`; nothing
   else holds tab state, and there is no second tab manager. Provider owns its
   disposal.
8. **`app.dart` composes, it does not implement.** It installs the provider
   scope and places `MainMenu`, `TabStrip`, `TabView`. It builds no object and
   renders no tab or menu UI itself.
9. **`AppTab` is a plain data record** (`id`, `kind`, `release`, `hasUnsavedChanges`,
   `settingsSection`). No `Listenable` inside it. The last two are what a feature
   reports to the tab rather than holds itself, because the tab outlives the widget that
   shows them: the content area builds only the active tab, so a page is thrown away
   when another tab is selected, and a value it kept would be gone before the user comes
   back.
10. **No static singletons.** Shared objects live only in the provider scope and
    are reached through `context`, never through a top-level variable. The
    hoster registry is the one exception, and it is a necessary one: it is data
    the tests read, so it stays a top-level list, and the `--dev` flag that
    chooses between the real and the mock hosters is a top-level bool set once
    by `main()` before the app is built — the message reads it too, to decide
    which poster hoster applies.
    The second exception is the `--dev-tracker-stub` bool the same part of
    `main()` sets: the base a network client builds from has to be settled
    before its first request, and no feature is the place that decides an
    address, so there is nothing in the provider scope to put it in. The third
    is the `--unsafe-verbose-tracker-logging` bool, which decides whether the
    plain text copy of the tracker's calls is written at all
    (`ai/uploading_draft.md` §8): the service that writes the copy is the part
    that needs the decision, and no feature is the place that makes it, so there
    is nothing in the provider scope to put it in either. All three are read
    once before the app is built and nothing writes them afterwards, and none is
    passed anywhere, because the value is a rule of the part that uses it.
11. **All user-visible strings come from `AppLocalizations`.** No hardcoded
    English in widgets. A tracker name is the one exception, and it is a necessary one: it is
    the same in every language, so it is a field on `Tracker` rather than a key.
12. **No third-party packages** beyond the ones the project uses for one defined
    job each: `provider` for dependency injection only — not as a
    state-management framework, `flutter_svg`, which is only ever used by
    `lib/feature/tracker_icon.dart` to draw the tracker icons, `window_manager`,
    which is only used by `lib/feature/tab/app_close.dart` to receive the native
    window-close event so closing the app can run the per-tab unsaved-changes
    popup, by `main.dart` to set the native window title, and by
    `PluginWindowGateway` to read the size the window has and to ask for a size,
    which is the toolkit's decision and not the app's, `file_picker` only for
    the folder picker, `path` only for joining paths, `intl` only for the
    formatting the generated l10n code needs and for the dates the Recent
    releases table shows in local time, and `path_provider` only for the app
    data directory `settings.json`, `recent_releases.json`, `window_size.txt`
    and the font `FontStore` writes live in, and `flutter_secure_storage` only
    for the OS credential store the Integration values live in, and `archive`
    only for reading ZIP archives in the photoset scan and for writing the
    archives the photoset conversion writes (`ai/photoset_pack.md` §11), and for
    nothing else, and
    `url_launcher` only for opening a folder in the file manager the OS uses,
    which Flutter cannot do on its own, and only for the link the Torrent
    section shows and the draft link the Upload draft section shows, which the
    OS opens in the browser, and `enough_convert` only to read a response in the
    charset the site declares, which `dart:convert` cannot do.
13. **Do not pass `BuildContext` into controllers.** Typed results come from
    controllers; localized messages stay in widgets.
14. **A control is not drawn when nothing can use what it sets.** A row that sets
    a value belongs to the feature that uses the value, so it is drawn only while
    that feature can act: no source picked means no run to be asked for a flag, no
    images uploaded means no render a signature or a shape could appear in. A row
    that shows what a file already states is drawn whenever that file is there — the
    file is what the value describes, whatever else the feature can do. Hiding a row
    is not changing the value: what is stored stays as it is and the row shows it
    again when the feature can act.

**Current deviations from these rules:**

- Rule 3: `ReleaseWizardController` is a `ChangeNotifier` and its widget listens
  to it with `AnimatedBuilder`. This is how the code works today; changing it
  back to plain callbacks is a separate decision, not an accident to fix
  silently. `MainMenuController`, `ReleaseOpenController`,
  `CloneWizardController` and
  `ReleaseEditorController` follow rule 3.
- Rule 5: these controllers (`ReleaseWizardController`, `CloneWizardController`,
  `ReleaseEditorController`,
  `ScreenshotsController`) are per-widget state, so they are created by their widget
  in `initState` and are not provider entries. They receive their dependencies from
  the provider scope, which keeps rule 4 intact.
- Rule 2: `WindowController` has no widget, because the feature shows nothing
  and there is no widget to pair it with. It is called from `app_close.dart`,
  the only place that knows the app is closing for real, and from the window's
  events, which the composition root registers on its `record` method — with no
  widget there is nowhere else a listener could be put, so the provider entry is
  the whole feature. It holds no state and nothing is read at startup, because
  the app does not apply the record — the runners read it before they create a
  window (§5) — and because the value it needs is the file itself: the record on
  disk is the size the user chose by dragging, which is what the app writes
  whenever it is told the window changed while it was not maximized, except at
  the un-maximize, where the size the window has is the one the desktop chose to
  restore it to. It is not a `Listenable`, so rule 7 is intact. Its typed result
  is read by the tests, because there is no widget that could show it: the close
  flow cannot report a file that was not written, so it calls the write and does
  not look at the answer, and a failed write shows up on the next run.
- Rule 10: `window_manager` exposes a top-level `windowManager` instance, which
  `app_close.dart` uses. It is the one shared object reached outside the
  provider scope, and it is there to receive the window events: the close event
  in `app_close.dart`, and the state changes in `PluginWindowGateway`, which
  forwards them to what the composition root registered. And it is the window
  the app reads. The window feature does not reach it as a top-level: the
  composition root reads it once and gives it to `PluginWindowGateway`, the
  same kind of exception as `rootBundle` and the environment — a top-level the
  framework owns, read only at the composition root.
- Rule 13: the shared close flow in `tab_close.dart`, the open flow in
  `release_open_flow.dart`, and the save flow in `main_menu.dart` show the popup
  or the message, so their functions take a `BuildContext` and
  `AppLocalizations`. They are UI, not controllers: the controllers own the side
  effects and return typed results, and the flows decide the UI. The flows are
  shared so the menu items and the keyboard shortcuts use one path: the strip,
  Ctrl-W, and closing the app all use the close flow, the menu item and Ctrl-O
  the open flow, the menu item and Ctrl+S the save flow.
- Rule 13: `lib/feature/pornolab_results.dart` maps a result to localized text,
  which is what a widget does, because the settings row and the Upload draft
  section show the same set of results and the words must not be two sets
  (`ai/pornolab_login.md` §8). It takes `AppLocalizations` as a parameter and is
  called by both widgets, so the text is still resolved by the widget that shows
  it; `fieldProblemText` in `field_validation.dart` is the same kind of shared
  mapping and is the precedent for it.
- Rule 10: `TemplateStore` takes the asset bundle as a constructor parameter rather than
  reading `rootBundle` inside itself, so the service reads no static. The bundle is still a
  framework top-level, and `app_providers.dart` is the one place that reads it. It is the same
  kind of exception as `windowManager`: a shared object the framework owns.
- Rule 10: `app_providers.dart` reads the environment once for the user's home, because a stored
  path may start with `~` and `SettingsController` must not build that dependency itself. It is the
  same kind of exception as `rootBundle`: a top-level the OS owns, read only at the composition root.
  It is also the one place that takes the path package's platform context and gives it to
  `SettingsController`, so the rule that decides the separator is a parameter rather than a static.
- Rule 3 and rule 7: `SettingsController` is a `ChangeNotifier`, and it is the second Listenable
  in the app. The app language is app-level state, and what the app shows cannot change when it
  changes unless something notifies, so a plain callback controller cannot serve it. `AppRoot`
  watches it for the locale and `SettingsPage` watches it for the language selector. This is the
  agreed design for the settings feature, not an accident to fix silently.
- Rule 3: `DraftController` takes `SettingsController` as a required constructor
  parameter, which is the first controller that depends on another controller. It
  reads it and does not listen to it, so rule 3 is intact; the dependency is
  there because the cookie is a value the settings feature owns and a run needs
  one. A session feature between the two was the alternative, and for one read
  that is the abstraction rule 3 refuses.
- Rule 3: `PhotosetState` in `photoset_group.dart` is a `ChangeNotifier`, which
  is the agreed exception for that feature. It is not a controller: it is the
  state the three parts of the photoset feature read, and two of them show what
  one run reports — the button that asks for a scan is the Source folder
  section's action, the pictures a pick wrote are another section's grid — so
  one widget's own state cannot serve both, and the runs would have to be shown
  somewhere other than where they are asked for. The controller inside it,
  `PhotosetController`, is a plain callback controller as rule 3 requires; the
  state runs nothing of its own and keeps only what the controller reports, so
  the reason behind the rule is intact. The editor builds it and disposes it
  (`AGENTS.md` §5, `ai/picking.md` §7).
- Rule 3 and rule 7:
  `RecentReleasesController` is a `ChangeNotifier`, and it is the third
  Listenable in the app, after `SettingsController`, for the same reason: the
  recent list is app-level state shown in a table, and a row appears when a
  release is opened while that table is open, so a plain callback controller
  cannot serve it. `RecentReleasesPage` watches it. This is the agreed design
  for the feature (`ai/recent_releases.md` §8), not an accident to fix silently.
- Rule 3 and rule 7: `ProgressController` in `lib/feature/progress/` is a
  `ChangeNotifier`, and it is the fourth Listenable in the app, for the same
  kind of reason: the runs a release has are app-level state, going or ended, and
  the same state is shown in more than one widget — the panel at the bottom of the
  rail and the rows the sections draw for their own runs — so a plain callback
  cannot serve both. The widgets that show it watch it (`ai/progress_runs.md`
  §1). It is not a controller in the sense rule 2 means: it owns nothing but the
  runs, builds no dependency, and does no work of its own, because every entry
  is what a feature reported. Rule 3 stays intact for the features themselves:
  the controllers still report progress through a plain callback and are not
  given this state, because a controller building a dependency for a display
  concern is what rule 4 refuses. The widget that asks for a run records its
  start, each report and its end; the end is recorded whatever the answer was,
  and before any `mounted` check, because the widget that showed the row may be
  gone when the run finishes (`ai/progress_runs.md` §2). A run that has ended
  stays in the state as its outcome until its block is closed, because that
  outcome is what the panel shows; the busy flags answer from it rather than
  from whether an entry exists, since a finished run is not one that is going.
  - Rule 8: `AppRoot` in `app.dart` reads `SettingsController` for the locale,
  which is the one thing `app.dart` reads from the provider scope. It has to be
  its own widget rather than part of `App`, because `App.build` runs above the
  providers `App` installs. - Rule 2 and rule 7: `TabNavigation` has no
  controller and it owns a `ScrollController`, which is a `Listenable`. There is
  nothing for a controller to own here: the widget holds the one object its
  subtree resolves to, as `SettingsPage` and `StashSection` hold the
  `FocusNode`s of the fields they own — a widget's own `Listenable`, disposed by
  the widget, which is not the shared state rule 7 is about. `TabNavigation`
  holds such a node too: the one its keys are read through, and the one a tap on
  the empty space of a page asks focus back for. Rule 7 stays intact for tab
  state. - Rule 10: `TabNavigation` reads `FocusManager.instance` to answer
  whether a text input is focused, because the focus chain gives the widget its
  own node and the focused one is elsewhere. It is the same kind of exception as
  `windowManager` and `rootBundle`: a top-level the framework owns, read only to
  answer one question, and the widget that reads it is the widget the question
  is about.

---

## 5. Runtime flow

**Startup:** `main.dart` → `runApp(const App())`. `App` installs the
`MultiProvider` built from `appProviders()`; its child `AppRoot` builds
`MaterialApp` with `AppLocalizations.delegate` +
`GlobalMaterialLocalizations.delegate` + `GlobalCupertinoLocalizations.delegate`
+ `GlobalWidgetsLocalizations.delegate`, `supportedLocales:
AppLocalizations.supportedLocales`, `locale:` from `SettingsController` — null
follows the system locale, which is what the settings' `system` option means —
and `home: const TabsPage()`. `SettingsController.load()` runs when the provider
creates it — settings.json first, then the credential store — so the first
frames use the defaults and the stored values apply when the reads complete. A
store that cannot be reached is not an error at startup: the page shows the
values it has and says what is missing. `RecentReleasesController.start()` runs
when the provider creates it, in the same shape: it reads `recent_releases.json`
and then opens the tab the app opens at startup as the first tab, so the first
frames show an empty table and the stored entries apply when the read completes.
Opening a tab is a side effect, so it is the controller's and not `app.dart`'s
(rule 8). Nothing in the app reads the window record at startup, because the
app does not apply it: the Linux and Windows runners read `window_size.txt`
before they create the window (§7), which is the only point at which a size and
a state can be settled — a window is created at the size its toolkit states at
creation, and a size asked for afterwards is a request the desktop may ignore,
so an app that asked would show the user a window that jumps. What the app does
with the record is write it: at the point `app_close.dart` decides the app is
closing for real, and at the window's events — its size changing, and its state
changing. The app asks the window for a size at one point, the un-maximize,
where the window may be at a size the record does not hold (§7); nothing depends
on that request being answered, because the plugin cannot say whether it was.

**Composition:** `appProviders()` is the whole object graph: `ToolLocator`,
`ToolLog`, `ToolRunner`, `Ffmpeg`, `Ffprobe`, `Mtn`, `Uptooda`, `HttpClient`
and `ImageDownloader` and `StashClient` — the two network users share one
client, and `Provider` closes it — `ReleaseStore`, `ImagesStore`,
`TemplateStore`, `TemplateRenderer`, `MessageStore`, `SettingsStore`,
`RecentReleasesStore`, `SecretStore` (the plugin instance is built here, not
inside the store), `SettingsController`, `TabManager` and
`RecentReleasesController` (`ChangeNotifierProvider`s, disposed by Provider),
`TabCloseController`, `ReleaseOpenController`, `MainMenuController`,
`WindowRecordStore`, `WindowGateway` (`PluginWindowGateway`: the plugin
instance is read here for the same reason the credential store's is) and
`WindowController`, whose method is put on the gateway's event callback
here because the feature has no widget to do it in.
`RecentReleasesController` is built after `TabManager`, because opening the
startup tab goes through it. `SystemCheckController` is a provider entry too,
because the check is app-level rather than per release; it is given the four
tool wrappers and the app data directory as a function, for the same reason
`TabsPage` is stateless: its `build` places `AppCloseHandler` around a
`Scaffold` whose body is a `Column` of `MainMenu`, `TabStrip`,
`Expanded(TabNavigation(TabView))`. It builds nothing and resolves nothing; the
two wrappers are feature widgets that own the window-close and the page-key
behaviour, and the default focus of the content area, which is what a page with
nothing focusable in it is reached from, and what a tap on its empty space asks
focus back for. The Ctrl keys are not placed here:
`AppShortcuts` is placed by `AppRoot` in `MaterialApp.builder`, which is the
only place that is an ancestor of every focus scope in the app, a popup route's
included — `home` is below the `Navigator`, so a key that comes from a route
cannot reach a map inside it. The save flow shows its message through
`ScaffoldMessenger`, and `MaterialApp` puts the one it provides above `builder`,
so a message shown by an app-level action resolves even when a popup is open.

**Resolution:** widgets read their dependencies from the provider scope —
`MainMenu` reads `MainMenuController` and watches `TabManager` for the Save item's
enabled state, `TabStrip` and `TabView` watch `TabManager`, `TabStrip`,
`AppShortcuts` and `AppCloseHandler` read `TabCloseController`, `AppShortcuts`
reads `MainMenuController` for its Ctrl-O and Ctrl+S bindings, `ReleaseWizard`
builds its own controller in `initState` with the
store from the scope. `AppRoot` watches `SettingsController` for the locale and `SettingsPage`
watches it for the fields it shows; which section the settings page shows is not its own state but
the tab's, read from the `AppTab` record: the content area builds only the active tab, so the page
is thrown away when another tab is selected, and a value it held itself would be gone by the time
the user comes back — the same reason the editor's dirty flag is on the record.
`StashSection` builds its own controller
in `initState` with `StashClient` from the scope, and reads `SettingsController` for the key it
passes to the call rather than holding it. `RecentReleasesPage` watches `RecentReleasesController` for
the rows and reads `MainMenuController` for the row click, and asks the controller to check which rows
are still there when it opens; which column the table is ordered by is its own widget state, like the
hoster selection in the Upload section.
`SystemCheckPage` reads `SystemCheckController` in `initState` and runs the
check when it opens; the results are its own widget state, like the column the
recent table is ordered by.

**Tabs:** `TabManager` holds `List<AppTab>` and `selectedIndex`;
`addNewReleaseWizard`, `addReleaseEditor`, `addSettings`, `addRecentReleases`, `selectTab`,
`closeTabAt`, and `replaceWizardWithEditor(tabId, release)` mutate the list and notify. `addSettings`
and `addRecentReleases` are the entries that do not always add one: the settings and the recent list
are app-level, so a second tab would show the same thing twice, and they select the tab that is already
open. `addReleaseEditor` does the same per release directory, because one release is one row of the
recent list and one tab, and a second tab for the same folder would show the same release twice.
`setUnsavedChanges(tabId, value)` is how the editor reports dirty state; the tab
record is the only place that state lives. `setSettingsSection(tabId, section)` is how the settings
page reports which section it shows, for the same reason: the content area builds only the active
tab, so the page is gone when another tab is selected, and the section it was showing would be
gone with it.
`replaceWizardWithEditor` takes either wizard kind, because both become the editor
of the release they made, and is a no-op if the wizard tab was closed while creation
was in progress.
`addCloneWizard` is the entry that always adds one, unlike the app-level tabs: the
clone feature is one release per resolution, so the same source is cloned more than
once and two of its tabs are not the same thing.
`addSystemCheck` is the third entry that does not always add one, for the same
reason: the check is app-level, so a second tab would show the same list twice.

`TabStrip` observes `TabManager` with `context.watch<TabManager>()` and renders the strip
from it (titles and icons resolved by switching on `AppTabKind`: `newRelease` for a wizard,
`cloneRelease` for the clone wizard, `tab.release!.name` for an editor, `settings` for the
settings tab and `recentReleases` for the recent tab; the icon is a `TrackerIcon` for an
editor tab at 16 px, `Icons.new_releases` for the new-release wizard, `Icons.content_copy`
for the clone wizard, `Icons.settings` for the settings tab and `Icons.schedule` for the
recent tab). A wizard has no release to name it, so both wizards are titled by their menu
key, and the clone wizard has a source but the release it will make does not exist, so there
is no tracker to draw either. It dispatches
`selectTab` and, for closing, the shared close flow (`closeTabWithConfirmation`)
rather than `closeTabAt` directly, so a dirty tab gets the popup first. It renders nothing when there are no tabs. Like a
browser tab, the primary button selects the card and the middle button closes it;
the middle click is read from a `Listener` pointer-down event, because gesture
callbacks never report which button was used (a tap recognizer routes the middle
button to its tertiary callbacks, which `InkWell` does not have). The tab
card has no press ripple (`splashColor` and `highlightColor` are transparent), and
the hover tint is painted from the card's own hover state rather than by `InkWell`, because
`InkWell` resolves `hoverColor` once — when the highlight is created on hover-enter — and keeps
that colour until the pointer leaves, so a card that is hovered and then clicked would keep the
tint it had before the click. Painting it from the current state is what makes it disappear on
the click, and it is only applied to unselected cards: the selected one is already highlighted.
A card whose tab has `hasUnsavedChanges` shows a dot after the title.
`TabView` does the same and renders the active tab through `KeyedSubtree(key: ValueKey(tab.id))`, so switching tabs rebuilds the
widget, and shows `allTabsClosed` when the list is empty. It passes `tab.id` to
the editor, which is how the editor reports dirty state back.

`AppTabKind` values: `releaseWizard`, `cloneWizard`, `releaseEditor`, `settings`, `recentReleases`,
`systemCheck`. A clone tab carries the source it clones, which is the only thing it holds; the
release it will make has no record yet.

**Closing a tab:** the close decision is one shared path, `closeTabWithConfirmation`
in `tab_close.dart`, used by the strip's close button and middle click, by Ctrl-W,
and by closing the app. A clean tab closes directly, and a settings tab is always clean: settings
are written as they change, so it has no dirty flag and nothing to save. A tab with `hasUnsavedChanges`
shows an `AlertDialog` with three options — **Close without saving** (the danger
one, `colorScheme.error`), **Save and close**, **Cancel** — and a dismissed dialog
counts as Cancel. Before the popup is shown the flow selects the tab it is about to
name, so the user decides about the tab they are looking at rather than another one.
The controller `TabCloseController` owns the side effects only: `selectTab` moves the
selection to the tab the popup names, `saveTab` writes the manifest through
`ReleaseStore` and clears the flag, returning a typed result, and `closeTab` removes
the tab through `TabManager`. The flow itself is UI (it shows the popup), so it takes
a context, as `MainMenu` does for the open flow.
A failed write does not close the popup: the tab is kept and the popup shows the
error inside itself, so the user can retry or pick another option rather than losing
the work. The popup therefore only returns a choice that really closed the tab, or
Cancel.

`AppShortcuts` is an ancestor of every focus scope, so it maps Ctrl-W to closing
the current tab through that flow regardless of which tab is focused, a popup
route's focus scope included.
`AppCloseHandler` registers the `window_manager` window-close listener and sets
`setPreventClose(true)` so the toolkit does not close the window on its own; on
the close event it runs the only if none is cancelled. A clean tab is skipped.
On the answer that closes it first records the window as it is, through
`WindowController.record()`, because this is the point at which the app knows
what the window was for a whole run; the same method is what the window's state
changes call, through the callback the composition root registers on the
gateway. The answer is not shown, because there is no widget left that could
say a file was not written, and the close does not depend on the write.
`destroy()` fires the close event again, so the handler guards against
re-entering itself. `main.dart` calls `windowManager.ensureInitialized()`
before `runApp` so the listener can be registered, then
`windowManager.setTitle(appName)` — `MaterialApp.title` is not the window title
on the desktop runners, so the native title is set here.

**Creating a release:** `ReleaseWizard` (form) → `validateReleaseName()` →
`ReleaseWizardController.create()` → `ReleaseStore.create()` →
`widget.onCreated(release)` → `TabManager.replaceWizardWithEditor()`.
Failures are typed as `ReleaseCreationFailure.alreadyExists | failed` and the
widget maps them to localized snackbars.

`ReleaseStore.create()` checks the directory does not exist, creates it, writes
`release.json`, and returns the path. The two flags it writes are the ones it is
given: the settings' defaults for a release made through the wizard, and the
source's for a clone. The store decides nothing about them, so one call serves
both paths, and a release keeps the flags its manifest holds afterwards whatever
the settings say. `ReleaseAlreadyExistsException` is distinguished from generic
failures by the controller.

**Creating a clone:** `CloneWizard` (form) → `validateCloneName()` →
`CloneWizardController.create()` → `ReleaseStore.create()` → the copy →
`recentReleases.record()` → `widget.onCreated(release)` →
`TabManager.replaceWizardWithEditor()`. The create is the new-release one, so the
failure vocabulary is the same `ReleaseCreationFailure` and the widget maps it to
the same snackbars; the copy is what adds a failure the new-release create cannot
have, and a copy that cannot be written is a failed create that removes the folder
the create made, so a half-copied release is not left behind. The copy takes the
fields the user writes — every field the user fills, including `sceneUrl`, which has
no form row of its own, and the Upload draft's `parentForum` — and the poster: the
primary poster record with its URLs,
copied as a record of its own so the Upload section of either release cannot write
through the same map, and the poster file when it is on disk. The six fields the app
fills from the movie file stay at the defaults a new release starts with, because
they describe a different video, and no other record is copied, because the clone
generates and uploads its own images. A value a run wrote is not copied either:
`draftUrl` names the topic the source's draft was saved as, so a clone that kept it
would point at a draft it did not make; it starts without one and gets its own when
the feature is run there. The parent forum is what the user typed, so the next run
there is made in the same forum. The clone's save path defaults to the folder
the source is in rather than to the settings' default release directory, because the
user is making another release of the same scene and the neighbour is what they are
most likely to want; the folder button falls back to it when the field names a
folder that is not there. The warning the form shows is decided by `posterStatus()`,
a synchronous read of the source's manifest, the same way the Message section reads
the poster state; the controller answers with the state and the widget maps it to
one of the two warning strings, because a controller shows no text (rule 13).

The wizard's save path defaults to the default release directory from the settings, which is
`~/Documents/Releases` when nothing has been set; the folder button uses
`FilePicker.getDirectoryPath()` with the localized `dialogTitle`. The widget reads the value from
`SettingsController` and passes it to its controller, so the controller builds no dependency of its
own, and there is no loading state any more: the settings are already loaded when a wizard is
opened.

The tracker and release-type fields are `DropdownMenuFormField` (Material 3), which
opens its menu below the field. `DropdownButtonFormField` centres the menu on the
button and has no placement API, so it is not used. `selectOnly: true` keeps them
as selectors rather than editable text fields, and `expandedInsets: EdgeInsets.zero`
makes them take the parent's width — without it the field sizes itself to its
longest entry, which is narrower than the other form fields. The tracker entry's
`leadingIcon` is a `TrackerIcon`, so it is not `const`; the icon comes from the
asset registry rather than a Material glyph.

**Editor:** `ReleaseEditor` renders the `Release` the tab carries — name as a
heading with a tracker badge (`TrackerIcon` plus `Tracker.displayName`) and a
release-type badge (`releaseTypeLabel`) after it at a gap, because they say what
the
name is for and not where the row ends, and 12 px below it before Release Info,
the
gap
a section title has before its content, as the heading titles the page. Then the
field form for the release type. The stacked types use the fixed two columns,
with the poster area above them for the types that have one. The image folder is
the only type that is not stacked: its form has no fields the user writes, so
its columns are as many of at least 430 px as the space the page has, stopping
at two, because its section is a masonry read at the whole width rather than at
one column (`ai/image_folder_upload.md` §5). The page has no maximum width, so
the columns are the window's width less the padding it has always had; a form
capped at 1000 px could not be four. For the stacked types there are no columns
after the form's: each section is kept whole below it, in the order its
navigation lists them, at the width the page gives, and a section that is not
one of the page's columns is capped at the shared 1000 px maximum, which is a
maximum rather than a fixed width, so a section takes the width of the place it
is in when that is narrower. The photoset grid is the exception to the page's
column width, because it lays its own columns out from the two widths
`photoset_group.dart` gives it, as many as fit in the width the section is drawn
at.
The page is built inside the LayoutBuilder that decides the columns. The Message
section is at the whole width, in the stack of sections for a stacked type and
below the form and the sections for the image folder, and the Upload draft
section follows it in both. Single video's Release Info second column
  starts with `videoQuality`, followed
by `description` and `additionalInfo`. A video pack's second Release Info column
contains only description and additionalInfo; its Source folder section follows
Release Info with a full-width path row and capped aggregates. The Video section
is below Release Info at
the full width, with thumbnail on the left, video specs on the right, and the wide
path row below both. The thumbnail has no label row; its height matches the specs
column, lowering when its width requires a shorter 16:9 box. Screenshots,
Message and Upload draft follow at full width; Upload and Torrent use the
shared 1000 px section cap. Both boxes are 16:9, the shape of the
frames they show, so a video frame fills one without being
cropped; for the other types their height comes from the width the column gives
them. The poster box
shows the poster file the user chose, fitted inside the
box rather than cropped to it, because a poster is usually portrait; the
thumbnail box shows the frame ffmpeg wrote for the video, cropped
to the box. Neither box shows a smaller copy of the file: the box is the size
the widget draws at, and the file is what the tool wrote. An
empty box says what it is missing, and the message is the caller's rather than
one string for both, because the two video cases read
differently: no video is picked, versus a video that is there with no frame.
Both boxes are an `InkWell` with the same action as the button
that picks their file — the poster's choose button and the pick on the source
row — because that is where the user is looking; the video
box is not clickable while the probe is in flight, and it has no button of its
own because the source row already has the pick, and its
hint is only for the case where clicking it is what fills it. The poster box has
a choose button and a paste-from-URL button at the end of
its label row, and a remove button only when a poster is there, and it is the
focus a clipboard paste will be attached to later (§10). The
label row is the same height with or without buttons. For the other types the
two boxes in the two columns start at the same height: a row sizes itself to
its tallest child, and an icon button is taller than a label. The boxes render
nothing but the file they are given: no state of their own
beyond the widget's poster busy flag, no separate controller, and nothing about
them is recorded in `release.json`. The displayed poster image is capped at 35%
of the screen height; its label row and gap are additional. The poster's inner
image and label row share a narrower width inside the full-width slot. The
thumbnail has no label row and instead matches the specs column's height, lowering
when its width requires a shorter 16:9 box. Image processing is unchanged. Short
placeholders scale their contents to fit instead of overflowing. Which fields
are in which column is the widget's layout, not the field model: the scene link
field's row is below the poster area in the first column, and
`videoQuality` is first, followed by `description` and `additionalInfo`, in the
second column.
The Video section has its thumbnail and specs side by side, with the wide
path row below both at full width. The Stash row is the Stash widget's own, so the
editor builds no text
controller for it. Four field lists exist: the Single video one, the video
pack one (`ai/video_pack.md`), the single photoset one
(`ai/single_photoset.md`), and the photoset pack one (`ai/photoset_pack.md`);
the form is built from whichever one the release's type has.
The widget's column layout is a switch exhaustive over `ReleaseType`, so a type
added to the enum has to be given a layout there; the
compiler says so, which is what a runtime fallback used to do silently. The same
rule covers the switch in `MessageController` that decides
which shape the image block has for a type, the one in `MessageSection` that
decides whether the row of shapes is drawn, and the one that
names the two shapes.

A field list is data. `FieldSpec` holds the name `release.json` writes, the value a new release
starts with, whether the app fills it, whether it has a form row, and whether its value is a
byte count; `FieldList` is the list of
them for one type, plus what the user picks for that type (a file or a directory), the item type
its items are recorded with, and the item boundary the scan is given: whether the items are the
entries under the source or the source itself, because that is a rule of the type rather than of
the scan (`ai/single_photoset.md` §5). `hasField(name)` is what a controller uses to keep the
values it emits to the names its type has, because a scan counts the same aggregates for every type
it can read. `fieldListFor(ReleaseType)` is a switch rather than a map, so a type added to the enum
has to be given a field list there, and the wizard's option list is `ReleaseType.values`, so a type
cannot be chosen without one behind it, and the order the dropdown lists them in is the order the
enum declares them. A field list cannot hold a localized string, so
`fieldLabel(name, l10n, releaseType)` is the one place the names are turned into `AppLocalizations`
keys, and the editor's form, the Stash section and the Video pack section all call it — the section
for its table's column headers and for the detail lines, which are text rather than form rows;
`releaseTypeLabel(type, l10n)` in `release_type.dart` is the same for a release type. The answer is
the same for every type except the two names a single photoset words differently, because a model
is the same value as a cast and a set name the same value as a title (`ai/single_photoset.md` §4);
a name only one type has is that type's words for what it means, as the pack's
field is the case for the title or the actress name (`ai/photoset_pack.md` §3).
Which shape a row has — a button, a multiline box, one that grows — is the widget's.

`FieldValues` holds the values as plain strings keyed by field name — the same model at both
levels, the release and an item (`ai/release_structure.md` §3). Which names exist is the field
list, not this class. A new release gets the defaults of its type's field list when the store
creates it — Video Quality `SiteRip` for a Single video, nothing for a photoset pack or a video pack,
which have no defaults of their own — and `SiteRip` is a value the user writes the same way in every language,
so it is not an `AppLocalizations` key. A manifest is read into `FieldValues.fromJson()`, so a
loaded release shows exactly what its file contains rather than the defaults of a new one, and a
key the field list does not know is kept because the file is what the user may have edited.

The path the user picked is not a field: for a type whose source is a file the item is the file, and
its path is the record ID (`ai/release_structure.md` §2). The editor shows it as its own row, keyed by
`sourceRowKey`, and writes it through `setSource()`, which records the source and the item it is when
the picked path is a file; for a pack the items are what the scan writes, so picking a directory
records the source without creating an item.

`ReleaseEditorController` reads the release's own `fields` — plus the source, the poster
record, the dirty flag and `save()`. The widget binds
one `TextEditingController` per field, seeded from the model, and every write goes
through one path: `setField()` on the controller, then the field showing the
value. The field is only written back when the value did not come from that field
itself: echoing what the user typed moves the caret to the end and clears the IME
composition, which is what stops typing after one character. Writes from outside a
field — the probe, the date picker, the file picker, the link under the tag
row — do update it. The controller marks the tab dirty through `TabManager`,
which is the only listener, so the widget does not listen to the controller at
all.

Ctrl+S is handled by a `Focus` wrapper in the widget: key events reach it from
the focused text field through the focus chain, and this is the nearer handler,
so the key is answered here while a field inside the editor has focus. The
editor does not ask for focus itself — the content area is the default focus of
its subtree — so with nothing inside the editor focused the app-level map
answers the key. Saving writes the manifest and clears the flag; a failed write
shows a localized message. `AppShortcuts` is an ancestor of every focus scope,
so a popup route's focus scope reaches it too. The Stash row still takes focus
back to its input when its popup closes, because it owns that input's focus.

Every field is a text box except: the source row, which has a picker button at
the end of the row — `FilePicker.pickFile()` for a type whose source is a file,
`FilePicker.getDirectoryPath()` for one whose source is a directory — the
production date, which has a `showDatePicker()` button, and the genre tags row,
which has a link under the box instead of a button beside it, because the line
can be several lines long and a button on the row takes the width the text
needs. The link writes the line in alphabetical order through the same write
path a keystroke goes through, so the value it writes marks the tab dirty and
reaches the sections that read the values like a typed value does. The rule is
the pure function in `tag_sort.dart`; the widget reads the value from the model
rather than from the row, and the answer is written back, so a line already in
order writes nothing and does not mark the tab dirty. The date is stored as the
ISO `yyyy-MM-dd` text the field shows, so it round-trips without locale
formatting.
Description and additional information are multiline fields that grow with the
text; genre stays on one line and grows below when the text does not fit.
Additional information is labelled optional. Every field carries a `ValueKey` of its field name,
which is how the tests find a field without depending on which column it is in. A row shows
the words for a problem the last generation refused, and only a row the user can type into
shows it: the rows the app fills are not something the user can fix here
(`ai/description_template.md` §Validation).

**Reading the movie file.** Six fields — file size, duration, video type, video
format, video stream, audio stream, items 8, 9, 11, 12, 13 and 16 of
`ai/release_editor.md`, which are the fields from file size down in the right
column — are not editable: the app fills them from the file. They are drawn without
a border and with a muted background, so they read as text the app wrote rather
than an input, but they are still text boxes with `readOnly: true`, so their values
can still be selected and copied. The marker is `filledByApp` on the field spec, so the knowledge
lives in the field model rather than in the widget. For a video these are the fields ffprobe
reports; for a photoset pack they are the ones the scan counts (`ai/photoset_pack.md`).

A byte-count field is the kind of field whose value and the text shown in it
differ: the model stores the byte count, as item 16 asks, and the field shows it
in a human-friendly form as well — `9.5 GiB (10737418240 bytes)`, binary units,
one decimal place, the byte count alone when it is too small to have a shorter
form. Which fields are byte counts is the `isByteCount` flag on the field spec,
so the form reads that rather than a list of names it knows; the two are a single
video's file size and a video pack's total. `file_size.dart` derives that text
from the stored value, so it works for a value read from a manifest as well as
for one the probe wrote, and the word "bytes" comes from the `fileSizeDisplay`
l10n template rather than being written in the code. The same file also gives the
human form alone, for a place that shows a size in a fixed-width cell rather than
as the field's text — the Video pack table's size column — and a value with no
shorter form is the byte count there as well, so a caller does not handle that
case separately. The single write path writes the model and then the derived
text; the text put into a field is `_displayValue`, which is the value itself
for every other field.
`AppLocalizations` cannot be read in `initState` — Flutter asserts on an
inherited-widget lookup there — so the derived text is put into the field in
`didChangeDependencies`, which also updates it when the app's language changes.

`ReleaseEditorController.probeMovieFile()` checks that the path in the field points
at an existing file and calls `Ffprobe.probe()`, which makes one call —
`ffprobe -hide_banner -of json -show_format -show_streams <file>` — and parses the
output into `MediaInfo`. The controller returns a typed result and does not write the
fields: the widget applies the values through its own single write path, so the tab
becomes dirty and Ctrl+S saves them. The probe runs when the file picker sets the
path and when the path field is submitted (Enter); while it is in flight the row
shows a progress indicator instead of the picker button. A failure is mapped to a
localized message: `fileNotFound` → `movieFileNotFound`, `toolNotAvailable` →
`probeToolNotAvailable`, `probeFailed` → `probeFailed`.

**Writing the thumbnail.** The same flow then writes one frame of the video.
`ReleaseEditorController.thumbnailPath()` is
`<release dir>/images/<item path>/_rp_thumbnail.jpg` — nothing about it is in
`release.json`, so the path comes from the release directory and the item path,
which is the structure a multi-video release will use too. `generateThumbnail()`
creates the folder and calls `Ffmpeg.screenshot()` at half the duration `MediaInfo`
reports; a file ffprobe did not report a duration for is read from the start. That is
the same call the Screenshots section uses, so the file is the full frame at the source
resolution rather than a scaled-down copy of it, and there is no second, smaller file
for the box to show. The controller returns a typed `ThumbnailResult` and shows no
messages: the widget shows the file in the box and maps a failure to localized text.

Both boxes show an image only for a file that is on disk, which
`ReleaseEditorController.thumbnailOnDisk()` and `posterOnDisk()` answer. Flutter
remembers a failed load for the same path, so an image built for a file that is not
there stays empty even after the tool writes it: a box would never show an image the
app wrote in the same session.

The other half of the same cache is the image itself, keyed by the file path: a file
the app rewrites would still be shown as the image decoded from it the first time, so
replacing a poster already on screen showed the old one. The widget drops the cached
image for a path it writes before it builds again (`_evictCachedImage()`), for both
boxes.

Evicting the entry is only half of it. `Image` resolves its provider once and
re-resolves only when the provider key changes, and the key is the file path. So a
path that is rewritten with the same name is not re-resolved: the already-mounted
image keeps the stream it resolved the first time. The poster file is always
`_rp_poster.jpg`, and the screenshots, the screenlist and the photos keep their
names on a regeneration, so all three are the case the rule is about. The editor keys
the poster image with a generation that changes on every write; the three sections that
show generated images key every tile through `lib/feature/image_tile.dart`, with a
generation counter that changes when files are written. It moves once per file, because
every feature that shows a run shows it as it writes, so a tile is rebuilt and resolves
against the now-empty cache at the moment its file is written. The two halves are
`imageFromFile` and `evictCachedImages` in that file, and the counter is a widget's own
state where one widget shows the run, so it is passed in rather than held in the shared
file; for the photosets it is the state the editor holds for the two widgets that share a
run (`AGENTS.md` §5). The Stash popup is the same case with a file it
downloads: its poster preview is written under a name the scene id gives, so a different
scene is a different path, and the popup evicts the entry and keys the image with its own
counter for the case where the same scene is fetched twice.

The captcha image on the Settings page is the only image the app shows from a
URL rather than from a file, and it is not the case this rule is about: each
captcha is a different URL, so the key changes on its own. It is not stored
anywhere, because a captcha is not a record the app keeps
(`ai/pornolab_login.md` §3).

**Choosing the poster.**
`ReleaseEditorController.posterPath()` is the path the poster's record gives, resolved against
the release directory, because two posters cannot share one derived name
(`ai/release_structure.md` §4); the first poster record is the primary one, which is what
`ImagesManifest.primaryPoster()` gives, and posters belong to the release, so their records
have no item. The clone feature reads the same function, so there is one rule for which
record is the poster rather than one per feature. That path is what the box shows: there is
no smaller copy of the poster beside it, and no second file to write or to remove. A poster
with no record yet gets one at the release directory root, where the first poster of a
release has always been. `setPoster(sourcePath, format)` checks the file is there and that
its format is one of `posterExtensions` (`jpg`, `jpeg`, `webp` — the same list the file
picker is filtered to; there is no format sniffing). The format is the extension the path
has, which is what a picked file gives, or what the caller passes when the path cannot say
it — a downloaded file whose link names no format. It then writes the poster with
`Ffmpeg.resizeImage()` at no more than `posterMaxSize` (1200 px on the bigger dimension).
`min(maxSize, iw)` never makes a dimension larger, so a poster that is already smaller is
not resized. `removePoster()` deletes the file and the record for the primary poster, and
returns false when a file or the manifest could not be written. Both return typed results
and show no messages; the widget maps a failure to localized text.

The widget picks with `FilePicker.pickFile()` filtered to those extensions, shows a
progress indicator in the label row while the write is in flight, and builds again so
the box shows the poster it wrote. A failure is mapped to `posterFileNotFound`,
`posterWrongFormat`, `ffmpegNotAvailable` or `posterWriteFailed`, and a failed removal
to `posterRemoveFailed`. The mapping is one function, `_posterMessage()`, because the
picked file and a pasted link share it.

**A poster from a link.** `setPosterFromUrl(url)` is the same path as a picked file, so
the same checks and the same two files apply. It checks the link is http or https, and then
its format. A link that names one is judged from the extension in its path — not from the
whole string, so a link with a query is still a jpg — before anything is downloaded, so a
link that will be rejected is never fetched. A link that names no format cannot be judged
from its path: a StashDB image is `stashdb.org/images/<uuid>`, so what its response calls
the file is what decides, and that is only known after the download. The download goes to a
temporary file, because ffmpeg reads files rather than bytes, and that file is handed to
`setPoster()` with the format the link named, or the one its response named when the link
named none. ffmpeg reads a file by looking at its bytes, so the temporary name needs no
extension in it. The temporary file is deleted afterwards: it is not part of the release. A
bad link is `PosterFailureKind.invalidUrl` and a failed download `downloadFailed`, mapped to
`posterUrlInvalid` and `posterDownloadFailed`.

The widget reads the link from the clipboard with `Clipboard.getData(Clipboard.kTextPlain)`
— the text format, which is what a link is and the only format Flutter's clipboard API
has — because reading the clipboard is a UI action, like the file picker; the download
itself is a side effect, so it belongs to the controller. Writing to the clipboard is the
same kind of UI action, so the copy buttons in the Message section are in the widget as
well. `ImageDownloader` and `StashClient` are the two Dart paths in the app that make a network
request, and they share one `HttpClient` provider entry that `Provider` closes. uptooda makes its
own requests, but it is a process the app runs rather than Dart code, so it does not go through the
client.

ffmpeg is used for this because `dart:ui` cannot encode a JPEG or WebP —
`ImageByteFormat` has no such format — so decoding and re-encoding an image needs an
external tool. It reads WebP natively and applies the orientation an EXIF tag gives a
JPEG, so a phone photo comes out the right way round.

The poster is written when it is chosen, not on save, and it does not take part in the
dirty flag: `release.json` stores no poster path, so there is nothing to save. Writing it
stamps `lastEditDate` in the manifest through `ReleaseStore.touchLastEdit()`, which records the
release changing rather than its fields changing, and only the timestamp is written so the values
the user has not saved stay unsaved. The
widget keeps a `_posterBusy` flag for its own progress indicator, which is widget state,
not controller state.

The formatting rules are in `MediaInfo`, not in the UI: codec ids are shown as the
names the document uses (`h264` → `AVC`, `aac` → `AAC` with its profile, which the
document writes for audio but not for video), the frame rate keeps its fraction
(`29.970 (30000/1001) FPS`), the container is the name the demuxer list is known for
(`mov,mp4,...` → `MP4`), and a part ffprobe does not report is left out rather than
guessed. The first stream of each type is the one shown.

**Generating screenshots.**
`ScreenshotsSection` is below Release Info at the full width for a single video (§2): its title,
a `Slider` (3-20 here; the minimum is the section's, not the generation's, and the Video pack
section allows 0) for the count, and the Generate button below the slider. The label, slider
and count stay on one row. The shared 1000 px cap limits the controls, not the
image grid. With no item the section
shows the placeholder saying to select a video first and shows no controls, and its title row
has no button, because nothing there can run without a video. The count text has a fixed width,
and the button is a loading button — it stays in place and is disabled, with the spinner overlaid
on top, so its size is fixed by its label. The button reads "Generate", or "Regenerate" once
images exist. The count is widget state — the widget owns the slider value
and passes it to `ScreenshotsController.generate(item, count, onRecord)`, which does not
hold it. The rules that write the files are `ImageGenerator.generate()`: it checks the
file, probes it for the duration, computes the key-frame times as the centre of each of
`count` equal segments, creates `images/<item path>/`, calls `Ffmpeg.screenshot()` once
per screenshot — a key frame at the original resolution, written as a JPEG — and then
`Mtn.screenlist()` once, with the rows the duration gives: one frame per minute, at
least 16 and at most 96 frames, 4 per row, so a duration that is not a whole number of
rows is rounded up — that is `ImageGenerator.screenlistRows()`, tested on its own. It
reports each file as it writes it, as a path relative to the release directory, and what
stopped this item, if anything; it does not record them, because a record is a file plus
the item it belongs to, so the controller maps each report to a record and writes
`images.json` — the item the image belongs to, the kind, the path relative to the
release directory, with an empty `urls` map until the Upload section fills it —
replacing the records this run writes, so the poster, the copied photos and the records
of other items are kept, and returns a typed result. The widget maps a failure to
localized text and shows the images that are on disk in as many columns as the section width fits,
each tile capped at 500 px, packed as the masonry §7 describes with the screenlist first, so it is
the top of the left column and the frames fill the columns after it. Nothing spans in this grid:
every frame is above the span ratio, so each tile stays in one column; the
packing is called with a maximum span of 1. A tile is the shape its file reports rather than an
assumed 16:9, because ffmpeg writes a frame at the source resolution; a file whose header cannot
be read is laid out as a square, the same rule the photoset grid uses. The gap is between the
columns as well as between the rows: the packing counts it in the height of each tile, which keeps
the rows apart, and the drawing uses the same gap between columns. The name under a tile is
centred, which is the shared tile's rule and so the same in the other sections.
The grid can be taller than the window, which is why the editor puts the section in a scroll view.
What the section shows is the records of the item plus the records the run in progress has
reported, held as widget state and cleared when the run ends, so a frame appears as it
is written rather than at the end, and a regeneration does not blank the section while
it works. A run that does not finish still records and returns what it wrote, so a
screenlist that failed does not hide the screenshots that succeeded; the widget evicts
the cache for each file as it is reported and bumps the generation for that file, which
is what the rule above requires. When the run ends the section calls the function the
editor passed it, so the Upload counters are read again (rule 3). `ImagesStore` reads
and writes `images.json`; a missing or unreadable file reads as an empty manifest, so
the section shows nothing until the first generation.

**Reading the picked folder.** `ai/photoset_pack.md` is the spec, and
`ai/single_photoset.md` the one for a single set. The feature is three parts:
the scan action at the end of the Source folder section, the list of sets for
the pack, and the section showing the picked photos, which is the same code for
both types, placed below the form at the width the page gives, in the order the
navigation lists it, with the Pick button as the first row below its title and
the photos as one grid. The list is a section of its own and is placed only for
the pack: the title it gives itself, the row naming its two columns, and the
line naming each set the scan read; a single photoset is one set, so it has no
list, and the words a list would need are null for it, and what is null is not
drawn (`ai/picking.md` §7, `ai/doc.md` §2). The rows the feature used to draw —
the path the user picked, the counts the scan took from the folder, and the
count the pick wrote — are form rows and are the Source folder section's now, as
they are for every type whose source is a folder. Nothing is shown before a run,
because opening a release is a read and changes nothing: while a scan reads the
folder, the widget that asked for the run draws its progress row, and the list
section draws the lines of the sets the scan has read so far; a single photoset
has no list, so for it the scan's row is the only thing drawn. The pick draws
its own progress row in the section showing the pictures and shows the photos in
its grid as it copies them, and hands the count it wrote to the editor's write
path at the end of the run. The state the three parts read is the object the
editor builds and gives to them, because the drawing helpers read the same state
and two of the parts show what one run reports (`AGENTS.md` §5). The strings are
resolved per type, because "photosets" and "the folder with the photosets" read
wrong for one set. `PhotosetController.scan()` calls `PhotosetScanner` with the
item boundary its field list has — the entries under the source for a pack, the
source itself for a single set — records each item as the scan reports it with
`type: photoset` and the per-item count, and returns the values it counted for
the editor's single write path — the feature has no write path of its own — kept
to the names the type's field list has. What a run has done is reported through
plain callbacks the editor gives the state when it builds it, as the Upload and
Screenshots controllers do (rule 3). The scanner decides which entries are items
and which are photos through a reader interface, so a format can be added
without changing the scan, and reports what it could not take rather than
guessing at it: entries at the top level that are not photosets, photos whose
header could not be read, and display names two items would share. Order is the
order the source gives: for an archive the order of its entries, for a directory
name order, because a directory has no order of its own. An archive that cannot
be read is an empty set, as a directory that cannot be listed is — one entry
does not fail the whole source. The dimensions come from the file header, not by
decoding the image, and the minimum and the maximum are decided by pixel area
across all photos, with the landscape preferred when the same area is present in
both orientations (`ai/photoset_pack.md` §3); the formats are the distinct
extensions among the counted photos, lowercased and sorted, the same rule as the
video formats. The scan reports what the folder has; the rule that an all-jpg
set lists nothing is the message's, applied to the value a render reads, not to
the field value does not write a line for a post whose images are all jpg
(`ai/description_template.md` §Variables). The name a tile of a grid that mixes
sets shows is derived from the item path, because the stored path is the record
ID.

**Reading the picked folder for a video pack.** `ai/video_pack.md` is the spec. `VideoPackSection` is
  the section below Release Info and the Source folder section at full width for a video pack: its title,
  the Number of screenshots slider, and the Scan and Generate buttons below the slider at the
  shared 1000 px controls cap; the videos as a table with one row each, and what the two runs could not do,
listed by name;
nothing before a scan, but a release opened from a manifest shows the items its file records. A row shows
the name, the size, the duration, whether the item has a screenlist and how many screenshots it has, and
clicking it shows the values the row does not. The name is the path relative to the source, because that
is the record ID and two files in different subfolders can share a file name, and the columns are named
by the labels their fields have; the size in a cell is the human form alone, because a fixed-width cell
cannot hold the byte count as well, and the values are shown as the model holds them. The value columns
are right-aligned so the numbers line up and a header follows its own column; the name is not a number,
so it is not aligned as one. A flag column shows a checkmark or a count, and a count of 0 is shown as
nothing, because a flag column that says 0 reads as an error rather than as an absence. Which rows are
open is widget state, keyed by the item path. `VideoPackController.scan()` calls `VideoScanner`, records
the items it found with `type: video` and the values the probe reported for each, returns the values it
counted for the editor's single write path, and reads the items back for the section, as the photoset
controller does.

`VideoPackController.generateImages(count, onRecord)` runs `ImageGenerator` for every
item, in the order the scan recorded them, reports each record as its file is written,
and records what the run wrote in `images.json` once for the whole run, because a pack
is tens of items and one write per item would be tens of writes for one action the user
asked for once. The open row shows the records of its item plus the ones the run in
progress has reported, so a frame appears as it is written rather than at the end, and
the section calls the function the editor passed it when a run ends, so the Upload
counters are read again (rule 3). The slider here allows 0 to 20 and starts at 0,
because a run over many files can be asked to write only the screenlist; the button is
disabled while the release has no items, and there is no "Regenerate" variant, because
the run replaces what it writes either way. A tool that is not available stops the run,
because it does not become installed while the app is open; a file that failed does not
stop the next one, as one file does not fail the scan. What the run could not do to
individual files is a report line with the scan's lines, because a run that did most of
them is not an error; what it could not do as a whole — a tool not installed, a manifest
that could not be written — is a message, the same text the Single video section shows.
A re-scan replaces the items, so the lines naming files that are no longer items are
cleared with it, as the open rows are.

**Picking photos from a pack.** `ai/picking.md` is the spec. `PhotosetPicker` is the rule as a pure
function: the count is what the popup asked for, taken as far as the pack has, and the value the
popup's slider opens at — which is its minimum, so the user can only raise it, to a maximum of 100 —
is `clamp(ceil(5% × total), 5, 50)`. The count is divided either across the sets by largest remainder
with each set capped at its own size and no floor per set, which is what leaves a set whose share is
below one photo with nothing, or placed evenly across the whole pack as one group. The photos inside a
group are the centres of evenly spaced intervals, and that one formula serves both ways. When the
popup asks for the extremes, the smallest and the largest photo by pixel area are among the picks, and
each one that is not replaces the pick nearest to it, so the run copies exactly the count asked for.
Ties are broken by the order the source gives, so the same input gives the same output, except on an
equal area where the comparison prefers the landscape — the same tie the scan's fields use
(`ai/photoset_pack.md` §3), so the photo the run guarantees is the photo the field names. The rule
reads counts, and the dimensions only for the extremes, on the comparison the scan uses for the
fields it writes.

`PhotosetSection` draws its Pick button as the first row below its title, at the
width a title-row action is drawn at and at the left of its row, because a row
stretches a control it does not fill (`ai/doc.md` §2). It is disabled until a
scan has run because what the popup opens at is what the scan read. Pick opens
the popup — the extremes checkbox, the choice of strategy, and the slider
for the count — the values are the popup's own widget state, opened at the
rule's on every open rather than remembered from the last popup, and the run
happens on the popup's answer: a dismissed popup is not an agreement, so Cancel
runs nothing (`ai/doc.md` §2). `PhotosetController.pick()` copies the photos the
rule picked into the release under the display name — the release folder mirrors
the structure the user picked for the images that are copied into it — and
records them as `kind: photo` with `item` set to the set's path, replacing the
photo records this run writes while the poster and the records of other kinds
are kept. The run writes a preview thumbnail beside each photo it copies, for
both photoset types — a JPEG copy capped at 800 px on the biggest side, skipped
for a photo already within it, named from the photo, and recorded nowhere, so
nothing about it is uploaded (`ai/picking.md` §8) — and a tile draws that file
when it is on disk and the photo when it is not. The picked photos are one grid,
split by kind for both types, so the order across the grid is not the order the
source gives: within a kind it is the order the source gives the sets and,
within a set, the order it gives the photos, which is what grouping by kind
means (`ai/picking.md` §7). The message still groups them by set
(`ai/photoset_pack.md` §7), because that is a list rather than a grid, and a
tile says which set its photo is from where the grid mixes sets, because nothing
else does. The grid is as many columns of `photosetColumnWidth` as fit in the
space it is given, and what those columns cannot use is shared out rather than
left as a strip at the right, so the space is used up; a photo at or above a
ratio of 1.2 spans the number of columns that makes it `photosetLandscapeWidth`,
which is what makes a landscape read as a landscape rather than as a small tile,
and a span starts where all of its columns are free, so the others keep a gap —
filling it would put a photo out of the order the source gives. The columns have
no gap of their own, because a spanned column must be exactly as many of them as
the two widths say: the space between two tiles is the padding inside them. The
grid lays its columns out from the width the section is drawn at, not from a
page column, and the grid is
split by kind for both types. A tile labels itself with its file name, and with
the set it is from only where the grid mixes sets, which is the same rule for
both types (`ai/picking.md` §7): a grid with one set has no other set to tell
its photos from, so it keeps the one line. The ratio comes from the header, read
synchronously, because a grid cannot be laid out before it knows the shape of
each tile and a widget builds synchronously — the same reason
`ImagesStore.loadSync` exists. A photo whose header cannot be read takes a
square tile. The grid places by position rather than by nesting, because a tile
can span columns. The count of what a pick wrote is a field value, so the
section
hands it to the editor's write path at the end of the run rather than showing
it, and the row shows nothing until a run has written it: the feature shows what
is on disk. A photo that could not be read or written, and a set with no photos,
are reported rather than left out. For the pack a set with no photos is a line
of the list with 0 against 0, because the scan recorded the set and the run
picked nothing for it; a single photoset draws no list, so it is shown nowhere,
and the grid has no column for a set with none in it. Re-picking writes the same
names, so the tiles are keyed with a generation that moves on each photo the run
writes, as the rule above requires; that generation is the shared state's rather
than the widget's counter, because the drawing helpers read the same state
(`AGENTS.md` §5). The notice the sections that read `images.json` register with
the editor is given at the end of a run that wrote something, because a run that
records photos changes the counts the Upload section shows, and its placeholder
is gated on a photo being there (`ai/picking.md` §7, `ai/upload_images.md`).

mtn exits with a non-zero code when it prints a warning, including for a shot it skips,
even when it wrote the file, so the app decides by the file on disk rather than by the
exit code. Its flags turn blank skipping off (`-b 2`): with the default `-b 0.80` mtn
skips a frame it reads as blank and leaves that cell empty, so the grid can end with an
empty frame that is not a frame of the video, which the app does not want. `-P` is on
every call the app makes to mtn, not only the screenlist one, because without it mtn
pauses at the end of a run and does not exit on Windows; on Linux it changes nothing,
so the same arguments work on both.

The command the app builds for a screenlist, and what each flag is:

```
-w 1200                            # width in px
-c 4                               # columns
-r <rows>                          # the rows the rule above gives
-g 1                               # gap in px
-k 252525                          # background colour
-b 2                               # blank skipping off
-L 4:2                             # info text upper left, time lower right
-f <font path>                     # the font `FontStore` wrote, as a path
-F FFFFFF:12                       # font format
-q                                 # quiet: errors only
-P                                 # no pause at the end, on every call
-O <output directory>
-x _rp_screenlist                  # name without the extension
-o .jpg                            # the extension added to it
```

The `-F` value is mtn's font format string. The app passes it as one value and
does not read its fields, so the order inside it is the tool's. Its font field is
the timestamp font, and the fields are split on `:`, so a path with a drive colon
cannot be passed there and an empty field is not accepted; the timestamp takes the
tool's defaults.

The font is the one the app ships (`ai/bundled_native_tools.md`), and it reaches
the tool as the path of the file `FontStore` wrote, defined once as
`FontStore.fontFileName`, because libgd resolves a font name only through
fontconfig's own configuration and not through anything the app writes. A font it
cannot open is not a failure: the screenlist is still written, without the info
text.

**Upload images:** `UploadSection` owns the hoster selection and the layout,
`UploadController` owns the side effects. The selection is widget state, checked by
default for every hoster in `hosters.dart`, and is passed to `upload()` as the registry
records, because a call needs to know which hoster reads a credential; the controller does
not hold it. The controller reads `images.json`, builds the
work list per hoster from the records with no entry for that hoster — the skip rule: an
uploaded image is skipped, a failed one is tried again because nothing was recorded for
it, and an unselected hoster is never in the list — reports the state for each hoster
before it runs, and runs each hoster as a sequential loop, one image at a time, while the
hosters run at the same time through `Future.wait`. There is no retry: the tool's own
retries are used with their defaults, and a failed upload records nothing. Only successful
URLs are stored, so the presence of a hoster key in a record is what "uploaded to this
hoster" means. `images.json` is one file written by several hosters at once, so the writes
are serialized with a lock, and the file is written after each upload rather than at the
end, so a run that is stopped keeps what it already uploaded.

Progress counts against the images in the release, not against the items a run happens
to pick up, so the state read at open and the reports a run makes are the same measure
and a bar never moves backwards. The controller reads `images.json` and reports, per
hoster, the images uploaded to it over the images in the release; the widget reads that
in `initState`, as the other sections read what is on disk, keeps it as its own state,
and draws a bar for every hoster in the list — including one whose credential is
missing, because the bar shows what that hoster has regardless of whether it can run —
so a bar exists before anything runs and a release opened with everything uploaded shows
full bars. A run reports the state it starts from and then one report after each item. A
hoster with none of the release's images is 0/0 and shows an empty bar, because the bar is the
share of those images this hoster has and it has none; the count next to it is what says there is
nothing to do. A release that has neither a poster nor a screenshot has nothing this section could
upload, so it shows the placeholder saying what has to happen first instead of the list, and the
placeholder waits for the pair rather than for one of them, so a poster alone does not dismiss it.
The count is the count the release has, so a generation run that adds images changes it, and the
counters and the placeholder condition are read again when such a run ends, because a run can be
what makes the release have the images: the section registers its rebuild with the editor, which
calls it, because the two sections cannot see each other (rule 3). The entries are updated rather
than replaced, so a bar does not move backwards. A bar below full is the only display for a per-image failure;
the log is what the developer reads. Only `toolNotAvailable` and a failed `images.json`
write are shown as a message, because those are the cases where nothing can happen at
all.

The parser decides by the `success` field, not by the exit code: the tool exits 1 for a
failed upload and 0 for an unknown hoster, so the exit code cannot tell them apart, and
output with no JSON on stdout is `noResult`. The failure kinds are `toolNotAvailable`,
`timeout`, `noResult`, `uploadFailed`. `UploadSuccess` carries only the URLs, because the
caller already knows the hoster and the file.

**Generating the message:** `ai/description_template.md` is the spec. `MessageSection` owns the
title line and the text box, `MessageController` owns the render and the write. `generate()` reads
the two templates and the style through `TemplateStore` (the asset bundle is a constructor
parameter, so the service reads no static), builds the values — the fields as `release.json` writes
them, plus `name`, `tracker`, `releaseType`, `posterUrl`, `appVersion`, and the
two block variables, `screenshotSection` and `appSignature`; `tracker` and
`releaseType` are the technical names, because a template is written in the
language the tracker publishes in and writes its own words, so the app can only
provide the ID — only the
release's own field values, because the renderer has no iteration and no template lists items, so a
per-item value is not something a template can read — renders the post
text and the title through `TemplateRenderer`, and writes them to `message.txt` and `title.txt`.
The app signature is `appSignature.txt` rendered with the same
values, and it is empty when the Message section's checkbox is off; the flag is
one of the values the snapshot holds, so turning it off is a change to what a
render would produce and clears the box like a field does.
The files hold exactly the text the section shows, with no trailing newline, so the file, the box
and the pasted post are the same bytes; these are the only persisted files that do not end with a
newline. An edit in the box calls `saveText()`, which writes the file immediately, like the poster
writes its file, so the message is not part of the save and not part of the dirty flag. The title
has no write path, because it is read-only. A tracker with no title template renders an empty title
rather than failing, because the post text does not depend on it. A type with no title at all
(`hasTitle`) renders no title and writes no `title.txt`, so a release folder of such a type holds no
title file. What the section draws is what there is: no title line while there is no title, and the
placeholder rather than a box while nothing has been generated, the same shape the Screenshots section
has when it has no images. The Generate button below the app signature checkbox and, when present, the screenshot layout option is the part that stays, because it is
what can run —
that section hides its controls only when there is no item — so a message can only be typed after
something has been generated.

The renderer is a hand-written subset of the mustache grammar: variables, conditional and
inverted sections, style slots, `{{blank}}`, and block variables. It reads one line at a time,
so a section cannot span lines, and a line that renders to nothing produces no output line —
that is what keeps a skipped optional field from leaving a blank line. Consecutive blanks
collapse to one, because an optional field can be empty and two `{{blank}}` become adjacent
when it is. Leading and trailing blanks are trimmed.

Only `siteNumber`, `description` and `additionalInfo` are optional, and the template wraps
those in conditional sections. The image variables are empty when nothing has been uploaded.
Which hoster and which URL type a variable reads come from the constants at the top of
`message_controller.dart`: `realPosterHoster` and `mockPosterHoster` name the hoster the post's
poster comes from for the two runs, and `posterHoster` is the getter that picks which one applies —
fastpic for a normal run, `rptest-a` for a `--dev` run, where the first test hoster stands in for
fastpic so a development run produces the same shape of message and the backup block names the
second test hoster. `posterUrlType` is the type the poster uses. The screenshot block groups its
images by hoster, so it needs no rule for choosing one; a record appears under every hoster it was
uploaded to, with `imageUrlType` as the link and `thumbUrlType` as the picture. These are
per-tracker rules, so hardcoding them is the first-version choice rather than the design, and they
are not style keys: the style is appearance only. The path the user picked is not a value a
template can read, because a local path is not something a post shows. Only the release's own
field values are values; a per-item value is not one a template reads, because the renderer has no
iteration and no template lists items.

**Uploading a draft:** `ai/uploading_draft.md` is the spec. `DraftSection` owns the row, the
button and the link; `DraftController` owns the gates and the call, and reads the subject and
the message from `title.txt` and `message.txt` through `MessageStore.loadSync` — the two files,
not the text in the box, because the files are what the Message section owns and what a post
would be made of. A run is the two requests the spec describes: `GET
https://pornolab.net/forum/posting.php?mode=newtopic&f=<forum id>` for the page the form token
is read from, then `POST https://pornolab.net/forum/ajax.php` with the fields the form posts,
as `application/x-www-form-urlencoded; charset=UTF-8`. The forum id is the `f` parameter of the
URL the user wrote, which is the only part of it a request can be built from; the value itself
is stored as written. `draft_id` is 0 for a draft the app has not saved, and otherwise the
`draft` parameter of the link the release holds, so a second run updates the draft it made
instead of making another one; `is_tpl` is not read, because the app does not make a topic of
that kind. An answer that says the stored draft is gone is not a draft to link to, so the client
asks again with 0, which is the call that makes a new one, and the link the release keeps is the
new draft's; the new draft is asked for once, so a second such answer is what the run ends with.
The client is behind an interface, as `StashClient` is, so no test reaches the network, and the
rules it applies — a forum id read from a URL, the form body, a token read from a page, an
answer read as JSON — are functions on the interface, exercised directly. The token is cached in
the client, which is the only state any service holds, because the site ties it to the session
rather than to a release; an answer that says the token was not accepted drops the cache without
retrying, because the page would give the same one.
The request carries `User-Agent: ReleasePrepper/<version>`, built from `app_info.dart` rather than
a generic client string, so the site can identify the version it is talking to; the name is written
as one word because a product token is one word. No `Referer` is sent, because the app is not a
browser and has no page to be referred from.
Redirects are not followed, because a redirect to the login page is what a cookie the site does
not accept looks like, and following it would turn a clear answer into a page with no token. The
body is read as the charset the response declares rather than as what the app assumes, because the
site's pages are in windows-1251 and reading them as UTF-8 is what a run failed with; a charset the
app has no codec for, or none declared, is read as Latin-1, which cannot fail — the values the app
reads out of a response are ASCII, so an encoding it does not know is not a reason to lose a run,
and the text it produces is only what goes to the log. The limit is the 60 s one `ToolRunner` has.
The request and the answer are written to the tool log
with the cookie as the redacted marker, and the page is logged as the token read from it rather
than as its HTML, because a page is not an output line. The answer's headers are recorded with it,
except the ones that carry a credential, because a credential in a log file is a copy of something
the user keeps private — the same rule the cookie follows. A request that gets no answer is recorded
with the failure entry, so a call that failed before a response is not left as a request with
nothing after it; the reason is what the exception reported, and it goes to the log rather than to
the user.
The site's `error_msg` text is never shown to the user: only `error_code` 1 is known, so the
other codes are one result and the text goes to the log. What a run answered is shown as text,
and the link it is given is written through the editor's single write path, so the tab becomes
dirty; the link is the result, so there is no "draft saved" string, except for the run that had
to make a new draft, which says so because the link the release holds changed and the user cannot
see why otherwise. A link the release already has is shown even after the Message box was reset,
because a stored link is not something a reset takes away. The copy button next to the link is the
same call the Message section's copy buttons make, because the text is what a user takes to
another post, and it says nothing when it works, as they do.

**The tool log:** every call `ToolRunner` runs is written to
`<release_dir>/_rp_logs/log_<date of the first entry>.json`, one JSON object per
line, as the tool speaks. An entry carries the date (ISO 8601 UTC), the tool,
the input, the stream, and the line; the input is repeated on every entry so an
entry stands on its own, and a final entry records the exit code. Lines are
split on newlines only, so the carriage returns a tool uses to redraw a progress
line stay inside the recorded text; the raw output is accumulated separately for
parsing. The first existing log file is appended to, otherwise a new one is
created named with today's date. Writes are serialized with a lock, because
several hosters write to the same file at the same time. Recording every tool
call rather than only uptooda is a deliberate broadening of the spec.

**Menu:** `MainMenu` is a `MenuBar` with `File` (`New Release`, `Open Release`,
`Save`, `Close tab`) and `Help` (`About`). `New Release` calls
`MainMenuController.onNewRelease()`, which asks `TabManager` for a wizard tab;
`About` opens `AboutPopup` through `showDialog`. All four File items carry
hotkey hints (Ctrl+N, Ctrl+O, Ctrl+S, Ctrl+W), drawn by `_itemLabel`: gray,
right-aligned with a 60 px minimum gap — the row fills the item because a
vertical menu wraps each item's child in an `Expanded`, so the hints line up at
the right edge. `MenuItemButton` cannot style its own shortcut label — it renders
it with the item's text style and a fixed spacing — and it does not handle the
key either: `MenuItemButton.shortcut` only shows a hint, so the hint is drawn by
the widget from `AppLocalizations` keys and the keys are handled by
`AppShortcuts`. The items and the keys call the same callbacks, so a menu action
and its shortcut do the same thing: `Close tab` calls the shared close flow, the
same path as Ctrl-W and the strip. `Save` is disabled when the selected tab is
not an editor tab and `Close tab` when no tab is open, which is why `MainMenu`
watches `TabManager` for that state.

**Opening a release:** the menu item and Ctrl-O both call the shared flow
`openReleaseWithErrors` in `release_open_flow.dart`, which calls
`MainMenuController.onOpenRelease(dialogTitle: l10n.chooseReleaseFolder, initialDirectory: ...)`,
which delegates to `ReleaseOpenController.openRelease()` — `FilePicker.getDirectoryPath()`
then `ReleaseStore.load()` — and returns a typed result. `initialDirectory` is the default
release directory from the settings, read by the widget from `SettingsController` and passed
down, the same way the wizard's folder button does it (rule 4: the controller builds no
dependency of its own); an empty value is passed as no directory, so the picker opens wherever
it would otherwise. `MainMenuController` does
not show messages; on `ReleaseOpenSuccess` it records the release in the recent list and asks
`TabManager` for the editor tab for that directory, and returns the result unchanged. The flow maps the
result to localized text:

| Result | Behaviour |
| --- | --- |
| `ReleaseOpenSuccess` | the entry is recorded, the editor tab for that directory is opened or focused, no message, flow ends |
| `ReleaseOpenCancelled` | nothing shown — cancelling is not an error, flow ends |
| `ReleaseOpenFailure` | error popup, then the flow repeats or ends |

The popup is an `AlertDialog` with `openReleaseError` as its title and the reason
as its content; `Close` ends the flow, `Choose another folder` repeats the pick.
A row of the recent list calls the same flow through `openReleaseFromPathWithErrors`, with the picker
skipped, so a failure reads the same from a row as from the menu item; that popup has only `Close`,
because the row names a folder the app has already read and there is nothing to choose again.
The reason comes from the failure kind:

| Kind | Reason key |
| --- | --- |
| `folderPicker` | `folderPickerFailed` |
| `manifestNotFound` | `releaseManifestNotFound` |
| `loadFailed` | `releaseMetadataInvalid` |

The retry loop lives in the shared flow, not in the controller: the controller
returns a typed result and the flow decides the UI. A dismissed dialog counts as
`Close`.

The error cannot be shown inside the folder picker itself: on Linux `file_picker`
calls `org.freedesktop.portal.FileChooser` over D-Bus, so the dialog is a separate
process and the app only receives the chosen path — there is no validation hook.
The same is true for the plugin's Windows and web implementations. Showing the
error inside a picker would require a Dart-implemented picker, which is a separate
component.

`ReleaseStore`, `TabManager`, `ReleaseOpenController`, `RecentReleasesController` and
`MainMenuController` are built by `appProviders()`; `MainMenu` reads the controller from the provider
scope.

**Saving:** `MainMenuController.onSave()` delegates the write to
`TabCloseController.saveTab` — the same path the close popup uses — and returns
whether it succeeded. The shared save flow `saveCurrentTab` in `main_menu.dart`
does nothing for a tab that cannot be saved (no tabs, or a wizard with no
release) and maps a failed write to `releaseSaveFailed`; it is used by the menu
item and by Ctrl+S. The editor's own Ctrl+S handler is nearer in the focus
chain, so it wins while a field inside the editor has focus, and the app-level
map answers the key otherwise — which is what the per-widget patches used to do
one case at a time. Both paths write the manifest through the same store, but
only the app-level one records the recent entry with the date the write stamped
(`ai/recent_releases.md` §3); the editor's own path does not.

**The recent list:** `RecentReleasesController.record(release)` is the entry rule — the entry for the
release's directory is updated or added, the entry opened least recently leaves when the list reaches 50,
and the file is written. It is called by the three paths that touch a release, and only when one of them
succeeds: `MainMenuController` after an open, `ReleaseWizardController` after a create,
`TabCloseController` after a save that wrote the manifest. The dates it stores are the values the release
object has at that moment, so a save refreshes the edit date with the stamp the write put in the file,
and a write that failed is not recorded. The table does not read `release.json`: the values are what the
last record left. What decides which entries are shown is an existence test per entry, asked once
when the tab opens — that is the same fifty file reads the stored values exist to avoid — and an
entry whose folder or file is not there is dropped from the list and from the file with it, so a row
always names a folder the app can open. A file that is there but cannot be parsed is not dropped and
reports itself when the row is clicked. The table also draws the immediate
default release directory that hold a `release.json`, listed when the tab opens; those are not
entries, so a row shows the name and the path and nothing else and nothing is written from them, and
a folder in both is one row with the values the index holds. The page passes the directory it reads
from `SettingsController`, as the open flow and the wizard do, and asks for both checks in a
microtask, because a controller that notifies while the frame that created it is still building
marks the provider scope as needing build while the framework is locked. The model is written first
and the widget shows it, the same order as the editor's write path; a write that fails does not
change what the table shows, so the page says the file was not written, as the settings page says
the same for settings.json.

**Native tools:** `lib/service/native_tools/tool_locator.dart` decides where a
tool's executable is: the app bundle first, then PATH. A tool declared with a
bundle directory and no path fallback is bundled-only, so a system install of it
is never used — for uptooda that is the whole point, because the bundled copy
carries the modified upload scripts, and mkbrr is the other tool declared that
way. ffmpeg, ffprobe and mtn are declared with a bundle directory and the
fallback, because either copy is the same tool and their binaries are too heavy
to commit (`ai/bundled_native_tools.md`). `NativeTool({required name, optional
bundleDirectory, optional pathFallback})` is what says which case a tool is, and
`ToolLocation` is `ToolFound(path, ToolSource.bundled|system)` or
`ToolNotFound`. A file in the bundle is accepted on the same terms as one on
PATH: the execute bits, so a copy without them is not found and the fallback is
what the app uses instead. The check is made when a call starts, so a copy added
while the app is running is used by the next call. The PATH lookup is done in
Dart rather than with `which`, so `ToolRunner` stays the only code that runs a
process.

`ToolRunner.run(tool, arguments, releaseDirectory:, optional environment, optional
onOutput, optional timeout)` returns a typed result —
`ToolRunSuccess` (exit 0), `ToolRunFailure` (non-zero exit, with `exitCode`),
`ToolRunNotAvailable` (the tool is not where the locator resolves it, or the process
could not be started: not installed, not executable, or refused by the OS),
`ToolRunTimeout` (the call ran past the window it was given and the process was
killed) — each carrying `stdout` and `stderr`. It shows no messages, so a widget maps
them to localized text like every other controller does.

The runner reads the streams as the tool writes, because `Process.run` buffers everything
until the process exits and the log would record nothing until then. Every call the
runner runs is written to the tool log, one entry per output line, and a final entry
records the exit code. This is broader than the upload feature asked for: the log covers
every tool the app runs, not only uptooda. That is a deliberate choice — the log is the
record of what the app ran — and it is why the log writer is a parameter of the runner
rather than of uptooda.

The optional `onOutput` callback is given each chunk as the tool writes it, before the
process ends. That is what lets a caller show progress during a long run, since the
result is only known at the end. The runner does not interpret the chunks: the wrapper
that knows the tool's format reads them. It is a plain callback the caller passes, not a
listener (rule 3), and without it a call behaves exactly as it did before.

The window a call is stopped at is the one it was given. `callTimeout` is the default
for a call that does not ask for its own, and a wrapper whose call can legitimately run
longer asks for a bigger one — `Mkbrr.create()` asks for 60 minutes, because hashing a
whole release is not an upload with retries (`ai/torrents.md`). The window is the whole
call, from the process being started to it exiting, not a period of silence, so a call
that keeps writing progress is stopped when it runs past it. A call stopped this way has
no exit code on its log entry, because it was killed rather than finished.

A tool is a thin wrapper that names the executable and the commands the app uses and
takes the runner as a required constructor parameter: `Ffmpeg` with `version()` for
`ffmpeg -version`, `screenshot()` for one frame at the source resolution, and `resizeImage()` for an image resized
and written as a JPEG, `Ffprobe` with `probe()` for the single call that reads a file's
metadata, `Mtn` with `screenlist()`, `Uptooda` with `upload()` for one image to one
hoster, and `Mkbrr` with `create()` for one torrent — the 60 minute window it asks
the runner for, and the callback it reads the tool's progress segments with: the
percentage, the rate in the bracket before it, and the time left in the pair after
the bar (`ai/torrents.md`).
Every wrapper also has `version()`, the one call the System Check tab uses. Every call
takes `releaseDirectory`, because that is where the log is written.
Features call the wrapper, never the runner, and never through `Process` directly. All of
them are provider entries, so a test can substitute the runner; the editor reads
`Ffprobe` from the scope and passes it to its controller.

---

## 6. Localization workflow

- `l10n.yaml`: `arb-dir: lib/l10n`, `template-arb-file: app_en.arb`,
  `output-dir: lib/l10n`, `output-class: AppLocalizations`. Generated files are
  committed to the repo.
- `pubspec.yaml` sets `generate: true`.
- Add a key to **`app_en.arb` first** (it is the template), then add the same
  key to `app_ru.arb`, then run `flutter gen-l10n`. Keys present only in the
  Russian file produce no getters in `AppLocalizations`. The `openRelease` family
  (`openRelease`, `chooseReleaseFolder`, `releaseManifestNotFound`,
  `releaseMetadataInvalid`, `openReleaseError`, `chooseAnotherFolder`) is in both
  files and used by `main_menu.dart`. The `save` key, the `closeTabItem` menu
   label, and the four hotkey hint keys (`newReleaseShortcut`,
   `openReleaseShortcut`, `saveShortcut`, `closeTabShortcut`) are in both files
   and are used by `main_menu.dart`; the hint text is the same in both languages
   because the key names are not translated. The close-flow family
   (`closeUnsavedTitle`, `closeUnsavedMessage` with a `title` placeholder,
   `closeWithoutSaving`, `saveAndClose`, `cancel`) is in both files and used by
   `tab_close.dart`. The size field family (`fileSizeLabel`, `fileSizeDisplay`
   with `human` and `bytes` placeholders) is in both files and used by
   `file_size.dart`, which is why the word "bytes" is a template rather than text in the code.
   The StashDB family (`stashImportTitle`, `stashSceneInputLabel`, `stashFetchButton`,
   `stashApplyButton`, `stashInputInvalid`, `stashNoApiKey`, `stashRequestFailed`,
   `stashBadResponse`, `stashGraphqlError`, `stashSceneNotFound`, `stashImportNotesTitle`,
   `stashNoteSiteNumberStripped`, `stashNoteDomainFromOtherUrl`) is in both files and used by
   `stash_section.dart`, which is what maps a failure kind and an import-note kind to one of
   its messages (rule 13), and whose `stashImportTitle` is the title of the popup a successful
   fetch shows while `stashImportNotesTitle` is the title of its notes subsection. Both note
   messages take the field label as their `label` placeholder, so the note names the field with
   the same words the editor uses for it. The labels the widget shows for the values are the
   existing editor field labels, not new keys — including the scene URL row, whose label is
   `stashSceneInputLabel` itself. The Recent releases family
   (`recentReleases`, `noRecentReleases`, `recentPathLabel`, `recentSourceLabel`,
   `recentCreatedDateLabel`, `recentLastEditDateLabel`, `recentWriteFailed`) is in
   both files and used by `recent_releases_page.dart`, which is also where the tab
   title comes from. The name, tracker and type headers are the existing keys (`releaseNameLabel`,
   `trackerLabel`, `releaseTypeLabel`), because the table shows the same labels the editor does; the path
   and the two dates have keys of their own, because the editor has no row that shows them as columns.
   The System Check family (`systemCheck`, `systemCheckToolLabel`,
   `systemCheckResultLabel`, `systemCheckToolNotFound`, `systemCheckRunFailed`,
   `systemCheckRunTimeout`, `systemCheckNoOutput`) is in both files and used by
   `system_check_page.dart`, which is also where the tab title comes from. The
   tool names are not keys, because a tool name is the same in every language,
   like a tracker name.
   The Clone Release family (`cloneRelease`, `cloneSourceLabel` with a `name`
   placeholder, `cloneNameMustDiffer`, `cloneNoPosterWarning`,
   `clonePosterNotUploadedWarning`) is in both files and used by
   `clone_wizard.dart`, which is also where the tab title comes from. The two
   warnings are separate keys because they say two different things: one is that
   the clone will have no poster at all, the other that a poster exists but its
   links cannot be copied. They end with the same sentence, because the advice is
   the same in both cases and the user should not meet it in two wordings. The
   name field reuses the wizard's `releaseNameRequired` and `releaseNameInvalid`,
   because the folder-name rules are the same, and only the rule the clone adds
   has a key of its own.
- Use placeholders as `'{title}'` and document them with
  `"@closeTab": { "placeholders": { "title": { "type": "String" } } }`.
- Regenerate after every arb change; do not hand-edit
  `app_localizations*.dart`.

**Keys present in arb but not used by any widget:** `releaseDetails` and
`releaseCreated` (both in both files). Every other key is used by
`main_menu.dart`, `about.dart`, `release_wizard.dart`, `clone_wizard.dart`,
`tab_strip.dart`,
`tab_view.dart`, `release_editor.dart`, or `stash_section.dart`.

The app name and version are not l10n keys: the name is a proper noun and the
version a number, so both are consts in `app/app_info.dart` and the About text
is built from them.

The editor field labels (`movieFilePathLabel`, `castLabel`, `videoTitleLabel`,
`siteNumberLabel`, `subsiteAndSiteLabel`, `productionDateLabel`,
`genreTagsLabel`, `durationLabel`, `videoTypeLabel`, `videoQualityLabel`,
`videoFormatLabel`, `videoStreamLabel`, `audioStreamLabel`, `descriptionLabel`,
`additionalInfoLabel`, plus `posterImageLabel`, `videoThumbnailLabel`,
`parentForumLabel`, `noImageSelected`, `noVideoSelected`, `chooseFile`,
`chooseDate`, `filePickerFailed` and `durationHint`) are in both files. The
Russian values are the labels from `ai/release_editor.md` as it states them,
including the optional markers the labels for items 4 and 15 carry. The English
file holds their translations. `movieFilePathLabel` is the label of the source
row for a type whose source is a file, and `photosetPackFolderLabel`,
`singlePhotosetFolderLabel` and `videoFolderLabel` are the ones for the three
types whose source is a directory; the label cannot come from `sourceKind`
alone, because a folder with videos is a different thing to pick than a folder
with photosets, and a folder with photos in it is not a folder with sets in it,
so it is resolved per release type by `_sourceLabel` in `release_editor.dart`.
The source row is not a field, so it is keyed by `sourceRowKey` rather than by a
field name. The probe messages (`movieFileNotFound`, `probeToolNotAvailable`,
`probeFailed`), the thumbnail message (`thumbnailFailed`), the two box hints
(`posterHint` and `videoHint`, each shown only by the box it belongs to), the
poster family (`chooseImage`, `pasteFromUrl`, `nothingToPaste`, `removeImage`,
`posterFileNotFound`, `posterWrongFormat`, `posterUrlInvalid`,
`posterDownloadFailed`, `posterWriteFailed`, `posterRemoveFailed`) are in both
files too and are used by `release_editor.dart`. The photoset pack family
(`photosetPackFolderLabel`, `chooseFolder`, `titleOrActressLabel`,
`siteOrJournalLabel`, `periodLabel`, `photosetCountLabel`,
`totalPhotoCountLabel`, `pickedPhotoCountLabel`, `totalSizeLabel`,
`minResolutionLabel`, `maxResolutionLabel`) is in both files and is used by
`release_editor.dart`. `titleOrActressLabel` is the pack's own key, because the
name belongs to this type alone, so the words do not depend on the type
(`ai/photoset_pack.md` §3). `pickedPhotoCountLabel` is not a pack
name: the count of what a pick wrote is the same value for either photoset type,
so both field lists read that one key, and it is the only name in this family
that the single photoset's field list uses. `totalSizeLabel` is the name the
video pack has, and the two photoset field lists read it as well, because the
size they count is the same kind of value, so no label is added for them. The
three names a video pack has of its own (`videoCountLabel`,
`videoResolutionsLabel`, `videoFormatsLabel`) are in both files too; every other
name its field list uses is one the other types already have, because a credit
is the same value as an actress name and a period is the same value, so no label
is duplicated. A single photoset has three keys of its own: `imageFormatsLabel`,
and the two words it uses for names the other types already have, `modelLabel`
and `setNameLabel`; those two are resolved per release type, which is why the
same field name reads as Cast in one form and Model in another. The release type
display names (`releaseTypeSingleVideo`, `releaseTypeVideoPack`,
`releaseTypeSinglePhotoset`, `releaseTypePhotosetPack` and
`releaseTypeImageFolderUpload`) are in both files, in the order the enum
declares them, and are resolved by `releaseTypeLabel` in `release_type.dart`.
Only Video pack and Image folder upload carry a "(Beta)" marker; Single video,
Single photoset and Photoset pack do not.
`genreTagsLabel` is reused rather than given a pack name of its own, so the tags
work for both types. `fieldLabel` in `release_fields.dart` is the one function
that turns a field name into a key, and `releaseTypeLabel` is the same for a
release type, which is why the editor's form, the wizard's dropdown, the
editor's badge and the Video pack section do not each carry their own table.
`parentForumLabel` and `draftLinkLabel` are two of those names, so the row the
Upload draft section builds and the label above its link resolve their words the
same way rather than the widget carrying them. The four column titles
(`columnTitleReleaseInfo`, `columnTitleVideo`, `columnTitleSourceFolder`,
`columnTitleImages`) are in both files and are used by `release_editor.dart`,
which resolves them per release type the same way, because a column is named by
what its rows are rather than by a field name. A stacked form titles only its
first column, so a photoset resolves only `columnTitleReleaseInfo` for its form.
The sections below the form title themselves, and the two the photoset feature
has
are two of those: the section showing the pictures titles itself with
`screenshotsSectionTitle`, the shared word the app uses for a release's
pictures,
which is the same for both photoset types and for single video, and the rail row
for that section reads the same word; the list of sets titles itself with
`photosetListSectionTitle`, which the switch resolves as null for the type with
no
list, so nothing is drawn for it (`ai/picking.md` §7, `ai/single_photoset.md`
§3,
§4). The word for the image folder column is the same as that
section's title, but these are separate keys, because a column title is not a
section title. A tracker is not a key: its name is the same in every language,
so it is a field on `Tracker`. The Photosets family (`scanPhotosets`,
`pickPhotosets`, `photosetSkippedEntries`, `photosetUnreadPhotos`,
`photosetNameCollisions`, `photosetNotCopied`, `photosetEmptySets`,
`photosetSourceNotFound`, `photosetSourceNotReadable`) is in both files and is
read through `photosetStrings()` in `photoset_group.dart`, which the three parts
of
the feature use; these are the strings that read the same for one set. The ones
that do not read the same for one set are keyed per type —
`photosetPackSourceEmpty` against `singlePhotosetSourceEmpty` — and are resolved
by
`photosetStrings()` in `photoset_group.dart`, the same shape as `_sourceLabel`
in
the editor: one switch over the type, no table. It resolves the words naming the
list of sets and the two columns its lines draw, which are null for the type
that
has no list (`ai/picking.md` §7). It does not resolve the title of the section
showing the pictures: that is the shared key, read by the widget and by the rail
row for the same section, so the two cannot disagree. No column of a stacked
form
is titled, because such a form titles only its first column. The keys are named
for the pack because they were written when the pack was the only type that
showed them. `photosetSkippedEntries`, `photosetUnreadPhotos`,
`photosetNameCollisions`, `photosetNotCopied` and `photosetEmptySets` take
placeholders and are documented with `@key` in both files. There is no plural
form anywhere, and none is needed. The keys naming the list of sets the section
draws for the pack (`photosetListSectionTitle`, `photosetListNameHeader`,
`photosetListCountHeader`, `photosetPackNoPhotosets`) and the pair a line of
that list shows (`photosetPickedOfTotal`, with an int and a String placeholder)
are in both files and are resolved as null for the type with no list, by the
same switch. The pair is read by the widget that draws the line and is not a
field value: the count of what a pick wrote is a field, and its label is the key
named above, while the line says what the run picked for the set against what
the scan recorded for it (`ai/picking.md` §7). The popup
Pick opens — `pickOptionsTitle`, `pickExtremesLabel`, `pickCountLabel`,
`pickStrategyPerSet`, `pickStrategyWholePack` — none with a placeholder. The
first three name what the popup asks for, so they are the same for both photoset
types; the two strategy labels are read through `photosetStrings()` and are null
for the type with one set, because there is no choice to make there and the
popup draws no row for it (`ai/picking.md` §7, `ai/single_photoset.md` §6). Its
confirm button says `pickPhotosets`, the same key the Pick button itself is
labelled with, so the popup does not invent a second word for the same action.
The words a run's progress is said with are keyed per type —
`photosetScanProgress`, `photosetPickProgress`, `imageFolderCopyProgress` —
because they name what the run counts; each takes the two numbers and is passed
to the shared `ProgressRow`, which is presentational and resolves nothing itself
(`ai/picking.md` §7, `ai/image_folder_upload.md` §5). A type whose item is the
folder it picked has one item, so a row counting items says nothing and its scan
words are null, and the section draws nothing there. All three take two int
placeholders and are documented with `@key` in both files.

The Convert keys (`convertArchivesToFolders`, `convertFoldersToArchives`,
`convertMixedPack`, `convertProgress`, `convertBackupExists`,
`convertNotCreated`, `convertNotConverted`, `convertNotWritten`) are in both
files. The two labels are the words for a direction rather than for a type,
because the direction is what the entries on disk are and the same words are
right for both photoset types, so they are not resolved per type, and nothing is
drawn for a pack that has no direction (rule 14). `convertProgress` takes the
two numbers and is passed to the shared `ProgressRow`, as the run-progress keys
above are. The keys naming the cases a run cannot answer for itself — a name
already taken, a folder that could not be made — are what the page says when
nothing was written, and the two report keys take the names the run could not
write, because the page names and the log keeps the reason (rule 13). The three
of them that take a placeholder are documented with `@key` in both files. A
source that is not there is the same sentence the photoset family already has
(`photosetSourceNotFound`), so nothing is written for it again.

The Video pack family
(`videoFolderLabel`, `videoPackSectionTitle`, `scanVideos`, `noVideos`,
`videoScanProgress`, `videoSkippedFiles`, `videoUnprobedFiles`,
`videoEmptyFolders`, `videoUnreadableFolders`, `videoSourceEmpty`,
`videoSourceNotFound`, `videoSourceNotReadable`) is in both files and is used by
`release_editor.dart` and `video_pack_section.dart`. The four report keys take a
`{names}` placeholder and are documented with `@key` in both files. What the
scan could not take is listed by the section rather than shown as a message,
because a scan that ran and excluded files is not an error; only the cases where
nothing can happen at all are messages, and those are the same three as the
photoset family's. The values the section shows per video use the labels their
fields already have, through `fieldLabel`, rather than keys of their own, and
the table's two value columns are those same labels. The name column is not a
field, so its header is `fileNameLabel`: the one key in the family that is
neither a field label nor a message. The detail lines are `label: value`, so the
colon is punctuation in the widget, as the joins in the report lines are. The
Screenshots family (`screenshotsSectionTitle`, `screenshotCountLabel`,
`generateScreenshots`, `regenerateScreenshots`, `noScreenshots`,
`selectVideoFirst`, `screenshotFailed`, `mtnNotAvailable`, `screenlistFailed`)
is in both files and is used by `screenshots_section.dart`; its failure mapping
reuses the probe and ffmpeg messages. The two button keys are the bare verbs,
because the section's title already says what the button acts on, and
`selectVideoFirst` is the placeholder the section shows when there is no item.
The Upload family (`uploadSectionTitle`, `uploadNeedsImagesFirst`,
`uploadNeedsScreenlistsFirst`, `uploadButton`, `uptoodaNotAvailable`,
`imagesManifestFailed`) is in both files and is used by `upload_section.dart`.
Its bar's "{done} / {total}" text is `progressCounter`, the shared key the panel
draws the same numbers with (`ai/progress_runs.md` §3); it was
`uploadProgress`, and the rename is what keeps one set of words for a count. The two placeholder strings are what the section
shows instead of the list until the release has the poster and an image of the
kind its type produces; the widget picks between them per type, so a pack names
the screenlists and the other types name the screenshots. Only the cases where
nothing can happen at all get a message — the tool is not in the bundle, or
`images.json` could not be written — because a per-image upload failure is shown
by the bar staying below full. `uptoodaNotAvailable` says the installation is
incomplete rather than "install it", because that tool is part of the app and is
not something the user installs. The Torrent family (`torrentSectionTitle`,
`torrentButton`, `torrentSpeed`, `torrentEta`,
`torrentCreated`, `torrentAlreadyCreated`, `mkbrrNotAvailable`,
`mkbrrRunFailed`, `mkbrrRunTimeout`, `mkbrrModifyFailed`, `folderOpenFailed`,
`torrentPickFileFirst`, `torrentPickFolderFirst`, `torrentPrivateLabel`,
`torrentPrivateTitle`, `torrentPrivateMessage`, `torrentPrivateValuePrivate`,
`torrentPrivateValueNotPrivate`, `torrentPrivateConfirm`,
`torrentPrivateNotReadable`, `torrentSizeEstimate`, `torrentSizeError`,
`mkbrrPlanUnreadable`) is in both files and is used by
`torrent_section.dart`. Its bar's "{percent}%" text is `progressPercent`, the
shared key the panel draws the same number with (`ai/progress_runs.md` §3); it
was `torrentProgress`. `torrentSpeed` and `torrentEta` are the `Label: {value}`
lines with one String placeholder each, because what the tool reports is text
the app cannot format as a number. The path the link shows is data, not a
string, so it needs no key of its own, and `folderOpenFailed` is the message for
the link's failure, because the service itself shows nothing (rule 13). The tool
name is inside the strings, as `uptoodaNotAvailable` has it, because a tool name
is the same in every language and has no key of its own, and `mkbrrNotAvailable`
says the installation is incomplete for the same reason. The outcome is shown in
the section rather than as a snackbar, because the section is already the thing
that shows the run. `torrentPickFileFirst` and `torrentPickFolderFirst` are the
placeholder the section shows while no source is picked, and there are two of
them because the file-or-folder rule is the release type's: one key cannot say
both. `torrentPrivateLabel` is the label of the flag row. The popup has keys of
its own because it is a question rather than a message: `torrentPrivateTitle`,
and `torrentPrivateMessage` with one String placeholder for the value it names,
which is why the two value strings exist — one key cannot say both "private" and
"not private" — and `torrentPrivateConfirm`, the verb the answer button uses,
since `cancel` is the shared one. `torrentPrivateNotReadable` is what the row
says when the file cannot be read, and `mkbrrModifyFailed` is the reason the
tool printed, with one String placeholder, because a modify that cannot process
the file still exits 0 and the reason is the only thing it says.
The size check's two lines are keys of the same family: `torrentSizeEstimate`
with two String placeholders — the predicted size, and the piece length the
answer was for — and `torrentSizeError` with a third for the tracker's maximum.
They take Strings rather than ints because the numbers are shown in the human
form the app uses for a size everywhere (`file_size.dart`) and a piece length as
2^n, the form the tool takes it in, so the section formats them and passes the
text, as `torrentSpeed` does for what the tool reports. `mkbrrPlanUnreadable` is
the plan's own case, with no placeholder, because a plan that prints nothing
readable still exits 0: there is no code to state and no size to show. The
refusal is the error colour and this is the plain line a run's failure is, so
the two are separate keys rather than one key drawn two ways, and the estimate
line is drawn only for an answer the rules accept.
The config problem family (`configErrorTitle`, `configNotReadable`,
`configNotJson`, `configMissingKey`, `configWrongShape`, `configNotExpressible`,
`configUnknownTracker`, `configWriteFailed`) is in both files and is used by
`torrent_section.dart`, which is what maps the cases the reader states to them
(rule 13). The names match the enum cases, so the mapping is one switch with no
words invented for it. The title key is the popup's, and the seven case strings
are its content, because a config problem is a failure the user has to act on:
it is shown with `close`, as the house shows such a failure, rather than as a
line in the section, because no run happened and there is no bar a line could
belong to, and nothing is kept in the section after the popup is closed. Four
take the key the reader named as a `key` placeholder, in the shape the file
writes it, because the key is data; the three cases that name no key have no
placeholder and name the file itself, as the tool names are inside the strings.
One of the four takes a second `values` placeholder, the list the piece length
rule allows, which the section joins as the byte count and the same size in the
human form so a value shown as allowed can be written into the file as it is
read; the list is built from the constants the rule is built from, so the words
cannot name a value the reader would refuse. Each says the run was not started
and what to change, and the advice to restart is part of every one of them,
because the rules are read once per application run and a change cannot take
effect inside the run the message is about.
`ffmpegNotAvailable` is shared by both image flows: it says "install it to work
with images" rather than naming the thumbnail, so one key serves both. The
Message family (`messageSectionTitle`, `generateMessage`,
`messageNeedsImagesFirst`, `noMessage`, `screenshotLayoutLabel`,
`screenshotLayoutByHoster`, `screenshotLayoutByItem`, `includeAppSignature`,
`templateNotFound`, `styleNotFound`, `templateInvalid`, `messageSaveFailed`,
`fieldNotFilled`, `productionDateInvalid`, `messageValidationFailed`,
`copyToClipboard`) is in both files and is used by `message_section.dart`.
`includeAppSignature` is the label of the checkbox row, the row that decides
whether the message ends with the app signature. `noMessage` is the placeholder
the section shows when nothing has been generated, which is what its value
already said: the box is not drawn when it holds nothing, so the key is no
longer a hint. `copyToClipboard` is the tooltip of every copy button — the
Message section's two and the one next to the draft link — so one key serves all
three. The four failure keys are the cases where nothing can happen at all: the
template or the style is not in the bundle, a template line cannot be read as it
stands, or the file could not be written. The labels a template writes are not
l10n keys — they are literal text in the template file, in the language the
site's rules require. The same is true of the two words the post writes for a
video's streams: they are constants in `message_controller.dart` next to the
block titles, because the post is in the language the site publishes in, not the
language the app's UI is in. The row that chooses the shape of the block is app
UI, so its label and the two option names are keys in both files.
`messageNeedsImagesFirst` is the placeholder for the other case: the generation
cannot run until every image the message reads is uploaded to the poster hoster,
so the key says what has to happen first while the button is not drawn.

The three validation keys are the case where the fields are not complete.
`fieldNotFilled` and `productionDateInvalid` are one line each, with the
label as a String placeholder, because the rule answers with field names and
the words a name has come from `fieldLabel` (rule 13).
`messageValidationFailed` is the header the lines are joined under; a
placeholder is the only way a message can be built from a field list, which is
data. The sentence is written once, in `fieldProblemText`, because the same
problem is what the message shows and what the row of the field it is about
shows.

The Upload draft family (`draftSectionTitle`, `draftUploadButton`,
`parentForumInvalid`, `draftLinkLabel`, `draftNeedsMessageFirst`,
`draftNeedsLoginFirst`, `draftNeedsForumFirst`, `draftRecreated`,
`linkOpenFailed`) is in
both files and is used by `draft_section.dart`; the label of its row is
`parentForumLabel` and the label above its link is `draftLinkLabel`, both of
the field labels above, resolved through `fieldLabel` because the section owns
those two fields. `parentForumInvalid` is a problem line with the label as a
String placeholder, because the shape rule answers with a field name as the
other rules do, and the same sentence is what the row shows and what a run
reports. The three "…first" keys name the cases where a run cannot be made at
all, and one key serves both the line the section shows and the tooltip of the
button, because they say the same thing in the two places it can be asked.
`draftRecreated` is the one line a run that worked says, because the link the
release holds changes through it: a run that updated the draft the stored link
points at says nothing, and only the run that had to make a new one has a
change to explain.

The words for what a run answered are one family, `pornolab*`, because the
settings row and the Upload draft section show the same results:
`pornolabNeedsCredentials`, `pornolabLoginRefused`, `pornolabLoginNoCookie`,
`pornolabCookieRefused`, `pornolabNoToken`, `pornolabTokenRejected`,
`pornolabDraftGone`, `pornolabSiteError`, `pornolabBadResponse`,
`pornolabRequestFailed`,
`pornolabTimeout`. They were
`draft*` before the login, and the mapping that reads them is the shared one in
`lib/feature/pornolab_results.dart` (§4), so the same result cannot be said two
ways. The site's own error text is not among them, because it is not a key and
is not shown — it goes to the log. `pornolabDraftGone` is the word for the run
that could not make a new draft where the stored one was: the client makes the
new draft itself, so the run the widget sees is a saved one, and the line for
that run is `draftRecreated`, in the draft family above. `linkOpenFailed` is the
words for the
launcher failing, the same shape as `folderOpenFailed`, which is why a service
that shows no messages has a key in the widget that calls it (rule 13).
The three buttons the editor's heading has (`openReleaseOnTracker`,
`openTorrentFile`, `openTorrentFolder`) are keys in both files, used by
`release_editor.dart`. An open that failed says a sentence by what was
attempted, because the three buttons open three different things:
`linkOpenFailed` and `folderOpenFailed` are the two the draft and Torrent
families already have, and `fileOpenFailed` is the new one for a file.
`pornolabUsernameLabel` and `pornolabPasswordLabel` are the two fields the
Integration section shows for the site, and `loginButton` and `logoutButton` are
the button on that row; the other settings keys are not listed here because the
page resolves them from its own section list. `pornolabCookieLabel` is gone with
the field it named.

The runs family (`progressRunPhotosetScan`, `progressRunPhotosetPick`,
`progressRunPhotosetConvert`, `progressRunImageCopy`, `progressRunVideoScan`,
`progressRunUploadTo`, `progressRunTorrent`, `progressCounter`,
`progressPercent`, `progressRunCompleted`, `progressRunCompletedIn`,
`progressRunFailed`, `progressRunFailedIn`, `closeNotification`) is in both
files and is used by `progress_panel.dart`. The names are what a run is called
on the panel, and the panel resolves them itself, as every widget does (rule
13); a run the app has no words for draws no block, which is the rule
`photosetStrings` already states for the type whose item is one folder
(`ai/picking.md` §7). `progressRunUploadTo` takes the hoster as a placeholder,
because a hoster name is data like a tool name and is not a key.
`progressCounter` and `progressPercent` are the two the section rows use too, so
a count and a percentage are one set of words; they were `uploadProgress` and
`torrentProgress`. The four outcome keys take the name the panel resolves for
the run as their `operation` placeholder, so the finished block names the work
with the same words its name row does, and the two without a `time` placeholder
are what a run the app cannot time is said with. Their Russian wordings put the
outcome first, because the run names differ in gender and a word that agrees
with one of them cannot stand after all of them. `closeNotification` is the
tooltip of the button a finished block closes with.

---

## 7. Persistence format

The shape is the one `ai/release_structure.md` describes, and it is the same shape for every
release type: a Single video release is an item list of length one. The app has not been
released, so this is the first shape and there is nothing to migrate from. `schema` is 1, and
that is `schemaVersion` in `release.dart`, which both files write.

`release.json`, pretty-printed with 2-space indent and a trailing newline:

```json
{
  "schema": 1,
  "createdDate": "2026-03-11T10:00:00.000Z",
  "lastEditDate": "2026-03-14T18:22:31.000Z",
  "tracker": "pornolab",
  "releaseType": "singleVideo",
  "source": "/home/user/videos",
  "fields": { "videoTitle": "Example title" },
  "items": [
    { "path": "movie.mp4", "type": "video", "fields": {} }
  ]
}
```

- `tracker` and `releaseType` are the technical names — the enum values of `Tracker`
  (`tracker.dart`) and `ReleaseType` (`release_type.dart`) — not the strings the app shows. They
  are the IDs: the same names the template folder and file are built from and the field lists are
  looked up by. What the user sees is a display name, resolved when it is shown — `releaseTypeLabel`
  for a type, which is localized, and `Tracker.displayName` for a tracker, which is the same in
  every language. A value that is not one of the names this version knows is reported rather than
  guessed at, because there is no field list, template, label or icon for something the app does
  not have, and saving would write a name the file did not contain.
- `source` is what the user picked, a file or a directory, and it is the only absolute path
  in the format, because videos are never copied into the release. Item paths are relative to
  it, and a picked file is treated as a directory containing only itself, so a single video's
  item path is its filename. Which entries under the source are items is the field list's
  `itemBoundary`: for a pack they are the entries under the source, and for the two single
  types the source itself is the item, so its path is the source's own name.
  `Release.absolutePath(item)` is what turns an item path back into a file on disk, and it
  answers with the source for an item that is the source.
- `items` are the real files on disk the release is made of. Nothing is picked when a release is
  created, so a new manifest has no source and no item; the item appears when the user picks the
  file. An item path is the record ID the image records link to, so it is not generated from
  anything, and renaming the file changes it.
- `fields` is a plain map of field name to value, the same shape at both levels. Which names exist
  is the field list of the release type — `singleVideoFieldList`, `photosetPackFieldList`,
  `videoPackFieldList` or `singlePhotosetFieldList`. The path to the movie file is not a field,
  because the item is the file. For a Single video release the values are the release's own, so an
  item's `fields` is empty; for a photoset pack and a single photoset the scan writes the per-item
  photo count, and for a video pack the scan writes the values the probe reported for each file,
  which are empty for a file it could not read. The field list is what decides which level a value
  lives at (`ai/release_structure.md` §3).
- `type` is recorded when an item is created, not derived when a manifest is read, because what
  counts as an item depends on the release type.
- `screenshotLayout` is the shape the message's image block has. It is written only for the video
  pack, the only type that can choose, so a release of another type does not carry a shape it could
  never use. A manifest without the key, or with a value this version does not know, reads as
  `byHoster`, which is the shape every file was written with before the choice existed. It is stored
  on the record rather than in the app's settings because `message.txt` holds a block built with one
  of the two, so a release opened again has to show the shape its post was written with. The value
  is an enum name, as the two ID fields are, but a shape is not an ID: an unknown one is read as the
  default rather than reported, because there is nothing the app would have to look up for it.
- `name` is not persisted — on load it is derived from the directory basename
  (`p.basename(directory.path)`). There is no `notes` field yet.
- `createdDate` and `lastEditDate` are the record of the release changing. `createdDate` is
  written once by `create()` and never changes; `lastEditDate` is stamped by `save()` and by
  `touchLastEdit()`, which is what the operations that write files inside a release call — a
  generation run, a pick, an upload, a message, a poster. Both are UTC ISO 8601, the same as
  the tool log entries. A manifest that does not have them is read as having none and is
  written back without them: the app writes what the file contains rather than a date it
  invented, so a release it did not create stays without a creation date. A value that is not
  a date is read as none rather than reported, because a manifest is a file the user may have
  edited.

- `ReleaseStore.create({savePath, name, tracker, releaseType})` — creates
  `savePath` (recursive), then creates `savePath/name`. The fields it writes are
  the defaults of a new release, so the first manifest contains
  `"videoQuality": "SiteRip"`. If that directory
  already exists it throws `ReleaseAlreadyExistsException`. If writing the
  manifest fails, it deletes the created directory (best effort) and rethrows.
- `ReleaseStore.load(directoryPath)` — throws `ReleaseManifestNotFoundException`
  when `release.json` is absent, and `FormatException('Invalid release
  metadata.')` when the file is not a JSON object, or `tracker`/`releaseType`/`source`
  are not strings, or `tracker`/`releaseType` name something this version does not know. A
  missing or non-object `fields` or `items` is read as empty, so a
  manifest without them still loads, and the two dates are read as null when the file does
  not have them or cannot be read as a date. Called by `ReleaseOpenController.openRelease()`.
- `ReleaseStore.save(release)` — writes `release.toJson()`, so it writes the field values, the
  source and the items too, and stamps `lastEditDate` on the model before writing so the two
  agree; throws `FileSystemException` when the release directory does not exist. Called from
  `create()` and from `ReleaseEditorController.save()`.
- `ReleaseStore.touchLastEdit(release)` — stamps `lastEditDate` in the file on disk without
  writing the rest of the model, because the operations that write files inside a release are
  not part of a save and must not write the field values the user has not saved: a dirty tab
  keeps its values and stays dirty. It returns whether the file was written, and a run that
  cannot write it is not reported as a failure — the files it wrote are what the user asked
  for, and the next write stamps it again. Called by the Screenshots, Photoset, Upload and
  Message controllers and by `ReleaseEditorController._stamp()`, and only by a run that
  actually wrote something.
- Opening a release is a read and changes nothing; re-scanning is a manual action.
- `package:path` for joining, `dart:io` for file access. No database. The release files are the
  only data inside a release directory; the app's own settings and its record of the releases it has
  opened are the app-level files at the end of this section.

`images.json` at the release directory root is the tracking file for the images the app knows
about, pretty-printed the same way. It is one flat list of records, in the order the file lists
them, so a new kind is a value rather than a format change:

```json
{
  "schema": 1,
  "images": [
    {
      "item": "movie.mp4",
      "kind": "screenshot",
      "file": "images/movie.mp4/_rp_screenshot01.jpg",
      "urls": {
        "fastpic.org": {
          "delete_url": "",
          "direct_url": "https://example.com/images/test_image.jpg",
          "thumb_url": "https://example.com/thumb/test_image.jpg",
          "view_url": "https://example.com/images/test_image.jpg.html"
        }
      }
    }
  ]
}
```

- `item` is the item the image belongs to, as its path in `release.json`. Null means the image
  belongs to the release rather than to an item — the poster, which both a single video post and
  a pack post use.
- `kind` is the role the image has in the post: `poster`, `photo`, `screenshot`, `screenlist`.
  It is the role, not the provenance, and it is what decides whether an image can be
  regenerated. A record whose kind this version does not know is dropped on read rather than
  guessed at.
- `file` is relative to the release directory with `/` separators, so the manifest stays valid
  if the folder is moved. It is the record ID: there is no generated id field, so a rename loses
  the record.
- Order is data, scoped per item and kind. For copied images it is the order the source gives,
  for generated images the generation order, and for posters the priority: the first poster
  record is the primary one, and that is what `posterUrl` reads.
- `urls` is hoster → URL type → URL, under the field names the tool reports. Only successful
  uploads are stored, so a hoster with no entry is one the image has not been uploaded to — that
  is what the skip rule reads. An image that has been uploaded is never regenerated: records are
  added or removed only by a generation run or a manual re-scan.

`message.txt` and `title.txt` at the release directory root are the generated post text and
the generated title (`ai/description_template.md`). They are written as the rendered text with no
trailing newline, so the files, the Message section, and the text the user pastes are the same
bytes. These are the only persisted files that do not end with a newline, and it is deliberate: a
trailing newline would be part of the post.

`settings.json` in the app data directory is the app's own state — the first app-level file, and
the only one that is not inside a release directory. It is not part of a release and is not read
when a release is opened.

```json
{
  "schema": 1,
  "language": "ru",
  "defaultReleaseDirectory": "~/Documents/Releases",
  "defaultTorrentPrivate": true,
  "defaultIncludeAppSignature": true,
  "allowPlainSecrets": false,
  "plainSecrets": {}
}
```

- `language` is what the user chose, not what the app shows right now: `system` means the system
  locale. The values are the languages the app has translations for — `AppLanguage` in
  `settings.dart`, which is `AppLocalizations.supportedLocales` plus the `system` option, so adding
  a language means adding it there and to the arb files.
- `defaultReleaseDirectory` is stored as the user wrote it. A leading `~` means the user's home, so
  the default `~/Documents/Releases` is the same string on every machine and the app expands it when
  it uses the path, not when it stores it. It is what the new-release wizard prefills its save path
  with. A missing or empty value is read as the default.
  The expanded path is rebuilt from segments with the path context's separator, because the `~` form
  is written with `/` on every machine: appending it to the home as one string leaves a `/` inside a
  path whose other separators are `\` on Windows. What is stored is not rewritten, only the path the
  app uses.
- `defaultTorrentPrivate` and `defaultIncludeAppSignature` are what a release
  the app has not made yet is built with: the Private flag a new torrent is made
  with and the line the post ends with. They are defaults, not rules — the flags
  on a release are its own, in its manifest, so changing a default here does not
  rewrite a release that exists, and the editor, the Message section and the
  Torrent section still change the flags per release. A clone is built with the
  source's flags rather than these, because a clone is the same scene at another
  resolution. Both are on by default, which is the state the app has always
  created a release with, so a settings file written before the choice existed
  reads as that state. A missing key or a value that is not a flag is read as
  the default, the same rule `allowPlainSecrets` follows.
- `allowPlainSecrets` and `plainSecrets` are the fallback for a machine with no credential store.
  The values the Integration section stores normally live in the OS credential store, not here:
  `plainSecrets` holds only the values stored plainly, and only when the user allowed it. So an
  empty `plainSecrets` does not mean the app has no keys — it means the keys are in the store, or
  that nothing was stored because plain storage was not allowed.
- The credential store is per machine and per user, so the settings live in two places: this file
  and the store. A fresh machine has no keys, and a machine where the store cannot be reached has
  only the plainly stored ones. A value is never moved from the store to the file without asking,
  because a value the app moves on its own is a surprise.
- The plugin needs libsecret at build time and at runtime plus a running Secret Service on Linux,
  the C++ ATL build tools on Windows, and `keychain-access-groups` in both macOS entitlements —
  without that entitlement values look as if they were written but never come back. A value stored
  plainly is readable by anyone who can read the file, which is why the app marks it as not
  recommended.
- A file that does not exist or cannot be read is the same as a new one: the app follows the system
  locale, and there is nothing to report. A language this version does not know is read as `system`,
  because there is no translation to show for it. Other keys are not kept, because this is a file the
  app writes rather than one the user edits — unlike `release.json`, which preserves what it does not
  understand.
- It is written as the settings change, not at a save step, so the settings tab has no dirty flag and
  is not part of Ctrl+S. The model is written first and the widget shows it, the same order as the
  editor's write path; when the write fails the app still shows what was chosen and says the file was
  not written, so a failed write only shows up on the next start. A commit that happens while the page
  is being disposed cannot be reported, because there is no widget left to show the message, so it
  shows up on the next start too; it is deferred to a microtask, because notifying during unmount
  marks the provider scope as needing build while the framework is locked.
- The app data directory is resolved at the composition root and passed to the store as a function,
  because `path_provider` is async and a store builds no dependency of its own (rule 4), and because
  a test needs to point it at a temp directory.

`recent_releases.json` in the same directory is the app's record of the releases it has opened
(`ai/recent_releases.md`), pretty-printed the same way:

```json
{
  "schema": 1,
  "entries": [
    {
      "directoryPath": "/home/user/releases/example",
      "tracker": "pornolab",
      "releaseType": "singleVideo",
      "source": "/home/user/videos",
      "createdDate": "2026-03-11T10:00:00.000Z",
      "lastEditDate": "2026-03-14T18:22:31.000Z",
      "lastOpenedDate": "2026-03-15T09:12:04.000Z"
    }
  ]
}
```

- It is a file of its own rather than a field inside `settings.json`, because settings are the user's
  choices and this is a record of what happened; putting a history in settings would make it a setting.
- `directoryPath` is the key, and the only absolute path here, as `source` is the only one in
  `release.json`. `name` is not stored: it is the directory basename, as it is everywhere else, so a
  stored name could disagree with the folder it names.
- `tracker` and `releaseType` are the technical names, as in `release.json`, so a row agrees with the
  editor badges and the wizard dropdowns. This is the one place the app keeps them as strings rather than
  as enum values, because the file records what was read at the time, and a name this version does not
  know is shown as the string it holds — there is no label for something the app does not have.
- The dates are the values the app read the last time it touched the release, not a live read of
  `release.json`: `createdDate` and `lastEditDate` are what the release object held when the entry was
  recorded, and `lastOpenedDate` is the moment of the record. A date the release does not have is not
  written at all, as a manifest that has none writes none, and a value that is not a date is read as
  none rather than reported, because this is a file the user may have edited.
- `lastOpenedDate` is not a column; it is what the cap decides with, because the only thing a list of
  recents can order by is when it was opened.
- At most 50 entries, and the entry opened least recently is the one dropped when the 51st is added.
  There is no per-row remove and no Clear list, because the cap is what decides what leaves. A row whose
  folder is gone is not dropped from the file, because the folder may come back.
- A missing, unreadable, or non-object file reads as an empty list, as `SettingsStore` reads a missing
  file as the defaults, and an entry that is not an object is not kept.
- The folders the scan finds in the default release directory are not written here: the file holds what
  the app recorded, and the scan is only what the table draws (`ai/recent_releases.md` §5).
- It is written as the list changes, not at a save step, so the tab has no dirty flag and is not part of
  Ctrl+S. The model is written first and the widget shows it, the same order as the editor's write path;
  a failed write does not change what the table shows, so the page says the file was not written, as the
  settings page says the same for `settings.json`.

`window_size.txt` in the same directory is the app's record of the window: the
size it had and the state it was in at the end of the last run. It is one line
of four whole numbers — the format version, the width, the height, the state —
with a trailing newline:

```text
1 1440 900 1
```

- It is a file of its own rather than a field inside `settings.json`, for the
  same reason `recent_releases.json` is: settings are the user's choices, and
  this is a record of what the window was. Nothing on the Settings page reads
  or writes it, so nothing shows it.

- It is plain text rather than JSON because three readers read it: the app, and
  the Linux and Windows runners, which read it before they create the window so
  the window is created at the size and in the state the last run had rather
  than being resized to them after it appeared. A C or C++ runner has no reader
  for the app's JSON files, and a JSON library to parse four numbers would be a
  dependency for nothing.

- The app is the only writer; the runners only read. So what a line means is
  the format's rules, not a store's, and every reader must give the same answer
  for the same file: a line that is not four whole numbers, a version the app
  does not write, a number that is not positive, or a state that is not one of
  the two the app writes is read as nothing by all three. `1440.5` is not read
  as `1440`. A missing or unreadable file reads as nothing, as `SettingsStore`
  reads a missing file as the defaults, so a run with no record takes what the
  runner starts with — the size `linux/runner/my_application.cc` and
  `windows/runner/main.cpp` define, and no state. Nothing is reported for any
  of it: a record that cannot be read is not something a runner can show, and a
  window that opens at the default size is not an error.

- The size is the size as the toolkit reported it, and a reader applies it in
  the units it read it in, which are the same units on a platform: logical
  pixels on Linux, where `gtk_window_get_size` reports and
  `gtk_window_set_default_size` takes; physical pixels on Windows, where
  `GetWindowRect` reports and `CreateWindow` takes — which is why the Windows
  runner does not scale a recorded size to the monitor, which is what
  `Win32Window::Create`'s `scale_size` is for. The fourth token is a state, not
  a size, so it has no units and every reader reads it the same way. The macOS
  runner does not read the file (`lib/TODO.MD`).

  The app does not read the toolkit directly: its numbers come from the
  plugin, and the plugin converts them. On Windows it divides `GetWindowRect`
  by `devicePixelRatio`, so the size the app writes for a Windows run is in
  logical pixels while the Windows runner reads the same line in physical
  ones, and on a HiDPI display the two are different numbers. On Linux the
  plugin reports and takes GTK's own numbers, which are the ones the runner
  uses, so the app and the runner agree there. Asking the window for a size
  round-trips on a platform, because the request goes through the same
  conversion as the read; what it does not do is make the numbers the file
  holds agree across the two platforms. This has not been observed on either
  platform on a HiDPI display, and §10 item 9 keeps it open.

- The state is applied where the size is, before the window exists, for the
  same reason: a state asked for after the window appears is a request the
  desktop may refuse, and a window that changes state after it appears is a
  jump the user sees. On Linux `gtk_window_maximize()` asked for before the
  window is shown is applied when it is first mapped; GTK says not to assume
  the window ends up maximized, and not every window manager honours the
  request, so nothing in the runner depends on it. On Windows `WS_MAXIMIZE` is
  applied when the window is first shown, and `Show()` has to show it maximized
  too, since `ShowWindow` with `SW_SHOWNORMAL` restores a maximized window to
  the size `CreateWindow` was given — which is why `Win32Window` keeps the
   state it was created with. On both the size in the record is what the window
   restores to when the user un-maximizes, and that is the one point where the
   app asks the window for a size. On Windows it returns to the recorded size
   by itself, because that is the size `CreateWindow` was given. On Linux it
   does not, because GTK keeps no normal size of its own:
   `gtk_window_get_remembered_size` gives the size the window has once it is
   realised, and GDK's saved size is only set while the window is not
   maximized, so a window that was mapped maximized has nothing to restore to
   and the window manager chooses. The app asks for the recorded size at the
   un-maximize, which is a request the desktop may refuse: nothing depends on
   the answer and nothing is reported for it, so the record keeps the size the
   user chose even when the window is at a different one.

- The directory has to be named the same way by both readers, so the runners
  reproduce what `path_provider` does. Linux: `XDG_DATA_HOME`, or
  `~/.local/share` when that is not set, plus the application id, which is what
  `g_get_user_data_dir` gives; path_provider's fallback to a directory named
  for the executable is not reproduced, so such a directory is not read.
  Windows: Roaming AppData plus `company-name\product-name` from the
  VERSIONINFO resource, with the executable name as the product when the
  resource has none and the names sanitised as `path_provider_windows`
  sanitises them, which is what `windows/runner/window_record.cpp` does.

- The version is written as `schemaVersion` (§4 rule 11) and read as a number
  that must equal it, the same field the other data files carry. In the runners
  it is a constant that must stay equal to the Dart const, because a C runner
  has no access to it.

- It is written at the points the app is told the window changed — its size,
  or its state — and at the point the app closes for real, and only when the
  record is one the app can store and is not the record already recorded, the
  same rule as the settings feature's. What the size half of the record means
  is the size the user chose by dragging, so a size change is written as it
  happens: a maximized window reports the size the desktop gave it, which is
  not a size the user chose, and at the un-maximize the size the window has is
  the one the desktop chose to restore it to, so in both cases the record
  keeps the size it had and only the state is written. The only case that
  cannot be kept is a record with nothing in it yet, where the size the window
  has is the only size there is, because a state cannot be stored without one.

  The two toolkits report a size change differently, and the app does not
  pretend otherwise: on Windows the plugin reports one while the user drags
  the window and one when the drag ends, so a run records what the user drags
  the window to; on Linux GTK reports the size at each reallocation, including
  the first one, so a run records the size the runner created the window at.
  Both are the same rule from the toolkit's side: a size the window has while
  it is not maximized is a size the user chose, or the size the run started
  at.

- Position is not stored, because a size is what the user chose by dragging and
  the app has one window; a desktop may restore a position on its own, and a
  second rule for it would be a second source of the same thing. §10 keeps it
  as open work.

- With no position in the record, the placement is the runner's own, and it is
  what a window whose state is 0 gets: a window the record says maximized is
  placed by the desktop when it is shown. The Linux runner asks for none, so
  the window manager places the window, which is the centring. The Windows
  runner has no window manager to ask, so `Win32Window::Create` places the
  window itself on the primary monitor's work area: centred in it, or at its
  top-left corner when the window is larger, because a window whose title bar
  is off the screen cannot be moved, and the title bar is the only part there
  is to drag by. The size is not changed by the placement, so a size that does
  not fit is not one the runner shrinks. A position built from the work area is
  not scaled either: for a process the manifest declares PerMonitorV2 aware,
  monitor coordinates are physical pixels, the unit `CreateWindow` takes the
  size in. The primary monitor is the one a desktop puts a new window on; a
  second monitor is not chosen, because nothing in the record says which
  monitor the window was on.

- A write that fails is reported to the caller rather than swallowed, but the
  caller is the close flow and there is no widget left that could say a file
  was not written, so it shows up on the next run as the record the runners
  read. The close does not depend on the write.

- What no test can check is the runners' own reading, which is these rules
  written in C and C++ with no test host for either. That is why the version
  constant, the rules about a line, and the directory are written the same way
  in every reader: they are one rule with three implementations, not three
  rules. What the three were seen to agree on is recorded in
  `ai/environment.md`.

`tracker_config.json` in the same directory is the rules the app uses for a
tracker, and it is the app's first file the user can change without building the
app again (`ai/torrents.md` §Rules). It is written pretty-printed the same way:

```json
{
  "schema": 1,
  "trackers": {
    "pornolab": {
      "maxPieceLength": 16777216,
      "maxFileSize": 1048576
    }
  }
}
```

- The tracker is named by the technical name, as in `release.json`, so a block
  agrees with the enum the field lists, templates and icons are looked up by.

- The values are byte counts, the kind of value the size field stores. A unit is
  not part of the format: `16MB` would need a parser and a base, and the same
  size written two ways is not one rule.

- Every rule the app has for a tracker must be in the file. A key that is not
  there, a value that is not a whole number of bytes, a key the app has no rule
  for, or a name the app does not know rejects the whole file rather than
  reading part of it: a config the user edits is something they wrote on
  purpose, and half of it is not the config they wrote. A name this version does
  not know is reported, as a manifest naming a tracker the app does not have is.

- The piece length key has a stricter shape than the other byte count, because
  the tool takes it as 2^n and refuses an exponent outside 16 to 27: the value
  has to be a power of two with an exponent in that range, which is what the
  call can state. The file size key has no such rule, because nothing turns it
  into 2^n.

- A file that is there but cannot be read is a case of its own, because the
  words for it name the file rather than its contents, which is what every other
  case names.

- The rules the app knows for a tracker are in `tracker_config.dart`, so the
  file is an override rather than the whole answer: a tracker the file does not
  name is read as the app's rules for it. A file the reader rejects is not read
  as those rules at all: the run that needed them is refused, and the words for
  the case name the file and the key the file got wrong. A rule the app does not
  have for a tracker is not a key the file can be asked for, so nothing is read
  for it and nothing is invented.

- The first read writes the file with the app's rules, because the file is the
  thing the user is meant to change. That is the only point the feature writes:
  a read does not put a file right, and a file the reader rejects is left as the
  user wrote it rather than replaced with what the app would have written. A
  file that cannot be written is reported, as the settings page reports a file
  that was not written.

- `schema` is written as `schemaVersion` and not read, as the other app-level
  files do.

- The generation call reads the rules at the point of a run, on the first use,
  and keeps its answer for the life of the app, so a change to the file is
  what the next start uses rather than what the next run uses, and a change
  needs a restart (`ai/torrents.md` §The rules a tracker has). A run that a
  rejected config gates is not started, and what the file has to change is said
  as what it is, which is what the section shows.

---

## 8. Not live code — do not treat as working

- **`lib/TODO.MD`** — the open items, which §10 mirrors: tracker icons, what is
  left of Open Release, the subsite and site field shapes, a renamed file losing
  its record, the field rules for the release types that have none, bbcode in
  description and additional information, template and style validation, an image
  with no `thumb_url`, the source folder field, the editor button that fills the
  release tags from the items, and the macOS runner not reading the window-size
  record. What the list used to hold and no longer does
  is work the code already does: the native tools check is the System Check tab,
  the Screenshots slider has a fixed width, and the Settings credentials are read
  by the Stash and Upload sections.
- **`.widget_preview/`** — generated scaffold, gitignored.
  `lib/src/generated_preview.dart` returns an empty preview list, so it shows
  nothing until it is regenerated with `flutter widget-preview start`.
- **`ai/photoset_pack.md`** — the design for the fourth release type. The field list, the form,
  the scan, the header reader, the directory and ZIP readers, the picking rule and the photosets
  section are implemented; the pack template is not. So a pack release can be created, its folder
  scanned, and the photos the rule picks copied into the release and shown per set, but the message
  for a pack is not written yet.
- **`ai/video_pack.md`** — the design for the second release type. The field list, the form, the scan
  and the section are implemented as the first version, including the table with expandable rows, the
  slider and the button that generate the images for every item, and the table's flag columns; the
  per-item form, the images in the expanded detail, and the pack template are not. So a video pack can
  be created, its folder scanned, the items and the four aggregates recorded, the screenlists and
  screenshots generated for every item and reported by the table, and what either run could not do
  listed by the section, but a per-item value cannot be edited and the message for a pack is not
  written yet.
- **`ai/picking.md`** — the rule for how many photos a pack picks and which ones. Implemented as a
  pure function, tested on its own. What is still open there is whether the numbers are constants or
  tracker config.
- **`lib/l10n/app_localizations*.dart`** — generated. Never edit by hand.

---

## 9. Commands

```bash
flutter pub get
flutter gen-l10n          # regenerate AppLocalizations from lib/l10n/*.arb
flutter analyze
flutter test
dart format lib test      # the house style is the formatter's output (§11)
python3 tools/wrap_comments.py  # the comments against the house width (§11)
flutter run -d linux
flutter build linux
```

The formatter is the house style, so the tree is kept formatted. It does not
reflow comments, so comments are wrapped to the same 80 columns by hand; a
paragraph that already fits is left as it is. A line the formatter cannot break —
a single string literal, an import — stays as it is, and those are the only lines
over 80 in the tree. The generated `lib/l10n/app_localizations*.dart` come out of
`gen-l10n` already formatted, so they need no hand-wrapping.

`tools/wrap_comments.py` is the check for the part of that rule the formatter
cannot check. It reads comment paragraphs as the rule defines them — the run of
comment lines that share one marker, with a line that is only the marker as the
separator between two — reports the paragraphs with a line over 80, and writes
nothing unless it is given `--fix`. A paragraph that already fits is never
rewritten by it, so the shapes the tree has are what it leaves alone; it is the
paragraphs with a line over the width that it rewrites, as plain fill with the
marker repeated on each line. The generated l10n output is skipped, because what
it writes there is written again by the next `gen-l10n`. It covers Dart only:
prose under `ai/` is wrapped at the width each file already uses, and the file
tree in §3 is a layout, so a line added there is written by hand.

`flutter build linux` runs `cmake --install`, which copies `native/uptooda/` into the
bundle next to the app executable; the app runs from that bundle, so the directory the app
runs from is the bundle, which is what `ToolLocator` uses as its bundle directory. The
binary is installed with `install(PROGRAMS)`, not `install(FILES)`: `install(FILES)` copies
with default permissions and does not keep the source's execute bit, so a binary installed
that way is found by the locator and then fails to start, which the app reports as the tool
not being available.

`flutter build windows` only runs on a Windows host, so the Windows build is
made on a Windows CI runner by `.github/workflows/windows-build.yml`; the
`windows/` runner is already in the tree. Its install step copies the tools the
app ships into the directory next to `release_prepper.exe`, which is the bundle
the app resolves from: `uptooda`, `mkbrr`, and the committed
`native/media/windows/` as `media/`, the one directory the three media tools
share (`ai/bundled_native_tools.md`). It also copies the three files only the
Windows build needs into `uptooda`: the CA bundle and the WebView2 loader beside
the tool, and the MIME database into its `Data/`. The app is that directory and
not the executable, since the tools are read from beside it, so the whole of it
is zipped, and inside the archive the directory is named for the app rather than
for the build configuration the toolchain wrote it into, because the folder a
user unzips is the app. The version the executable reports in its own properties
is not the released one: `Runner.rc` defines `FileVersion` from
`FLUTTER_VERSION`, so it is the SDK the build used.

The three files under `.github/workflows/` are the CI config. The release and
Windows build are started by hand from the Actions tab; the Linux build also
runs for pull requests targeting `main` and pushes to `main`. Pull-request and
push runs install ffmpeg from RPM Fusion, build the pinned mtn v3.5.0 from
source in the Fedora 39 container, and run `flutter test`; manual and reusable
runs keep the build-only behavior. The source build avoids the COPR project's
missing Fedora 39 repository and preserves the glibc 2.38 build pin. The build
workflows publish nothing: what a build produces is uploaded as a build
artifact, named `release_prepper_windows_x64_<version>.zip` and
`release_prepper_linux_x64_<version>.AppImage`, for the version the tree at the
commit it builds carries, read from the `appVersion` const. Each takes the
commit to build from as an input and is called by the release workflow for the
commit that records the version; a run from the Actions tab leaves the input
empty and the checkout takes the branch tip, and neither run writes anything
back.

`.github/workflows/release.yml` is the release. Its input is the version, which
is the name of a file under `changelog/`, because a dispatch input is one line
and cannot be where the multi-line notes come from. The version is checked in
the first job, so a version that cannot be released never reaches a build: the
run stops there if the version is not three numeric components, if that file is
not there or is empty, or if the tag `v<version>` already exists on the remote.
It writes the version into `pubspec.yaml` and the `appVersion` const in
`app/app_info.dart`, the two places the project keeps them equal, and commits
the bump with the version as the header and the changelog file as the body — the
same text the release shows. Only the two files the version is in are staged, so
the commit is the bump and nothing else: the changelog file is committed by the
person who wrote it, before the run.

The commit is pushed before the builds are called, so they build from the
version the release is published for and the release is published for that
commit. A failed build leaves the bump on the branch: the two files come from
three runners, so the ordering this run had before — pushing only after a
successful build — could not be kept. The last job collects the two artifacts,
which is the only thing that crosses a job boundary, and makes them the assets
of the release at the commit it made, with the changelog file as the notes.
`gh` is given the run's token as `GH_TOKEN`. The run needs `contents: write`
for the push and the release and `actions: read` for the artifacts: a
`permissions` block sets what it does not name to none, so both must be named,
and what is named there is what the called workflows are given.

The Linux build is made by `.github/workflows/linux-build.yml`, which runs
`flutter build linux` on a Linux runner and packages the output as an AppImage.

What the artifact holds is the app and the two tools it ships. The install
output is kept as one directory, because the RPATH is `$ORIGIN/lib` and the
tools the app ships are resolved as directories relative to the executable it
runs from (`ai/bundled_native_tools.md`); the icon stays in the icon theme
directory the install step puts it in, because that is where the runner looks
it up, and the desktop file and the icon that desktop file names also go at
the top level, which is where the AppImage format reads them from. `AppRun`
points the icon theme at the copy inside the artifact, since a mounted
AppImage is not in the theme and the window would otherwise get the default
icon. The media tools are not in it, so a user's system supplies them from
PATH, and the toolkit is the host's: the app is a desktop app, so GTK is
present on any desktop install, and what the artifact needs from the host is a
libc, fontconfig for the glyphs Flutter draws, a D-Bus session for the
credential store, and a compositor.

The build is pinned to glibc 2.38, which is the highest symbol version the
committed `uptooda` binary references (`ai/bundled_native_tools.md`) and is
therefore the version every user of the artifact needs. Building against a
newer libc would let the app reference symbols newer than that and raise the
floor above the tool the app ships, so the run uses a base image whose libc is
2.38 and stops if any binary in the output references a newer version.

The suite runs on both platforms, so a test that names a file by the folder it
came from reads that name with `p.basename`, not by splitting the path on `/`.
For the same reason a test builds a path with `p.join` rather than by
concatenating with `/`: the app builds it with the path context's separator, so
an expectation written with `/` matches only on Linux. A record path inside
`images.json` is still `/`, because that is how the manifest stores it, so a
test joins the release directory to it rather than rewriting it.

`flutter widget-preview start` regenerates `.widget_preview/`.

`test/release_editor_test.dart` covers the editor: a picked date reaches its
field, the form fills from a manifest, a change marks the tab dirty, Ctrl+S
writes the manifest and clears the flag, the link under the tag row writes the
line in alphabetical order through the same write path a keystroke goes through
and marks the tab dirty, that the link is below the box rather than beside it,
and that a line already in order is not written and does not mark it, the fields
the field model marks as
filled by the app are read-only, typing keeps the caret where the user put it
(the write path must not echo the value back), the size field shows the byte
count in a human-friendly form while the model keeps the bytes — for a value
read from a manifest and for one the probe wrote, since both go through the same
write path, `probeMovieFile()` passes the item's path to the tool and reports an
empty or missing path as `fileNotFound` (the tool is a fake there), a new
release starts with the default video quality while a loaded manifest shows what
it contains, a new release has no source and no item because an item is a real
file on disk, `setSource()` records the source and the item it is and marks the
tab dirty, the flags the record holds mark it the same way and the same value
again does not, and the flag a run changed is written to the manifest at once
without marking the tab dirty — a manifest that cannot be written is not
reported, the same rule as the stamp. An item path is relative to the source — a
picked file is the item itself, a picked directory contains it — the saving test
writes the record in the shape `release.json` now has, the thumbnail path is
derived from the release directory and the item path while the tool is called at
half the duration the probe reported (the tool is a fake there), and the
thumbnail box shows an image only for a file that is on disk: the test submits a
path, the fake tool writes the file, and the box shows it; the poster and
thumbnail boxes are 16:9 and start at the same height, so the frame a video
produces is not cropped and the two columns line up, and the tracker and
release-type badges come after the name at the gap rather than at the right edge
of the heading. The box tests look past the Upload section's hoster icons, which
are `Image` widgets too, by matching only the images whose provider is a
`FileImage`. The poster tests cover the same shape: there is no poster path
before a poster is recorded, and after that the path comes from the record, a
missing file and a wrong extension are reported as `fileNotFound` and
`wrongFormat`, `setPoster()` calls the fake tool once — the poster at 1200 px —
and records the poster, and `removePoster()` deletes the file and the record;
the poster box shows nothing while no file is on disk, shows the poster with
`BoxFit.contain` and the remove button when one is, shows nothing again after
removing, and the record is gone with it. A pasted link is checked the same way
a picked file is — the format comes from the path when the link names one, so a
link with a query is still a jpg and a rejected link is never downloaded — and
then goes through the same resize call with the temporary download as the input,
and that file is gone afterwards. A link that names no format is judged by what
the fake answers with as its content type: `image/jpeg` is accepted, `image/png`
and a response that says nothing are not. The download is a fake there, so
nothing reaches the network. The cache test puts a real image in the cache for
the poster's path, lets the widget write over it, and checks both halves: the
entry is gone, and the key the image is built with changed — without either the
box would still show the first image. Fields are found by the `ValueKey` the
editor gives them, so the tests do not depend on which column a field is in. The
sections are keyed the same way, on the widget that is their root — a `Column`,
or the `Row` the Stash row is — because a `StatefulWidget` element has no render
object to measure. The layout tests set the window size and read the rectangles:
at 2000 px the poster slot starts centered; its image is capped at 35% of the
screen height, and its label row has the same width. The thumbnail has no label
row and matches the specs column's height; a narrow window lowers its height when
width requires it. The plus button adds a second slot above the two columns,
and a video pack can add more placeholder slots, each removable independently.
Both stacked video types check the column alignment: single video aligns the
second column with the StashDB row, and video pack aligns the first fields,
without moving fields between columns. Single video's
second Release Info column starts with
`videoQuality`, followed by `description` and `additionalInfo`; the Video section
has thumbnail and specs side by side, with the wide path row below both, followed
by Screenshots, Message, and Upload draft at full width; Upload and Torrent are
capped at 1000 px. The video pack tests read its Source folder section, its combined
Videos and screenshots section instead of Video, its navigation order, and its wide and
narrow placement.
The stacked types are read at 2000 px and at 800 px: the order of the sections
below Release Info is the same at both, and at the narrow width the capped
sections take the width they are given, because the cap is a maximum rather than
a fixed width. The section showing the picked photos and the list of sets are
not capped, so they are the whole width at both: neither is a page column, and
nothing in a list is drawn at the cap. The path row of the Source folder section
keeps the whole width while only the counts it draws are capped (`ai/picking.md`
§7, `ai/doc.md` §2). The image folder is the only type that is not stacked: its
section is the whole width below the form, and its Torrent section is the last
thing in the column of the values its scan counted. A photoset pack and a single
photoset are each read as their own test, because one test can open only one
release, and the tests read the Source folder section, the list of sets for the
pack, the section showing the pictures, Upload, Message, Torrent and the draft
in the order the navigation lists them. Which column a photo is drawn in is not
this test's — that is `test/photosets_test.dart`, where the drawing is checked
against the assignment, for both types. The tests read the rows of the Source
folder section — the path row and the count fields, including the row for the
count a pick writes — and check that the picked count row is drawn after the
total count row, for both types, at the width of the capped part of the section
and with the gap between the rows of a column. The Upload, Message and draft
sections are in the stack for every stacked type at the whole width, and for the
image folder they are below the form and the sections, with the draft after the
Message in both. A field's rectangle is the width its column or the capped part
of its section gives it, so a field's width is what those tests read as that
width. The column titles are keyed as `columnTitle`, so a test reads them as the
widgets the editor builds rather than as text: a stacked form has one title, the
shared "Release Info" above its two columns, and a photoset of either type shows
only that; the single photoset test also reads that the word its type reads
right is said twice — as the title of its section and as the rail row that names
it — and that no other title is drawn (`ai/picking.md` §7,
`ai/single_photoset.md` §4). The title tests read the titles at the top of each
column and as wide as it, the small gap after a title measured against the image
box that is the first row of the column, and what each type calls its right
column; each type is its own test, because a pump reuses the state of a widget
that is in the same place, so one test cannot open two types. The editor now
renders the Message section, so every test that builds it provides the message
dependencies through a shared helper; the bundle answers with nothing, so the
box stays empty and none of those tests reach the Generate button. The editor
also renders the Stash row, so the same tests provide a `StashClient` that
answers with nothing, a `DomainMap` whose bundle has no mapping, and a settings
controller with no key; none of those tests reach the Fetch button, and the
row's own behaviour is in `test/stash_section_test.dart`. The editor also
renders the Upload draft section, so the same tests provide a settings
controller with a client that answers with nothing, and the fake launcher; none
of those tests reach the Upload button or the link, and the section's own
behaviour is in `test/draft_section_test.dart`. The pack tests cover the field
list as the editor uses it: a photoset pack shows its own fields — the name the
post is titled with first, and the words that name resolves to — and none of the
video ones, and the row for that name is the first row of the form's first
column, because the field list lists it first, a video pack shows its own four
aggregates as read-only and none of the photoset ones — the total first, and
shown in the human form as the size field is —, a single photoset shows its own
fields and the words its type uses for names the other types already have —
Model and Set name — and none of the fields it does not have, the values the
scan will write are read-only, an image folder shows only the four values the
scan counts and the words its type uses for the three photo names — Images
(total), Minimum and Maximum image resolution — with no left column, because it
has no field the user writes, the section list is per type in all five
directions — a photoset pack form has the list of sets and the section showing
the picked photos, and no Stash or Screenshots section; a single photoset shows
the same pictures section with the words its type uses and no list of sets,
because one set is nothing to list, and the Stash row as the first row of its
first column, because its field list names the scene link
(`ai/single_photoset.md` §9); a video pack form has the Video pack section and
neither of the other two, an image folder form has the Image folder section and
none of the others, including no Upload draft section because it has no title to
send, a video form has the Screenshots section and no pack section — while the
other four forms have the Upload draft section, which is the field list deciding
rather than the widget, and while the poster box is in all five, the source row
label is the one the release type has because a folder with videos is a
different thing to pick than a folder with photosets, a folder with photos in
it, or a folder with images in it, a new pack release starts with no values
because its field list has no defaults of its own, and picking a directory
records the source without creating an item — the items of a pack are what the
scan writes. `test/release_store_test.dart` covers the two dates the manifest
records: `create()` writes the creation date and the write that created the
release is its first edit, both dates are read back from the file, a manifest
without them or with a value that is not a date loads with none because the app
writes what the file contains rather than a date it invented, saving stamps the
last edit while keeping the creation date as it was, and the stamp the
operations that write files inside a release make changes only the timestamp —
the field values the user has not saved are not written, so a dirty tab keeps
its values — and reports false when the manifest is not there or is not an
object. It also covers the three keys that are not fields, dates or IDs: each is
written and read back, and a manifest without one, or with a value this version
does not know, reads as the default rather than being reported as an error — the
shape the files were written with, a message with the signature, and a private
torrent. The two flags are checked as values the store is given rather than
values it decides: a new release's come from the settings and a clone's from the
source, so the same write serves both paths. `test/clone_controller_test.dart`
covers the copy rules: the fields the user writes are copied and the six the app
fills from the movie file are not, `sceneUrl` is copied although it has no form
row, `draftUrl` is not copied because a run wrote it while `parentForum` is, the
two flags are the source's rather than the settings' defaults, the poster record
is copied with its URLs and no other record is, the poster file is copied to the
same relative path when it is on disk, and a record whose file is not there is
written without a file, a source with no poster copies no manifest, and the
three poster states are what the manifest says, while a poster record that
belongs to an item is not the poster. The name must differ from the source's
while the folder-name rules still apply, the default save path is the folder the
source is in, a copy that fails removes the folder the create made, and only a
successful create is recorded in the recent list.

`test/tag_sort_test.dart` covers the tag rule as a function over a line: the
parts are put in alphabetical order, the spaces around a part are not part of it
and an empty part is dropped, the order does not depend on case, a tag the line
already has is written once with the first spelling, a line with nothing in it
answers with nothing, and the parts are joined as the app writes a tag line
elsewhere.

`test/field_validation_test.dart` covers the rules as a function over a field
list: a required field with no value, including one the app fills, the optional
fields being allowed to be empty, the three shapes a date may hold, the spaces
around a value not being part of it, and the URL shape the Upload draft
section's field is gated on — an absolute URL on the site with a positive `f` —
and the shapes a request cannot be built from: an id on its own, a path with no
host, a host the app does not name, a page that is not a forum, and a parameter
that is not a number. The rule asked for one field is the rule in the list,
which is what a section that owns its row asks for. A field list that has not
stated its required set is not checked, and the problems are in the order the
list lists the fields. `test/image_dimensions_test.dart` covers the header
reader: the dimensions a JPEG, a PNG and each of the three WebP chunk types
declare, that a header it does not understand is not guessed at, that the walk
reads only as far as its markers reach and asks for nothing after its frame, and
that a photo with no frame marker anywhere is reported as unmeasurable, which is
the only case the walk can end on now that it has no bound.
`test/masonry_test.dart` covers the placement: a photo at or above the span
ratio takes two columns, one below it and one whose header could not be read
take one, a span starts where both of its columns are free so the other keeps a
gap, ties go to the lower column index, and a grid that caps its span at one
puts every photo in one column and packs them as the shortest column, which is
what the Screenshots grid asks for. It covers the columns the grid fits from the
two widths it is given: as many as fit at the portrait width, each drawn at the
share of the space so the space is used up rather than leaving a strip at the
right that is narrower than a column, and a space narrower than the width is one
column. It covers the number of columns a landscape takes as the rule that works
it out of the two widths, including a pair that is not a whole multiple apart,
which takes the nearest whole number, and a landscape narrower than one column,
which takes one. It covers the columns each kind of photo gets when a pack's
grid is split: a kind with no photos has none, a kind with photos has at least
one column — for a landscape that is one of its own, so the span — and never
more than its photos need, and what the two minimums do not take is shared in
proportion to the counts, with a zone already at its need giving its share to
the other, and that a landscape zone is given whole spans, because a photo of
that kind cannot be placed in one column: the column the rounding leaves over
goes to the other kind where it can take it, and where neither can it is not
counted, so the width is shared out among the columns that are. It also covers
that a space which cannot hold a column of both kinds is not split at all, and
that the share of the space is bounded only when the caller gives a maximum:
with one the columns are drawn at the bound and the width past it is left, and
a share below the bound is still the share.
`test/image_tile_test.dart` covers the shared tile's labels: two tiles at the
same width that differ only in the length of their text are the same height, for
the file name line and for the line naming the group, because the height the
packing reserves counts one line for each label (`ai/picking.md` §7). Both tiles
come from one run, so the test does not depend on what a line of the label style
measures, and it also checks that the whole name is still what the widget holds:
only what is painted is cut.
`test/photosets_test.dart` covers the pack's list of sets: the header naming the
list, the row naming its two columns, and the line naming each set the scan
read, with the pair a line says being the photos the run picked for that set
against the count the scan recorded for it, and the lines appearing one by one
as the scan reads them. It covers that a line names a set with its whole name
when the name has a date in it, because the part after a dot in a date is not an
extension (`ai/photoset_pack.md` §2), and `test/display_name_test.dart` covers
the rule itself: `set01.zip` is read as `set01`, and a name the user wrote is
not cut at a dot. It covers that a header is not drawn above an empty
list, that the row naming the columns sits between the header and the first line
with each header above its own column, and that alternate lines are tinted as
the two tables tint their rows. For the single photoset it covers the same
strings resolved for one set with the words a list would need null, so nothing
is drawn below its rows, and no scan row either, because a row counting items
says nothing when the item is the folder. It also covers that the count a pick
wrote is handed to that write path at the end of the run, and that a run which
copied nothing answers 0, because the count is what the run wrote rather than
what is on disk. So the tests that compare a run's numbers read them from the
map the write path was given, or from the tiles after the page is built again,
and a test that needs a run to be over waits for the end of it; a test that
looks at a run while it is going waits on what the run has reached, a line or
the progress row, both drawn only while the run is running.
The three open buttons the heading has are tested with the two fake openers the
draft and Torrent tests use, because the widget calls them. The record's values
are put on directly, because a test about the buttons is not a test of the run
that writes them. The tests read the row as it is drawn — the three buttons at
its right edge when the row has room for them, and as the line below when it
does not, at a window narrow enough that the measured parts do not fit — a
button drawn disabled while the record has no value for it, an open asking the
fake for the link the record holds, the path joined with the release directory,
and the folder that path is in, and a failed open naming what was attempted.
The heading fit measurement includes each badge's border, with a regression at
the width where the row must stop.

`test/tab_navigation_test.dart` covers the content area's page keys. It runs on
`TargetPlatform.linux`, because a widget test reports a mobile platform where a
scroll view inherits the primary controller by default, and the inheritance the
widget asks for is what makes a page resolve to the one the content area owns;
the override is cleared inside the test, since the framework checks the debug
variables before it runs `tearDown`. It covers a page resolving to that
controller, the default focus reaching a page that has nothing focusable in it,
which is the shape the recent list has, Tab still reaching the first field
through it, a page move of one page height, a move past what the page has
stopping at its end, Home and End reaching the top and the bottom, a press that
arrives during a move starting from where the page is rather than from where the
first move was going, a focused text field keeping the keys for its caret, a
focus outside the content area reaching no page, and the empty state, where
nothing has attached a position so the key is declined rather than answered with
one that does not exist. Since a key starts a move rather than answering with
where it ended, the positions are read after the move finishes; the mid-
animation read is on the frame after the one the move starts on, because that
frame does not move the page, and repeated presses are settled one at a time so
they add up rather than cancel each other in a single frame. The declined cases
read the key result, which is what shows nothing handled them, and the focus-
outside test asks for focus on purpose because the content area would otherwise
hold it. The field tests compare against the position the page had before the
key was pressed, because showing the caret can move the page; the field is
placed below what one page shows, so focusing it is what moves the page.`test/app_shortcuts_test.dart` covers the app-level placement: the keys are
reached from a focus inside the app and from a focus inside a popup route, a
nearer handler is asked first, and Ctrl+S reaches the shared save flow with a
popup open. The app is built as `app.dart` builds it, with the widget placed in
`MaterialApp.builder`; the save is real file IO, so it runs inside `runAsync`
like the close flow's tests.

`test/media_info_test.dart` covers the parser against a captured fixture: the
six values formatted as `ai/release_editor.md` specifies, a part ffprobe does
not report left out, the first stream of each type, and the container name.
`test/file_size_test.dart` covers the size display: the byte count with its
human-friendly form, a byte count too small to have a shorter form shown as the
number alone, and a value that is not a number shown as it is. It also covers
the human form alone, the form a fixed-width cell shows, and the same two edge
cases through it. `test/native_tools_test.dart` runs the real binaries through
`ToolRunner`: `ffmpeg -version` succeeds, a nonexistent executable reports
`ToolRunNotAvailable`, a non-zero exit code reports `ToolRunFailure` with its
code and output, and a call given a shorter window than the default is stopped
at it: `sleep` on PATH with a 1s window reports `ToolRunTimeout`, and its exit
entry records no code, which is what shows the window is the one the call was
given rather than the constant. The two 4K cases are separated into
`test/heavy/video_metadata_test.dart` (a real ffprobe call and the editor's
values) and `test/heavy/screenshot_generation_test.dart` (a full-resolution
screenshot and its dimensions); both are tagged `heavy`. The remaining real
`mtn` calls write a screenlist JPEG and check that blank frames stay in the
grid. The same file covers the log the runner writes: a call that writes one
line produces a line entry and then an exit entry with its code, the input is
repeated on every entry so an entry stands on its own, and a last line with no
newline is still recorded. Another test shows the environment reaching the
child — `sh` on PATH echoes the variable the call was given — and that the
recorded input holds no copy of it, which is why a credential is passed this
way. The tests build the
runner through `test/test_runner.dart`, which has an empty bundle directory, so
every tool is read from PATH: one the app does not ship, and one that prefers
the bundle but has nothing in it. `test/tool_locator_test.dart` covers the
resolution rule: a tool with a bundle directory and no path fallback is read
from the bundle, and a tool that is not in the bundle is `ToolNotFound` even
when PATH has it; a tool with the fallback is read from the bundle when it is
there and from PATH when it is not; a tool with no bundle directory is read from
PATH. A file without the execute bits is not a tool, in the bundle as on PATH,
so a tool with the fallback uses the system copy instead. On Windows the name
with the `.exe` extension is the one found, in the bundle as on PATH — the case
the resolver could not find before. The PATH and the platform are constructor
parameters, so the test points them at a temporary directory and runs on either
platform; the execute-bit tests are skipped on Windows, where there are no
permission bits for the rule to check. `test/screenlist_rows_test.dart` covers
the rows formula on its own, as the spec asks: below the minimum, exactly one
frame per minute, a duration rounded up to a whole row, and above the maximum.
It calls `ImageGenerator.screenlistRows`, the service that owns the rule now.
`test/screenshots_test.dart` covers the Screenshots feature: the controller
names the files `_rp_screenshotNN.jpg`, seeks to the centre of each equal
segment of the duration, calls mtn once with the rows the duration gives,
records the screenshots and the screenlist in `images.json` with the item they
belong to and their kind, relative to the release directory, keeps the records
of the other kinds and items when it regenerates, decides the screenlist by the
file on disk rather than by the exit code, and reports an empty or missing path
as `fileNotFound`, a screenlist that was not written as `screenlistFailed` and
mtn not being installed as `mtnNotAvailable`; a run that does not finish still
records and returns what it wrote (the tools are fakes there). It also covers
the reporting: each record is reported when its file is written, not when the
run ends, and the records reported are the same ones the manifest holds, in the
same order. A run with 0 records only the screenlist, and a record whose file
was deleted is not shown, because what a section shows is the records whose
files are on disk. The widget tests check the slider range and the shared 1000
px cap on the controls, not the full-width grid,
the Generate button below the slider rather than in the title row, that the label,
the slider and the count are on one row, that the section shows the images the
fake tools write, that the screenshots are still shown when the screenlist was
not written, that the grid fits more than two columns in a wide section and caps
each tile at 500 px, with the screenlist as its first tile at the top of the
left one, that the name under a tile is centred, that the button becomes
"Regenerate" once images exist, and
that a tile's key changes on regeneration so the image re-resolves the rewritten
file. It also covers scaled text without a bottom overflow: a 2× text-scale
regression uses the measured label area. It also covers the placeholder: with
no item the section shows the
placeholder saying to select a video first and shows no controls. It also covers
the run as it goes: the fake writes one frame and then waits for the test, so
the section is looked at in the middle of a run and shows only the frame it has
been told about, and the function the editor passed it is called when the run
ends, not while it runs. `test/uptooda_test.dart` covers the parser against a
captured `rpstub` fixture: the four URLs are read from the fields the tool
reports, `success: false` is an upload failure whether the process exited 0 or
1, output with no JSON is `noResult` (which is the unknown hoster case), and the
runner results map to `toolNotAvailable` and `timeout`. Another test checks the
arguments the spec fixes: one image, one hoster, `--code_lang json`,
`--thumb_width 300`, and no `--code_type`. A last one checks that the
environment a call is given reaches the runner unchanged, so a credential is not
in the recorded arguments. `test/upload_controller_test.dart` covers the rules
the upload spec states: an image already recorded for a hoster is skipped and
one that failed is tried again, a hoster that is not selected is never called,
the state read at open is what `images.json` holds for every hoster in the
registry, so a run starts from what the hoster already has rather than from 0, a
failed upload does not increase `done`, a hoster with nothing to upload reports
a complete run, one image at a time per hoster while the hosters run at the same
time (the fake counts what is in flight), a successful upload is written to
`images.json` in the record shape, the work list is in the order the file lists
the records, a poster record has no item because a poster belongs to the
release, and the environment is built only for a hoster whose registry entry
names a settings service — an empty value is not passed as a variable. The tests
take the hosters from `hosters.dart`, so they test the same data the app uses.
It also covers the last-edit stamp: a run that wrote a record stamps it and one
that wrote nothing does not, with the store a fake that records the stamps.
`test/upload_section_test.dart` covers the widget: the 1000 px section cap and
that the Upload button follows the final hoster progress bar. The hoster list is
rendered with every hoster checked by
default, only the checked hosters are passed to the controller, and with the
`--dev` flag the real hosters are replaced by the mock ones, so the section
lists only those and a run calls them. A bar is drawn for every hoster from the
state read when the section is opened — a release opened with its images
uploaded shows full bars, and a hoster that cannot run, or that has none of the
release's images, still has a bar: an empty one with the count reading 0 / 0. It
also covers the placeholder: a release with no images, and one with a poster but
no screenshots, show the placeholder saying what has to happen first, no hoster
list, and no Upload button. It also covers the counters being read
again when a generation run ends: the test takes the rebuild the section
registers with the editor, changes what the store holds, calls it, and the bars
show the new count. It also covers that a run here ends by telling the editor,
because the run is itself what changes what `images.json` holds. It also covers
the credential rule: a hoster whose value is empty is rendered with an inactive
checkbox and the tooltip that says where to set it, and is not called; with a
value its checkbox is active and the value reaches the call. The store is a fake
there, given the manifest the section is opened with, so the run completes
inside the fake-async zone instead of through `runAsync`, and the settings are a
real controller given values directly, because reading them from the store is
what `test/settings_test.dart` covers. `test/fake_secret_store.dart` is the
credential-store fake both test files use. `test/style_test.dart` covers the
style grammar: `{content}` as the wrapper, a value with no `{content}` emitted
as it is, an empty value as no wrapper, a comment only at the start of a line,
`{token}` as another key, a token cycle left as it is rather than resolved
forever, and an undefined slot returning its content unchanged.
`test/template_renderer_test.dart` covers the line rules: a variable produces
its value, a skipped section produces no line at all, an inverted section
renders when the value is empty, a style slot wraps its content, `{{blank}}`
produces an empty line while an empty line in the template produces nothing,
consecutive blanks collapse to one, leading and trailing blanks are trimmed, the
result has no trailing newline, a block variable is inserted with its own lines
— each of them subject to the same rules as a template line — and a section not
closed on the same line is reported. `test/message_controller_test.dart` covers
the value rules: a tracker and a release type become the folder and the file
name, a template not in the bundle is reported, the title is rendered from the
title template and written to `title.txt`, the title file of the release type is
read before the tracker's and the tracker's is the fallback when the type has no
file of its own, the value the render builds from the two resolution fields is
the range, or the single value when both ends are the same photo, and nothing
when neither has been written, the formats a render reads are nothing when every
format in the value is jpg, so the line is dropped while a mixed set still lists
them, its parentheses are omitted when the site number
is empty, a
tracker with no title template still generates the message with an empty title,
a type with no title (`hasTitle`) reads no title file and writes no `title.txt`,
the poster comes from `posterHoster` whatever order the record holds and has no
value when that hoster is absent, that the first poster record is the primary
one, that with `--dev` the poster hoster is the first test hoster and the block
names the test hosters with the second as the backup, the block is one spoiler
per hoster then the backup poster with the screenlist as the last item, that a
photo is rendered in the block like a screenshot, the list of sets the pack
builds as a block variable: one line per item with the name the display rule
gives it and the count the scan took, a line for an item whose count was not
written names the set by its name alone, a pack with no items produces nothing
so its template line is dropped, and a type with no list of sets produces
nothing for the variable, a hoster with nothing uploaded produces no spoiler, an
image with no `thumb_url` is skipped, a poster on the poster hoster produces no
backup spoiler, nothing uploaded produces an empty block so its line is dropped,
and the text is written to `message.txt` with no trailing newline.
The asset bundle is a fake that answers from a map, so the
path rule is tested without the bundle on disk, and it throws the shape the real
bundle throws for a key it does not have, so the store's guard is tested against
what the app actually gets. `test/message_section_test.dart` covers the widget:
the Generate button below the app signature checkbox and, when present, below the
screenshot layout option, not in the title row, that the box and the title
line show what their files contain, that clicking Generate replaces the box and
writes both files, that a type with no title draws no title line and writes no
title file, that an edit in the box writes the file immediately, and that each
copy button puts its text on the clipboard — the clipboard is a platform
channel, so the test records what the app writes to it. It also covers what is
drawn when there is nothing to show: with the images uploaded and nothing
generated the section has its title, signature checkbox, Generate button, and
placeholder — for a type with a layout option, Generate is below that option. It
also covers the 1000 px-high scrollable text viewport. It also covers the
generation gate: with nothing uploaded to the poster hoster, and with a record
that has no entry for it, the title row has no button and the placeholder says
what has to happen first, and neither flag row is drawn in that state (rule 14)
— the test uses the video pack, the type that can draw the shape row, so both
rows are covered. The button and the rows appear when the editor calls the
rebuild the section registered, which the test does by changing what the fake
store holds and calling it. It also covers that the copy button for the box is
at its top rather than in its middle. `test/pornolab_client_test.dart` covers
the rules the client applies without making a request: a forum id read from a
URL — the accepted shapes and the ones the rule refuses — the draft id read from
a link the app stored, the link built from the site rather than from what was
pasted, the form body encoded as UTF-8 and read back the same, a token read from
either form the page writes it in, a body read as the charset the response
declares — windows-1251 and UTF-8 as they say, Latin-1 for a charset the app has
no codec for or none declared, including the token read from a page in the
site's charset, which is the case that failed, the response headers the log
records with the ones that carry a credential left out, and a response read as
JSON for `draft_id`, for `error_code` 1, for a code the app does not know, and
for a shape it does not read. The page is a trimmed fixture written as a string
in the test, because the file the sample came from names a real account and is
not in the repo. The header is checked against `app_info.dart`, so the name and
the version the app sends are the ones the app has, and the name as one word
rather than as the display name. A request that gets no answer is checked
through a fake `HttpClient` that answers with an error instead of a connection —
it has only a factory constructor, so it cannot be extended — and the test reads
the test reads the log back to see the request entry and then the failure entry
with the reason, so the log is what shows why a run could not be made. The plain
text copy is checked in `test/debug_text_log_test.dart`: a run that was not
started with `--unsafe-verbose-tracker-logging` writes nothing, and a run that
was writes the block, appends the block after it in the order the calls were
made, and writes the frame the shape describes — the marker lines, the date, the
line the block is about, a header as `name: value` — for each of the three kinds
of block. It also covers the
login: the form body encoded from its Windows-1251 bytes, including the word the
site's own form uses for its submit button, a value with non-ASCII characters, a
character the codepage cannot represent, and an escape for a byte under 0x10,
and the body with the captcha's two fields in the order the form declares them;
the three parts read out of a page that asks for a code, and a page with only
some of them not being a captcha; the `Cookie` value built from the `Set-Cookie`
headers — attributes dropped, pairs joined, more than one header, an answer with
no pairs; and the judgement of the three shapes. A wrong cookie on the page the
token is read from is checked as the answer the site gives it: the 302 with an
empty body, not followed, so the call ends there (`ai/uploading_draft.md` §6).
Those are the shapes the tests hold rather than shapes observed on the site, as
the rest of this feature's shapes are, except the captcha shape, which was read
from a page the site gave, and the redirect a wrong cookie gets. The login entry
is read back from the log to see the credentials as the marker and the form's
two constants as their values, and no entry holds a cookie; a captcha entry
records the code and the sid as their values while the cookie stays the marker.
The first request a login makes is checked for carrying no `Cookie` header, and
the request with a code for carrying the cookie the captcha page gave, and the
token cache for being dropped by a login. `test/draft_section_test.dart` covers
the section: the Upload button below the parent forum row and Publish remaining
in the title row, the gates and the order the tooltip says them in — the message, a
stored cookie, the forum — the row not being drawn while nothing has been
generated and a link the release already holds still being shown there, the row
showing the words of the shape rule, a value typed into it going through the
editor's write path, a run sending the two files the Message section owns rather
than the text in the box, the link a run answers with being written through the
write path, a stored link's draft id being the one the next run uses, a run with
no cookie stored not being made and saying where to log in, a cookie the site
did not accept being said as the result it is with the run not made again, and a
run that fails for any other reason being made once, a refused run saying what
it refused, the link opening the browser through the fake launcher and a failure
to open being shown as text, the title naming the tracker and the label above
the link saying what it is, with the label not drawn when there is no link, the
copy button writing the link to the clipboard through the mock platform channel,
and the section rebuilding when the Message section changes what it shows. The
client is a fake, so no test reaches the network; it is
`test/fake_pornolab_client.dart`, the same one the settings tests use, because
both controllers take it as a constructor parameter and the same fake is what a
test reads the calls back from. The settings are the same fake `SecretStore` the
settings tests use. `test/settings_test.dart` covers the settings: settings.json
is written in the shape the format describes, a missing or unreadable file reads
as the defaults, values of the wrong type fall back to the defaults, changing a
setting writes the file immediately and notifies, the same value again is not a
write, a file that cannot be written is reported as `writeFailed`, a stored path
starting with `~` is expanded when the app uses it rather than when it is
stored, and the expanded path is built with the context's separator, checked
with a Windows context because a rule that reads the platform can only be tested
on the platform it reads. The system language asks for no locale, and the
settings tab is opened once rather than twice. For the credentials: a value goes
to the store rather than to settings.json when the store is reachable, a value
is stored plainly only when plain storage is allowed, clearing a field removes
the entry rather than storing an empty string, and plainly stored values are
read back when the store is not reachable. The widget tests cover the page: the
section list shows the three sections and selecting one shows that section's
content, choosing a language writes the file, the Releases section shows the
setting and the two defaults as the settings hold them — on by default as a
settings file that does not exist is — writes the setting when the field is
submitted, when it loses focus, and when the page is removed, writes a default
when its checkbox is clicked, and draws the field and the folder button on one
line with the button to the right of the field and the field capped as the rest
of the page is, and the same check at a window narrower than the two controls
need shows them on two lines, because the point where the row stops is what the
controls need rather than a page breakpoint, the Integration section shows the
store state and the plain option, and a key typed into the field is written to
the store, including text that is still in the field when the tab closes. The
test builds the page inside the provider so it can remove the page while the
provider stays, which is what closing a tab does. For the row the login is on:
the field list is the four entries with the flag that says which of them the
page obscures, the username shown plainly and the password masked, the three
controls on one line — checked by where they are drawn, as the Message section's
tests do, because the page has another row an ancestor finder would match —, the
fields capped at the same width as the API key fields, and the same check at a
window narrower than the three controls need shows them on three lines, because
the width where the row stops is what the controls need rather than a page
breakpoint. The fields are disabled while a cookie is stored and the button
commits the fields before it calls the site, says Log in when no cookie is
stored and Log out in the error colour when one is, is disabled while a
credential is empty or a call runs, and shows the words for a refused login in
the error colour and the word for a login that worked in the green the page uses
for it, changes when a login is made from elsewhere, and a logout removes the
value without calling the site and takes the word for the login that made the
session away, because the space says the outcome of the last action. For the
captcha the page shows when an answer asks for a code: the word, the image and
the field for the code, the button gated on the code, the second call made with
the captcha and what was typed into it, and a captcha kept only for the answer
that asked for it. The image is not fetched, so the test reads the provider the
widget was given rather than the image it resolves; building the widget starts a
load, so that one test does reach the network, and the image widget's error
builder is what keeps a load that does not work from being reported as an error.
A test that types into a field and does not commit it closes the page first,
because the commit at dispose time reaches a controller the provider has already
disposed. The plugin is a method channel and cannot be exercised in a test, so
these tests use a fake `SecretStore`; the reads and writes are real IO, so the
interactions run through `tester.runAsync`.
`test/release_wizard_controller_test.dart` covers the point where the two
defaults reach a manifest: the release is built with the values the controller
was given, and a release built while the settings said one thing keeps them when
the settings say another afterwards, because the flags on a release are read
from its own manifest. The wizard widget has no test of its own, so this is
where the defaults are checked: the widget reads them from `SettingsController`
and passes them, as it passes the directory, and the controller is the object
that hands them to the store. `test/stash_client_test.dart` covers the parser
against a captured StashDB response: the values are read from the fields the
schema names, a studio including the URLs the domain is read from with the site
each URL is recorded under and that site's category, because those two are what
say whether a URL is the studio's own site or a link to another database, and a
site or a category the response does not report reads as an empty name; the
image order is kept because the first image is the poster, a part the response
does not report is an empty string rather than a guess, and the shapes a failed
query can have are reported as their own cases. The transport is not covered,
because it needs a real client; that is what the user tests against the live
instance. `test/stash_controller_test.dart` covers the input rules — a UUID, or
the last part of a scene URL, with a query or a fragment not read as part of the
id — that an invalid input and a missing key are reported before anything is
asked for, the mapping from a scene to fields — including the date field taking
the release date and falling back to the production date, the subsite and site
field reading the domain from the URL the preference order names (the Primary
sources category, and within it the URL whose host is named for the studio, else
the first in that category; then the site named Studio, then the first URL with
a host; a URL with no host is never a candidate), with the name's capitalization
when the name is the same word as the host and falling back to the name when
there is no URL with a host; the same values for the recorded cases in
`test/fixtures/stashdb/`, each file asserting what the case is known to need, so
the rule is guarded against real results as well as against the shapes a test
invents; and the title with the site number cut off every occurrence of it and
the ends of what is left trimmed — that the fields filled from the
movie file are never filled from StashDB, that the values offered are the names
the type's field list has, in the order that list gives them, so the same value
is written under the name another type has (`ai/single_photoset.md` §9), that a
value the import changed is the
kind the widget maps to a message plus the parts the app keeps and the parts it
cut, that a domain read from a URL outside the Primary sources category is a
note naming the URL it was read from while one read from the URL the rule names
produces none, and that a note names the field the value is written into, which
for the single photoset is the name that type has, that the poster preview is
written to a file named after the
scene and removed when the popup closes, and that a domain the bundled mapping
has is what the field gets before the rule — including through a URL with
capitals, `www.` or a path — while a studio with no URL has no domain to look up
and so is not mapped. The mapping is read through a fake bundle, so a test that
is not about the file is not also about the file. `test/domain_map_test.dart`
covers the mapping service against a fake bundle: a key is read as the app
computes the domain, while a value is used exactly as the file writes it, an
entry whose value is not a string is not read, an asset the bundle does not have
or that does not parse or is not an object gives an empty mapping rather than an
error, and the file the app ships is checked as the mapping the app reads.
`test/stash_section_test.dart` covers the widget: the input and the Fetch
button, that nothing is shown until a scene has answered, that a successful
fetch opens the popup with every value listed and its checkbox checked — the
values are read from the mapping through the provider scope, so the popup shows
what it holds after the read completes, and a domain the mapping has is what it
shows and what Apply writes — that closing the popup without applying — by
Cancel or by clicking outside it — writes nothing, that only the checked ones
reach the callbacks, that the poster goes to the poster callback and not to the
field one, that the poster row shows the image for the file the download reports
and shows only its link when the download fails, that the image is below the
link rather than beside it, at the width the row has and 240 px tall, fitted and
drawn to the left, that a value the import changed is listed in its own
subsection below the poster, under the "Import notes" title, as the message that
says what was done to it followed by the value with the part it cut struck
through and with no checkbox of its own, that a domain read from a URL outside
the Primary sources category is listed with the URL it was read from, and that
the two studios of one field each have their own note because the note's key
includes its place in the list, and that a value it did not change leaves that
subsection out, that the input has focus again after the popup closes, that the
popup is capped at 1000 px, and that a failure is shown as a message; for the
single photoset, that the rows are the names that type's field list has, said
with the words that type uses, and that Apply writes those names
(`ai/single_photoset.md` §9). Its
settings are a fake `SecretStore` with the values the test puts in it, its
settings store is a fake too, its `AssetBundle` answers from a map so the
mapping is what the test gives it rather than the file on disk, and its
`ImageDownloader` records the paths it is asked to write to and writes nothing,
so the poster row is checked as the widget it builds rather than as a decoded
image and the test still does no file IO and does not need `tester.runAsync`.
`test/recent_releases_test.dart` covers the index: the file is written in the
shape §7 describes, a missing or unreadable file reads as an empty list, a value
the model cannot read is not kept, recording the same directory updates the
entry rather than adding a row, the 51st entry drops the one opened least
recently, the sort orders by the column it is given and breaks a tie by the
directory path, sorting does not change the order the list holds, the check
drops the entries whose folders are not there and writes the file when it does
and writes nothing when it drops nothing, the scan lists only the subdirectories
that hold a `release.json`, reads a directory that is not there as nothing
found, keeps a folder in both the index and the scan as one row with the index
values, and writes nothing to the file. It also covers the tab rules: the
startup read opens the recent tab once, and opening a release that is already
open selects the tab that exists rather than adding a second one. The widget
tests cover the page: a row for each entry, no row for an entry whose folder is
not there, a row the scan found showing the name and the path and nothing else,
a header click sorting the table by that column, and that a row click opens the
release it names. The store is pointed at a temp directory and so are
the settings the page reads, so the scan is asked for the temp directory rather
than the user's; the reads and writes are real IO, so the widget tests run them
through `tester.runAsync`. `test/window_record_test.dart` covers the window
record: the file is written in the shape §7 describes, a missing or unreadable
file reads as nothing, a line this version does not read reads as nothing — a
version the app does not write, a number that is not a whole number, a size
that is not positive, a line that is not four numbers, a state that is not one
of the two the app writes — and a line this version does read reads as the
record it states. Recording the record the window has writes the file, the
same record as the one already recorded is not written again, a record that
differs only in its state is, a record the app cannot store is not recorded
and leaves what was recorded as it was, a window closed maximized keeps the
size that was recorded, the size recorded at a size change is the size a later
maximize keeps, and the size a window was restored to at an un-maximize is not
recorded — the record keeps the size it had and the window is asked for it,
which is what the test reads. A window already at the recorded size is not
asked for a size, and a record with nothing recorded yet uses the size the
window has. A file that cannot be written is reported rather than swallowed.
An event is written through the callback the feature registers, which the test
registers the same way the composition root does, and a size change through
that callback records the size. The store is pointed at a temp directory, so
the file is the app data directory's file with the name the format gives it.
The window is `test/fake_window_gateway.dart`, the fake the window tests use,
because the plugin is a method channel and cannot be exercised in a test; it
answers with the record it is given, keeps the sizes it is asked for so a test
can read them, and a test can fire an event through the callback it is given.
What these tests cannot cover is the runners reading the same file: there is
no test host for the C and C++ runners, so the version constant, the rules
about a line, and the directory are written the same way in all three readers
— one rule with three implementations, not three rules.
the tool's typed result, the first line with text is the version as the tool
wrote it, a call that printed nothing is reported rather than guessed at, the
one tool whose version call does not exit 0 — mtn — is shown by what it printed
rather than by its exit code, the arguments the mtn version call is given, and
the order the page lists the tools. It covers the concurrency as well: a wrapper
that does not answer until the test lets it is reported after the ones that
answered, so a hanging tool is not what the other results are waiting for. It
also covers the tab rule: the check tab is opened once. The widget test covers
the page: the title and the two column headers, a row for each tool with what it
reported, including the mtn row showing the version it printed to stderr, the
status icon each result maps to, the capped and centred block with the centred
title while the text inside the table stays at the start, and a row that shows
the spinner in the icon column until its own result arrives while the rows that
answered show what they reported. It also covers the store check: a store that
answers is reported as working and the probe key it wrote is gone again, a store
that cannot be reached is reported as not available, and both outcomes are
written to the log as a `check` entry with what the store answered as the error,
because the page shows only the state. The store is
`test/fake_secret_store.dart`, the credential-store fake the settings tests
already use, because the plugin is a method channel and cannot be reached from a
test: what these tests say is what the check does with the store it is given,
and for the app the precondition is a running Secret Service (§7). The widget
test covers the section as its own widget: that it is drawn on Linux only — on
another platform the tool table is the same, no check is made, and nothing is
written to the store or to the log — and on Linux that it titles itself with
`SectionTitle`, shows the state the check ended with, draws a failure with the
error colour, and is the shared mark as a spinner until the answer arrives while
the tool rows show what they reported. The log these tests are given is
`test/fake_tool_log.dart`, the fake that keeps the entries instead of writing
them: a widget test runs in a fake async where a real file write never
completes, so a test that shows what a check reported cannot be given the real
log, and a test that needs the entries as the log file holds them reads them
through `toJson()`. The tool wrappers are fakes that answer with a result the
test gives, so these tests do not need the tools installed; the one test that
checks where the log is written runs the real ffmpeg through
`testRunner()`, as the native tool tests do. `test/torrent_file_test.dart`
covers the bencode reader: the flag is read from the `info` dictionary, a flag
of 0 is false, a file whose `info` has no `private` key is not private, a value
there that is not an integer is not a flag and is not guessed at, bytes that are
not a bencoded dictionary are reported as unreadable, and a key that is not the
flag — one outside `info`, one inside a nested dictionary, one inside a list —
is skipped rather than read. The fixtures are built from the parts in
`test/test_bencode.dart`, the file both this test and the section test use, so a
dictionary is closed by the same rule the format has and the two fixtures cannot
disagree. `test/tracker_config_test.dart` covers the config file: the first read
writes it with the rules the app knows and reads them, a file that states a rule
is read as the file states it, a file the app wrote is read again as it is
rather than written again, a rejected file is left as the user wrote it and
answers with the case it is and the key it named rather than with rules, the
`trackers` section is a key the format requires, a value that is not a whole
number of bytes is not a rule, a piece length that is not a power of two is not
the shape the format states for that key, a power of two outside the exponent
range the tool takes is not either while the two ends of the range are, the file
size rule is not asked to be a power of two because nothing turns it into 2^n, a
key the app has no rule for is not the shape the format states, a tracker the
file names that the app does not know is reported, a block that is not an object
and a top level that is not an object are reported, a file that is there but
cannot be read is reported as a case of its own, and a file that cannot be
written is reported rather than swallowed. The reader is tested as a pure
function over the decoded JSON, so the rule does not need a file, and the store
is tested against a temp directory with the real file, as the settings and
window record stores are. It also covers the read being once per application
run: the second read of the same store is the first answer, not the file again,
so a change made while the app is open is what the next start uses. The one test
that needs a file it cannot read has POSIX permission bits as its precondition,
which `dart:io` cannot set, so it asks `chmod` for them as the tool locator
tests do, and is skipped where there are no such bits.
`test/mkbrr_test.dart` covers the wrapper: the arguments the spec
fixes — the source, `--private=` with the value the call is given, and
`--output` with the path the app asked for rather than the tool's default; for a
modify, the file it is asked for, `--private=` again, and the name and the
directory as two arguments rather than one path, because the tool's default
output directory is the working directory the runner does not set — the typed
results, the window the create call asks the runner for (60 minutes, while the
version call keeps the default), that the line a failed modify prints is the
reason and not the exit code, and the progress reader against a captured sample
of the tool's output: the percentage is read from each carriage-return-separated
segment, the rate from the bracket before it and the time left from the pair
after it, a field a segment did not have is null, a segment with no percentage
is not progress, a segment split across two reads is still read, and the last
segment, which has no carriage return after it, is read after the process ends.
It also covers the piece length: the maximum is asked for as 2^n, with the
exponent the value has, and no rule is no flag. The values the test gives are
ones the reader accepts, which is what the config test is for.
`test/torrent_section_test.dart` covers the section: the 1000 px section cap and
the Create button being the last thing the section draws, below the flag row and
the check line, and not in the title row. The bar
and the percentage as the callback reports them, the rate
and the time left as the lines that are drawn only when the segment had them,
the button disabled while a run is going, the output path built from the release
name, each result mapped to its message, the file already on disk when a release
is opened again and a file named after an older release name, which is not the
one this release would write, the link that opens the release directory and the
message a failed open shows, and that there is no link while nothing has run and
no file is found. It also covers what a run is given and what a refused one
says: the maximum as the store answers with it, not as the app knows it; a
rejected configuration is not run at all, and each case the reader states has
its own words, shown as the popup with its title and Close rather than as a
line in the section, and nothing is left in the section once the popup is
closed; the case that lists the values the rule allows shows each as the byte
count with the same size in the human form, and every value it shows is
checked against the rule so the words cannot name a value the reader would
refuse; the popup is capped at 1000 px like the other popups; and the notice a
run makes is not made for a run that never started.
It also covers the placeholder: with no source picked the
title row has no button, draws no flag row (rule 14), and the section says what
has to be picked first, with the wording the release type decides — a file for a
single video, a folder for a pack — and that the button appears when the editor
calls the rebuild the section registered. It also covers the flag row: that it
is the first thing under the title, that it shows the value the record has, and
that when a file is on disk it shows the value the file states rather than what
the record says; a file that cannot be read is reported as such and the row is
inactive. The row is not drawn when there is neither a source nor a file (rule
14), and it is drawn for a file that is already there even when no source has
been picked. Changing the flag with no file goes through the change path without
asking; with a file the section asks first, a decline writes nothing and the row
goes back to what the file states, and an agreement runs the tool and the value
goes through the save path, not the change path, which is what the test records.
A change the tool could not make says the reason it gave and leaves the row as
it was, and the row is inactive while a run is going. The tool and the folder
opener are fakes that answer with the result the test gives. The existing-file
test puts the file on disk before `pumpWidget`, and the check the widget makes
while it builds is a synchronous one, so it works in the fake-async zone. Each
mapping is its own test, because the section keeps the outcome as its own state:
pumping the same widget again would still show the previous run's outcome. The
model, store and controller tests are plain tests, not widget tests, so real IO
completes without `tester.runAsync`; the same is true of the video pack tests,
which need ffmpeg, ffprobe and mtn on PATH, because the test runner gives them
an empty bundle directory. Real file IO inside a widget test has to go through
`tester.runAsync` — the test body runs in a fake-async zone, so awaiting a plain
`dart:io` call there hangs. A widget test also has to put the file on disk
before `pumpWidget`: `tester.pump()` does not rebuild a widget whose subtree is
unchanged, so a box built for a missing file would still show nothing. A widget
test that runs a scan has the same requirement in another form: the reader is
called on another isolate, and a fake-async zone cannot await one, so the scan
is run inside `tester.runAsync` there too (`test/photosets_test.dart`,
`test/image_folder_test.dart`). A test that looks at what a run shows while it
is going — the progress row, which is drawn only while a run runs — waits on
what the run reports, and the reader it is given is one that holds on the
second item so that the state between two reports is what the test sees rather
than what it races. A test that needs a run to be over waits for the end of
the run, not for the first thing the run draws: the only thing a run draws
while it goes is its progress row, so a wait satisfied by that leaves the run
going while the test asserts what the run does at its end, and such a test
passes by luck rather than because the run finished. The end is observable as
the point the widget is at when it is over — the progress row is no longer
drawn, or a button that only works after a run gains its action — and the wait
is on that, or on the state the test then asserts. The end of a run is one
synchronous block in the widget, so once it is observable, everything the run
did at its end is there too.

A run whose work is its own rather than a tool call is given a fake that holds
on the item it is asked for, so the state between two reports is what the test
sees rather than what it races: the scan does this with a reader that holds, and
the conversion with a converter that holds, which is what lets a test read the
row while a run is in flight (`test/photosets_test.dart`, `_SlowReader`,
`_SlowConverter`).

`test/test_waits.dart` is the one form of this the suite uses: a bounded wait
on the state a test names, with the words it would use for that state as the
failure it reports. A fixed delay is an assumption about the machine, so a
slow machine fails a test whose code is correct; a wait on the state says what
the test depends on, so a slow machine is only slower and a state that never
arrives is a real failure. The bound is under the 30 s per-test timeout
`dart_test.yaml` sets. A fixed period is still right where a test asserts that
something did not happen, because an absence has no moment to wait for, and
where two timestamps have to differ; a test that asserts a state waits for it
instead (`test/message_section_test.dart`, `test/release_editor_test.dart`). A
trigger shared by tests that each assert a different state cannot name one, so
it keeps a fixed period and says so where it is (`test/video_pack_test.dart`).

A test that taps inside a scroll view brings the target into view first, and
draws the frame after the scroll before the tap, because the position the tap
uses is the one the frame lays out: a tap that resolves to the viewport starts
nothing and shows up as a failed assertion rather than as the tap.

A condition that reads a file the app is writing answers with nothing for a
file that is not there or not complete yet, because a write can be read half
way through: the wait is satisfied only by a complete file, and the assertion
after it is the one that says what the write has to be. A file appearing is not
the end of the work either, because the code that asked for the write is not
done when the bytes are on disk: the end is what it does after the write
returns, and a test that asserts that asserts it after the wait on that.
Settling is not a form
of this: it stops when no frame is scheduled, which says nothing about real
work, and inside `runAsync` a settle keeps seeing frames that real work
schedules, so the wait there is the loop itself. `dart_test.yaml`
sets a 30s per-test timeout so a hang is reported instead
of blocking the run for the default ten minutes, and caps the runner at
`concurrency: 4` for agent and local non-heavy runs. CI overrides it with
`flutter test --concurrency=2`; agents run the heavy media tests with
`--concurrency=1`.
The CI config is the three files under `.github/workflows/`, the
two builds and the release (§9). The suite is run by the Linux workflow for
pull requests targeting `main` and pushes to `main`. Its CI-only setup installs
`ffmpeg`, `ffprobe` and the source-built `mtn`, so those test preconditions are
met in the test process.
The `heavy` tag keeps those cases out of ordinary local runs with
`flutter test --exclude-tags=heavy --concurrency=4`. Run
`flutter test test/heavy --concurrency=1` when changes
touch video metadata (`ffmpeg`, `ffprobe`, `media_info.dart`, or the editor's
video values), or screenshot/thumbnail generation (`ffmpeg`,
`image_generator.dart`, `image_dimensions.dart`, the Screenshots or video pack
features, or the editor's thumbnail path). CI's unfiltered
`flutter test --concurrency=2` still
runs both cases. Manual and reusable builds do not run the suite.
`analysis_options.yaml` includes `package:flutter_lints/flutter.yaml` and
excludes `build/`, `windows/`, `macos/`, `linux/` from analysis. The video
pack's test for the rows appearing while its scan runs is the same shape with
the probe in place of the reader, because that is what the scan waits on while
it goes.

---

## 10. Open work

From `lib/TODO.MD` (deduplicated) and the gaps in §2:

1. Open Release, remaining gaps: distinguish a missing or unreadable folder from a
   missing `release.json` (`lib/TODO.MD` — the popup reports
   `releaseManifestNotFound` for both today), and a busy/disabled state for the
   menu item while the picker and the load are in flight. A row of the recent
   list goes through the same flow, so both gaps reach it too: the recent table
   only tests that the file is there, so a row it shows always has one, and the
   gap reaches a recent row only as a file that cannot be parsed.
2. Editor, remaining gaps: validation (the subsite and site fields are the
   first), bbcode in description and additional info. A per-item form does not exist for either pack,
   so the values a scan writes for one item cannot be edited in the app. Fields for tracker and release
   type, and the release-notes editor, are still open.
3. Tracker icons: the dropdown, the tab strip and the editor draw them through
   `TrackerIcon`, but `trackerIconAssets` has only the PornoLab entry, so the
   other trackers in `Tracker` need assets. A tracker the app knows but has no
   asset for shows a placeholder.
4. Check that the required native tools are installed: implemented as the System
   Check tab (`Help` → `System Check`), which lists the tools the app calls —
   `ffprobe` (the editor probe), `ffmpeg` (the editor thumbnail and poster, the
   screenshots), `mtn` (the screenlist), `uptooda` (the Upload section) and
   `mkbrr` (the Torrent section) — and shows each one's version or the reason it
   could not be run. For uptooda and mkbrr "installed" means present in the app
   bundle, since neither is read from PATH; for ffmpeg, ffprobe and mtn it means
   the app's own copy when the bundle has one and the user's tool otherwise.
   What is left:
   - the resolver finds a tool under the name the platform expects, so the
     Windows binary is found as `uptooda-cli.exe`. Both committed binaries are
     the same version (1.4.8), so there is nothing to align before a release.
     The Windows one has been run with the flags the app uses, and its stream
     separation and exit codes match the Linux one, but that was checked on the
     previous build and has not been re-run on the current one; the encoding it
     writes in is still open (`ai/bundled_native_tools.md`). There is no macOS
     binary, so the Upload section cannot work on macOS.
   - mkbrr has a Linux and a Windows binary; macOS has none, so there the
     resolver reports the tool as not present and the Torrent section cannot
     work. The version the committed binaries were built from and the tool's
     license are not recorded in the repo (`ai/bundled_native_tools.md`).
   - the font the app ships is opened by path, and that is verified on Linux
     only; the Windows side has not been checked. The font is not on the System
     Check, because a font that cannot be opened is not a tool that is missing.
     The committed media directory is likewise not proven complete on its own:
     the three tools started on a Windows machine, but the loader falls back to
     PATH, so that machine's own copies may have supplied the DLLs
     (`ai/bundled_native_tools.md`). A run on a Windows CI runner with only that
     directory on PATH passed the tool tests, which is what proves the closure
     complete; nothing in the repo re-checks it, so a run on a Windows host is
     what would re-check it.
5. Paste an image from the clipboard. The text path is done: the poster box's
   paste-from-URL button reads the link with `Clipboard.getData(Clipboard.kTextPlain)`
   and the controller downloads it. Pasting the image itself is still open, because
   Flutter's `Clipboard` API is text-only — `ClipboardData` has no image, and the Linux
   embedder rejects non-text formats ("GTK clipboard API only supports text") — so it
   needs an external tool (`wl-paste` on Wayland, `xclip` on X11) — a new required
   native tool — plus a binary-stdout mode in `ToolRunner` (`stdoutEncoding: null`).
   The poster box is already focusable, so the paste can be scoped to it once that is
   agreed.

6. Description message: implemented (`ai/description_template.md`). What is left:
   - the hoster and URL type constants in `message_controller.dart` are a
     first-version hardcoding. They are per-tracker rules, so the right place
     for them is the tracker config (`lib/service/tracker/`), which exists now
     for the torrent rules but has no message rule in it; the style file is
     appearance only and is not that place.
   - the block titles are written in code, as the block is, so they are the second part of the
     message that is not data. A second tracker needs its own strings.
   - the per-item description and poster lines the second shape of the block could show are not
     written yet: they are what a per-video `stash_url` import would fill (`lib/TODO.MD`).
   - grouping the block per item is decided for the video pack only, because it is the type the
     post names item by item. The other types keep the flat block, and the rule for them is still
     open (`ai/release_structure.md` §5).
   - validation of templates and style files (`lib/TODO.MD`): a style that does not define a
     slot the template uses renders as plain content, and a tag outside the tracker's dialect
     is emitted as it is rather than reported.
   - user styles. They need a writable location, which is the app's first app-level state, so
     it changes the persistence story in §7. A style defines every slot it uses; there is no
     inheritance.
   - the form validation that decides which fields are required. Until it exists, an empty
     required field produces a label with nothing after it in the generated text.

7. Settings: the General section is implemented. The Integration section has the StashDB and
   Postimages API key fields and the two PornoLab credentials on one row with the login
   button, with the credential store behind all four; the values are read, by the Stash
   section, by the Upload section, and by the Upload draft section, and the cookie a login
   gives is the value the settings feature writes. What is left:
    - the languages are the two the app has translations for, listed in `AppLanguage`. A third
      language needs an entry there plus an arb file.

8. Upload draft: implemented (`ai/uploading_draft.md`, `ai/pornolab_login.md`). What is left:
    - the login's shapes are held in the tests rather than observed on the site: whether the
      form body is read as Windows-1251, whether a redirect is the only shape an accepted login
      has, and whether the login page is the only shape a refused one has
      (`ai/pornolab_login.md` §4, §6).
    - only `error_code` 1 is known, so every other code is one result and its text goes
      to the log rather than to the user. The codes the site actually answers with would
      let a run say which one it got.
    - a stale cookie and a rejected token are the same answer, so the words for that case
      cover both; telling them apart needs a request that says which.
    - a run cannot be stopped and a draft cannot be deleted. Both are the site's rules
      rather than gaps in the code.
    - the section is gated on `Tracker.pornolab`, which is always true while `Tracker` has
      one value. It is kept because it is the rule the spec states and the first place a
      second tracker would be decided by.

9. Window size: implemented, both halves (`ai/doc.md` §7). What is left:
   - position is not recorded, because a size is what the user chose by
     dragging and the app has one window. Recording it needs a rule for which
     monitor the window was on, which nothing in the record says.
   - the record is applied by the Linux and Windows runners before they create
     the window; the macOS runner does not read it, so on macOS nothing applies
     the recorded size or state (`lib/TODO.MD`). Doing it there is the same
     reading as the other two in Swift, with `path_provider`'s macOS directory
     rule reproduced, which is what §7 keeps as one rule with three
     implementations.
   - a maximize the record asks for is a request, not a fact: GTK says not to
     assume the window ends up maximized and not every window manager honours
     one, so a run can open at a size the record does not state. Nothing is
     recorded for that, because the app records what the window is rather than
     what it asked for.
    - the units the record's numbers are in are not the same on the two
      platforms, because the app writes what the plugin reports: on Windows
      the plugin divides `GetWindowRect` by `devicePixelRatio`, so a run on a
      HiDPI display writes logical pixels the Windows runner reads as physical
      ones. Not observed on either platform. A size the app asks the window
      for round-trips within a run, so only the file is affected; saying what
      happens needs a run on a HiDPI display on each platform.
    - the size the app asks the window for at the un-maximize is a request on
      Linux, where GTK keeps no normal size and the window manager chooses the
      one the window gets; on Windows the window returns to the recorded size
      by itself. What a desktop does has not been observed.

10. Tracker config: the rules are stored, read, and used by the generation
    call (`ai/torrents.md` §The rules a tracker has): the piece length is the
    shape the tool can be asked for, a rejected configuration gates the run and
    each case has its words, and the read happens once per application run.
    What is left is the file size rule: the piece length a run uses is not
    chosen to keep the file the run writes under the maximum, which is a
    minimum that depends on the size of one release rather than on the
    tracker. A release big enough to need a piece above the first maximum
    cannot meet both rules, and that is what a run has to say rather than
    attempt.

10. Runs: the state and the panel are implemented (`ai/progress_runs.md`). What is
    left is what a run reports after it ends while its tab is closed — the
    message, the lines a table draws, the count handed to the write path — which
    is shown by the widget that asked for the run and is not built while another
    tab is selected (`lib/TODO.MD`). The generation runs report nothing, so they
    are not shown at all; giving them a report of what they write is the other
    item there. The rows the sections draw for their own runs are left as they
    are for now; whether they should become the panel's rows is a decision the
    user has not made.

---

## 11. Working rules for agents

- Keep the §4 invariants. If a change needs a second global listenable, stop
  and reconsider the design; if it needs to break rule 3, say so first.
- `app.dart` stays a composition point: new UI goes into the feature that owns
  it, not into `app.dart`. A new feature is its own files under
  `lib/feature/<feature>/` plus one entry in `lib/app/app_providers.dart`.
- Controllers take required constructor parameters. No optional default that
  builds its own dependency.
- Widgets resolve dependencies from the provider scope; nothing reads a static.
- Every new user-visible string goes into `app_en.arb` + `app_ru.arb` and is
  regenerated, never hardcoded — except a proper noun or a number, which is not
  translated and lives as a const (see `app/app_info.dart`).
- New widget → new co-located controller. If it is a `ChangeNotifier`, that is a
  deviation from rule 3 and needs the user's agreement.
- Do not hand-edit generated l10n files.
- A popup is capped at `popupMaxWidth` in `lib/feature/section_layout.dart`. Do
  not make a popup wider than it unless the user asks; a question popup that
  shows one short line needs no cap, and a popup with a form keeps its own
  narrower one.
- A widget test that waits for real work uses `test/test_waits.dart`, the
  bounded wait on the state the test is asserting about, never a fixed delay: a
  delay is a guess about the machine, so a slow machine fails a correct test. A
  test that needs a run to be over waits for the end of the run, which is the
  point the widget is at when it is over. A fixed period stays only where the
  file says it does: an assertion that something did not happen, and two
  timestamps that have to differ. A condition that reads a file answers with
  nothing for a file that is not complete yet, and the end of a write is what
  the code that asked for it does after it returns, not the file appearing. A
  tap in a scroll view is made after the frame the scroll needs.
- A precondition a test cannot assume is stated as a probe, so a machine that
  cannot meet it reports the test as not applicable rather than as a failure — as
  the permission-bit tests do, because a process that is not subject to the
  permission bits reads a mode-000 file.
- A new native tool wrapper is added to `SystemCheckController.calls()`, because
  that is the one list of the tools the app calls: a tool the app calls that is
  not in it is a page that does not report it. The page needs no change, because
  it draws one row per entry, but the controller gains the wrapper as a
  constructor parameter, which means a provider entry in `app_providers.dart`,
  and the fakes in the other test files that implement the interface gain
  `version()`. A check that is not a call to a tool is not added to that list,
  because the list is what the page draws rows from and its header column names
  a tool: such a check is its own method with its own result type and its own
  section.
- Do not commit `.widget_preview/` (it is gitignored).
- `name` in a loaded `Release` comes from the directory basename; do not rely on
  a stored `name` field.
- Format with `dart format` (`lib` and `test`) before reporting work as done; the
  house style is what the formatter produces, so a change that leaves the tree
  unformatted is incomplete. Comments are wrapped to the same 80 columns by hand,
  because the formatter does not reflow them; a paragraph that already fits is
  left as it is. `python3 tools/wrap_comments.py` is the check for that: it
  reports the paragraphs with a line over the width, and it rewrites them only
  when it is given `--fix`, so the shapes the tree already has are not changed
  by it.
- Run `flutter analyze` before reporting work as done; the tree is expected to
  stay issue-free.
