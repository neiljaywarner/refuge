#!/usr/bin/env node
/**
 * Read-only Belong V1 web/PWA smoke checks.
 *
 * Loads the public sign-in surface only. Never signs in, registers, or posts.
 * Production hostnames are refused by host_guard.mjs.
 */

import { mkdir, writeFile } from 'node:fs/promises';
import path from 'node:path';

import { assertSafeSmokeUrl } from './host_guard.mjs';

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

async function fetchStatus(url) {
  const response = await fetch(url, { redirect: 'manual' });
  return { status: response.status, headers: response.headers, response };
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

async function checkStaticAssets(baseUrl, failures) {
  const results = [];
  for (const pathname of REQUIRED_PATHS) {
    const url = joinUrl(baseUrl, pathname);
    const { status } = await fetchStatus(url);
    results.push({ path: pathname, status });
    if (status !== 200) {
      failures.push(`HTTP ${status} for ${pathname} (expected 200)`);
    } else {
      console.log(`HTTP 200 ${pathname}`);
    }
  }

  const manifestUrl = joinUrl(baseUrl, '/manifest.json');
  const manifestResponse = await fetch(manifestUrl);
  if (manifestResponse.status !== 200) {
    failures.push(`manifest.json HTTP ${manifestResponse.status}`);
    return { results, icons: [] };
  }

  const manifest = await manifestResponse.json();
  const icons = Array.isArray(manifest.icons) ? manifest.icons : [];
  const iconResults = [];
  const requiredIcons = [
    { sizes: '192x192', purpose: null },
    { sizes: '512x512', purpose: null },
    { sizes: '192x192', purpose: 'maskable' },
    { sizes: '512x512', purpose: 'maskable' },
  ];

  for (const needed of requiredIcons) {
    const match = icons.find((icon) => {
      const sizes = String(icon.sizes ?? '');
      const purpose = icon.purpose ? String(icon.purpose) : null;
      if (needed.purpose === 'maskable') {
        return sizes.includes(needed.sizes) && purpose && purpose.includes('maskable');
      }
      return sizes.includes(needed.sizes) && (!purpose || purpose === 'any');
    });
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
    const iconUrl = joinUrl(baseUrl, src);
    const { status } = await fetchStatus(iconUrl);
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

async function checkViewport(browser, baseUrl, viewport, artifactDir, timeoutMs, failures) {
  const context = await browser.newContext({
    viewport: { width: viewport.width, height: viewport.height },
    ignoreHTTPSErrors: false,
  });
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

  const label = `${viewport.name} ${viewport.width}x${viewport.height}`;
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

    const screenshotPath = path.join(
      artifactDir,
      `${viewport.name}-${viewport.width}x${viewport.height}.png`,
    );
    await page.screenshot({ path: screenshotPath, fullPage: true });
    console.log(`${label}: screenshot ${screenshotPath}`);
    console.log(`${label}: sign-in semantics present`);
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
  const staticReport = await checkStaticAssets(baseUrl, failures);
  const root = await fetchStatus(baseUrl);
  console.log(
    `Root security headers (informational): ${JSON.stringify(headerMap(root.headers))}`,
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

main().catch((error) => {
  console.error(error instanceof Error ? error.message : String(error));
  process.exitCode = 1;
});
