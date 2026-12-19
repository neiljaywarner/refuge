'use strict';

const { mintStreamUserToken } = require('./stream_token');
const { decideMember } = require('./stream_member');
const { isAllowedOrigin } = require('./stream_call');

/** One hour. Short-lived Stream user JWT for #875. */
const STREAM_USER_TOKEN_TTL_SECONDS = 60 * 60;

const SIGN_IN_REQUIRED = 'Sign in is required.';
const NOT_CONFIGURED = 'Video calling is not configured on this preview.';
const POST_ONLY = 'POST only.';
const ORIGIN_REFUSED = 'This preview cannot mint a call token.';

function applyCors(req, res) {
  const origin = req.headers.origin;
  if (!isAllowedOrigin(origin)) return false;
  res.set('Access-Control-Allow-Origin', origin);
  res.set('Vary', 'Origin');
  res.set('Access-Control-Allow-Headers', 'Authorization, Content-Type');
  res.set('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.set('Access-Control-Max-Age', '600');
  return true;
}

function readSecret(deps) {
  if (!deps || typeof deps.apiSecret !== 'function') return '';
  const value = deps.apiSecret();
  return typeof value === 'string' ? value.trim() : '';
}

function logMint(ok, reason) {
  const payload = { event: 'mintStreamUserToken', ok };
  if (reason) payload.reason = reason;
  console.info(JSON.stringify(payload));
}

/**
 * Mints a short-lived Stream user JWT for a signed-in Firebase member (#875).
 *
 * The handler verifies the Firebase ID token, rejects anonymous sessions, and
 * reads `STREAM_API_SECRET` only from server deps. Client-supplied `user_id`,
 * `role`, `admin`, or other claims are ignored. The JSON body is `{ token,
 * expiresAt }` and never includes the secret. Logs carry event flags only.
 */
async function handleMintStreamUserToken(req, res, deps) {
  const corsOk = applyCors(req, res);
  if (req.method === 'OPTIONS') {
    res.status(corsOk ? 204 : 403).send('');
    return;
  }
  if (req.method !== 'POST') {
    res.status(405).json({ error: POST_ONLY });
    return;
  }
  if (req.headers.origin && !corsOk) {
    res.status(403).json({ error: ORIGIN_REFUSED });
    return;
  }

  const member = await decideMember(req, deps);
  if (!member.ok) {
    res.status(member.status).json({ error: member.error, code: member.code });
    return;
  }

  const apiSecret = readSecret(deps);
  if (!apiSecret) {
    logMint(false, 'not-configured');
    res.status(503).json({ error: NOT_CONFIGURED });
    return;
  }

  const nowSeconds = typeof deps.nowSeconds === 'function' ? deps.nowSeconds() : 0;
  const minted = mintStreamUserToken({
    userId: member.userId,
    secret: apiSecret,
    nowSeconds,
    ttlSeconds: STREAM_USER_TOKEN_TTL_SECONDS,
  });
  logMint(true);
  res.status(200).json({
    token: minted.token,
    expiresAt: minted.expiresAt,
  });
}

module.exports = {
  STREAM_USER_TOKEN_TTL_SECONDS,
  SIGN_IN_REQUIRED,
  NOT_CONFIGURED,
  handleMintStreamUserToken,
};
