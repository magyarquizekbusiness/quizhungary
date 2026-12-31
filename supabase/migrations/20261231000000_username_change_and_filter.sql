-- Becenév módosítása + illetlen nevek szűrése.
--
-- 1) name_filter: a szűrő szólistája (kliensről nem olvasható és nem írható).
--    Új szó felvétele: insert into public.name_filter values ('szo','part');
-- 2) username_problem(): egy helyen dönti el, hogy egy név használható-e.
-- 3) check_username():     ellenőrzés regisztráció előtt (bárki hívhatja).
-- 4) change_my_username(): a bejelentkezett felhasználó saját neve.
-- 5) admin_change_username(): admin bárki nevét átírhatja.
-- 6) handle_new_user(): regisztrációkor az illetlen név helyett semleges nevet ad.
--
-- A username oszlopra a klienseknek nincs UPDATE joga, így a név csak ezeken a
-- függvényeken át módosítható: a szűrő a böngészőből nem kerülhető meg.

-- ── 1. Szólista ──────────────────────────────────────────────────────────────
create table if not exists public.name_filter (
  word text not null,
  kind text not null check (kind in ('part', 'start', 'word', 'allow', 'exact')),
  primary key (word, kind)
);
comment on table public.name_filter is
  'part: bárhol a névben tilos | start: szó elején tilos | word: önálló szóként tilos | allow: ártatlan szó, ami tiltottat tartalmaz | exact: admin által letiltott teljes név. Kisbetűvel, ékezet nélkül; az ékezetes minta csak ékezetesen talál.';
alter table public.name_filter enable row level security;
revoke all on public.name_filter from anon, authenticated;

insert into public.name_filter (word, kind)
select w, 'part' from unnest(array[
  -- magyar trágárság
  'fasz','fazs','phasz','geci','gecy','kurva','kurwa','qrva','qurva','kvrva','picsa','punci',
  'baszdmeg','bazdmeg','bazmeg','baszmeg','baszdki','bazdki','megbasz','kibaszo','kibaszas',
  'leszop','kiszop','szopjal','szopas','szopd','csöcs','lopocs','pocsfej',
  'seggfej','seggnyal','segglyuk','nagysegg','kissegg','seggbe',
  'kocsog','buzik','buzivagy','homobuzi','kisbuzi','nagybuzi','buzer','ribanc','szajha','cafka',
  'szarfej','leszar','beszar','szarhazi','osszeszar','hugyagy','hugyozo','kurvaanyad','anyadat',
  'rohadek','rohadj','rohadt','dogolj','csicska','idiota','hulye','retard','debil',
  -- szexuális
  'szex','porn','hentai','vagina','penisz','klitor','dildo','vibrator','maszturb','masturb',
  'sperm','farkam','orgazm','pedofil','eroszak',
  -- gyűlöletkeltés
  'nigger','hitler','siegheil','neonazi','holokauszt','holocaust','auschwitz','gestapo',
  'budoscigan','budoszsido','mocskoszsido','mocskoscigan','ciganyirto','zsidoirto',
  'ciganygyilk','zsidogyilk','ciganypuszt','zsidopuszt','terrorista',
  -- angol és egyéb
  'fuck','bullshit','shithead','bitch','biatch','dickhead','suckmy','mydick','bigdick','cocksuck',
  'asshol','faggot','boobs','cumshot','motherf','bastard','blowjob','handjob','gangbang',
  'arschloch','schlampe','fotze','pizda','blyat','cykablyat'
]) w
union all
select w, 'start' from unnest(array[
  'basz','szop','segg','buzi','pöcs','lotyo','recskaz','rejszol','neger','bunko',
  'sex','penis','shit','cunt','pussy','whore','slut','wank','rapist','ficken','orgia'
]) w
union all
select w, 'word' from unnest(array[
  'pina','pinak','pinas','pinaja','szar','szaros','szarok','szarik','szart','fos','fosos',
  'hugy','hugyos','fing','fingos','szuka','taho','barom','barmok','mocsok','geny','anyad',
  'nazi','nazik','pedo','niga','anal','milf','ass','cock','cum','tits','fag','rape','fck',
  'puta','muie','suka','fick','hure'
]) w
union all
-- Ártatlan szavak, amelyek véletlenül tiltott mintát tartalmaznak.
select w, 'allow' from unnest(array[
  'regeci','epicsa','szopran','szoprán','buzinkay','buzias','leszarma','beszarab','sextant'
]) w
on conflict do nothing;

