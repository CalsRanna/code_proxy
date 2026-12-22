import 'dart:convert';
import 'dart:math';

import 'package:code_proxy/model/proxy_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SharedPreferenceUtil {
  static final instance = SharedPreferenceUtil._();

  // 废弃的旧 key（用于迁移）
  static const _deprecatedKeys = <String>{
    'attribution_header',
    'disable_experimental_betas',
    'disable_nonessential_traffic',
    'disable_attribution',
  };

  static const _prefVersionKey = 'pref_version';
  static const _currentPrefVersion = 3;
  final _preferences = SharedPreferences.getInstance();
  final String _keyWindowHeight = 'window_height';
  final String _keyWindowWidth = 'window_width';
  final String _keyPort = 'port';
  final String _keyApiTimeout = 'api_timeout';
  final String _keyCircuitBreakerFailureThreshold =
      'circuit_breaker_failure_threshold';
  final String _keyCircuitBreakerRecoveryTimeout =
      'circuit_breaker_recovery_timeout';
  final String _keyAuditRetainDays = 'audit_retain_days';
  final String _keyLaunchAtStartup = 'launch_at_startup';
  final String _keyNotificationEnabled = 'notification_enabled';
  final String _keyEnableAgentTeams = 'enable_agent_teams';
  final String _keyDeepLinkRegistration = 'deep_link_registration';

  final String _keyAutoModeServerChecks = 'auto_mode_server_checks';

  final String _keyProxyAuthToken = 'proxy_auth_token';
  final String _keyClientEnabledPrefix = 'client_enabled_';
  Future<String>? _proxyAuthTokenInitialization;
  // 1.0 版本重命名的 key（从否定语义翻转为正向语义）
  final String _keyClientAttribution = 'client_attribution';

  final String _keyExperimentalApiFeatures = 'experimental_api_features';

  final String _keyBackgroundDataCollection = 'background_data_collection';
  final String _keyAiCommitAttribution = 'ai_commit_attribution';

  SharedPreferenceUtil._();

  Future<void> clearAll() async {
    final preferences = await _preferences;
    await preferences.clear();
  }

  // AI 提交署名（ON = 自动添加 Claude Code 署名）
  Future<bool> getAiCommitAttribution() async {
    return (await _preferences).getBool(_keyAiCommitAttribution) ?? true;
  }

  Future<int> getApiTimeout() async {
    return (await _preferences).getInt(_keyApiTimeout) ?? 10 * 60 * 1000;
  }

  Future<int> getAuditRetainDays() async {
    return (await _preferences).getInt(_keyAuditRetainDays) ?? 14;
  }

  /// Auto mode 服务端检查（ON = 由上游供应商裁决 Auto mode 的动作）。
  ///
  /// 默认值与 Anthropic 官方一致：`inferenceGatewayAutoModeServerChecks`
  /// 在文档中的默认值是开启（"On unless you set it to `false`"）。
  ///
  /// 仅对 `anthropic` 格式端点有意义：OpenAI 格式端点的转换会丢弃
  /// `safeguards` 与 `safeguard_results`，开启后只能退回内置检查并弹卡片。
  Future<bool> getAutoModeServerChecks() async {
    return (await _preferences).getBool(_keyAutoModeServerChecks) ?? true;
  }

  // 后台数据收集（ON = 允许自动更新/遥测等）
  Future<bool> getBackgroundDataCollection() async {
    return (await _preferences).getBool(_keyBackgroundDataCollection) ?? false;
  }

  Future<int> getCircuitBreakerFailureThreshold() async {
    return (await _preferences).getInt(_keyCircuitBreakerFailureThreshold) ?? 5;
  }

  Future<int> getCircuitBreakerRecoveryTimeout() async {
    return (await _preferences).getInt(_keyCircuitBreakerRecoveryTimeout) ??
        60000;
  }

  // 客户端归属标识（ON = 附带客户端版本信息）
  Future<bool> getClientAttribution() async {
    return (await _preferences).getBool(_keyClientAttribution) ?? true;
  }

  /// null 表示用户尚未操作开关，沿用 Claude Code 的现有配置。
  Future<bool?> getDeepLinkRegistration() async {
    return (await _preferences).getBool(_keyDeepLinkRegistration);
  }

  Future<bool> getEnableAgentTeams() async {
    return (await _preferences).getBool(_keyEnableAgentTeams) ?? false;
  }

  // 实验性 API 特性（ON = 附带 beta 头及实验字段）
  Future<bool> getExperimentalApiFeatures() async {
    return (await _preferences).getBool(_keyExperimentalApiFeatures) ?? false;
  }

  Future<bool> getLaunchAtStartup() async {
    return (await _preferences).getBool(_keyLaunchAtStartup) ?? false;
  }

  Future<bool> getNotificationEnabled() async {
    return (await _preferences).getBool(_keyNotificationEnabled) ?? true;
  }

  /// 返回代理客户端使用的本地认证令牌，不存在时使用安全随机数创建。
  ///
  /// 令牌持久化后由 Claude Code、Claude Desktop 与本地代理共同使用，
  /// 避免每次改写设置都生成新令牌并让正在运行的代理立即失配。
  Future<String> getOrCreateProxyAuthToken() async {
    final pending = _proxyAuthTokenInitialization;
    if (pending != null) return pending;

    final initialization = _loadOrCreateProxyAuthToken();
    _proxyAuthTokenInitialization = initialization;
    try {
      return await initialization;
    } finally {
      if (identical(_proxyAuthTokenInitialization, initialization)) {
        _proxyAuthTokenInitialization = null;
      }
    }
  }

  /// 返回代理服务器上次成功绑定的端口，未绑定过时返回默认值 9000。
  Future<int> getPort() async {
    return (await _preferences).getInt(_keyPort) ?? 9000;
  }

  /// 客户端集成是否启用；升级后默认全部启用，保持原有的自动写入行为。
  Future<bool> getProxyClientEnabled(ProxyClientId client) async {
    return (await _preferences).getBool(
          '$_keyClientEnabledPrefix${client.name}',
        ) ??
        true;
  }

  Future<double> getWindowHeight() async {
    return (await _preferences).getDouble(_keyWindowHeight) ?? 720.0;
  }

  Future<double> getWindowWidth() async {
    return (await _preferences).getDouble(_keyWindowWidth) ?? 1080.0;
  }

  Future<void> migrateIfNeeded() async {
    final prefs = await _preferences;
    final version = prefs.getInt(_prefVersionKey) ?? 0;
    if (version >= _currentPrefVersion) return;

    // 检测旧 key 是否存在
    final hasOld = _deprecatedKeys.any((k) => prefs.containsKey(k));
    if (hasOld) {
      // 读取旧值
      final oldAttributionHeader = prefs.getBool('attribution_header') ?? true;
      final oldDisableBetas =
          prefs.getBool('disable_experimental_betas') ?? true;
      final oldDisableTraffic =
          prefs.getBool('disable_nonessential_traffic') ?? true;
      final oldDisableAttr = prefs.getBool('disable_attribution') ?? false;

      // 写入新 key（翻转为正向语义）
      await prefs.setBool(_keyClientAttribution, oldAttributionHeader); // 无翻转
      await prefs.setBool(_keyExperimentalApiFeatures, !oldDisableBetas); // 翻转
      await prefs.setBool(
        _keyBackgroundDataCollection,
        !oldDisableTraffic,
      ); // 翻转
      await prefs.setBool(_keyAiCommitAttribution, !oldDisableAttr); // 翻转

      // 删除旧 key
      for (final k in _deprecatedKeys) {
        await prefs.remove(k);
      }
    }

    // 版本 3：清理已移除的「重试所有上游错误」开关键及其前身键。
    // 上方已保证 version < 3，无需再判断；remove 幂等。
    await prefs.remove('retry_all_errors_enabled');
    await prefs.remove('brute_force_mode_enabled');

    await prefs.setInt(_prefVersionKey, _currentPrefVersion);
  }

  Future<void> setAiCommitAttribution(bool value) async {
    await (await _preferences).setBool(_keyAiCommitAttribution, value);
  }

  Future<void> setApiTimeout(int timeout) async {
    await (await _preferences).setInt(_keyApiTimeout, timeout);
  }

  Future<void> setAuditRetainDays(int days) async {
    await (await _preferences).setInt(_keyAuditRetainDays, days);
  }

  Future<void> setAutoModeServerChecks(bool value) async {
    await (await _preferences).setBool(_keyAutoModeServerChecks, value);
  }

  Future<void> setBackgroundDataCollection(bool value) async {
    await (await _preferences).setBool(_keyBackgroundDataCollection, value);
  }

  Future<void> setCircuitBreakerFailureThreshold(int threshold) async {
    await (await _preferences).setInt(
      _keyCircuitBreakerFailureThreshold,
      threshold,
    );
  }

  Future<void> setCircuitBreakerRecoveryTimeout(int timeoutMs) async {
    await (await _preferences).setInt(
      _keyCircuitBreakerRecoveryTimeout,
      timeoutMs,
    );
  }

  Future<void> setClientAttribution(bool value) async {
    await (await _preferences).setBool(_keyClientAttribution, value);
  }

  Future<void> setDeepLinkRegistration(bool value) async {
    await (await _preferences).setBool(_keyDeepLinkRegistration, value);
  }

  Future<void> setEnableAgentTeams(bool value) async {
    await (await _preferences).setBool(_keyEnableAgentTeams, value);
  }

  Future<void> setExperimentalApiFeatures(bool value) async {
    await (await _preferences).setBool(_keyExperimentalApiFeatures, value);
  }

  Future<void> setLaunchAtStartup(bool value) async {
    await (await _preferences).setBool(_keyLaunchAtStartup, value);
  }

  Future<void> setNotificationEnabled(bool value) async {
    await (await _preferences).setBool(_keyNotificationEnabled, value);
  }

  /// 记录代理服务器实际绑定的端口（启动成功后调用）。
  Future<void> setPort(int port) async {
    await (await _preferences).setInt(_keyPort, port);
  }

  Future<void> setProxyClientEnabled(ProxyClientId client, bool value) async {
    await (await _preferences).setBool(
      '$_keyClientEnabledPrefix${client.name}',
      value,
    );
  }

  Future<String> _loadOrCreateProxyAuthToken() async {
    final prefs = await _preferences;
    final existing = prefs.getString(_keyProxyAuthToken);
    if (existing != null &&
        existing.startsWith('cp-') &&
        existing.length >= 35) {
      return existing;
    }

    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final encoded = base64UrlEncode(bytes).replaceAll('=', '');
    final token = 'cp-$encoded';
    final saved = await prefs.setString(_keyProxyAuthToken, token);
    if (!saved) {
      throw StateError('Failed to persist proxy authentication token');
    }
    return token;
  }
}
