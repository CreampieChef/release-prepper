import 'package:flutter/material.dart';

/// The maximum width for a section that is not placed in the page's columns.
/// Sections with columns keep the width their parent gives them.
const sectionMaxWidth = 1000.0;

/// Caps [child] at [sectionMaxWidth], aligned to the left. The parent can give
/// the child more width; the unused width stays outside the cap.
Widget capSectionWidth(Widget child) => Align(
  alignment: Alignment.topLeft,
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: sectionMaxWidth),
    child: child,
  ),
);
