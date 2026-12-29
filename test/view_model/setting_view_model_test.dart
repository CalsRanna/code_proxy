import 'package:code_proxy/model/default_model_config.dart';
import 'package:code_proxy/model/proxy_client.dart';
import 'package:code_proxy/service/claude_code_setting_service.dart';
import 'package:code_proxy/service/claude_desktop_setting_service.dart';
import 'package:code_proxy/service/default_model_config_service.dart';
import 'package:code_proxy/service/proxy_audit_service.dart';
import 'package:code_proxy/service/proxy_server_controller.dart';
import 'package:code_proxy/view_model/setting_view_model.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/memory_preferences.dart';
import '../support/setting_view_model_factory.dart';

void main() {
  late MemoryPreferences preferences;
  late _Proxy proxy;
  late SettingViewModel settings;
  setUp(() {
    preferences = MemoryPreferences();
    proxy = _Proxy();
    settings = createSettingViewModel(proxy: proxy, preferences: preferences);
  });

  test(
    'saving default models syncs Athena and pi after persistence without restarting',
    () async {
      final modelConfig = _ModelConfig();
      final codeSettings = _CountingCodeSettings();
      settings = createSettingViewModel(
        proxy: proxy,
        modelConfig: modelConfig,
        codeSettings: codeSettings,
      );
      final values = {
        'fable': 'fable-new',
        'opus': 'opus-new',
        'sonnet': 'sonnet-new',
        'haiku': 'haiku-new',
      };
      expect(await settings.updateDefaultModelMapping(values), isNull);
      expect(modelConfig.saved!.sonnetModel, 'sonnet-new');
      expect(settings.defaultModelValues['sonnet']!.value, 'sonnet-new');
      expect(codeSettings.updates, 1);
      expect(proxy.athenaSyncs, 1);
      expect(proxy.piSyncs, 1);
      expect(proxy.raycastSyncs, 1);
      expect(proxy.zedSyncs, 1);
      expect(proxy.restarts, 0);
      proxy.athenaError = 'Athena 配置同步失败';
      expect(
        await settings.updateDefaultModelMapping(values),
        contains('默认模型配置已保存'),
      );
      expect(codeSettings.updates, 2);
      expect(proxy.athenaSyncs, 2);
      proxy.athenaError = null;
      proxy.piError = 'pi 配置同步失败';
      expect(
        await settings.updateDefaultModelMapping(values),
        contains('pi 配置同步失败'),
      );
      expect(codeSettings.updates, 3);
      expect(proxy.piSyncs, 3);
      proxy.piError = null;
      proxy.raycastError = 'Raycast Agent 配置同步失败';
      expect(
        await settings.updateDefaultModelMapping(values),
        contains('Raycast Agent 配置同步失败'),
      );
      expect(codeSettings.updates, 4);
      expect(proxy.raycastSyncs, 4);
      proxy.raycastError = null;
      proxy.zedError = 'Zed 配置同步失败';
      expect(
        await settings.updateDefaultModelMapping(values),
        contains('Zed 配置同步失败'),
      );
      expect(proxy.zedSyncs, 5);
    },
  );

  test('保存默认模型只在 Claude Code 启用时同步，失败返回可见提示', () async {
    final modelConfig = _ModelConfig();
    final codeSettings = _CountingCodeSettings();
    settings = createSettingViewModel(
      proxy: proxy,
      preferences: preferences,
      modelConfig: modelConfig,
      codeSettings: codeSettings,
    );
    final values = {
      'fable': 'fable-new',
      'opus': 'opus-new',
      'sonnet': 'sonnet-new',
      'haiku': 'haiku-new',
    };
    await settings.setClientEnabled(ProxyClientId.claudeCode, false);
    expect(await settings.updateDefaultModelMapping(values), isNull);
    expect(codeSettings.updates, 0);

    await settings.setClientEnabled(ProxyClientId.claudeCode, true);
    codeSettings.fail = true;
    final message = await settings.updateDefaultModelMapping(values);
    expect(codeSettings.updates, 1);
    expect(message, contains('默认模型配置已保存'));
    expect(message, contains('Claude Code 配置同步失败'));
  });

  test('关闭客户端只记录状态，重新开启和手动同步才调用代理', () async {
    expect(
      await settings.setClientEnabled(ProxyClientId.athena, false),
      isNull,
    );
    expect(preferences.clientEnabled[ProxyClientId.athena], isFalse);
    expect(proxy.clientSyncs, isEmpty);
    expect(await settings.syncClient(ProxyClientId.athena), isNull);
    expect(proxy.clientSyncs, isEmpty);

    expect(await settings.setClientEnabled(ProxyClientId.athena, true), isNull);
    expect(preferences.clientEnabled[ProxyClientId.athena], isTrue);
    expect(proxy.clientSyncs, [ProxyClientId.athena]);

    proxy.clientSyncError = 'Athena 配置同步失败';
    expect(await settings.syncClient(ProxyClientId.athena), 'Athena 配置同步失败');
    expect(proxy.clientSyncs, [ProxyClientId.athena, ProxyClientId.athena]);
  });

  test('已停用的 Claude 客户端不响应选项变更', () async {
    final code = _CountingCodeSettings();
    final desktop = _CountingDesktopSettings();
    settings = createSettingViewModel(
      proxy: proxy,
      preferences: preferences,
      codeSettings: code,
      desktopSettings: desktop,
    );
    await settings.setClientEnabled(ProxyClientId.claudeCode, false);
    await settings.setClientEnabled(ProxyClientId.claudeDesktop, false);
    await settings.toggleClientAttribution(false);
    await settings.toggleBackgroundDataCollection(true);
    expect(code.updates, 0);
    expect(desktop.updates, 0);

    await settings.setClientEnabled(ProxyClientId.claudeCode, true);
    await settings.toggleAiCommitAttribution(false);
    await settings.toggleBackgroundDataCollection(true);
    expect(code.updates, 2);
    expect(desktop.updates, 0);

    await settings.setClientEnabled(ProxyClientId.claudeDesktop, true);
    await settings.toggleAutoModeServerChecks(false);
    expect(desktop.updates, 1);
  });

  test('invalid default models do not trigger Athena sync', () async {
    final modelConfig = _ModelConfig();
    settings = createSettingViewModel(proxy: proxy, modelConfig: modelConfig);
    expect(await settings.updateDefaultModelMapping({}), contains('保存配置失败'));
    expect(modelConfig.saved, isNull);
    expect(proxy.athenaSyncs, 0);
    expect(proxy.piSyncs, 0);
    expect(proxy.raycastSyncs, 0);
    expect(proxy.zedSyncs, 0);
  });

  test(
    'invalid values keep the editor open without persistence or restart',
    () async {
      for (final value in ['0', '21', 'invalid']) {
        final result = await settings.updateCircuitBreakerFailureThreshold(
          value,
        );
        expect(result.closeEditor, isFalse);
        expect(result.message, isNotNull);
      }
      expect(preferences.threshold, 5);
      expect(proxy.restarts, 0);
    },
  );

  test('unchanged value closes without restarting', () async {
    final result = await settings.updateCircuitBreakerFailureThreshold('5');
    expect(result.closeEditor, isTrue);
    expect(result.message, isNull);
    expect(proxy.restarts, 0);
  });

  test(
    'recovery seconds are persisted in milliseconds before restart',
    () async {
      final result = await settings.updateCircuitBreakerRecoveryTimeout('120');
      expect(preferences.recoveryMs, 120000);
      expect(settings.circuitBreakerRecoveryTimeout.value, 120);
      expect(proxy.restarts, 1);
      expect(result.message, contains('已自动重启'));
    },
  );

  test(
    'failed restart retains the saved setting and returns a visible error',
    () async {
      proxy.fail = true;
      final result = await settings.updateCircuitBreakerFailureThreshold('8');
      expect(preferences.threshold, 8);
      expect(settings.circuitBreakerFailureThreshold.value, 8);
      expect(result.closeEditor, isTrue);
      expect(result.message, contains('代理服务器重启失败'));
    },
  );

  test('API timeout is saved without restarting', () async {
    final result = await settings.updateApiTimeout('1000');
    expect(preferences.timeout, 1000);
    expect(settings.apiTimeout.value, 1000);
    expect(result.message, contains('重启代理服务器后生效'));
    expect(proxy.restarts, 0);
  });

  test('手动清理过期审计日志会调用服务并报告删除数量', () async {
    final audit = _Audit()..deleted = 3;
    settings = createSettingViewModel(proxy: proxy, audit: audit);
    final message = await settings.cleanExpiredAuditLogs();
    expect(audit.cleans, 1);
    expect(message, contains('3'));
  });

  test('清理失败时返回错误信息不抛出', () async {
    final audit = _FailingAudit();
    settings = createSettingViewModel(proxy: proxy, audit: audit);
    final message = await settings.cleanExpiredAuditLogs();
    expect(message, contains('清理过期审计日志失败'));
  });
}

