'use strict';
/* SHUL.FISH — клиентское приложение (без фреймворков). Витрина: RU/PL (i18n.js), админка: RU. */

const $ = (sel, root = document) => root.querySelector(sel);
const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];
const app = $('#app');
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const zl = (n) => `${Number(n).toLocaleString(LOCALE(), { minimumFractionDigits: 0, maximumFractionDigits: 2 })} zł`;
const fmtQty = (n) => Number(n).toLocaleString(LOCALE(), { maximumFractionDigits: 3 });
const fmtDate = (s) => (s ? new Date(s.replace(' ', 'T') + 'Z').toLocaleString(LOCALE(), { dateStyle: 'short', timeStyle: 'short' }) : '');
const stepFor = () => 1; // вся продукция — упаковками по 1 кг (или поштучно)

const state = { me: null, meta: null, cart: loadCart() };

/* ---------------- API ---------------- */
async function api(method, url, body) {
  const opts = { method, headers: {}, credentials: 'same-origin' };
  if (body !== undefined) { opts.headers['Content-Type'] = 'application/json'; opts.body = JSON.stringify(body); }
  const res = await fetch(url, opts);
  let data = {};
  try { data = await res.json(); } catch { /* пусто */ }
  if (!res.ok) {
    let msg = trError(data.error || t('common.errorCode', { code: res.status }));
    // в сообщениях сервера названия товаров русские — подставляем польские из корзины
    if (LANG === 'pl') for (const i of state.cart) if (i.name_pl) msg = msg.split(i.name).join(i.name_pl);
    throw new Error(msg);
  }
  return data;
}
function toast(msg, isErr = false) {
  const el = document.createElement('div');
  el.className = 'toast' + (isErr ? ' err' : '');
  el.textContent = msg;
  $('#toasts').append(el);
  setTimeout(() => el.remove(), 3800);
}
const can = (p) => !!state.me && state.me.permissions.includes(p);
/* ---------- Время приёма заказов (по Варшаве) ---------- */
const DAY_NAMES = { ru: ['', 'пн', 'вт', 'ср', 'чт', 'пт', 'сб', 'вс'], pl: ['', 'pon.', 'wt.', 'śr.', 'czw.', 'pt.', 'sob.', 'niedz.'] };
function hoursDays(days) {
  const n = DAY_NAMES[LANG] || DAY_NAMES.ru;
  if (days.length === 7) return t('hours.daily');
  const run = days.every((x, i) => i === 0 || x === days[i - 1] + 1);
  return run && days.length > 2 ? `${n[days[0]]}–${n[days[days.length - 1]]}` : days.map((x) => n[x]).join(', ');
}
function ordersOpenNow() {
  const h = state.meta?.order_hours;
  if (!h) return true;
  const p = Object.fromEntries(new Intl.DateTimeFormat('en-GB', { timeZone: 'Europe/Warsaw', weekday: 'short', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })
    .formatToParts(new Date()).map((x) => [x.type, x.value]));
  const day = { Mon: 1, Tue: 2, Wed: 3, Thu: 4, Fri: 5, Sat: 6, Sun: 7 }[p.weekday];
  const min = Number(p.hour) * 60 + Number(p.minute);
  const m = (s) => Number(s.slice(0, 2)) * 60 + Number(s.slice(3));
  return h.days.includes(day) && min >= m(h.from) && min < m(h.to);
}
const cartClosed = () => !isStaff() && !ordersOpenNow();
const hoursParams = () => ({ days: hoursDays(state.meta.order_hours.days), from: state.meta.order_hours.from, to: state.meta.order_hours.to });
function renderHoursBar() {
  const bar = $('#hoursBar');
  if (!bar) return;
  const h = state.meta?.order_hours;
  bar.classList.toggle('hidden', !h);
  if (!h) return;
  const open = ordersOpenNow() && !state.meta.orders_paused;
  bar.classList.toggle('open', open);
  bar.innerHTML = `<span class="hours-ico" aria-hidden="true">🕒</span> ${esc(t('hours.bar', hoursParams()))} <span class="hours-st">· ${t(open ? 'hours.open' : 'hours.closed')}</span>`;
}
// Телефон/планшет: ссылки маршрута для приложения Google Maps (до 4 адресов в ссылке)
const isPhone = () => window.matchMedia('(pointer: coarse)').matches || window.innerWidth < 900;
const routeLinks = (r) => (isPhone() && r.links_mobile ? r.links_mobile : r.links);
const isCourier = () => state.me?.role === 'courier';
const isStaff = () => !!state.me && (state.me.role === 'admin' || state.me.role === 'manager');

/* ---------------- Корзина ---------------- */
function loadCart() {
  try {
    // старые корзины могли содержать 0,5 кг — теперь только целые упаковки
    return JSON.parse(localStorage.getItem('sf_cart') || '[]').map((i) => ({ ...i, qty: Math.max(1, Math.round(i.qty)) }));
  } catch { return []; }
}
function saveCart() {
  try { localStorage.setItem('sf_cart', JSON.stringify(state.cart)); } catch { /* приватный режим */ }
  const count = state.cart.length;
  $('#cartCount').textContent = count;
  $('#cartCount').classList.toggle('hidden', count === 0);
}
// Подпись цены: обычный товар — за единицу, поштучный по весу — за 1 кг
const priceUnit = (p) => (p.piece_weight ? t('p.perKg') : unitName(p.unit));
const pieceG = (p) => Math.round(p.piece_weight * 1000);
const lineSum = (i) => Math.round(i.price * i.qty * (i.piece_weight || 1) * 100) / 100;
function addToCart(p, qty) {
  if (p.price_on_request) return;
  const step = stepFor(p.unit);
  qty = qty || step;
  const item = state.cart.find((i) => i.id === p.id);
  if (item) item.qty = Math.round((item.qty + qty) * 1000) / 1000;
  else state.cart.push({ id: p.id, name: p.name, name_pl: p.name_pl || '', unit: p.unit, price: p.price, piece_weight: p.piece_weight || null, image: p.images[0]?.url || null, category: p.category, qty });
  saveCart();
  toast(t('cart.added', { name: pName(p) }));
}

/* ---------------- Графика: золотая рыба как на логотипе ---------------- */
function fishIcon(size = 22) {
  return `<svg width="${size}" height="${Math.round(size * 0.6)}" viewBox="0 0 40 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linejoin="round"><path d="M3 12c5-7 15-9 24-3l8-5-2 8 2 8-8-5c-9 6-19 4-24-3z"/><circle cx="10" cy="11" r="1.2" fill="currentColor"/><path d="M15 8c2 2 2 6 0 8M20 7c2 3 2 7 0 10"/></svg>`;
}
const ART_COLORS = {
  smoked: ['#e0a54a', '#8a5a22'], cured: ['#d8c08a', '#7a6640'], dried: ['#e6d4a0', '#8f7a48'],
  caviar: ['#ff5a2a', '#9e1f0c'], sets: ['#f3d27a', '#a8802f'], frozen: ['#bfe6ff', '#4a7fa8'], fresh: ['#9fd8c8', '#2f7f6a'], seafood: ['#ff9a7a', '#b8452a'], salted: ['#f2a48c', '#a8503c'],
};
function productArt(category, label = '') {
  const [c1, c2] = ART_COLORS[category] || ART_COLORS.smoked;
  const id = 'g' + Math.random().toString(36).slice(2, 8);
  if (category === 'caviar') {
    let dots = '';
    for (let i = 0; i < 70; i++) {
      const a = Math.random() * Math.PI * 2, r = Math.sqrt(Math.random()) * 62;
      dots += `<circle cx="${160 + Math.cos(a) * r * 1.35}" cy="${118 + Math.sin(a) * r * 0.45}" r="${5 + Math.random() * 2}" fill="url(#${id}d)"/>`;
    }
    return `<svg viewBox="0 0 320 240" preserveAspectRatio="xMidYMid slice"><defs>
      <radialGradient id="${id}d" cx=".35" cy=".35"><stop offset="0" stop-color="#ffd0a0"/><stop offset=".35" stop-color="${c1}"/><stop offset="1" stop-color="${c2}"/></radialGradient>
      <linearGradient id="${id}b" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stop-color="#3a2a1a"/><stop offset="1" stop-color="#140e08"/></linearGradient></defs>
      <rect width="320" height="240" fill="#141315"/>
      <ellipse cx="160" cy="150" rx="110" ry="46" fill="url(#${id}b)" stroke="#d4a84b" stroke-width="2"/>
      <ellipse cx="160" cy="120" rx="96" ry="32" fill="#2a1408"/>${dots}
      <text x="160" y="222" fill="#d4a84b" font-family="Oswald,sans-serif" font-size="13" letter-spacing="4" text-anchor="middle">${esc(label)}</text></svg>`;
  }
  return `<svg viewBox="0 0 320 240" preserveAspectRatio="xMidYMid slice"><defs>
    <linearGradient id="${id}" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stop-color="${c1}"/><stop offset="1" stop-color="${c2}"/></linearGradient></defs>
    <rect width="320" height="240" fill="#141315"/>
    <g transform="rotate(-12 160 120)">
      <path d="M40 120c40-52 140-64 200-18l46-30-12 48 12 48-46-30c-60 46-160 34-200-18z" fill="url(#${id})" stroke="#f3d27a" stroke-width="2"/>
      <circle cx="82" cy="112" r="7" fill="#1a1208" stroke="#f3d27a" stroke-width="2"/>
      <path d="M115 85c14 18 14 52 0 70M150 80c16 22 16 58 0 80M185 84c14 20 14 52 0 72" stroke="rgba(0,0,0,.35)" stroke-width="3" fill="none"/>
    </g>
    <text x="160" y="222" fill="#d4a84b" font-family="Oswald,sans-serif" font-size="13" letter-spacing="4" text-anchor="middle">${esc(label)}</text></svg>`;
}
function productImage(p) {
  const url = p.image || p.images?.[0]?.url;
  return url ? `<img src="${esc(url)}" alt="${esc(pName(p))}" loading="lazy">` : productArt(p.category);
}

/* ---------------- Модалка ---------------- */
function openModal(html, onMount) {
  $('#modalBody').innerHTML = html;
  $('#modal').classList.remove('hidden');
  document.body.style.overflow = 'hidden';
  if (onMount) onMount($('#modalBody'));
}
function closeModal() {
  $('#modal').classList.add('hidden');
  $('#modalBody').innerHTML = '';
  document.body.style.overflow = '';
}
$('#modal').addEventListener('click', (e) => { if (e.target.closest('[data-close]')) closeModal(); });
document.addEventListener('keydown', (e) => { if (e.key === 'Escape') closeModal(); });