-- ── 2. Szűrő ─────────────────────────────────────────────────────────────────
-- A trükköket is kezeli: ékezet, nagybetű, számok betű helyett (g3c1), elválasztás
-- (f_a s-z), betűismétlés (faaasz), hasonló cirill betűk.
create or replace function public.username_is_offensive(name text)
returns boolean
language plpgsql
stable
set search_path to 'public'
as $function$
declare
  base text := normalize(coalesce(name, ''), NFKC);
  forms text[];
  form text;
  tok text;
  run text;
  flats text[] := '{}';
  toks text[] := '{}';
  ok_word text;
begin
  if exists (select 1 from public.name_filter f where f.kind = 'exact' and f.word = lower(btrim(base))) then
    return true;
  end if;

  -- Az eredeti írásmód és a KisNagybetűnél szavakra bontott változat.
  forms := array[lower(base), lower(regexp_replace(base, '([[:lower:]])([[:upper:]])', '\1 \2', 'g'))];
  -- + ékezetek és hasonmás betűk nélkül
  forms := forms || (select array_agg(translate(x,
    'áàâäãåéèêëíìîïóòôöõőúùûüűýçčñšśžźабвеиікмнопрстуху',
    'aaaaaaeeeeiiiioooooouuuuuyccnsszzabbeiikmhonpctyxy')) from unnest(forms) x);
  -- + számok betűként olvasva (az önálló számok, pl. "Zoli 455", nélkül)
  forms := forms || (select array_agg(translate(
    regexp_replace(x, '(^|[^[:alnum:]])[0-9]{2,}(?![[:alnum:]])', '\1', 'g'),
    '0123456789', 'oizeasgtbg')) from unnest(forms) x);

  foreach form in array forms loop
    flats := flats || regexp_replace(form, '[^[:alnum:]]', '', 'g')
                   || regexp_replace(form, '[^[:alpha:]]', '', 'g');
    -- Szavakra bontás; az egymás utáni egybetűs szavakat (b u z i) összevonjuk.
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

  -- Betűismétlés: legfeljebb kettő, illetve egy azonos betű egymás után.
  flats := (select array_agg(distinct v) from unnest(flats) x,
    lateral (values (regexp_replace(x, '(.)\1{2,}', '\1\1', 'g')), (regexp_replace(x, '(.)\1+', '\1', 'g'))) t(v));
  toks := (select array_agg(distinct v) from unnest(toks) x,
    lateral (values (regexp_replace(x, '(.)\1{2,}', '\1\1', 'g')), (regexp_replace(x, '(.)\1+', '\1', 'g'))) t(v));

  for ok_word in select f.word from public.name_filter f where f.kind = 'allow' loop
    flats := (select array_agg(replace(x, ok_word, ' ')) from unnest(flats) x);
    toks := (select array_agg(replace(x, ok_word, ' ')) from unnest(toks) x);
  end loop;

  return exists (
    select 1 from public.name_filter f, unnest(flats) x
    where f.kind = 'part' and strpos(x, f.word) > 0
  ) or exists (
    select 1 from public.name_filter f, unnest(toks) x
    where (f.kind = 'start' and starts_with(x, f.word)) or (f.kind = 'word' and x = f.word)
  );
end;
$function$;

-- null = használható; egyébként 'invalid' | 'offensive' | 'taken'.
create or replace function public.username_problem(name text, for_user uuid default null)
returns text
language plpgsql
stable
set search_path to 'public'
as $function$
begin
  if name is null or name !~ '^[[:alnum:] _-]{3,20}$' or name <> btrim(name) then
    return 'invalid';
  end if;
  if public.username_is_offensive(name) then
    return 'offensive';
  end if;
  if exists (select 1 from public.profiles p
             where lower(p.username) = lower(name) and p.id is distinct from for_user) then
    return 'taken';
  end if;
  return null;
