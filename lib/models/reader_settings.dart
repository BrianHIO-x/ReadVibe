// Reader display settings model.

import 'package:flutter/material.dart';

enum ReaderThemeMode { system, light, warm, sage, dark, midnight, black }

enum ReaderPageMargin { compact, medium, wide }

enum ReaderFontWeight { light, regular, bold }

enum ReaderParagraphSpacing { none, blankLine }

enum ReaderReadingMode { chapter, simulation, continuous }

enum SimulationPageTurnEffect { simulation, smooth }

enum OneHandedTapMode { standard, nextEverywhere, leftHanded }

enum ReadingComfortPreset { balanced, longRead, compact, largePrint }

enum ReaderTextAlignment { justify, left }

enum ReaderOrientationMode { auto, portrait, landscape }

extension ReaderTextAlignmentInfo on ReaderTextAlignment {
  String get label => switch (this) {
    ReaderTextAlignment.justify => '两端对齐',
    ReaderTextAlignment.left => '左对齐',
  };

  TextAlign get textAlign => switch (this) {
    ReaderTextAlignment.justify => TextAlign.justify,
    ReaderTextAlignment.left => TextAlign.left,
  };
}

extension ReaderOrientationModeInfo on ReaderOrientationMode {
  String get label => switch (this) {
    ReaderOrientationMode.auto => '跟随系统',
    ReaderOrientationMode.portrait => '锁定竖屏',
    ReaderOrientationMode.landscape => '锁定横屏',
  };

  String get wireName => switch (this) {
    ReaderOrientationMode.auto => 'auto',
    ReaderOrientationMode.portrait => 'portrait',
    ReaderOrientationMode.landscape => 'landscape',
  };
}

extension OneHandedTapModeInfo on OneHandedTapMode {
  String get label => switch (this) {
    OneHandedTapMode.standard => '标准翻页',
    OneHandedTapMode.nextEverywhere => '单手顺手',
    OneHandedTapMode.leftHanded => '左手优化',
  };

  String get shortLabel => switch (this) {
    OneHandedTapMode.standard => '标准',
    OneHandedTapMode.nextEverywhere => '单手顺手',
    OneHandedTapMode.leftHanded => '左手优化',
  };

  String get description => switch (this) {
    OneHandedTapMode.standard => '左上一页，右下一页',
    OneHandedTapMode.nextEverywhere => '左右轻点均可向后翻页',
    OneHandedTapMode.leftHanded => '左下向后翻页，左上向前',
  };
}

extension ReadingComfortPresetInfo on ReadingComfortPreset {
  String get label => switch (this) {
    ReadingComfortPreset.balanced => '默认舒适',
    ReadingComfortPreset.longRead => '长篇护眼',
    ReadingComfortPreset.compact => '高效速读',
    ReadingComfortPreset.largePrint => '大字省眼',
  };

  String get summary => switch (this) {
    ReadingComfortPreset.balanced => '20pt · 1.8× · 中边距',
    ReadingComfortPreset.longRead => '21pt · 1.95× · 宽边距',
    ReadingComfortPreset.compact => '18pt · 1.6× · 窄边距',
    ReadingComfortPreset.largePrint => '24pt · 2.0× · 偏粗',
  };

  IconData get icon => switch (this) {
    ReadingComfortPreset.balanced => Icons.menu_book_rounded,
    ReadingComfortPreset.longRead => Icons.spa_outlined,
    ReadingComfortPreset.compact => Icons.bolt_rounded,
    ReadingComfortPreset.largePrint => Icons.format_size_rounded,
  };
}

extension ReaderThemeModeInfo on ReaderThemeMode {
  String get label => switch (this) {
    ReaderThemeMode.system => '系统',
    ReaderThemeMode.light => '浅色',
    ReaderThemeMode.warm => '暖色',
    ReaderThemeMode.sage => '豆沙绿',
    ReaderThemeMode.dark => '深色',
    ReaderThemeMode.midnight => '墨蓝',
    ReaderThemeMode.black => '纯黑',
  };

  bool get isLightConcrete =>
      this == ReaderThemeMode.light ||
      this == ReaderThemeMode.warm ||
      this == ReaderThemeMode.sage;

  bool get isDarkConcrete =>
      this == ReaderThemeMode.dark ||
      this == ReaderThemeMode.midnight ||
      this == ReaderThemeMode.black;
}

extension ReaderPageMarginInfo on ReaderPageMargin {
  String get label => switch (this) {
    ReaderPageMargin.compact => '窄',
    ReaderPageMargin.medium => '中',
    ReaderPageMargin.wide => '宽',
  };

  double get horizontalPadding => switch (this) {
    ReaderPageMargin.compact => 16.0,
    ReaderPageMargin.medium => 24.0,
    ReaderPageMargin.wide => 32.0,
  };
}

extension ReaderFontWeightInfo on ReaderFontWeight {
  String get label => switch (this) {
    ReaderFontWeight.light => '细',
    ReaderFontWeight.regular => '中',
    ReaderFontWeight.bold => '粗',
  };

