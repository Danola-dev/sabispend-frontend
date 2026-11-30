import 'package:flutter/widgets.dart';

/// Size classes used across the app (Material 3 window size classes).
///   compact   < 600   phones, a folded foldable's cover screen
///   medium    600-839 an unfolded foldable, small tablets
///   expanded  >= 840  tablets, iPads
enum ScreenSize { compact, medium, expanded }

class Responsive {
  static const double mediumBreakpoint = 600;
  static const double expandedBreakpoint = 840;

  /// The widest the app's content is ever allowed to be. Wider screens get the same comfortable
  /// reading width, centred, instead of a phone layout stretched across a tablet.
  static const double maxContentWidth = 640;

  static ScreenSize sizeFor(double width) {
    if (width < mediumBreakpoint) return ScreenSize.compact;
    if (width < expandedBreakpoint) return ScreenSize.medium;
    return ScreenSize.expanded;
  }

  static ScreenSize of(BuildContext context) =>
      sizeFor(MediaQuery.sizeOf(context).width);
}

extension ResponsiveContext on BuildContext {
  ScreenSize get screenSize => Responsive.of(this);
  bool get isCompact => screenSize == ScreenSize.compact;
  bool get isMediumOrLarger => screenSize != ScreenSize.compact;
  bool get isExpanded => screenSize == ScreenSize.expanded;
}
