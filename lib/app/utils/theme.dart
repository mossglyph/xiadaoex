import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/services/font_pack.dart';
import '../data/services/settings.dart';
import '../utils/extensions.dart';
import '../utils/responsive.dart';

abstract class AppTheme {
  static final Color primaryColorLight = Colors.red.shade300;

  static final Color primaryColorDark = Colors.grey.shade700;

  /// 白天在白底上读得清的霞岛红。顶栏和实底按钮仍用浅一档的
  /// primaryColorLight，文字按钮和弹窗标题用这一档，避免粉红字贴白底。
  static final Color accentColorLight = Colors.red.shade700;

  /// 夜间在深灰底上读得清的霞岛红，和开关、快捷键速查里用的红一致。
  static final Color accentColorDark = Colors.red.shade300;

  /// 弹窗圆角。应用里卡片和浮层多在 8 到 10 之间，弹窗取 10，
  /// 不再用以前偏圆的 14。
  static const double dialogRadius = 10.0;

  /// 按钮圆角，和弹窗同属一套收角，不用胶囊形。
  static const double buttonRadius = 8.0;

  static final Color colorDark = Colors.blueGrey.shade200;

  static const Color overlayBackgroundColor = Color(0x80303030);

  static const Color linkTextColor = Color(0xff0077dd);

  static const Color iconColor = Color(0xff898989);

  static final Color editPostFilledColorLight = Colors.grey.shade200;

  static const Color editPostFilledColorDark = Color(0xff4d4d4d);

  static const Color headerColor = Colors.grey;

  //static const Color cardColorLight = Colors.white;

  //static const Color cardColorDark = Color(0xff424242);

  // 这几个颜色按当前主题亮度取，必须传 context 走 Theme.of，
  // 这样系统深浅色切换时用到的界面会跟着主题重建。
  // 不能用全局的深浅色判断再缓存结果：主题过渡动画的中间帧
  // 颜色是插值出来的，一旦被缓存就会一直停在半深不浅的状态。
  static Color specialTextColorOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? AppTheme.colorDark
          : AppTheme.primaryColorLight;

  static Color textColorOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? AppTheme.colorDark
          : Colors.black;

  static Color highlightColorOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? Colors.white
          : AppTheme.primaryColorLight;

