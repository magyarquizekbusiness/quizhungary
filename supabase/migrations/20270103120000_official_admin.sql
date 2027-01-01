-- Az adminok a saját fiókjukból kezelik a hivatalos QuizHungary-profilt: nincs közös
-- jelszó, és a naplóból látszik, ki mit csinált.
create unique index profiles_one_official on public.profiles (is_official) where is_official;

create table public.official_log (
  id bigint generated always as identity primary key,
  admin_id uuid references public.profiles(id) on delete set null,
  action text not null check (action in ('submit', 'reopen', 'delete', 'approve', 'reject', 'bio')),
  quiz_id uuid,                 -- szándékosan nincs idegen kulcs: a törlés is naplózott
  title text not null default '',
  created_at timestamptz not null default now()
);
create index official_log_admin on public.official_log (admin_id);
alter table public.official_log enable row level security;
revoke all on public.official_log from anon, authenticated;
grant select on public.official_log to authenticated;
create policy official_log_admin_read on public.official_log for select to authenticated using ((select public.is_admin()));

-- Kezelheti-e a hívó ennek a készítőnek a kvízeit: a sajátját igen, a hivatalosat csak admin.
create or replace function public.can_manage_author(p_author uuid)
returns boolean
language sql stable security definer
set search_path to 'public'
as $$ select coalesce(p_author = auth.uid(), false) or (public.is_admin()
  and exists (select 1 from public.profiles where id = p_author and is_official)); $$;

drop function public.save_quiz(uuid, text, text, text, jsonb, text);
create function public.save_quiz(
  p_id uuid, p_title text, p_description text, p_cover text, p_questions jsonb, p_category text default null,
  p_official boolean default false)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $function$
declare
  me uuid := auth.uid();
  owner uuid := auth.uid();
  img_re text;
  clean jsonb := '[]';
  item jsonb;
  opts jsonb;
  new_id uuid;
begin
  if me is null then return jsonb_build_object('error', 'unauthorized'); end if;
  if p_id is not null then
    select author_id into owner from public.user_quizzes where id = p_id;
    if not public.can_manage_author(owner) then return jsonb_build_object('error', 'locked'); end if;
  elsif p_official then
    if not public.is_admin() then return jsonb_build_object('error', 'forbidden'); end if;
    select id into owner from public.profiles where is_official;
  end if;
  -- Saját kvízhez csak saját kép; a hivatalosat több admin is szerkesztheti, ott bármelyikük képe maradhat.
  img_re := '^' || case when owner = me then me::text else '[0-9a-f-]{36}' end || '/[0-9a-f-]{36}\.jpg$';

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
    if owner = me and (select count(*) from public.user_quizzes where author_id = me) >= 100 then
      return jsonb_build_object('error', 'too_many');
    end if;
    insert into public.user_quizzes (author_id, title, description, cover, questions, category)
      values (owner, btrim(p_title), btrim(coalesce(p_description, '')), p_cover, clean, p_category)
      returning id into new_id;
  else
    update public.user_quizzes
      set title = btrim(p_title), description = btrim(coalesce(p_description, '')), cover = p_cover,
          questions = clean, category = coalesce(p_category, category), status = 'draft', updated_at = now()
      where id = p_id and author_id = owner and status in ('draft', 'rejected')
      returning id into new_id;
    if new_id is null then return jsonb_build_object('error', 'locked'); end if;
  end if;
  return jsonb_build_object('id', new_id);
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
  perform 1 from public.user_quizzes where id = p_quiz and public.can_manage_author(author_id) and status = 'rejected' for update;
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

create or replace function public.begin_quiz_review(p_quiz uuid, p_user uuid)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $function$
declare
  q public.user_quizzes;
  -- Hivatalos kvíznél a hívó egy admin; rá a napi 8-as egyéni keret nem vonatkozik.
  official boolean := exists (select 1 from public.user_quizzes z join public.profiles p on p.id = z.author_id
    where z.id = p_quiz and p.is_official) and exists (select 1 from public.profiles where id = p_user and is_admin);
begin
  perform pg_advisory_xact_lock(hashtext('quiz_review'));
  if not official and (select count(*) from public.quiz_review_log where user_id = p_user and created_at > now() - interval '1 day') >= 8 then
    return jsonb_build_object('error', 'user_limit');
  end if;
  if (select count(*) from public.quiz_review_log where created_at > now() - interval '1 day') >= 300 then
    return jsonb_build_object('error', 'global_limit');
  end if;
  update public.user_quizzes set status = 'reviewing', submitted_at = now(), updated_at = now()
    where id = p_quiz and (author_id = p_user or official)
      and (status in ('draft', 'rejected') or (status = 'reviewing' and submitted_at < now() - interval '5 minutes'))
    returning * into q;
  if q.id is null then return jsonb_build_object('error', 'locked'); end if;
  insert into public.quiz_review_log (user_id) values (p_user);
  return to_jsonb(q);
end;
$function$;

drop function public.save_bio(text);
create function public.save_bio(p_bio text, p_official boolean default false)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $$
declare
  txt text := btrim(coalesce(p_bio, ''), E' \t\r\n');
begin
  if auth.uid() is null then return jsonb_build_object('error', 'unauthorized'); end if;
  if p_official and not public.is_admin() then return jsonb_build_object('error', 'forbidden'); end if;
  if char_length(txt) > 200 then return jsonb_build_object('error', 'invalid'); end if;
  if public.text_has_link(txt) then return jsonb_build_object('error', 'link'); end if;
  if public.text_is_offensive(txt) then return jsonb_build_object('error', 'offensive'); end if;
  if p_official then
    update public.profiles set bio = txt where is_official;
    insert into public.official_log (admin_id, action, title) values (auth.uid(), 'bio', txt);
  else
    update public.profiles set bio = txt where id = auth.uid();
  end if;
  return jsonb_build_object('bio', txt);
end $$;

do $$ declare f text; begin
  foreach f in array array['can_manage_author(uuid)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
  end loop;
  foreach f in array array['save_quiz(uuid,text,text,text,jsonb,text,boolean)', 'save_bio(text,boolean)'] loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
