-- Jelentés fiók nélkül is (DSA 16. cikk: bárki jelenthet jogsértő tartalmat).
-- Vendégnél nincs reporter_id; megadhat egy elérhetőséget, ahová válaszolhatunk.

alter table public.quiz_reports alter column reporter_id drop not null;
alter table public.quiz_reports add column contact text check (char_length(contact) <= 200);

-- Egy felhasználó egy dolgot egyszer jelenthet; a vendégek jelentéseire ez nem vonatkozhat.
alter table public.quiz_reports drop constraint quiz_reports_reporter_id_quiz_id_comment_id_key;
create unique index quiz_reports_once on public.quiz_reports (reporter_id, quiz_id, comment_id)
  nulls not distinct where reporter_id is not null;

-- Új, elhagyható paraméter: a régi, 3 paraméteres hívás is működik tovább.
drop function public.report_quiz(uuid, bigint, text);
create function public.report_quiz(p_quiz uuid, p_comment bigint, p_reason text, p_contact text default null)
returns jsonb
language plpgsql security definer
set search_path to 'public'
as $function$
declare
  me uuid := auth.uid();
  why text := btrim(coalesce(p_reason, ''));
  mail text := nullif(btrim(coalesce(p_contact, '')), '');
begin
  if char_length(why) > 300 or char_length(mail) > 200 then return jsonb_build_object('error', 'invalid'); end if;
  if not exists (select 1 from public.user_quizzes where id = p_quiz and status = 'published')
     or (p_comment is not null and not exists (
       select 1 from public.quiz_comments where id = p_comment and quiz_id = p_quiz)) then
    return jsonb_build_object('error', 'not_found');
  end if;
  if me is null then
    if why = '' then return jsonb_build_object('error', 'reason'); end if;
    -- Elárasztás ellen: tartalmanként 5 nyitott, naponta összesen 100 vendégjelentés.
    -- A hibaüzenet ilyenkor az info@ címre irányít, így a jelentés útja nem záródik el.
    if (select count(*) from public.quiz_reports where reporter_id is null and not resolved
          and quiz_id = p_quiz and comment_id is not distinct from p_comment) >= 5
       or (select count(*) from public.quiz_reports where reporter_id is null
          and created_at > now() - interval '1 day') >= 100 then
      return jsonb_build_object('error', 'guest_limit');
    end if;
  else
    mail := null;
    if (select count(*) from public.quiz_reports where reporter_id = me and created_at > now() - interval '1 day') >= 20 then
      return jsonb_build_object('error', 'rate');
    end if;
  end if;
  insert into public.quiz_reports (reporter_id, quiz_id, comment_id, reason, contact)
    values (me, p_quiz, p_comment, why, mail) on conflict do nothing;
  return jsonb_build_object('ok', true);
end;
$function$;
revoke all on function public.report_quiz(uuid, bigint, text, text) from public;
grant execute on function public.report_quiz(uuid, bigint, text, text) to anon, authenticated, service_role;
