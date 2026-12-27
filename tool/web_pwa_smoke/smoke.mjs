#!/usr/bin/env node
/**
 * Read-only Belong V1 web/PWA smoke checks.
 *
 * Loads the public sign-in surface only. Never signs in, registers, or posts.
 * Production hostnames are refused by host_guard.mjs.
 */

import { mkdir, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import { assertSafeSmokeUrl, isProductionHost, normalizeHostname } from './host_guard.mjs';

const REQUIRED_PATHS = ['/', '/index.html', '/manifest.json', '/version.json'];
const SIGN_IN_IDENTIFIERS = [
  'sign_in_title',
  'sign_in_forgot_password_help',
  'sign_in_resend_verification_help',
];
const VIEWPORTS = [
  { name: 'desktop', width: 1280, height: 800 },
  { name: 'mobile', width: 390, height: 844 },
];
const SECURITY_HEADERS = [
  'strict-transport-security',
  'content-security-policy',
  'x-frame-options',
  'x-content-type-options',
  'referrer-policy',
  'permissions-policy',
];
const WRITE_METHODS = new Set(['POST', 'PUT', 'PATCH', 'DELETE']);
const STUB_HOSTS = [
  'firebaseinstallations.googleapis.com',
  'firebaseremoteconfig.googleapis.com',
  'firebaseremoteconfigrealtime.googleapis.com',
  'www.google-analytics.com',
  'analytics.google.com',
  'region1.google-analytics.com',
  'app-measurement.com',
  'www.googletagmanager.com',
];
const STUB_HOST_SUFFIXES = ['.google-analytics.com', '.app-measurement.com', '.analytics.google.com'];
const STUB_CORS_HEADERS = {
  'access-control-allow-origin': '*',
  'access-control-allow-methods': 'GET,POST,PUT,PATCH,DELETE,OPTIONS',
  'access-control-allow-headers': '*',
};

function parseArgs(argv) {
  const options = {
    url: '',
    artifactDir: 'scratch/web-pwa-smoke',
    allowRemote: false,
    timeoutMs: 60000,
  };
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === '--url') {
      options.url = argv[++i] ?? '';
    } else if (arg === '--artifact-dir') {
      options.artifactDir = argv[++i] ?? options.artifactDir;
    } else if (arg === '--allow-remote') {
      options.allowRemote = true;
    } else if (arg === '--timeout-ms') {
      options.timeoutMs = Number(argv[++i] ?? options.timeoutMs);
    } else if (arg === '--help' || arg === '-h') {
      options.help = true;
    } else {
      throw new Error(`Unknown argument: ${arg}`);
    }
  }
  return options;
}

function joinUrl(base, pathname) {
  return new URL(pathname, base.endsWith('/') ? base : `${base}/`).toString();
}

export function resolveManifestIconUrl(src, manifestUrl) {
  return new URL(src, manifestUrl).toString();
}

export function iconPurposeTokens(purpose) {
  if (purpose == null || String(purpose).trim() === '') {
    return ['any'];
  }
  return String(purpose)
    .trim()
    .split(/\s+/)
    .filter(Boolean);
}

export function iconSizeTokens(sizes) {
  if (sizes == null || String(sizes).trim() === '') {
    return [];
  }
  return String(sizes)
    .trim()
    .split(/\s+/)
    .filter(Boolean);
}

export function iconMatchesRequired(icon, needed) {
  if (!iconSizeTokens(icon.sizes).includes(needed.sizes)) {
    return false;
  }
  const tokens = iconPurposeTokens(icon.purpose);
  if (needed.purpose === 'maskable') {
    return tokens.includes('maskable');
  }
  return tokens.includes('any');
}

function timeoutSignal(timeoutMs) {
  const ms = Number(timeoutMs);
  if (!Number.isFinite(ms) || ms <= 0) {
    return undefined;
  }
  return AbortSignal.timeout(ms);
}

export async function fetchStatus(url, timeoutMs) {
  const response = await fetch(url, { redirect: 'manual', signal: timeoutSignal(timeoutMs) });
  return { status: response.status, headers: response.headers, response };
}

export function assertSafeBrowserUrl(rawUrl) {
  let parsed;
  try {
    parsed = new URL(rawUrl);
  } catch {
    throw new Error(`Invalid URL: ${rawUrl}`);
  }
  if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') {
    throw new Error(`Refusing non-HTTP smoke URL: ${rawUrl}`);
  }
  const host = normalizeHostname(parsed.hostname);
  if (isProductionHost(host)) {
    throw new Error(
      `Refusing production hostname "${host}". The web/PWA smoke suite never targets production hosting.`,
    );
  }
  return parsed;
}

