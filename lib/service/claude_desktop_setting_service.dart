import 'dart:convert';
import 'dart:io';

import 'package:code_proxy/service/proxy_settings_file.dart';
import 'package:code_proxy/util/path_util.dart';
import 'package:code_proxy/util/shared_preference_util.dart';
import 'package:path/path.dart';

class ClaudeDesktopConfigPaths {
  const ClaudeDesktopConfigPaths({
    required this.normalConfigDir,
    required this.threepConfigDir,
  });

  factory ClaudeDesktopConfigPaths.current() {
    return ClaudeDesktopConfigPaths.resolve(
      operatingSystem: Platform.operatingSystem,
      environment: Platform.environment,
      homeDirectory: PathUtil.instance.getHomeDirectory(),
    );
  }

  factory ClaudeDesktopConfigPaths.resolve({
    required String operatingSystem,
    required Map<String, String> environment,
    required String homeDirectory,
  }) {
    switch (operatingSystem) {
      case 'macos':
        final applicationSupport = join(
          homeDirectory,
          'Library',
          'Application Support',
        );
        return ClaudeDesktopConfigPaths(
          normalConfigDir: join(applicationSupport, 'Claude'),
          threepConfigDir: join(applicationSupport, 'Claude-3p'),
        );
      case 'windows':
        final appData = environment['APPDATA'];
        final localAppData = environment['LOCALAPPDATA'];
        final normalConfigRoot = appData == null || appData.trim().isEmpty
            ? join(homeDirectory, 'AppData', 'Roaming')
            : appData;
        final threepConfigRoot =
            localAppData == null || localAppData.trim().isEmpty
            ? join(homeDirectory, 'AppData', 'Local')
            : localAppData;
        return ClaudeDesktopConfigPaths(
          normalConfigDir: join(normalConfigRoot, 'Claude'),
          threepConfigDir: join(threepConfigRoot, 'Claude-3p'),
        );
      case 'linux':
        final configRoot = join(homeDirectory, '.config');
        return ClaudeDesktopConfigPaths(
          normalConfigDir: join(configRoot, 'Claude'),
          threepConfigDir: join(configRoot, 'Claude-3p'),
        );
      default:
        return ClaudeDesktopConfigPaths(
          normalConfigDir: join(homeDirectory, '.claude'),
          threepConfigDir: join(homeDirectory, '.claude-3p'),
        );
    }
  }

  final String normalConfigDir;
  final String threepConfigDir;
}

/// 管理 Claude Desktop 的第三方推理 (3P) 配置。
///
/// ## 工作原理
///
/// Claude Desktop 支持企业部署模式（3P mode），在此模式下从
/// `Claude-3p/configLibrary/` 目录读取推理配置 Profile。
///
/// Profile 使用 **flat keys** 格式（非嵌套 JSON）：
/// `inferenceProvider`, `inferenceGatewayBaseUrl`, `inferenceGatewayApiKey` 等。
///
/// 本服务仿照 cc-switch 项目的策略：
///   1. 在两个 config 中设置 `deploymentMode: "3p"`
///   2. 在 Claude-3p/configLibrary/ 写入 flat-key profile
///   3. 在 Claude-3p/configLibrary/_meta.json 写入 appliedId
///
/// ## 兼容性
///
/// - 不依赖 Developer Mode
/// - 用户已有的 MCP Servers、Preferences 等保存在 Claude/ 主目录不受影响
/// - 支持 macOS / Windows / Linux
class ClaudeDesktopSettingService {
  static const _profileName = 'Code Proxy';
  static const _profileId = '00000000-0000-4000-8000-0000c0de0001';

  ClaudeDesktopSettingService({ClaudeDesktopConfigPaths? paths})
    : _paths = paths ?? ClaudeDesktopConfigPaths.current();

  final ClaudeDesktopConfigPaths _paths;

  String get _normalConfigDir => _paths.normalConfigDir;
  String get _threepConfigDir => _paths.threepConfigDir;

  String get _configLibraryDir => join(_threepConfigDir, 'configLibrary');
  String get _profilePath => join(_configLibraryDir, '$_profileId.json');
  String get _metaPath => join(_configLibraryDir, '_meta.json');
  String get _normalConfigPath =>
      join(_normalConfigDir, 'claude_desktop_config.json');
  String get _threepConfigPath =>
      join(_threepConfigDir, 'claude_desktop_config.json');

  List<String> get managedFilePaths => [
    _profilePath,
    _metaPath,
    _normalConfigPath,
    _threepConfigPath,
  ];

  /// 检测 Claude Desktop 是否已安装。
  ///
  /// 通过检查 Claude Desktop 的应用配置目录是否存在来判断。
  /// 目录路径按平台：
  ///   - macOS:  ~/Library/Application Support/Claude/
  ///   - Windows: %APPDATA%/Claude/
  ///   - Linux:   ~/.config/Claude/
  bool get isClaudeDesktopInstalled => Directory(_normalConfigDir).existsSync();

  /// 代理启动时：激活 3P 模式并写入 gateway 推理 profile。
  ///
  /// 自动检测 Claude Desktop 是否安装；未安装则静默跳过。
  Future<void> updateProxySetting({
    String? authToken,
    int? port,
    bool? backgroundDataCollection,
    bool? autoModeServerChecks,
  }) => ProxySettingsFile.serialized(
    () => _updateProxySetting(
      authToken: authToken,
      port: port,
      backgroundDataCollection: backgroundDataCollection,
      autoModeServerChecks: autoModeServerChecks,
    ),
  );