  FontWeight get value => switch (this) {
    ReaderFontWeight.light => FontWeight.w300,
    ReaderFontWeight.regular => FontWeight.w400,
    ReaderFontWeight.bold => FontWeight.w600,
  };
}

extension ReaderParagraphSpacingInfo on ReaderParagraphSpacing {
  String get label => switch (this) {
    ReaderParagraphSpacing.none => '不空行',
    ReaderParagraphSpacing.blankLine => '空一行',
  };
}

extension ReaderReadingModeInfo on ReaderReadingMode {
  String get label => switch (this) {
    ReaderReadingMode.chapter => '分章',
    ReaderReadingMode.continuous => '滚动',
    ReaderReadingMode.simulation => '仿真',
  };

  String get description => switch (this) {
    ReaderReadingMode.chapter => '单章滚动，左右切换章节',
    ReaderReadingMode.continuous => '全文纵向连续滚动',
    ReaderReadingMode.simulation => '按屏分页，可选择翻页效果',
  };
}

extension SimulationPageTurnEffectInfo on SimulationPageTurnEffect {
  String get label => switch (this) {
    SimulationPageTurnEffect.simulation => '仿真翻页',
    SimulationPageTurnEffect.smooth => '平滑翻页',
  };
}

class ReaderSettings {
  static const schemaVersion = 9;
  static const systemFontFamily = 'system';
  static const builtinSerifFamily = 'SourceHanSerifSC';
  static const builtinKaitiFamily = 'ARPLKaitiMGB';
  static const eyeRestReminderOptions = <int>[0, 30, 45, 60];
  static const double minFocusRulerHeight = 64.0;
  static const double maxFocusRulerHeight = 260.0;
  static const double defaultFocusRulerHeight = 124.0;

  final double fontSize;
  final double lineHeight;
  final ReaderThemeMode theme;
  final ReaderFontWeight fontWeight;
  final String fontFamily;
  final String? importedFontFamily;
  final String? importedFontName;
  final String? importedFontPath;
  final ReaderPageMargin pageMargin;
  final ReaderParagraphSpacing paragraphSpacing;
  final ReaderTextAlignment textAlignment;
  final bool paragraphIndent;
  final ReaderReadingMode readingMode;
  final SimulationPageTurnEffect simulationPageTurnEffect;
  final ReaderOrientationMode orientationMode;
  final bool automaticUpdateChecks;
  final bool autoResumeLastRead;
  final bool volumeKeyPageTurn;
  final OneHandedTapMode oneHandedTapMode;
  final bool showReadingStatusBar;
  final bool leftEdgeBrightnessGesture;
  final double extraDimLevel;
  final double warmEyeShield;
  final int eyeRestReminderMinutes;
  final double autoScrollSpeed;
  final bool showContinueReadingCard;
  final bool focusRulerEnabled;
  final double focusRulerHeight;
  final ReaderThemeMode lastLightTheme;
  final ReaderThemeMode lastDarkTheme;

  const ReaderSettings({
    this.fontSize = 20.0,
    this.lineHeight = 1.8,
    this.theme = ReaderThemeMode.system,
    this.fontWeight = ReaderFontWeight.regular,
    this.fontFamily = systemFontFamily,
    this.importedFontFamily,
    this.importedFontName,
    this.importedFontPath,
    this.pageMargin = ReaderPageMargin.medium,
    this.paragraphSpacing = ReaderParagraphSpacing.none,
    this.textAlignment = ReaderTextAlignment.justify,
    this.paragraphIndent = true,
    this.readingMode = ReaderReadingMode.chapter,
    this.simulationPageTurnEffect = SimulationPageTurnEffect.simulation,
    this.orientationMode = ReaderOrientationMode.auto,
    this.automaticUpdateChecks = false,
    this.autoResumeLastRead = true,
    this.volumeKeyPageTurn = true,
    this.oneHandedTapMode = OneHandedTapMode.standard,
    this.showReadingStatusBar = true,
    this.leftEdgeBrightnessGesture = true,
    this.extraDimLevel = 0.0,
    this.warmEyeShield = 0.0,
    this.eyeRestReminderMinutes = 0,
    this.autoScrollSpeed = 1.0,
    this.showContinueReadingCard = true,
    this.focusRulerEnabled = false,
    this.focusRulerHeight = defaultFocusRulerHeight,
    this.lastLightTheme = ReaderThemeMode.warm,
    this.lastDarkTheme = ReaderThemeMode.midnight,
  });

  bool get usesSystemFont => fontFamily == systemFontFamily;

  bool get usesBuiltinSerif => fontFamily == builtinSerifFamily;

  bool get usesBuiltinKaiti => fontFamily == builtinKaitiFamily;

  /// Fonts shipped inside the app rather than installed or imported.
  bool get usesBundledFont => usesBuiltinSerif || usesBuiltinKaiti;

  bool get hasImportedFont =>
      importedFontFamily?.trim().isNotEmpty == true &&
      importedFontName?.trim().isNotEmpty == true &&
      importedFontPath?.trim().isNotEmpty == true;

