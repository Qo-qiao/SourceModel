import 'package:flutter/material.dart';

/// 全局视觉体系（PLAN §4.7：组件里不写死色值）
///
/// 方向：精致克制 —— 中性冷灰底 + 单一紫蓝强调色（紫色系按钮主题保持不变）。
/// 层级靠间距、字阶和 1px 细边框建立，不用重阴影、不用多彩描边。
/// 所有页面的 AppBar / Card / 输入框 / 导航栏 / 弹层都从这里取样式，
/// 页面里只保留布局，不再各自覆写外观。
class AppTheme {
  /// 品牌主色（沿用原 seed，保持辨识度）
  static const Color seed = Color(0xFF4C6EF5);

  // ---------------- 浅色 ----------------
  // 中性色由「暖灰 / 米色」改为「冷灰」：明度层级保持不变，只去掉黄调。
  static const _lightCanvas = Color(0xFFF3F4F6);
  static const _lightSurface = Color(0xFFFFFFFF);
  static const _lightSurfaceLow = Color(0xFFF8F9FA);
  static const _lightSurfaceContainer = Color(0xFFEEF0F3);
  static const _lightSurfaceHigh = Color(0xFFE7EAEE);
  static const _lightSurfaceHighest = Color(0xFFDFE3E8);
  static const _lightSurfaceDim = Color(0xFFD6DAE0);
  static const _lightOnSurface = Color(0xFF181B20);
  static const _lightOnSurfaceVariant = Color(0xFF666B75);
  static const _lightOutline = Color(0xFFC2C8D0);
  static const _lightOutlineVariant = Color(0xFFE2E6EB);
  // 紫色系按钮主题：主色 / seed / 容器色保持原值不动。
  static const _lightPrimary = Color(0xFF3F5AE0);
  static const _lightPrimaryContainer = Color(0xFFE4E9FF);
  static const _lightOnPrimaryContainer = Color(0xFF152052);
  // 语义色加深至 WCAG AA（正文 4.5:1）以上。
  static const _lightSuccess = Color(0xFF237A4E);
  static const _lightWarning = Color(0xFF9C6410);

  // ---------------- 深色 ----------------
  static const _darkCanvas = Color(0xFF0F1012);
  static const _darkSurface = Color(0xFF17181B);
  static const _darkSurfaceLow = Color(0xFF131417);
  static const _darkSurfaceContainer = Color(0xFF1B1C20);
  static const _darkSurfaceHigh = Color(0xFF232429);
  static const _darkSurfaceHighest = Color(0xFF2C2D33);
  static const _darkSurfaceDim = Color(0xFF0B0C0E);
  static const _darkOnSurface = Color(0xFFECECEF);
  static const _darkOnSurfaceVariant = Color(0xFFA2A4AC);
  static const _darkOutline = Color(0xFF7A7C84);
  static const _darkOutlineVariant = Color(0xFF2E2F35);
  static const _darkPrimary = Color(0xFFA6B5FF);
  static const _darkPrimaryContainer = Color(0xFF2B3670);
  static const _darkOnPrimaryContainer = Color(0xFFDDE2FF);
  static const _darkSuccess = Color(0xFF6FD39A);
  static const _darkWarning = Color(0xFFE9B458);

  static ThemeData light() => _build(Brightness.light);

  static ThemeData dark() => _build(Brightness.dark);

  /// 语义色（成功 / 警告 / 页面底色），页面里别再用 Colors.green 这类裸色值
  static AppPalette paletteOf(BuildContext context) =>
      Theme.of(context).extension<AppPalette>() ?? AppPalette.light;

  static ThemeData _build(Brightness brightness) {
    final isLight = brightness == Brightness.light;
    final cs = _scheme(brightness);
    final palette = isLight
        ? const AppPalette(
            canvas: _lightCanvas,
            success: _lightSuccess,
            warning: _lightWarning,
          )
        : const AppPalette(
            canvas: _darkCanvas,
            success: _darkSuccess,
            warning: _darkWarning,
          );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: cs,
      fontFamilyFallback: const ['Microsoft YaHei', 'PingFang SC', 'sans-serif'],
    );
    final tt = _textTheme(base.textTheme, cs);
    final cardRadius = BorderRadius.circular(AppRadius.card);

