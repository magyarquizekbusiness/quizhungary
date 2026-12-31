-- Közösségi kvízek: a felhasználók kvízt készítenek, amit publikálás előtt AI
-- ellenőriz (supabase/functions/quiz-review). Elutasítás után fellebbezni lehet,
-- azt admin bírálja el.
--
-- Állapotok:  draft → reviewing → published
--                         └→ rejected → appealed → published / rejected
--
-- A kliens egyik táblába sem írhat közvetlenül: minden írás az alábbi
-- függvényeken vagy a quiz-review edge functionön át történik.

create or replace function public.is_admin()
returns boolean
language sql stable security definer
set search_path to 'public'
as $$ select exists (select 1 from public.profiles where id = auth.uid() and is_admin); $$;
revoke all on function public.is_admin() from public;
grant execute on function public.is_admin() to anon, authenticated;

-- ── Táblák ───────────────────────────────────────────────────────────────────
create table public.user_quizzes (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references public.profiles(id) on delete cascade,
  title text not null check (char_length(title) <= 80),
  description text not null default '' check (char_length(description) <= 500),
  cover text,                       -- képfájl útvonala (uid/uuid.jpg)
  questions jsonb not null default '[]',  -- [{q, img, o:[...], a}]
  question_count integer generated always as (jsonb_array_length(questions)) stored,
  status text not null default 'draft'
    check (status in ('draft', 'reviewing', 'rejected', 'appealed', 'published')),
  like_count integer not null default 0,
  comment_count integer not null default 0,
  play_count integer not null default 0,
  submitted_at timestamptz,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index user_quizzes_author on public.user_quizzes (author_id);
create index user_quizzes_new on public.user_quizzes (published_at desc) where status = 'published';
create index user_quizzes_top on public.user_quizzes (like_count desc, published_at desc) where status = 'published';
create index user_quizzes_appealed on public.user_quizzes (updated_at) where status = 'appealed';

create table public.quiz_reviews (
  id bigint generated always as identity primary key,
  quiz_id uuid not null references public.user_quizzes(id) on delete cascade,
  kind text not null check (kind in ('ai', 'admin', 'error')),  -- error: technikai hiba
  approved boolean not null,
  message text not null default '',
  issues jsonb not null default '[]',   -- [{question, problem}], question 0 = az egész kvíz
  appeal_text text check (char_length(appeal_text) <= 500),
  seen boolean not null default true,   -- az admin döntését látta-e már a készítő
  created_at timestamptz not null default now()
);
create index quiz_reviews_quiz on public.quiz_reviews (quiz_id, id desc);

create table public.quiz_likes (
  quiz_id uuid not null references public.user_quizzes(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (quiz_id, user_id)
);
create index quiz_likes_user on public.quiz_likes (user_id);

create table public.quiz_comments (
  id bigint generated always as identity primary key,
  quiz_id uuid not null references public.user_quizzes(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 500),
  created_at timestamptz not null default now()
);
create index quiz_comments_quiz on public.quiz_comments (quiz_id, id desc);
create index quiz_comments_user on public.quiz_comments (user_id, created_at desc);

create table public.quiz_plays (
  quiz_id uuid not null references public.user_quizzes(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  best_score integer not null,
  plays integer not null default 1,
  updated_at timestamptz not null default now(),
  primary key (quiz_id, user_id)
);
create index quiz_plays_user on public.quiz_plays (user_id);

-- Aktivitási pontok: kvízenként és tevékenységenként egyszer. Szándékosan nem a
-- scores táblába kerülnek: ott minden sor egy lejátszott meccsnek számít (pl. a
-- meghívós prémiumhoz). A quiz_id-n nincs idegen kulcs, hogy a kvíz törlésekor
-- a megszerzett pont megmaradjon.
create table public.quiz_rewards (
  user_id uuid not null references public.profiles(id) on delete cascade,
  quiz_id uuid not null,
  kind text not null check (kind in ('like', 'comment', 'play')),
  points integer not null,
  created_at timestamptz not null default now(),
  primary key (user_id, quiz_id, kind)
);

create table public.quiz_reports (
  id bigint generated always as identity primary key,
  reporter_id uuid not null references public.profiles(id) on delete cascade,
  quiz_id uuid not null references public.user_quizzes(id) on delete cascade,
  comment_id bigint references public.quiz_comments(id) on delete cascade,
  reason text not null default '' check (char_length(reason) <= 300),
  resolved boolean not null default false,
  created_at timestamptz not null default now(),
  unique nulls not distinct (reporter_id, quiz_id, comment_id)
);
create index quiz_reports_quiz on public.quiz_reports (quiz_id);
create index quiz_reports_comment on public.quiz_reports (comment_id);

-- AI-ellenőrzések naplója a napi keretekhez (a kvíz törlésével sem nullázható).
create table public.quiz_review_log (
  id bigint generated always as identity primary key,
  user_id uuid not null,
  created_at timestamptz not null default now()
);
create index quiz_review_log_time on public.quiz_review_log (created_at);

-- ── Olvasási jogok ───────────────────────────────────────────────────────────
alter table public.user_quizzes enable row level security;
alter table public.quiz_reviews enable row level security;
alter table public.quiz_likes enable row level security;
alter table public.quiz_comments enable row level security;
alter table public.quiz_plays enable row level security;
alter table public.quiz_rewards enable row level security;
alter table public.quiz_reports enable row level security;
alter table public.quiz_review_log enable row level security;

revoke all on public.user_quizzes, public.quiz_reviews, public.quiz_likes, public.quiz_comments,
  public.quiz_plays, public.quiz_rewards, public.quiz_reports, public.quiz_review_log
  from anon, authenticated;
grant select on public.user_quizzes, public.quiz_comments to anon, authenticated;
grant select on public.quiz_reviews, public.quiz_likes, public.quiz_plays, public.quiz_reports to authenticated;
-- A ranglistához elég a pont; az nem nyilvános, hogy ki melyik kvízt kedvelte.
grant select (user_id, points, created_at) on public.quiz_rewards to anon, authenticated;

create policy quizzes_read on public.user_quizzes for select to anon, authenticated
  using (status = 'published' or author_id = (select auth.uid()) or (select public.is_admin()));
create policy reviews_read on public.quiz_reviews for select to authenticated
  using ((select public.is_admin()) or exists (
    select 1 from public.user_quizzes q where q.id = quiz_id and q.author_id = (select auth.uid())));
create policy likes_read_own on public.quiz_likes for select to authenticated
  using (user_id = (select auth.uid()));
create policy comments_read on public.quiz_comments for select to anon, authenticated
  using ((select public.is_admin()) or exists (
    select 1 from public.user_quizzes q where q.id = quiz_id and q.status = 'published'));
create policy plays_read_own on public.quiz_plays for select to authenticated
  using (user_id = (select auth.uid()));
create policy rewards_read on public.quiz_rewards for select to anon, authenticated using (true);
create policy reports_read_admin on public.quiz_reports for select to authenticated
  using ((select public.is_admin()));

-- ── Számlálók ────────────────────────────────────────────────────────────────
create or replace function public.quiz_counter()
returns trigger
language plpgsql security definer
set search_path to 'public'
as $$
declare
  d integer := case when tg_op = 'INSERT' then 1 else -1 end;
  qid uuid := case when tg_op = 'INSERT' then new.quiz_id else old.quiz_id end;
begin
  update public.user_quizzes set
    like_count    = like_count    + case when tg_table_name = 'quiz_likes'    then d else 0 end,
    comment_count = comment_count + case when tg_table_name = 'quiz_comments' then d else 0 end,
    play_count    = play_count    + case when tg_table_name = 'quiz_plays'    then d else 0 end
  where id = qid;
  return null;
end $$;
revoke all on function public.quiz_counter() from public, anon, authenticated;
create trigger quiz_likes_count after insert or delete on public.quiz_likes for each row execute function public.quiz_counter();
create trigger quiz_comments_count after insert or delete on public.quiz_comments for each row execute function public.quiz_counter();
create trigger quiz_plays_count after insert or delete on public.quiz_plays for each row execute function public.quiz_counter();

-- ── Szűrő hosszabb szövegre (kommentek) ──────────────────────────────────────
-- A becenévszűrő szólistáját használja, de szavanként vizsgál (hogy két ártatlan
-- szó találkozása ne számítson), és kihagyja a name_only szavakat, amelyek egy
-- történelmi vagy biológiai kvíznél természetesen előfordulnak.
alter table public.name_filter add column name_only boolean not null default false;
update public.name_filter set name_only = true where word in (
  'hitler','holokauszt','holocaust','auschwitz','gestapo','nazi','nazik','neonazi',
  'szex','sex','penis','penisz','vagina','klitor','sperm','orgazm','orgia','porn','hentai',
  'terrorista','eroszak','pedofil','neger','barom','barmok','farkam','fing','mocsok','anyad',
  'bastard','cock','rape','suka','puta','ass','hure','anal','milf','vibrator','bunko');
insert into public.name_filter (word, kind)
select w, 'allow' from unnest(array['leszarad','beszarad','baszk','szopogat','szoptat','szopornyica','shitake','wankel']) w
on conflict do nothing;

create or replace function public.text_is_offensive(t text)
returns boolean
language plpgsql stable
set search_path to 'public'
as $function$
declare
  base text := lower(normalize(coalesce(t, ''), NFKC));
  plain text;
  form text;
  tok text;
  run text;
  toks text[] := '{}';
  ok_word text;
begin
  plain := translate(base,
    'áàâäãåéèêëíìîïóòôöõőúùûüűýçčñšśžźабвеиікмнопрстуху',
    'aaaaaaeeeeiiiioooooouuuuuyccnsszzabbeiikmhonpctyxy');
  foreach form in array array[base, plain, translate(
      regexp_replace(plain, '(^|[^[:alnum:]])[0-9]+(?![[:alnum:]])', '\1', 'g'), '0123456789', 'oizeasgtbg')] loop
    run := '';
    foreach tok in array regexp_split_to_array(form, '[^[:alpha:]]+') || ''::text loop
      if char_length(tok) = 1 then
        run := run || tok;
      else
        if run <> '' then toks := toks || run; run := ''; end if;
        if tok <> '' then toks := toks || tok; end if;
      end if;
    end loop;
  end loop;
  toks := (select array_agg(distinct v) from unnest(toks) x,
    lateral (values (regexp_replace(x, '(.)\1{2,}', '\1\1', 'g')), (regexp_replace(x, '(.)\1+', '\1', 'g'))) v(v));
  for ok_word in select f.word from public.name_filter f where f.kind = 'allow' loop
    toks := (select array_agg(replace(x, ok_word, ' ')) from unnest(toks) x);
  end loop;
  return exists (
    select 1 from public.name_filter f, unnest(toks) x
    where not f.name_only and (
      (f.kind = 'part' and strpos(x, f.word) > 0) or
      (f.kind = 'start' and starts_with(x, f.word)) or
      (f.kind = 'word' and x = f.word)));
end;
$function$;
revoke all on function public.text_is_offensive(text) from public, anon, authenticated;

-- ── Kvíz mentése (piszkozat) ─────────────────────────────────────────────────
-- Csak a várt mezőket tárolja. A hiányos piszkozat is menthető; a teljességet a
-- quiz-review ellenőrzi beküldéskor.
create or replace function public.save_quiz(p_id uuid, p_title text, p_description text, p_cover text, p_questions jsonb)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $function$
declare
  me uuid := auth.uid();
  img_re text;
  clean jsonb := '[]';
  item jsonb;
  opts jsonb;
  new_id uuid;
begin
  if me is null then return jsonb_build_object('error', 'unauthorized'); end if;
  img_re := '^' || me::text || '/[0-9a-f-]{36}\.jpg$';

  if char_length(btrim(coalesce(p_title, ''))) not between 1 and 80
     or char_length(coalesce(p_description, '')) > 500
     or (p_cover is not null and p_cover !~ img_re)
     or p_questions is null or jsonb_typeof(p_questions) <> 'array' or jsonb_array_length(p_questions) > 20 then
    return jsonb_build_object('error', 'invalid');
  end if;

  for item in select * from jsonb_array_elements(p_questions) loop
    if jsonb_typeof(item) <> 'object'
       or char_length(coalesce(item->>'q', '')) > 300
       or (item->>'img' is not null and item->>'img' !~ img_re)
       or jsonb_typeof(item->'o') is distinct from 'array' or jsonb_array_length(item->'o') > 4
       or coalesce(item->>'a', '') !~ '^[0-3]$' then
      return jsonb_build_object('error', 'invalid');
    end if;
    select coalesce(jsonb_agg(btrim(v) order by n), '[]') into opts
      from jsonb_array_elements_text(item->'o') with ordinality x(v, n);
    if exists (select 1 from jsonb_array_elements_text(opts) x(v) where char_length(v) > 120) then
      return jsonb_build_object('error', 'invalid');
    end if;
    clean := clean || jsonb_build_array(jsonb_build_object(
      'q', btrim(coalesce(item->>'q', '')), 'img', item->>'img', 'o', opts, 'a', (item->>'a')::int));
  end loop;

  if p_id is null then
    if (select count(*) from public.user_quizzes where author_id = me) >= 100 then
      return jsonb_build_object('error', 'too_many');
    end if;
    insert into public.user_quizzes (author_id, title, description, cover, questions)
      values (me, btrim(p_title), btrim(coalesce(p_description, '')), p_cover, clean)
      returning id into new_id;
  else
    update public.user_quizzes
      set title = btrim(p_title), description = btrim(coalesce(p_description, '')), cover = p_cover,
          questions = clean, status = 'draft', updated_at = now()
      where id = p_id and author_id = me and status in ('draft', 'rejected')
      returning id into new_id;
    if new_id is null then return jsonb_build_object('error', 'locked'); end if;
  end if;
  return jsonb_build_object('id', new_id);
end;
$function$;

-- ── Fellebbezés ──────────────────────────────────────────────────────────────
-- Az AI elutasítása (vagy technikai hiba) ellen lehet; az admin döntése végleges,
-- utána csak javítva küldhető be újra a kvíz.
create or replace function public.appeal_quiz(p_quiz uuid, p_text text)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $function$
declare
  me uuid := auth.uid();
  rev record;
begin
  if me is null then return jsonb_build_object('error', 'unauthorized'); end if;
  if char_length(coalesce(p_text, '')) > 500 then return jsonb_build_object('error', 'invalid'); end if;
  perform 1 from public.user_quizzes where id = p_quiz and author_id = me and status = 'rejected' for update;
  if not found then return jsonb_build_object('error', 'locked'); end if;
  select * into rev from public.quiz_reviews where quiz_id = p_quiz order by id desc limit 1;
  if rev.id is null or rev.kind = 'admin' then return jsonb_build_object('error', 'final'); end if;
  update public.quiz_reviews set appeal_text = btrim(coalesce(p_text, '')) where id = rev.id;
  update public.user_quizzes set status = 'appealed', updated_at = now() where id = p_quiz;
  return jsonb_build_object('ok', true);
end;
$function$;

-- ── Pontozás ─────────────────────────────────────────────────────────────────
create or replace function public.give_quiz_points(p_user uuid, p_quiz uuid, p_kind text)
returns integer
language plpgsql security definer
set search_path to 'public'
as $function$
declare
  pts integer := case p_kind when 'like' then 5 when 'comment' then 10 when 'play' then 20 end;
begin
  if exists (select 1 from public.user_quizzes where id = p_quiz and author_id = p_user) then
    return 0; -- a saját kvízért nem jár pont
  end if;
  insert into public.quiz_rewards (user_id, quiz_id, kind, points) values (p_user, p_quiz, p_kind, pts)
    on conflict do nothing;
  return case when found then pts else 0 end;
end;
$function$;
revoke all on function public.give_quiz_points(uuid, uuid, text) from public, anon, authenticated;

create or replace function public.toggle_quiz_like(p_quiz uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $function$
declare
  me uuid := auth.uid();
  is_liked boolean := false;
  pts integer := 0;
begin
  if me is null then return jsonb_build_object('error', 'unauthorized'); end if;
  if not exists (select 1 from public.user_quizzes where id = p_quiz and status = 'published') then
    return jsonb_build_object('error', 'not_found');
  end if;
  delete from public.quiz_likes where quiz_id = p_quiz and user_id = me;
  if not found then
    insert into public.quiz_likes (quiz_id, user_id) values (p_quiz, me) on conflict do nothing;
    is_liked := true;
    pts := public.give_quiz_points(me, p_quiz, 'like');
  end if;
  return jsonb_build_object('liked', is_liked, 'points', pts,
    'count', (select like_count from public.user_quizzes where id = p_quiz));
end;
$function$;

create or replace function public.record_quiz_play(p_quiz uuid, p_score integer)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $function$
declare
  me uuid := auth.uid();
  total integer;
begin
  if me is null then return jsonb_build_object('error', 'unauthorized'); end if;
  select question_count into total from public.user_quizzes where id = p_quiz and status = 'published';
  if total is null or p_score is null or p_score not between 0 and total then
    return jsonb_build_object('error', 'not_found');
  end if;
  insert into public.quiz_plays (quiz_id, user_id, best_score) values (p_quiz, me, p_score)
    on conflict (quiz_id, user_id) do update
    set best_score = greatest(quiz_plays.best_score, excluded.best_score),
        plays = quiz_plays.plays + 1, updated_at = now();
  update public.profiles set last_played_date = current_date where id = me;
  return jsonb_build_object('points', public.give_quiz_points(me, p_quiz, 'play'));
end;
$function$;

-- ── Kommentek ────────────────────────────────────────────────────────────────
create or replace function public.add_quiz_comment(p_quiz uuid, p_body text)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $function$
declare
  me uuid := auth.uid();
  txt text := btrim(coalesce(p_body, ''), E' \t\r\n');
  c record;
begin
  if me is null then return jsonb_build_object('error', 'unauthorized'); end if;
  if char_length(txt) not between 1 and 500 then return jsonb_build_object('error', 'invalid'); end if;
  if txt ~* '(https?:|www\.|[a-z0-9-]\.(hu|com|net|org|ru|xyz|io|info|online|shop|site)([^a-z]|$))' then
    return jsonb_build_object('error', 'link');
  end if;
  if public.text_is_offensive(txt) then return jsonb_build_object('error', 'offensive'); end if;
  if not exists (select 1 from public.user_quizzes where id = p_quiz and status = 'published') then
    return jsonb_build_object('error', 'not_found');
  end if;
  if (select count(*) from public.quiz_comments where user_id = me and created_at > now() - interval '1 minute') >= 4
     or (select count(*) from public.quiz_comments where user_id = me and created_at > now() - interval '1 day') >= 100 then
    return jsonb_build_object('error', 'rate');
  end if;
  insert into public.quiz_comments (quiz_id, user_id, body) values (p_quiz, me, txt) returning * into c;
  return jsonb_build_object('id', c.id, 'body', c.body, 'created_at', c.created_at,
    'points', public.give_quiz_points(me, p_quiz, 'comment'));
end;
$function$;

create or replace function public.delete_quiz_comment(p_id bigint)
returns boolean
language plpgsql security definer
set search_path to 'public'
as $function$
begin
  delete from public.quiz_comments
    where id = p_id and auth.uid() is not null and (user_id = auth.uid() or public.is_admin());
  return found;
end;
$function$;

-- ── Jelentés ─────────────────────────────────────────────────────────────────
create or replace function public.report_quiz(p_quiz uuid, p_comment bigint, p_reason text)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $function$
declare
  me uuid := auth.uid();
begin
  if me is null then return jsonb_build_object('error', 'unauthorized'); end if;
  if char_length(coalesce(p_reason, '')) > 300 then return jsonb_build_object('error', 'invalid'); end if;
  if not exists (select 1 from public.user_quizzes where id = p_quiz and status = 'published')
     or (p_comment is not null and not exists (
       select 1 from public.quiz_comments where id = p_comment and quiz_id = p_quiz)) then
    return jsonb_build_object('error', 'not_found');
  end if;
  if (select count(*) from public.quiz_reports where reporter_id = me and created_at > now() - interval '1 day') >= 20 then
    return jsonb_build_object('error', 'rate');
  end if;
  insert into public.quiz_reports (reporter_id, quiz_id, comment_id, reason)
    values (me, p_quiz, p_comment, btrim(coalesce(p_reason, ''))) on conflict do nothing;
  return jsonb_build_object('ok', true);
end;
$function$;

create or replace function public.resolve_quiz_report(p_id bigint)
returns boolean
language plpgsql security definer
set search_path to 'public'
as $function$
begin
  if not public.is_admin() then return false; end if;
  update public.quiz_reports set resolved = true where id = p_id;
  return found;
end;
$function$;

-- ── Értesítések ──────────────────────────────────────────────────────────────
create or replace function public.my_quiz_notices()
returns jsonb
language sql stable security definer
set search_path to 'public'
as $function$
  select jsonb_build_object(
    'decisions', (select count(*) from public.quiz_reviews r join public.user_quizzes q on q.id = r.quiz_id
                  where q.author_id = auth.uid() and not r.seen),
    'appeals', case when public.is_admin() then (select count(*) from public.user_quizzes where status = 'appealed') else 0 end,
    'reports', case when public.is_admin() then (select count(*) from public.quiz_reports where not resolved) else 0 end);
$function$;

create or replace function public.mark_quiz_reviews_seen()
returns void
language sql security definer
set search_path to 'public'
as $function$
  update public.quiz_reviews r set seen = true
    from public.user_quizzes q where q.id = r.quiz_id and q.author_id = auth.uid() and not r.seen;
$function$;

do $$ declare f text; begin
  foreach f in array array[
    'save_quiz(uuid,text,text,text,jsonb)', 'appeal_quiz(uuid,text)', 'toggle_quiz_like(uuid)',
    'record_quiz_play(uuid,integer)', 'add_quiz_comment(uuid,text)', 'delete_quiz_comment(bigint)',
    'report_quiz(uuid,bigint,text)', 'resolve_quiz_report(bigint)', 'my_quiz_notices()', 'mark_quiz_reviews_seen()'
  ] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- ── Ellenőrzés indítása (csak a quiz-review edge function hívja) ─────────────
-- Zárolja a kvízt, és betartatja a napi kereteket: felhasználónként 8, összesen 300.
create or replace function public.begin_quiz_review(p_quiz uuid, p_user uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $function$
declare
  q public.user_quizzes;
begin
  perform pg_advisory_xact_lock(hashtext('quiz_review'));
  if (select count(*) from public.quiz_review_log where user_id = p_user and created_at > now() - interval '1 day') >= 8 then
    return jsonb_build_object('error', 'user_limit');
  end if;
  if (select count(*) from public.quiz_review_log where created_at > now() - interval '1 day') >= 300 then
    return jsonb_build_object('error', 'global_limit');
  end if;
  update public.user_quizzes set status = 'reviewing', submitted_at = now(), updated_at = now()
    where id = p_quiz and author_id = p_user
      and (status in ('draft', 'rejected') or (status = 'reviewing' and submitted_at < now() - interval '5 minutes'))
    returning * into q;
  if q.id is null then return jsonb_build_object('error', 'locked'); end if;
  insert into public.quiz_review_log (user_id) values (p_user);
  return to_jsonb(q);
end;
$function$;

-- Döntés rögzítése. p_from: ebből az állapotból (és p_version updated_at-tel)
-- léphet tovább, így közben módosult kvízre nem kerülhet régi döntés.
create or replace function public.finish_quiz_review(
  p_quiz uuid, p_from text[], p_version timestamptz, p_kind text, p_approved boolean, p_message text, p_issues jsonb)
returns boolean
language plpgsql security definer
set search_path to 'public'
as $function$
begin
  update public.user_quizzes set
      status = case when p_approved then 'published' else 'rejected' end,
      published_at = case when p_approved then coalesce(published_at, now()) else published_at end,
      updated_at = now()
    where id = p_quiz and status = any (p_from) and updated_at = p_version;
  if not found then return false; end if;
  insert into public.quiz_reviews (quiz_id, kind, approved, message, issues, seen)
    values (p_quiz, p_kind, p_approved, left(coalesce(p_message, ''), 1000), coalesce(p_issues, '[]'), p_kind <> 'admin');
  return true;
end;
$function$;
revoke all on function public.begin_quiz_review(uuid, uuid) from public, anon, authenticated;
revoke all on function public.finish_quiz_review(uuid, text[], timestamptz, text, boolean, text, jsonb) from public, anon, authenticated;
grant execute on function public.begin_quiz_review(uuid, uuid) to service_role;
grant execute on function public.finish_quiz_review(uuid, text[], timestamptz, text, boolean, text, jsonb) to service_role;

-- ── Ranglista: meccspontok + aktivitási pontok ───────────────────────────────
create or replace view public.leaderboard with (security_invoker = true) as
  select p.id, p.username, p.avatar_color, p.is_premium,
    (coalesce(s.pts, 0) + coalesce(r.pts, 0))::bigint as total_points,
    coalesce(s.games, 0)::bigint as games_played,
    p.is_owner
  from public.profiles p
  left join (select user_id, sum(points) pts, count(*) games from public.scores group by user_id) s on s.user_id = p.id
  left join (select user_id, sum(points) pts from public.quiz_rewards group by user_id) r on r.user_id = p.id
  order by total_points desc;

create or replace view public.leaderboard_weekly with (security_invoker = true) as
  select p.id, p.username, p.avatar_color, p.is_premium,
    (coalesce(s.pts, 0) + coalesce(r.pts, 0))::bigint as total_points,
    coalesce(s.games, 0)::bigint as games_played,
    p.is_owner
  from public.profiles p
  left join (select user_id, sum(points) pts, count(*) games from public.scores
             where created_at >= date_trunc('week', now()) group by user_id) s on s.user_id = p.id
  left join (select user_id, sum(points) pts from public.quiz_rewards
             where created_at >= date_trunc('week', now()) group by user_id) r on r.user_id = p.id
  order by total_points desc;

-- ── Képtárolás ───────────────────────────────────────────────────────────────
-- quiz-uploads: zárt, csak a feltöltő és az admin látja. quiz-images: nyilvános,
-- ide csak a jóváhagyott kvíz képeit másolja a quiz-review. Feltöltött képet a
-- kliens nem írhat felül és nem törölhet, így ellenőrzés után nem cserélhető ki.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values
  ('quiz-uploads', 'quiz-uploads', false, 2097152, array['image/jpeg']),
  ('quiz-images', 'quiz-images', true, 2097152, array['image/jpeg'])
on conflict (id) do nothing;

create or replace function public.quiz_upload_allowed()
returns boolean
language sql stable security definer
set search_path to 'public'
as $$
  select count(*) < 100 from storage.objects
  where bucket_id = 'quiz-uploads' and name like auth.uid()::text || '/%' and created_at > now() - interval '1 day';
$$;
revoke all on function public.quiz_upload_allowed() from public, anon;
grant execute on function public.quiz_upload_allowed() to authenticated;

create policy quiz_uploads_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'quiz-uploads'
    and name ~ ('^' || (select auth.uid())::text || '/[0-9a-f-]{36}\.jpg$')
    and public.quiz_upload_allowed());
create policy quiz_uploads_read on storage.objects for select to authenticated
  using (bucket_id = 'quiz-uploads'
    and (name like (select auth.uid())::text || '/%' or (select public.is_admin())));
