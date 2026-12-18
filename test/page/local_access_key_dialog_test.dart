import 'package:code_proxy/page/setting/local_access_key_dialog.dart';
import 'package:code_proxy/service/proxy_server_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../support/memory_preferences.dart';
import '../support/setting_view_model_factory.dart';

class _Proxy extends Fake implements ProxyServerController {}

void main() {
  testWidgets('dialog masks the token and reveals it on demand', (
    tester,
  ) async {
    final preferences = MemoryPreferences()..port = 9001;
    final viewModel = createSettingViewModel(
      proxy: _Proxy(),
      preferences: preferences,
    );
    await tester.pumpWidget(
      ShadApp(
        home: Scaffold(body: LocalAccessKeyDialog(viewModel: viewModel)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('本地访问 Key'), findsOneWidget);
    expect(find.text('local-t••••••••oken'), findsOneWidget);
    expect(find.text('local-test-token'), findsNothing);
    expect(find.text('http://127.0.0.1:9001'), findsOneWidget);
    for (final client in [
      'Claude Code',
      'Claude Desktop',
      'Athena',
      'pi',
      'Raycast Agent',
      '其他 Anthropic 兼容客户端',
    ]) {
      expect(find.text(client), findsOneWidget);
    }

    await tester.tap(find.byIcon(LucideIcons.eye));
    await tester.pumpAndSettle();
    expect(find.text('local-test-token'), findsOneWidget);

    await tester.tap(find.byIcon(LucideIcons.eyeClosed));
    await tester.pumpAndSettle();
    expect(find.text('local-t••••••••oken'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
