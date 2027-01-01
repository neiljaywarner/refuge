enum RhythmTier {
  paused('Paused'),
  gentle('Gentle (1x/wk)'),
  steady('Steady (3x/wk)'),
  firm('Firm (Daily)');

  final String label;

  const RhythmTier(this.label);
}

enum CalibrationSignal {
  more('More'),
  justRight('Just Right'),
  less('Less');

  final String label;

  const CalibrationSignal(this.label);
}

enum GoalVisibility {
  solo('Solo'),
  withFriend('With a Friend');

  final String label;

  const GoalVisibility(this.label);
}

enum CheckInStatus {
  onTrack('On Track', 'Checked In'),
  showingUp('Showing Up', 'Checked In'),
  needGrace('Need Grace', 'Need Grace');

  final String label;
  final String partnerSafeLabel;

  const CheckInStatus(this.label, this.partnerSafeLabel);
}
