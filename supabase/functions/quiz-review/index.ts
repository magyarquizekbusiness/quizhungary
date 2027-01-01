// Közösségi kvízek ellenőrzése és publikálása (Supabase Edge Function).
//
// Műveletek (POST, { action, quiz_id, ... }):
//   submit  – a készítő beküldi; az AI elfogadja vagy elutasítja
//   reopen  – a készítő visszavonja a publikus vagy fellebbezett kvízt szerkesztésre
//   delete  – a készítő vagy admin törli
//   decide  – admin döntése fellebbezésről, vagy publikus kvíz levétele
// A hivatalos QuizHungary-profil kvízeit bármelyik admin kezelheti; ezt naplózzuk.
//
// Titok: OPENAI_API_KEY (kötelező), OPENAI_MODEL (opcionális).
// A hívót a függvény maga hitelesíti az Authorization fejléc tokenjéből.

declare const EdgeRuntime: { waitUntil(p: Promise<unknown>): void };

import { createClient } from 'npm:@supabase/supabase-js@2';
import {
  buildRequest, CATEGORIES, formalIssues, imagePaths, isJpeg, parseResponse,
  type LoadedImage, type Quiz, type Verdict,
} from './logic.ts';

const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
  auth: { persistSession: false, autoRefreshToken: false },
});
const SITE = Deno.env.get('SITE_URL') || 'https://quizhungary.com';
const PRIVATE = 'quiz-uploads', PUBLIC = 'quiz-images';

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...CORS, 'Content-Type': 'application/json' } });

async function loadImages(quiz: Quiz): Promise<LoadedImage[]> {
  return await Promise.all(imagePaths(quiz).map(async ({ path, label }) => {
    const { data, error } = await db.storage.from(PRIVATE).download(path);
    if (error || !data) throw new Error('Kép nem tölthető le: ' + path);
    const bytes = new Uint8Array(await data.arrayBuffer());
    if (!isJpeg(bytes)) throw new Error('Nem JPEG: ' + path);
    return { path, label, bytes };
  }));
}

async function publishImages(images: LoadedImage[]) {
  await Promise.all(images.map(async (i) => {
    const { error } = await db.storage.from(PUBLIC).upload(i.path, i.bytes, { contentType: 'image/jpeg', upsert: true });
    if (error) throw new Error('Kép publikálása sikertelen: ' + error.message);
  }));
}
async function removeImages(bucket: string, quiz: Quiz) {
  const paths = imagePaths(quiz).map((i) => i.path);
  if (!paths.length) return;
  const { error } = await db.storage.from(bucket).remove(paths);
  if (error) throw new Error('Kép törlése sikertelen: ' + error.message);
}

