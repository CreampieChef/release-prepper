/// The runs the app can be asked for that report progress, named by what they
/// do. This is the key the shared state holds a run under and the name the
/// panel resolves its words from, so nothing here is text a widget shows
/// (rule 13): the words are resolved by the widget that draws them.
enum RunKind {
  photosetScan,
  photosetPick,
  photosetConvert,
  imageCopy,
  videoScan,
  upload,
  torrent,
}
