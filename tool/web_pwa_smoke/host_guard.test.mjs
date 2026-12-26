import assert from 'node:assert/strict';
import { describe, it } from 'node:test';

import { assertSafeSmokeUrl, isProductionHost } from './host_guard.mjs';

describe('web/PWA smoke host guard', () => {
  it('allows loopback HTTP origins', () => {
    assert.equal(assertSafeSmokeUrl('http://127.0.0.1:8096/').hostname, '127.0.0.1');
    assert.equal(assertSafeSmokeUrl('http://localhost:8096/').hostname, 'localhost');
  });

  it('hard-refuses production Belong hosting', () => {
    assert.equal(isProductionHost('belongonthespectrum.web.app'), true);
    assert.throws(
      () => assertSafeSmokeUrl('https://belongonthespectrum.web.app/', { allowRemote: true }),
      /production hostname/,
    );
    assert.throws(
      () => assertSafeSmokeUrl('https://belongonthespectrum.firebaseapp.com/', { allowRemote: true }),
      /production hostname/,
    );
    assert.throws(
      () =>
        assertSafeSmokeUrl('https://belongonthespectrum--preview.web.app/', { allowRemote: true }),
      /production hostname/,
    );
  });

  it('normalizes trailing DNS dots before refusing production hosts', () => {
    assert.equal(isProductionHost('belongonthespectrum.web.app.'), true);
    assert.equal(isProductionHost('belongonthespectrum.firebaseapp.com.'), true);
    assert.equal(isProductionHost('belongonthespectrum--preview.web.app.'), true);
    assert.throws(
      () => assertSafeSmokeUrl('https://belongonthespectrum.web.app./', { allowRemote: true }),
      /production hostname/,
    );
    assert.throws(
      () =>
        assertSafeSmokeUrl('https://belongonthespectrum.firebaseapp.com./', { allowRemote: true }),
      /production hostname/,
    );
    assert.throws(
      () =>
        assertSafeSmokeUrl('https://belongonthespectrum--preview.web.app./', { allowRemote: true }),
      /production hostname/,
    );
  });

  it('refuses remote origins unless --url is explicit', () => {
    assert.throws(
      () => assertSafeSmokeUrl('https://dev-belongonthespectrum.web.app/'),
      /non-loopback/,
    );
  });

  it('allows an explicit non-production remote URL', () => {
    const parsed = assertSafeSmokeUrl('https://dev-belongonthespectrum.web.app/', {
      allowRemote: true,
    });
    assert.equal(parsed.hostname, 'dev-belongonthespectrum.web.app');
  });

  it('refuses credentials and non-HTTP schemes', () => {
    assert.throws(
      () => assertSafeSmokeUrl('http://user:pass@127.0.0.1:8096/'),
      /credentials/,
    );
    assert.throws(() => assertSafeSmokeUrl('file:///tmp/index.html'), /non-HTTP/);
  });
});
