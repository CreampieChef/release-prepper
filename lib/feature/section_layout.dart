import 'package:flutter/material.dart';

/// The two shared caps `ai/doc.md` §2 states. Both are maximums: a widget takes
/// the width the place it is in gives when that is narrower.

/// The maximum width for a section that is not placed in the page's columns.
/// Sections with columns keep the width their parent gives them.
const sectionMaxWidth = 1000.0;

/// The width a popup is capped at, the rule `ai/doc.md` §2 states. A dialog
/// given no constraints of its own is limited only by the screen, so text
/// longer than this is shown as lines rather than as a popup as wide as the
/// window. A popup is capped at this width rather than made wider, and it is
/// made wider only when the user asks for it. The question popups that show one
/// short line are not capped at all, and a popup that shows a form is capped
/// narrower than this.
const popupMaxWidth = 1000.0;

/// Caps [child] at [sectionMaxWidth], aligned to the left. The parent can give
/// the child more width; the unused width stays outside the cap.
Widget capSectionWidth(Widget child) => Align(
  alignment: Alignment.topLeft,
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: sectionMaxWidth),
    child: child,
  ),
);
