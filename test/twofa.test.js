'use strict';
const { test, before, after } = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

process.env.DATA_DIR = fs.mkdtempSync(path.join(os.tmpdir(), 'shulfish-2fa-'));
process.env.SEED_DEMO = '1';
delete process.env.TWOFA_STAFF; // по умолчанию 2FA сотрудникам обязательна
process.env.TRANSLATE_URL = 'off';
process.env.GEOCODER_URL = 'off';
process.env.ORDER_HOURS = 'off';
process.env.ADMIN_PASSWORD = 'admin-test-pass';
process.env.MANAGER_PASSWORD = 'manager-test-pass';
const { server, db } = require('../server.js');
const t = require('../twofa.js');
let base;

before(() => new Promise((r) => server.listen(0, () => { base = `http://127.0.0.1:${server.address().port}`; r(); })));
after(() => new Promise((r) => server.close(r)));

function client() {
  let cookie = '';
  return async (method, url, body) => {
    const res = await fetch(base + url, {
      method,
      headers: { ...(body ? { 'Content-Type': 'application/json' } : {}), ...(cookie ? { Cookie: cookie } : {}) },
      body: body ? JSON.stringify(body) : undefined,
    });
    const sc = res.headers.get('set-cookie');
    if (sc) cookie = sc.split(';')[0];
    const text = await res.text();
    let data; try { data = JSON.parse(text); } catch { data = text; }
    return { status: res.status, data };
  };
}
const codeAt = (secret, offset = 0) => t.hotp(t.base32Decode(secret), t.currentStep() + offset);

test('TOTP: эталонный вектор RFC 6238', () => {
  assert.equal(t.hotp(Buffer.from('12345678901234567890'), 1), '287082');
});

test('сотрудник без 2FA ничего не может, пока не настроит; дальше вход только с кодом', async () => {
  const a = client();
  const login = await a('POST', '/api/auth/login', { email: 'admin@shul.fish', password: 'admin-test-pass' });
  assert.equal(login.status, 200);
  assert.equal(login.data.user.twofa_required, true);
  assert.equal(login.data.user.twofa, false);
  // Админские разделы закрыты
  const users = await a('GET', '/api/users');
  assert.equal(users.status, 403);
  assert.match(users.data.error, /двухфакторную/);
  assert.equal((await a('GET', '/api/me')).data.user.permissions.length, 0);
  // Каталог при этом открыт
  assert.equal((await a('GET', '/api/products')).status, 200);

  assert.equal((await a('POST', '/api/me/2fa/setup', { password: 'wrong' })).status, 400);
  const setup = await a('POST', '/api/me/2fa/setup', { password: 'admin-test-pass' });
  assert.equal(setup.status, 200);
  assert.match(setup.data.uri, /^otpauth:\/\/totp\/SHUL\.FISH:/);
  assert.match(setup.data.qr, /^data:image\/svg\+xml;base64,/);
  // Секрет в базе зашифрован
  assert.ok(!db.prepare("SELECT totp_pending FROM users WHERE email = 'admin@shul.fish'").get().totp_pending.includes(setup.data.secret));

  assert.equal((await a('POST', '/api/me/2fa/enable', { code: '000000' === codeAt(setup.data.secret) ? '111111' : '000000' })).status, 400);
  const en = await a('POST', '/api/me/2fa/enable', { code: codeAt(setup.data.secret) });
  assert.equal(en.status, 200, JSON.stringify(en.data));
  assert.equal(en.data.backup_codes.length, 10);
  assert.equal(en.data.user.twofa, true);
  assert.equal((await a('GET', '/api/users')).status, 200);
  // Сотруднику отключить нельзя
  assert.equal((await a('POST', '/api/me/2fa/disable', { password: 'admin-test-pass', code: codeAt(setup.data.secret, 1) })).status, 403);

  // Новый вход: пароль → билет → код
  const b = client();
  const l2 = await b('POST', '/api/auth/login', { email: 'admin@shul.fish', password: 'admin-test-pass' });
  assert.equal(l2.data.twofa_required, true);
  assert.equal(l2.data.user, undefined);
  assert.equal((await b('GET', '/api/me')).data.user, null);
  assert.equal((await b('POST', '/api/auth/2fa', { ticket: l2.data.ticket, code: 'zzzz-zzzz' })).status, 401);
  // Тот же код, что уже использован при включении, второй раз не принимается
  const reused = await b('POST', '/api/auth/2fa', { ticket: l2.data.ticket, code: codeAt(setup.data.secret) });
  assert.equal(reused.status, 401);
  // Резервный код работает один раз
  const ok = await b('POST', '/api/auth/2fa', { ticket: l2.data.ticket, code: en.data.backup_codes[0].toUpperCase() });
  assert.equal(ok.status, 200, JSON.stringify(ok.data));
  assert.equal(ok.data.user.twofa_backup_left, 9);
  assert.equal((await b('GET', '/api/users')).status, 200);
  // Билет одноразовый
  assert.equal((await b('POST', '/api/auth/2fa', { ticket: l2.data.ticket, code: codeAt(setup.data.secret, 1) })).status, 401);

  const c = client();
  const l3 = await c('POST', '/api/auth/login', { email: 'admin@shul.fish', password: 'admin-test-pass' });
  assert.equal((await c('POST', '/api/auth/2fa', { ticket: l3.data.ticket, code: en.data.backup_codes[0] })).status, 401);
  // Билет живёт 5 попыток
  for (let i = 0; i < 4; i++) await c('POST', '/api/auth/2fa', { ticket: l3.data.ticket, code: '12345' });
  assert.equal((await c('POST', '/api/auth/2fa', { ticket: l3.data.ticket, code: en.data.backup_codes[1] })).status, 401);
});

