import 'dart:io';

import 'package:code_proxy/util/logger_util.dart';
import 'package:code_proxy/util/window_util.dart';
import 'package:tray_manager/tray_manager.dart';

/// 系统托盘图标。
///
/// 使用 tray_manager 0.8 的 native API（而非 `legacy.dart`）：旧兼容层只是
/// 过渡桥接，类上已标 `@Deprecated` 并计划移除。0.8 起底层换成 nativeapi，
/// Linux 托盘改用 StatusNotifierItem over D-Bus，不再链接
/// `libayatana-appindicator3`，也就不会再被 GCC 的 `-Werror` 卡在
/// `app_indicator_new` 这个弃用告警上。
class TrayUtil {
  static final TrayUtil instance = TrayUtil._();

  TrayUtil._();

  /// 必须一直持有：TrayIcon 被 GC 时会释放原生句柄，图标随之消失。
  /// 同理 Menu 要留着，将来改菜单时还要用。
  // ignore: unused_field
  TrayIcon? _trayIcon;
  // ignore: unused_field
  Menu? _menu;

  Future<void> ensureInitialized() async {
    try {
      final trayIcon = TrayIcon.create();
      if (trayIcon == null) {
        LoggerUtil.instance.w('无法创建托盘图标');
        return;
      }
      _trayIcon = trayIcon;

      trayIcon.addListener(_onTrayIconEvent);
      _setContextMenu(trayIcon);
      await _setTrayIcon(trayIcon);
    } catch (e, stackTrace) {
      LoggerUtil.instance.e(e, stackTrace: stackTrace);
    }
  }

  void _onTrayIconEvent(TrayIconEvent event) {
    switch (event) {
      case TrayIconClickedEvent():
        WindowUtil.instance.show();
      // Linux 不派发托盘图标点击：面板自己接管并展开已导出的菜单。
      case TrayIconRightClickedEvent():
      case TrayIconDoubleClickedEvent():
        break;
    }
  }

  /// 菜单由原生层自动弹出（[_applyContextMenuTrigger]），应用不再手动调用
  /// `openContextMenu()`，省掉 0.5.x 时代 `bringAppToFront` 那个只能在
  /// Windows 上生效、且已没有替代参数的做法。
  void _setContextMenu(TrayIcon trayIcon) {
    final exitItem = MenuItem.createWithLabelAndType('退出', MenuItemType.normal);
    if (exitItem == null) {
      LoggerUtil.instance.w('无法创建托盘菜单项');
      return;
    }
    exitItem.addListener((event) {
      if (event is MenuItemClickedEvent) exit(0);
    });

    final menu = Menu.create();
    if (menu == null) {
      LoggerUtil.instance.w('无法创建托盘菜单');
      return;
    }
    menu.addItem(exitItem);

    _menu = menu;
    trayIcon.setContextMenu(menu);
    _applyContextMenuTrigger(trayIcon);
  }

  /// 右键点击时由原生层弹出菜单。
  ///
  /// 只有 Linux 需要显式设置：面板只在菜单已导出（ItemIsMenu / Menu 属性
  /// 非空）时才展示它，而原生默认的 [ContextMenuTrigger.none] 不会导出。
  /// macOS / Windows 由应用自己响应右键事件弹出，保持默认即可。
  void _applyContextMenuTrigger(TrayIcon trayIcon) {
    if (!Platform.isLinux) return;
    trayIcon.setContextMenuTrigger(ContextMenuTrigger.rightClicked);
  }

  Future<void> _setTrayIcon(TrayIcon trayIcon) async {
    final String iconPath;
    final bool isTemplate;
    if (Platform.isWindows) {
      iconPath = 'asset/tray_icon.ico';
      isTemplate = false;
    } else if (Platform.isMacOS) {
      iconPath = 'asset/tray_icon.png';
      // macOS 模板图：系统按菜单栏明暗自动反色。
      isTemplate = true;
    } else if (Platform.isLinux) {
      iconPath = 'asset/tray_icon.png';
      isTemplate = false;
    } else {
      LoggerUtil.instance.w('不支持的平台');
      return;
    }

    final icon = ImageAsset.fromAsset(iconPath);
    if (icon == null) {
      LoggerUtil.instance.w('无法加载托盘图标：$iconPath');
      return;
    }
    trayIcon.icon = icon;
    trayIcon.isIconTemplate = isTemplate;
    trayIcon.setTooltip('Code Proxy');
    trayIcon.setVisible(true);
  }
}
