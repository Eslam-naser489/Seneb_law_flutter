const assert = require('node:assert/strict');
const test = require('node:test');
const vm = require('node:vm');
const fs = require('node:fs');
const path = require('node:path');

const element = { addEventListener() {}, elements: { plan: {} } };
const ctx = vm.createContext({
  URL, atob,
  document: { getElementById: () => element },
});
vm.runInContext(fs.readFileSync(path.join(__dirname, '../admin.js'), 'utf8'), ctx);
const valid = ctx.validClientConfiguration;
const url = 'https://example.test';
const legacy = role =>
  'header.' + Buffer.from(JSON.stringify({ role })).toString('base64url') + '.signature';

test('public configurations are accepted', () => {
  assert.equal(valid(url, 'sb_publishable_example'), true);
  assert.equal(valid(url, legacy('anon')), true);
});
test('privileged, malformed and missing credentials are rejected', () => {
  for (const key of ['', 'sb_secret_example', legacy('service_role'), 'bad.jwt.value']) {
    assert.equal(valid(url, key), false);
  }
});
test('insecure and ambiguous destinations are rejected', () => {
  for (const bad of ['', 'http://example.test', 'https://user@example.test',
    'https://example.test/path', 'https://example.test?x=1', 'https://example.test#fragment']) {
    assert.equal(valid(bad, 'sb_publishable_example'), false);
  }
});
test('invalid configurations cannot make network requests', async () => {
  let called = false;
  ctx.fetch = async () => { called = true; throw new Error('network'); };
  ctx.SUPABASE_URL = url;
  ctx.SUPABASE_ANON_KEY = 'sb_secret_example';
  await assert.rejects(ctx.call('auth/v1/otp', {}), /HTTPS/);
  assert.equal(called, false);
});
test('public configuration sends requests without following redirects', async () => {
  ctx.SUPABASE_URL = url + '/';
  ctx.SUPABASE_ANON_KEY = 'sb_publishable_example';
  ctx.fetch = async (destination, options) => {
    assert.equal(destination, url + '/auth/v1/otp');
    assert.equal(options.redirect, 'error');
    assert.equal(options.headers.apikey, 'sb_publishable_example');
    return { ok: true, json: async () => ({ success: true }) };
  };
  assert.equal((await ctx.call('auth/v1/otp', {})).success, true);
});
