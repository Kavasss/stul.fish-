'use strict';
/*
 * Push-уведомления на iPhone через Apple Push Notification service (APNs), без внешних библиотек.
 * Нужен ключ APNs из Apple Developer (Keys → Apple Push Notifications service), файл .p8:
 *   APNS_KEY_FILE=/etc/shulfish/AuthKey_XXXXXXXXXX.p8   (или APNS_KEY — содержимое файла)
 *   APNS_KEY_ID=XXXXXXXXXX   APNS_TEAM_ID=YYYYYYYYYY   APNS_TOPIC=pl.shulfish.app (Bundle ID приложения)
 * Без этих настроек сайт работает как обычно, уведомления просто не отправляются.
 */
const crypto = require('node:crypto');
const fs = require('node:fs');
const http2 = require('node:http2');

const HOSTS = { production: 'https://api.push.apple.com', sandbox: 'https://api.sandbox.push.apple.com' };

function readKey() {
  if (process.env.APNS_KEY) return process.env.APNS_KEY.replace(/\\n/g, '\n');
  if (process.env.APNS_KEY_FILE) { try { return fs.readFileSync(process.env.APNS_KEY_FILE, 'utf8'); } catch (e) { console.error('APNs: не читается APNS_KEY_FILE:', e.message); } }
  return null;
}

function createPush() {
  const keyPem = readKey();
  const keyId = process.env.APNS_KEY_ID || '';
  const teamId = process.env.APNS_TEAM_ID || '';
  const topic = process.env.APNS_TOPIC || 'pl.shulfish.app';
  const configured = !!(keyPem && keyId && teamId);
  let jwt = null, jwtAt = 0;
  const sessions = {};

  // Токен для APNs (ES256), Apple принимает его до часа — обновляем раз в 50 минут
  function token() {
    const now = Math.floor(Date.now() / 1000);
    if (jwt && now - jwtAt < 3000) return jwt;
    const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
    const data = `${b64({ alg: 'ES256', kid: keyId })}.${b64({ iss: teamId, iat: now })}`;
    const sig = crypto.sign('sha256', Buffer.from(data), { key: keyPem, dsaEncoding: 'ieee-p1363' }).toString('base64url');
    jwt = `${data}.${sig}`; jwtAt = now;
    return jwt;
  }

  function session(env) {
    const s = sessions[env];
    if (s && !s.closed && !s.destroyed) return s;
    const n = http2.connect(HOSTS[env]);
    n.on('error', () => {});
    n.on('close', () => { if (sessions[env] === n) delete sessions[env]; });
    n.setTimeout(10 * 60e3, () => n.close()); // простаивающее соединение закрываем
    sessions[env] = n;
    return n;
  }

  // Отправка на одно устройство. Результат: { ok } или { ok: false, gone: true } — токен больше не действует
  let transport = (device, payload) => new Promise((resolve) => {
    let s;
    try { s = session(device.env === 'sandbox' ? 'sandbox' : 'production'); } catch (e) { resolve({ ok: false, error: e.message }); return; }
    const req = s.request({
      ':method': 'POST', ':path': `/3/device/${device.token}`,
      authorization: `bearer ${token()}`, 'apns-topic': topic, 'apns-push-type': 'alert', 'apns-priority': '10',
      'content-type': 'application/json',
    });
    let status = 0, body = '';
    req.setTimeout(10000, () => { req.close(); resolve({ ok: false, error: 'timeout' }); });
    req.on('response', (h) => { status = h[':status']; });
    req.on('data', (c) => { body += c; });
    req.on('end', () => {
      let reason = '';
      try { reason = JSON.parse(body).reason || ''; } catch {}
      resolve({ ok: status === 200, status, reason, gone: status === 410 || reason === 'BadDeviceToken' || reason === 'Unregistered' || reason === 'DeviceTokenNotForTopic' });
    });
    req.on('error', (e) => resolve({ ok: false, error: e.message }));
    req.end(JSON.stringify(payload));
  });

  return {
    get configured() { return configured || transport.isTest === true; },
    topic,
    /** devices: [{ token, env }], msg: { title, body, data, thread } */
    async send(devices, msg) {
      if (!this.configured || !devices.length) return [];
      const payload = { aps: { alert: { title: msg.title, body: msg.body }, sound: 'default', 'thread-id': msg.thread || 'orders' }, ...(msg.data || {}) };
      return Promise.all(devices.map(async (d) => ({ device: d, ...(await transport(d, payload)) })));
    },
    // для тестов: подменить отправку
    setTransport(fn) { transport = fn; transport.isTest = true; },
  };
}

module.exports = { createPush };