function redirectLocation(headers) {
  return headerValue(headers, 'location');
}

async function defaultRedirectFetch(url, timeoutMs) {
  const result = await fetchStatus(url, timeoutMs);
  return result.response;
}

export async function followGuardedRedirects(
  url,
  { fetchImpl = defaultRedirectFetch, timeoutMs = 60000, maxHops = 20 } = {},
) {
  let current = url;
  for (let hop = 0; hop <= maxHops; hop += 1) {
    assertSafeBrowserUrl(current);
    const response = await fetchImpl(current, timeoutMs);
    const status = response.status;
    if (status >= 300 && status < 400) {
      const location = redirectLocation(response.headers);
      if (!location) {
        return { status, headers: response.headers, response, url: current };
      }
      current = new URL(location, current).toString();
      assertSafeBrowserUrl(current);
      continue;
    }
    return { status, headers: response.headers, response, url: current };
  }
  throw new Error(`Too many redirects starting from ${url}`);
}

function headerValue(headers, name) {
  if (!headers) {
    return null;
  }
  if (typeof headers.get === 'function') {
    return headers.get(name);
  }
  const match = Object.entries(headers).find(([key]) => key.toLowerCase() === name);
  return match ? match[1] : null;
}

function headerMap(headers) {
  const out = {};
  for (const name of SECURITY_HEADERS) {
    out[name] = headerValue(headers, name);
  }
  return out;
}

function isStubHost(hostname) {
  const host = normalizeHostname(hostname);
  if (STUB_HOSTS.includes(host)) {
    return true;
  }
  return STUB_HOST_SUFFIXES.some((suffix) => host.endsWith(suffix));
}

function stubBodyFor(hostname) {
  const host = normalizeHostname(hostname);
  if (host === 'firebaseinstallations.googleapis.com') {
    return JSON.stringify({
      name: 'projects/belong-smoke/installations/local-smoke',
      fid: 'localSmokeFid0000000001',
      refreshToken: 'local-smoke-refresh-token',
      authToken: {
        token: 'local-smoke-auth-token',
        expiresIn: '604800s',
      },
    });
  }
  return '{}';
}

export async function fetchChecked(url, { allowRemote, failures, label, timeoutMs }) {
  try {
    assertSafeSmokeUrl(url, { allowRemote });
  } catch (error) {
    failures.push(`${label}: ${error instanceof Error ? error.message : String(error)}`);
    return null;
  }

  const result = await fetchStatus(url, timeoutMs);
  if (result.status >= 300 && result.status < 400) {
    const location = headerValue(result.headers, 'location');
    if (location) {
      const next = new URL(location, url).toString();
      try {
        assertSafeSmokeUrl(next, { allowRemote });
        failures.push(`${label}: HTTP ${result.status} redirect to ${next}`);
      } catch (error) {
        failures.push(
          `${label}: HTTP ${result.status} redirect to refused URL (${error instanceof Error ? error.message : String(error)})`,
        );
      }
    } else {
      failures.push(`${label}: HTTP ${result.status} redirect`);
    }
  }
  return result;
}

