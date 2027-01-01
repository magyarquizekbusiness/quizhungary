-- Kvíz közösségi média: követés (kölcsönös követés = barátság), kategóriák, mentés,
-- válasz és kedvelés kommentekre, harang-értesítések, rangsorolt hírfolyam.
-- A kliens itt sem ír közvetlenül táblába: minden módosítás függvényen át történik.

-- ── Profil ───────────────────────────────────────────────────────────────────
alter table public.profiles
  add column bio text not null default '' check (char_length(bio) <= 200),
  add column is_official boolean not null default false;  -- a QuizHungary saját profilja
grant select (bio, is_official) on public.profiles to anon, authenticated;

-- ── Kvízek: kategória, számlálók ─────────────────────────────────────────────
alter table public.user_quizzes
  add column category text check (category in (
    'foldrajz', 'tortenelem', 'tudomany', 'sport', 'film', 'zene', 'irodalom', 'gasztro',
    'termeszet', 'technika', 'gaming', 'vicces', 'iskola', 'egyeb')),
  add column save_count integer not null default 0,
  add column view_count integer not null default 0,
  add column push_pending boolean not null default false;  -- első publikálás után egyszer kiküldendő
create index user_quizzes_category on public.user_quizzes (category, published_at desc) where status = 'published';

-- ── Követés ──────────────────────────────────────────────────────────────────
create table public.follows (
  follower_id uuid not null references public.profiles(id) on delete cascade,
  followed_id uuid not null references public.profiles(id) on delete cascade,
  notify boolean not null default true,   -- szóljunk-e az új kvízeiről
  created_at timestamptz not null default now(),
  primary key (follower_id, followed_id),
  check (follower_id <> followed_id)
);
create index follows_followed on public.follows (followed_id, created_at desc);

-- A meglévő barátok kölcsönösen követik egymást; aki függő kérelmet küldött, az követő.
insert into public.follows (follower_id, followed_id, created_at)
  select requester_id, addressee_id, coalesce(created_at, now()) from public.friendships
  union all
  select addressee_id, requester_id, coalesce(created_at, now()) from public.friendships where status = 'accepted'
on conflict do nothing;
delete from public.friendships where status <> 'accepted';

-- A friendships tábla innentől a kölcsönös követések másolata: erre épül a chat,
-- a párbaj- és az ivós meghívó. A kliens már nem írhatja.
revoke insert, update, delete on public.friendships from anon, authenticated;
revoke insert (requester_id, addressee_id, status), update (status) on public.friendships from authenticated;
drop policy if exists friendships_insert on public.friendships;
drop policy if exists friendships_update on public.friendships;
drop policy if exists friendships_delete on public.friendships;

