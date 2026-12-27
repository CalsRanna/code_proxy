/// Code Proxy 支持的客户端集成。
///
/// 每个客户端可以在设置页单独启用；禁用后仍保留已经写入的配置，
/// 只是不再由本应用更新。
enum ProxyClientId {
  claudeCode,
  claudeDesktop,
  athena,
  pi,
  raycastAgent,
  zed;

  String get label => switch (this) {
    ProxyClientId.claudeCode => 'Claude Code',
    ProxyClientId.claudeDesktop => 'Claude Desktop',
    ProxyClientId.athena => 'Athena',
    ProxyClientId.pi => 'pi',
    ProxyClientId.raycastAgent => 'Raycast Agent',
    ProxyClientId.zed => 'Zed',
  };
}