async function checkStaticAssets(baseUrl, failures, allowRemote, timeoutMs) {
  const results = [];
  for (const pathname of REQUIRED_PATHS) {
    const url = joinUrl(baseUrl, pathname);
    const fetched = await fetchChecked(url, {
      allowRemote,
      failures,
      label: pathname,
      timeoutMs,
    });
    const status = fetched?.status ?? 0;
    results.push({ path: pathname, status });
    if (status !== 200) {
      failures.push(`HTTP ${status} for ${pathname} (expected 200)`);
    } else {
      console.log(`HTTP 200 ${pathname}`);
    }
  }

  const manifestUrl = joinUrl(baseUrl, '/manifest.json');
  const manifestFetched = await fetchChecked(manifestUrl, {
    allowRemote,
    failures,
    label: '/manifest.json',
    timeoutMs,
  });
  if (!manifestFetched || manifestFetched.status !== 200) {
    failures.push(`manifest.json HTTP ${manifestFetched?.status ?? 0}`);
    return { results, icons: [] };
  }

  const manifest = await manifestFetched.response.json();
  const icons = Array.isArray(manifest.icons) ? manifest.icons : [];
  const iconResults = [];
  const requiredIcons = [
    { sizes: '192x192', purpose: null },
    { sizes: '512x512', purpose: null },
    { sizes: '192x192', purpose: 'maskable' },
    { sizes: '512x512', purpose: 'maskable' },
  ];

  for (const needed of requiredIcons) {
    const match = icons.find((icon) => iconMatchesRequired(icon, needed));
    if (!match) {
      failures.push(
        `manifest.json missing ${needed.purpose ?? 'any'} icon sized ${needed.sizes}`,
      );
    }
  }

  for (const icon of icons) {
    const src = icon?.src;
    if (!src) {
      failures.push('manifest icon is missing src');
      continue;
    }
    const iconUrl = resolveManifestIconUrl(src, manifestUrl);
    const fetched = await fetchChecked(iconUrl, {
      allowRemote,
      failures,
      label: `manifest icon ${src}`,
      timeoutMs,
    });
    const status = fetched?.status ?? 0;
    iconResults.push({ src, status, sizes: icon.sizes, purpose: icon.purpose ?? 'any' });
    if (status !== 200) {
      failures.push(`HTTP ${status} for manifest icon ${src} (expected 200)`);
    } else {
      console.log(`HTTP 200 icon ${src}`);
    }
  }

  return { results, icons: iconResults, manifestName: manifest.name, display: manifest.display };
}

async function launchBrowser() {
  const { chromium } = await import('playwright');
  const args = ['--no-sandbox', '--disable-dev-shm-usage'];
  try {
    return await chromium.launch({ headless: true, args });
  } catch (bundledError) {
    try {
      return await chromium.launch({ headless: true, channel: 'chrome', args });
    } catch (chromeError) {
      throw new Error(
        `Unable to launch Chromium or Chrome. Bundled: ${bundledError.message}. Chrome: ${chromeError.message}`,
      );
    }
  }
}

async function fulfillStub(route, hostname, method) {
  await route.fulfill({
    status: method === 'OPTIONS' ? 204 : 200,
    contentType: 'application/json',
    headers: STUB_CORS_HEADERS,
    body: method === 'OPTIONS' ? '' : stubBodyFor(hostname),
  });
}

async function fetchRouteHop(route, url, timeoutMs, firstHop) {
  const options = { maxRedirects: 0, timeout: timeoutMs };
  if (!firstHop) {
    const original = new URL(route.request().url());
    const next = new URL(url);
    if (original.protocol !== next.protocol) {
      const headers = { ...route.request().headers() };
      delete headers.host;
      delete headers['content-length'];
      const init = {
        method: route.request().method(),
        headers,
        redirect: 'manual',
        signal: timeoutSignal(timeoutMs),
      };
      const fetched = await fetch(url, init);
      const body = Buffer.from(await fetched.arrayBuffer());
      return {
        kind: 'node',
        status: fetched.status,
        headers: fetched.headers,
        body,
      };
    }
    options.url = url;
  }
  const response = await route.fetch(options);
  return { kind: 'playwright', status: response.status(), headers: response.headers(), response };
}

async function fulfillValidatedRoute(route, hop) {
  if (hop.kind === 'playwright') {
    await route.fulfill({ response: hop.response });
    return;
  }
  const headers = {};
  for (const [key, value] of hop.headers.entries()) {
    headers[key] = value;
  }
  await route.fulfill({
    status: hop.status,
    headers,
    body: hop.body,
  });
}

