import 'dart:io';

/// Route groups a tenant can turn off without a code change.
enum ApiModule { messages, push, votes, feedback, sessionAudit, backup, accountDeletion }

/// One preprod tenant. Bema is a second entry in `config/tenants.yaml`.
class const Tenant({
  required final String slug,
  required final String displayName,
  required final String firebaseProjectId,
  required final List<String> hosts,
  required final List<String> origins,
  required final Map<String, String> theme,
  required final Map<String, bool> modules,
}) {
  bool allows(ApiModule module) => modules[module.name] == true;

  /// False while the Firebase project id is still a shipped placeholder.
  bool get configured => !firebaseProjectId.endsWith('-placeholder');

  Tenant copyWith({Map<String, bool>? modules}) => Tenant(
    slug: slug,
    displayName: displayName,
    firebaseProjectId: firebaseProjectId,
    hosts: hosts,
    origins: origins,
    theme: theme,
    modules: modules ?? this.modules,
  );

  static const belong = Tenant(
    slug: 'belong',
    displayName: 'Belong',
    firebaseProjectId: 'belongonthespectrum',
    hosts: ['belong-preprod.refugesite.com', 'localhost', '127.0.0.1'],
    origins: [
      'https://dev-belongonthespectrum.web.app',
      'https://stg-belongonthespectrum.web.app',
      'https://qa-belongonthespectrum.web.app',
    ],
    theme: {'primary': '#1F4B3A', 'surface': '#F4F7F5'},
    modules: {
      'messages': true,
      'push': true,
      'votes': true,
      'feedback': true,
      'sessionAudit': true,
      'backup': true,
      'accountDeletion': true,
    },
  );
}

/// Host to tenant. An empty host stays Belong so current callers keep working.
class TenantCatalog {
  TenantCatalog(List<Tenant> tenants) : tenants = List.unmodifiable(tenants) {
    if (!tenants.any((tenant) => tenant.slug == 'belong')) {
      throw const FormatException('tenant config must include belong');
    }
    final seen = <String>{};
    for (final tenant in tenants) {
      for (final host in tenant.hosts) {
        if (!seen.add(host)) throw FormatException('host $host is listed twice');
      }
    }
  }

  final List<Tenant> tenants;

  factory TenantCatalog.loadDefault([Map<String, String> env = const {}]) =>
      TenantCatalog.parse(File('config/tenants.yaml').readAsStringSync(), env);

  static TenantCatalog parse(String source, [Map<String, String> env = const {}]) =>
      TenantCatalog(_parseTenantList(source, env));

  Tenant get belong => tenants.firstWhere((tenant) => tenant.slug == 'belong');

  Tenant? bySlug(String slug) {
    for (final tenant in tenants) {
      if (tenant.slug == slug) return tenant;
    }
    return null;
  }

  /// Null when [hostHeader] names a host that is not in the config.
  /// A missing host is Belong.
  Tenant? resolveHost(String? hostHeader) {
    final host = hostnameOf(hostHeader);
    if (host == null) return belong;
    for (final tenant in tenants) {
      if (tenant.hosts.contains(host)) return tenant;
    }
    return null;
  }

  TenantCatalog replace(Tenant next) =>
      TenantCatalog([for (final tenant in tenants) tenant.slug == next.slug ? next : tenant]);
}

ApiModule? moduleForPath(String path) => switch (path) {
  '/api/v1/dm-mirror' || '/api/v1/mailbox' => .messages,
  '/api/v1/dm-push' => .push,
  '/api/v1/feature-votes' => .votes,
  '/api/v1/feedback' => .feedback,
  '/api/v1/session-audit' => .sessionAudit,
  '/api/v1/backup/rows' => .backup,
  '/api/v1/account-deletion' => .accountDeletion,
  _ => null,
};

/// Hostname from a Host header, without the port.
String? hostnameOf(String? hostHeader) {
  var raw = hostHeader?.trim().toLowerCase() ?? '';
  if (raw.isEmpty) return null;
  if (raw.startsWith('[')) {
    final end = raw.indexOf(']');
    if (end > 1) return raw.substring(1, end);
  }
  final colon = raw.lastIndexOf(':');
  if (colon > 0 && int.tryParse(raw.substring(colon + 1)) != null) {
    raw = raw.substring(0, colon);
  }
  return raw.isEmpty ? null : raw;
}

