import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'app_theme.dart';

/// Unified physical spring prescriptions driving ReadVibe's tactile motion.
///
/// Tuning follows real underdamped / critically-damped mechanics: instant
/// initial velocity response with an organic, non-wobbly settle.
class AppSpring {
  AppSpring._();

  /// Crisp micro-snaps (checkmarks, icon pops, press rebounds).
  static const snappy = SpringDescription(
    mass: 1.0,
    stiffness: 520.0,
    damping: 31.0,
  );

  /// Subtle buoyant settle (popover menus, floating capsules, selection badges,
  /// copy morphs, dialog arrivals).
  static const bouncy = SpringDescription(
    mass: 1.0,
    stiffness: 420.0,
    damping: 24.0,
  );

  /// Smooth, critically-balanced glide (segmented pills, switches, rolling
  /// digits, live scrubber callouts).
  static const fluid = SpringDescription(
    mass: 1.0,
    stiffness: 360.0,
    damping: 29.0,
  );

  /// Calm structural transitions (layout reveals, card settles).
  static const gentle = SpringDescription(
    mass: 1.0,
    stiffness: 290.0,
    damping: 28.0,
  );
}

/// A [Curve] evaluated from a real [SpringSimulation] so implicit Flutter
/// widgets ([AnimatedContainer], [AnimatedSlide], [AnimatedSize], etc.) gain
/// authentic spring physics without managing custom controllers.
class AppSpringCurve extends Curve {
  AppSpringCurve({
    SpringDescription spring = AppSpring.fluid,
    double velocity = 0.0,
  }) : _simulation = SpringSimulation(spring, 0.0, 1.0, velocity);

  final SpringSimulation _simulation;

  static final snappy = AppSpringCurve(spring: AppSpring.snappy);
  static final bouncy = AppSpringCurve(spring: AppSpring.bouncy);
  static final fluid = AppSpringCurve(spring: AppSpring.fluid);
  static final gentle = AppSpringCurve(spring: AppSpring.gentle);

  @override
  double transformInternal(double t) {
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return 1.0;
    // Map normalized [0, 1] into ~0.62s of simulated spring time so the tail
    // smoothly approaches 1.0 and blends cleanly to exact 1.0 at the endpoint.
    final raw = _simulation.x(t * 0.62);
    if (t > 0.88) {
      final blend = (t - 0.88) / 0.12;
      return raw + (1.0 - raw) * blend;
    }
    return raw;
  }
}

/// Shared motion tokens: durations and curves used across every hand-rolled
/// animation in the app. Mirrors the token style of AppSpacing/AppRadius —
/// there is no third-party animation dependency, everything here is driven
/// by Flutter's built-in animation APIs.
class AppMotion {
  /// Tactile press-down micro-feedback duration.
  static const pressDown = Duration(milliseconds: 85);

  /// Soft spring-like release duration for pressable controls.
  static const pressUp = Duration(milliseconds: 220);

  /// Minimum time a quick tap holds its compression before springing back so
  /// light taps still deliver a clear, unmistakable tactile bounce.
  static const pressImpulseHold = Duration(milliseconds: 55);

  /// Micro press feedback (see [PressableScale]).
  static const quick = Duration(milliseconds: 96);

  /// Small UI entrances such as overlay bars.
  static const fast = Duration(milliseconds: 180);

  /// General UI colour/shape changes.
  static const normal = Duration(milliseconds: 240);

  /// Segmented controls and small setting chips. Long enough to read as
  /// deliberate, short enough to keep repeated setting changes responsive.
  static const control = Duration(milliseconds: 280);

  /// Content height / tab transition morph inside floating sheets.
  static const tabSwitch = Duration(milliseconds: 300);

  /// Reader top/bottom chrome.
  static const menu = Duration(milliseconds: 280);

  /// Bottom sheets.
  static const sheet = Duration(milliseconds: 380);
  static const sheetClose = Duration(milliseconds: 250);

  /// Reader settings are intentionally only a little quicker than other
  /// sheets, keeping the motion readable while making repeated tuning feel
  /// more immediate.
  static const settingsSheet = Duration(milliseconds: 330);
  static const settingsSheetClose = Duration(milliseconds: 220);

  /// Side drawer. Closing is quicker than opening: by then the reader has
  /// finished with it, and a flick to close should land at once.
  static const drawer = Duration(milliseconds: 330);
  static const drawerClose = Duration(milliseconds: 240);

