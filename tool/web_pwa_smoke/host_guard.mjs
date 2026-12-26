/**
 * Host allow/deny rules for the read-only web/PWA smoke suite.
 *
 * Production Belong V1 hosting is refused entirely so the suite cannot sign
 * in, register, write, or even load that origin. Local loopback is the
 * default. An explicit --url may point at a non-production origin such as
 * the stable dev hosting site.
 */

export const PRODUCTION_HOSTS = Object.freeze([
  'belongonthespectrum.web.app',
  'belongonthespectrum.firebaseapp.com',
]);

const LOOPBACK_HOSTS = new Set(['127.0.0.1', 'localhost', '::1', '[::1]']);

export function normalizeHostname(hostname) {
  return String(hostname).toLowerCase().replace(/\.+$/, '');
}

export function hostnameOf(rawUrl) {
  let parsed;
  try {
    parsed = new URL(rawUrl);
  } catch {
    throw new Error(`Invalid URL: ${rawUrl}`);
  }
  return normalizeHostname(parsed.hostname);
}

export function isLoopbackHost(hostname) {
  return LOOPBACK_HOSTS.has(normalizeHostname(hostname));
}

export function isProductionHost(hostname) {
  const host = normalizeHostname(hostname);
  if (PRODUCTION_HOSTS.includes(host)) {
    return true;
  }
  // Production Hosting preview channels: belongonthespectrum--<channel>.web.app
  if (host.startsWith('belongonthespectrum--') && host.endsWith('.web.app')) {
    return true;
  }
  if (host.startsWith('belongonthespectrum--') && host.endsWith('.firebaseapp.com')) {
    return true;
  }
  return false;
}

/**
 * Validate a smoke target URL.
 *
 * Loopback is always allowed. Any other origin requires `allowRemote: true`
 * (the --url flag) and must not be a production hostname.
 */
export function assertSafeSmokeUrl(rawUrl, { allowRemote = false } = {}) {
  let parsed;
  try {
    parsed = new URL(rawUrl);
  } catch {
    throw new Error(`Refusing invalid smoke URL: ${rawUrl}`);
  }

  if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
    throw new Error(`Refusing non-HTTP smoke URL: ${rawUrl}`);
  }
  if (parsed.username || parsed.password) {
    throw new Error('Refusing smoke URL that includes credentials.');
  }

  const host = normalizeHostname(parsed.hostname);
  if (isProductionHost(host)) {
    throw new Error(
      `Refusing production hostname "${host}". The web/PWA smoke suite never targets production hosting.`,
    );
  }

  if (isLoopbackHost(host)) {
    return parsed;
  }

  if (!allowRemote) {
    throw new Error(
      `Refusing non-loopback host "${host}". Pass --url only for an explicit non-production origin.`,
    );
  }

  return parsed;
}
