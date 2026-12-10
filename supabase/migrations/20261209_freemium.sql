begin;
create or replace function public.consume_assessment_credit()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  fre integer;
  cred integer;
  f_act timestamptz;
  f_exp timestamptz;
  f_key text;
  f_used integer;
  month_key text;
  consumed_from text;
  founding_live boolean;
begin
  if uid is null then
    raise exception 'not_authenticated';
  end if;

  insert into public.profiles (id)
  values (uid)
  on conflict (id) do nothing;

  select free_assessments_used, assessment_credits,
         founding_activated_at, founding_expires_at,
         founding_month_key, founding_month_used
    into fre, cred, f_act, f_exp, f_key, f_used
    from public.profiles
   where id = uid
   for update;

  month_key := to_char((now() at time zone 'America/Toronto'), 'YYYY-MM');
  founding_live := f_act is not null and f_exp is not null and f_exp > now();
  consumed_from := null;

  if founding_live then
    if f_key is distinct from month_key then
      f_key := month_key;
      f_used := 0;
    end if;

    if f_used < 20 then
      f_used := f_used + 1;
      consumed_from := 'founding';
    end if;
  end if;

  if consumed_from is null then
    if fre < 3 then
      fre := fre + 1;
      consumed_from := 'free';
    elsif cred > 0 then
      cred := cred - 1;
      consumed_from := 'paid';
    else
      -- Empty balance. Persist founding month rollover only when founding is live.
      if founding_live then
        update public.profiles
           set founding_month_key = f_key,
               founding_month_used = f_used,
               updated_at = now()
         where id = uid;
      end if;

      return jsonb_build_object(
        'ok', false,
        'free_assessments_used', fre,
        'assessment_credits', cred,
        'founding_activated_at', f_act,
        'founding_expires_at', f_exp,
        'founding_month_key', f_key,
        'founding_month_used', f_used
      );
    end if;
  end if;

  if founding_live or f_act is not null then
    update public.profiles
       set free_assessments_used = fre,
           assessment_credits = cred,
           founding_month_key = f_key,
           founding_month_used = f_used,
           updated_at = now()
     where id = uid;
  else
    -- Production-compatible update for ordinary customers.
    update public.profiles
       set free_assessments_used = fre,
           assessment_credits = cred,
           updated_at = now()
     where id = uid;
  end if;

  return jsonb_build_object(
    'ok', true,
    'consumed_from', consumed_from,
    'free_assessments_used', fre,
    'assessment_credits', cred,
    'founding_activated_at', f_act,
    'founding_expires_at', f_exp,
    'founding_month_key', f_key,
    'founding_month_used', f_used
  );
end;
$$;

revoke all on function public.consume_assessment_credit() from public;
grant execute on function public.consume_assessment_credit() to authenticated;

-- Service-only guest admission. Network keys rotate daily and store no raw IP.
create table if not exists public.assessment_guest_limits (
  bucket text primary key,
  attempts integer not null,
  expires_at timestamptz not null
);
alter table public.assessment_guest_limits enable row level security;
revoke all on public.assessment_guest_limits from public, anon, authenticated;

create or replace function public.reserve_guest_assessment(p_device text, p_network text)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  delete from assessment_guest_limits where expires_at <= now();
  if p_network is not null then
    insert into assessment_guest_limits values ('net:' || p_network, 1, now() + interval '1 day')
      on conflict (bucket) do update set attempts = assessment_guest_limits.attempts + 1
      where assessment_guest_limits.attempts < 8;
    if not found then return false; end if;
  end if;
  insert into assessment_guest_limits values ('device:' || p_device, 1, now() + interval '10 minutes')
    on conflict do nothing;
  return found;
end;
$$;
revoke all on function public.reserve_guest_assessment(text,text) from public, anon, authenticated;
grant execute on function public.reserve_guest_assessment(text,text) to service_role;
grant select, update, delete on public.assessment_guest_limits to service_role;

commit;
