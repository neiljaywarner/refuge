'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { verifyStreamUserToken } = require('../src/stream_token');
const {
  STREAM_USER_TOKEN_TTL_SECONDS,
  handleMintStreamUserToken,
} = require('../src/stream_user_token');

const secret = 'unit-test-stream-secret';
const nowSeconds = 1_700_000_000;

function mockResponse() {
  return {
    statusCode: 0,
    body: undefined,
    headers: {},
    set(name, value) {
      this.headers[name.toLowerCase()] = value;
    },
    status(code) {
      this.statusCode = code;
      return this;
    },
    json(payload) {
      this.body = payload;
    },
    send() {},
  };
}

function signedInRequest(overrides) {
  return {
    method: 'POST',
    headers: {
      authorization: 'Bearer firebase-id-token',
      origin: 'https://dev-belongonthespectrum.web.app',
    },
    body: {},
    ...overrides,
  };
}

function deps(overrides) {
  return {
    verifyIdToken: async () => ({ uid: 'member1' }),
    apiSecret: () => secret,
    nowSeconds: () => nowSeconds,
    ...overrides,
  };
}

function captureLogs(run) {
  const lines = [];
  const original = console.info;
  console.info = (line) => {
    lines.push(String(line));
  };
  return Promise.resolve()
    .then(run)
    .finally(() => {
      console.info = original;
    })
    .then((value) => ({ value, lines }));
}

function assertNoSecretLeak(res, lines) {
  const serialized = JSON.stringify(res.body ?? '');
  assert.equal(serialized.includes(secret), false);
  assert.equal(serialized.includes('STREAM_API_SECRET'), false);
  assert.equal(Object.hasOwn(res.body || {}, 'apiSecret'), false);
  assert.equal(Object.hasOwn(res.body || {}, 'secret'), false);
  for (const line of lines) {
    assert.equal(line.includes(secret), false);
    assert.equal(line.includes('firebase-id-token'), false);
    assert.equal(line.toLowerCase().includes('authorization'), false);
    if (res.body && typeof res.body.token === 'string') {
      assert.equal(line.includes(res.body.token), false);
    }
  }
}

test('a signed-in member receives a short-lived HS256 token and not the secret', async () => {
  const res = mockResponse();
  const { lines } = await captureLogs(() =>
    handleMintStreamUserToken(signedInRequest(), res, deps()),
  );
  assert.equal(res.statusCode, 200);
  assert.deepEqual(Object.keys(res.body).sort(), ['expiresAt', 'token']);
  assert.equal(res.body.expiresAt, nowSeconds + STREAM_USER_TOKEN_TTL_SECONDS);
  const payload = verifyStreamUserToken(res.body.token, secret);
  assert.equal(payload.user_id, 'member1');
  assert.equal(payload.iat, nowSeconds);
  assert.equal(payload.exp, res.body.expiresAt);
  assert.equal(payload.role, undefined);
  assert.equal(payload.admin, undefined);
  assert.equal(verifyStreamUserToken(res.body.token, 'other-secret'), null);
  assert.equal(res.body.token.includes(secret), false);
  assertNoSecretLeak(res, lines);
});

test('unauthenticated and anonymous callers are rejected', async () => {
  const missing = mockResponse();
  const missingLogs = await captureLogs(() =>
    handleMintStreamUserToken(
      { method: 'POST', headers: {}, body: {} },
      missing,
      deps({
        verifyIdToken: async () => {
          throw new Error('should not run');
        },
      }),
    ),
  );
  assert.equal(missing.statusCode, 401);
  assertNoSecretLeak(missing, missingLogs.lines);

  const anonymous = mockResponse();
  const anonymousLogs = await captureLogs(() =>
    handleMintStreamUserToken(
      signedInRequest(),
      anonymous,
      deps({
        verifyIdToken: async () => ({
          uid: 'anon1',
          firebase: { sign_in_provider: 'anonymous' },
        }),
      }),
    ),
  );
  assert.equal(anonymous.statusCode, 401);
  assert.equal(anonymous.body.token, undefined);
  assertNoSecretLeak(anonymous, anonymousLogs.lines);

  const invalid = mockResponse();
  await handleMintStreamUserToken(
    signedInRequest(),
    invalid,
    deps({
      verifyIdToken: async () => {
        throw new Error('invalid token');
      },
    }),
  );
  assert.equal(invalid.statusCode, 401);
});

test('missing STREAM_API_SECRET returns a safe error and does not mint', async () => {
  const res = mockResponse();
  const { lines } = await captureLogs(() =>
    handleMintStreamUserToken(signedInRequest(), res, deps({ apiSecret: () => '' })),
  );
  assert.equal(res.statusCode, 503);
  assert.equal(res.body.token, undefined);
  assert.equal(JSON.stringify(res.body).includes('not configured'), true);
  assertNoSecretLeak(res, lines);
  assert.equal(lines.some((line) => line.includes('not-configured')), true);
});

test('client-supplied admin claims and user ids are ignored', async () => {
  const res = mockResponse();
  await handleMintStreamUserToken(
    signedInRequest({
      body: {
        user_id: 'attacker',
        userId: 'attacker',
        role: 'admin',
        admin: true,
        call_cids: ['default:secret-room'],
      },
    }),
    res,
    deps(),
  );
  assert.equal(res.statusCode, 200);
  const payload = verifyStreamUserToken(res.body.token, secret);
  assert.equal(payload.user_id, 'member1');
  assert.equal(payload.role, undefined);
  assert.equal(payload.admin, undefined);
  assert.equal(payload.call_cids, undefined);
});

test('a foreign origin is refused before the secret is read', async () => {
  let secretReads = 0;
  const res = mockResponse();
  await handleMintStreamUserToken(
    signedInRequest({
      headers: {
        authorization: 'Bearer firebase-id-token',
        origin: 'https://evil.example',
      },
    }),
    res,
    deps({
      apiSecret: () => {
        secretReads += 1;
        return secret;
      },
    }),
  );
  assert.equal(res.statusCode, 403);
  assert.equal(secretReads, 0);
  assert.equal(JSON.stringify(res.body).includes(secret), false);
});