  String? get effectiveFontFamily {
    if (usesSystemFont) return null;
    if (usesBuiltinSerif) return builtinSerifFamily;
    return fontFamily;
  }

  /// Applies a curated human-comfort reading typography preset while keeping
  /// unrelated preferences (theme, ergonomics, imported font files) intact.
  ReaderSettings applyPreset(ReadingComfortPreset preset) {
    return switch (preset) {
      ReadingComfortPreset.balanced => copyWith(
        fontSize: 20.0,
        lineHeight: 1.8,
        pageMargin: ReaderPageMargin.medium,
        fontWeight: ReaderFontWeight.regular,
        paragraphSpacing: ReaderParagraphSpacing.none,
      ),
      ReadingComfortPreset.longRead => copyWith(
        fontSize: 21.0,
        lineHeight: 1.95,
        pageMargin: ReaderPageMargin.wide,
        fontWeight: ReaderFontWeight.regular,
        paragraphSpacing: ReaderParagraphSpacing.blankLine,
        fontFamily: usesBuiltinKaiti
            ? builtinKaitiFamily
            : builtinSerifFamily,
      ),
      ReadingComfortPreset.compact => copyWith(
        fontSize: 18.0,
        lineHeight: 1.6,
        pageMargin: ReaderPageMargin.compact,
        fontWeight: ReaderFontWeight.regular,
        paragraphSpacing: ReaderParagraphSpacing.none,
      ),
      ReadingComfortPreset.largePrint => copyWith(
        fontSize: 24.0,
        lineHeight: 2.0,
        pageMargin: ReaderPageMargin.medium,
        fontWeight: ReaderFontWeight.bold,
        paragraphSpacing: ReaderParagraphSpacing.blankLine,
      ),
    };
  }

  /// Returns the matching [ReadingComfortPreset] if current typography matches
  /// one of the curated comfort presets, or `null` for custom settings.
  ReadingComfortPreset? get matchingPreset {
    bool near(double a, double b) => (a - b).abs() < 0.01;
    if (near(fontSize, 20.0) &&
        near(lineHeight, 1.8) &&
        pageMargin == ReaderPageMargin.medium &&
        fontWeight == ReaderFontWeight.regular &&
        paragraphSpacing == ReaderParagraphSpacing.none) {
      return ReadingComfortPreset.balanced;
    }
    if (near(fontSize, 21.0) &&
        near(lineHeight, 1.95) &&
        pageMargin == ReaderPageMargin.wide &&
        fontWeight == ReaderFontWeight.regular &&
        paragraphSpacing == ReaderParagraphSpacing.blankLine &&
        usesBundledFont) {
      return ReadingComfortPreset.longRead;
    }
    if (near(fontSize, 18.0) &&
        near(lineHeight, 1.6) &&
        pageMargin == ReaderPageMargin.compact &&
        fontWeight == ReaderFontWeight.regular &&
        paragraphSpacing == ReaderParagraphSpacing.none) {
      return ReadingComfortPreset.compact;
    }
    if (near(fontSize, 24.0) &&
        near(lineHeight, 2.0) &&
        pageMargin == ReaderPageMargin.medium &&
        fontWeight == ReaderFontWeight.bold &&
        paragraphSpacing == ReaderParagraphSpacing.blankLine) {
      return ReadingComfortPreset.largePrint;
    }
    return null;
  }

  /// The bundled Song and Kaiti faces are both static regular fonts. Android
  /// cannot create a genuinely lighter outline from them, so requesting w300
  /// and w400 looked identical. Keep the natural face for `light` in both.
  /// Song moves the former bold rendering to the user-facing `medium` slot and
  /// reserves a stronger synthetic request for `bold`. Kaiti's brush strokes
  /// thicken faster, so its synthetic bold serves as `bold` and `medium` stays
  /// on the natural face, thickened by [effectiveFontShadows]. System and
  /// imported fonts retain their native weight mapping.
  FontWeight get effectiveFontWeight {
    if (!usesBundledFont) return fontWeight.value;
    if (usesBuiltinKaiti) {
      return fontWeight == ReaderFontWeight.bold
          ? FontWeight.w600
          : FontWeight.w400;
    }
    return switch (fontWeight) {
      ReaderFontWeight.light => FontWeight.w400,
      ReaderFontWeight.regular => FontWeight.w600,
      ReaderFontWeight.bold => FontWeight.w900,
    };
  }

  /// A static font face only exposes a binary synthetic-bold result on some
  /// Android renderers. Add one sharp, same-colour overprint for the heaviest
  /// Song setting so it remains visibly distinct from the medium slot. Kaiti's
  /// medium slot sits between the natural face and synthetic bold: a diagonal
  /// overprint about half the synthetic stroke widens both vertical and
  /// horizontal strokes, and it scales with the font size as that stroke does.
  List<Shadow>? effectiveFontShadows(Color color) {
    if (usesBuiltinKaiti && fontWeight == ReaderFontWeight.regular) {
      final spread = fontSize * 0.018;
      return [Shadow(color: color, offset: Offset(spread, spread * 0.6))];
    }
    if (!usesBuiltinSerif || fontWeight != ReaderFontWeight.bold) return null;
    return [Shadow(color: color, offset: const Offset(0.38, 0))];
  }

