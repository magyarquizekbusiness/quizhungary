// A közösségi rész szerveroldala egyetlen végponton (a Vercel csomag függvényszáma véges):
//   GET  /k/<kvíz>      – megosztható link: a Facebook, Messenger stb. innen olvassa a kvíz
//                         címét és borítóképét, a látogató továbbkerül a kvízre
//   GET  (Vercel Cron)  – napi e-mail összefoglaló a követett készítők új kvízeiről
//   POST { quiz_id }    – push a követőknek; a quiz-review hívja publikáláskor
import { createClient } from '@supabase/supabase-js';
import { buildEmail, sendEmail, escapeHtml, plainLine } from '../lib/email.js';
import { checkCronAuth } from '../lib/auth.js';
import { sendPush } from '../lib/onesignal.js';

const supabase = createClient(process.env.SUPABASE_URL, process.env.SUPABASE_SERVICE_ROLE_KEY);
const SITE = 'https://quizhungary.com';
const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

export default async function handler(req, res) {
  try {
    if (req.method === 'POST') return await announce(req, res);
    if (req.method !== 'GET' && req.method !== 'HEAD') return res.status(405).json({ error: 'method' });
    if (req.query.id !== undefined) return await sharePage(req, res);
    if (!checkCronAuth(req, res)) return;
    return await digest(res);
  } catch (err) {
    console.error('social', err);
    return res.status(500).json({ error: 'server' });
  }
}

async function sharePage(req, res) {
  const id = String(req.query.id);
  let quiz = null;
  if (UUID.test(id)) {
    const { data, error } = await supabase.from('user_quizzes')
      .select('id, title, description, cover, question_count, author:profiles!user_quizzes_author_id_fkey(username)')
      .eq('id', id).eq('status', 'published').maybeSingle();
    if (error) throw new Error(error.message);
    quiz = data;
  }
  const target = quiz ? `/kozossegi-kviz?id=${quiz.id}` : '/kozossegi';
  if (!quiz) { res.setHeader('Location', target); return res.status(302).end(); }

  const title = escapeHtml(quiz.title);
  const desc = escapeHtml(`${quiz.question_count} kérdéses kvíz – készítette: ${quiz.author.username}. `
    + (quiz.description ? plainLine(quiz.description, 150) : 'Te hányat tudsz?'));
  const image = quiz.cover ? supabase.storage.from('quiz-images').getPublicUrl(quiz.cover).data.publicUrl : `${SITE}/og-image.png`;
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.setHeader('Cache-Control', 'public, s-maxage=300');
  return res.status(200).send(`<!DOCTYPE html>
<html lang="hu"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>${title} | QuizHungary</title>
<meta name="description" content="${desc}">
<meta property="og:type" content="website">
<meta property="og:url" content="${SITE}/k/${quiz.id}">
<meta property="og:title" content="${title}">
<meta property="og:description" content="${desc}">
<meta property="og:image" content="${escapeHtml(image)}">
<meta property="og:site_name" content="QuizHungary">
<meta property="og:locale" content="hu_HU">
<meta name="twitter:card" content="summary_large_image">
<script>location.replace(${JSON.stringify(target)})</script>
</head><body style="background:#0a0a0a;color:#fff;font-family:Arial,sans-serif;text-align:center;padding:3rem 1rem">
<h1>${title}</h1><p><a style="color:#e8192c" href="${target}">Játék indítása →</a></p></body></html>`);
}

async function announce(req, res) {
  const id = String(req.body?.quiz_id ?? '');
  if (!UUID.test(id)) return res.status(400).json({ error: 'invalid' });
  // Kvízenként egyszer ad vissza címzetteket; ismételt vagy illetéktelen hívás nem küld semmit.
  const { data, error } = await supabase.rpc('claim_quiz_push', { p_quiz: id });
  if (error) throw new Error(error.message);
  const users = data?.users ?? [];
  let failed = 0;
  for (let i = 0; i < users.length; i += 2000) {
    const resp = await sendPush({
      target_channel: 'push',
      include_aliases: { external_id: users.slice(i, i + 2000) },
      headings: { en: `🧩 ${plainLine(data.author)} új kvízt készített`, hu: `🧩 ${plainLine(data.author)} új kvízt készített` },
      contents: { en: plainLine(data.title, 80), hu: plainLine(data.title, 80) },
      url: `${SITE}/kozossegi-kviz?id=${id}`
    });
    if (!resp.ok) { failed++; console.error('OneSignal', resp.status, (await resp.text()).slice(0, 300)); }
  }
  return res.status(failed ? 502 : 200).json({ ok: !failed });
}

async function digest(res) {
  const startedAt = new Date().toISOString();
  const { error: cleanupError } = await supabase.rpc('cleanup_social');
  if (cleanupError) console.error('cleanup_social', cleanupError.message);
  const { data: rows, error } = await supabase.rpc('digest_batch');
  if (error) throw new Error(error.message);

  let sent = 0, failed = 0;
  for (const r of rows) {
    const unsubUrl = `${SITE}/api/unsubscribe?lista=kozosseg&token=${r.unsubscribe_token}`;
    const list = r.quizzes.slice(0, 8);
    const more = r.quizzes.length - list.length;
    const { html, text } = buildEmail({
      greeting: `Szia ${escapeHtml(r.username)}!`,
      paragraphs: [
        r.quizzes.length === 1 ? 'Új kvíz jelent meg valakitől, akit követsz:' : 'Új kvízek jelentek meg azoktól, akiket követsz:',
        ...list.map(q => `<a href="${SITE}/kozossegi-kviz?id=${q.id}"><strong>${escapeHtml(q.title)}</strong></a> – ${escapeHtml(q.author)}`),
        ...(more > 0 ? [`…és még ${more} kvíz.`] : [])
      ],
      ctaLabel: 'Megnézem a követettek kvízeit',
      ctaUrl: `${SITE}/kozossegi#kovetett`,
      signoff: 'Üdv,<br>a QuizHungary csapata',
      footerNote: 'Ezt a levelet azért kapod, mert bekapcsoltad a követett készítők napi összefoglalóját.',
      unsubUrl,
      unsubLabel: 'Leiratkozás'
    });
    try {
      const resp = await sendEmail({
        to: r.email, html, text, unsubUrl,
        subject: list.length === 1 ? `${plainLine(list[0].author)} új kvízt készített` : `${r.quizzes.length} új kvíz a követettjeidtől`,
        idempotencyKey: `digest-${r.user_id}-${startedAt.slice(0, 10)}`
      });
      if (!resp.ok) throw new Error(`Resend ${resp.status}: ${(await resp.text()).slice(0, 200)}`);
      const { error: markError } = await supabase.rpc('mark_digest_sent', { p_user: r.user_id, p_at: startedAt });
      if (markError) throw new Error(markError.message);
      sent++;
    } catch (e) { failed++; console.error('digest', r.user_id, e.message); }
  }
  return res.status(200).json({ sent, failed });
}