/* ---------------- Роутер ---------------- */
const routes = [
  [/^\/$/, viewHome],
  [/^\/catalog(?:\/(\w+))?$/, viewCatalog],
  [/^\/product\/(\d+)$/, viewProduct],
  [/^\/cart$/, viewCart],
  [/^\/login$/, () => viewAuth('login')],
  [/^\/register$/, () => viewAuth('register')],
  [/^\/account$/, viewAccount],
  [/^\/delivery$/, viewDelivery],
  [/^\/(privacy|terms|cookies)$/, viewLegal],
  [/^\/admin(?:\/(\w+))?$/, viewAdmin],
  [/^\/courier$/, viewCourier],
];
let routedOnce = false;
function clientTitle(p) {
  let m;
  if ((m = /^\/catalog\/(\w+)$/.exec(p)) && state.meta?.categories[m[1]]) return `${catName(m[1])} — SHUL.FISH`;
  if (p === '/catalog') return `${t('cat.title')} — SHUL.FISH`;
  if (p === '/delivery') return `${t('del.title')} — SHUL.FISH`;
  if (/^\/(terms|privacy|cookies)$/.test(p)) return `${LEGAL[p.slice(1)].title[LANG]} — SHUL.FISH`;
  return t('meta.title');
}
async function router() {
  const hash = location.pathname.replace(/\/+$/, '') || '/';
  // При переходах внутри сайта обновляем заголовок вкладки (при первой загрузке его уже поставил сервер)
  if (routedOnce) document.title = clientTitle(hash);
  routedOnce = true;
  $('#nav').classList.remove('open');
  // В админке, корзине и кабинете рекламу не показываем (если скрипт Google уже загружен на другой странице)
  document.body.classList.toggle('no-ads', /^\/(admin|courier|cart|account|login|register)(\/|$)/.test(hash));
  $$('#nav a').forEach((a) => a.classList.toggle('active', hash === a.getAttribute('href')));
  if (needs2fa(state.me) && /^\/(admin|courier)(\/|$)/.test(hash)) {
    history.replaceState(null, '', '/account');
    toast(t('tf.required'), true);
    return viewAccount();
  }
  for (const [re, fn] of routes) {
    const m = hash.match(re);
    if (m) {
      try { await fn(...m.slice(1)); } catch (e) { app.innerHTML = `<div class="empty"><div class="big">${t('common.error')}</div>${esc(e.message)}</div>`; }
      window.scrollTo(0, 0);
      return;
    }
  }
  app.innerHTML = `<div class="empty"><div class="big">${t('common.notFound')}</div><a class="btn" href="/">${t('common.home')}</a></div>`;
}
window.addEventListener('popstate', router);
// Переход внутри сайта без перезагрузки страницы
function navigate(to) {
  if (to !== location.pathname) history.pushState(null, '', to);
  router();
}
document.addEventListener('click', (e) => {
  const a = e.target.closest('a[href^="/"]');
  if (!a || e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || a.target === '_blank') return;
  const href = a.getAttribute('href');
  if (/^\/(uploads|img|css|js)\//.test(href) || /\.[a-z0-9]+$/i.test(href)) return; // файлы открываем как есть
  e.preventDefault();
  navigate(href);
});
$('#burger').addEventListener('click', () => $('#nav').classList.toggle('open'));
$('#langBtn').addEventListener('click', () => {
  setLang(LANG === 'pl' ? 'ru' : 'pl');
  updateHeader();
  renderHoursBar();
  const bar = $('.cookie-bar');
  if (bar) { bar.remove(); cookieNotice(); }
  // Убираем ?lang=… из адреса, чтобы он не перебивал выбор при обновлении страницы
  if (location.search) history.replaceState(null, '', location.pathname);
  router();
});

function updateHeader() {
  const link = $('#adminLink');
  link.classList.toggle('hidden', !isStaff() && !isCourier());
  link.href = isCourier() ? '/courier' : '/admin';
  link.textContent = isCourier() ? '🚚' : '⚙';
  if (isCourier()) { link.title = 'Маршрут курьера'; link.setAttribute('aria-label', 'Маршрут курьера'); }
  $('#accountLink').title = state.me ? t('nav.accountOf', { name: state.me.name }) : t('nav.login');
}

// Складской учёт: выключен — нет остатков, «наличия» и разделов склада
const stockOn = () => !!state.meta?.stock_tracking;

/* ---------------- Витрина ---------------- */
function productCard(p) {
  const badge = p.badge ? `<span class="badge${p.category === 'caviar' ? ' red' : ''}">${esc(badgeName(p.badge))}</span>` : '';
  const stock = !p.in_stock ? `<span class="stock-tag out">${t('card.outOfStock')}</span>` : '';
  return `<article class="card">
    <a href="/product/${p.id}" class="card-img">${productImage(p)}${badge}${stock}</a>
    <div class="card-body">
      <div class="card-cat">${esc(catName(p.category))}</div>
      <a href="/product/${p.id}" class="card-title">${esc(pName(p))}</a>
      <div class="card-desc">${esc(pDesc(p))}</div>
      <div class="card-foot">
        ${p.price_on_request ? `<div class="price ask">${t('p.priceAsk')}</div>` : `<div class="price">${zl(p.price)} <small>/ ${esc(priceUnit(p))}</small></div>`}
        ${p.price_on_request && p.in_stock ? `<a class="btn sm cart" href="tel:+48690769815">📞 ${t('p.call')}</a>` : `<button class="btn sm cart" data-add="${p.id}" ${p.in_stock ? '' : 'disabled'}>${p.in_stock ? `<svg class="cart-ico" viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="M3 4h2.2l2.1 10.2a1.6 1.6 0 0 0 1.6 1.3h8.3a1.6 1.6 0 0 0 1.6-1.2L20.5 8H6.3" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/><circle cx="9.5" cy="19.5" r="1.4" fill="currentColor"/><circle cx="17" cy="19.5" r="1.4" fill="currentColor"/></svg>${t('card.toCart')}` : t('card.none')}</button>`}
      </div>
    </div>
  </article>`;
}
function bindAddButtons(products) {
  $$('[data-add]', app).forEach((b) => b.addEventListener('click', () => {
    const p = products.find((x) => x.id === Number(b.dataset.add));
    if (p) addToCart(p);
  }));
}

async function viewHome() {
  const { products } = await api('GET', '/api/products?featured=1');
  const cats = ['fresh', 'smoked', 'cured', 'dried', 'salted', 'caviar', 'seafood', 'frozen'];
  app.innerHTML = `
  <section class="hero">
    <div class="hero-text">
      <div class="gold-label">Warszawa</div>
      <h1>SHUL<span class="dot">.</span>FISH</h1>
      <div class="hero-sub">Premium quality</div>
      <div class="kinds">
        <span>${fishIcon()} ${t('home.kind1')}</span><span>${fishIcon()} ${t('home.kind2')}</span><span>${fishIcon()} ${t('home.kind3')}</span>
      </div>
      <div class="plaque">${t('home.plaque')}</div>
      <div class="hero-cta">
        <a href="/catalog" class="btn primary">${t('home.toCatalog')}</a>
        <a href="/catalog/caviar" class="btn">${t('home.caviar')}</a>
      </div>
    </div>
    <div class="hero-badge"><img src="/img/logo.jpg" alt="${esc(t('home.logoAlt'))}"></div>
  </section>

  <div class="features">
    <div class="feature"><span class="ico"><svg width="34" height="34" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5"><path d="M5 19c8 0 14-6 14-14C11 5 5 11 5 19zm0 0 7-7"/></svg></span><div><b>${t('home.f1')}</b><span>${t('home.f1s')}</span></div></div>
    <div class="feature"><span class="ico"><svg width="34" height="34" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5"><circle cx="12" cy="9" r="6"/><path d="m9 14-2 7 5-3 5 3-2-7"/><path d="m9.5 9 1.7 1.7L14.5 7.5"/></svg></span><div><b>${t('home.f2')}</b><span>${t('home.f2s')}</span></div></div>
    <div class="feature"><span class="ico"><svg width="34" height="34" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.5"><path d="M2 7h11v9H2zM13 10h4l3 3v3h-7z"/><circle cx="6" cy="17.5" r="1.6"/><circle cx="17" cy="17.5" r="1.6"/></svg></span><div><b>${t('home.f3')}</b><span>${t('home.f3s')}</span></div></div>
  </div>

  <h2 class="section-title">${t('home.categories')}</h2>
  <div class="cats">
    ${cats.map((k) => `<a href="/catalog/${k}" class="cat"><div class="cat-art">${productArt(k)}</div><b>${t('home.c.' + k)}</b><span>${t('home.c.' + k + '.s')}</span></a>`).join('')}
  </div>

  <h2 class="section-title">${t('home.hits')}</h2>
  <div class="grid">${products.map(productCard).join('') || `<div class="empty">${t('home.soon')}</div>`}</div>
  <div style="text-align:center;margin-top:26px"><a href="/catalog" class="btn">${t('home.allCatalog')}</a></div>`;
  bindAddButtons(products);
}

async function viewCatalog(category = '') {
  const cats = Object.keys(state.meta.categories);
  app.innerHTML = `
    <h1>${category && cats.includes(category) ? esc(catName(category)) : t('cat.title')}</h1>
    <div class="catalog-head">
      <div class="chips">
        <a class="chip ${!category ? 'active' : ''}" href="/catalog">${t('cat.all')}</a>
        ${cats.map((k) => `<a class="chip ${category === k ? 'active' : ''}" href="/catalog/${k}">${esc(catName(k))}</a>`).join('')}
      </div>
      <div class="search">
        <input class="input" id="q" placeholder="${esc(t('cat.search'))}" style="width:200px">
        <select class="input" id="sort" style="width:auto">
          <option value="">${t('cat.sortPop')}</option><option value="price_asc">${t('cat.sortCheap')}</option>
          <option value="price_desc">${t('cat.sortExp')}</option><option value="name">${t('cat.sortName')}</option>
        </select>
      </div>
    </div>
    <div class="grid" id="grid"></div>`;
  const load = async () => {
    const qs = new URLSearchParams();
    if (category) qs.set('category', category);
    if ($('#q').value.trim()) qs.set('q', $('#q').value.trim());
    if ($('#sort').value) qs.set('sort', $('#sort').value);
    if (LANG !== 'ru') qs.set('lang', LANG);
    const { products } = await api('GET', '/api/products?' + qs);
    $('#grid').innerHTML = products.map(productCard).join('') || `<div class="empty" style="grid-column:1/-1"><div class="big">${t('cat.nothing')}</div>${t('cat.tryOther')}</div>`;
    bindAddButtons(products);
  };
  let timer;
  $('#q').addEventListener('input', () => { clearTimeout(timer); timer = setTimeout(load, 250); });
  $('#sort').addEventListener('change', load);
  await load();
}

async function viewProduct(id) {
  const { product: p } = await api('GET', `/api/products/${id}`);
  document.title = `${pName(p)} — SHUL.FISH`;
  const step = stepFor(p.unit);
  const imgs = p.images;
  app.innerHTML = `
    <p><a href="/catalog/${p.category}" class="muted">← ${esc(catName(p.category))}</a></p>
    <div class="product-page">
      <div>
        <div class="gallery-main" id="mainImg">${imgs.length ? `<img src="${esc(imgs[0].url)}" alt="${esc(pName(p))}">` : productArt(p.category, catName(p.category).toUpperCase())}</div>
        ${imgs.length > 1 ? `<div class="thumbs">${imgs.map((im, i) => `<img src="${esc(im.url)}" data-i="${i}" class="${i === 0 ? 'active' : ''}" alt="">`).join('')}</div>` : ''}
      </div>
      <div>
        <div class="card-cat">${esc(catName(p.category))}</div>
        <h1>${esc(pName(p))}</h1>
        ${p.price_on_request ? `<div class="price ask" style="font-size:28px;margin:10px 0 16px">${t('p.priceAsk')}</div>` : `<div class="price" style="font-size:34px;margin:10px 0 16px">${zl(p.price)} <small>/ ${esc(priceUnit(p))}</small></div>`}
        <p style="white-space:pre-line">${esc(pDesc(p))}</p>
        <dl class="kv" style="margin:18px 0">
          <dt>${t('p.sku')}</dt><dd>${esc(p.sku || '—')}</dd>
          ${stockOn() ? `<dt>${t('p.availability')}</dt><dd>${p.in_stock ? `<span class="st ok">${t('p.inStock')}</span>` : `<span class="st out">${t('p.outOfStock')}</span>`}</dd>` : ''}
          ${p.piece_weight ? `<dt>${t('p.step')}</dt><dd>${esc(t('p.stepPiece', { g: pieceG(p) }))}</dd>` : p.unit === 'кг' ? `<dt>${t('p.step')}</dt><dd>${t('p.stepKg')}</dd>` : ''}
        </dl>
        ${p.in_stock && p.price_on_request ? `<p class="muted" style="margin:0 0 12px">${t('p.askNote')}</p><a class="btn cart" href="tel:+48690769815">📞 ${t('p.call')} +48 690 769 815</a>` : ''}
        ${p.in_stock && !p.price_on_request ? `<div style="display:flex;gap:12px;flex-wrap:wrap;align-items:center">
          <div class="qty"><button id="minus">−</button><input id="qty" value="${step}" inputmode="decimal"><button id="plus">+</button></div>
          <button class="btn cart" id="buy"><svg class="cart-ico" viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="M3 4h2.2l2.1 10.2a1.6 1.6 0 0 0 1.6 1.3h8.3a1.6 1.6 0 0 0 1.6-1.2L20.5 8H6.3" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/><circle cx="9.5" cy="19.5" r="1.4" fill="currentColor"/><circle cx="17" cy="19.5" r="1.4" fill="currentColor"/></svg>${t('card.toCart')}</button>
        </div>` : ''}
        ${can('products.edit') ? `<p style="margin-top:22px"><a class="btn sm ghost" href="/admin/products" data-edit="${p.id}">${t('p.edit')}</a></p>` : ''}
      </div>
    </div>`;
  $$('.thumbs img').forEach((th) => th.addEventListener('click', () => {
    $('#mainImg').innerHTML = `<img src="${esc(imgs[th.dataset.i].url)}" alt="">`;
    $$('.thumbs img').forEach((x) => x.classList.toggle('active', x === th));
  }));
  if (p.in_stock && !p.price_on_request) {
    const q = $('#qty');
    const norm = (v) => Math.max(step, Math.round(v / step) * step);
    $('#minus').onclick = () => { q.value = norm(Number(q.value.replace(',', '.')) - step); };
    $('#plus').onclick = () => { q.value = norm(Number(q.value.replace(',', '.')) + step); };
    $('#buy').onclick = () => addToCart(p, norm(Number(q.value.replace(',', '.')) || step));
  }
  const ed = $('[data-edit]');
  if (ed) ed.addEventListener('click', (e) => { e.preventDefault(); editProduct(p.id); });
}

function viewDelivery() {
  app.innerHTML = `<h1>${t('del.title')}</h1>
  <div class="two-col">
    <div class="panel glow">
      <h3>${t('del.city')}</h3><p class="muted">${t('del.cityText')}</p>
      <div class="panel" style="margin:18px 0;border-color:var(--gold)">
        <h3 style="margin-top:0">${t('del.price')}</h3>
        <div class="price" style="font-size:26px">${t('del.priceKm')}</div>
        <p style="margin:6px 0 10px"><b>${t('del.priceMin')}</b> · ${t('del.pricePickup')}</p>
        <p class="muted" style="margin:0 0 6px">${t('del.priceTable')}</p>
        <p class="muted" style="margin:0;font-size:13px">${t('del.priceNote')}</p>
      </div>
      <h3 style="margin-top:20px">${t('del.areas')}</h3><p class="muted">${t('del.radius')}</p><ul class="muted">${DELIVERY_AREAS.map(([, n]) => `<li>${esc(n[LANG] || n.ru)}</li>`).join('')}</ul>
      <h3 style="margin-top:20px">${t('del.pickup')}</h3><p class="muted">${t('del.pickupText')}</p>
      <h3 style="margin-top:20px">${t('del.weight')}</h3><p class="muted">${t('del.weightText')}</p>
    </div>
    <div class="panel">
      <h3>${t('del.pay')}</h3><p class="muted">${t('del.payText')}</p>
      <h3 style="margin-top:20px">${t('del.store')}</h3><p class="muted">${t('del.storeText')}</p>
    </div>
  </div>`;
}

/* ---------------- Корзина и оформление ---------------- */
const consentBox = () => `<label class="check consent"><input type="checkbox" name="consent" required> <span>${t('consent')}</span></label>`;
function cartTotal() { return state.cart.reduce((s, i) => s + lineSum(i), 0); }
function viewCart() {
  if (!state.cart.length) {
    app.innerHTML = `<div class="empty"><div class="big">${t('cart.empty')}</div><p>${t('cart.emptyText')}</p><a href="/catalog" class="btn primary">${t('cart.toCatalog')}</a></div>`;
    return;
  }
  const me = state.me || {};
  app.innerHTML = `<h1>${t('cart.title')}</h1>
  <div class="two-col">
    <div class="panel"><div id="cartRows"></div><div class="cart-row delivery-row" id="dRow"></div></div>
    <form class="panel glow form" id="checkout">
      <h3>${t('cart.checkout')}</h3>
      <label class="field">${t('f.name')}<input class="input" name="customer_name" required autocomplete="name" value="${esc(me.name || '')}"></label>
      <div class="form-row">
        <label class="field">${t('f.phone')}<input class="input" name="phone" required autocomplete="tel" placeholder="+48 …" value="${esc(me.phone || '')}"></label>
        <label class="field">${t('f.email')}<input class="input" name="email" type="email" autocomplete="email" value="${esc(me.email || '')}"></label>
      </div>
      <div class="radio-cards">
        <label><input type="radio" name="delivery" value="courier" checked> ${t('cart.courier')}</label>
        <label><input type="radio" name="delivery" value="pickup"> ${t('cart.pickup')}</label>
      </div>
      <div id="addrField" class="form">
        <label class="field">${t('cart.area')}<select class="input" name="area">${DELIVERY_AREAS.map(([k, n]) => `<option value="${k}">${esc(n[LANG] || n.ru)}</option>`).join('')}</select></label>
        <label class="field">${t('cart.address')}<input class="input" name="address" autocomplete="street-address" placeholder="${esc(t('cart.addressPh'))}"></label>
      </div>
      <label class="field">${t('cart.comment')}<textarea class="input" name="comment" placeholder="${esc(t('cart.commentPh'))}"></textarea></label>
      <div class="total-line"><span class="muted">${t('cart.goods')}</span><span id="goods"></span></div>
      <div class="total-line"><span class="muted">${t('cart.delivery')}</span><span id="dfee"></span></div>
      <div class="total-line big"><span>${t('cart.total')}</span><b id="total"></b></div>
      <p class="muted" style="margin:-6px 0 0;font-size:13px">${t('cart.weightNote')}</p>
      ${consentBox()}
      ${state.meta?.orders_paused ? `<div class="panel" style="border-color:var(--warn)">${t('cart.paused')}</div>` : ''}
      ${!state.meta?.orders_paused && cartClosed() ? `<div class="panel" style="border-color:var(--warn)">${esc(t('cart.closed', hoursParams()))}</div>` : ''}
      <button class="btn primary" type="submit" ${state.meta?.orders_paused || cartClosed() ? 'disabled' : ''}>${t('cart.order')}</button>
      ${state.me ? '' : `<p class="muted" style="margin:0;font-size:13px">${t('cart.loginHint')}</p>`}
    </form>
  </div>`;
  const renderRows = () => {
    $('#cartRows').innerHTML = state.cart.map((i, idx) => `
      <div class="cart-row">
        <div class="thumb">${productImage(i)}</div>
        <div><a href="/product/${i.id}"><b>${esc(pName(i))}</b></a><div class="muted">${zl(i.price)} / ${esc(priceUnit(i))}${i.piece_weight ? ` · ${esc(t('p.piece', { g: pieceG(i) }))}` : ''}</div></div>
        <div class="qty row-qty"><button data-dec="${idx}">−</button><input value="${fmtQty(i.qty)}" readonly><button data-inc="${idx}">+</button></div>
        <div class="price" style="font-size:18px">${i.piece_weight ? '≈ ' : ''}${zl(lineSum(i))}</div>
        <button class="btn-icon" data-del="${idx}" title="${esc(t('cart.remove'))}" aria-label="${esc(t('cart.remove'))}">✕</button>
      </div>`).join('');
    updateTotals();
    $$('[data-inc]').forEach((b) => b.onclick = () => { const i = state.cart[b.dataset.inc]; i.qty += stepFor(i.unit); saveCart(); renderRows(); });
    $$('[data-dec]').forEach((b) => b.onclick = () => { const i = state.cart[b.dataset.dec]; i.qty = Math.max(stepFor(i.unit), i.qty - stepFor(i.unit)); saveCart(); renderRows(); });
    $$('[data-del]').forEach((b) => b.onclick = () => { state.cart.splice(Number(b.dataset.del), 1); saveCart(); state.cart.length ? renderRows() : viewCart(); });
  };
  // Стоимость доставки: 2 zł за начатый км, считает сервер по адресу
  let dq = { state: 'enter' };
  function updateTotals() {
    const goods = Math.round(cartTotal() * 100) / 100;
    const pickup = $('#checkout') && $('#checkout').delivery.value === 'pickup';
    const fee = pickup ? 0 : dq.state === 'ok' ? dq.fee : 0;
    $('#goods').textContent = zl(goods);
    $('#dfee').innerHTML = pickup ? t('cart.dFree')
      : dq.state === 'ok' ? esc(dq.fee > dq.km * dq.rate ? t('cart.dMin', { km: dq.km, sum: zl(dq.fee) }) : t('cart.dKm', { km: dq.km, rate: dq.rate, sum: zl(dq.fee) }))
      : dq.state === 'loading' ? t('cart.dCalc')
      : dq.state === 'unknown' ? t('cart.dUnknown')
      : dq.state === 'error' ? `<span style="color:var(--warn)">${esc(dq.msg)}</span>`
      : `<span class="muted">${t('cart.dEnter')}</span>`;
    $('#total').textContent = zl(Math.round((goods + fee) * 100) / 100);
    // Доставка — отдельной строкой в списке под товарами
    const truck = '<svg viewBox="0 0 24 24" width="30" height="30" fill="none" stroke="currentColor" stroke-width="1.6"><path d="M2 6h11v9H2zM13 9h4l4 4v2h-8z"/><circle cx="6" cy="17" r="2"/><circle cx="17" cy="17" r="2"/></svg>';
    const [title, detail, price] = pickup ? [t('cart.dRowPickup'), '', t('cart.dFree')]
      : dq.state === 'ok' ? [t('cart.delivery'), esc(dq.fee > dq.km * dq.rate ? t('cart.dRowMin', { km: dq.km }) : t('cart.dRowKm', { km: dq.km, rate: dq.rate })), zl(dq.fee)]
      : dq.state === 'loading' ? [t('cart.delivery'), t('cart.dCalc'), '…']
      : dq.state === 'unknown' ? [t('cart.delivery'), t('cart.dUnknown'), '—']
      : dq.state === 'error' ? [t('cart.delivery'), `<span style="color:var(--warn)">${esc(dq.msg)}</span>`, '—']
      : [t('cart.delivery'), t('cart.dRowNoAddr'), '—'];
    $('#dRow').innerHTML = `<div class="thumb d-ico">${truck}</div><div><b>${title}</b>${detail ? `<div class="muted">${detail}</div>` : ''}</div><div class="price" style="font-size:18px">${price}</div>`;
  }
  let quoteTimer = null, quoteSeq = 0;
  async function requote() {
    const f = $('#checkout');
    if (f.delivery.value === 'pickup') { updateTotals(); return; }
    const address = f.address.value.trim();
    if (address.length < 3) { dq = { state: 'enter' }; updateTotals(); return; }
    const seq = ++quoteSeq;
    dq = { state: 'loading' }; updateTotals();
    try {
      const r = await api('POST', '/api/delivery/quote', { area: f.area.value, address });
      if (seq !== quoteSeq) return;
      dq = r.fee == null ? { state: 'unknown' } : { state: 'ok', fee: r.fee, km: r.km_billed, rate: r.price_per_km };
    } catch (err) {
      if (seq !== quoteSeq) return;
      dq = { state: 'error', msg: err.message };
    }
    updateTotals();
  }
  renderRows();
  const form = $('#checkout');
  form.addEventListener('change', (e) => {
    $('#addrField').classList.toggle('hidden', form.delivery.value === 'pickup');
    if (e.target.name === 'delivery' || e.target.name === 'area' || e.target.name === 'address') requote();
  });
  form.address.addEventListener('input', () => { clearTimeout(quoteTimer); quoteTimer = setTimeout(requote, 900); });
  form.addEventListener('submit', async (e) => {
    e.preventDefault();
    const fd = Object.fromEntries(new FormData(form));
    try {
      const { order } = await api('POST', '/api/orders', { ...fd, lang: LANG, consent: form.consent.checked, items: state.cart.map((i) => ({ product_id: i.id, qty: i.qty })) });
      state.cart = []; saveCart();
      app.innerHTML = `<div class="empty"><div class="big">${t('cart.thanks', { id: order.id })}</div>
        <p>${t('cart.thanksText', { sum: zl(order.grand_total), phone: esc(order.phone) })}</p>
        <a href="/catalog" class="btn">${t('cart.continue')}</a></div>`;
    } catch (err) { toast(err.message, true); }
  });
}

/* ---------------- Вход / регистрация / кабинет ---------------- */
function viewAuth(mode) {
  if (state.me) { navigate('/account'); return; }
  const reg = mode === 'register';
  app.innerHTML = `<div class="auth-box panel glow">
    <div class="tabs"><a class="chip ${reg ? '' : 'active'}" href="/login">${t('auth.login')}</a><a class="chip ${reg ? 'active' : ''}" href="/register">${t('auth.register')}</a></div>
    <form class="form" id="authForm">
      ${reg ? `<label class="field">${t('f.name')}<input class="input" name="name" required autocomplete="name"></label>` : ''}
      <label class="field">${t('f.email')}<input class="input" name="email" type="email" required autocomplete="email"></label>
      ${reg ? `<label class="field">${t('f.phone')}<input class="input" name="phone" autocomplete="tel" placeholder="+48 …"></label>` : ''}
      <label class="field">${t('f.password')}<input class="input" name="password" type="password" required minlength="${reg ? 8 : 1}" autocomplete="${reg ? 'new-password' : 'current-password'}"></label>
      ${reg ? consentBox() : ''}
      <button class="btn primary" type="submit">${reg ? t('auth.create') : t('auth.enter')}</button>
    </form>
  </div>`;
  $('#authForm').addEventListener('submit', async (e) => {
    e.preventDefault();
    try {
      const fd = Object.fromEntries(new FormData(e.target));
      if (reg) fd.consent = e.target.consent.checked;
      const r = await api('POST', reg ? '/api/auth/register' : '/api/auth/login', fd);
      if (r.twofa_required) { viewTwofaLogin(r.ticket); return; }
      afterLogin(r.user);
    } catch (err) { toast(err.message, true); }
  });
}
// Сотрудник, который ещё не включил 2FA: пускаем только в кабинет, чтобы включить
const needs2fa = (u) => !!u && u.twofa_required && !u.twofa;
function afterLogin(user) {
  state.me = user; updateHeader();
  toast(t('auth.welcome', { name: user.name }));
  navigate(user.role === 'customer' || needs2fa(user) ? '/account' : user.role === 'courier' ? '/courier' : '/admin');
}
// Второй шаг входа: код из приложения-аутентификатора или резервный код
function viewTwofaLogin(ticket) {
  app.innerHTML = `<div class="auth-box panel glow">
    <h2 style="margin-top:0">🔐 ${t('tf.loginTitle')}</h2>
    <p class="muted">${t('tf.loginText')}</p>
    <form class="form" id="tfLogin">
      <label class="field">${t('tf.codeOrBackup')}<input class="input code-input" name="code" required autocomplete="one-time-code" inputmode="numeric" maxlength="12" autofocus></label>
      <button class="btn primary" type="submit">${t('tf.confirm')}</button>
      <a href="/login" class="muted" style="text-align:center">← ${t('auth.login')}</a>
    </form>
  </div>`;
  const f = $('#tfLogin');
  f.code.focus();
  f.addEventListener('submit', async (e) => {
    e.preventDefault();
    try { afterLogin((await api('POST', '/api/auth/2fa', { ticket, code: f.code.value })).user); }
    catch (err) {
      toast(err.message, true);
      if (/истекло|wygasł|expired/i.test(err.message)) navigate('/login');
      f.code.value = ''; f.code.focus();
    }
  });
}

async function viewAccount() {
  if (!state.me) { navigate('/login'); return; }
  const me = state.me;
  const orders = needs2fa(me) ? [] : (await api('GET', '/api/orders/my')).orders;
  app.innerHTML = `<h1>${t('acc.title')}</h1>
  ${needs2fa(me) ? `<div class="panel glow tf-alert" style="margin-bottom:16px">🔐 <b>${t('tf.required')}</b></div>` : ''}
  <div class="two-col">
    <div>
      <h3>${t('acc.orders')}</h3>
      ${orders.length ? orders.map((o) => orderCard(o)).join('') : `<div class="panel empty">${t('acc.noOrders')}</div>`}
    </div>
    <div class="panel glow">
      <div style="display:flex;justify-content:space-between;align-items:center;gap:10px">
        <h3 style="margin:0">${esc(me.name)}</h3><span class="role-pill role-${me.role}">${t('role.' + me.role)}</span>
      </div>
      <p class="muted">${esc(me.email)}</p>
      ${isStaff() && !needs2fa(me) ? `<p><a href="/admin" class="btn primary">${t('acc.admin')}</a></p>` : ''}
      ${isCourier() && !needs2fa(me) ? '<p><a href="/courier" class="btn primary">🚚 Маршрут доставки</a></p>' : ''}
      ${twofaPanel(me)}
      <form class="form" id="profile">
        <label class="field">${t('f.name')}<input class="input" name="name" value="${esc(me.name)}" autocomplete="name"></label>
        <label class="field">${t('f.phone')}<input class="input" name="phone" value="${esc(me.phone || '')}" autocomplete="tel"></label>
        <label class="field">${t('acc.oldPw')}<input class="input" name="old_password" type="password" autocomplete="current-password"></label>
        <label class="field">${t('acc.newPw')}<input class="input" name="new_password" type="password" minlength="8" autocomplete="new-password"></label>
        <button class="btn" type="submit">${t('common.save')}</button>
      </form>
      <button class="btn danger" id="logout" style="margin-top:14px;width:100%">${t('acc.logout')}</button>
      ${me.role === 'customer' ? `<button class="btn sm ghost" id="delAcc" style="margin-top:10px;width:100%">${t('acc.delete')}</button>` : ''}
    </div>
  </div>`;
  $('#profile').addEventListener('submit', async (e) => {
    e.preventDefault();
    try { const { user } = await api('PUT', '/api/me', Object.fromEntries(new FormData(e.target))); state.me = user; toast(t('common.saved')); viewAccount(); }
    catch (err) { toast(err.message, true); }
  });
  $('#logout').addEventListener('click', logout);
  $('#tfEnable')?.addEventListener('click', twofaEnableFlow);
  $('#tfDisable')?.addEventListener('click', () => twofaConfirmFlow('disable'));
  $('#tfBackup')?.addEventListener('click', () => twofaConfirmFlow('backup'));
  $('#delAcc')?.addEventListener('click', () => openModal(`<h2>${t('acc.delTitle')}</h2>
    <p>${t('acc.delText')}</p>
    <form class="form" id="delForm"><label class="field">${t('acc.delPw')}<input class="input" name="password" type="password" required autocomplete="current-password"></label>
    <div style="display:flex;gap:10px;justify-content:flex-end"><button type="button" class="btn ghost" data-close>${t('common.cancel')}</button><button class="btn danger">${t('acc.delBtn')}</button></div></form>`, (root) => {
    $('#delForm', root).addEventListener('submit', async (e) => {
      e.preventDefault();
      try {
        await api('POST', '/api/me/delete', { password: e.target.password.value });
        closeModal(); state.me = null; updateHeader(); navigate('/'); toast(t('acc.deleted'));
      } catch (err) { toast(err.message, true); }
    });
  }));
}
function twofaPanel(me) {
  return `<div class="tf-box${needs2fa(me) ? ' tf-need' : ''}">
    <div style="display:flex;justify-content:space-between;align-items:center;gap:10px">
      <b>🔐 ${t('tf.title')}</b>${me.twofa ? `<span class="st ok">${t('tf.on')}</span>` : `<span class="st out">${t('tf.off')}</span>`}
    </div>
    <p class="muted" style="font-size:13px">${t('tf.intro')}</p>
    ${me.twofa ? `<p style="font-size:13px">${t('tf.backupLeft', { n: me.twofa_backup_left })}</p>
      <div style="display:flex;gap:8px;flex-wrap:wrap"><button class="btn sm" id="tfBackup" type="button">${t('tf.newBackup')}</button>
      ${me.twofa_required ? '' : `<button class="btn sm ghost" id="tfDisable" type="button">${t('tf.disable')}</button>`}</div>`
    : `<button class="btn ${needs2fa(me) ? 'primary' : ''}" id="tfEnable" type="button" style="width:100%">${t('tf.enable')}</button>`}
  </div>`;
}
const groupKey = (k) => k.replace(/(.{4})/g, '$1 ').trim();
function twofaEnableFlow() {
  openModal(`<h2>🔐 ${t('tf.title')}</h2><p class="muted">${t('tf.step1')}</p>
    <form class="form" id="tfPw"><label class="field">${t('f.password')}<input class="input" name="password" type="password" required autocomplete="current-password"></label>
    <div style="display:flex;gap:10px;justify-content:flex-end"><button type="button" class="btn ghost" data-close>${t('common.cancel')}</button><button class="btn primary">${t('tf.next')}</button></div></form>`, (root) => {
    const f = $('#tfPw', root);
    f.password.focus();
    f.addEventListener('submit', async (e) => {
      e.preventDefault();
      let setup;
      try { setup = await api('POST', '/api/me/2fa/setup', { password: f.password.value }); } catch (err) { toast(err.message, true); return; }
      root.innerHTML = `<h2>🔐 ${t('tf.title')}</h2><p class="muted">${t('tf.step2')}</p>
        <div class="tf-qr"><img src="${setup.qr}" alt="QR" width="200" height="200"></div>
        <p style="text-align:center"><a class="btn sm" href="${esc(setup.uri)}">${t('tf.openApp')}</a></p>
        <p class="muted" style="font-size:13px;margin-bottom:4px">${t('tf.key')}</p>
        <div class="tf-key">${groupKey(setup.secret)}</div>
        <form class="form" id="tfCode"><label class="field">${t('tf.code')}<input class="input code-input" name="code" required autocomplete="one-time-code" inputmode="numeric" maxlength="7" pattern="[0-9 ]{6,7}"></label>
        <div style="display:flex;gap:10px;justify-content:flex-end"><button type="button" class="btn ghost" data-close>${t('common.cancel')}</button><button class="btn primary">${t('tf.confirm')}</button></div></form>`;
      const c = $('#tfCode', root);
      c.addEventListener('submit', async (ev) => {
        ev.preventDefault();
        try {
          const r = await api('POST', '/api/me/2fa/enable', { code: c.code.value });
          state.me = r.user; updateHeader();
          toast(t('tf.enabled'));
          showBackupCodes(r.backup_codes);
        } catch (err) { toast(err.message, true); c.code.value = ''; c.code.focus(); }
      });
    });
  });
}
function showBackupCodes(codes) {
  const text = `SHUL.FISH — ${t('tf.backupTitle')} (${state.me.email})\n\n${codes.join('\n')}\n`;
  openModal(`<h2>${t('tf.backupTitle')}</h2><p>${t('tf.backupText')}</p>
    <div class="tf-codes">${codes.map((c) => `<code>${esc(c)}</code>`).join('')}</div>
    <div style="display:flex;gap:10px;flex-wrap:wrap;justify-content:flex-end;margin-top:14px">
      <button class="btn sm" id="tfCopy" type="button">${t('tf.copy')}</button>
      <button class="btn sm" id="tfDl" type="button">${t('tf.download')}</button>
      <button class="btn primary" id="tfDone" type="button">${t('tf.saved')}</button></div>`, (root) => {
    $('#tfCopy', root).addEventListener('click', async () => { try { await navigator.clipboard.writeText(text); toast(t('tf.copied')); } catch { toast(text); } });
    $('#tfDl', root).addEventListener('click', () => {
      const a = document.createElement('a');
      a.href = URL.createObjectURL(new Blob([text], { type: 'text/plain' }));
      a.download = 'shulfish-backup-codes.txt';
      document.body.appendChild(a); a.click(); a.remove();
      setTimeout(() => URL.revokeObjectURL(a.href), 1000);
    });
    $('#tfDone', root).addEventListener('click', () => { closeModal(); viewAccount(); });
  });
}
// Отключение 2FA и новые резервные коды: пароль + текущий код
function twofaConfirmFlow(kind) {
  openModal(`<h2>${kind === 'disable' ? t('tf.disable') : t('tf.newBackup')}</h2><p class="muted">${t('tf.confirmText')}</p>
    <form class="form" id="tfConf">
      <label class="field">${t('f.password')}<input class="input" name="password" type="password" required autocomplete="current-password"></label>
      <label class="field">${t('tf.codeOrBackup')}<input class="input code-input" name="code" required autocomplete="one-time-code" inputmode="numeric" maxlength="12"></label>
      <div style="display:flex;gap:10px;justify-content:flex-end"><button type="button" class="btn ghost" data-close>${t('common.cancel')}</button><button class="btn ${kind === 'disable' ? 'danger' : 'primary'}">${t('tf.confirm')}</button></div>
    </form>`, (root) => {
    const f = $('#tfConf', root);
    f.addEventListener('submit', async (e) => {
      e.preventDefault();
      try {
        const r = await api('POST', `/api/me/2fa/${kind}`, { password: f.password.value, code: f.code.value });
        if (kind === 'disable') { state.me = r.user; closeModal(); toast(t('tf.disabled')); viewAccount(); }
        else showBackupCodes(r.backup_codes);
      } catch (err) { toast(err.message, true); }
    });
  });
}
async function logout() {
  await api('POST', '/api/auth/logout', {});
  state.me = null; updateHeader(); navigate('/');
  toast(t('acc.loggedOut'));
}
// Роли в админке всегда по-русски
const roleName = (r) => ({ admin: 'Администратор', manager: 'Менеджер', courier: 'Курьер', customer: 'Покупатель' }[r] || r);
// manage = true — карточка заказа в админке (по-русски), иначе — в кабинете покупателя (на языке сайта)
function orderCard(o, manage = false) {
  const tt = (key, vars) => (manage ? I18N.ru[key].replace(/\{(\w+)\}/g, (_, k) => vars?.[k] ?? '') : t(key, vars));
  return `<div class="panel order-card">
    <div class="order-head">
      <div><b style="font:600 18px var(--head)">${tt('order.n', { id: o.id })}</b> <span class="muted">· ${fmtDate(o.created_at)}</span></div>
      ${manage ? `<select class="input" data-status="${o.id}" style="width:auto" ${o.status === 'cancelled' ? 'disabled' : ''}>${Object.entries(state.meta.order_statuses).map(([k, v]) => `<option value="${k}" ${k === o.status ? 'selected' : ''}>${v}</option>`).join('')}</select>` : `<span class="st st-${o.status}">${esc(statusName(o.status))}</span>`}
    </div>
    ${manage ? `<div class="muted" style="font-size:14px">${esc(o.customer_name)} · <a href="tel:${esc(o.phone)}" style="color:var(--gold-2)">${esc(o.phone)}</a>${o.email ? ' · ' + esc(o.email) : ''}${o.lang === 'pl' ? ' · 🇵🇱 PL' : ''}<br>${o.delivery === 'pickup' ? 'Самовывоз' : 'Курьер: ' + esc(o.address) + (o.distance_km != null ? ` · ${o.distance_km} км` : ' · <span style="color:var(--warn)">расстояние не проверено</span>')}${o.comment ? `<br>💬 ${esc(o.comment)}` : ''}</div>` : ''}
    <ul class="order-items">${o.items.map((i) => `<li>${esc(manage ? i.name : (LANG === 'pl' && i.name_pl) || i.name)} — ${fmtQty(i.qty)} ${esc(manage ? i.unit : unitName(i.unit))} × ${zl(i.price)}${i.piece_weight ? `/${manage ? 'кг' : t('p.perKg')} (≈ ${fmtQty(Math.round(i.qty * i.piece_weight * 1000) / 1000)} ${manage ? 'кг' : t('p.perKg')})` : ''}</li>`).join('')}</ul>
    ${o.total_final != null
      ? `<div class="total-line"><span class="muted">${tt('order.goodsEst')}</span><span class="muted">${zl(o.total)}</span></div>
         <div class="total-line"><span class="muted">${tt('order.goodsFinal')}</span><span>${zl(o.total_final)}</span></div>`
      : `<div class="total-line"><span class="muted">${tt('order.goods')}</span><span>${zl(o.total)}</span></div>`}
    ${o.delivery === 'courier' ? `<div class="total-line"><span class="muted">${tt('order.delivery')}</span><span>${o.delivery_fee == null ? tt('order.dUnknown') : zl(o.delivery_fee)}</span></div>` : ''}
    <div class="total-line"><span class="muted">${tt(o.total_final == null && o.status === 'new' ? 'order.sumEst' : 'order.sum')}</span><b class="price" style="font-size:20px">${zl(o.grand_total)}</b></div>
    ${manage && o.paid_method ? `<div class="paid-note">✅ Оплачено ${o.paid_method === 'cash' ? 'наличными' : 'картой'} · ${fmtDate(o.paid_at)}${o.paid_by ? ` · ${esc(o.paid_by)}` : ''}</div>` : ''}
    ${manage && o.status !== 'cancelled' ? `<form class="form-row" data-final="${o.id}" style="margin-top:8px;align-items:end">
      <label class="field" style="margin:0">Товары по факт. весу, zł<input class="input" name="total" inputmode="decimal" placeholder="${o.total}" value="${o.total_final ?? ''}"></label>
      ${o.delivery === 'courier' ? `<label class="field" style="margin:0">Доставка, zł<input class="input" name="delivery_fee" inputmode="decimal" value="${o.delivery_fee ?? ''}"></label>` : ''}
      <button class="btn" type="submit">Сохранить</button></form>` : ''}
  </div>`;
}

/* ================================================================== */
/*                         ПАНЕЛЬ УПРАВЛЕНИЯ                            */
/* ================================================================== */
const ADMIN_SECTIONS = [
  ['dashboard', 'Сводка', null],
  ['products', 'Товары', 'products.edit'],
  ['inventory', 'Складской учёт', 'inventory.view'],
  ['movements', 'Движения', 'inventory.view'],
  ['orders', 'Заказы', 'orders.manage'],
  ['users', 'Сотрудники', 'users.manage'],
  ['sheets', 'Google Таблица', 'users.manage'],
  ['percent', '10% с заказов', 'admin'],
  ['log', 'Журнал', 'log.view'],
];
async function viewAdmin(section = 'dashboard') {
  if (!state.me) { navigate('/login'); return; }
  if (!isStaff()) { app.innerHTML = '<div class="empty"><div class="big">Доступ запрещён</div>Раздел только для сотрудников.</div>'; return; }
  const allowed = ADMIN_SECTIONS.filter(([k, , p]) => (stockOn() || !['inventory', 'movements'].includes(k)) && (!p || (p === 'admin' ? state.me.role === 'admin' : can(p))));
  if (!allowed.find(([k]) => k === section)) section = 'dashboard';
  let stats = {};
  try { stats = await api('GET', '/api/stats'); } catch { /* нет прав на сводку */ }
  app.innerHTML = `<div class="admin-layout">
    <aside class="panel side">
      <div class="who"><b>${esc(state.me.name)}</b><span class="role-pill role-${state.me.role}">${roleName(state.me.role)}</span></div>
      ${allowed.map(([k, t]) => `<a href="/admin/${k}" class="${k === section ? 'active' : ''}">${t}${k === 'orders' && stats.orders_new ? `<span class="count">${stats.orders_new}</span>` : ''}</a>`).join('')}
      <a href="/" >← На сайт</a>
    </aside>
    <section id="adminMain"></section>
  </div>`;
  const main = $('#adminMain');
  const views = { dashboard: adminDashboard, products: adminProducts, inventory: adminInventory, movements: adminMovements, orders: adminOrders, users: adminUsers, log: adminLog, sheets: adminSheets, percent: adminPercent };
  await views[section](main, stats);
}

function adminDashboard(main, stats) {
  const perms = state.me.permissions.map((p) => `<li>${esc(state.meta.permissions[p])}</li>`).join('');
  const paused = !!state.meta.orders_paused;
  main.innerHTML = `<h2>Сводка</h2>
    ${state.me.role === 'admin' ? `<div class="panel" style="margin-bottom:20px;border-color:${paused ? 'var(--warn)' : 'var(--line)'}">
      <h3 style="margin-top:0">${paused ? '⏸ Приём заказов приостановлен' : '✅ Приём заказов открыт'}</h3>
      <p class="muted">${paused ? 'Покупатели видят каталог, но оформить заказ не могут.' : 'Покупатели могут оформлять заказы.'}</p>
      <button class="btn ${paused ? 'primary' : ''}" id="toggleOrders">${paused ? 'Открыть приём заказов' : 'Приостановить приём заказов'}</button>
    </div>` : (paused ? '<div class="panel" style="margin-bottom:20px;border-color:var(--warn)">⏸ Приём заказов приостановлен администратором</div>' : '')}
    ${stats.weak_passwords ? `<div class="panel" style="border-color:var(--danger);margin-bottom:20px"><h3 style="color:var(--danger)">⚠ Небезопасные пароли</h3>
      <p>У этих учётных записей стоит общеизвестный пароль: <b>${stats.weak_passwords.map(esc).join(', ')}</b>. Любой может войти под ними — смените пароли в разделе «Сотрудники» или в личном кабинете.</p></div>` : ''}
    <div class="stats">
      ${'orders_new' in stats ? `<a href="/admin/orders" class="stat"><div class="v">${stats.orders_new}</div><div class="l">Новых заказов</div></a>
      <div class="stat"><div class="v">${stats.orders_active}</div><div class="l">Заказов в работе</div></div>` : ''}
      ${'revenue_30d' in stats ? `<div class="stat"><div class="v">${zl(stats.revenue_30d)}</div><div class="l">Выручка за 30 дней</div></div>
      <div class="stat"><div class="v">${stats.products}</div><div class="l">Позиций в каталоге</div></div>` : ''}
    </div>
    ${stats.low_stock?.length ? `<div class="panel" style="margin-bottom:20px"><h3>⚠ Заканчиваются / нет в наличии</h3>
      <div class="table-wrap"><table><tr><th>Товар</th><th class="num">Остаток</th><th class="num">Минимум</th></tr>
      ${stats.low_stock.map((p) => `<tr><td>${esc(p.name)}</td><td class="num ${p.stock <= 0 ? 'neg' : ''}">${fmtQty(p.stock)} ${esc(p.unit)}</td><td class="num">${fmtQty(p.min_stock)}</td></tr>`).join('')}</table></div></div>` : ''}
    <div class="panel"><h3>Ваши права доступа</h3><ul class="muted">${perms}</ul></div>`;
  $('#toggleOrders')?.addEventListener('click', async () => {
    const next = !state.meta.orders_paused;
    if (!confirm(next ? 'Приостановить приём заказов?' : 'Открыть приём заказов?')) return;
    try {
      const r = await api('PUT', '/api/settings/orders', { paused: next });
      state.meta.orders_paused = r.orders_paused;
      toast(r.orders_paused ? 'Приём заказов приостановлен' : 'Приём заказов открыт');
      adminDashboard(main, stats);
    } catch (err) { toast(err.message, true); }
  });
}

/* ---------- Автоперевод названия и описания на польский ---------- */
// Польское поле заполняется само, пока его не правили вручную. Ручную правку не перезаписываем.
function setupAutoTranslate(f) {
  const pairs = [
    { ru: f.name, pl: f.name_pl, kind: 'name', st: $('#trName'), saved: f.dataset.nameAuto || '' },
    { ru: f.description, pl: f.description_pl, kind: 'text', st: $('#trDesc'), saved: f.dataset.descAuto || '' },
  ];
  f._plAuto = {};
  for (const x of pairs) {
    // поле считается «автоматическим», если оно пустое или в нём наш прошлый перевод
    let auto = !x.pl.value.trim() || (!!x.saved && x.pl.value === x.saved), lastAuto = auto ? x.pl.value : '', timer = null, seq = 0;
    const mark = () => { f._plAuto[x.kind] = auto && !!x.pl.value.trim(); };
    mark();
    const show = (html) => { x.st.innerHTML = html; };
    const run = async () => {
      const text = x.ru.value.trim();
      if (!auto) return;
      if (!text) { x.pl.value = ''; lastAuto = ''; show(''); return; }
      const my = ++seq;
      show('· перевожу…');
      try {
        const r = await api('POST', '/api/translate', { text, kind: x.kind });
        if (my !== seq || !auto) return;
        x.pl.value = r.text; lastAuto = r.text; mark();
        show(r.source === 'glossary' ? '· ✓ переведено по словарю' : '· ✓ переведено автоматически — проверьте');
      } catch (err) { if (my === seq) show(`· <span style="color:var(--warn)">${esc(err.message)}</span>`); }
    };
    x.ru.addEventListener('input', () => { clearTimeout(timer); timer = setTimeout(run, x.kind === 'name' ? 600 : 1200); });
    x.ru.addEventListener('change', () => { clearTimeout(timer); run(); });
    x.pl.addEventListener('input', () => {
      auto = !x.pl.value.trim() || x.pl.value === lastAuto;
      mark();
      show(auto ? '' : '· изменено вручную');
    });
    // кнопка «перевести заново» — когда польский текст правили вручную
    const again = document.createElement('a');
    again.href = '#'; again.textContent = '↻ перевести заново'; again.className = 'tr-again';
    again.addEventListener('click', (e) => { e.preventDefault(); auto = true; run(); });
    x.st.after(again);
  }
}

/* ---------- Товары ---------- */
async function adminProducts(main) {
  const { products } = await api('GET', '/api/products?all=1');
  main.innerHTML = `<div class="toolbar">
      <h2 style="margin:0">Товары</h2>
      <div class="left">
        <input class="input" id="pf" placeholder="Фильтр…" style="width:180px">
        ${can('products.create') ? '<button class="btn primary" id="newProd">+ Новый товар</button>' : ''}
      </div>
    </div>
    <div class="table-wrap"><table id="ptable">
      <tr><th>Товар</th><th>Категория</th><th class="num">Цена</th>${can('inventory.view') ? '<th class="num">Себест.</th>' : ''}${stockOn() ? '<th class="num">Остаток</th>' : ''}<th>Статус</th><th></th></tr>
      ${products.map((p) => `<tr data-name="${esc((p.name + ' ' + p.sku).toLowerCase())}">
        <td><div class="prod-cell"><div class="mini-thumb">${productImage(p)}</div><div><b>${esc(p.name)}</b><div class="muted" style="font-size:12px">${esc(p.sku)} · фото: ${p.images.length}</div></div></div></td>
        <td data-l="Категория">${esc(p.category_name)}</td>
        <td class="num" data-l="Цена">${zl(p.price)}/${p.piece_weight ? 'кг' : esc(p.unit)}${p.piece_weight ? `<div class="muted" style="font-size:12px">≈${fmtQty(p.piece_weight)} кг/шт</div>` : ''}</td>
        ${can('inventory.view') ? `<td class="num muted" data-l="Себест.">${zl(p.cost)}</td>` : ''}
        ${stockOn() ? `<td class="num" data-l="Остаток">${fmtQty(p.stock)} ${esc(p.unit)}</td>` : ''}
        <td class="st-cell">${!p.active ? '<span class="st off">Скрыт</span>' : !stockOn() ? '<span class="st ok">На сайте</span>' : p.stock <= 0 ? '<span class="st out">Нет</span>' : p.min_stock !== undefined && p.stock <= p.min_stock ? '<span class="st low">Мало</span>' : '<span class="st ok">В наличии</span>'}</td>
        <td class="num actions-cell">
          ${can('stock.manage') && stockOn() ? `<button class="btn sm ghost" data-stock="${p.id}">Склад</button>` : ''}
          <button class="btn sm" data-edit="${p.id}">Изменить</button>
        </td></tr>`).join('')}
    </table></div>`;
  $('#pf').addEventListener('input', (e) => {
    const q = e.target.value.toLowerCase();
    $$('#ptable tr[data-name]').forEach((tr) => tr.classList.toggle('hidden', !tr.dataset.name.includes(q)));
  });
  $('#newProd')?.addEventListener('click', () => editProduct(null));
  $$('[data-edit]', main).forEach((b) => b.addEventListener('click', () => editProduct(Number(b.dataset.edit))));
  $$('[data-stock]', main).forEach((b) => b.addEventListener('click', () => stockDialog(products.find((p) => p.id === Number(b.dataset.stock)))));
}
const refreshAdmin = () => { if (location.pathname.startsWith('/admin')) router(); };

async function editProduct(id) {
  const p = id ? (await api('GET', `/api/products/${id}`)).product : { name: '', sku: '', category: 'smoked', description: '', name_pl: '', description_pl: '', price: 0, cost: 0, unit: 'кг', min_stock: 0, active: true, featured: false, badge: '', images: [] };
  const priceLock = !can('products.price');
  const m = state.meta;
  openModal(`<h2>${id ? 'Редактирование товара' : 'Новый товар'}</h2>
    <form class="form" id="pform" data-name-auto="${esc(p.name_pl_auto || '')}" data-desc-auto="${esc(p.description_pl_auto || '')}">
      <div class="form-row" style="align-items:start">
        <label class="field">Название 🇷🇺<input class="input" name="name" required value="${esc(p.name)}"></label>
        <label class="field">Название 🇵🇱 (Nazwa)<input class="input" name="name_pl" placeholder="переведётся автоматически" value="${esc(p.name_pl || '')}"><span class="tr-row"><span class="muted tr-state" id="trName"></span></span></label>
      </div>
      <div class="form-row">
        <label class="field">Категория<select class="input" name="category">${Object.entries(m.categories).map(([k, v]) => `<option value="${k}" ${k === p.category ? 'selected' : ''}>${esc(v)}</option>`).join('')}</select></label>
        <label class="field">Артикул<input class="input" name="sku" value="${esc(p.sku)}"></label>
      </div>
      <label class="field">Описание 🇷🇺<textarea class="input" name="description">${esc(p.description)}</textarea></label>
      <label class="field">Описание 🇵🇱 (Opis)<textarea class="input" name="description_pl" placeholder="переведётся автоматически">${esc(p.description_pl || '')}</textarea><span class="tr-row"><span class="muted tr-state" id="trDesc"></span></span></label>
      <div class="form-row">
        <label class="field">Цена продажи, zł${priceLock ? ' 🔒' : ''}<input class="input" name="price" type="number" step="0.01" min="0" value="${p.price}" ${priceLock ? 'disabled' : ''}></label>
        ${'cost' in p || !id ? `<label class="field">Себестоимость, zł${priceLock ? ' 🔒' : ''}<input class="input" name="cost" type="number" step="0.01" min="0" value="${p.cost ?? 0}" ${priceLock ? 'disabled' : ''}></label>` : '<div></div>'}
      </div>
      <div class="form-row">
        <label class="field">Единица<select class="input" name="unit">${m.units.map((u) => `<option ${u === p.unit ? 'selected' : ''}>${u}</option>`).join('')}</select></label>
        ${stockOn() ? `<label class="field">Мин. остаток (сигнал «мало»)<input class="input" name="min_stock" type="number" step="0.1" min="0" value="${p.min_stock ?? 0}"></label>` : '<div></div>'}
      </div>
      <label class="field">Поштучно по цене за кг: примерный вес 1 шт., кг <span class="muted">(пусто — обычный товар; например 0,5 — цена указывается за 1 кг, заказ в штуках, единица «шт»)</span><input class="input" name="piece_weight" inputmode="decimal" placeholder="не продаётся поштучно" value="${p.piece_weight ?? ''}"></label>
      <div class="form-row">
        <label class="field">Метка на карточке<input class="input" name="badge" maxlength="16" placeholder="ХИТ, NEW, PREMIUM…" value="${esc(p.badge)}"></label>
        ${!id && can('stock.manage') && stockOn() ? '<label class="field">Начальный остаток<input class="input" name="initial_stock" type="number" step="0.1" min="0" value="0"></label>' : '<div></div>'}
      </div>
      <div style="display:flex;gap:18px;flex-wrap:wrap">
        <label class="check"><input type="checkbox" name="active" ${p.active ? 'checked' : ''}> Показывать на сайте</label>
        <label class="check"><input type="checkbox" name="featured" ${p.featured ? 'checked' : ''}> В блоке «Хиты продаж»</label>
      </div>
      ${id && can('photos.manage') ? `<div><div class="field" style="margin-bottom:8px">Фотографии (первая — главная)</div>
        <div class="photos-edit" id="photos"></div></div>` : ''}
      ${!id && can('photos.manage') ? '<p class="muted" style="margin:0">Фотографии можно добавить после сохранения товара.</p>' : ''}
      ${priceLock ? '<p class="muted" style="margin:0">🔒 Изменение цен доступно только администратору или сотруднику с правом «Изменение цен».</p>' : ''}
      <div style="display:flex;gap:10px;justify-content:space-between;flex-wrap:wrap">
        <div>${id && can('products.delete') ? '<button type="button" class="btn danger" id="delProd">Удалить</button>' : ''}</div>
        <div style="display:flex;gap:10px"><button type="button" class="btn ghost" data-close>Отмена</button><button class="btn primary" type="submit">Сохранить</button></div>
      </div>
    </form>`, (root) => {
    if (id && can('photos.manage')) renderPhotos(p);
    setupAutoTranslate($('#pform', root));
    $('#pform', root).addEventListener('submit', async (e) => {
      e.preventDefault();
      const f = e.target;
      const body = {
        name: f.name.value, sku: f.sku.value, category: f.category.value, description: f.description.value,
        name_pl: f.name_pl.value, description_pl: f.description_pl.value,
        name_pl_auto: !!f._plAuto?.name, description_pl_auto: !!f._plAuto?.text,
        unit: f.unit.value, min_stock: f.min_stock ? (f.min_stock.value || 0) : undefined, badge: f.badge.value, piece_weight: f.piece_weight.value,
        active: f.active.checked, featured: f.featured.checked,
      };
      if (!priceLock) { body.price = f.price.value || 0; if (f.cost) body.cost = f.cost.value || 0; }
      if (f.initial_stock) body.initial_stock = f.initial_stock.value || 0;
      try {
        const r = await api(id ? 'PUT' : 'POST', id ? `/api/products/${id}` : '/api/products', body);
        toast('Товар сохранён');
        if (!id && can('photos.manage')) { editProduct(r.product.id); } else closeModal();
        refreshAdmin();
      } catch (err) { toast(err.message, true); }
    });
    $('#delProd', root)?.addEventListener('click', async () => {
      if (!confirm(`Удалить «${p.name}»? Это действие необратимо. История движений склада сохранится.`)) return;
      try { await api('DELETE', `/api/products/${id}`); toast('Товар удалён'); closeModal(); refreshAdmin(); }
      catch (err) { toast(err.message, true); }
    });
  });
}

function renderPhotos(p) {
  const box = $('#photos');
  if (!box) return;
  box.innerHTML = p.images.map((im, i) => `<div class="photo-item ${i === 0 ? 'main' : ''}">
      <img src="${esc(im.url)}" alt="">
      <div class="ph-actions">${i === 0 ? '<button type="button" disabled>★</button>' : `<button type="button" data-main="${im.id}" title="Сделать главной">☆</button>`}<button type="button" class="del" data-delimg="${im.id}" title="Удалить">✕</button></div>
    </div>`).join('') + `<label class="photo-add">+<small>Добавить</small><input type="file" accept="image/jpeg,image/png,image/webp" multiple hidden id="photoInput"></label>`;
  const reload = async () => { p.images = (await api('GET', `/api/products/${p.id}`)).product.images; renderPhotos(p); refreshAdminQuiet(); };
  $('#photoInput').addEventListener('change', async (e) => {
    const files = [...e.target.files];
    for (const file of files) {
      try {
        const data = await resizeImage(file, 1600, 0.86);
        await api('POST', `/api/products/${p.id}/images`, { data });
      } catch (err) { toast(`${file.name}: ${err.message}`, true); }
    }
    toast(`Загружено фото: ${files.length}`);
    reload();
  });
  $$('[data-delimg]', box).forEach((b) => b.addEventListener('click', async () => {
    if (!confirm('Удалить фото?')) return;
    try { await api('DELETE', `/api/images/${b.dataset.delimg}`); reload(); } catch (err) { toast(err.message, true); }
  }));
  $$('[data-main]', box).forEach((b) => b.addEventListener('click', async () => {
    try { await api('PUT', `/api/images/${b.dataset.main}/main`, {}); reload(); } catch (err) { toast(err.message, true); }
  }));
}
let quietTimer;
function refreshAdminQuiet() { clearTimeout(quietTimer); quietTimer = setTimeout(() => { if (location.pathname.startsWith('/admin/products')) adminProducts($('#adminMain')); }, 300); }

// Сжимаем фото в браузере перед загрузкой
function resizeImage(file, maxSide, quality) {
  return new Promise((resolve, reject) => {
    if (!/^image\/(jpeg|png|webp)$/.test(file.type)) return reject(new Error('Только JPG, PNG или WEBP'));
    const img = new Image();
    const url = URL.createObjectURL(file);
    img.onload = () => {
      const k = Math.min(1, maxSide / Math.max(img.width, img.height));
      const c = document.createElement('canvas');
      c.width = Math.round(img.width * k); c.height = Math.round(img.height * k);
      c.getContext('2d').drawImage(img, 0, 0, c.width, c.height);
      URL.revokeObjectURL(url);
      resolve(c.toDataURL('image/jpeg', quality));
    };
    img.onerror = () => { URL.revokeObjectURL(url); reject(new Error('Не удалось прочитать изображение')); };
    img.src = url;
  });
}

function stockDialog(p) {
  const types = { in: 'Приход (поставка)', out: 'Расход', writeoff: 'Списание (брак, порча)', adjust: 'Инвентаризация (фактический остаток)' };
  openModal(`<h2>Склад: ${esc(p.name)}</h2>
    <p>Текущий остаток: <b class="price" style="font-size:20px">${fmtQty(p.stock)} ${esc(p.unit)}</b></p>
    <form class="form" id="sform">
      <div class="radio-cards">${Object.entries(types).map(([k, v], i) => `<label><input type="radio" name="type" value="${k}" ${i === 0 ? 'checked' : ''}> ${v}</label>`).join('')}</div>
      <div class="form-row">
        <label class="field" id="qtyLabel">Количество, ${esc(p.unit)}<input class="input" name="qty" type="number" step="0.001" min="0" required></label>
        ${can('products.price') ? `<label class="field" id="costField">Закупочная цена за ${esc(p.unit)}, zł (необязательно)<input class="input" name="unit_cost" type="number" step="0.01" min="0" placeholder="${p.cost ?? ''}"></label>` : '<div></div>'}
      </div>
      <label class="field">Комментарий / причина<input class="input" name="note" placeholder="Поставщик, номер накладной, причина списания…"></label>
      <div style="display:flex;gap:10px;justify-content:flex-end"><button type="button" class="btn ghost" data-close>Отмена</button><button class="btn primary">Провести</button></div>
    </form>`, (root) => {
    const f = $('#sform', root);
    f.addEventListener('change', () => {
      $('#qtyLabel', root).firstChild.textContent = f.type.value === 'adjust' ? `Фактический остаток, ${p.unit}` : `Количество, ${p.unit}`;
      $('#costField', root)?.classList.toggle('hidden', f.type.value !== 'in');
    });
    f.addEventListener('submit', async (e) => {
      e.preventDefault();
      try {
        await api('POST', `/api/stock/${p.id}`, Object.fromEntries(new FormData(f)));
        toast('Операция проведена'); closeModal(); refreshAdmin();
      } catch (err) { toast(err.message, true); }
    });
  });
}

/* ---------- Складской учёт ---------- */
async function adminInventory(main) {
  const today = new Date().toISOString().slice(0, 10);
  const monthAgo = new Date(Date.now() - 30 * 864e5).toISOString().slice(0, 10);
  main.innerHTML = `<div class="toolbar"><h2 style="margin:0">Складской учёт</h2>
    <div class="left">
      <label class="muted">с <input type="date" class="input" id="from" value="${monthAgo}" style="width:auto"></label>
      <label class="muted">по <input type="date" class="input" id="to" value="${today}" style="width:auto"></label>
      <a class="btn sm" id="csv">⇩ CSV / Excel</a>
    </div></div><div id="inv"></div>`;
  const load = async () => {
    const from = $('#from').value, to = $('#to').value;
    $('#csv').href = `/api/inventory.csv?from=${from}&to=${to}`;
    const rep = await api('GET', `/api/inventory?from=${from}&to=${to}`);
    const t = rep.totals;
    $('#inv').innerHTML = `<div class="stats">
        <div class="stat"><div class="v">${zl(t.cost_value)}</div><div class="l">Склад по себестоимости</div></div>
        <div class="stat"><div class="v">${zl(t.retail_value)}</div><div class="l">Склад по цене продажи</div></div>
        <div class="stat"><div class="v">${zl(t.margin_value)}</div><div class="l">Потенциальная наценка</div></div>
        <div class="stat"><div class="v">${t.low} / ${t.out}</div><div class="l">Мало / нет в наличии</div></div>
      </div>
      <div class="table-wrap"><table>
        <tr><th>Артикул</th><th>Товар</th><th class="num">Остаток</th><th class="num">Себест.</th><th class="num">Сумма</th><th class="num">Приход</th><th class="num">Продано</th><th class="num">Расход/спис.</th><th class="num">Корр.</th><th>Статус</th></tr>
        ${rep.rows.map((r) => `<tr>
          <td class="muted">${esc(r.sku)}</td><td><b>${esc(r.name)}</b><div class="muted" style="font-size:12px">${esc(r.category)}${r.active ? '' : ' · скрыт'}</div></td>
          <td class="num">${fmtQty(r.stock)} ${esc(r.unit)}</td><td class="num">${zl(r.cost)}</td><td class="num">${zl(r.cost_value)}</td>
          <td class="num ${r.period_in ? 'pos' : ''}">${r.period_in ? '+' + fmtQty(r.period_in) : '—'}</td>
          <td class="num">${r.period_sold ? fmtQty(r.period_sold) : '—'}</td>
          <td class="num ${r.period_out ? 'neg' : ''}">${r.period_out ? '−' + fmtQty(r.period_out) : '—'}</td>
          <td class="num">${r.period_adjust ? (r.period_adjust > 0 ? '+' : '') + fmtQty(r.period_adjust) : '—'}</td>
          <td><span class="st ${r.status}">${{ ok: 'В наличии', low: 'Мало', out: 'Нет' }[r.status]}</span></td></tr>`).join('')}
      </table></div>`;
  };
  $('#from').addEventListener('change', load);
  $('#to').addEventListener('change', load);
  await load();
}

async function adminMovements(main) {
  const { products } = await api('GET', '/api/products?all=1');
  main.innerHTML = `<div class="toolbar"><h2 style="margin:0">Движения товара</h2>
    <div class="left">
      <select class="input" id="mp" style="width:auto"><option value="">Все товары</option>${products.map((p) => `<option value="${p.id}">${esc(p.name)}</option>`).join('')}</select>
      <select class="input" id="mt" style="width:auto"><option value="">Все операции</option>${Object.entries(state.meta.movement_types).map(([k, v]) => `<option value="${k}">${v}</option>`).join('')}</select>
    </div></div><div id="mv"></div>`;
  const load = async () => {
    const qs = new URLSearchParams({ limit: 500 });
    if ($('#mp').value) qs.set('product_id', $('#mp').value);
    if ($('#mt').value) qs.set('type', $('#mt').value);
    const { movements } = await api('GET', '/api/stock/movements?' + qs);
    $('#mv').innerHTML = movements.length ? `<div class="table-wrap"><table>
      <tr><th>Дата</th><th>Товар</th><th>Операция</th><th class="num">Кол-во</th><th class="num">Остаток</th><th>Комментарий</th><th>Сотрудник</th></tr>
      ${movements.map((m) => `<tr><td class="muted">${fmtDate(m.created_at)}</td><td>${esc(m.product_name)}</td><td>${esc(m.type_name)}</td>
        <td class="num ${m.qty >= 0 ? 'pos' : 'neg'}">${m.qty > 0 ? '+' : ''}${fmtQty(m.qty)}</td><td class="num">${fmtQty(m.balance_after)}</td>
        <td>${esc(m.note)}</td><td class="muted">${esc(m.user_name || (m.type === 'sale' ? 'покупатель' : '—'))}</td></tr>`).join('')}
    </table></div>` : '<div class="panel empty">Движений нет</div>';
  };
  $('#mp').addEventListener('change', load);
  $('#mt').addEventListener('change', load);
  await load();
}

/* ---------- Заказы ---------- */
async function adminOrders(main) {
  main.innerHTML = `<div class="toolbar"><h2 style="margin:0">Заказы</h2>
    <div class="chips" id="ostat"><button class="chip active" data-s="">Все</button>${Object.entries(state.meta.order_statuses).map(([k, v]) => `<button class="chip" data-s="${k}">${v}</button>`).join('')}</div>
    <button class="btn cart" id="routeBtn" type="button">🗺 Маршрут развоза</button>
    <a class="btn" href="/courier">🚚 Экран курьера</a></div>
    ${state.me.role === 'admin' ? `<div class="panel test-orders"><b>Пробные заказы</b> <span class="muted">— 6 адресов в зоне доставки, чтобы посмотреть заказы, маршрут и экран курьера. Склад не списывается, в отчёты и Google Таблицу не попадают.</span>
      <div class="route-links" style="margin-top:10px"><button class="btn sm primary" id="testMake" type="button">+ Создать пробные заказы</button><button class="btn sm danger" id="testDel" type="button">Удалить пробные заказы</button></div></div>` : ''}
    <div id="route"></div>
    <div id="olist"></div>`;
  $('#routeBtn').addEventListener('click', () => showRoute($('#route')));
  $('#testMake')?.addEventListener('click', async (e) => {
    e.target.disabled = true; e.target.textContent = 'Создаём… (адреса ищутся на карте)';
    try { const r = await api('POST', '/api/test-orders', {}); toast(`Создано пробных заказов: ${r.created}`); $('#route').innerHTML = ''; load(); }
    catch (err) { toast(err.message, true); }
    e.target.disabled = false; e.target.textContent = '+ Создать пробные заказы';
  });
  $('#testDel')?.addEventListener('click', async () => {
    if (!confirm('Удалить все пробные заказы?')) return;
    try { const r = await api('DELETE', '/api/test-orders', {}); toast(`Удалено пробных заказов: ${r.deleted}`); $('#route').innerHTML = ''; load(); }
    catch (err) { toast(err.message, true); }
  });
  let current = '';
  const load = async () => {
    const { orders } = await api('GET', '/api/orders' + (current ? `?status=${current}` : ''));
    $('#olist').innerHTML = orders.length ? orders.map((o) => orderCard(o, true)).join('') : '<div class="panel empty">Заказов нет</div>';
    $$('[data-final]', main).forEach((f) => f.addEventListener('submit', async (e) => {
      e.preventDefault();
      const body = { total: f.total.value };
      if (f.delivery_fee) body.delivery_fee = f.delivery_fee.value;
      try { await api('PUT', `/api/orders/${f.dataset.final}/total`, body); toast('Сумма заказа сохранена'); load(); }
      catch (err) { toast(err.message, true); }
    }));
    $$('[data-status]', main).forEach((s) => s.addEventListener('change', async () => {
      if (s.value === 'cancelled' && !confirm('Отменить заказ? Товар будет возвращён на склад.')) { load(); return; }
      try { await api('PUT', `/api/orders/${s.dataset.status}/status`, { status: s.value }); toast('Статус обновлён'); load(); }
      catch (err) { toast(err.message, true); load(); }
    }));
  };
  $$('#ostat .chip').forEach((c) => c.addEventListener('click', () => {
    current = c.dataset.s; $$('#ostat .chip').forEach((x) => x.classList.toggle('active', x === c)); load();
  }));
  await load();
}

async function showRoute(box) {
  if (box.innerHTML) { box.innerHTML = ''; return; } // повторное нажатие — скрыть
  box.innerHTML = '<div class="panel muted">Строим маршрут…</div>';
  try {
    const r = await api('GET', '/api/orders/route');
    const row = (s) => `<li class="route-stop">
        <span class="route-n">${s.n ?? '?'}</span>
        <div class="route-main">
          <b>${esc(s.maps)}</b>
          <div class="muted">№${s.id} · ${esc(s.customer_name)} · <a href="tel:${esc(s.phone.replace(/[^+\d]/g, ''))}">${esc(s.phone)}</a> · ${esc(s.status_name)}${s.comment ? ` · «${esc(s.comment)}»` : ''}</div>
        </div>
        <div class="route-side">${s.leg_km != null ? `<span class="muted">+${String(s.leg_km).replace('.', ',')} км${s.leg_min != null ? ` · ${s.leg_min} мин` : ''}</span>` : ''}<b>${zl(s.grand_total)}</b>
          <a class="muted" target="_blank" rel="noopener" href="https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(s.maps)}">на карте</a></div>
      </li>`;
    box.innerHTML = `<div class="panel route">
      <h3 style="margin-top:0">🗺 Маршрут развоза <span class="muted" style="font-size:14px">· ${r.stops.length} адр. · ≈${String(r.total_km).replace('.', ',')} км ${r.mode === 'road' ? `по дорогам · ≈${r.total_min} мин в пути` : 'по прямой'}</span></h3>
      <p class="muted" style="margin-top:-6px">Все курьерские заказы «Новый», «Подтверждён», «Собирается». Старт — ${esc(r.start.name)}. ${r.mode === 'road' ? 'Порядок подобран по дорогам — самый короткий объезд всех адресов (время — без учёта пробок).' : '⚠ Сервис маршрутов сейчас недоступен — порядок примерный, по прямой. Попробуйте открыть маршрут ещё раз позже.'}</p>
      ${r.stops.length ? `<ol class="route-list">${r.stops.map(row).join('')}</ol>
      <div class="route-links">${routeLinks(r).map((l, _, a) => `<a class="btn primary" target="_blank" rel="noopener" href="${esc(l.url)}">Открыть в Google Maps${a.length > 1 ? ` (точки ${l.from}–${l.to})` : ''}</a>`).join('')}</div>
      ${routeLinks(r).length > 1 ? `<p class="muted" style="font-size:13px">Google Maps принимает до ${isPhone() ? 4 : 10} адресов в одной ссылке, поэтому маршрут разбит на части — открывайте их по очереди.</p>` : ''}`
      : '<p class="muted">Сейчас нет курьерских заказов для развоза.</p>'}
      ${r.unlocated.length ? `<h4>Адрес не найден на карте — проверьте и добавьте в маршрут вручную</h4><ol class="route-list">${r.unlocated.map(row).join('')}</ol>` : ''}
    </div>`;
  } catch (e) { box.innerHTML = ''; toast(e.message, true); }
}

/* ---------- Курьер: маршрут доставки и отметка оплаты ---------- */
async function viewCourier() {
  if (!state.me) return navigate('/login');
  if (!isCourier() && !can('orders.manage')) return navigate('/account');
  app.innerHTML = '<section class="section courier"><div class="panel muted">Загружаем маршрут…</div></section>';
  let r;
  try { r = await api('GET', '/api/courier/route'); } catch (e) { app.innerHTML = `<section class="section"><div class="panel">${esc(e.message)}</div></section>`; return; }
  const km = (v) => String(v).replace('.', ',');
  const items = (s) => s.items.map((i) => `${esc(i.name)} × ${km(i.qty)} ${esc(i.piece_weight ? 'шт' : i.unit)}`).join(', ');
  const card = (s) => `<li class="route-stop courier-stop ${s.paid_method ? 'paid' : ''}" data-id="${s.id}">
      <span class="route-n">${s.n ?? '?'}</span>
      <div class="route-main">
        <b>${esc(s.maps)}</b>
        <div class="muted">№${s.id} · ${esc(s.customer_name)} · ${esc(s.status_name)}${s.leg_km != null ? ` · +${km(s.leg_km)} км${s.leg_min != null ? `, ${s.leg_min} мин` : ''}` : ''}</div>
        <div class="courier-items">${items(s)}</div>
        ${s.comment ? `<div class="courier-comment">💬 ${esc(s.comment)}</div>` : ''}
        <div class="courier-pay">
          <span class="courier-sum">К оплате: <b>${zl(s.grand_total)}</b>${s.total_final == null ? ' <span class="muted">(предварительно)</span>' : ''}</span>
          ${s.paid_method
            ? `<span class="paid-note">✅ Оплачено ${s.paid_method === 'cash' ? 'наличными' : 'картой'} · ${fmtDate(s.paid_at)}</span><button class="btn sm ghost" data-pay="" type="button">Отменить</button>`
            : '<button class="btn sm cart" data-pay="cash" type="button">💵 Наличными</button><button class="btn sm cart" data-pay="card" type="button">💳 Картой</button>'}
        </div>
        <div class="courier-actions">
          <a class="btn sm" href="tel:${esc(s.phone.replace(/[^+\d]/g, ''))}">📞 ${esc(s.phone)}</a>
          <a class="btn sm" target="_blank" rel="noopener" href="https://www.google.com/maps/dir/?api=1&destination=${encodeURIComponent(s.maps)}&travelmode=driving">🧭 Навигация</a>
        </div>
      </div>
    </li>`;
  const c = r.collected;
  app.innerHTML = `<section class="section courier">
    <div class="toolbar"><h1 style="margin:0">🚚 Доставка</h1><button class="btn sm" id="cRefresh" type="button">↻ Обновить</button></div>
    <div class="stats">
      <div class="stat"><div class="v">${r.stops.length + r.unlocated.length}</div><div class="l">Адресов</div></div>
      <div class="stat"><div class="v">${km(r.total_km)} км</div><div class="l">${r.mode === 'road' ? `по дорогам${r.total_min ? ` · ≈${r.total_min} мин` : ''}` : 'по прямой'}</div></div>
      <div class="stat"><div class="v">${zl(c.cash)}</div><div class="l">Наличными сегодня</div></div>
      <div class="stat"><div class="v">${zl(c.card)}</div><div class="l">Картой сегодня</div></div>
    </div>
    ${r.stops.length ? `<div class="route-links" style="margin:16px 0">${routeLinks(r).map((l, _, a) => `<a class="btn primary" target="_blank" rel="noopener" href="${esc(l.url)}">🗺 ${a.length > 1 ? `Маршрут: адреса ${l.from}–${l.to}` : 'Весь маршрут в Google Maps'}</a>`).join('')}</div>
      ${routeLinks(r).length > 1 ? '<p class="muted" style="font-size:13px;margin-top:-6px">Приложение Google Maps на телефоне берёт до 4 адресов за раз: развезли первые — откройте следующую часть. Или нажимайте «Навигация» у каждого адреса.</p>' : ''}
      <ol class="route-list">${r.stops.map(card).join('')}</ol>` : '<div class="panel empty" style="margin-top:16px">Сейчас нет заказов для доставки</div>'}
    ${r.unlocated.length ? `<h3>Адрес не найден на карте — уточните у менеджера</h3><ol class="route-list">${r.unlocated.map(card).join('')}</ol>` : ''}
  </section>`;
  $('#cRefresh').addEventListener('click', viewCourier);
  $$('[data-pay]', app).forEach((b) => b.addEventListener('click', async () => {
    const id = b.closest('[data-id]').dataset.id;
    const method = b.dataset.pay;
    if (!method && !confirm('Снять отметку об оплате?')) return;
    try { await api('PUT', `/api/orders/${id}/payment`, { method: method || null }); toast(method ? 'Оплата отмечена' : 'Отметка снята'); viewCourier(); }
    catch (e) { toast(e.message, true); }
  }));
}

/* ---------- Сотрудники и права ---------- */
async function adminUsers(main) {
  const { users } = await api('GET', '/api/users');
  main.innerHTML = `<div class="toolbar"><h2 style="margin:0">Сотрудники и покупатели</h2><button class="btn primary" id="newUser">+ Добавить сотрудника</button></div>
    <div class="table-wrap"><table>
      <tr><th>Имя</th><th>E-mail</th><th>Роль</th><th>Права</th><th>2FA</th><th>Статус</th><th></th></tr>
      ${users.map((u) => `<tr>
        <td><b>${esc(u.name)}</b>${u.id === state.me.id ? ' <span class="muted">(вы)</span>' : ''}</td><td>${esc(u.email)}</td>
        <td><span class="role-pill role-${u.role}">${roleName(u.role)}</span></td>
        <td class="muted" style="font-size:12px">${u.role === 'admin' ? 'Все' : u.role === 'manager' ? u.permissions.length + ' из ' + Object.keys(state.meta.permissions).length : '—'}</td>
        <td>${u.twofa ? '<span class="st ok">Вкл.</span>' : u.twofa_required ? '<span class="st out">Не настроена</span>' : '<span class="muted">—</span>'}</td>
        <td>${u.active ? '<span class="st ok">Активен</span>' : '<span class="st out">Заблокирован</span>'}</td>
        <td class="num"><button class="btn sm" data-u="${u.id}">Настроить</button></td></tr>`).join('')}
    </table></div>`;
  $('#newUser').addEventListener('click', () => userDialog(null));
  $$('[data-u]', main).forEach((b) => b.addEventListener('click', () => userDialog(users.find((u) => u.id === Number(b.dataset.u)))));
}
function userDialog(u) {
  const m = state.meta;
  const isNew = !u;
  u = u || { name: '', email: '', role: 'manager', permissions: m.default_manager_perms, active: true };
  const self = !isNew && u.id === state.me.id;
  openModal(`<h2>${isNew ? 'Новый сотрудник' : esc(u.name)}</h2>
    <form class="form" id="uform">
      <div class="form-row">
        <label class="field">Имя<input class="input" name="name" value="${esc(u.name)}" required></label>
        <label class="field">E-mail<input class="input" name="email" type="email" value="${esc(u.email)}" ${isNew ? 'required' : 'disabled'}></label>
      </div>
      <div class="form-row">
        <label class="field">Роль<select class="input" name="role" ${self ? 'disabled' : ''}>
          ${['manager', 'courier', 'admin', 'customer'].map((r) => `<option value="${r}" ${r === u.role ? 'selected' : ''}>${roleName(r)}</option>`).join('')}</select></label>
        <label class="field">${isNew ? 'Пароль' : 'Новый пароль (сброс)'}<input class="input" name="password" type="password" minlength="8" autocomplete="new-password" ${isNew ? 'required' : ''}></label>
      </div>
      <div id="permBox">
        <div class="field" style="margin-bottom:8px">Права менеджера</div>
        <div class="perm-grid">${Object.entries(m.permissions).filter(([k]) => !m.admin_only.includes(k)).map(([k, v]) => `<label class="check"><input type="checkbox" name="perm" value="${k}" ${u.permissions.includes(k) ? 'checked' : ''}> ${esc(v)}</label>`).join('')}</div>
        <p class="muted" style="font-size:13px">Управление пользователями доступно только администратору.</p>
      </div>
      ${!isNew && !self ? `<label class="check"><input type="checkbox" name="active" ${u.active ? 'checked' : ''}> Учётная запись активна</label>` : ''}
      ${!isNew && !self && u.twofa ? `<div class="panel" style="padding:10px 12px">🔐 Двухфакторная проверка включена. Если сотрудник потерял телефон и резервные коды:
        <button type="button" class="btn sm danger" id="tfReset" style="margin-left:6px">Сбросить 2FA</button></div>` : ''}
      <div style="display:flex;gap:10px;justify-content:flex-end"><button type="button" class="btn ghost" data-close>Отмена</button><button class="btn primary">Сохранить</button></div>
    </form>`, (root) => {
    const f = $('#uform', root);
    const sync = () => $('#permBox', root).classList.toggle('hidden', f.role.value !== 'manager');
    f.role.addEventListener('change', sync); sync();
    $('#tfReset', root)?.addEventListener('click', async () => {
      if (!confirm(`Сбросить двухфакторную проверку для ${u.name}? Его сессии закроются, при следующем входе он настроит 2FA заново.`)) return;
      try { await api('POST', `/api/users/${u.id}/2fa/reset`, {}); toast('2FA сброшена'); closeModal(); refreshAdmin(); }
      catch (err) { toast(err.message, true); }
    });
    f.addEventListener('submit', async (e) => {
      e.preventDefault();
      const body = { name: f.name.value, role: f.role.value, permissions: $$('input[name=perm]:checked', f).map((c) => c.value) };
      if (f.password.value) body.password = f.password.value;
      if (isNew) body.email = f.email.value;
      if (f.active) body.active = f.active.checked;
      if (self) delete body.role;
      try {
        await api(isNew ? 'POST' : 'PUT', isNew ? '/api/users' : `/api/users/${u.id}`, body);
        toast('Сохранено'); closeModal(); refreshAdmin();
      } catch (err) { toast(err.message, true); }
    });
  });
}

async function adminLog(main) {
  const { log } = await api('GET', '/api/log');
  main.innerHTML = `<h2>Журнал действий</h2>
    <div class="table-wrap"><table><tr><th>Дата</th><th>Сотрудник</th><th>Действие</th><th>Детали</th></tr>
    ${log.map((l) => `<tr><td class="muted">${fmtDate(l.created_at)}</td><td>${esc(l.user_name)}</td><td>${esc(l.action)}</td><td>${esc(l.details)}</td></tr>`).join('')}
    </table></div>`;
}

/* ---------- Google Таблица ---------- */
// 10% от суммы чека — только администратор
async function adminPercent(main) {
  const today = new Date().toISOString().slice(0, 10);
  const monthStart = today.slice(0, 8) + '01';
  main.innerHTML = `<div class="toolbar"><h2 style="margin:0">10% с заказов</h2>
    <div class="left">
      <label class="muted">с <input type="date" class="input" id="pfrom" value="${monthStart}" style="width:auto"></label>
      <label class="muted">по <input type="date" class="input" id="pto" value="${today}" style="width:auto"></label>
      <a class="btn sm" id="pcsv">⇩ CSV / Excel</a>
    </div></div>
    <p class="muted" style="margin-top:0">Сумма чека — товары (по фактическому весу, если менеджер его вписал) плюс доставка. Отменённые заказы не учитываются.</p>
    <div id="prep"></div>`;
  const load = async () => {
    const from = $('#pfrom').value, to = $('#pto').value;
    $('#pcsv').href = `/api/reports/percent.csv?from=${from}&to=${to}`;
    try {
      const rep = await api('GET', `/api/reports/percent?from=${from}&to=${to}`);
      $('#prep').innerHTML = `<div class="stats">
          <div class="stat"><div class="v">${rep.totals.orders}</div><div class="l">Заказов</div></div>
          <div class="stat"><div class="v">${zl(rep.totals.check)}</div><div class="l">Сумма чеков</div></div>
          <div class="stat"><div class="v">${zl(rep.totals.percent)}</div><div class="l">10% от суммы</div></div>
        </div>
        <div class="table-wrap"><table>
          <tr><th>Заказ №</th><th>Дата</th><th>Статус</th><th class="num">Сумма чека</th><th class="num">10%</th></tr>
          ${rep.rows.map((r) => `<tr><td><b>${r.id}</b></td><td class="muted">${fmtDate(r.date)}</td><td>${esc(r.status)}</td>
            <td class="num">${zl(r.check)}</td><td class="num"><b>${zl(r.percent)}</b></td></tr>`).join('') || '<tr><td colspan="5" class="muted">Заказов за период нет</td></tr>'}
          ${rep.rows.length ? `<tr><td colspan="3"><b>Итого</b></td><td class="num"><b>${zl(rep.totals.check)}</b></td><td class="num"><b class="price">${zl(rep.totals.percent)}</b></td></tr>` : ''}
        </table></div>`;
    } catch (err) { $('#prep').innerHTML = `<div class="panel empty">${esc(err.message)}</div>`; }
  };
  $('#pfrom').addEventListener('change', load);
  $('#pto').addEventListener('change', load);
  await load();
}

async function adminSheets(main) {
  const st = await api('GET', '/api/sheets/status');
  const when = (iso) => (iso ? new Date(iso).toLocaleString('ru-RU') : '—');
  if (!st.configured) {
    main.innerHTML = `<h2>Google Таблица</h2><div class="panel glow">
      <h3>Связь не настроена</h3>
      <ol class="muted" style="line-height:1.8">
        <li>Откройте таблицу «SHUL.FISH — складской учёт» → <b>Расширения → Apps Script</b>.</li>
        <li>Вставьте код из файла <code>google-sheets/Code.gs</code> репозитория, впишите в <code>SECRET</code> длинный случайный секрет.</li>
        <li><b>Начать развёртывание → Новое развёртывание → Веб-приложение</b>: выполнять от имени «Я», доступ — «Все». Скопируйте URL.</li>
        <li>На сервере задайте переменные <code>SHEETS_WEBAPP_URL</code> (URL) и <code>SHEETS_SECRET</code> (тот же секрет) и перезапустите сайт.</li>
        <li>Вернитесь сюда и нажмите «Полная выгрузка».</li>
      </ol></div>`;
    return;
  }
  main.innerHTML = `<div class="toolbar"><h2 style="margin:0">Google Таблица</h2>
      <div class="left"><button class="btn primary" id="syncNow" ${st.initialized ? '' : 'disabled'}>⟳ Синхронизировать сейчас</button>
      <button class="btn ${st.initialized ? 'danger' : 'primary'}" id="syncFull">Полная выгрузка</button></div></div>
    ${!st.initialized ? `<div class="panel" style="border-color:var(--warn);margin-bottom:18px"><b>Первый шаг — полная выгрузка.</b>
      Она сотрёт примерные данные в таблице и запишет туда все товары, движения склада и заказы сайта. После этого синхронизация пойдёт автоматически.</div>` : ''}
    ${st.last_error ? `<div class="panel" style="border-color:var(--danger);margin-bottom:18px"><b style="color:var(--danger)">Последняя ошибка</b> (${when(st.last_error_at)}): ${esc(st.last_error)}</div>` : ''}
    <div class="stats">
      <div class="stat"><div class="v" style="font-size:20px">${st.initialized ? '✓ Подключено' : 'Ожидает выгрузки'}</div><div class="l">${esc(st.webapp_host || '')}</div></div>
      <div class="stat"><div class="v" style="font-size:20px">${when(st.last_sync_at)}</div><div class="l">Последняя синхронизация</div></div>
      <div class="stat"><div class="v">${st.pending.products + st.pending.movements + st.pending.orders}</div><div class="l">Ждут отправки</div></div>
      <div class="stat"><div class="v">${Math.round(st.interval_sec / 60) || 1} мин</div><div class="l">Авто-синхронизация</div></div>
    </div>
    ${st.warnings.length ? `<div class="panel" style="margin-bottom:18px"><h3>⚠ Требуют внимания в таблице</h3><ul>${st.warnings.map((w) => `<li>${esc(w)}</li>`).join('')}</ul></div>` : ''}
    <div class="panel"><h3>Как работает связь</h3><ul class="muted" style="line-height:1.8">
      <li><b>Сайт → таблица:</b> товары, каждое движение склада (продажи, приходы, списания) и заказы со статусами — через несколько секунд после изменения.</li>
      <li><b>Таблица → сайт:</b> правки цен, названий, описаний, «На сайте», новые товары (с новым артикулом) и новые строки на листе «Движения».</li>
      <li>Проведённая строка движения получает номер в колонке «ID сайта». Строка с ⚠ не проведена: исправьте её и очистите эту ячейку.</li>
      <li>Уже проведённые строки не редактируйте — ошибку исправляйте новой строкой «Корректировка».</li>
      <li>Если цену изменили одновременно и на сайте, и в таблице, побеждает таблица.</li>
    </ul></div>`;
  const run = async (full) => {
    if (full && !confirm('Полная выгрузка сотрёт данные на листах «Товары», «Движения», «Заказы» и запишет данные сайта заново. Продолжить?')) return;
    $$('#syncNow, #syncFull').forEach((b) => { b.disabled = true; });
    toast(full ? 'Выгружаю данные в таблицу…' : 'Синхронизирую…');
    try {
      const r = await api('POST', '/api/sheets/sync', { full });
      toast(r.warnings.length ? `Готово, предупреждений: ${r.warnings.length}` : 'Синхронизировано');
    } catch (err) { toast(err.message, true); }
    adminSheets(main);
  };
  $('#syncNow').addEventListener('click', () => run(false));
  $('#syncFull').addEventListener('click', () => run(true));
}

/* ---------------- Запуск ---------------- */
(async function init() {
  // Старые ссылки вида shulfish.pl/#/product/3 → shulfish.pl/product/3
  if (location.hash.startsWith('#/')) history.replaceState(null, '', location.hash.slice(1) + location.search);
  applyStaticI18n();
  $('#year').textContent = new Date().getFullYear();
  saveCart();
  try {
    const [meta, me] = await Promise.all([api('GET', '/api/meta'), api('GET', '/api/me')]);
    state.meta = meta; state.me = me.user;
  } catch (e) {
    app.innerHTML = `<div class="empty"><div class="big">${t('common.serverDown')}</div>${esc(e.message)}</div>`;
    return;
  }
  updateHeader();
  renderHoursBar();
  // «Настройки рекламы»: окно согласия Google, чтобы изменить или отозвать согласие
  if (document.querySelector('script[src*="adsbygoogle"]')) {
    $('#adPrefs').classList.remove('hidden');
    $('#adPrefs').addEventListener('click', (e) => {
      e.preventDefault();
      window.googlefc = window.googlefc || {};
      window.googlefc.callbackQueue = window.googlefc.callbackQueue || [];
      window.googlefc.callbackQueue.push({ CONSENT_DATA_READY: () => window.googlefc.showRevocationMessage() });
      // окно согласия не настроено в AdSense — открываем политику cookies
      setTimeout(() => { if (!document.querySelector('.fc-consent-root')) navigate('/cookies'); }, 1500);
    });
  }
  // Время идёт: раз в минуту обновляем полоску (и корзину, если приём только что открылся или закрылся)
  let wasOpen = ordersOpenNow();
  setInterval(() => { renderHoursBar(); const now = ordersOpenNow(); if (now !== wasOpen) { wasOpen = now; if (location.pathname === '/cart') router(); } }, 60e3);
  $('#accountLink').addEventListener('click', (e) => { if (!state.me) { e.preventDefault(); e.stopPropagation(); navigate('/login'); } });
  router();
  cookieNotice();
})();
