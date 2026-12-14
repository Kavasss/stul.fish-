'use strict';
// По умолчанию складской учёт выключен: товар всегда «в наличии», заказ не трогает остаток.
const { test, before, after } = require('node:test');
const assert = require('node:assert');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

process.env.DATA_DIR = fs.mkdtempSync(path.join(os.tmpdir(), 'shulfish-stockoff-'));
process.env.SEED_DEMO = '1';
delete process.env.STOCK_TRACKING;
process.env.TRANSLATE_URL = 'off';
process.env.GEOCODER_URL = 'off';
process.env.ORDER_HOURS = 'off';
process.env.TWOFA_STAFF = 'off'; // 2FA сотрудников проверяет twofa.test.js
process.env.ADMIN_PASSWORD = 'admin-test-pass';
const { server, db } = require('../server.js');
let base, cookie = '';

before(() => new Promise((r) => server.listen(0, () => { base = `http://127.0.0.1:${server.address().port}`; r(); })));
after(() => new Promise((r) => server.close(r)));

async function call(method, url, body) {
  const res = await fetch(base + url, {
    method,
    headers: { ...(body ? { 'Content-Type': 'application/json' } : {}), ...(cookie ? { Cookie: cookie } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  const sc = res.headers.get('set-cookie');
  if (sc) cookie = sc.split(';')[0];
  const t = await res.text();
  let data; try { data = JSON.parse(t); } catch { data = t; }
  return { status: res.status, data };
}

test('склад выключен: всё в наличии, заказ без списания, разделы склада закрыты', async () => {
  const meta = await call('GET', '/api/meta');
  assert.equal(meta.data.stock_tracking, false);

  const list = (await call('GET', '/api/products')).data.products;
  assert.ok(list.every((p) => p.in_stock === true));
  const p = list.find((x) => x.price > 0 && !x.piece_weight && x.unit !== 'кг') || list.find((x) => x.price > 0);
  db.prepare('UPDATE products SET stock = 0 WHERE id = ?').run(p.id);
  assert.equal((await call('GET', '/api/products')).data.products.find((x) => x.id === p.id).in_stock, true);

  const o = await call('POST', '/api/orders', {
    customer_name: 'Тест', phone: '+48 600 000 000', address: 'Marszałkowska 1', consent: true,
    items: [{ product_id: p.id, qty: 2 }],
  });
  assert.equal(o.status, 200, JSON.stringify(o.data));
  assert.equal(db.prepare('SELECT stock FROM products WHERE id = ?').get(p.id).stock, 0);

  assert.equal((await call('POST', '/api/auth/login', { email: 'admin@shul.fish', password: 'admin-test-pass' })).status, 200);
  assert.equal((await call('GET', '/api/products')).data.products[0].stock, undefined);
  assert.equal((await call('POST', `/api/stock/${p.id}`, { type: 'in', qty: 5 })).status, 410);
  assert.equal((await call('GET', '/api/inventory')).status, 410);
  assert.equal((await call('GET', '/api/stock/movements')).status, 410);
});