  /// Smartly toggles between the user's remembered light paper theme and
  /// dark night theme while updating whichever favorite side is switched away
  /// from.
  ReaderSettings toggleDayNight({required Brightness systemBrightness}) {
    final currentlyDark = switch (theme) {
      ReaderThemeMode.system => systemBrightness == Brightness.dark,
      ReaderThemeMode.dark ||
      ReaderThemeMode.midnight ||
      ReaderThemeMode.black => true,
      ReaderThemeMode.light ||
      ReaderThemeMode.warm ||
      ReaderThemeMode.sage => false,
    };
    final safeLight = _normalizeLightTheme(lastLightTheme);
    final safeDark = _normalizeDarkTheme(lastDarkTheme);
    if (currentlyDark) {
      final rememberedDark = theme.isDarkConcrete ? theme : safeDark;
      return copyWith(
        theme: safeLight,
        lastLightTheme: safeLight,
        lastDarkTheme: rememberedDark,
      );
    }
    final rememberedLight = theme.isLightConcrete ? theme : safeLight;
    return copyWith(
      theme: safeDark,
      lastLightTheme: rememberedLight,
      lastDarkTheme: safeDark,
    );
  }

  ReaderSettings copyWith({
    double? fontSize,
    double? lineHeight,
    ReaderThemeMode? theme,
    ReaderFontWeight? fontWeight,
    String? fontFamily,
    String? importedFontFamily,
    String? importedFontName,
    String? importedFontPath,
    ReaderPageMargin? pageMargin,
    ReaderParagraphSpacing? paragraphSpacing,
    ReaderTextAlignment? textAlignment,
    bool? paragraphIndent,
    ReaderReadingMode? readingMode,
    SimulationPageTurnEffect? simulationPageTurnEffect,
    ReaderOrientationMode? orientationMode,
    bool? automaticUpdateChecks,
    bool? autoResumeLastRead,
    bool? volumeKeyPageTurn,
    OneHandedTapMode? oneHandedTapMode,
    bool? showReadingStatusBar,
    bool? leftEdgeBrightnessGesture,
    double? extraDimLevel,
    double? warmEyeShield,
    int? eyeRestReminderMinutes,
    double? autoScrollSpeed,
    bool? showContinueReadingCard,
    bool? focusRulerEnabled,
    double? focusRulerHeight,
    ReaderThemeMode? lastLightTheme,
    ReaderThemeMode? lastDarkTheme,
    bool clearImportedFont = false,
  }) {
    final nextLastLight = lastLightTheme != null
        ? _normalizeLightTheme(lastLightTheme, fallback: this.lastLightTheme)
        : theme != null
        ? (theme.isLightConcrete
              ? theme
              : (this.theme.isLightConcrete
                    ? this.theme
                    : _normalizeLightTheme(this.lastLightTheme)))
        : this.lastLightTheme;
    final nextLastDark = lastDarkTheme != null
        ? _normalizeDarkTheme(lastDarkTheme, fallback: this.lastDarkTheme)
        : theme != null
        ? (theme.isDarkConcrete
              ? theme
              : (this.theme.isDarkConcrete
                    ? this.theme
                    : _normalizeDarkTheme(this.lastDarkTheme)))
        : this.lastDarkTheme;

    return ReaderSettings(
      fontSize: fontSize != null
          ? fontSize.clamp(12.0, 32.0).toDouble()
          : this.fontSize,
      lineHeight: lineHeight != null
          ? lineHeight.clamp(1.2, 3.0).toDouble()
          : this.lineHeight,
      theme: theme ?? this.theme,
      fontWeight: fontWeight ?? this.fontWeight,
      fontFamily: fontFamily ?? this.fontFamily,
      importedFontFamily: clearImportedFont
          ? null
          : importedFontFamily ?? this.importedFontFamily,
      importedFontName: clearImportedFont
          ? null
          : importedFontName ?? this.importedFontName,
      importedFontPath: clearImportedFont
          ? null
          : importedFontPath ?? this.importedFontPath,
      pageMargin: pageMargin ?? this.pageMargin,
      paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
      textAlignment: textAlignment ?? this.textAlignment,
      paragraphIndent: paragraphIndent ?? this.paragraphIndent,
      readingMode: readingMode ?? this.readingMode,
      simulationPageTurnEffect:
          simulationPageTurnEffect ?? this.simulationPageTurnEffect,
      orientationMode: orientationMode ?? this.orientationMode,
      automaticUpdateChecks:
          automaticUpdateChecks ?? this.automaticUpdateChecks,
      autoResumeLastRead: autoResumeLastRead ?? this.autoResumeLastRead,
      volumeKeyPageTurn: volumeKeyPageTurn ?? this.volumeKeyPageTurn,
      oneHandedTapMode: oneHandedTapMode ?? this.oneHandedTapMode,
      showReadingStatusBar: showReadingStatusBar ?? this.showReadingStatusBar,
      leftEdgeBrightnessGesture:
          leftEdgeBrightnessGesture ?? this.leftEdgeBrightnessGesture,
      extraDimLevel: (extraDimLevel ?? this.extraDimLevel)
          .clamp(0.0, 0.60)
          .toDouble(),
      warmEyeShield: (warmEyeShield ?? this.warmEyeShield)
          .clamp(0.0, 0.40)
          .toDouble(),
      eyeRestReminderMinutes: eyeRestReminderMinutes != null
          ? _normalizeEyeRestMinutes(eyeRestReminderMinutes)
          : this.eyeRestReminderMinutes,
      autoScrollSpeed: (autoScrollSpeed ?? this.autoScrollSpeed)
          .clamp(0.5, 3.0)
          .toDouble(),
      showContinueReadingCard:
          showContinueReadingCard ?? this.showContinueReadingCard,
      focusRulerEnabled: focusRulerEnabled ?? this.focusRulerEnabled,
      focusRulerHeight: focusRulerHeight != null
          ? _finiteDouble(
              focusRulerHeight,
              fallback: this.focusRulerHeight,
              min: minFocusRulerHeight,
              max: maxFocusRulerHeight,
            )
          : this.focusRulerHeight,
      lastLightTheme: nextLastLight,
      lastDarkTheme: nextLastDark,
    );
  }

