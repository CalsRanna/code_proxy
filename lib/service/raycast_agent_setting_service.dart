import 'dart:convert';
import 'dart:io';

import 'package:code_proxy/service/proxy_settings_file.dart';
import 'package:code_proxy/util/path_util.dart';
import 'package:path/path.dart' as p;

/// 管理 Raycast Agents 的 Claude 网关配置
/// `~/Library/Application Support/com.raycast.agents/harness.json`。
///
/// Raycast Agents 启动 Claude Code 时会注入自己的
/// `ANTHROPIC_BASE_URL`/`ANTHROPIC_API_KEY`，并传
/// `--setting-sources=`，不读取 `~/.claude/settings.json`；因此只能维护它
/// 自己的 `settings.claudeApiKeyBaseUrl`。API key 存放在受保护存储中，
/// 本服务不触碰，由用户在 Raycast 设置里粘贴本地令牌一次。
class RaycastAgentSettingService {
  static const settingsFileName = 'harness.json';

  static const baseUrlSettingKey = 'claudeApiKeyBaseUrl';
  final String? _rootDirectory;

  RaycastAgentSettingService({String? rootDirectory})
    : _rootDirectory = rootDirectory ?? _defaultRootDirectory();

  /// 非 macOS 平台没有该目录，返回 null 表示跳过同步。
  String? get settingsPath =>
      _rootDirectory == null ? null : p.join(_rootDirectory, settingsFileName);

  Future<void> updateProxySetting({required int port}) =>
      ProxySettingsFile.serialized(() => _update(port: port));

  Future<void> _update({required int port}) async {
    final path = settingsPath;
    if (path == null) return;

    final file = File(path);
    // 未安装或尚未启动过 Raycast Agents 时静默跳过。
    if (!await file.exists()) return;

    final root = await _readJsonObject(file);
    final rawSettings = root['settings'];
    if (rawSettings != null && rawSettings is! Map) {
      throw const FormatException(
        'Raycast Agent settings must be a JSON object',
      );
    }
    final settings = rawSettings == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(rawSettings as Map);

    final baseUrl = 'http://127.0.0.1:$port';
    // 内容未变化时不重写，避免与 Raycast Agents 自己的写入互相覆盖。
    if (settings[baseUrlSettingKey] == baseUrl) return;

    settings[baseUrlSettingKey] = baseUrl;
    root['settings'] = settings;
    await ProxySettingsFile.write(
      file,
      utf8.encode(JsonEncoder.withIndent('  ').convert(root)),
    );
  }

  static String? _defaultRootDirectory() {
    if (!Platform.isMacOS) return null;
    return p.join(
      PathUtil.instance.getHomeDirectory(),
      'Library',
      'Application Support',
      'com.raycast.agents',
    );
  }

  static Future<Map<String, dynamic>> _readJsonObject(File file) async {
    final content = await file.readAsString();
    try {
      final decoded = jsonDecode(content);
      if (decoded is! Map) {
        throw const FormatException('root value must be a JSON object');
      }
      return Map<String, dynamic>.from(decoded);
    } catch (error) {
      throw FormatException(
        'Cannot update ${file.path}: existing harness.json is invalid ($error)',
      );
    }
  }
}
