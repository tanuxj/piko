import 'package:material_ui/material_ui.dart';

// Design tokens. Neutral charcoal surfaces; the lime accent is reserved for
// primary actions, selection and active controls.
const pikoLime = Color(0xFFFFC83D); // warm amber accent (selection, primary)
const pikoAccent = pikoLime;
const pikoAccentTint = Color(0xFF2A2312);
const pikoCanvas = Color(0xFF050506);
const pikoBackground = Color(0xFF0B0B0D);
const pikoSecondary = Color(0xFF111113);
const pikoPanel = Color(0xFF151517);
const pikoElevated = Color(0xFF262629);
const pikoSurface = Color(0xFF1D1D20);
const pikoText = Color(0xFFF4F5F7);
const pikoMuted = Color(0xFFA1A5AE);
const pikoFaint = Color(0xFF737780);
const pikoDisabled = Color(0xFF50545D);
const pikoBorder = Color(0xFF232327);
const pikoDanger = Color(0xFFF26D73);
const pikoTextTrack = Color(0xFF71628F);
const pikoOverlayTrack = Color(0xFF4B718B);
const pikoMusicTrack = Color(0xFF3B7776);
const pikoVoiceTrack = Color(0xFF59688F);

/// Instrument-style caption: small, upper-case, letter-spaced (labels, units).
const pikoCaption = TextStyle(
  fontSize: 10.5,
  fontWeight: FontWeight.w500,
  letterSpacing: .9,
  color: pikoMuted,
);

/// 4-point spacing scale.
const sp4 = 4.0,
    sp8 = 8.0,
    sp12 = 12.0,
    sp16 = 16.0,
    sp20 = 20.0,
    sp24 = 24.0,
    sp32 = 32.0;

/// Shared dimensions and interaction colors, also available to future themes.
@immutable
class PikoTokens extends ThemeExtension<PikoTokens> {
  const PikoTokens({
    this.canvas = pikoCanvas,
    this.selected = pikoAccentTint,
    this.pressed = const Color(0xFFE8B230),
    this.controlRadius = 14,
    this.panelRadius = 24,
  });
  final Color canvas, selected, pressed;
  final double controlRadius, panelRadius;
  @override
  PikoTokens copyWith({
    Color? canvas,
    Color? selected,
    Color? pressed,
    double? controlRadius,
    double? panelRadius,
  }) => PikoTokens(
    canvas: canvas ?? this.canvas,
    selected: selected ?? this.selected,
    pressed: pressed ?? this.pressed,
    controlRadius: controlRadius ?? this.controlRadius,
    panelRadius: panelRadius ?? this.panelRadius,
  );
  @override
  PikoTokens lerp(PikoTokens? other, double t) => other == null
      ? this
      : PikoTokens(
          canvas: Color.lerp(canvas, other.canvas, t)!,
          selected: Color.lerp(selected, other.selected, t)!,
          pressed: Color.lerp(pressed, other.pressed, t)!,
          controlRadius:
              controlRadius + (other.controlRadius - controlRadius) * t,
          panelRadius: panelRadius + (other.panelRadius - panelRadius) * t,
        );
}

/// Motion durations; zero when the user asked the OS to reduce motion.
Duration pikoMs(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: ms);

ThemeData pikoTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: pikoLime,
        brightness: Brightness.dark,
      ).copyWith(
        primary: pikoLime,
        onPrimary: pikoBackground,
        secondary: pikoText,
        onSurface: pikoText,
        onSurfaceVariant: pikoMuted,
        surfaceTint: Colors.transparent,
        surface: pikoPanel,
        outline: pikoBorder,
        error: pikoDanger,
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: pikoBackground,
    extensions: const [PikoTokens()],
    fontFamily: 'sans-serif',
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w600,
        letterSpacing: -.8,
      ),
      headlineSmall: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        letterSpacing: -.5,
      ),
      titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
      titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      titleSmall: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      bodyMedium: TextStyle(fontSize: 13, height: 1.4),
      bodySmall: TextStyle(fontSize: 12, height: 1.4, color: pikoMuted),
      labelLarge: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      labelSmall: TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: pikoBackground,
      centerTitle: false,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    iconTheme: const IconThemeData(size: 22, color: pikoText),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: pikoText,
        minimumSize: const Size(48, 48),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        disabledForegroundColor: pikoDisabled,
      ),
    ),
    sliderTheme: const SliderThemeData(
      trackHeight: 2,
      thumbShape: RoundSliderThumbShape(enabledThumbRadius: 5),
      overlayShape: RoundSliderOverlayShape(overlayRadius: 22),
      activeTrackColor: pikoLime,
      inactiveTrackColor: pikoSurface,
      thumbColor: pikoText,
      showValueIndicator: ShowValueIndicator.onDrag,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: pikoPanel,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: pikoFaint,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: pikoElevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    dividerColor: pikoBorder,
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: pikoSecondary,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: pikoBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: pikoBorder),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      ),
    ),
  );
}

class PikoMark extends StatelessWidget {
  const PikoMark({super.key, this.size = 34});
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: pikoLime,
      borderRadius: BorderRadius.circular(size * .3),
    ),
    child: Icon(
      Icons.play_arrow_rounded,
      color: pikoBackground,
      size: size * .8,
    ),
  );
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}