class _Audit extends Fake implements ProxyAuditService {
  int cleans = 0;
  int deleted = 0;
  @override
  Future<int> cleanExpiredLogs() async {
    cleans++;
    return deleted;
  }
}

class _CountingCodeSettings extends Fake implements ClaudeCodeSettingService {
  int updates = 0;
  bool fail = false;
  @override
  Future<void> updateProxySetting({
    String? authToken,
    int? port,
    bool? backgroundDataCollection,
  }) async {
    updates++;
    if (fail) throw StateError('write failed');
  }
}

class _CountingDesktopSettings extends Fake
    implements ClaudeDesktopSettingService {
  int updates = 0;
  @override
  Future<void> updateProxySetting({
    String? authToken,
    int? port,
    bool? backgroundDataCollection,
    bool? autoModeServerChecks,
  }) async {
    updates++;
  }
}

class _FailingAudit extends Fake implements ProxyAuditService {
  @override
  Future<int> cleanExpiredLogs() async => throw StateError('disk busy');
}

class _ModelConfig extends Fake implements DefaultModelConfigService {
  DefaultModelConfig? saved;
  @override
  Future<void> save(DefaultModelConfig config) async {
    config.validateForSave();
    saved = config;
  }
}

class _Proxy extends Fake implements ProxyServerController {
  int restarts = 0;
  int athenaSyncs = 0;
  String? athenaError;
  int piSyncs = 0;
  String? piError;
  int raycastSyncs = 0;
  String? raycastError;
  int zedSyncs = 0;
  String? zedError;
  final clientSyncs = <ProxyClientId>[];
  String? clientSyncError;
  bool fail = false;
  @override
  Future<void> restartProxyServer() async {
    restarts++;
    if (fail) throw StateError('bind failed');
  }

  @override
  Future<String?> syncAthenaSettings() async {
    athenaSyncs++;
    return athenaError;
  }

  @override
  Future<String?> syncClient(ProxyClientId client) async {
    clientSyncs.add(client);
    return clientSyncError;
  }

  @override
  Future<String?> syncPiSettings() async {
    piSyncs++;
    return piError;
  }

  @override
  Future<String?> syncRaycastAgentSettings() async {
    raycastSyncs++;
    return raycastError;
  }

  @override
  Future<String?> syncZedSettings() async {
    zedSyncs++;
    return zedError;
  }
}
