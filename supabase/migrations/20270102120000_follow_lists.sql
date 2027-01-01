-- Megnézhető követő- és követett-listák, privát beállítással.
-- Privát: a listáit csak a tulajdonosuk és az adminok látják, és a neve mások
-- listáiban sem jelenik meg (csak a darabszámban). Alapból nyilvános.
alter table public.profiles add column follows_private boolean not null default false;

create or replace function public.set_follows_private(p_private boolean)
returns boolean
language sql security definer
set search_path to 'public'
as $$ update public.profiles set follows_private = coalesce(p_private, false) where id = auth.uid() returning follows_private; $$;

-- p_kind: followers (kik követik) | following (kiket követ). Legújabb elöl, 50-esével.
create or replace function public.get_follow_list(p_user uuid, p_kind text, p_offset integer default 0)
returns jsonb
language plpgsql stable security definer
set search_path to 'public'
as $$
declare
  me uuid := auth.uid();
  full_view boolean := p_user = auth.uid() or public.is_admin();
  res jsonb;
begin
  if p_kind is null or p_kind not in ('followers', 'following') then return jsonb_build_object('error', 'invalid'); end if;
  if exists (select 1 from public.profiles where id = p_user and follows_private) and full_view is not true then
    return jsonb_build_object('hidden', true);
  end if;
  with list as (
    select case when p_kind = 'followers' then f.follower_id else f.followed_id end as id, f.created_at
    from public.follows f
    where case when p_kind = 'followers' then f.followed_id else f.follower_id end = p_user),
  named as (
    select p.*, l.created_at as since from list l join public.profiles p on p.id = l.id
    where full_view or not p.follows_private or p.id = me),
  page as (select * from named order by since desc, id offset greatest(0, coalesce(p_offset, 0)) limit 50)
  select jsonb_build_object(
    'total', (select count(*) from named),
    'unnamed', (select count(*) from list) - (select count(*) from named),
    'items', coalesce((select jsonb_agg(jsonb_build_object(
      'id', g.id, 'username', g.username, 'avatar_color', g.avatar_color, 'is_owner', g.is_owner, 'is_official', g.is_official,
      'i_follow', a.follower_id is not null, 'friend', a.follower_id is not null and b.follower_id is not null)
      order by g.since desc, g.id)
      from page g
      left join public.follows a on a.follower_id = me and a.followed_id = g.id
      left join public.follows b on b.follower_id = g.id and b.followed_id = me), '[]')) into res;
  return res;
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
    'follows_private', p.follows_private,
    'i_follow', f.follower_id is not null, 'notify', coalesce(f.notify, true),
    'follows_me', exists (select 1 from public.follows where follower_id = p.id and followed_id = auth.uid()))
  from public.profiles p
  left join public.follows f on f.follower_id = auth.uid() and f.followed_id = p.id
  where p.id = p_user;
$$;

revoke all on function public.set_follows_private(boolean) from public, anon;
grant execute on function public.set_follows_private(boolean) to authenticated;
revoke all on function public.get_follow_list(uuid, text, integer) from public;
grant execute on function public.get_follow_list(uuid, text, integer) to anon, authenticated;