List<Tenant> _parseTenantList(String source, Map<String, String> env) {
  final rawTenants = <String, Map<String, Object?>>{};
  String? slug;
  String? section;
  var lineNumber = 0;
  for (final original in source.split('\n')) {
    lineNumber += 1;
    final line = _stripComment(original);
    if (line.trim().isEmpty) continue;
    final indent = line.length - line.trimLeft().length;
    final trimmed = line.trim();
    if (indent == 0) {
      if (!trimmed.endsWith(':')) {
        throw FormatException('tenant name is missing on line $lineNumber');
      }
      slug = trimmed.substring(0, trimmed.length - 1).trim();
      section = null;
      rawTenants[slug] = {};
      continue;
    }
    if (slug == null) throw FormatException('expected a tenant name on line $lineNumber');
    final bucket = rawTenants[slug]!;
    final colon = trimmed.indexOf(':');
    if (colon <= 0) throw FormatException('expected key: value on line $lineNumber');
    final key = trimmed.substring(0, colon).trim();
    final value = trimmed.substring(colon + 1).trim();
    if (value.isEmpty) {
      section = key;
      bucket[key] = <String, Object?>{};
      continue;
    }
    final scalar = _scalar(value);
    if (indent == 2) {
      section = null;
      bucket[key] = scalar;
      continue;
    }
    if (section == null) throw FormatException('nested value has no group on line $lineNumber');
    (bucket[section] as Map<String, Object?>)[key] = scalar;
  }
  return [for (final entry in rawTenants.entries) _tenantFromMap(entry.key, entry.value, env)];
}

Tenant _tenantFromMap(String slug, Map<String, Object?> raw, Map<String, String> env) {
  if (!RegExp(r'^[a-z][a-z0-9-]{0,30}$').hasMatch(slug)) {
    throw FormatException('tenant slug $slug is not valid');
  }
  final project = _env(env, slug, 'FIREBASE_PROJECT_ID') ?? _text(raw['firebaseProjectId']);
  final hosts = _envList(env, slug, 'HOSTS') ?? _strings(raw['hosts'], lowerCase: true);
  if (hosts.isEmpty) throw FormatException('hosts for $slug is required');
  if (project.isEmpty || project.contains(' ')) {
    throw FormatException('firebase project id for $slug is not valid');
  }
  return Tenant(
    slug: slug,
    displayName: _text(raw['displayName']),
    firebaseProjectId: project,
    hosts: hosts,
    origins: _strings(raw['origins']),
    theme: _stringMap(raw['theme']),
    modules: _boolMap(raw['modules']),
  );
}

String _text(Object? value) => value is String ? value.trim() : '';

List<String> _strings(Object? value, {bool lowerCase = false}) {
  if (value is! List) return const [];
  return [
    for (final item in value)
      if (item is String && item.trim().isNotEmpty)
        lowerCase ? item.trim().toLowerCase() : item.trim(),
  ];
}

Map<String, String> _stringMap(Object? value) {
  if (value is! Map) return const {};
  return {
    for (final entry in value.entries)
      if (entry.value is String) entry.key.toString(): entry.value as String,
  };
}

Map<String, bool> _boolMap(Object? value) {
  if (value is! Map) return const {};
  return {
    for (final entry in value.entries)
      if (entry.value is bool) entry.key.toString(): entry.value as bool,
  };
}

String? _env(Map<String, String> env, String slug, String name) {
  final value = env['TENANT_${slug.toUpperCase()}_$name']?.trim() ?? '';
  return value.isEmpty ? null : value;
}

List<String>? _envList(Map<String, String> env, String slug, String name) {
  final value = _env(env, slug, name);
  if (value == null) return null;
  return [
    for (final part in value.split(','))
      if (part.trim().isNotEmpty) part.trim().toLowerCase(),
  ];
}

Object _scalar(String value) {
  if (value == 'true') return true;
  if (value == 'false') return false;
  if (value.startsWith('[') && value.endsWith(']')) {
    final body = value.substring(1, value.length - 1).trim();
    if (body.isEmpty) return const <String>[];
    return [
      for (final part in body.split(','))
        if (part.trim().isNotEmpty) part.trim(),
    ];
  }
  if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
    return value.substring(1, value.length - 1);
  }
  return value;
}

String _stripComment(String line) {
  var quoted = false;
  for (var i = 0; i < line.length; i++) {
    final char = line[i];
    if (char == '"') quoted = !quoted;
    if (char == '#' && !quoted) return line.substring(0, i);
  }
  return line;
}
