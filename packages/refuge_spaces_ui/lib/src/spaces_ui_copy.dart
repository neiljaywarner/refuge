/// Tenant-facing strings for [SpacesDirectoryView].
///
/// Defaults match Belong 1.0 so a thin wrapper can keep the original screen.
/// Header, subtitle, and empty-state copy stay empty because Belong 1.0 does
/// not render those chrome pieces.
class const SpacesUiCopy({
  final String directoryHeader = '',
  final String directorySubtitle = '',
  final String emptyStateTitle = '',
  final String emptyStateBody = '',
  final String comingSoonLabel = 'Coming Soon',
  final String pendingLabel = 'Pending',
  final String mutedNotificationsTitle = 'Notifications muted in system settings',
  final String mutedNotificationsSubtitle =
      'Tap to adjust calm digest schedules or re-enable later',
  final String openLinkPrefix = 'Open ',
  final String comingSoonHintPrefix = 'Opens the coming soon ',
  final String pendingHintPrefix = 'Opens the pending ',
  final String comingSoonHintSuffix = ' surface',
  final String openSpaceHintPrefix = 'Opens ',
});