export async function installReadOnlyRoute(context, failures, label, timeoutMs = 60000) {
  await context.route('**/*', async (route) => {
    const request = route.request();
    const requestUrl = request.url();
    let parsed;
    try {
      parsed = assertSafeBrowserUrl(requestUrl);
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      if (message.includes('production hostname')) {
        failures.push(
          `${label}: refused production request ${request.method()} ${normalizeHostname(new URL(requestUrl).hostname)}`,
        );
        await route.abort();
        return;
      }
      await route.continue();
      return;
    }

    const method = request.method().toUpperCase();
    if (method === 'OPTIONS' || WRITE_METHODS.has(method) || isStubHost(parsed.hostname)) {
      await fulfillStub(route, parsed.hostname, method);
      return;
    }

    try {
      let current = requestUrl;
      let hop = await fetchRouteHop(route, current, timeoutMs, true);
      for (let i = 0; i < 20; i += 1) {
        if (hop.status < 300 || hop.status >= 400) {
          await fulfillValidatedRoute(route, hop);
          return;
        }
        const location = redirectLocation(hop.headers);
        if (!location) {
          await fulfillValidatedRoute(route, hop);
          return;
        }
        current = new URL(location, current).toString();
        try {
          parsed = assertSafeBrowserUrl(current);
        } catch (error) {
          failures.push(
            `${label}: refused production redirect ${request.method()} ${normalizeHostname(new URL(current).hostname)} (${error instanceof Error ? error.message : String(error)})`,
          );
          await route.abort();
          return;
        }
        if (isStubHost(parsed.hostname)) {
          await fulfillStub(route, parsed.hostname, 'GET');
          return;
        }
        hop = await fetchRouteHop(route, current, timeoutMs, false);
      }
      failures.push(`${label}: too many redirects for ${request.method()} ${requestUrl}`);
      await route.abort();
    } catch (error) {
      failures.push(
        `${label}: route fetch failed for ${request.method()} ${requestUrl} (${error instanceof Error ? error.message : String(error)})`,
      );
      await route.abort();
    }
  });
}

async function enableFlutterSemantics(page) {
  const placeholder = page.locator('flt-semantics-placeholder');
  try {
    if ((await placeholder.count()) > 0) {
      await placeholder.first().click({ force: true, timeout: 5000 });
    }
  } catch {
    // The app may already publish semantics (SemanticsBinding.ensureSemantics).
  }
  await page.evaluate(() => {
    const el = document.querySelector('flt-semantics-placeholder');
    if (el instanceof HTMLElement) {
      el.click();
    }
  });
}

async function identifierPresent(page, identifier) {
  return page.evaluate((id) => {
    const selectors = [
      `[flt-semantics-identifier="${id}"]`,
      `[id="${id}"]`,
      `[aria-label][flt-semantics-identifier="${id}"]`,
    ];
    if (selectors.some((selector) => document.querySelector(selector))) {
      return true;
    }
    const nodes = document.querySelectorAll('flt-semantics, [flt-semantics-identifier]');
    for (const node of nodes) {
      if (node.getAttribute('flt-semantics-identifier') === id) {
        return true;
      }
      if (node.id === id) {
        return true;
      }
    }
    return false;
  }, identifier);
}

async function waitForSignInSemantics(page, timeoutMs) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    await enableFlutterSemantics(page);
    const missing = [];
    for (const identifier of SIGN_IN_IDENTIFIERS) {
      if (!(await identifierPresent(page, identifier))) {
        missing.push(identifier);
      }
    }
    if (missing.length === 0) {
      return;
    }
    await page.waitForTimeout(250);
  }
  const missing = [];
  for (const identifier of SIGN_IN_IDENTIFIERS) {
    if (!(await identifierPresent(page, identifier))) {
      missing.push(identifier);
    }
  }
  throw new Error(`Sign-in semantics missing: ${missing.join(', ')}`);
}

async function readServiceWorkerState(page) {
  return page.evaluate(async () => {
    if (!('serviceWorker' in navigator)) {
      return { supported: false, registrations: 0, scopes: [] };
    }
    const registrations = await navigator.serviceWorker.getRegistrations();
    return {
      supported: true,
      registrations: registrations.length,
      scopes: registrations.map((registration) => registration.scope),
      controller: Boolean(navigator.serviceWorker.controller),
    };
  });
}

function collectViewportFailures(label, pageErrors, consoleErrors, failedRequests, httpErrors, failures) {
  if (pageErrors.length > 0) {
    failures.push(`${label}: uncaught page errors: ${pageErrors.join(' | ')}`);
  }
  if (consoleErrors.length > 0) {
    failures.push(`${label}: console errors: ${consoleErrors.join(' | ')}`);
  }
  if (failedRequests.length > 0) {
    failures.push(`${label}: failed network requests: ${failedRequests.join(' | ')}`);
  }
  if (httpErrors.length > 0) {
    failures.push(`${label}: HTTP >= 400 responses: ${httpErrors.join(' | ')}`);
  }
}