  Map<String, dynamic> toJson() => {
    'schemaVersion': schemaVersion,
    'fontSize': fontSize,
    'lineHeight': lineHeight,
    'theme': theme.name,
    'fontWeight': fontWeight.name,
    'fontFamily': fontFamily,
    'importedFontFamily': importedFontFamily,
    'importedFontName': importedFontName,
    'importedFontPath': importedFontPath,
    'pageMargin': pageMargin.name,
    'paragraphSpacing': paragraphSpacing.name,
    'textAlignment': textAlignment.name,
    'paragraphIndent': paragraphIndent,
    'readingMode': readingMode.name,
    'simulationPageTurnEffect': simulationPageTurnEffect.name,
    'orientationMode': orientationMode.name,
    'automaticUpdateChecks': automaticUpdateChecks,
    'autoResumeLastRead': autoResumeLastRead,
    'volumeKeyPageTurn': volumeKeyPageTurn,
    'oneHandedTapMode': oneHandedTapMode.name,
    'showReadingStatusBar': showReadingStatusBar,
    'leftEdgeBrightnessGesture': leftEdgeBrightnessGesture,
    'extraDimLevel': extraDimLevel,
    'warmEyeShield': warmEyeShield,
    'eyeRestReminderMinutes': eyeRestReminderMinutes,
    'autoScrollSpeed': autoScrollSpeed,
    'showContinueReadingCard': showContinueReadingCard,
    'focusRulerEnabled': focusRulerEnabled,
    'focusRulerHeight': focusRulerHeight,
    'lastLightTheme': lastLightTheme.name,
    'lastDarkTheme': lastDarkTheme.name,
  };

