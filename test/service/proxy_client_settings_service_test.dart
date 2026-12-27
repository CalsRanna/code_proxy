import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:code_proxy/model/default_model_config.dart';
import 'package:code_proxy/model/proxy_client.dart';
import 'package:code_proxy/service/athena_setting_service.dart';
import 'package:code_proxy/service/claude_code_setting_service.dart';
import 'package:code_proxy/service/claude_desktop_setting_service.dart';
import 'package:code_proxy/service/pi_setting_service.dart';
import 'package:code_proxy/service/proxy_client_settings_service.dart';
import 'package:code_proxy/service/raycast_agent_setting_service.dart';
import 'package:code_proxy/service/zed_setting_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/memory_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  late Directory dir;
  late File codeFile;
  late File desktopFile;
  late _DesktopSettings desktop;
  late ProxyClientSettingsService service;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('proxy-client-settings-test');
    codeFile = File('${dir.path}/code.json');
    desktopFile = File('${dir.path}/desktop.json');
    await codeFile.writeAsString('original code');
    desktop = _DesktopSettings(desktopFile);
    service = ProxyClientSettingsService(
      code: _CodeSettings(codeFile),
      desktop: desktop,
    );
  });
  tearDown(() => dir.delete(recursive: true));

  test('事务回滚结束后才允许独立配置更新，避免覆盖新配置', () async {
    await codeFile.writeAsString('{}');
    final code = ClaudeCodeSettingService(settingsPath: codeFile.path);
    service = ProxyClientSettingsService(code: code, desktop: desktop);
    desktop.fail = true;
    desktop.barrier = Completer<void>();
    final failed = expectLater(
      service.update(authToken: 'old', port: 9000),
      throwsStateError,
    );
    await desktop.entered.future;
    final later = code.updateProxySetting(authToken: 'new', port: 9001);
    await Future<void>.delayed(Duration.zero);
    expect(
      jsonDecode(await codeFile.readAsString())['env']['ANTHROPIC_AUTH_TOKEN'],
      'old',
    );
    desktop.barrier!.complete();
    await failed;
    await later;
    final json = jsonDecode(await codeFile.readAsString());
    expect(json['env']['ANTHROPIC_AUTH_TOKEN'], 'new');
    expect(json['env']['ANTHROPIC_BASE_URL'], 'http://127.0.0.1:9001');
    expect(await desktopFile.exists(), isFalse);
  });

  test(
    'successful update publishes the same credentials and port to both clients',
    () async {
      await service.update(authToken: 'test-token', port: 9001);
      expect(await codeFile.readAsString(), 'test-token:9001');
      expect(await desktopFile.readAsString(), 'test-token:9001');
    },
  );

  test(
    'partial failure restores existing files and removes newly created files',
    () async {
      desktop.fail = true;
      await expectLater(
        service.update(authToken: 'test-token', port: 9001),
        throwsStateError,
      );
      expect(await codeFile.readAsString(), 'original code');
      expect(await desktopFile.exists(), isFalse);
    },
  );

  test(
    'Athena receives the same actual port and token after Claude commits',
    () async {
      final root = Directory('${dir.path}/.athena');
      await root.create();
      final athena = AthenaSettingService(
        rootDirectory: root.path,
        readModelConfig: () => DefaultModelConfig.defaultConfig,
        getPricing: (_) => null,
      );
      service = ProxyClientSettingsService(
        code: _CodeSettings(codeFile),
        desktop: desktop,
        athena: athena,
      );
      await service.update(authToken: 'cp-shared', port: 9100);
      // YAML is checked by Athena's service tests; these unique values confirm wiring.
      final yaml = await File(athena.settingsPath).readAsString();
      expect(yaml, contains('http://127.0.0.1:9100/v1'));
      expect(yaml, contains('cp-shared'));
      expect(await codeFile.readAsString(), 'cp-shared:9100');
      expect(await desktopFile.readAsString(), 'cp-shared:9100');
    },
  );

  test(
    'Athena failure preserves its file, keeps Claude committed and reports warning',
    () async {
      final file = File('${dir.path}/.athena/providers/code-proxy.yaml');
      await file.parent.create(recursive: true);
      const content = 'apiKey: [cp-secret';
      await file.writeAsString(content);
      var warnings = 0;
      service = ProxyClientSettingsService(
        code: _CodeSettings(codeFile),
        desktop: desktop,
        athena: AthenaSettingService(rootDirectory: '${dir.path}/.athena'),
        onAthenaSyncFailed: () async {
          warnings++;
        },
      );
      await service.update(authToken: 'cp-shared', port: 9100);
      expect(await file.readAsString(), content);
      expect(await codeFile.readAsString(), 'cp-shared:9100');
      expect(await desktopFile.readAsString(), 'cp-shared:9100');
      expect(warnings, 1);
      final error = await service.updateAthena(
        authToken: 'cp-shared',
        port: 9100,
      );
      expect(error, contains('Athena 配置同步失败'));
      expect(error, isNot(contains('cp-secret')));
    },
  );

  test('Claude failure rolls back before any Athena write', () async {
    final root = Directory('${dir.path}/.athena');
    await root.create();
    final athena = AthenaSettingService(
      rootDirectory: root.path,
      readModelConfig: () => DefaultModelConfig.defaultConfig,
    );
    desktop.fail = true;
    service = ProxyClientSettingsService(
      code: _CodeSettings(codeFile),
      desktop: desktop,
      athena: athena,
    );
    await expectLater(
      service.update(authToken: 'cp-shared', port: 9100),
      throwsStateError,
    );
    expect(await File(athena.settingsPath).exists(), isFalse);
    expect(await codeFile.readAsString(), 'original code');
  });

  test(
    'pi receives the same actual port and token after Claude commits',
    () async {
      final root = Directory('${dir.path}/.pi/agent');
      await root.create(recursive: true);
      final pi = PiSettingService(
        rootDirectory: root.path,
        readModelConfig: () => DefaultModelConfig.defaultConfig,
        getPricing: (_) => null,
      );
      service = ProxyClientSettingsService(
        code: _CodeSettings(codeFile),
        desktop: desktop,
        pi: pi,
      );
      await service.update(authToken: 'cp-shared', port: 9100);
      final json = jsonDecode(await File(pi.settingsPath).readAsString());
      final provider = json['providers']['code-proxy'] as Map;
      expect(provider['baseUrl'], 'http://127.0.0.1:9100');
      expect(provider['apiKey'], 'cp-shared');
      expect(await codeFile.readAsString(), 'cp-shared:9100');
      expect(await desktopFile.readAsString(), 'cp-shared:9100');
    },
  );

  test(
    'pi failure preserves its file, keeps Claude committed and reports warning',
    () async {
      final root = Directory('${dir.path}/.pi/agent');
      await root.create(recursive: true);
      final pi = PiSettingService(
        rootDirectory: root.path,
        readModelConfig: () => DefaultModelConfig.defaultConfig,
      );
      const content = '{"providers": [';
      await File(pi.settingsPath).writeAsString(content);
      var warnings = 0;
      service = ProxyClientSettingsService(
        code: _CodeSettings(codeFile),
        desktop: desktop,
        pi: pi,
        onPiSyncFailed: () async {
          warnings++;
        },
      );
      await service.update(authToken: 'cp-shared', port: 9100);
      expect(await File(pi.settingsPath).readAsString(), content);
      expect(await codeFile.readAsString(), 'cp-shared:9100');
      expect(await desktopFile.readAsString(), 'cp-shared:9100');
      expect(warnings, 1);
      final error = await service.updatePi(authToken: 'cp-shared', port: 9100);
      expect(error, contains('pi 配置同步失败'));
    },
  );

  test('Raycast Agent receives the actual port but never the token', () async {
    final root = Directory('${dir.path}/com.raycast.agents');
    await root.create(recursive: true);
    await File('${root.path}/harness.json').writeAsString(
      jsonEncode({
        'settings': {'claudeApiKeyBaseUrl': 'https://api.anthropic.com'},
      }),
    );
    final raycast = RaycastAgentSettingService(rootDirectory: root.path);
    service = ProxyClientSettingsService(
      code: _CodeSettings(codeFile),
      desktop: desktop,
      raycastAgent: raycast,
    );
    await service.update(authToken: 'cp-secret', port: 9100);
    final content = await File('${root.path}/harness.json').readAsString();
    final json = jsonDecode(content) as Map;
    expect(json['settings']['claudeApiKeyBaseUrl'], 'http://127.0.0.1:9100');
    expect(content, isNot(contains('cp-secret')));
    expect(await codeFile.readAsString(), 'cp-secret:9100');
    expect(await desktopFile.readAsString(), 'cp-secret:9100');
  });

  test(
    'Raycast Agent failure preserves its file, keeps Claude committed and reports warning',
    () async {
      final root = Directory('${dir.path}/com.raycast.agents');
      await root.create(recursive: true);
      const content = '{"settings": [';
      await File('${root.path}/harness.json').writeAsString(content);
      var warnings = 0;
      service = ProxyClientSettingsService(
        code: _CodeSettings(codeFile),
        desktop: desktop,
        raycastAgent: RaycastAgentSettingService(rootDirectory: root.path),
        onRaycastAgentSyncFailed: () async {
          warnings++;
        },
      );
      await service.update(authToken: 'cp-shared', port: 9100);
      expect(await File('${root.path}/harness.json').readAsString(), content);
      expect(await codeFile.readAsString(), 'cp-shared:9100');
      expect(await desktopFile.readAsString(), 'cp-shared:9100');
      expect(warnings, 1);
      final error = await service.updateRaycastAgent(port: 9100);
      expect(error, contains('Raycast Agent 配置同步失败'));
    },
  );

  test('Zed receives the actual port but never the token', () async {
    final root = Directory('${dir.path}/.config/zed');
    await root.create(recursive: true);
    await File('${root.path}/settings.json').writeAsString(
      jsonEncode({
        'theme': 'One Dark',
        'language_models': {
          'anthropic_compatible': {
            'Other': {'api_url': 'https://other.example.com'},
          },
        },
      }),
    );
    final zed = ZedSettingService(
      rootDirectory: root.path,
      readModelConfig: () => DefaultModelConfig.defaultConfig,
    );
    service = ProxyClientSettingsService(
      code: _CodeSettings(codeFile),
      desktop: desktop,
      zed: zed,
    );
    await service.update(authToken: 'cp-secret', port: 9100);
    final content = await File('${root.path}/settings.json').readAsString();
    final json = jsonDecode(content) as Map;
    final compatible = json['language_models']['anthropic_compatible'] as Map;
    expect(
      compatible[ZedSettingService.providerId]['api_url'],
      'http://127.0.0.1:9100',
    );
    expect(compatible['Other']['api_url'], 'https://other.example.com');
    expect(json['theme'], 'One Dark');
    expect(content, isNot(contains('cp-secret')));
    expect(await codeFile.readAsString(), 'cp-secret:9100');
    expect(await desktopFile.readAsString(), 'cp-secret:9100');
  });

  test(
    'Zed failure preserves its file, keeps Claude committed and reports warning',
    () async {
      final root = Directory('${dir.path}/.config/zed');
      await root.create(recursive: true);
      const content = '{"language_models": [';
      await File('${root.path}/settings.json').writeAsString(content);
      var warnings = 0;
      service = ProxyClientSettingsService(
        code: _CodeSettings(codeFile),
        desktop: desktop,
        zed: ZedSettingService(
          rootDirectory: root.path,
          readModelConfig: () => DefaultModelConfig.defaultConfig,
        ),
        onZedSyncFailed: () async {
          warnings++;
        },
      );
      await service.update(authToken: 'cp-shared', port: 9100);
      expect(await File('${root.path}/settings.json').readAsString(), content);
      expect(await codeFile.readAsString(), 'cp-shared:9100');
      expect(await desktopFile.readAsString(), 'cp-shared:9100');
      expect(warnings, 1);
      final error = await service.updateZed(port: 9100);
      expect(error, contains('Zed 配置同步失败'));
    },
  );

  test('关闭的 Claude 客户端在启动同步时保持原配置不变', () async {
    final preferences = MemoryPreferences()
      ..clientEnabled[ProxyClientId.claudeCode] = false;
    service = ProxyClientSettingsService(
      preferences: preferences,
      code: _CodeSettings(codeFile),
      desktop: desktop,
    );
    await service.update(authToken: 'new-token', port: 9200);
    expect(await codeFile.readAsString(), 'original code');
    expect(await desktopFile.readAsString(), 'new-token:9200');
  });

  test('关闭的可选客户端不写入，单客户端同步也会跳过', () async {
    final athenaRoot = Directory('${dir.path}/.athena');
    await athenaRoot.create();
    final piRoot = Directory('${dir.path}/.pi/agent');
    await piRoot.create(recursive: true);
    final raycastRoot = Directory('${dir.path}/com.raycast.agents');
    await raycastRoot.create();
    final harness = File('${raycastRoot.path}/harness.json');
    await harness.writeAsString(
      '{"settings":{"claudeApiKeyBaseUrl":"original"}}',
    );
    final zedRoot = Directory('${dir.path}/.config/zed');
    await zedRoot.create(recursive: true);
    final zedSettings = File('${zedRoot.path}/settings.json');
    await zedSettings.writeAsString('{"theme":"original"}');
    final preferences = MemoryPreferences()
      ..clientEnabled[ProxyClientId.athena] = false
      ..clientEnabled[ProxyClientId.pi] = false
      ..clientEnabled[ProxyClientId.raycastAgent] = false
      ..clientEnabled[ProxyClientId.zed] = false;
    final athena = AthenaSettingService(rootDirectory: athenaRoot.path);
    final pi = PiSettingService(rootDirectory: piRoot.path);
    final raycast = RaycastAgentSettingService(rootDirectory: raycastRoot.path);
    final zed = ZedSettingService(
      rootDirectory: zedRoot.path,
      readModelConfig: () => DefaultModelConfig.defaultConfig,
    );
    service = ProxyClientSettingsService(
      preferences: preferences,
      code: _CodeSettings(codeFile),
      desktop: desktop,
      athena: athena,
      pi: pi,
      raycastAgent: raycast,
      zed: zed,
    );
    await service.update(authToken: 'cp-shared', port: 9300);
    expect(await File(athena.settingsPath).exists(), isFalse);
    expect(await File(pi.settingsPath).exists(), isFalse);
    expect(
      await harness.readAsString(),
      '{"settings":{"claudeApiKeyBaseUrl":"original"}}',
    );
    expect(await zedSettings.readAsString(), '{"theme":"original"}');

    expect(
      await service.syncClient(
        ProxyClientId.athena,
        authToken: 'cp-shared',
        port: 9300,
      ),
      isNull,
    );
    expect(await File(athena.settingsPath).exists(), isFalse);
    expect(
      await service.syncClient(
        ProxyClientId.zed,
        authToken: 'cp-shared',
        port: 9300,
      ),
      isNull,
    );
    expect(await zedSettings.readAsString(), '{"theme":"original"}');
  });

  test('Claude 单客户端同步失败返回脱敏提示而不抛出', () async {
    service = ProxyClientSettingsService(
      preferences: MemoryPreferences(),
      code: _FailingCodeSettings(),
      desktop: desktop,
    );
    final error = await service.syncClient(
      ProxyClientId.claudeCode,
      authToken: 'cp-secret',
      port: 9000,
    );
    expect(error, contains('Claude Code 配置同步失败'));
    expect(error, isNot(contains('cp-secret')));
  });
}