async function askAI(quiz: Quiz, images: LoadedImage[]): Promise<Verdict> {
  const key = Deno.env.get('OPENAI_API_KEY');
  if (!key) throw new Error('OPENAI_API_KEY nincs beállítva');
  const body = JSON.stringify(buildRequest(quiz, images, Deno.env.get('OPENAI_MODEL') || 'gpt-6-luna'));
  for (let attempt = 0; ; attempt++) {
    const res = await fetch('https://api.openai.com/v1/responses', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${key}` },
      body,
      signal: AbortSignal.timeout(55_000),
    });
    if (res.ok) return parseResponse(await res.json(), quiz.questions.length);
    const detail = (await res.text()).slice(0, 500);
    if (attempt === 0 && (res.status === 429 || res.status >= 500)) {
      await new Promise((r) => setTimeout(r, 2000));
      continue;
    }
    throw new Error(`OpenAI ${res.status}: ${detail}`);
  }
}

async function finish(quiz: Quiz, from: string[], kind: string, v: Verdict): Promise<boolean> {
  const { data, error } = await db.rpc('finish_quiz_review', {
    p_quiz: quiz.id, p_from: from, p_version: quiz.updated_at, p_kind: kind,
    p_approved: v.approved, p_message: v.message, p_issues: v.issues,
    p_category: v.approved ? v.category ?? null : null,
  });
  if (error) throw new Error('finish_quiz_review: ' + error.message);
  if (data === true && v.approved) EdgeRuntime.waitUntil(announce(quiz.id));
  return data === true;
}

// Push a követőknek. A küldés a weboldal szerverén van (ott vannak a OneSignal kulcsok);
// hitelesítés nem kell, mert az adatbázis kvízenként egyszer ad ki címzettlistát.
async function announce(quizId: string) {
  try {
    const res = await fetch(`${SITE}/api/social`, {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ quiz_id: quizId }), signal: AbortSignal.timeout(20_000),
    });
    if (!res.ok) console.error('push', quizId, res.status, (await res.text()).slice(0, 300));
  } catch (e) { console.error('push', quizId, e); }
}

type Caller = { id: string; admin: boolean; official: string | null }; // official: csak adminnál kitöltve

async function getCaller(id: string): Promise<Caller> {
  const { data: me } = await db.from('profiles').select('is_admin').eq('id', id).maybeSingle();
  const admin = me?.is_admin === true;
  const { data: off } = admin ? await db.from('profiles').select('id').eq('is_official', true).maybeSingle() : { data: null };
  return { id, admin, official: off?.id ?? null };
}
const owned = (c: Caller) => c.official ? [c.id, c.official] : [c.id];

async function logOfficial(c: Caller, quiz: Quiz, action: string) {
  if (quiz.author_id !== c.official) return;
  const { error } = await db.from('official_log').insert({ admin_id: c.id, action, quiz_id: quiz.id, title: quiz.title });
  if (error) console.error('official_log', error.message);
}

async function submit(quizId: string, caller: Caller) {
  const { data: current } = await db.from('user_quizzes').select('*').eq('id', quizId).in('author_id', owned(caller)).maybeSingle();
  if (!current) return json({ error: 'not_found' }, 404);
  const formal = formalIssues(current as Quiz);
  if (formal.length) return json({ error: 'incomplete', issues: formal }, 422);

  const { data: started, error } = await db.rpc('begin_quiz_review', { p_quiz: quizId, p_user: caller.id });
  if (error) throw new Error('begin_quiz_review: ' + error.message);
  if (started.error) return json({ error: started.error }, 409);
  const quiz = started as Quiz; // innentől zárolt: pontosan ezt ellenőrizzük és publikáljuk
  await logOfficial(caller, quiz, 'submit');

  let kind = 'ai', verdict: Verdict;
  try {
    const images = await loadImages(quiz);
    verdict = await askAI(quiz, images);
    if (verdict.approved) await publishImages(images);
  } catch (e) {
    console.error('quiz-review hiba', quizId, e);
    kind = 'error';
    verdict = {
      approved: false, issues: [],
      message: 'Az automatikus ellenőrzés technikai hiba miatt nem sikerült. Próbáld újra később, vagy fellebbezz, és egy ember nézi át a kvízt.',
    };
  }
  if (!(await finish(quiz, ['reviewing'], kind, verdict))) return json({ error: 'locked' }, 409);
  const moved = verdict.approved && verdict.category && verdict.category !== quiz.category;
  return json({
    status: verdict.approved ? 'published' : 'rejected', kind, message: verdict.message, issues: verdict.issues,
    ...(moved ? { category: CATEGORIES[verdict.category!] } : {}),
  });
}

async function reopen(quizId: string, caller: Caller) {
  const { data: quiz, error } = await db.from('user_quizzes')
    .update({ status: 'draft', updated_at: new Date().toISOString() })
    .eq('id', quizId).in('author_id', owned(caller)).in('status', ['published', 'appealed']).select('*').maybeSingle();
  if (error) throw new Error(error.message);
  if (!quiz) return json({ error: 'locked' }, 409);
  await logOfficial(caller, quiz as Quiz, 'reopen');
  await removeImages(PUBLIC, quiz as Quiz);
  return json({ status: 'draft' });
}

async function remove(quizId: string, caller: Caller) {
  let q = db.from('user_quizzes').delete().eq('id', quizId).neq('status', 'reviewing');
  if (!caller.admin) q = q.eq('author_id', caller.id);
  const { data: quiz, error } = await q.select('*').maybeSingle();
  if (error) throw new Error(error.message);
  if (!quiz) return json({ error: 'locked' }, 409);
  await logOfficial(caller, quiz as Quiz, 'delete');
  await removeImages(PUBLIC, quiz as Quiz);
  await removeImages(PRIVATE, quiz as Quiz);
  return json({ status: 'deleted' });
}

async function decide(quizId: string, caller: Caller, body: any) {
  const approve = body.approve === true;
  const { data } = await db.from('user_quizzes').select('*').eq('id', quizId).maybeSingle();
  const quiz = data as Quiz | null;
  // A version a látott változatot azonosítja: közben módosult kvízről nem dönthet.
  if (!quiz || (approve ? quiz.status !== 'appealed' : !['appealed', 'published'].includes(quiz.status))) {
    return json({ error: 'locked' }, 409);
  }
  if (typeof body.version !== 'string' || Date.parse(body.version) !== Date.parse(quiz.updated_at)) {
    return json({ error: 'changed' }, 409);
  }
  if (approve) await publishImages(await loadImages(quiz));
  const note = String(body.note ?? '').trim().slice(0, 1000);
  const message = note || (approve ? 'Átnéztük a kvízedet, és elfogadtuk. Gratulálunk!' : 'Átnéztük a kvízedet, de sajnos nem publikálhatjuk.');
  const done = await finish(quiz, [quiz.status], 'admin', { approved: approve, message, issues: [] });
  // Nyilvános kép csak publikus kvízhez maradhat (sikertelen elfogadás / sikeres levétel után nem).
  if (approve !== done) await removeImages(PUBLIC, quiz);
  if (done) await logOfficial(caller, quiz, approve ? 'approve' : 'reject');
  return done ? json({ status: approve ? 'published' : 'rejected' }) : json({ error: 'changed' }, 409);
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ error: 'method' }, 405);
  try {
    const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer /, '');
    const { data: auth } = await db.auth.getUser(token);
    const user = auth?.user;
    if (!user) return json({ error: 'unauthorized' }, 401);

    const body = await req.json().catch(() => ({}));
    const id = String(body.quiz_id ?? '');
    if (!/^[0-9a-f-]{36}$/.test(id)) return json({ error: 'invalid' }, 400);

    const caller = await getCaller(user.id);
    if (body.action === 'submit') return await submit(id, caller);
    if (body.action === 'reopen') return await reopen(id, caller);
    if (body.action === 'delete') return await remove(id, caller);
    if (body.action === 'decide') return caller.admin ? await decide(id, caller, body) : json({ error: 'forbidden' }, 403);
    return json({ error: 'invalid' }, 400);
  } catch (e) {
    console.error('quiz-review', e);
    return json({ error: 'server' }, 500);
  }
});