  factory ReaderSettings.fromJson(Map<String, dynamic> json) {
    final rawFontFamily = _nonEmptyString(json['fontFamily']);
    final fontFamily = switch (rawFontFamily) {
      null => systemFontFamily,
      // Older releases used Android's generic `serif` family for the Song
      // option. Keep that user choice when migrating to the bundled font.
      'serif' => builtinSerifFamily,
      _ => rawFontFamily,
    };
    final rawSchemaVersion = json['schemaVersion'];
    final storedSchemaVersion = rawSchemaVersion is num
        ? rawSchemaVersion.toInt()
        : 1;
    final parsedLastLight = _parseThemeMode(json['lastLightTheme']);
    final parsedLastDark = _parseThemeMode(json['lastDarkTheme']);
    return ReaderSettings(
      fontSize: _normalizeFontSize(json['fontSize']),
      lineHeight: _finiteDouble(
        json['lineHeight'],
        fallback: 1.8,
        min: 1.2,
        max: 3.0,
      ),
      theme: ReaderThemeMode.values.firstWhere(
        (t) => t.name == json['theme'],
        orElse: () => ReaderThemeMode.system,
      ),
      fontWeight: ReaderFontWeight.values.firstWhere(
        (w) => w.name == json['fontWeight'],
        orElse: () => ReaderFontWeight.regular,
      ),
      fontFamily: fontFamily,
      importedFontFamily: _nonEmptyString(json['importedFontFamily']),
      importedFontName: _nonEmptyString(json['importedFontName']),
      importedFontPath: _nonEmptyString(json['importedFontPath']),
      pageMargin: ReaderPageMargin.values.firstWhere(
        (m) => m.name == json['pageMargin'],
        orElse: () => ReaderPageMargin.medium,
      ),
      // The pre-v2 default was "blank line". Migrate old records once so an
      // existing installation receives the new "no blank line" default too.
      paragraphSpacing: storedSchemaVersion < 2
          ? ReaderParagraphSpacing.none
          : ReaderParagraphSpacing.values.firstWhere(
              (s) => s.name == json['paragraphSpacing'],
              orElse: () => ReaderParagraphSpacing.none,
            ),
      textAlignment: ReaderTextAlignment.values.firstWhere(
        (alignment) => alignment.name == json['textAlignment'],
        orElse: () => ReaderTextAlignment.justify,
      ),
      paragraphIndent: json['paragraphIndent'] != false,
      readingMode: ReaderReadingMode.values.firstWhere(
        (mode) => mode.name == json['readingMode'],
        orElse: () => json['pageTurnMode'] == 'book'
            ? ReaderReadingMode.simulation
            : ReaderReadingMode.chapter,
      ),
      simulationPageTurnEffect: SimulationPageTurnEffect.values.firstWhere(
        (effect) => effect.name == json['simulationPageTurnEffect'],
        orElse: () => json['pageTurnMode'] == 'smooth'
            ? SimulationPageTurnEffect.smooth
            : SimulationPageTurnEffect.simulation,
      ),
      orientationMode: ReaderOrientationMode.values.firstWhere(
        (mode) => mode.name == json['orientationMode'],
        orElse: () => ReaderOrientationMode.auto,
      ),
      automaticUpdateChecks: json['automaticUpdateChecks'] == true,
      autoResumeLastRead: json['autoResumeLastRead'] != false,
      volumeKeyPageTurn: json['volumeKeyPageTurn'] != false,
      oneHandedTapMode: OneHandedTapMode.values.firstWhere(
        (mode) => mode.name == json['oneHandedTapMode'],
        orElse: () => OneHandedTapMode.standard,
      ),
      showReadingStatusBar: json['showReadingStatusBar'] != false,
      leftEdgeBrightnessGesture: json['leftEdgeBrightnessGesture'] != false,
      extraDimLevel: _finiteDouble(
        json['extraDimLevel'],
        fallback: 0.0,
        min: 0.0,
        max: 0.60,
      ),
      warmEyeShield: _finiteDouble(
        json['warmEyeShield'],
        fallback: 0.0,
        min: 0.0,
        max: 0.40,
      ),
      eyeRestReminderMinutes: _normalizeEyeRestMinutes(
        json['eyeRestReminderMinutes'],
      ),
      autoScrollSpeed: _finiteDouble(
        json['autoScrollSpeed'],
        fallback: 1.0,
        min: 0.5,
        max: 3.0,
      ),
      showContinueReadingCard: json['showContinueReadingCard'] != false,
      focusRulerEnabled: json['focusRulerEnabled'] == true,
      focusRulerHeight: _finiteDouble(
        json['focusRulerHeight'],
        fallback: defaultFocusRulerHeight,
        min: minFocusRulerHeight,
        max: maxFocusRulerHeight,
      ),
      lastLightTheme: _normalizeLightTheme(parsedLastLight),
      lastDarkTheme: _normalizeDarkTheme(parsedLastDark),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ReaderSettings &&
        other.fontSize == fontSize &&
        other.lineHeight == lineHeight &&
        other.theme == theme &&
        other.fontWeight == fontWeight &&
        other.fontFamily == fontFamily &&
        other.importedFontFamily == importedFontFamily &&
        other.importedFontName == importedFontName &&
        other.importedFontPath == importedFontPath &&
        other.pageMargin == pageMargin &&
        other.paragraphSpacing == paragraphSpacing &&
        other.textAlignment == textAlignment &&
        other.paragraphIndent == paragraphIndent &&
        other.readingMode == readingMode &&
        other.simulationPageTurnEffect == simulationPageTurnEffect &&
        other.orientationMode == orientationMode &&
        other.automaticUpdateChecks == automaticUpdateChecks &&
        other.autoResumeLastRead == autoResumeLastRead &&
        other.volumeKeyPageTurn == volumeKeyPageTurn &&
        other.oneHandedTapMode == oneHandedTapMode &&
        other.showReadingStatusBar == showReadingStatusBar &&
        other.leftEdgeBrightnessGesture == leftEdgeBrightnessGesture &&
        other.extraDimLevel == extraDimLevel &&
        other.warmEyeShield == warmEyeShield &&
        other.eyeRestReminderMinutes == eyeRestReminderMinutes &&
        other.autoScrollSpeed == autoScrollSpeed &&
        other.showContinueReadingCard == showContinueReadingCard &&
        other.focusRulerEnabled == focusRulerEnabled &&
        other.focusRulerHeight == focusRulerHeight &&
        other.lastLightTheme == lastLightTheme &&
        other.lastDarkTheme == lastDarkTheme;
  }

  @override
  int get hashCode => Object.hashAll([
    fontSize,
    lineHeight,
    theme,
    fontWeight,
    fontFamily,
    importedFontFamily,
    importedFontName,
    importedFontPath,
    pageMargin,
    paragraphSpacing,
    textAlignment,
    paragraphIndent,
    readingMode,
    simulationPageTurnEffect,
    orientationMode,
    automaticUpdateChecks,
    autoResumeLastRead,
    volumeKeyPageTurn,
    oneHandedTapMode,
    showReadingStatusBar,
    leftEdgeBrightnessGesture,
    extraDimLevel,
    warmEyeShield,
    eyeRestReminderMinutes,
    autoScrollSpeed,
    showContinueReadingCard,
    focusRulerEnabled,
    focusRulerHeight,
    lastLightTheme,
    lastDarkTheme,
  ]);
}

double _normalizeFontSize(Object? value) {
  final parsed = _finiteDouble(value, fallback: 20, min: 12, max: 32);
  return (parsed * 2).round() / 2.0;
}

int _normalizeEyeRestMinutes(Object? value) {
  if (value is! num || !value.isFinite) return 0;
  final rounded = value.round();
  if (rounded <= 0) return 0;
  const supported = <int>[30, 45, 60];
  return supported.reduce(
    (best, candidate) =>
        (candidate - rounded).abs() < (best - rounded).abs() ? candidate : best,
  );
}

/// Reading progress for a specific book
class ReadingProgress {
  final String bookId;
  final int chapterIndex;
  final double scrollOffset;
  final double scrollProgress;
  final Map<int, double> chapterOffsets;
  final Map<int, double> chapterProgress;
  final DateTime lastReadDate;