-- ── Mentés, megtekintés, komment-kedvelés ────────────────────────────────────
create table public.quiz_saves (
  quiz_id uuid not null references public.user_quizzes(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (quiz_id, user_id)
);
create index quiz_saves_user on public.quiz_saves (user_id, created_at desc);

-- Mit látott már a felhasználó a hírfolyamban (hogy ne mindig ugyanaz jöjjön elöl).
create table public.quiz_views (
  quiz_id uuid not null references public.user_quizzes(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  times integer not null default 1,
  seen_at timestamptz not null default now(),
  primary key (quiz_id, user_id)
);
create index quiz_views_user on public.quiz_views (user_id);

alter table public.quiz_comments
  add column parent_id bigint references public.quiz_comments(id) on delete cascade,  -- mindig a legfelső komment
  add column like_count integer not null default 0;
create index quiz_comments_parent on public.quiz_comments (parent_id, id) where parent_id is not null;

create table public.quiz_comment_likes (
  comment_id bigint not null references public.quiz_comments(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (comment_id, user_id)
);
create index quiz_comment_likes_user on public.quiz_comment_likes (user_id);

-- ── Értesítések ──────────────────────────────────────────────────────────────
create table public.notifications (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  actor_id uuid references public.profiles(id) on delete cascade,
  kind text not null check (kind in (
    'follow', 'friend', 'new_quiz', 'like', 'comment', 'reply', 'comment_like', 'decision', 'appeal')),
  quiz_id uuid references public.user_quizzes(id) on delete cascade,
  comment_id bigint references public.quiz_comments(id) on delete cascade,
  detail text,                            -- decision: published / rejected
  read boolean not null default false,
  created_at timestamptz not null default now(),
  -- Ugyanarról csak egy értesítés él, így ki-be kedveléssel nem lehet zaklatni.
  unique nulls not distinct (user_id, actor_id, kind, quiz_id, comment_id)
);
create index notifications_user on public.notifications (user_id, created_at desc);
create index notifications_unread on public.notifications (user_id) where not read;
create index notifications_actor on public.notifications (actor_id);
create index notifications_quiz on public.notifications (quiz_id);
create index notifications_comment on public.notifications (comment_id);

-- Aki nem nyúlt hozzá, annak nincs sora: a harang alapból szól, push és e-mail csak kérésre.
create table public.notification_settings (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  bell_quiz boolean not null default true,     -- követettek új kvízei
  bell_social boolean not null default true,   -- követés, kedvelés, komment
  push_quiz boolean not null default false,
  email_digest boolean not null default false,
  last_digest_at timestamptz
);

-- ── Olvasási jogok ───────────────────────────────────────────────────────────
alter table public.follows enable row level security;
alter table public.quiz_saves enable row level security;
alter table public.quiz_views enable row level security;
alter table public.quiz_comment_likes enable row level security;
alter table public.notifications enable row level security;
alter table public.notification_settings enable row level security;
revoke all on public.follows, public.quiz_saves, public.quiz_views, public.quiz_comment_likes,
  public.notifications, public.notification_settings from anon, authenticated;
grant select on public.follows, public.quiz_saves, public.quiz_comment_likes,
  public.notifications, public.notification_settings to authenticated;
grant select on public.quiz_comment_likes to anon; -- szabály nincs rá: vendégnek üres, de a get_quiz_comments lefut

create policy follows_read_own on public.follows for select to authenticated
  using ((select auth.uid()) in (follower_id, followed_id));
create policy saves_read_own on public.quiz_saves for select to authenticated using (user_id = (select auth.uid()));
create policy comment_likes_read_own on public.quiz_comment_likes for select to authenticated using (user_id = (select auth.uid()));
create policy notifications_read_own on public.notifications for select to authenticated using (user_id = (select auth.uid()));
create policy settings_read_own on public.notification_settings for select to authenticated using (user_id = (select auth.uid()));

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
    play_count    = play_count    + case when tg_table_name = 'quiz_plays'    then d else 0 end,
    save_count    = save_count    + case when tg_table_name = 'quiz_saves'    then d else 0 end,
    view_count    = view_count    + case when tg_table_name = 'quiz_views'    then d else 0 end
  where id = qid;
  return null;
end $$;
create trigger quiz_saves_count after insert or delete on public.quiz_saves for each row execute function public.quiz_counter();
create trigger quiz_views_count after insert or delete on public.quiz_views for each row execute function public.quiz_counter();

create or replace function public.comment_like_counter()
returns trigger
language plpgsql security definer
set search_path to 'public'
as $$
begin
  if tg_op = 'INSERT' then update public.quiz_comments set like_count = like_count + 1 where id = new.comment_id;
  else update public.quiz_comments set like_count = like_count - 1 where id = old.comment_id; end if;
  return null;
end $$;
create trigger comment_likes_count after insert or delete on public.quiz_comment_likes
  for each row execute function public.comment_like_counter();

-- ── Értesítés létrehozása (belső) ────────────────────────────────────────────
create or replace function public.notify_user(
  p_user uuid, p_actor uuid, p_kind text, p_quiz uuid default null, p_comment bigint default null, p_detail text default null)
returns void
language plpgsql security definer
set search_path to 'public'
as $$
begin
  if p_user is null or p_user = p_actor then return; end if;
  if p_kind not in ('decision', 'appeal', 'new_quiz')
     and exists (select 1 from public.notification_settings where user_id = p_user and not bell_social) then
    return;
  end if;
  insert into public.notifications (user_id, actor_id, kind, quiz_id, comment_id, detail)
    values (p_user, p_actor, p_kind, p_quiz, p_comment, p_detail)
    on conflict (user_id, actor_id, kind, quiz_id, comment_id) do update
    set read = false, created_at = now(), detail = excluded.detail
    where excluded.kind in ('decision', 'appeal'); -- ugyanarról a kvízről újabb döntés is születhet
end $$;

-- ── Követés és barátság ──────────────────────────────────────────────────────
create or replace function public.sync_friendship()
returns trigger
language plpgsql security definer
set search_path to 'public'
as $$
begin
  if tg_op = 'DELETE' then
    delete from public.friendships
      where (requester_id = old.follower_id and addressee_id = old.followed_id)
         or (requester_id = old.followed_id and addressee_id = old.follower_id);
    return null;
  end if;
  if exists (select 1 from public.follows where follower_id = new.followed_id and followed_id = new.follower_id) then
    insert into public.friendships (requester_id, addressee_id, status, email_sent)
      values (new.followed_id, new.follower_id, 'accepted', true) on conflict do nothing;
    perform public.notify_user(new.followed_id, new.follower_id, 'friend');
  else
    perform public.notify_user(new.followed_id, new.follower_id, 'follow');
  end if;
  return null;
end $$;
create trigger follows_sync after insert or delete on public.follows
  for each row execute function public.sync_friendship();

create or replace function public.set_follow(p_user uuid, p_follow boolean)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $$
declare
  me uuid := auth.uid();
begin
  if me is null then return jsonb_build_object('error', 'unauthorized'); end if;
  if p_user is null or p_follow is null or p_user = me
     or not exists (select 1 from public.profiles where id = p_user) then
    return jsonb_build_object('error', 'invalid');
  end if;
  -- Páronkénti zár: két egyszerre induló követésből is biztosan barátság lesz.
  perform pg_advisory_xact_lock(hashtextextended(least(me, p_user)::text || greatest(me, p_user)::text, 0));
  if p_follow then
    if (select count(*) from public.follows where follower_id = me and created_at > now() - interval '1 day') >= 200 then
      return jsonb_build_object('error', 'rate');
    end if;
    insert into public.follows (follower_id, followed_id) values (me, p_user) on conflict do nothing;
  else
    delete from public.follows where follower_id = me and followed_id = p_user;
  end if;
  return jsonb_build_object('following', p_follow,
    'friend', p_follow and exists (select 1 from public.follows where follower_id = p_user and followed_id = me),
    'followers', (select count(*) from public.follows where followed_id = p_user));
end $$;

create or replace function public.set_follow_notify(p_user uuid, p_notify boolean)
returns boolean
language sql security definer
set search_path to 'public'
as $$
  update public.follows set notify = coalesce(p_notify, true)
    where follower_id = auth.uid() and followed_id = p_user returning notify;
$$;

-- ── Profil ───────────────────────────────────────────────────────────────────
-- A linkek tiltása a kommenteknél és a bemutatkozásnál közös.
create or replace function public.text_has_link(t text)
returns boolean
language sql immutable
set search_path to 'public'
as $$ select coalesce(t, '') ~* '(https?:|www\.|[a-z0-9-]\.(hu|com|net|org|ru|xyz|io|info|online|shop|site)([^a-z]|$))'; $$;

create or replace function public.save_bio(p_bio text)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $$
declare
  txt text := btrim(coalesce(p_bio, ''), E' \t\r\n');
begin
  if auth.uid() is null then return jsonb_build_object('error', 'unauthorized'); end if;
  if char_length(txt) > 200 then return jsonb_build_object('error', 'invalid'); end if;
  if public.text_has_link(txt) then return jsonb_build_object('error', 'link'); end if;
  if public.text_is_offensive(txt) then return jsonb_build_object('error', 'offensive'); end if;
  update public.profiles set bio = txt where id = auth.uid();
  return jsonb_build_object('bio', txt);
end $$;

create or replace function public.get_creator(p_user uuid)
returns jsonb
language sql stable security definer
set search_path to 'public'
as $$
  select jsonb_build_object(
    'id', p.id, 'username', p.username, 'avatar_color', p.avatar_color, 'bio', p.bio,
    'is_owner', p.is_owner, 'is_official', p.is_official, 'is_premium', p.is_premium,
    'followers', (select count(*) from public.follows where followed_id = p.id),
    'following', (select count(*) from public.follows where follower_id = p.id),
    'quizzes', (select count(*) from public.user_quizzes where author_id = p.id and status = 'published'),
    'likes', (select coalesce(sum(like_count), 0) from public.user_quizzes where author_id = p.id and status = 'published'),
    'i_follow', f.follower_id is not null, 'notify', coalesce(f.notify, true),
    'follows_me', exists (select 1 from public.follows where follower_id = p.id and followed_id = auth.uid()))
  from public.profiles p
  left join public.follows f on f.follower_id = auth.uid() and f.followed_id = p.id
  where p.id = p_user;
$$;

create or replace function public.suggested_creators(p_limit integer default 6)
returns jsonb
language sql stable security definer
set search_path to 'public'
as $$
  select coalesce(jsonb_agg(to_jsonb(s) - 'rank' order by s.rank desc, s.username), '[]') from (
    select p.id, p.username, p.avatar_color, p.bio, p.is_owner, p.is_official, count(*) as quizzes,
      (select count(*) from public.follows f where f.followed_id = p.id) as followers,
      sum(3 * q.like_count + 4 * q.save_count + q.play_count) + 5 * count(*) as rank
    from public.user_quizzes q join public.profiles p on p.id = q.author_id
    where q.status = 'published' and p.id is distinct from auth.uid()
      and not exists (select 1 from public.follows f where f.follower_id = auth.uid() and f.followed_id = p.id)
    group by p.id order by rank desc, p.username limit greatest(1, least(coalesce(p_limit, 6), 20))) s;
$$;

-- ── Hírfolyam ────────────────────────────────────────────────────────────────
-- A szintes játék pontjaiból tudjuk, kit mi érdekel, még mielőtt bármit kedvelne.
create or replace function public.topic_category(t text)
returns text
language sql immutable
set search_path to 'public'
as $$
  select case split_part(t, ' – ', 1)
    when 'Földrajz' then 'foldrajz' when 'Történelem' then 'tortenelem' when 'Tudomány' then 'tudomany'
    when 'Sport' then 'sport' when 'Film és TV' then 'film' when 'Zene' then 'zene'
    when 'Irodalom' then 'irodalom' when 'Gasztronómia' then 'gasztro'
    when 'Természet és állatok' then 'termeszet' when 'Technika' then 'technika' end;
$$;

-- p_tab: neked | kovetett | felkapott | uj | mentett. Lapozás: a kliens elküldi a már
-- betöltött kvízeket (p_exclude), így változó pontszámoknál sincs ismétlés vagy kihagyás.
--
-- A „neked” pontszám részei:
--   frissesség, minőség (reakciók a megtekintésekhez képest, kevés adatnál óvatos becslés),
--   mostani népszerűség, a felhasználó témái, kedvelt és követett készítők, esély az új
--   kvízeknek, napi változatosság. Levonás: már látta és átgörgette, már játszotta, saját.
--   Végül ugyanattól a készítőtől / témából egymás után egyre hátrébb sorolja a továbbiakat.
create or replace function public.quiz_feed(
  p_tab text default 'neked', p_category text default null, p_author uuid default null,
  p_search text default null, p_exclude uuid[] default '{}', p_limit integer default 12)
returns jsonb
language sql stable security definer
set search_path to 'public'
as $$
  with me as (select auth.uid() as id),
  cand as (
    select q.*, coalesce(q.category, 'egyeb') as cat, p.username,
      extract(epoch from now() - q.published_at) / 86400.0 as age,
      f.follower_id is not null as followed, pl.best_score, v.times, v.seen_at,
      sv.created_at as saved_at, lk.user_id is not null as liked
    from public.user_quizzes q
    cross join me
    join public.profiles p on p.id = q.author_id
    left join public.follows f on f.follower_id = me.id and f.followed_id = q.author_id
    left join public.quiz_plays pl on pl.user_id = me.id and pl.quiz_id = q.id
    left join public.quiz_views v on v.user_id = me.id and v.quiz_id = q.id
    left join public.quiz_saves sv on sv.user_id = me.id and sv.quiz_id = q.id
    left join public.quiz_likes lk on lk.user_id = me.id and lk.quiz_id = q.id
    where q.status = 'published'
      and (p_category is null or coalesce(q.category, 'egyeb') = p_category)
      and (p_author is null or q.author_id = p_author)
      and (coalesce(btrim(p_search), '') = '' or strpos(lower(q.title), lower(btrim(p_search))) > 0
           or strpos(lower(p.username), lower(btrim(p_search))) > 0)
      and not (q.id = any (coalesce(p_exclude, '{}')))
      and (p_tab is distinct from 'kovetett' or (f.follower_id is not null))
      and (p_tab is distinct from 'mentett' or sv.user_id is not null)
  ),
  hot as (
    select quiz_id, sum(w * exp(-extract(epoch from now() - at) / 172800.0)) as heat from (
      select quiz_id, user_id, 3.0 as w, created_at as at from public.quiz_likes
      union all select quiz_id, user_id, 4.0, max(created_at) from public.quiz_comments group by quiz_id, user_id
      union all select quiz_id, user_id, 4.0, created_at from public.quiz_saves
      union all select quiz_id, user_id, 1.5, updated_at from public.quiz_plays) x
    where at > now() - interval '10 days'
      and user_id <> (select author_id from public.user_quizzes where id = x.quiz_id)
    group by quiz_id
  ),
  taste as (
    select q.author_id, coalesce(q.category, 'egyeb') as cat, t.w from (
      select quiz_id, 3.0 as w from public.quiz_likes where user_id = (select id from me)
      union all select quiz_id, 4.0 from public.quiz_saves where user_id = (select id from me)
      union all select quiz_id, 2.0 from public.quiz_plays where user_id = (select id from me)) t
    join public.user_quizzes q on q.id = t.quiz_id
    union all
    select null, public.topic_category(s.topic), 0.3 from (
      select topic from public.scores where user_id = (select id from me) order by created_at desc limit 200) s
    where public.topic_category(s.topic) is not null
  ),
  likes_cat as (select cat, sum(w) / sum(sum(w)) over () as share from taste group by cat),
  likes_author as (select author_id, least(sum(w) / 15.0, 1) as aff from taste where author_id is not null group by author_id),
  rated as (
    select c.*, coalesce(h.heat, 0) as heat, least(coalesce(lc.share, 0) * 3, 1) as interest,
      (3 * c.like_count + 4 * c.comment_count + 4 * c.save_count + 2 * c.play_count + 4)::numeric / (c.view_count + 20) as rate,
      (abs(hashtextextended(c.id::text || coalesce((select id from me)::text, '') || current_date::text, 0) % 1000) / 1000.0) as dice,
      coalesce(la.aff, 0) as aff
    from cand c
    left join hot h on h.quiz_id = c.id
    left join likes_cat lc on lc.cat = c.cat
    left join likes_author la on la.author_id = c.author_id
  ),
  scored as (
    select r.*, case p_tab
      when 'uj' then extract(epoch from published_at)
      when 'kovetett' then extract(epoch from published_at)
      when 'mentett' then extract(epoch from saved_at)
      when 'felkapott' then 2 * ln(1 + heat) + 0.3 * exp(-age / 10) + 0.2 * dice
      else 1.0 * exp(-age / 10) + 1.2 * rate / (rate + 0.4) + ln(1 + heat) / (1 + ln(1 + heat))
        + 1.0 * interest + 0.8 * aff + case when followed then 1.2 else 0 end
        + 0.5 * dice * greatest(0, 1 - view_count / 30.0) + 0.25 * dice
        - coalesce(0.5 * least(times, 4) * exp(-extract(epoch from now() - seen_at) / 604800.0), 0)
        - case when best_score is not null then 5 else 0 end
        - case when author_id = (select id from me) then 4 else 0 end
      end::double precision as score
    from rated r
  ),
  spread as (
    select s.*, score - case when coalesce(p_tab, 'neked') not in ('uj', 'kovetett', 'mentett') and p_author is null then
        case when p_tab = 'felkapott' then 0.05 else 0.35 end * least(row_number() over (partition by author_id order by score desc, id) - 1, 8)
        + 0.15 * least(row_number() over (partition by cat order by score desc, id) - 1, 8) else 0 end as final
    from scored s
  ),
  page as (select * from spread order by final desc, id limit greatest(1, least(coalesce(p_limit, 12), 30)))
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', g.id, 'title', g.title, 'description', g.description, 'cover', g.cover, 'category', g.cat,
    'question_count', g.question_count, 'like_count', g.like_count, 'comment_count', g.comment_count,
    'play_count', g.play_count, 'save_count', g.save_count, 'published_at', g.published_at,
    'liked', g.liked, 'saved', g.saved_at is not null, 'best_score', g.best_score, 'followed', g.followed,
    'reason', case when coalesce(p_tab, 'neked') <> 'neked' then null when g.followed then 'kovetett'
      when g.heat >= 12 then 'felkapott' when g.interest >= 0.5 then 'tema' end,
    'author', jsonb_build_object('id', p.id, 'username', p.username, 'avatar_color', p.avatar_color,
      'is_owner', p.is_owner, 'is_official', p.is_official)) order by g.final desc, g.id), '[]')
  from page g join public.profiles p on p.id = g.author_id;