  Future<void> _updateProxySetting({
    String? authToken,
    int? port,
    bool? backgroundDataCollection,
    bool? autoModeServerChecks,
  }) async {
    if (!isClaudeDesktopInstalled) return;

    final instance = SharedPreferenceUtil.instance;
    final resolvedPort = port ?? await instance.getPort();
    final token = authToken ?? await instance.getOrCreateProxyAuthToken();
    final backgroundDataCollectionEnabled =
        backgroundDataCollection ??
        await instance.getBackgroundDataCollection();
    final autoModeServerChecksEnabled =
        autoModeServerChecks ?? await instance.getAutoModeServerChecks();

    // 在产生任何写入之前解析全部共享配置。损坏的用户配置必须让更新
    // 失败关闭，不能退化为空对象后覆盖原文件。
    final normalConfig = await _readJsonObject(File(_normalConfigPath));
    final threepConfig = await _readJsonObject(File(_threepConfigPath));
    final meta = await _readJsonObject(File(_metaPath));

    normalConfig['deploymentMode'] = '3p';
    threepConfig['deploymentMode'] = '3p';

    final rawEntries = meta['entries'];
    if (rawEntries != null && rawEntries is! List) {
      throw FormatException(
        'Cannot update $_metaPath: entries must be a JSON array',
      );
    }
    final entries = <dynamic>[
      ...?rawEntries?.where(
        (entry) => entry is! Map || entry['id'] != _profileId,
      ),
      {'id': _profileId, 'name': _profileName},
    ];
    meta['appliedId'] = _profileId;
    meta['entries'] = entries;

    // 1. 确保目录存在
    await Directory(_configLibraryDir).create(recursive: true);

    // 2. 写入 profile（flat keys 格式）
    final profile = _buildProfile(
      resolvedPort,
      token,
      backgroundDataCollection: backgroundDataCollectionEnabled,
      autoModeServerChecks: autoModeServerChecksEnabled,
    );
    await _writeJsonFile(_profilePath, profile);

    // 3. 写入 _meta.json（保留其他 profile）
    await _writeJsonFile(_metaPath, meta);

    // 4. 在两个 config 文件中设置 deploymentMode: "3p"
    await _writeJsonFile(_normalConfigPath, normalConfig);
    await _writeJsonFile(_threepConfigPath, threepConfig);
  }

  Map<String, dynamic> _buildProfile(
    int port,
    String token, {
    required bool backgroundDataCollection,
    required bool autoModeServerChecks,
  }) {
    return {
      'inferenceProvider': 'gateway',
      'inferenceGatewayBaseUrl': 'http://localhost:$port',
      'inferenceGatewayApiKey': token,
      'inferenceGatewayAuthScheme': 'bearer',
      'inferenceCredentialKind': 'static',
      // Auto mode 的服务端检查：桌面端默认开启，会让 Claude Code 在每个
      // Auto mode 请求里附带 `anthropic-beta: dangerous-tool-use-2026-09-03`
      // 与 `safeguards` 字段，并要求上游在 message_delta 的
      // `safeguard_results` 里回裁决。
      //
      // 只有 `anthropic` 格式端点能原样透传这两处（请求体仅在模型名被改写
      // 时才重建、头只剥离逐跳头、响应侧 null 走原始字节）。OpenAI 格式
      // 端点按白名单重建请求体并剥离 `anthropic-*` 头，回程由
      // AnthropicSseWriter 手工拼 message_delta，裁决必然丢失，开启只会
      // 退回内置检查并每个新会话弹一次卡片。
      //
      // 默认值与 Anthropic 官方保持一致（开启），是否关闭由设置页决定。
      // 该键的优先级高于 Claude Code 的 CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS。
      'inferenceGatewayAutoModeServerChecks': autoModeServerChecks,
      'disableDeploymentModeChooser': true,
      // 桌面端 UI（侧边栏底部、账户菜单头部、连接错误横幅）中
      // 显示的部署名称，替代默认的 provider 标签。
      'deploymentDisplayName': _profileName,
      // 与 Claude Code CLI 侧 CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC
      // 语义对齐：关闭后台数据收集时同时禁止桌面端的遥测与服务出站。
      if (!backgroundDataCollection) ...{
        'disableEssentialTelemetry': true,
        'disableNonessentialTelemetry': true,
        'disableNonessentialServices': true,
      },
      'coworkEgressAllowedHosts': ['*'],
    };
  }

  Future<void> _writeJsonFile(String path, Map<String, dynamic> data) async {
    final json = JsonEncoder.withIndent('  ').convert(data);
    await ProxySettingsFile.write(File(path), utf8.encode(json));
  }

  static Future<Map<String, dynamic>> _readJsonObject(File file) async {
    if (!await file.exists()) return <String, dynamic>{};

    final content = await file.readAsString();
    if (content.trim().isEmpty) return <String, dynamic>{};

    try {
      final decoded = jsonDecode(content);
      if (decoded is! Map) {
        throw const FormatException('root value must be a JSON object');
      }
      return Map<String, dynamic>.from(decoded);
    } catch (error) {
      throw FormatException(
        'Cannot update ${file.path}: existing JSON is invalid ($error)',
      );
    }
  }
}
