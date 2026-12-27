// Prémium előfizetés visszaigazoló e-mailje.
//
// Nem marketinglevél, hanem a szerződés visszaigazolása tartós adathordozón:
// ezért a lényeges feltételek (díj, megújulás, lemondás, az elállási jogról szóló
// nyilatkozat és annak időpontja) magában a levélben szerepelnek, nem csak linkként.

import { escapeHtml, plainLine, sendEmail } from './email.js';

// A szolgáltató adatai – ugyanez szerepel a public/feltetelek.html oldalon is.
const PROVIDER = { name: 'Burcsa Bálint', address: 'Pécs', phone: '+36 70 284 5815', email: 'info@quizhungary.com' };

const DATE_OPTS = { timeZone: 'Europe/Budapest', year: 'numeric', month: 'long', day: 'numeric' };

function formatDate(d) {
  return new Intl.DateTimeFormat('hu-HU', DATE_OPTS).format(d);
}
function formatDateTime(d) {
  return new Intl.DateTimeFormat('hu-HU', { ...DATE_OPTS, hour: '2-digit', minute: '2-digit' }).format(d);
}
// A Stripe a forintot is századokban adja meg (1 300 Ft = 130000).
function formatMoney(minor, currency) {
  return new Intl.NumberFormat('hu-HU', {
    style: 'currency', currency: String(currency || 'huf').toUpperCase(), maximumFractionDigits: 2, minimumFractionDigits: 0,
  }).format(minor / 100);
}

export function buildPremiumConfirmation({ username, session, paidAt, renewsAt, siteUrl }) {
  const name = plainLine(username) || 'Játékos';
  const paid = session.amount_total ?? 0;
  const monthly = session.amount_subtotal ?? paid;
  const consentRaw = session.metadata?.consent_immediate_start === 'true' ? new Date(session.metadata.consent_at) : null;
  const consentAt = consentRaw && !Number.isNaN(consentRaw.getTime()) ? consentRaw : null;

  const rows = [
    ['Szolgáltató', `${PROVIDER.name}, ${PROVIDER.address}`],
    ['Elérhetőség', `${PROVIDER.phone}, ${PROVIDER.email}`],
    ['Szolgáltatás', 'QuizHungary Prémium, havi előfizetés'],
    ['Díj', `${formatMoney(monthly, session.currency)} / hó`],
    ['Most fizetett összeg', formatMoney(paid, session.currency)],
    ['Fizetés időpontja', formatDateTime(paidAt)],
    ...(renewsAt ? [['Következő megújulás', formatDate(renewsAt)]] : []),
    ['Azonosító', session.subscription || session.id],
  ];

  const sections = [
    ['Megújulás és lemondás', 'Az előfizetés havonta automatikusan megújul, a díjat a Stripe vonja le a megadott bankkártyáról. Bármikor lemondhatod a profilodban, az „Előfizetés kezelése / Lemondás” gombbal. Lemondás után a prémium a már kifizetett időszak végéig megmarad, és további díjat nem vonunk le.'],
    ['Azonnali kezdés és elállási jog', `${consentAt
      ? `Az előfizetéskor (${formatDateTime(consentAt)}) kifejezetten kérted, hogy a szolgáltatást azonnal kezdjük meg, és tudomásul vetted, hogy ezzel elveszíted a 14 napos elállási jogodat.`
      : 'A prémium tartalomhoz a fizetés után azonnal hozzáférést kaptál.'} A már kifizetett díjat ezért nem térítjük vissza. Ez nem érinti a jogszabályban biztosított jogaidat: téves vagy többszöri terhelés esetén a téves összeget visszatérítjük.`],
  ];

  const termsUrl = `${siteUrl}/feltetelek`;
  const text = [
    `Szia ${name}!`, '',
    'Köszönjük, hogy előfizettél! A prémium már aktív a fiókodban. Ez a levél az előfizetésed visszaigazolása, érdemes megőrizned.', '',
    ...rows.map(([k, v]) => `${k}: ${v}`), '',
    ...sections.flatMap(([h, p]) => [h, p, '']),
    `A teljes feltételek: ${termsUrl}`,
    'Kérdésed van? Válaszolj erre a levélre, vagy írj az info@quizhungary.com címre.', '',
    'Jó kvízezést!', 'Bálint és Zsombor, QuizHungary',
  ].join('\n');

  const html = `<div style="font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Arial,sans-serif;max-width:520px;margin:0 auto;color:#1a1a1a;font-size:15px;line-height:1.6;">
  <p style="margin:0 0 14px;">Szia ${escapeHtml(name)}!</p>
  <p style="margin:0 0 14px;">Köszönjük, hogy előfizettél! A prémium már aktív a fiókodban. Ez a levél az előfizetésed visszaigazolása, érdemes megőrizned.</p>
  <table style="border-collapse:collapse;width:100%;margin:0 0 18px;font-size:14px;">
    ${rows.map(([k, v]) => `<tr><td style="padding:7px 12px 7px 0;border-bottom:1px solid #eee;color:#666;vertical-align:top;">${k}</td><td style="padding:7px 0;border-bottom:1px solid #eee;word-break:break-word;">${escapeHtml(v)}</td></tr>`).join('\n    ')}
  </table>
  ${sections.map(([h, p]) => `<p style="margin:0 0 14px;"><strong>${h}</strong><br>${escapeHtml(p)}</p>`).join('\n  ')}
  <p style="margin:0 0 14px;">A teljes feltételek: <a href="${termsUrl}" style="color:#e8192c;">quizhungary.com/feltetelek</a><br>Kérdésed van? Válaszolj erre a levélre, vagy írj az <a href="mailto:info@quizhungary.com" style="color:#e8192c;">info@quizhungary.com</a> címre.</p>
  <p style="margin:0;color:#555;">Jó kvízezést!<br>Bálint és Zsombor, QuizHungary</p>
</div>`;

  return { subject: 'Előfizetésed visszaigazolása – QuizHungary Prémium', text, html };
}

// Elküldi a visszaigazolást. Átmeneti hibánál (hálózat, 429, 5xx) hibát dob, hogy a
// Stripe később újraküldje az eseményt; az idempotencia-kulcs miatt a vevő ilyenkor
// sem kapja meg kétszer. Végleges hibánál (pl. rossz cím) csak naplózunk.
export async function sendPremiumConfirmation({ stripe, supabase, session, userId, paidAt }) {
  const to = session.customer_details?.email || session.customer_email;
  if (!to) { console.error('Prémium visszaigazolás: nincs e-mail cím', session.id); return; }

  const { data: profile } = await supabase.from('profiles').select('username').eq('id', userId).maybeSingle();

  // A megújulás dátuma hasznos, de nem feltétele a levélnek.
  let renewsAt = null;
  try {
    const sub = await stripe.subscriptions.retrieve(session.subscription);
    const end = sub.current_period_end || sub.items?.data?.[0]?.current_period_end;
    if (end) renewsAt = new Date(end * 1000);
  } catch (e) { console.error('Prémium visszaigazolás: előfizetés lekérése', e.message); }

  const mail = buildPremiumConfirmation({
    username: profile?.username, session, paidAt, renewsAt, siteUrl: process.env.SITE_URL,
  });
  const resp = await sendEmail({ to, ...mail, idempotencyKey: `premium-confirmation/${session.id}` });
  if (resp.ok) return;

  const detail = `${resp.status} ${(await resp.text()).slice(0, 300)}`;
  if (resp.status === 429 || resp.status >= 500) throw new Error(`Prémium visszaigazolás: ${detail}`);
  console.error('Prémium visszaigazolás nem ment ki', session.id, detail);
}