test('админ сбрасывает 2FA менеджера; покупатель включает и выключает сам', async () => {
  const a = client();
  // У админа уже включена 2FA — входим резервным кодом не можем (не знаем), поэтому включаем заново через сброс в базе
  db.prepare("UPDATE users SET totp_enabled = 0, totp_secret = NULL, totp_backup = '[]', totp_last_step = 0 WHERE email = 'admin@shul.fish'").run();
  await a('POST', '/api/auth/login', { email: 'admin@shul.fish', password: 'admin-test-pass' });
  const s = await a('POST', '/api/me/2fa/setup', { password: 'admin-test-pass' });
  assert.equal((await a('POST', '/api/me/2fa/enable', { code: codeAt(s.data.secret) })).status, 200);

  const m = client();
  await m('POST', '/api/auth/login', { email: 'manager@shul.fish', password: 'manager-test-pass' });
  const ms = await m('POST', '/api/me/2fa/setup', { password: 'manager-test-pass' });
  await m('POST', '/api/me/2fa/enable', { code: codeAt(ms.data.secret) });
  const mid = db.prepare("SELECT id FROM users WHERE email = 'manager@shul.fish'").get().id;
  assert.equal((await m('POST', `/api/users/${mid}/2fa/reset`, {})).status, 403);
  const r = await a('POST', `/api/users/${mid}/2fa/reset`, {});
  assert.equal(r.status, 200);
  assert.equal(r.data.user.twofa, false);
  // Сессии менеджера закрыты
  assert.equal((await m('GET', '/api/me')).data.user, null);

  const cu = client();
  const reg = await cu('POST', '/api/auth/register', { email: 'buyer@example.com', name: 'Покупатель', password: 'buyer-pass-1', consent: true });
  assert.equal(reg.data.user.twofa_required, false);
  assert.equal((await cu('GET', '/api/orders/my')).status, 200);
  const cs = await cu('POST', '/api/me/2fa/setup', { password: 'buyer-pass-1' });
  const ce = await cu('POST', '/api/me/2fa/enable', { code: codeAt(cs.data.secret) });
  assert.equal(ce.status, 200);
  const l = await client()('POST', '/api/auth/login', { email: 'buyer@example.com', password: 'buyer-pass-1' });
  assert.equal(l.data.twofa_required, true);
  assert.equal((await cu('POST', '/api/me/2fa/disable', { password: 'buyer-pass-1', code: '000000' })).status, 401);
  const off = await cu('POST', '/api/me/2fa/disable', { password: 'buyer-pass-1', code: ce.data.backup_codes[3] });
  assert.equal(off.status, 200);
  assert.equal(off.data.user.twofa, false);
  const l2 = await client()('POST', '/api/auth/login', { email: 'buyer@example.com', password: 'buyer-pass-1' });
  assert.equal(l2.data.user.email, 'buyer@example.com');
});
