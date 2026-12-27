import 'package:code_proxy/model/proxy_client.dart';
import 'package:code_proxy/page/setting/client_settings_tab.dart';
import 'package:code_proxy/service/claude_code_setting_service.dart';
import 'package:code_proxy/service/proxy_server_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../support/memory_preferences.dart';
import '../../support/setting_view_model_factory.dart';

void main() {
  testWidgets('接入信息默认脱敏，可显隐 Key', (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final preferences = MemoryPreferences()..port = 9001;
    final viewModel = createSettingViewModel(
      proxy: _Proxy(),
      preferences: preferences,
    );
    await tester.pumpWidget(
      ShadApp(
        home: Scaffold(body: ClientSettingsTab(viewModel: viewModel)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('http://127.0.0.1:9001'), findsOneWidget);
    expect(find.text('local-t••••••••oken'), findsOneWidget);
    expect(find.text('local-test-token'), findsNothing);
    for (final client in [
      'Claude Code',
      'Claude Desktop',
      'Athena',
      'pi',
      'Raycast Agent',
      'Zed',
      '其他 Anthropic 兼容客户端：手动填写上方的 Base URL 与 API Key 即可接入。',
    ]) {
      expect(find.text(client), findsOneWidget);
    }
    expect(find.text('客户端归属标识'), findsNothing);
    expect(find.text('已开启'), findsNothing);
    expect(find.text('已停用'), findsNothing);
    expect(find.text('自动写入 ~/.claude/settings.json'), findsNothing);

    await tester.tap(find.byIcon(LucideIcons.eye));
    await tester.pumpAndSettle();
    expect(find.text('local-test-token'), findsOneWidget);

    await tester.tap(find.byIcon(LucideIcons.eyeClosed));
    await tester.pumpAndSettle();
    expect(find.text('local-t••••••••oken'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('URL Handler 从现有配置读取，切换后保存偏好并只同步 Claude Code', (tester) async {
    final preferences = MemoryPreferences();
    final proxy = _Proxy();
    final viewModel = createSettingViewModel(
      proxy: proxy,
      preferences: preferences,
      codeSettings: _CodeSettings(),
    );
    await viewModel.loadDeepLinkRegistration();
    await tester.pumpWidget(
      ShadApp(
        home: Scaffold(body: ClientSettingsTab(viewModel: viewModel)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Claude Code'));
    await tester.pumpAndSettle();

    final title = find.text('自动注册 URL Handler');
    final row = find.ancestor(of: title, matching: find.byType(InkWell)).first;
    final toggle = find.descendant(of: row, matching: find.byType(ShadSwitch));
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<ShadSwitch>(toggle).value, isFalse);
    expect(preferences.deepLinkRegistration, isNull);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(preferences.deepLinkRegistration, isTrue);
    await viewModel.loadDeepLinkRegistration();
    await tester.pumpAndSettle();
    expect(tester.widget<ShadSwitch>(toggle).value, isTrue);

    proxy.error = 'Claude Code 配置同步失败';
    await tester.tap(title);
    await tester.pumpAndSettle();
    expect(preferences.deepLinkRegistration, isFalse);
    expect(find.text('Claude Code 配置同步失败'), findsOneWidget);
    expect(proxy.clientSyncs, [
      ProxyClientId.claudeCode,
      ProxyClientId.claudeCode,
    ]);

    await viewModel.setClientEnabled(ProxyClientId.claudeCode, false);
    await tester.pumpAndSettle();
    expect(tester.widget<ShadSwitch>(toggle).onChanged, isNull);
  });

  testWidgets('客户端开关控制启用状态，重新开启和立即同步会触发同步', (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final preferences = MemoryPreferences();
    final proxy = _Proxy();
    final viewModel = createSettingViewModel(
      proxy: proxy,
      preferences: preferences,
      codeSettings: _CodeSettings(),
    );
    await tester.pumpWidget(
      ShadApp(
        home: Scaffold(body: ClientSettingsTab(viewModel: viewModel)),
      ),
    );
    await tester.pumpAndSettle();

    final piSwitch = find.byKey(const ValueKey('client-switch-pi'));
    await tester.ensureVisible(piSwitch);
    await tester.pumpAndSettle();
    await tester.tap(piSwitch);
    await tester.pumpAndSettle();
    expect(preferences.clientEnabled[ProxyClientId.pi], isFalse);
    expect(proxy.clientSyncs, isEmpty);
    expect(find.text('已停用 pi'), findsOneWidget);
    expect(find.textContaining('pi 接入已关闭'), findsNothing);
    final headerInkWell = tester.widget<InkWell>(
      find.ancestor(of: piSwitch, matching: find.byType(InkWell)).first,
    );
    expect(headerInkWell.mouseCursor, SystemMouseCursors.click);

    await tester.tap(piSwitch);
    await tester.pumpAndSettle();
    expect(preferences.clientEnabled[ProxyClientId.pi], isTrue);
    expect(proxy.clientSyncs, [ProxyClientId.pi]);
    expect(find.text('已开启 pi'), findsOneWidget);

    await tester.tap(find.text('Claude Code'));
    await tester.pumpAndSettle();
    final optionTitle = find.text('客户端归属标识');
    final optionInkWellFinder = find.ancestor(
      of: optionTitle,
      matching: find.byType(InkWell),
    );
    final optionInkWell = tester.widget<InkWell>(optionInkWellFinder.first);
    expect(optionInkWell.mouseCursor, SystemMouseCursors.click);
    final optionSwitch = find.descendant(
      of: optionInkWellFinder.first,
      matching: find.byType(ShadSwitch),
    );
    await tester.tap(optionSwitch);
    await tester.pumpAndSettle();
    expect(preferences.clientAttribution, isFalse);
    expect(find.text('客户端归属标识'), findsOneWidget);
    await tester.tap(find.text('Claude Code'));
    await tester.pumpAndSettle();
    expect(find.text('客户端归属标识'), findsNothing);

    final desktop = find.text('Claude Desktop');
    await tester.ensureVisible(desktop);
    await tester.pumpAndSettle();
    await tester.tap(desktop);
    await tester.pumpAndSettle();
    expect(find.text('Auto mode 服务端检查'), findsOneWidget);

    proxy.error = 'Claude Desktop 配置同步失败';
    final syncButtons = find.text('立即同步');
    await tester.ensureVisible(syncButtons.first);
    await tester.pumpAndSettle();
    await tester.tap(syncButtons.first);
    await tester.pumpAndSettle();
    expect(proxy.clientSyncs, [ProxyClientId.pi, ProxyClientId.claudeDesktop]);
    expect(find.text('Claude Desktop 配置同步失败'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _CodeSettings extends Fake implements ClaudeCodeSettingService {
  @override
  Future<bool> readDeepLinkRegistration() async => false;

  @override
  Future<void> updateProxySetting({
    String? authToken,
    int? port,
    bool? backgroundDataCollection,
  }) async {}
}

class _Proxy extends Fake implements ProxyServerController {
  final clientSyncs = <ProxyClientId>[];
  String? error;
  @override
  Future<String?> syncClient(ProxyClientId client) async {
    clientSyncs.add(client);
    return error;
  }
}