$$;

create or replace function public.mark_quizzes_seen(p_ids uuid[])
returns void
language sql security definer
set search_path to 'public'
as $$
  insert into public.quiz_views (quiz_id, user_id)
    select q.id, auth.uid() from public.user_quizzes q
    where q.id = any (p_ids[1:50]) and q.status = 'published' and auth.uid() is not null and q.author_id <> auth.uid()
  on conflict (quiz_id, user_id) do update set times = quiz_views.times + 1, seen_at = now()
    where quiz_views.seen_at < now() - interval '30 minutes'; -- egy látogatás egy megtekintés
$$;

-- ── Kvíz mentése: kategória is ───────────────────────────────────────────────
drop function public.save_quiz(uuid, text, text, text, jsonb);
create function public.save_quiz(
  p_id uuid, p_title text, p_description text, p_cover text, p_questions jsonb, p_category text default null)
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
     or (p_category is not null and p_category not in (
       'foldrajz', 'tortenelem', 'tudomany', 'sport', 'film', 'zene', 'irodalom', 'gasztro',
       'termeszet', 'technika', 'gaming', 'vicces', 'iskola', 'egyeb'))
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
    insert into public.user_quizzes (author_id, title, description, cover, questions, category)
      values (me, btrim(p_title), btrim(coalesce(p_description, '')), p_cover, clean, p_category)
      returning id into new_id;
  else
    update public.user_quizzes
      set title = btrim(p_title), description = btrim(coalesce(p_description, '')), cover = p_cover,
          questions = clean, category = coalesce(p_category, category), status = 'draft', updated_at = now()
      where id = p_id and author_id = me and status in ('draft', 'rejected')
      returning id into new_id;
    if new_id is null then return jsonb_build_object('error', 'locked'); end if;
  end if;
  return jsonb_build_object('id', new_id);
