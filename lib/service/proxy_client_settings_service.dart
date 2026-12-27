import 'package:code_proxy/model/proxy_client.dart';
import 'package:code_proxy/service/athena_setting_service.dart';
import 'package:code_proxy/service/claude_code_setting_service.dart';
import 'package:code_proxy/service/claude_desktop_setting_service.dart';
import 'package:code_proxy/service/pi_setting_service.dart';
import 'package:code_proxy/service/proxy_settings_file.dart';
import 'package:code_proxy/service/proxy_settings_snapshot.dart';
import 'package:code_proxy/service/raycast_agent_setting_service.dart';
import 'package:code_proxy/service/zed_setting_service.dart';
import 'package:code_proxy/util/logger_util.dart';
import 'package:code_proxy/util/shared_preference_util.dart';

class ProxyClientSettingsService {
  final SharedPreferenceUtil preferences;

  final ClaudeCodeSettingService code;
  final ClaudeDesktopSettingService desktop;
  final AthenaSettingService? athena;
  final Future<void> Function()? onAthenaSyncFailed;
  final PiSettingService? pi;
  final Future<void> Function()? onPiSyncFailed;
  final RaycastAgentSettingService? raycastAgent;
  final Future<void> Function()? onRaycastAgentSyncFailed;
  final ZedSettingService? zed;
  final Future<void> Function()? onZedSyncFailed;
  ProxyClientSettingsService({
    SharedPreferenceUtil? preferences,
    required this.code,
    required this.desktop,
    this.athena,
    this.onAthenaSyncFailed,
    this.pi,
    this.onPiSyncFailed,
    this.raycastAgent,
    this.onRaycastAgentSyncFailed,
    this.zed,
    this.onZedSyncFailed,
  }) : preferences = preferences ?? SharedPreferenceUtil.instance;

  /// 单独同步一个客户端；设置页重新开启或点击「立即同步」时使用。
  ///
  /// 已停用的客户端直接跳过。Claude 写入失败转为可见错误信息，
  /// 避免设置页操作因文件权限或格式问题抛出未捕获异常。
  Future<String?> syncClient(
    ProxyClientId client, {
    required String authToken,
    required int port,
  }) async {
    switch (client) {
      case ProxyClientId.claudeCode:
        if (!await preferences.getProxyClientEnabled(client)) return null;
        return _syncClaude(
          client,
          () => code.updateProxySetting(authToken: authToken, port: port),
        );
      case ProxyClientId.claudeDesktop:
        if (!await preferences.getProxyClientEnabled(client)) return null;
        return _syncClaude(
          client,
          () => desktop.updateProxySetting(authToken: authToken, port: port),
        );
      case ProxyClientId.athena:
        return updateAthena(authToken: authToken, port: port);
      case ProxyClientId.pi:
        return updatePi(authToken: authToken, port: port);
      case ProxyClientId.raycastAgent:
        return updateRaycastAgent(port: port);
      case ProxyClientId.zed:
        return updateZed(port: port);
    }
  }

  Future<void> update({required String authToken, required int port}) =>
      ProxySettingsFile.serialized(
        () => _update(authToken: authToken, port: port),
      );

  /// Athena 是可选集成，失败不撤销 Claude 配置或停止已监听的代理。
  Future<String?> updateAthena({
    required String authToken,
    required int port,
  }) async {
    if (!await preferences.getProxyClientEnabled(ProxyClientId.athena)) {
      return null;
    }
    try {
      await athena?.updateProxySetting(authToken: authToken, port: port);
      return null;
    } catch (error) {
      // YAML 解析异常可能包含原文件片段（含 Token），日志与通知只报告类型。
      LoggerUtil.instance.w(
        'Failed to sync Athena settings (${error.runtimeType})',
      );
      try {
        await onAthenaSyncFailed?.call();
      } catch (_) {
        LoggerUtil.instance.w('Failed to notify about Athena settings');
      }
      return 'Athena 配置同步失败，请检查 ~/.athena/providers/code-proxy.yaml 的格式和写入权限。';
    }
  }

