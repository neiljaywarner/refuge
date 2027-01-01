Feature: Self-hosted RackNerd media storage gateway (Part of #1247, #999)
  To remove the Firebase Cloud Storage billing blocker and avoid free tiers
  that pause, non-production builds can opt into a self-hosted HTTPS media
  storage gateway behind `--dart-define=STORAGE_BACKEND=gateway`. Production
  stays locked to Firebase until cutover.

  Scenario: Production stays locked to Firebase even when gateway is requested
    Given the app flavor is production
    And STORAGE_BACKEND is set to "gateway"
    When resolving the storage backend mode
    Then the resolved mode is firebase

  Scenario: Non-production opts into the self-hosted gateway
    Given the app flavor is non-production
    And STORAGE_BACKEND is set to "gateway"
    When resolving the storage backend mode
    Then the resolved mode is gateway

  Scenario: Member uploads an avatar to the self-hosted gateway
    Given a GatewayStorageRepository configured for an HTTPS origin
    And the member has a valid bearer token
    When the member uploads a 12-byte PNG avatar named "avatar.png"
    Then the client sends a POST request to "/api/media/upload" with the Authorization header
    And returns the validated HTTPS download URL from the gateway

  Scenario: Oversized or unsupported uploads are rejected before hitting the network
    Given a GatewayStorageRepository configured for an HTTPS origin
    When a member tries to upload an executable ".exe" avatar
    Then a GatewayStorageException is thrown before any HTTP request is sent
    When a member tries to upload an avatar larger than 5 MiB
    Then a GatewayStorageException is thrown before any HTTP request is sent

  Scenario: Gateway refuses an insecure non-loopback HTTP origin
    Given an origin of "http://media.example.com"
    When constructing GatewayStorageRepository
    Then an ArgumentError is thrown

  Scenario: Gateway errors never leak bearer tokens
    Given a GatewayStorageRepository returning HTTP 401 for an upload
    When the member uploads a valid PNG avatar
    Then a GatewayStorageException is thrown with status 401
    And the exception message does not contain the bearer token