end;
$function$;

-- ── Döntés: értesítés a készítőnek, első publikáláskor a követőknek ──────────
drop function public.finish_quiz_review(uuid, text[], timestamptz, text, boolean, text, jsonb);
create function public.finish_quiz_review(
  p_quiz uuid, p_from text[], p_version timestamptz, p_kind text, p_approved boolean, p_message text, p_issues jsonb,
  p_category text default null)
returns boolean
language plpgsql security definer
set search_path to 'public'
as $function$
declare
  q record;
  first_time boolean;
begin
  select published_at is null into first_time from public.user_quizzes where id = p_quiz for update;
  update public.user_quizzes set
      status = case when p_approved then 'published' else 'rejected' end,
      published_at = case when p_approved then coalesce(published_at, now()) else published_at end,
      category = coalesce(p_category, category),
      push_pending = p_approved and first_time,
      updated_at = now()
    where id = p_quiz and status = any (p_from) and updated_at = p_version
    returning id, author_id into q;
  if q.id is null then return false; end if;
  insert into public.quiz_reviews (quiz_id, kind, approved, message, issues, seen)
    values (p_quiz, p_kind, p_approved, left(coalesce(p_message, ''), 1000), coalesce(p_issues, '[]'), p_kind <> 'admin');
  perform public.notify_user(q.author_id, null, 'decision', q.id, null, case when p_approved then 'published' else 'rejected' end);
  if p_approved and first_time then
    insert into public.notifications (user_id, actor_id, kind, quiz_id)
      select f.follower_id, q.author_id, 'new_quiz', q.id
      from public.follows f left join public.notification_settings s on s.user_id = f.follower_id
      where f.followed_id = q.author_id and f.notify and coalesce(s.bell_quiz, true)
      on conflict do nothing;
  end if;
  return true;
