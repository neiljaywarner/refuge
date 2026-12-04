/// Describes a member video the app may upload to Mux later.
///
/// Holds only local metadata — no API keys and no network calls.
class MuxUploadIntent {
  const MuxUploadIntent({required this.localPath, this.title, this.caption});

  final String localPath;
  final String? title;
  final String? caption;

  String get displayLabel => title?.trim().isNotEmpty == true
      ? title!.trim()
      : localPath.split('/').last;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MuxUploadIntent &&
          other.localPath == localPath &&
          other.title == title &&
          other.caption == caption;

  @override
  int get hashCode => Object.hash(localPath, title, caption);
}