  /// pi 同样是可选集成，失败不撤销 Claude 配置或停止已监听的代理。
  Future<String?> updatePi({
    required String authToken,
    required int port,
  }) async {
    if (!await preferences.getProxyClientEnabled(ProxyClientId.pi)) {
      return null;
    }
    try {
      await pi?.updateProxySetting(authToken: authToken, port: port);
      return null;
    } catch (error) {
      // models.json 由用户手写，解析异常可能包含其片段（含 Key），只报告类型。
      LoggerUtil.instance.w(
        'Failed to sync pi settings (${error.runtimeType})',
      );
      try {
        await onPiSyncFailed?.call();
      } catch (_) {
        LoggerUtil.instance.w('Failed to notify about pi settings');
      }
      return 'pi 配置同步失败，请检查 ~/.pi/agent/models.json 的格式和写入权限。';
    }
  }

  /// Raycast Agent 只同步 Base URL；API key 由用户在 Raycast 设置里
  /// 粘贴本地令牌一次，服务不触碰其受保护存储。
  Future<String?> updateRaycastAgent({required int port}) async {
    if (!await preferences.getProxyClientEnabled(ProxyClientId.raycastAgent)) {
      return null;
    }
    try {
      await raycastAgent?.updateProxySetting(port: port);
      return null;
    } catch (error) {
      // 解析异常可能包含 harness.json 片段，日志与通知只报告类型。
      LoggerUtil.instance.w(
        'Failed to sync Raycast Agent settings (${error.runtimeType})',
      );
      try {
        await onRaycastAgentSyncFailed?.call();
      } catch (_) {
        LoggerUtil.instance.w('Failed to notify about Raycast Agent settings');
      }
      return 'Raycast Agent 配置同步失败，请检查 harness.json 的格式和写入权限。';
    }
  }

  /// Zed 只同步 Provider 地址与模型列表；API Key 由用户在 Zed 设置里粘贴
  /// 一次（Zed 存在系统钥匙串里，不写入 settings.json）。
  Future<String?> updateZed({required int port}) async {
    if (!await preferences.getProxyClientEnabled(ProxyClientId.zed)) {
      return null;
    }
    try {
      await zed?.updateProxySetting(port: port);
      return null;
    } catch (error) {
      // settings.json 由用户手写，解析异常可能包含其片段，只报告类型。
      LoggerUtil.instance.w(
        'Failed to sync Zed settings (${error.runtimeType})',
      );
      try {
        await onZedSyncFailed?.call();
      } catch (_) {
        LoggerUtil.instance.w('Failed to notify about Zed settings');
      }
      return 'Zed 配置同步失败，请检查 Zed settings.json 的格式和写入权限。';
    }
  }

  Future<String?> _syncClaude(
    ProxyClientId client,
    Future<void> Function() write,
  ) async {
    try {
      await write();
      return null;
    } catch (error) {
      // 异常可能包含原配置片段，只记录类型；提示文案保持笼统。
      LoggerUtil.instance.w(
        'Failed to sync ${client.label} settings (${error.runtimeType})',
      );
      return '${client.label} 配置同步失败，请检查配置文件的格式和写入权限。';
    }
  }

  Future<void> _update({required String authToken, required int port}) async {
    final codeEnabled = await preferences.getProxyClientEnabled(
      ProxyClientId.claudeCode,
    );
    final desktopEnabled = await preferences.getProxyClientEnabled(
      ProxyClientId.claudeDesktop,
    );
    final snapshot = await ProxySettingsSnapshot.capture([
      if (codeEnabled) ...code.managedFilePaths,
      if (desktopEnabled) ...desktop.managedFilePaths,
    ]);
    try {
      if (codeEnabled) {
        await code.updateProxySetting(authToken: authToken, port: port);
      }
      if (desktopEnabled) {
        await desktop.updateProxySetting(authToken: authToken, port: port);
      }
    } catch (error, stackTrace) {
      try {
        await snapshot.restore();
      } catch (rollbackError) {
        throw ProxySettingsRollbackException(
          updateError: error,
          rollbackError: rollbackError,
        );
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
    await updateAthena(authToken: authToken, port: port);
    await updatePi(authToken: authToken, port: port);
    await updateRaycastAgent(port: port);
    await updateZed(port: port);
  }
}