end;
$function$;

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
  -- Az adminok harangja is szól.
  perform public.notify_user(id, null, 'appeal', p_quiz) from public.profiles where is_admin;
  return jsonb_build_object('ok', true);
end;
$function$;

-- ── Kedvelés, mentés ─────────────────────────────────────────────────────────
create or replace function public.toggle_quiz_like(p_quiz uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $function$
declare
  me uuid := auth.uid();
  owner uuid;
  is_liked boolean := false;
  pts integer := 0;
begin
  if me is null then return jsonb_build_object('error', 'unauthorized'); end if;
  select author_id into owner from public.user_quizzes where id = p_quiz and status = 'published';
  if owner is null then return jsonb_build_object('error', 'not_found'); end if;
  delete from public.quiz_likes where quiz_id = p_quiz and user_id = me;
  if not found then
    insert into public.quiz_likes (quiz_id, user_id) values (p_quiz, me) on conflict do nothing;
    is_liked := true;
    pts := public.give_quiz_points(me, p_quiz, 'like');
    perform public.notify_user(owner, me, 'like', p_quiz);
  end if;
  return jsonb_build_object('liked', is_liked, 'points', pts,
    'count', (select like_count from public.user_quizzes where id = p_quiz));
end;
$function$;

create or replace function public.toggle_quiz_save(p_quiz uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $function$
declare
  me uuid := auth.uid();
begin
  if me is null then return jsonb_build_object('error', 'unauthorized'); end if;
  delete from public.quiz_saves where quiz_id = p_quiz and user_id = me;
  if found then return jsonb_build_object('saved', false); end if;
  if not exists (select 1 from public.user_quizzes where id = p_quiz and status = 'published') then
    return jsonb_build_object('error', 'not_found');
  end if;
  insert into public.quiz_saves (quiz_id, user_id) values (p_quiz, me) on conflict do nothing;
  return jsonb_build_object('saved', true);
end;
$function$;

-- ── Kommentek: válasz és kedvelés ────────────────────────────────────────────
drop function public.add_quiz_comment(uuid, text);
create function public.add_quiz_comment(p_quiz uuid, p_body text, p_parent bigint default null)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $function$
declare
  me uuid := auth.uid();
  txt text := btrim(coalesce(p_body, ''), E' \t\r\n');
  owner uuid;
  target_user uuid;
  root bigint;
  c record;
begin
  if me is null then return jsonb_build_object('error', 'unauthorized'); end if;
  if char_length(txt) not between 1 and 500 then return jsonb_build_object('error', 'invalid'); end if;
  if public.text_has_link(txt) then return jsonb_build_object('error', 'link'); end if;
  if public.text_is_offensive(txt) then return jsonb_build_object('error', 'offensive'); end if;
  select author_id into owner from public.user_quizzes where id = p_quiz and status = 'published';
  if owner is null then return jsonb_build_object('error', 'not_found'); end if;
  if p_parent is not null then
    select user_id, coalesce(parent_id, id) into target_user, root
      from public.quiz_comments where id = p_parent and quiz_id = p_quiz;
    if root is null then return jsonb_build_object('error', 'not_found'); end if;
  end if;
  if (select count(*) from public.quiz_comments where user_id = me and created_at > now() - interval '1 minute') >= 4
     or (select count(*) from public.quiz_comments where user_id = me and created_at > now() - interval '1 day') >= 100 then
    return jsonb_build_object('error', 'rate');
  end if;
  insert into public.quiz_comments (quiz_id, user_id, body, parent_id)
    values (p_quiz, me, txt, root)
    returning * into c;
  if p_parent is not null then perform public.notify_user(target_user, me, 'reply', p_quiz, c.id); end if;
  if p_parent is null or target_user <> owner then
    perform public.notify_user(owner, me, 'comment', p_quiz, c.id);
  end if;
  return jsonb_build_object('id', c.id, 'body', c.body, 'created_at', c.created_at, 'parent_id', c.parent_id,
    'points', public.give_quiz_points(me, p_quiz, 'comment'));
end;
$function$;

create or replace function public.toggle_comment_like(p_comment bigint)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $function$
declare
  me uuid := auth.uid();
  c record;
  is_liked boolean := false;
begin
  if me is null then return jsonb_build_object('error', 'unauthorized'); end if;
  select m.id, m.user_id, m.quiz_id into c from public.quiz_comments m
    join public.user_quizzes q on q.id = m.quiz_id and q.status = 'published' where m.id = p_comment;
  if c.id is null then return jsonb_build_object('error', 'not_found'); end if;
  delete from public.quiz_comment_likes where comment_id = p_comment and user_id = me;
  if not found then
    insert into public.quiz_comment_likes (comment_id, user_id) values (p_comment, me) on conflict do nothing;
    is_liked := true;
    perform public.notify_user(c.user_id, me, 'comment_like', c.quiz_id, c.id);
  end if;
  return jsonb_build_object('liked', is_liked, 'count', (select like_count from public.quiz_comments where id = p_comment));
end;
$function$;

-- 20 legfelső komment (újabbak elöl) a válaszaikkal; a hívó jogaival fut (RLS).
create or replace function public.get_quiz_comments(p_quiz uuid, p_before bigint default null)
returns jsonb
language sql stable
set search_path to 'public'
as $$
  with roots as (
    select id from public.quiz_comments
    where quiz_id = p_quiz and parent_id is null and (p_before is null or id < p_before)
    order by id desc limit 20)
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', c.id, 'parent_id', c.parent_id, 'body', c.body, 'created_at', c.created_at, 'user_id', c.user_id,
    'like_count', c.like_count, 'liked', l.user_id is not null,
    'author', jsonb_build_object('id', p.id, 'username', p.username, 'avatar_color', p.avatar_color,
      'is_owner', p.is_owner, 'is_official', p.is_official)) order by c.id), '[]')
  from public.quiz_comments c
  join public.profiles p on p.id = c.user_id
  left join public.quiz_comment_likes l on l.comment_id = c.id and l.user_id = (select auth.uid())
  where c.id in (select id from roots) or c.parent_id in (select id from roots);
