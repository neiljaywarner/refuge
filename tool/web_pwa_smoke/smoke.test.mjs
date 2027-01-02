import assert from 'node:assert/strict';
import http from 'node:http';
import { describe, it } from 'node:test';

import {
  fetchChecked,
  fetchStatus,
  followGuardedRedirects,
  iconMatchesRequired,
  installReadOnlyRoute,
  resolveManifestIconUrl,
} from './smoke.mjs';

const PRODUCTION_ICON = 'https://belongonthespectrum.web.app/icons/Icon-192.png';
const SERVER_CLOSE_TIMEOUT_MS = 5000;
const BROWSER_CLOSE_TIMEOUT_MS = 5000;

function trackSockets(server) {
  const sockets = new Set();
  server.on('connection', (socket) => {
    sockets.add(socket);
    socket.on('close', () => sockets.delete(socket));
  });
  return sockets;
}

function listen(server) {
  return new Promise((resolve, reject) => {
    server.listen(0, '127.0.0.1', () => {
      const address = server.address();
      if (!address || typeof address === 'string') {
        reject(new Error('expected TCP address'));
        return;
      }
      resolve(`http://127.0.0.1:${address.port}`);
    });
    server.on('error', reject);
  });
}

function destroySockets(sockets) {
  for (const socket of sockets) {
    socket.destroy();
  }
  sockets.clear();
}

function closeServer(server, sockets, timeoutMs = SERVER_CLOSE_TIMEOUT_MS) {
  destroySockets(sockets);
  server.closeAllConnections?.();
  server.closeIdleConnections?.();
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      destroySockets(sockets);
      reject(new Error(`server close timed out after ${timeoutMs}ms`));
    }, timeoutMs);
    server.close((error) => {
      clearTimeout(timer);
      if (error && error.code !== 'ERR_SERVER_NOT_RUNNING') {
        reject(error);
        return;
      }
      resolve();
    });
  });
}

async function closeBrowser(browser, timeoutMs = BROWSER_CLOSE_TIMEOUT_MS) {
  let timer;
  try {
    await Promise.race([
      browser.close(),
      new Promise((_, reject) => {
        timer = setTimeout(() => {
          reject(new Error(`browser close timed out after ${timeoutMs}ms`));
        }, timeoutMs);
      }),
    ]);
  } finally {
    clearTimeout(timer);
  }
}

async function withSmokeServer(handler, run) {
  const server = http.createServer(handler);
  const sockets = trackSockets(server);
  try {
    const origin = await listen(server);
    return await run({ origin, server });
  } finally {
    await closeServer(server, sockets);
  }
}

async function withSmokeBrowser({ handler, launchBrowser, onServer }, run) {
  const server = http.createServer(handler);
  const sockets = trackSockets(server);
  let browser;
  try {
    const origin = await listen(server);
    onServer?.(server);
    browser = await launchBrowser();
    return await run({ origin, browser, server });
  } finally {
    try {
      if (browser) {
        await closeBrowser(browser);
      }
    } finally {
      await closeServer(server, sockets);
    }
  }
}

async function waitForFailure(failures, needle, timeoutMs) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (failures.some((failure) => failure.includes(needle))) {
      return;
    }
    await new Promise((resolve) => setTimeout(resolve, 25));
  }
  throw new Error(`timed out after ${timeoutMs}ms waiting for failure containing ${needle}`);
}

