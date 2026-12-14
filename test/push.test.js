'use strict';
const { test, before, after } = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

process.env.DATA_DIR = fs.mkdtempSync(path.join(os.tmpdir(), 'shulfish-push-'));
process.env.SEED_DEMO = '1';
process.env.TWOFA_STAFF = 'off';
process.env.TRANSLATE_URL = 'off';
process.env.GEOCODER_URL = 'off';
process.env.ROUTER_URL = 'off';
process.env.ORDER_HOURS = 'off';
process.env.ADMIN_PASSWORD = 'admin-test-pass';
process.env.MANAGER_PASSWORD = 'manager-test-pass';
const { server, db, push } = require('../server.js');
let base;
const sent = [];
push.setTransport(async (device, payload) => { sent.push({ token: device.token, env: device.env, payload }); return device.token.startsWith('dead') ? { ok: false, status: 410, gone: true } : { ok: true, status: 200 }; });

before(() => new Promise((r) => server.listen(0, () => { base = `http://127.0.0.1:${server.address().port}`; r(); })));
after(() => new Promise((r) => server.close(r)));

function client() {
  let cookie = '';
  return async (method, url, body) => {
    const res = await fetch(base + url, { method, headers: { ...(body ? { 'Content-Type': 'application/json' } : {}), ...(cookie ? { Cookie: cookie } : {}) }, body: body ? JSON.stringify(body) : undefined });
    const sc = res.headers.get('set-cookie');
    if (sc) cookie = sc.split(';')[0];
    const text = await res.text();
    let data; try { data = JSON.parse(text); } catch { data = text; }
    return { status: res.status, data };
  };
}
const tok = (c) => c.repeat(64);
const wait = () => new Promise((r) => setTimeout(r, 50));

test('уведомления: новый заказ — сотрудникам, в доставку — курьерам, статус — покупателю', async () => {
  const admin = client(), courier = client(), buyer = client(), guest = client();
  await admin('POST', '/api/auth/login', { email: 'admin@shul.fish', password: 'admin-test-pass' });
  assert.equal((await admin('POST', '/api/users', { email: 'kurier@shul.fish', name: 'Курьер', role: 'courier', password: 'courier-pass-1' })).status, 200);
  await courier('POST', '/api/auth/login', { email: 'kurier@shul.fish', password: 'courier-pass-1' });
  await buyer('POST', '/api/auth/register', { email: 'b@example.com', name: 'Анна', password: 'buyer-pass-1', consent: true });

  assert.equal((await guest('POST', '/api/push/register', { token: tok('a') })).status, 401);
  assert.equal((await admin('POST', '/api/push/register', { token: 'nothex' })).status, 400);
  assert.equal((await admin('POST', '/api/push/register', { token: tok('a'), env: 'sandbox' })).status, 200);
  await admin('POST', '/api/push/register', { token: 'dead' + tok('d').slice(4) });
  await courier('POST', '/api/push/register', { token: tok('c') });
  await buyer('POST', '/api/push/register', { token: tok('b') });

  const o = await buyer('POST', '/api/orders', { customer_name: 'Анна', phone: '+48 600 100 200', delivery: 'pickup', consent: true, lang: 'pl', items: [{ product_id: 1, qty: 1 }] });
  assert.equal(o.status, 200);
  await wait();
  const forNew = sent.splice(0);
  assert.deepEqual(forNew.map((s) => s.token).sort(), [tok('a'), 'dead' + tok('d').slice(4)].sort());
  assert.match(forNew[0].payload.aps.alert.title, new RegExp(`№${o.data.order.id}`));
  assert.equal(forNew[0].payload.order_id, o.data.order.id);
  assert.equal(forNew.find((s) => s.token === tok('a')).env, 'sandbox');
  // Недействительный токен удалён
  assert.equal(db.prepare("SELECT count(*) c FROM push_devices WHERE token LIKE 'dead%'").get().c, 0);

  // Курьерский заказ подтверждён — курьеру и покупателю (по-польски)
  const o2 = await buyer('POST', '/api/orders', { customer_name: 'Анна', phone: '+48 600 100 200', address: 'Marszałkowska 1', consent: true, lang: 'pl', items: [{ product_id: 1, qty: 1 }] });
  await wait(); sent.splice(0);
  await admin('PUT', `/api/orders/${o2.data.order.id}/status`, { status: 'confirmed' });
  await wait();
  let s = sent.splice(0);
  assert.ok(s.find((x) => x.token === tok('c') && /к доставке/.test(x.payload.aps.alert.title)));
  assert.ok(s.find((x) => x.token === tok('b') && /Zamówienie nr/.test(x.payload.aps.alert.body)));
  // Дальше по списку доставки курьеру повторно не пишем
  await admin('PUT', `/api/orders/${o2.data.order.id}/status`, { status: 'assembling' });
  await wait();
  assert.equal(sent.splice(0).length, 0);

  // Выход: устройство отвязано
  await buyer('POST', '/api/push/unregister', { token: tok('b') });
  await admin('PUT', `/api/orders/${o2.data.order.id}/status`, { status: 'delivering' });
  await wait();
  assert.equal(sent.splice(0).filter((x) => x.token === tok('b')).length, 0);

  const t = await admin('POST', '/api/push/test', {});
  assert.equal(t.data.sent, 1);
});