  /// Shelf cards use a slightly elastic, position-aware settle while other
  /// cards make room for the item being reordered.
  static const shelfReorder = Duration(milliseconds: 310);
  static const shelfLift = Duration(milliseconds: 150);

  /// Delay applying expensive reader relayout after a settings tap so the
  /// control's own selection animation gets a clean first few frames.
  static const settingApplyDelay = Duration(milliseconds: 120);

  /// Finger-up page settle. Dragging is still fully finger-tracked; this only
  /// affects the release-to-settle portion.
  static const pageTurn = Duration(milliseconds: 300);

  /// Book opening route transition.
  ///
  /// The motion now has enough runway to read as a deliberate transition:
  /// original cover snapshot enlarges → one page opens → reader content takes
  /// over. This is intentionally slower than a generic app route push because
  /// the book is the emotional centre of the reader.
  static const bookOpen = Duration(milliseconds: 680);

  /// Book closing route transition. Popping plays the opening timeline
  /// backwards, a fifth quicker: someone closing a book is usually on their
  /// way back to the shelf.
  static const bookClose = Duration(milliseconds: 540);

  /// Low-frequency route/dialog transition.
  static const slow = Duration(milliseconds: 360);

  static const standard = Cubic(0.2, 0.0, 0.0, 1.0);
  static const gentle = Curves.easeInOutCubic;
  static const controlCurve = Cubic(0.16, 1.0, 0.3, 1.0);
  static const shelfReorderCurve = Cubic(0.18, 0.88, 0.22, 1.0);

  /// Sheets and drawers attached to a screen edge: the iOS sheet curve. It
  /// is very steep at the start, so the panel answers the tap at once, and
  /// lands as gently as a spring.
  static const sheetCurve = Cubic(0.32, 0.72, 0.0, 1.0);

  /// The curve to give a route or controller that plays [curve] backwards
  /// to close. A reversed animation runs its curve from the end, which turns
  /// an ease-out entrance into an exit that starts slowly. The flipped curve
  /// makes the exit start fast and settle, like the entrance did.
  static Curve exitOf(Curve curve) => curve.flipped;

  /// A soft material-like pickup curve: quick response at the beginning,
  /// then a calm settle before the heavier page expansion.
  static const bookPickupCurve = Cubic(0.18, 0.82, 0.18, 1.0);

  /// Cover rotation is allowed to accelerate early, then decelerate near the
  /// hinge so it does not read as a flat card sliding away.
  static const bookCoverCurve = Cubic(0.16, 0.0, 0.05, 1.0);

  /// Reserved for low-frequency emphasis moments (e.g. a delete
  /// confirmation dialog). The slight overshoot reads as "pay attention
  /// here" — do not use it on anything that repeats often, it gets
  /// tiring fast.
  static const emphasized = Curves.easeOutBack;
}

/// Book-like page transition used for pushing the reader screen.
///
/// The implementation follows the same mental model as HarmonyOS' official
/// animation guidance around page transitions and shared-element/"one shot"
/// continuity: the tapped object remains visually identifiable, changes
/// position and size continuously, then hands off to the destination page.
///
/// The old route was a generic fade/scale. This one stages the interaction as
/// a single-page opening transition:
///
/// 1. the original shelf cover snapshot is enlarged;
/// 2. that single page rotates around its left edge, opening from right to
///    left;
/// 3. the reader surface takes over only after the page is open.
///
/// Popping the route runs the same timeline backwards, so closing feels like
/// folding that page shut and returning it to the shelf.
///
/// The route is opaque. Flutter lets the shelf show through only while the
/// page is opening or closing; once it rests open the shelf leaves the frame
/// and its tickers pause, and the transition paints nothing of its own.
PageRouteBuilder<T> buildFadeScaleRoute<T>(
  WidgetBuilder builder, {
  RouteSettings? settings,
  Rect? sourceRect,
  ui.Image? coverImage,
  ValueListenable<ReaderThemeColors>? transitionColors,
}) {
  return PageRouteBuilder<T>(
    settings: settings,
    transitionDuration: AppMotion.bookOpen,
    reverseTransitionDuration: AppMotion.bookClose,
    pageBuilder: (context, animation, secondaryAnimation) => builder(context),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      return _BookRouteTransition(
        animation: animation,
        sourceRect: sourceRect,
        coverImage: coverImage,
        transitionColors: transitionColors,
        child: child,
      );
    },
  );
}

class _BookRouteTransition extends StatelessWidget {
  final Animation<double> animation;
  final Rect? sourceRect;
  final ui.Image? coverImage;
  final ValueListenable<ReaderThemeColors>? transitionColors;
  final Widget child;