describe('web/PWA smoke helpers', () => {
  it('resolves manifest icon src against the manifest URL', () => {
    assert.equal(
      resolveManifestIconUrl('icons/Icon-192.png', 'http://127.0.0.1:8096/manifest.json'),
      'http://127.0.0.1:8096/icons/Icon-192.png',
    );
    assert.equal(
      resolveManifestIconUrl('Icon-192.png', 'http://127.0.0.1:8096/pwa/manifest.json'),
      'http://127.0.0.1:8096/pwa/Icon-192.png',
    );
  });

  it('treats space-separated icon purpose tokens independently and defaults to any', () => {
    assert.equal(iconMatchesRequired({ sizes: '192x192' }, { sizes: '192x192', purpose: null }), true);
    assert.equal(
      iconMatchesRequired(
        { sizes: '192x192', purpose: 'any maskable' },
        { sizes: '192x192', purpose: null },
      ),
      true,
    );
    assert.equal(
      iconMatchesRequired(
        { sizes: '192x192', purpose: 'any maskable' },
        { sizes: '192x192', purpose: 'maskable' },
      ),
      true,
    );
    assert.equal(
      iconMatchesRequired(
        { sizes: '192x192', purpose: 'maskable' },
        { sizes: '192x192', purpose: null },
      ),
      false,
    );
  });

  it('matches icon sizes as whole tokens and rejects substring lookalikes', () => {
    assert.equal(iconMatchesRequired({ sizes: '192x192' }, { sizes: '192x192', purpose: null }), true);
    assert.equal(
      iconMatchesRequired({ sizes: '192x192 512x512' }, { sizes: '192x192', purpose: null }),
      true,
    );
    assert.equal(
      iconMatchesRequired({ sizes: '192x192 512x512' }, { sizes: '512x512', purpose: null }),
      true,
    );
    assert.equal(iconMatchesRequired({ sizes: '1192x192' }, { sizes: '192x192', purpose: null }), false);
    assert.equal(iconMatchesRequired({ sizes: '192x1920' }, { sizes: '192x192', purpose: null }), false);
  });

  it('aborts static fetches when --timeout-ms elapses, including a stalled body', { timeout: 8000 }, async () => {
    const timeoutMs = 1000;
    await withSmokeServer((request, response) => {
      if (request.url === '/slow-headers') {
        return;
      }
      response.writeHead(200, { 'content-type': 'application/json' });
      response.write('{"icons":[');
    }, async ({ origin }) => {
      await assert.rejects(() => fetchStatus(`${origin}/slow-headers`, timeoutMs), /abort|timeout/i);
      const fetched = await fetchStatus(`${origin}/slow-body`, timeoutMs);
      assert.equal(fetched.status, 200);
      await assert.rejects(() => fetched.response.json(), /abort|timeout/i);
    });
  });

  it('refuses a loopback redirect to production without requesting the production host', async () => {
    const requested = [];
    const fetchImpl = async (url) => {
      requested.push(String(url));
      if (String(url).startsWith('http://127.0.0.1:')) {
        return new Response(null, {
          status: 302,
          headers: { Location: PRODUCTION_ICON },
        });
      }
      throw new Error(`unexpected fetch ${url}`);
    };

    await assert.rejects(
      () =>
        followGuardedRedirects('http://127.0.0.1:8096/icons/Icon-192.png', {
          fetchImpl,
          timeoutMs: 1000,
        }),
      /production hostname/,
    );
    assert.deepEqual(requested, ['http://127.0.0.1:8096/icons/Icon-192.png']);
  });

  it('follows a permitted loopback redirect and returns the final response', async () => {
    const fetchImpl = async (url) => {
      if (String(url).endsWith('/from')) {
        return new Response(null, {
          status: 302,
          headers: { Location: '/to' },
        });
      }
      if (String(url).endsWith('/to')) {
        return new Response('ok', { status: 200, headers: { 'content-type': 'text/plain' } });
      }
      throw new Error(`unexpected fetch ${url}`);
    };

    const result = await followGuardedRedirects('http://127.0.0.1:8096/from', {
      fetchImpl,
      timeoutMs: 1000,
    });
    assert.equal(result.status, 200);
    assert.equal(await result.response.text(), 'ok');
  });

  it('records a refused production redirect during static checks', { timeout: 5000 }, async () => {
    await withSmokeServer((request, response) => {
      if (request.url === '/manifest.json') {
        response.writeHead(302, { Location: 'https://belongonthespectrum.web.app/manifest.json' });
        response.end();
        return;
      }
      response.writeHead(200, { 'content-type': 'text/plain' });
      response.end('ok');
    }, async ({ origin }) => {
      const failures = [];
      await fetchChecked(`${origin}/manifest.json`, {
        allowRemote: false,
        failures,
        label: '/manifest.json',
        timeoutMs: 1000,
      });
      assert.equal(
        failures.some((failure) => failure.includes('refused URL') && failure.includes('production')),
        true,
      );
    });
  });

  it('closes the local server when browser launch rejects', { timeout: 5000 }, async () => {
    let server;
    await assert.rejects(
      () =>
        withSmokeBrowser(
          {
            handler: (_request, response) => {
              response.writeHead(200, { 'content-type': 'text/plain' });
              response.end('ok');
            },
            launchBrowser: async () => {
              throw new Error('Chromium is not installed');
            },
            onServer: (started) => {
              server = started;
            },
          },
          async () => {
            throw new Error('launch failure should skip the test body');
          },
        ),
      /Chromium is not installed/,
    );
    assert.equal(server?.listening, false);
  });

  it('closes the local server when browser.close rejects', { timeout: 5000 }, async () => {
    let server;
    await assert.rejects(
      () =>
        withSmokeBrowser(
          {
            handler: (_request, response) => {
              response.writeHead(200, { 'content-type': 'text/plain' });
              response.end('ok');
            },
            launchBrowser: async () => ({
              close: async () => {
                throw new Error('browser close failed');
              },
            }),
            onServer: (started) => {
              server = started;
            },
          },
          async () => {},
        ),
      /browser close failed/,
    );
    assert.equal(server?.listening, false);
  });

  it('aborts a browser subresource redirect to production before the production request is sent', { timeout: 20000 }, async (t) => {
    let chromium;
    try {
      ({ chromium } = await import('playwright'));
    } catch {
      t.skip('Playwright is not installed');
      return;
    }

    await withSmokeBrowser(
      {
        handler: (request, response) => {
          if (request.url === '/') {
            response.writeHead(200, { 'content-type': 'text/html' });
            response.end('<img src="/redir.png"><img src="/ok.png">');
            return;
          }
          if (request.url === '/redir.png') {
            response.writeHead(302, { Location: PRODUCTION_ICON });
            response.end();
            return;
          }
          if (request.url === '/loop') {
            response.writeHead(302, { Location: '/ok.png' });
            response.end();
            return;
          }
          response.writeHead(200, { 'content-type': 'image/png' });
          response.end('png');
        },
        launchBrowser: () =>
          chromium.launch({
            headless: true,
            args: ['--no-sandbox', '--disable-dev-shm-usage'],
          }),
      },
      async ({ origin, browser }) => {
        const failures = [];
        const context = await browser.newContext();
        try {
          await installReadOnlyRoute(context, failures, 'test', 5000);
          const page = await context.newPage();
          const productionRequests = [];
          page.on('request', (request) => {
            if (request.url().includes('belongonthespectrum.web.app')) {
              productionRequests.push(request.url());
            }
          });
          await page.goto(`${origin}/`, { waitUntil: 'load', timeout: 10000 });
          await waitForFailure(failures, 'production', 5000);
          assert.equal(productionRequests.length, 0);
          assert.equal(
            failures.some((failure) => failure.includes('production')),
            true,
          );

          const loopPage = await context.newPage();
          const loopResponse = await loopPage.goto(`${origin}/loop`, {
            waitUntil: 'load',
            timeout: 10000,
          });
          assert.equal(loopResponse?.status(), 200);
        } finally {
          await context.close();
        }
      },
    );
  });
});
