/// How a run ended, from what the app knows about it. `running` is the state a
/// run is in while it goes; the other two are recorded at its end by the widget
/// that asked for the run, from the answer it got — a run is `failed` when any
/// item of it failed, which is what its result reports item by item.
///
/// Nothing here is text a widget shows (rule 13): the words for a finished run
/// are resolved by the panel from its keys, and the colour of a block's accent
/// line is chosen from the outcome, being the theme's accent while a run goes,
/// green when it completed and red when it failed.
enum RunResult { running, completed, failed }