    return base.copyWith(
      textTheme: tt,
      primaryTextTheme: tt,
      extensions: [palette],
      scaffoldBackgroundColor: palette.canvas,
      canvasColor: palette.canvas,
      dividerColor: cs.outlineVariant,
      iconTheme: IconThemeData(color: cs.onSurfaceVariant, size: 22),
      appBarTheme: AppBarThemeData(
        backgroundColor: palette.canvas,
        foregroundColor: cs.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: 56,
        titleSpacing: 16,
        titleTextStyle:
            tt.titleLarge?.copyWith(fontSize: 18, fontWeight: FontWeight.w700),
        iconTheme: IconThemeData(color: cs.onSurface, size: 22),
        actionsIconTheme: IconThemeData(color: cs.onSurface, size: 22),
      ),
      cardTheme: CardThemeData(
        color: cs.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: cardRadius,
          side: BorderSide(color: cs.outlineVariant),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: cs.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 62,
        backgroundColor: cs.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: cs.primary.withValues(alpha: 0.10),
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 22,
            color: states.contains(WidgetState.selected)
                ? cs.primary
                : cs.onSurfaceVariant,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 11,
            height: 1.2,
            letterSpacing: 0,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w400,
            color: states.contains(WidgetState.selected)
                ? cs.primary
                : cs.onSurfaceVariant,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        isDense: true,
        filled: true,
        fillColor: cs.surface,
        hintStyle: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        prefixIconColor: cs.onSurfaceVariant,
        suffixIconColor: cs.onSurfaceVariant,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.field),
          borderSide: BorderSide(color: cs.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.field),
          borderSide: BorderSide(color: cs.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.field),
          borderSide: BorderSide(color: cs.primary, width: 1.3),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.field),
          borderSide: BorderSide(color: cs.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.field),
          borderSide: BorderSide(color: cs.error, width: 1.3),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: cs.surfaceContainerHigh,
        selectedColor: cs.primaryContainer,
        secondarySelectedColor: cs.primaryContainer,
        disabledColor: cs.surfaceContainer,
        labelStyle: tt.labelMedium?.copyWith(color: cs.onSurface),
        secondaryLabelStyle:
            tt.labelMedium?.copyWith(color: cs.onPrimaryContainer),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.chip),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        showCheckmark: false,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: cs.onSurfaceVariant,
        textColor: cs.onSurface,
        titleTextStyle:
            tt.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
        subtitleTextStyle:
            tt.bodySmall?.copyWith(color: cs.onSurfaceVariant, height: 1.45),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        minVerticalPadding: 12,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: cs.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.popup),
        ),
        textStyle: tt.bodyMedium,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cs.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.dialog),
        ),
        titleTextStyle:
            tt.titleMedium?.copyWith(fontSize: 16, fontWeight: FontWeight.w700),
        contentTextStyle:
            tt.bodyMedium?.copyWith(height: 1.6, color: cs.onSurfaceVariant),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cs.surface,
        modalBackgroundColor: cs.surface,
        surfaceTintColor: Colors.transparent,
        modalElevation: 0,
        elevation: 0,
        showDragHandle: true,
        dragHandleColor: cs.outlineVariant,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isLight ? const Color(0xFF23252A) : const Color(0xFFE9E9EE),
        contentTextStyle: tt.bodyMedium?.copyWith(
          color: isLight ? Colors.white : const Color(0xFF1A1B1E),
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.snackbar),
        ),
        elevation: 3,
        insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: cs.primary,
        foregroundColor: cs.onPrimary,
        elevation: 2,
        focusElevation: 2,
        highlightElevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.fab),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.button),
          ),
          textStyle: tt.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: cs.onSurface,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          side: BorderSide(color: cs.outlineVariant),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.button),
          ),
          textStyle: tt.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: cs.primary,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.button - 2),
          ),
          textStyle: tt.labelLarge,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          visualDensity: VisualDensity.compact,
          textStyle: WidgetStatePropertyAll(tt.labelMedium),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? cs.onPrimaryContainer
                : cs.onSurfaceVariant,
          ),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? cs.primaryContainer
                : Colors.transparent,
          ),
          side: WidgetStatePropertyAll(BorderSide(color: cs.outlineVariant)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.button - 2),
          )),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: cs.onSurface,
        unselectedLabelColor: cs.onSurfaceVariant,
        labelStyle: tt.titleSmall,
        unselectedLabelStyle:
            tt.titleSmall?.copyWith(fontWeight: FontWeight.w400),
        indicatorColor: cs.primary,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: Colors.transparent,
      ),
      switchTheme: SwitchThemeData(
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.transparent
              : cs.outlineVariant,
        ),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: cs.surface,
        surfaceTintColor: Colors.transparent,
        scrimColor: Colors.black.withValues(alpha: 0.35),
        shape: const RoundedRectangleBorder(),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: cs.primary,
        linearTrackColor: cs.surfaceContainerHighest,
        circularTrackColor: cs.surfaceContainerHighest,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(
          color: cs.inverseSurface,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: tt.bodySmall?.copyWith(color: cs.onInverseSurface),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: cs.primary,
        selectionColor: cs.primary.withValues(alpha: 0.22),
        selectionHandleColor: cs.primary,
      ),
    );
  }

  static ColorScheme _scheme(Brightness brightness) {
    final isLight = brightness == Brightness.light;
    final base = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
    if (isLight) {
      return base.copyWith(
        primary: _lightPrimary,
        onPrimary: Colors.white,
        primaryContainer: _lightPrimaryContainer,
        onPrimaryContainer: _lightOnPrimaryContainer,
        surface: _lightSurface,
        onSurface: _lightOnSurface,
        onSurfaceVariant: _lightOnSurfaceVariant,
        outline: _lightOutline,
        outlineVariant: _lightOutlineVariant,
        surfaceDim: _lightSurfaceDim,
        surfaceBright: _lightSurface,
        surfaceContainerLowest: _lightSurface,
        surfaceContainerLow: _lightSurfaceLow,
        surfaceContainer: _lightSurfaceContainer,
        surfaceContainerHigh: _lightSurfaceHigh,
        surfaceContainerHighest: _lightSurfaceHighest,
      );
    }
    return base.copyWith(
      primary: _darkPrimary,
      onPrimary: const Color(0xFF10194A),
      primaryContainer: _darkPrimaryContainer,
      onPrimaryContainer: _darkOnPrimaryContainer,
      surface: _darkSurface,
      onSurface: _darkOnSurface,
      onSurfaceVariant: _darkOnSurfaceVariant,
      outline: _darkOutline,
      outlineVariant: _darkOutlineVariant,
      surfaceDim: _darkSurfaceDim,
      surfaceBright: _darkSurfaceHighest,
      surfaceContainerLowest: _darkCanvas,
      surfaceContainerLow: _darkSurfaceLow,
      surfaceContainer: _darkSurfaceContainer,
      surfaceContainerHigh: _darkSurfaceHigh,
      surfaceContainerHighest: _darkSurfaceHighest,
    );
  }

  /// 移动端字阶：整体比 M3 默认小半号，标题靠字重拉开层级
  static TextTheme _textTheme(TextTheme base, ColorScheme cs) {
    TextStyle? s(
      TextStyle? t, {
      required double size,
      double? height,
      FontWeight? weight,
      Color? color,
    }) {
      return t?.copyWith(
        fontSize: size,
        height: height,
        fontWeight: weight,
        letterSpacing: 0,
        color: color ?? cs.onSurface,
      );
    }

    return base.copyWith(
      headlineSmall: s(base.headlineSmall,
          size: 22, height: 1.25, weight: FontWeight.w700),
      titleLarge: s(base.titleLarge,
          size: 19, height: 1.25, weight: FontWeight.w700),
      titleMedium: s(base.titleMedium,
          size: 15, height: 1.3, weight: FontWeight.w600),
      titleSmall: s(base.titleSmall,
          size: 13, height: 1.3, weight: FontWeight.w600),
      bodyLarge: s(base.bodyLarge, size: 14.5, height: 1.5),
      bodyMedium: s(base.bodyMedium, size: 13, height: 1.45),
      bodySmall: s(base.bodySmall,
          size: 11.5, height: 1.35, color: cs.onSurfaceVariant),
      labelLarge: s(base.labelLarge,
          size: 13, height: 1.2, weight: FontWeight.w600),
      labelMedium: s(base.labelMedium,
          size: 11.5, height: 1.2, weight: FontWeight.w500, color: cs.onSurfaceVariant),
      labelSmall: s(base.labelSmall,
          size: 10.5, height: 1.2, weight: FontWeight.w500, color: cs.onSurfaceVariant),
    );
  }
}

/// 设计 token：圆角 / 间距（页面直接用这几个数，别再各写一套）
class AppRadius {
  static const double card = 16;
  static const double field = 20;
  static const double chip = 8;
  static const double button = 12;
  static const double popup = 14;
  static const double dialog = 20;
  static const double snackbar = 12;
  static const double fab = 16;
}

/// 统一卡片规格（PLAN §4.7）
class CardSpec {
  static const double radius = AppRadius.card;
  static const double gap = 12;
  static const double pageMargin = 16;
  static const double innerPadding = 14;
}

/// 主题扩展：页面底色与语义色（成功 / 警告），随深浅色自动切换
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.canvas,
    required this.success,
    required this.warning,
  });

  static const AppPalette light = AppPalette(
    canvas: AppTheme._lightCanvas,
    success: AppTheme._lightSuccess,
    warning: AppTheme._lightWarning,
  );

  final Color canvas;
  final Color success;
  final Color warning;

  @override
  AppPalette copyWith({Color? canvas, Color? success, Color? warning}) {
    return AppPalette(
      canvas: canvas ?? this.canvas,
      success: success ?? this.success,
      warning: warning ?? this.warning,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
    );
  }
}