end;
$function$;

revoke all on function public.username_is_offensive(text) from public, anon, authenticated;
revoke all on function public.username_problem(text, uuid) from public, anon, authenticated;

-- ── 3. Ellenőrzés regisztráció előtt ─────────────────────────────────────────
create or replace function public.check_username(name text)
returns text
language sql
stable
security definer
set search_path to 'public'
as $function$
  select coalesce(public.username_problem(btrim(name), auth.uid()), 'ok');
$function$;
revoke all on function public.check_username(text) from public;
grant execute on function public.check_username(text) to anon, authenticated;

-- ── 4. Saját név módosítása ──────────────────────────────────────────────────
create or replace function public.change_my_username(new_name text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  me uuid := auth.uid();
  clean text := btrim(new_name);
  problem text;
begin
  if me is null then
    return jsonb_build_object('error', 'unauthorized');
  end if;
  problem := public.username_problem(clean, me);
  if problem is not null then
    return jsonb_build_object('error', problem);
  end if;
  update public.profiles set username = clean where id = me;
  if not found then
    return jsonb_build_object('error', 'not_found');
  end if;
  return jsonb_build_object('username', clean);
exception when unique_violation then
  return jsonb_build_object('error', 'taken');
end;
$function$;
revoke all on function public.change_my_username(text) from public, anon;
grant execute on function public.change_my_username(text) to authenticated;

-- ── 5. Admin: bárki nevének módosítása ───────────────────────────────────────
-- Más felhasználó régi neve tiltólistára kerül ('exact'), különben az érintett
-- egyszerűen visszaállíthatná. Ha az admin adja vissza a nevet, a tiltás megszűnik.
create or replace function public.admin_change_username(target_id uuid, new_name text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  clean text := btrim(new_name);
  old_name text;
  problem text;
begin
  if auth.uid() is null or not exists (
    select 1 from public.profiles where id = auth.uid() and is_admin
  ) then
    return jsonb_build_object('error', 'forbidden');
  end if;

  select username into old_name from public.profiles where id = target_id for update;
  if not found then
    return jsonb_build_object('error', 'not_found');
  end if;

  problem := public.username_problem(clean, target_id);
  if problem = 'offensive' and exists (
    select 1 from public.name_filter where kind = 'exact' and word = lower(normalize(clean, NFKC))
  ) then
    delete from public.name_filter where kind = 'exact' and word = lower(normalize(clean, NFKC));
    problem := public.username_problem(clean, target_id);
    if problem is not null then
      insert into public.name_filter values (lower(normalize(clean, NFKC)), 'exact');
    end if;
  end if;
  if problem is not null then
    return jsonb_build_object('error', problem);
  end if;

  update public.profiles set username = clean where id = target_id;
  if target_id <> auth.uid() and lower(old_name) <> lower(clean) then
    insert into public.name_filter values (lower(normalize(btrim(old_name), NFKC)), 'exact')
      on conflict do nothing;
  end if;
  return jsonb_build_object('username', clean);
exception when unique_violation then
  return jsonb_build_object('error', 'taken');
end;
$function$;
revoke all on function public.admin_change_username(uuid, text) from public, anon;
grant execute on function public.admin_change_username(uuid, text) to authenticated;

-- ── 6. Regisztráció ──────────────────────────────────────────────────────────
-- Az oldal előre szól az illetlen névről; aki a szűrőt megkerülve közvetlenül az
-- API-n regisztrál (vagy az e-mail címéből adódna ilyen név), semleges nevet kap.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  uname text;
begin
  uname := left(regexp_replace(
    coalesce(new.raw_user_meta_data->>'username', split_part(new.email, '@', 1)),
    '[<>"''`&\\/[:cntrl:]]', '', 'g'), 30);
  if char_length(uname) < 2 or public.username_is_offensive(uname) then
    uname := 'Jatekos' || substr(replace(new.id::text, '-', ''), 1, 6);
  end if;
  insert into public.profiles (id, username) values (new.id, uname);
  return new;
end;
$function$;
