/// Compile-time switches for feature voting mirrors (ADR-0009, ADR-0011).
///
/// Community vote **totals** are canonical in Cloud Firestore (`feature_votes`).
/// There is no second voting backend, so the mirror stays off.
library;

/// Always false. Feature votes are not mirrored to another backend.
bool get isAppwriteFeatureVotingMirrorEnabled => false;