async function checkViewport(browser, baseUrl, viewport, artifactDir, timeoutMs, failures) {
  const context = await browser.newContext({
    viewport: { width: viewport.width, height: viewport.height },
    ignoreHTTPSErrors: false,
  });
  const label = `${viewport.name} ${viewport.width}x${viewport.height}`;
  await installReadOnlyRoute(context, failures, label, timeoutMs);
  const page = await context.newPage();
  const pageErrors = [];
  const consoleErrors = [];
  const failedRequests = [];
  const httpErrors = [];

  page.on('pageerror', (error) => {
    pageErrors.push(String(error));
  });
  page.on('console', (message) => {
    if (message.type() === 'error') {
      consoleErrors.push(message.text());
    }
  });
  page.on('requestfailed', (request) => {
    failedRequests.push(`${request.method()} ${request.url()} (${request.failure()?.errorText})`);
  });
  page.on('response', (response) => {
    if (response.status() >= 400) {
      httpErrors.push(`${response.status()} ${response.url()}`);
    }
  });

  try {
    const response = await page.goto(baseUrl, { waitUntil: 'networkidle', timeout: timeoutMs });
    const status = response?.status() ?? 0;
    if (status !== 200) {
      failures.push(`${label}: document HTTP ${status} (expected 200)`);
    }

    const headers = response ? headerMap(response.headers()) : {};
    console.log(`${label}: security headers (informational): ${JSON.stringify(headers)}`);

    await waitForSignInSemantics(page, timeoutMs);
    await page.waitForFunction(() => !document.getElementById('belong-splash'), null, {
      timeout: timeoutMs,
    });

    const swState = await readServiceWorkerState(page);
    console.log(`${label}: service worker (informational): ${JSON.stringify(swState)}`);

    const screenshotPath = path.join(
      artifactDir,
      `${viewport.name}-${viewport.width}x${viewport.height}.png`,
    );
    await page.screenshot({ path: screenshotPath, fullPage: true });
    console.log(`${label}: screenshot ${screenshotPath}`);
    console.log(`${label}: sign-in semantics present`);
    collectViewportFailures(
      label,
      pageErrors,
      consoleErrors,
      failedRequests,
      httpErrors,
      failures,
    );
  } catch (error) {
    failures.push(`${label}: ${error instanceof Error ? error.message : String(error)}`);
    try {
      const screenshotPath = path.join(
        artifactDir,
        `${viewport.name}-${viewport.width}x${viewport.height}-failure.png`,
      );
      await page.screenshot({ path: screenshotPath, fullPage: true });
    } catch {
      // Keep the original failure.
    }
    collectViewportFailures(
      label,
      pageErrors,
      consoleErrors,
      failedRequests,
      httpErrors,
      failures,
    );
  } finally {
    await context.close();
  }
}

async function main() {
  const options = parseArgs(process.argv.slice(2));
  if (options.help) {
    console.log(
      'Usage: node smoke.mjs --url http://127.0.0.1:<port> [--artifact-dir DIR] [--allow-remote]',
    );
    return;
  }
  if (!options.url) {
    throw new Error('Missing --url');
  }

  const parsed = assertSafeSmokeUrl(options.url, { allowRemote: options.allowRemote });
  const baseUrl = parsed.toString();
  const failures = [];

  await mkdir(options.artifactDir, { recursive: true });

  console.log(`Read-only web/PWA smoke against ${parsed.origin}`);
  const staticReport = await checkStaticAssets(
    baseUrl,
    failures,
    options.allowRemote,
    options.timeoutMs,
  );
  const root = await fetchChecked(baseUrl, {
    allowRemote: options.allowRemote,
    failures,
    label: 'root',
    timeoutMs: options.timeoutMs,
  });
  console.log(
    `Root security headers (informational): ${JSON.stringify(headerMap(root?.headers))}`,
  );

  const browser = await launchBrowser();
  try {
    for (const viewport of VIEWPORTS) {
      await checkViewport(
        browser,
        baseUrl,
        viewport,
        options.artifactDir,
        options.timeoutMs,
        failures,
      );
    }
  } finally {
    await browser.close();
  }

  const report = {
    origin: parsed.origin,
    static: staticReport,
    failures,
  };
  await writeFile(
    path.join(options.artifactDir, 'report.json'),
    `${JSON.stringify(report, null, 2)}\n`,
  );

  if (failures.length > 0) {
    console.error('Web/PWA smoke failed:');
    for (const failure of failures) {
      console.error(`- ${failure}`);
    }
    process.exitCode = 1;
    return;
  }
  console.log('Web/PWA smoke passed at 1280x800 and 390x844.');
}

const isDirectRun =
  Boolean(process.argv[1]) &&
  path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);

if (isDirectRun) {
  main().catch((error) => {
    console.error(error instanceof Error ? error.message : String(error));
    process.exitCode = 1;
  });
}
