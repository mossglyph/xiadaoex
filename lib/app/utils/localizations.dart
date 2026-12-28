import 'package:cupertino_ui/cupertino_ui.dart' as cui;
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:material_ui/material_ui.dart' as mui;

/// 全应用本地化代理。
///
/// pro_image_editor 14 基于 material_ui / cupertino_ui，它的
/// AppBar、底部弹层（如线宽滑杆）需要 material_ui 版的
/// MaterialLocalizations；只给 flutter_localizations 的版本时
/// 弹层打不开，线宽按钮点了没反应。所以两套都要注册。
const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
  mui.GlobalMaterialLocalizations.delegate,
  cui.GlobalCupertinoLocalizations.delegate,
];
