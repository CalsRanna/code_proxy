/// 剥离 JSONC 中的 `//` 行注释、`/* */` 块注释与尾逗号，字符串内容原样保留。
///
/// pi 的 `models.json` 与 Zed 的 `settings.json` 都允许 JSONC 语法，
/// 解析前需要先去掉注释和尾逗号，否则会被误判为损坏文件而无法同步。
String stripJsoncComments(String input) {
  final withoutComments = input.replaceAllMapped(
    RegExp(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*[\s\S]*?\*/'),
    (match) => match[0]!.startsWith('"') ? match[0]! : '',
  );
  return withoutComments.replaceAllMapped(
    RegExp(r'"(?:\\.|[^"\\])*"|,(\s*[}\]])'),
    (match) => match[1] ?? (match[0]!.startsWith('"') ? match[0]! : ''),
  );
}