  const ReadingProgress({
    required this.bookId,
    required this.chapterIndex,
    this.scrollOffset = 0,
    this.scrollProgress = 0,
    this.chapterOffsets = const <int, double>{},
    this.chapterProgress = const <int, double>{},
    required this.lastReadDate,
  });

  Map<String, dynamic> toJson() => {
    'bookId': bookId,
    'chapterIndex': chapterIndex,
    'scrollOffset': scrollOffset,
    'scrollProgress': scrollProgress,
    'chapterOffsets': chapterOffsets.map((k, v) => MapEntry(k.toString(), v)),
    'chapterProgress': chapterProgress.map((k, v) => MapEntry(k.toString(), v)),
    'lastReadDate': lastReadDate.toIso8601String(),
  };

  factory ReadingProgress.fromJson(Map<String, dynamic> json) {
    final rawOffsets = json['chapterOffsets'];
    final chapterOffsets = <int, double>{};
    if (rawOffsets is Map) {
      for (final entry in rawOffsets.entries) {
        final idx = int.tryParse(entry.key.toString());
        final value = entry.value;
        if (idx != null && idx >= 0 && value is num) {
          final offset = value.toDouble();
          if (offset.isFinite && offset >= 0) {
            chapterOffsets[idx] = offset;
          }
        }
      }
    }

    final rawProgress = json['chapterProgress'];
    final chapterProgress = <int, double>{};
    if (rawProgress is Map) {
      for (final entry in rawProgress.entries) {
        final idx = int.tryParse(entry.key.toString());
        final value = entry.value;
        if (idx != null && idx >= 0 && value is num) {
          final progress = value.toDouble();
          if (progress.isFinite && progress >= 0 && progress <= 1) {
            chapterProgress[idx] = progress;
          }
        }
      }
    }

    final rawChapterIndex = json['chapterIndex'];
    final chapterIndex = rawChapterIndex is num
        ? rawChapterIndex.toInt().clamp(0, 0x7fffffff)
        : 0;
    final scrollOffset = _finiteDouble(
      json['scrollOffset'],
      fallback: 0,
      min: 0,
      max: double.maxFinite,
    );
    final scrollProgress = _finiteDouble(
      json['scrollProgress'],
      fallback: chapterProgress[chapterIndex] ?? 0,
      min: 0,
      max: 1,
    );
    final rawLastReadDate = json['lastReadDate'];
    final lastReadDate = rawLastReadDate is String
        ? DateTime.tryParse(rawLastReadDate) ?? DateTime.now()
        : DateTime.now();

    return ReadingProgress(
      bookId: _nonEmptyString(json['bookId']) ?? '',
      chapterIndex: chapterIndex,
      scrollOffset: scrollOffset,
      scrollProgress: scrollProgress,
      chapterOffsets: chapterOffsets,
      chapterProgress: chapterProgress,
      lastReadDate: lastReadDate,
    );
  }

  /// Returns a snapshot in which [chapterIndex] is the active chapter and its
  /// latest scroll [offset] is stored atomically with the rest of the map.
  ReadingProgress recordPosition(
    int chapterIndex,
    double offset, {
    double? progress,
  }) {
    final safeIndex = chapterIndex.clamp(0, 0x7fffffff);
    final safeOffset = offset.isFinite && offset >= 0 ? offset : 0.0;
    final safeProgress = progress != null && progress.isFinite
        ? progress.clamp(0.0, 1.0).toDouble()
        : chapterProgress[safeIndex] ??
              (safeIndex == this.chapterIndex ? scrollProgress : 0.0);
    final updated = Map<int, double>.from(chapterOffsets)
      ..[safeIndex] = safeOffset;
    final updatedProgress = Map<int, double>.from(chapterProgress)
      ..[safeIndex] = safeProgress;
    return ReadingProgress(
      bookId: bookId,
      chapterIndex: safeIndex,
      scrollOffset: safeOffset,
      scrollProgress: safeProgress,
      chapterOffsets: updated,
      chapterProgress: updatedProgress,
      lastReadDate: DateTime.now(),
    );
  }

