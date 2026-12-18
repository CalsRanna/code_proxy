/// 遮蔽本地访问令牌，只保留开头与结尾便于辨认。
///
/// 过短的令牌全部遮蔽，避免仅剩极少字符仍然泄露出接近完整的内容。
String maskAuthToken(String token) {
  if (token.isEmpty) return '';
  if (token.length <= 12) return '•' * token.length;
  final visiblePrefix = token.substring(0, 7);
  final visibleSuffix = token.substring(token.length - 4);
  return '$visiblePrefix••••••••$visibleSuffix';
}