$$;

-- ── Harang ───────────────────────────────────────────────────────────────────
create or replace function public.unread_notifications()
returns integer
language sql stable
set search_path to 'public'
as $$ select count(*)::int from (
  select 1 from public.notifications where user_id = (select auth.uid()) and not read limit 100) x; $$;

-- A hívó jogaival fut, ezért a közben levett kvíz címe nem látszik; az ilyet kihagyjuk.
create or replace function public.my_notifications(p_before timestamptz default null)
returns jsonb
language sql stable
set search_path to 'public'
as $$
  select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc, x.id desc), '[]') from (
    select n.id, n.kind, n.detail, n.read, n.created_at, n.quiz_id, n.comment_id, q.title,
      left(c.body, 120) as body,
      case when p.id is not null then jsonb_build_object('id', p.id, 'username', p.username,
        'avatar_color', p.avatar_color, 'is_owner', p.is_owner, 'is_official', p.is_official) end as actor
    from public.notifications n
    left join public.profiles p on p.id = n.actor_id
    left join public.user_quizzes q on q.id = n.quiz_id
    left join public.quiz_comments c on c.id = n.comment_id
    where n.user_id = (select auth.uid()) and (p_before is null or n.created_at < p_before)
      and (n.quiz_id is null or q.id is not null)
    order by n.created_at desc, n.id desc limit 40) x;
