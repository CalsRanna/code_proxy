class SettingUpdateResult {
  final bool closeEditor;
  final String? message;

  const SettingUpdateResult.invalid(this.message) : closeEditor = false;
  const SettingUpdateResult.saved([this.message]) : closeEditor = true;
}
