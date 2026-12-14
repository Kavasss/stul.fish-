'use strict';
/*
 * Двухфакторная проверка: одноразовые коды TOTP (RFC 6238) из приложения-аутентификатора
 * (Google Authenticator, «Пароли» на iPhone, Microsoft Authenticator и т. п.) и резервные коды.
 * Секрет в базе зашифрован (AES-256-GCM) ключом из TOTP_KEY или файла totp.key рядом с базой:
 * копия одного только shop.db не позволяет сгенерировать коды.
 */
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const qrcode = require('./vendor/qrcode.js');

const B32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
function base32Encode(buf) {
  let bits = 0, value = 0, out = '';
  for (const b of buf) {
    value = (value << 8) | b; bits += 8;
    while (bits >= 5) { out += B32[(value >>> (bits - 5)) & 31]; bits -= 5; }
  }
  if (bits > 0) out += B32[(value << (5 - bits)) & 31];
  return out;
}
function base32Decode(s) {
  const clean = String(s).toUpperCase().replace(/[^A-Z2-7]/g, '');
  let bits = 0, value = 0;
  const out = [];
  for (const c of clean) {
    value = (value << 5) | B32.indexOf(c); bits += 5;
    if (bits >= 8) { out.push((value >>> (bits - 8)) & 255); bits -= 8; }
  }
  return Buffer.from(out);
}

const STEP = 30;
function hotp(secret, counter) {
  const msg = Buffer.alloc(8);
  msg.writeBigUInt64BE(BigInt(counter));
  const h = crypto.createHmac('sha1', secret).update(msg).digest();
  const o = h[h.length - 1] & 15;
  const n = ((h[o] & 127) << 24) | (h[o + 1] << 16) | (h[o + 2] << 8) | h[o + 3];
  return String(n % 1e6).padStart(6, '0');
}
const currentStep = (now = Date.now()) => Math.floor(now / 1000 / STEP);
/* Проверка кода с допуском ±1 шаг (часы телефона могут спешить). Возвращает шаг или null.
   lastStep — последний принятый шаг: один и тот же код дважды не принимается. */
function verifyTotp(secretB32, code, lastStep = 0, now = Date.now()) {
  const c = String(code || '').replace(/\s/g, '');
  if (!/^\d{6}$/.test(c)) return null;
  const secret = base32Decode(secretB32);
  const cur = currentStep(now);
  for (const s of [cur, cur - 1, cur + 1]) {
    if (s <= lastStep) continue;
    const exp = hotp(secret, s);
    if (crypto.timingSafeEqual(Buffer.from(exp), Buffer.from(c))) return s;
  }
  return null;
}
const newSecret = () => base32Encode(crypto.randomBytes(20));
function otpauthUri(secretB32, account, issuer = 'SHUL.FISH') {
  return `otpauth://totp/${encodeURIComponent(issuer)}:${encodeURIComponent(account)}?secret=${secretB32}&issuer=${encodeURIComponent(issuer)}&algorithm=SHA1&digits=6&period=${STEP}`;
}
function qrSvgDataUrl(text) {
  const qr = qrcode(0, 'M');
  qr.addData(text);
  qr.make();
  const n = qr.getModuleCount(), q = 4, size = n + q * 2;
  let d = '';
  for (let r = 0; r < n; r++) for (let c = 0; c < n; c++) if (qr.isDark(r, c)) d += `M${c + q},${r + q}h1v1h-1z`;
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${size} ${size}" shape-rendering="crispEdges"><rect width="${size}" height="${size}" fill="#fff"/><path d="${d}" fill="#000"/></svg>`;
  return 'data:image/svg+xml;base64,' + Buffer.from(svg).toString('base64');
}

// --- Резервные коды: 10 штук вида abcd-efgh, в базе только их хэши ---
const BACKUP_ALPHABET = 'abcdefghjkmnpqrstuvwxyz23456789';
function newBackupCodes(n = 10) {
  const codes = [];
  for (let i = 0; i < n; i++) {
    let s = '';
    for (const b of crypto.randomBytes(8)) s += BACKUP_ALPHABET[b % BACKUP_ALPHABET.length];
    codes.push(`${s.slice(0, 4)}-${s.slice(4)}`);
  }
  return codes;
}
const backupHash = (code) => crypto.createHash('sha256').update('shulfish-backup:' + String(code).toLowerCase().replace(/[^a-z0-9]/g, '')).digest('hex');

// --- Шифрование секрета ---
function loadKey(dataDir) {
  if (process.env.TOTP_KEY && /^[0-9a-f]{64}$/i.test(process.env.TOTP_KEY)) return Buffer.from(process.env.TOTP_KEY, 'hex');
  const file = path.join(dataDir, 'totp.key');
  try { return Buffer.from(fs.readFileSync(file, 'utf8').trim(), 'hex'); } catch {}
  const key = crypto.randomBytes(32);
  fs.writeFileSync(file, key.toString('hex') + '\n', { mode: 0o600, flag: 'wx' });
  return key;
}
function createCipher(dataDir) {
  let key;
  const k = () => (key ||= loadKey(dataDir));
  return {
    encrypt(plain) {
      const iv = crypto.randomBytes(12);
      const c = crypto.createCipheriv('aes-256-gcm', k(), iv);
      const enc = Buffer.concat([c.update(String(plain), 'utf8'), c.final()]);
      return ['v1', iv.toString('base64'), c.getAuthTag().toString('base64'), enc.toString('base64')].join(':');
    },
    decrypt(stored) {
      const [v, iv, tag, enc] = String(stored || '').split(':');
      if (v !== 'v1') throw new Error('bad totp secret format');
      const d = crypto.createDecipheriv('aes-256-gcm', k(), Buffer.from(iv, 'base64'));
      d.setAuthTag(Buffer.from(tag, 'base64'));
      return Buffer.concat([d.update(Buffer.from(enc, 'base64')), d.final()]).toString('utf8');
    },
  };
}

module.exports = { base32Encode, base32Decode, hotp, currentStep, verifyTotp, newSecret, otpauthUri, qrSvgDataUrl, newBackupCodes, backupHash, createCipher, STEP };
