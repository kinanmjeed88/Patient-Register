import 'package:material_ui/material_ui.dart';

/// Adaptive layout helpers (2026-12-20 Windows/desktop polish).
///
/// The same code runs on Android phones and Windows desktop: every screen
/// body is centered and capped to a readable width instead of stretching
/// phone layouts across a 1280+ desktop window.

/// Phone-ish width below which the compact (bottom-bar) layout applies.
/// Matches the ClinicShell breakpoint (spec section 8).
const double kCompactWidth = 840;

/// Max content width for list screens.
const double kListMaxWidth = 960;

/// Max content width for detail screens.
const double kDetailMaxWidth = 720;

/// Max content width for the dashboard and wide tab pages.
const double kWideMaxWidth = 1120;

/// True on desktop / wide windows: navigation rail instead of bottom bar.
bool isWideLayout(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= kCompactWidth;

/// Stats-grid column count for the current width: 4 on desktop, 3 on
/// small laptops/tablets, 2 on phones.
int statsColumns(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  if (width >= 1100) return 4;
  if (width >= 700) return 3;
  return 2;
}

/// Centers [child] and caps its width at [maxWidth] so wide windows keep
/// a deliberate, organized layout.
class CenteredContent extends StatelessWidget {
  const CenteredContent({
    super.key,
    required this.child,
    this.maxWidth = kListMaxWidth,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