$$;

create or replace function public.mark_notifications_read()
returns void
language sql security definer
set search_path to 'public'
as $$ update public.notifications set read = true where user_id = auth.uid() and not read; $$;

create or replace function public.save_notification_settings(
  p_bell_quiz boolean, p_bell_social boolean, p_push_quiz boolean, p_email_digest boolean)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $$
begin
  if auth.uid() is null then return jsonb_build_object('error', 'unauthorized'); end if;
  if p_bell_quiz is null or p_bell_social is null or p_push_quiz is null or p_email_digest is null then
    return jsonb_build_object('error', 'invalid');
  end if;
  insert into public.notification_settings (user_id, bell_quiz, bell_social, push_quiz, email_digest, last_digest_at)
    values (auth.uid(), p_bell_quiz, p_bell_social, p_push_quiz, p_email_digest, now())
  on conflict (user_id) do update set bell_quiz = excluded.bell_quiz, bell_social = excluded.bell_social,
    push_quiz = excluded.push_quiz, email_digest = excluded.email_digest,
    -- Bekapcsoláskor csak az ezután megjelenő kvízekről szóljon a levél.
    last_digest_at = case when excluded.email_digest and not notification_settings.email_digest
      then now() else notification_settings.last_digest_at end;
  return jsonb_build_object('ok', true);
