/// Public Mux playback identifier (not a secret).
class MuxPlaybackId {
  const MuxPlaybackId(this.value);

  final String value;

  static const belongBetaPlaceholder = MuxPlaybackId(
    'belong-beta-video-placeholder',
  );

  bool get isPlaceholder => value == belongBetaPlaceholder.value;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is MuxPlaybackId && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'MuxPlaybackId($value)';
}