  const _BookRouteTransition({
    required this.animation,
    required this.sourceRect,
    required this.coverImage,
    required this.transitionColors,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final routeChild = RepaintBoundary(child: child);

    final repaint = transitionColors == null
        ? animation
        : Listenable.merge([animation, transitionColors]);

    return AnimatedBuilder(
      animation: repaint,
      child: routeChild,
      builder: (context, child) {
        final screenSize = MediaQuery.sizeOf(context);
        if (screenSize.width <= 0 || screenSize.height <= 0) {
          return child ?? const SizedBox.shrink();
        }

        final progress = _clamp01(animation.value);
        // Fully open, the reader covers the screen by itself. Every layer of
        // the transition stays in place with nothing to paint, so the reader
        // below is never reparented.
        final atRest = progress >= 1.0;
        final fullRect = Offset.zero & screenSize;
        final startRect = _resolveStartRect(sourceRect, fullRect);
        final routeColors = transitionColors?.value;
        final systemIsDark = Theme.of(context).brightness == Brightness.dark;
        final backgroundColor =
            routeColors?.background ??
            (systemIsDark ? const Color(0xFF1A1816) : AppTheme.background);
        final pageColor = routeColors?.headerBg ?? backgroundColor;
        final borderColor =
            routeColors?.border ??
            (systemIsDark ? const Color(0xFF3A3530) : AppTheme.border);
        final isDark = backgroundColor.computeLuminance() < 0.35;

        final pickupProgress = _interval(
          progress,
          0.0,
          0.22,
          AppMotion.bookPickupCurve,
        );
        final travelProgress = _interval(
          progress,
          0.02,
          0.48,
          AppMotion.standard,
        );
        final coverOpenProgress = _interval(
          progress,
          0.38,
          0.96,
          AppMotion.bookCoverCurve,
        );
        final contentProgress = _interval(
          progress,
          0.46,
          0.92,
          AppMotion.standard,
        );
        final radiusProgress = _interval(
          progress,
          0.34,
          1.0,
          AppMotion.standard,
        );

        final liftedRect = _scaleRect(
          startRect,
          _lerpDouble(1.0, 1.08, pickupProgress),
        ).translate(0, _lerpDouble(0, -8, pickupProgress));
        final rect = Rect.lerp(liftedRect, fullRect, travelProgress)!;
        final radius = _lerpDouble(16, 0, radiusProgress);
        final dimOpacity =
            0.16 * _interval(progress, 0.0, 0.58, AppMotion.gentle);
        final liftShadow = math.sin(progress * math.pi).abs();
        final shadowOpacity = 0.08 + 0.24 * liftShadow * (1 - radiusProgress);

        return AbsorbPointer(
          absorbing: progress < 0.995,
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.hardEdge,
            children: [
              IgnorePointer(
                child: atRest
                    ? const SizedBox.expand()
                    : ColoredBox(
                        color: Colors.black.withValues(alpha: dimOpacity),
                      ),
              ),
              Positioned.fromRect(
                rect: rect,
                child: RepaintBoundary(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(radius),
                      boxShadow: atRest
                          ? const <BoxShadow>[]
                          : [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: shadowOpacity,
                                ),
                                blurRadius: _lerpDouble(18, 44, liftShadow),
                                spreadRadius: _lerpDouble(0, 2, liftShadow),
                                offset: Offset(
                                  0,
                                  _lerpDouble(8, 22, liftShadow),
                                ),
                              ),
                            ],
                    ),
                    child: _BookRouteFrame(
                      screenSize: screenSize,
                      atRest: atRest,
                      radius: radius,
                      contentProgress: contentProgress,
                      coverOpenProgress: coverOpenProgress,
                      coverImage: coverImage,
                      backgroundColor: backgroundColor,
                      pageColor: pageColor,
                      borderColor: borderColor,
                      isDark: isDark,
                      child: child ?? const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BookRouteFrame extends StatelessWidget {
  final Size screenSize;
  final bool atRest;
  final double radius;
  final double contentProgress;
  final double coverOpenProgress;
  final ui.Image? coverImage;
  final Color backgroundColor;
  final Color pageColor;
  final Color borderColor;
  final bool isDark;
  final Widget child;

  const _BookRouteFrame({
    required this.screenSize,
    required this.atRest,
    required this.radius,
    required this.contentProgress,
    required this.coverOpenProgress,
    required this.coverImage,
    required this.backgroundColor,
    required this.pageColor,
    required this.borderColor,
    required this.isDark,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final contentOpacity = _lerpDouble(0.0, 1.0, contentProgress);
    final pageOpacity =
        1.0 - _interval(coverOpenProgress, 0.86, 1.0, Curves.easeOutCubic);

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: radius > 0 ? Clip.antiAlias : Clip.none,
      // ColoredBox draws even a transparent colour, a decoration without one
      // draws nothing.
      child: DecoratedBox(
        decoration: BoxDecoration(color: atRest ? null : backgroundColor),
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.hardEdge,
          children: [
            Opacity(
              opacity: contentOpacity,
              child: FittedBox(
                fit: BoxFit.fill,
                child: SizedBox(
                  width: screenSize.width,
                  height: screenSize.height,
                  child: child,
                ),
              ),
            ),
            if (pageOpacity > 0.001)
              Opacity(
                opacity: pageOpacity,
                child: _OpeningPage(
                  coverImage: coverImage,
                  openProgress: coverOpenProgress,
                  fallbackColor: pageColor,
                  borderColor: borderColor,
                  isDark: isDark,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _OpeningPage extends StatelessWidget {
  final ui.Image? coverImage;
  final double openProgress;
  final Color fallbackColor;
  final Color borderColor;
  final bool isDark;

  const _OpeningPage({
    required this.coverImage,
    required this.openProgress,
    required this.fallbackColor,
    required this.borderColor,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final angle = -math.pi / 2 * openProgress;
    final foldShadow = math.sin(openProgress * math.pi).abs();
    return Stack(
      fit: StackFit.expand,
      children: [
        Transform(
          alignment: Alignment.centerLeft,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateY(angle),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: fallbackColor,
              border: Border.all(color: borderColor, width: 0.7),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (coverImage != null)
                  RawImage(image: coverImage, fit: BoxFit.fill)
                else
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: isDark
                            ? const [Color(0xFF2C2723), Color(0xFF211D1A)]
                            : const [Color(0xFFFBF5EC), Color(0xFFEDE2D3)],
                      ),
                    ),
                  ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        Colors.black.withValues(
                          alpha: (isDark ? 0.22 : 0.12) * foldShadow,
                        ),
                        Colors.transparent,
                        Colors.white.withValues(
                          alpha: (isDark ? 0.04 : 0.10) * (1 - openProgress),
                        ),
                      ],
                      stops: const [0.0, 0.42, 1.0],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (foldShadow > 0.001)
          Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: 0.11,
              heightFactor: 1,
              alignment: Alignment.centerLeft,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Colors.black.withValues(
                        alpha: (isDark ? 0.30 : 0.18) * foldShadow,
                      ),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

Rect _resolveStartRect(Rect? sourceRect, Rect fullRect) {
  final fallback = Rect.fromCenter(
    center: fullRect.center,
    width: fullRect.width * 0.42,
    height: fullRect.height * 0.42,
  );

  if (sourceRect == null ||
      sourceRect.isEmpty ||
      !sourceRect.left.isFinite ||
      !sourceRect.top.isFinite ||
      !sourceRect.width.isFinite ||
      !sourceRect.height.isFinite) {
    return fallback;
  }

  final minWidth = math.min(96.0, fullRect.width * 0.36);
  final minHeight = math.min(136.0, fullRect.height * 0.36);
  final maxWidth = fullRect.width * 0.92;
  final maxHeight = fullRect.height * 0.92;
  final width = sourceRect.width.clamp(minWidth, maxWidth).toDouble();
  final height = sourceRect.height.clamp(minHeight, maxHeight).toDouble();
  final center = Offset(
    sourceRect.center.dx.clamp(0.0, fullRect.width).toDouble(),
    sourceRect.center.dy.clamp(0.0, fullRect.height).toDouble(),
  );

  return Rect.fromCenter(center: center, width: width, height: height);
}

Rect _scaleRect(Rect rect, double scale) {
  return Rect.fromCenter(
    center: rect.center,
    width: rect.width * scale,
    height: rect.height * scale,
  );
}

double _interval(double value, double begin, double end, Curve curve) {
  if (value <= begin) return 0;
  if (value >= end) return 1;
  final t = (value - begin) / (end - begin);
  return _clamp01(curve.transform(_clamp01(t)));
}

double _clamp01(double value) => value.clamp(0.0, 1.0).toDouble();

double _lerpDouble(double begin, double end, double t) {
  return begin + (end - begin) * _clamp01(t);
}