  static Color inactiveSettingColorOf(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? const Color(0xff848284)
          : Colors.grey;

  /// 字体包下载后注册的正文字体族。
  static const String defaultFontFamily = 'Noto Sans SC';

  /// 字体包里的颜文字兜底字体族。
  static const String fontPackFallbackFamily = 'Go Noto CJKCore';

  /// 随包内置的生僻符号小字体，永远在回退链末尾，
  /// 系统字体模式下颜文字也不缺字。
  static const List<String> bundledFallbackFamilies = [
    'Noto Sans Canadian Aboriginal',
    'Noto Sans Thai',
    'Noto Sans Tagbanwa',
    'Noto Sans Batak',
  ];

  static bool get _useFontPack =>
      SettingsService.isFixMissingFont && FontPackService.instance.isLoaded;

  static String? get fontFamily => _useFontPack ? defaultFontFamily : null;

  static List<String> get fontFamilyFallback => [
        if (_useFontPack) fontPackFallbackFamily,
        ...bundledFallbackFamilies,
      ];

  static TextTheme _buildBaseTextTheme() {
    final base = (Typography.material2018(platform: defaultTargetPlatform).black)
        .apply(
      fontFamily: fontFamily,
      fontFamilyFallback: fontFamilyFallback,
    );
    if (!SettingsService.isLargeScreenDevice) {
      return base;
    }
    return base.copyWith(
      titleLarge: base.titleLarge?.copyWith(fontSize: 20.0),
      titleMedium: base.titleMedium?.copyWith(fontSize: 16.5),
      titleSmall: base.titleSmall?.copyWith(fontSize: 15.0),
      bodyLarge: base.bodyLarge?.copyWith(fontSize: 16.0),
      bodyMedium: base.bodyMedium?.copyWith(fontSize: 15.0),
      bodySmall: base.bodySmall?.copyWith(fontSize: 13.0),
      labelLarge: base.labelLarge?.copyWith(fontSize: 15.0),
    );
  }

  // 字体包下载完成后字体族会变，主题每次取都重建，不缓存。
  static TextTheme get textTheme => _buildBaseTextTheme();

  static TextTheme get textThemeLight => textTheme;

  static TextTheme get textThemeDark =>
      textTheme.apply(displayColor: colorDark, bodyColor: colorDark);

  static const Curve slideCurve = Curves.easeOutQuart;

  static const TextStyle boldRed =
      TextStyle(color: Colors.red, fontWeight: FontWeight.bold);

  static TextStyle? _postHeaderTextStyle;
  static StrutStyle? _postHeaderStrutStyle;
  static TextStyle? _postContentTextStyle;
  static StrutStyle? _postContentStrutStyle;
  static TextStyle? _boldRedPostContentTextStyle;
  static StrutStyle? _boldRedPostContentStrutStyle;
  static FontWeight? _postContentBoldFontWeight;

  /// 初始化或刷新串首与串内容的全局缓存样式（支持大屏默认初始化及字体设置页免重启即时生效）
  static void updatePostTextStyles() {
    final settings = SettingsService.to;
    _postHeaderTextStyle =
        settings.postHeaderTextStyle().apply(color: headerColor);
    _postHeaderStrutStyle = StrutStyle.fromTextStyle(_postHeaderTextStyle!);
    _postContentTextStyle = settings.postContentTextStyle();
    _postContentStrutStyle = StrutStyle.fromTextStyle(_postContentTextStyle!);
    _boldRedPostContentTextStyle =
        settings.postContentTextStyle(AppTheme.boldRed);
    _boldRedPostContentStrutStyle =
        StrutStyle.fromTextStyle(_boldRedPostContentTextStyle!);
    _postContentBoldFontWeight = (_postContentTextStyle!.fontWeight != null &&
            _postContentTextStyle!.fontWeight!.toInt() >
                FontWeight.bold.toInt())
        ? _postContentTextStyle!.fontWeight!
        : FontWeight.bold;
  }

  static TextStyle get postHeaderTextStyle {
    if (_postHeaderTextStyle == null) updatePostTextStyles();
    return _postHeaderTextStyle!;
  }

  static StrutStyle get postHeaderStrutStyle {
    if (_postHeaderStrutStyle == null) updatePostTextStyles();
    return _postHeaderStrutStyle!;
  }

  static TextStyle get postContentTextStyle {
    if (_postContentTextStyle == null) updatePostTextStyles();
    return _postContentTextStyle!;
  }

  static StrutStyle get postContentStrutStyle {
    if (_postContentStrutStyle == null) updatePostTextStyles();
    return _postContentStrutStyle!;
  }

  static TextStyle get boldRedPostContentTextStyle {
    if (_boldRedPostContentTextStyle == null) updatePostTextStyles();
    return _boldRedPostContentTextStyle!;
  }

  static StrutStyle get boldRedPostContentStrutStyle {
    if (_boldRedPostContentStrutStyle == null) updatePostTextStyles();
    return _boldRedPostContentStrutStyle!;
  }

  static FontWeight get postContentBoldFontWeight {
    if (_postContentBoldFontWeight == null) updatePostTextStyles();
    return _postContentBoldFontWeight!;
  }

  static final InputDecorationTheme lightInputDecorationTheme =
      InputDecorationTheme(
    focusedBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: AppTheme.primaryColorLight)),
    border: UnderlineInputBorder(
        borderSide: BorderSide(color: AppTheme.primaryColorLight)),
    floatingLabelStyle: TextStyle(color: AppTheme.primaryColorLight),
  );

  static final InputDecorationTheme darkInputDecorationTheme =
      InputDecorationTheme(
    focusedBorder:
        UnderlineInputBorder(borderSide: BorderSide(color: AppTheme.colorDark)),
    border:
        UnderlineInputBorder(borderSide: BorderSide(color: AppTheme.colorDark)),
    floatingLabelStyle: TextStyle(color: AppTheme.colorDark),
  );

  static const TextStyle _buttonTextStyle = TextStyle(
    fontSize: 15.0,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.0,
  );

  static final RoundedRectangleBorder _buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(buttonRadius),
  );

  /// 文字按钮只承担次要动作，颜色用读得清的那档霞岛红，
  /// 按下和悬停的底色也从同一个颜色里出，不再借默认的灰。
  static ButtonStyle _textButtonStyle({
    required Color foreground,
    required Color disabledForeground,
  }) =>
      ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? disabledForeground
              : foreground,
        ),
        overlayColor: _ButtonDefaultOverlay(foreground),
        textStyle: ButtonStyleButton.allOrNull(_buttonTextStyle),
        padding: ButtonStyleButton.allOrNull(
          const EdgeInsets.symmetric(horizontal: 14.0, vertical: 10.0),
        ),
        minimumSize: ButtonStyleButton.allOrNull(const Size(64.0, 40.0)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: ButtonStyleButton.allOrNull(_buttonShape),
      );

  /// 实底按钮是弹窗和表单里的主动作。白天是顶栏同色的红底白字，
  /// 夜间是顶栏同色的灰底浅字，高度和圆角与描边按钮完全一致。
  static ButtonStyle _elevatedButtonStyle({
    required Color background,
    required Color foreground,
    required Color disabledBackground,
    required Color disabledForeground,
  }) =>
      ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? disabledBackground
              : background,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? disabledForeground
              : foreground,
        ),
        overlayColor: _ButtonDefaultOverlay(foreground),
        elevation: ButtonStyleButton.allOrNull(0.0),
        shadowColor: ButtonStyleButton.allOrNull(Colors.transparent),
        surfaceTintColor: ButtonStyleButton.allOrNull(Colors.transparent),
        textStyle: ButtonStyleButton.allOrNull(_buttonTextStyle),
        padding: ButtonStyleButton.allOrNull(
          const EdgeInsets.symmetric(horizontal: 18.0, vertical: 10.0),
        ),
        minimumSize: ButtonStyleButton.allOrNull(const Size(72.0, 40.0)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: ButtonStyleButton.allOrNull(_buttonShape),
      );

  /// 描边按钮承担取消这类中性动作。边框和文字都走中性灰，
  /// 这样一排按钮里只有主动作带霞岛的红或灰底，一眼能分清。
  static ButtonStyle _outlinedButtonStyle({
    required Color foreground,
    required Color border,
    required Color disabledForeground,
    required Color disabledBorder,
  }) =>
      ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? disabledForeground
              : foreground,
        ),
        backgroundColor: ButtonStyleButton.allOrNull(Colors.transparent),
        overlayColor: _ButtonDefaultOverlay(foreground),
        side: WidgetStateProperty.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.disabled)
                ? disabledBorder
                : border,
          ),
        ),
        textStyle: ButtonStyleButton.allOrNull(_buttonTextStyle),
        padding: ButtonStyleButton.allOrNull(
          const EdgeInsets.symmetric(horizontal: 16.0, vertical: 10.0),
        ),
        minimumSize: ButtonStyleButton.allOrNull(const Size(72.0, 40.0)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: ButtonStyleButton.allOrNull(_buttonShape),
      );

  /// 图标按钮统一热区和圆角。以前没有主题，各处都是默认的 48 热区，
  /// 和 40 高的文字按钮摆在一起大小不一。
  static final ButtonStyle _iconButtonStyle = ButtonStyle(
    minimumSize: ButtonStyleButton.allOrNull(const Size(40.0, 40.0)),
    padding: ButtonStyleButton.allOrNull(const EdgeInsets.all(8.0)),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    shape: ButtonStyleButton.allOrNull(_buttonShape),
  );

  /// 所有弹窗共用这一份定义：整体宽度封顶、左右留白固定、
  /// 标题和正文的字号行高统一。长文本弹窗在调用处单独放宽上限，
  /// 其余确认、输入和菜单弹窗都收在普通档里。
  static DialogThemeData _dialogTheme({
    required Color background,
    required Color border,
    required Color titleColor,
    required Color contentColor,
  }) =>
      DialogThemeData(
        backgroundColor: background,
        elevation: 8.0,
        shadowColor: Colors.black.withValues(alpha: 0.18),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(dialogRadius),
          side: BorderSide(color: border),
        ),
        clipBehavior: Clip.antiAlias,
        insetPadding:
            const EdgeInsets.symmetric(horizontal: 40.0, vertical: 24.0),
        constraints: const BoxConstraints(
          minWidth: 272.0,
          maxWidth: AppResponsive.dialogMaxWidth,
        ),
        titleTextStyle: TextStyle(
          color: titleColor,
          fontSize: 17.0,
          fontWeight: FontWeight.w700,
          height: 1.3,
        ),
        contentTextStyle: TextStyle(
          color: contentColor,
          fontSize: 15.0,
          height: 1.45,
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16.0, 4.0, 16.0, 14.0),
      );

  static ThemeData get theme => ThemeData(
    useMaterial3: false,
    brightness: Brightness.light,
    primaryColor: primaryColorLight,
    colorScheme: ColorScheme.light(
        primary: primaryColorLight,
        secondary: primaryColorLight,
        onPrimary: Colors.white,
        onSurface: Colors.black,
        onSecondary: Colors.white),
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    appBarTheme: AppBarTheme(
      backgroundColor: primaryColorLight,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: primaryColorLight,
        statusBarIconBrightness: Brightness.light,
        systemStatusBarContrastEnforced: false,
      ),
    ),
    progressIndicatorTheme:
        ProgressIndicatorThemeData(color: primaryColorLight),
    textButtonTheme: TextButtonThemeData(
        style: _textButtonStyle(
            foreground: accentColorLight,
            disabledForeground: Colors.grey.shade400)),
    elevatedButtonTheme: ElevatedButtonThemeData(
        style: _elevatedButtonStyle(
            background: primaryColorLight,
            foreground: Colors.white,
            disabledBackground: Colors.grey.shade200,
            disabledForeground: Colors.grey.shade500)),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: _outlinedButtonStyle(
            foreground: Colors.grey.shade700,
            border: Colors.grey.shade300,
            disabledForeground: Colors.grey.shade400,
            disabledBorder: Colors.grey.shade200)),
    iconButtonTheme: IconButtonThemeData(style: _iconButtonStyle),
    chipTheme: ChipThemeData(
        backgroundColor: Colors.transparent,
        selectedColor: primaryColorLight.withValues(alpha: 0.28),
        disabledColor: Colors.grey.shade200,
        labelStyle: const TextStyle(color: Colors.black87, fontSize: 14.0),
        labelPadding: EdgeInsets.zero,
        padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 4.0),
        pressElevation: 0.0,
        side: BorderSide(color: Colors.grey.shade300),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(buttonRadius))),
    segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
            foregroundColor: WidgetStateProperty.resolveWith((states) =>
                states.contains(WidgetState.selected)
                    ? accentColorLight
                    : Colors.grey.shade700),
            backgroundColor: WidgetStateProperty.resolveWith((states) =>
                states.contains(WidgetState.selected)
                    ? primaryColorLight.withValues(alpha: 0.28)
                    : Colors.transparent),
            side: ButtonStyleButton.allOrNull(
                BorderSide(color: Colors.grey.shade300)),
            shape: ButtonStyleButton.allOrNull(_buttonShape),
            textStyle: ButtonStyleButton.allOrNull(
                const TextStyle(fontSize: 14.0, fontWeight: FontWeight.w600)))),
    inputDecorationTheme: lightInputDecorationTheme,
    dropdownMenuTheme:
        DropdownMenuThemeData(inputDecorationTheme: lightInputDecorationTheme),
    textSelectionTheme: TextSelectionThemeData(
        cursorColor: AppTheme.primaryColorLight,
        selectionColor: AppTheme.primaryColorLight.withValues(alpha: 0.35),
        selectionHandleColor: AppTheme.primaryColorLight),
    iconTheme: const IconThemeData(color: iconColor),
    switchTheme: SwitchThemeData(
        thumbColor: _SwitchColor(AppTheme.primaryColorLight),
        trackColor: _SwitchColor(AppTheme.primaryColorLight.withValues(alpha: 0.5))),
    checkboxTheme: CheckboxThemeData(
        fillColor: _CheckboxFillColor(primaryColorLight),
        checkColor: WidgetStateColor.resolveWith((states) => Colors.white),
        side: BorderSide(color: primaryColorLight, width: 2.0)),
    bottomNavigationBarTheme: BottomNavigationBarThemeData(
        selectedItemColor: primaryColorLight,
        unselectedItemColor: Colors.grey,
        selectedLabelStyle:
            const TextStyle(fontSize: 16.0, fontWeight: FontWeight.bold),
        unselectedLabelStyle: const TextStyle(fontSize: 14.0)),
    dialogTheme: _dialogTheme(
      background: Colors.white,
      border: const Color(0x1f000000),
      titleColor: accentColorLight,
      contentColor: Colors.black87,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Colors.white,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
          side: const BorderSide(color: Color(0x1f000000))),
      elevation: 8.0,
      menuPadding: const EdgeInsets.symmetric(vertical: 4.0),
      textStyle: const TextStyle(color: Colors.black87, fontSize: 15.0),
    ),
    textTheme: textThemeLight,
    tabBarTheme: TabBarThemeData(indicatorColor: primaryColorLight),
  );

  static ThemeData get darkTheme => ThemeData(
    useMaterial3: false,
    brightness: Brightness.dark,
    primaryColor: primaryColorDark,
    colorScheme: ColorScheme.dark(
        primary: primaryColorDark,
        secondary: primaryColorDark,
        onPrimary: colorDark,
        onSurface: colorDark,
        onSecondary: colorDark),
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    appBarTheme: AppBarTheme(
      backgroundColor: primaryColorDark,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: primaryColorDark,
        statusBarIconBrightness: Brightness.light,
        systemStatusBarContrastEnforced: false,
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: primaryColorDark),
    textButtonTheme: TextButtonThemeData(
        style: _textButtonStyle(
            foreground: accentColorDark,
            disabledForeground: Colors.grey.shade600)),
    elevatedButtonTheme: ElevatedButtonThemeData(
        style: _elevatedButtonStyle(
            background: primaryColorDark,
            foreground: colorDark,
            disabledBackground: Colors.grey.shade800,
            disabledForeground: Colors.grey.shade600)),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: _outlinedButtonStyle(
            foreground: colorDark,
            border: Colors.grey.shade600,
            disabledForeground: Colors.grey.shade600,
            disabledBorder: Colors.grey.shade800)),
    iconButtonTheme: IconButtonThemeData(style: _iconButtonStyle),
    chipTheme: ChipThemeData(
        backgroundColor: Colors.transparent,
        selectedColor: primaryColorLight.withValues(alpha: 0.28),
        disabledColor: Colors.grey.shade800,
        labelStyle: TextStyle(color: colorDark, fontSize: 14.0),
        labelPadding: EdgeInsets.zero,
        padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 4.0),
        pressElevation: 0.0,
        side: BorderSide(color: Colors.grey.shade600),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(buttonRadius))),
    segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
            foregroundColor: WidgetStateProperty.resolveWith((states) =>
                states.contains(WidgetState.selected)
                    ? accentColorDark
                    : colorDark),
            backgroundColor: WidgetStateProperty.resolveWith((states) =>
                states.contains(WidgetState.selected)
                    ? primaryColorLight.withValues(alpha: 0.28)
                    : Colors.transparent),
            side: ButtonStyleButton.allOrNull(
                BorderSide(color: Colors.grey.shade600)),
            shape: ButtonStyleButton.allOrNull(_buttonShape),
            textStyle: ButtonStyleButton.allOrNull(
                const TextStyle(fontSize: 14.0, fontWeight: FontWeight.w600)))),
    inputDecorationTheme: darkInputDecorationTheme,
    dropdownMenuTheme:
        DropdownMenuThemeData(inputDecorationTheme: darkInputDecorationTheme),
    textSelectionTheme: TextSelectionThemeData(
        cursorColor: Colors.white,
        selectionColor: Colors.white.withValues(alpha: 0.28),
        selectionHandleColor: Colors.white),
    iconTheme: const IconThemeData(color: iconColor),
    switchTheme: SwitchThemeData(
        thumbColor: _SwitchColor(AppTheme.primaryColorLight),
        trackColor: _SwitchColor(AppTheme.primaryColorLight.withValues(alpha: 0.5))),
    checkboxTheme: CheckboxThemeData(
        fillColor: _CheckboxFillColor(Colors.white),
        checkColor: WidgetStateColor.resolveWith((states) => Colors.black),
        side: const BorderSide(color: Colors.white, width: 2.0)),
    bottomNavigationBarTheme: BottomNavigationBarThemeData(
        selectedItemColor: Colors.grey,
        unselectedItemColor: primaryColorDark,
        selectedLabelStyle:
            const TextStyle(fontSize: 16.0, fontWeight: FontWeight.bold),
        unselectedLabelStyle: const TextStyle(fontSize: 14.0)),
    dialogTheme: _dialogTheme(
      background: const Color(0xff303030),
      border: const Color(0x1fffffff),
      titleColor: colorDark,
      contentColor: colorDark,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: const Color(0xff303030),
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(buttonRadius),
          side: const BorderSide(color: Color(0x1fffffff))),
      elevation: 8.0,
      menuPadding: const EdgeInsets.symmetric(vertical: 4.0),
      textStyle: TextStyle(color: colorDark, fontSize: 15.0),
    ),
    textTheme: textThemeDark,
    tabBarTheme: const TabBarThemeData(indicatorColor: Colors.white),
  );
}

class _ButtonDefaultOverlay extends WidgetStateProperty<Color?> {
  final Color color;

  _ButtonDefaultOverlay(this.color);

  @override
  Color? resolve(Set<WidgetState> states) {
    if (states.contains(WidgetState.hovered)) {
      return color.withValues(alpha: 0.04);
    }
    if (states.contains(WidgetState.focused) ||
        states.contains(WidgetState.pressed)) {
      return color.withValues(alpha: 0.12);
    }
    return null;
  }
}

class _CheckboxFillColor extends WidgetStateProperty<Color?> {
  final Color color;

  _CheckboxFillColor(this.color);

  @override
  Color? resolve(Set<WidgetState> states) => states
          .contains(WidgetState.disabled)
      ? Colors.grey.shade400
      : (states.contains(WidgetState.selected) ? color : Colors.transparent);
}

class _SwitchColor extends WidgetStateProperty<Color?> {
  final Color color;

  _SwitchColor(this.color);

  @override
  Color? resolve(Set<WidgetState> states) =>
      states.contains(WidgetState.selected) ? color : null;
}