end $$;

-- ── Push és e-mail (csak a szerver hívja) ────────────────────────────────────
-- Kvízenként egyszer ad vissza címzettlistát, így többszöri hívás sem küld duplán.
create or replace function public.claim_quiz_push(p_quiz uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $$
declare
  q record;
begin
  update public.user_quizzes set push_pending = false
    where id = p_quiz and push_pending and status = 'published' and published_at > now() - interval '1 hour'
    returning id, title, author_id into q;
  if q.id is null then return null; end if;
  return jsonb_build_object('title', q.title,
    'author', (select username from public.profiles where id = q.author_id),
    'users', (select coalesce(jsonb_agg(f.follower_id), '[]') from public.follows f
              join public.notification_settings s on s.user_id = f.follower_id and s.push_quiz
              where f.followed_id = q.author_id and f.notify));
end $$;

create or replace function public.digest_batch(p_limit integer default 90)
returns table (user_id uuid, email text, username text, unsubscribe_token uuid, quizzes jsonb)
language sql stable security definer
set search_path to 'public'
as $$
  select s.user_id, u.email::text, p.username, p.unsubscribe_token,
    jsonb_agg(jsonb_build_object('id', q.id, 'title', q.title, 'author', a.username) order by q.published_at desc)
  from public.notification_settings s
  join public.profiles p on p.id = s.user_id
  join auth.users u on u.id = s.user_id and u.email is not null and u.email_confirmed_at is not null
  join public.follows f on f.follower_id = s.user_id and f.notify
  join public.user_quizzes q on q.author_id = f.followed_id and q.status = 'published'
    and q.published_at > greatest(coalesce(s.last_digest_at, '-infinity'), now() - interval '3 days')
  join public.profiles a on a.id = q.author_id
  where s.email_digest
  group by s.user_id, u.email, p.username, p.unsubscribe_token, s.last_digest_at
  order by s.last_digest_at nulls first limit p_limit;
$$;

create or replace function public.mark_digest_sent(p_user uuid, p_at timestamptz)
returns void
language sql security definer
set search_path to 'public'
as $$ update public.notification_settings set last_digest_at = p_at where user_id = p_user; $$;

create or replace function public.stop_digest(p_token uuid)
returns boolean
language sql security definer
set search_path to 'public'
as $$
  with t as (update public.notification_settings s set email_digest = false
    from public.profiles p where p.id = s.user_id and p.unsubscribe_token = p_token returning 1)
  select exists (select 1 from public.profiles where unsubscribe_token = p_token) or exists (select 1 from t);
$$;

create or replace function public.cleanup_social()
returns void
language sql security definer
set search_path to 'public'
as $$ delete from public.notifications where created_at < now() - interval '90 days'; $$;

-- ── Jogosultságok ────────────────────────────────────────────────────────────
do $$ declare f text; begin
  foreach f in array array[ -- belső
    'quiz_counter()', 'comment_like_counter()', 'sync_friendship()',
    'notify_user(uuid,uuid,text,uuid,bigint,text)', 'topic_category(text)', 'text_has_link(text)',
    'finish_quiz_review(uuid,text[],timestamptz,text,boolean,text,jsonb,text)',
    'claim_quiz_push(uuid)', 'digest_batch(integer)', 'mark_digest_sent(uuid,timestamptz)',
    'stop_digest(uuid)', 'cleanup_social()'
  ] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
  foreach f in array array[ -- bejelentkezve
    'save_quiz(uuid,text,text,text,jsonb,text)', 'set_follow(uuid,boolean)', 'set_follow_notify(uuid,boolean)',
    'save_bio(text)', 'mark_quizzes_seen(uuid[])', 'toggle_quiz_save(uuid)', 'add_quiz_comment(uuid,text,bigint)',
    'toggle_comment_like(bigint)', 'unread_notifications()', 'my_notifications(timestamptz)',
    'mark_notifications_read()', 'save_notification_settings(boolean,boolean,boolean,boolean)'
  ] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
  foreach f in array array[ -- vendégnek is
    'quiz_feed(text,text,uuid,text,uuid[],integer)', 'get_creator(uuid)', 'suggested_creators(integer)',
    'get_quiz_comments(uuid,bigint)'
  ] loop
    execute format('revoke all on function public.%s from public', f);
    execute format('grant execute on function public.%s to anon, authenticated', f);
  end loop;
end $$;
