import 'dart:convert';
import 'dart:io';

import 'package:code_proxy/service/raycast_agent_setting_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  late Directory root;
  late RaycastAgentSettingService service;
  late File file;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('raycast-settings-test-');
    root = Directory(p.join(temp.path, 'com.raycast.agents'));
    await root.create(recursive: true);
    service = RaycastAgentSettingService(rootDirectory: root.path);
    file = File(service.settingsPath!);
    await file.writeAsString(
      jsonEncode({
        'settingsDefaultsVersion': 6,
        'settings': {
          'appearance': 'system',
          'claudeApiKeyBaseUrl': 'https://api.anthropic.com',
          'claudeSubscriptionAuthMethod': 'api-key',
        },
      }),
    );
    if (!Platform.isWindows) {
      await Process.run('/bin/chmod', ['600', file.path]);
    }
  });
  tearDown(() => temp.delete(recursive: true));

  Future<void> update({int port = 9001}) =>
      service.updateProxySetting(port: port);
  Future<Map<String, dynamic>> read() async =>
      jsonDecode(await file.readAsString()) as Map<String, dynamic>;
  Future<Map<String, dynamic>> settings() async =>
      (await read())['settings'] as Map<String, dynamic>;

  test('missing harness.json is skipped without creating files', () async {
    await file.delete();
    await update();
    expect(await file.exists(), isFalse);
  });

  test('writes base url and preserves other settings', () async {
    await update();
    final raw = await read();
    expect(raw['settingsDefaultsVersion'], 6);
    final s = await settings();
    expect(s['claudeApiKeyBaseUrl'], 'http://127.0.0.1:9001');
    expect(s['appearance'], 'system');
    expect(s['claudeSubscriptionAuthMethod'], 'api-key');
    if (!Platform.isWindows) expect((await file.stat()).mode & 0x1ff, 0x180);
  });

  test('unchanged base url does not rewrite the file', () async {
    await update(port: 9001);
    final content = '  ${await file.readAsString()}';
    await file.writeAsString(content);
    await update(port: 9001);
    expect(await file.readAsString(), content);
    await update(port: 9002);
    expect((await settings())['claudeApiKeyBaseUrl'], 'http://127.0.0.1:9002');
  });

  test('missing settings object is created', () async {
    await file.writeAsString(jsonEncode({'settingsDefaultsVersion': 6}));
    await update();
    final raw = await read();
    expect(raw['settingsDefaultsVersion'], 6);
    expect(
      (raw['settings'] as Map)['claudeApiKeyBaseUrl'],
      'http://127.0.0.1:9001',
    );
  });

  test('invalid JSON or settings structure preserves original bytes', () async {
    for (final content in ['{"settings": [', '[]', '{"settings": []}']) {
      await file.writeAsString(content);
      await expectLater(update(), throwsA(isA<FormatException>()));
      expect(await file.readAsString(), content);
    }
    // 失败的操作必须释放串行队列。
    await file.writeAsString('{}');
    await update();
    expect((await settings())['claudeApiKeyBaseUrl'], 'http://127.0.0.1:9001');
  });

  test('concurrent updates commit complete configurations in order', () async {
    await Future.wait(List.generate(5, (i) => update(port: 9000 + i)));
    expect((await settings())['claudeApiKeyBaseUrl'], 'http://127.0.0.1:9004');
  });
}
