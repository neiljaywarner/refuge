// SKELETON: Placeholder client until package:powersync resolves via Forgejo
// hosted pub (see neiljaywarner/refuge-powersync-demo). Pure-Dart auth/CRUD
// stays the write gateway; this type will wrap PowerSyncDatabase later.

/// Contract for the Belong QA offline sync engine. Implementations must not
/// report successful replication until Postgres + PowerSync OE are wired.
abstract interface class BelongPowerSyncClient {
  /// True when endpoint configuration is present (not the same as connected).
  bool get isConfigured;

  /// Opens a sync session. The stub always fails fast without network I/O.
  Future<void> connect();
}

/// In-memory configuration holder for early Belong QA wiring tests.
final class BelongPowerSyncClientStub implements BelongPowerSyncClient {
  /// SKELETON
  const BelongPowerSyncClientStub({this.endpoint});

  /// PowerSync service URL (e.g. belong-qa host `/sync`); unused by the stub.
  final String? endpoint;

  @override
  bool get isConfigured => endpoint != null && endpoint!.trim().isNotEmpty;

  @override
  Future<void> connect() {
    // SKELETON: no fake HTTP/WebSocket success.
    return Future<void>.error(
      UnsupportedError(
        'SKELETON: BelongPowerSyncClient.connect is not implemented.',
      ),
    );
  }
}