class _CodeSettings extends Fake implements ClaudeCodeSettingService {
  final File file;
  _CodeSettings(this.file);
  @override
  List<String> get managedFilePaths => [file.path];
  @override
  Future<void> updateProxySetting({
    String? authToken,
    int? port,
    bool? backgroundDataCollection,
  }) async {
    await file.writeAsString('$authToken:$port');
  }
}

class _DesktopSettings extends Fake implements ClaudeDesktopSettingService {
  final File file;
  bool fail = false;
  Completer<void>? barrier;
  final entered = Completer<void>();
  _DesktopSettings(this.file);
  @override
  List<String> get managedFilePaths => [file.path];
  @override
  Future<void> updateProxySetting({
    String? authToken,
    int? port,
    bool? backgroundDataCollection,
    bool? autoModeServerChecks,
  }) async {
    await file.writeAsString('$authToken:$port');
    if (!entered.isCompleted) entered.complete();
    await barrier?.future;
    if (fail) throw StateError('desktop write failed');
  }
}

class _FailingCodeSettings extends Fake implements ClaudeCodeSettingService {
  @override
  List<String> get managedFilePaths => const [];
  @override
  Future<void> updateProxySetting({
    String? authToken,
    int? port,
    bool? backgroundDataCollection,
  }) async {
    throw StateError('failed with cp-secret');
  }
}