  ReadingProgress withChapterOffset(int chapterIndex, double offset) {
    final safeOffset = offset.isFinite && offset >= 0 ? offset : 0.0;
    final updated = Map<int, double>.from(chapterOffsets);
    updated[chapterIndex] = safeOffset;
    return ReadingProgress(
      bookId: bookId,
      chapterIndex: this.chapterIndex,
      scrollOffset: chapterIndex == this.chapterIndex
          ? safeOffset
          : scrollOffset,
      scrollProgress: scrollProgress,
      chapterOffsets: updated,
      chapterProgress: chapterProgress,
      lastReadDate: DateTime.now(),
    );
  }

  ReadingProgress withChapter(int newChapterIndex, {double? scrollOffset}) {
    return ReadingProgress(
      bookId: bookId,
      chapterIndex: newChapterIndex,
      scrollOffset: scrollOffset ?? 0,
      scrollProgress: chapterProgress[newChapterIndex] ?? 0,
      chapterOffsets: chapterOffsets,
      chapterProgress: chapterProgress,
      lastReadDate: DateTime.now(),
    );
  }
}

/// PDF uses physical page indexes rather than novel chapters and scroll
/// offsets. Keeping that state separate avoids coupling fixed-layout documents
/// to ReaderScreen's chapter migration and per-chapter offset maps.
enum PdfDisplayTheme { original, paper, dark, black }

extension PdfDisplayThemeInfo on PdfDisplayTheme {
  String get label => switch (this) {
    PdfDisplayTheme.original => '原始色彩',
    PdfDisplayTheme.paper => '柔和纸张',
    PdfDisplayTheme.dark => '智能深色',
    PdfDisplayTheme.black => '纯黑 (OLED)',
  };
}

class PdfReadingProgress {
  final String bookId;
  final int pageIndex;
  final int pageCount;
  final DateTime lastReadDate;

  const PdfReadingProgress({
    required this.bookId,
    required this.pageIndex,
    required this.pageCount,
    required this.lastReadDate,
  });

  double get fraction =>
      pageCount <= 1 ? 1.0 : pageIndex.clamp(0, pageCount - 1) / (pageCount - 1);

  Map<String, dynamic> toJson() => {
    'bookId': bookId,
    'pageIndex': pageIndex,
    'pageCount': pageCount,
    'lastReadDate': lastReadDate.toIso8601String(),
  };

  factory PdfReadingProgress.fromJson(Map<String, dynamic> json) {
    final rawPageCount = json['pageCount'];
    final pageCount = rawPageCount is num
        ? rawPageCount.toInt().clamp(1, 0x7fffffff)
        : 1;
    final rawPageIndex = json['pageIndex'];
    final pageIndex = rawPageIndex is num
        ? rawPageIndex.toInt().clamp(0, pageCount - 1)
        : 0;
    final rawLastReadDate = json['lastReadDate'];
    return PdfReadingProgress(
      bookId: _nonEmptyString(json['bookId']) ?? '',
      pageIndex: pageIndex,
      pageCount: pageCount,
      lastReadDate: rawLastReadDate is String
          ? DateTime.tryParse(rawLastReadDate) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  ReadingProgress toShelfProgress() => ReadingProgress(
    bookId: bookId,
    chapterIndex: pageIndex,
    scrollProgress: fraction,
    lastReadDate: lastReadDate,
  );
}

String? _nonEmptyString(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

double _finiteDouble(
  Object? value, {
  required double fallback,
  required double min,
  required double max,
}) {
  if (value is! num) return fallback;
  final parsed = value.toDouble();
  if (!parsed.isFinite) return fallback;
  return parsed.clamp(min, max).toDouble();
}

ReaderThemeMode? _parseThemeMode(Object? value) {
  if (value is! String) return null;
  for (final mode in ReaderThemeMode.values) {
    if (mode.name == value) return mode;
  }
  return null;
}

ReaderThemeMode _normalizeLightTheme(
  ReaderThemeMode? mode, {
  ReaderThemeMode fallback = ReaderThemeMode.warm,
}) {
  if (mode != null && mode.isLightConcrete) return mode;
  return fallback.isLightConcrete ? fallback : ReaderThemeMode.warm;
}

ReaderThemeMode _normalizeDarkTheme(
  ReaderThemeMode? mode, {
  ReaderThemeMode fallback = ReaderThemeMode.midnight,
}) {
  if (mode != null && mode.isDarkConcrete) return mode;
  return fallback.isDarkConcrete ? fallback : ReaderThemeMode.midnight;
}
