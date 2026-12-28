-- Existing subscription project only: back up, test in staging, then apply in SQL Editor.
-- No table or customer data is deleted.
begin;

create or replace function public.check_subscription()
returns json
language plpgsql security definer set search_path = pg_catalog
as $$
declare r public.subscriptions; e text;
begin
  select lower(u.email) into e from auth.users u
    join auth.sessions s on s.user_id = u.id
    where u.id = auth.uid() and s.id = (auth.jwt()->>'session_id')::uuid
      and (s.not_after is null or s.not_after > now())
      and u.email_confirmed_at is not null and u.deleted_at is null
      and (u.banned_until is null or u.banned_until <= now());
  if nullif(e, '') is null or e is distinct from lower(auth.jwt()->>'email') then
    raise exception 'Verified active session required' using errcode = '42501';
  end if;
  select * into r from public.subscriptions where email = e;
  if not found then
    return json_build_object('status', 'not_found', 'server_time', now());
  end if;
  return json_build_object(
    'status', case when r.expires_at > now() then 'active' else 'expired' end,
    'expires_at', r.expires_at,
    'server_time', now());
end $$;

create or replace function public.add_payment(
  p_email text, p_kind text, p_method text default null, p_name text default null)
returns timestamptz
language plpgsql security definer set search_path = pg_catalog
as $$
declare m int; amt int; base timestamptz; new_end timestamptz;
begin
  perform pg_advisory_xact_lock(hashtextextended(lower(trim(p_email)),0));
  p_email := trim(p_email);
  if p_kind = 'monthly' then m := 1;  amt := 300;
  elsif p_kind = 'half' then m := 6;  amt := 1500;
  elsif p_kind = 'year' then m := 12; amt := 3000;
  else raise exception 'kind must be monthly, half or year'; end if;

  select greatest(now(), coalesce(
    (select expires_at from public.subscriptions where email = lower(p_email)), now()))
    into base;
  new_end := base + make_interval(months => m);

  insert into public.subscriptions(email, name, expires_at, plan)
    values (lower(p_email), p_name, new_end, p_kind)
  on conflict (email) do update
    set expires_at = new_end, plan = p_kind,
        name = coalesce(p_name, subscriptions.name), updated_at = now();
  insert into public.payments(email, kind, months, amount_egp, method)
    values (lower(p_email), p_kind, m, amt, p_method);
  return new_end;
end $$;

create or replace function public.grant_free(
  p_email text, p_days int default 30, p_note text default null, p_name text default null)
returns timestamptz
language plpgsql security definer set search_path = pg_catalog
as $$
declare base timestamptz; new_end timestamptz;
begin
  if p_days is null or p_days <= 0 then raise exception 'invalid days'; end if;
  p_email := trim(p_email);
  perform pg_advisory_xact_lock(hashtextextended(lower(p_email),0));
  select greatest(now(), coalesce(
    (select expires_at from public.subscriptions where email = lower(p_email)), now()))
    into base;
  new_end := base + make_interval(days => p_days);
  insert into public.subscriptions(email, name, expires_at, plan, note)
    values (lower(p_email), p_name, new_end, 'free', p_note)
  on conflict (email) do update
    set expires_at = new_end, plan = 'free', note = coalesce(p_note, subscriptions.note),
        name = coalesce(p_name, subscriptions.name), updated_at = now();
  insert into public.payments(email, kind, months, days, amount_egp, method, note)
    values (lower(p_email), 'free', 0, p_days, 0, 'free', p_note);
  return new_end;
end $$;

create or replace function public.issue_activation(p_email text,p_plan text,p_days int,
  p_method text,p_note text,p_name text,p_actor uuid)
returns text language plpgsql set search_path = pg_catalog as $$
declare code text := replace(gen_random_uuid()::text,'-','');
begin
  p_email := lower(trim(p_email));
  if p_email is null or p_email !~ '^[^@[:space:]]+@[^@[:space:]]+[.][^@[:space:]]+$'
    then raise exception 'invalid email'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_email,0));
  update public.activation_codes set cancelled_at=now()
    where email=p_email and used_at is null and cancelled_at is null;
  insert into public.activation_codes(digest,email,plan,days,method,note,name,issued_by)
    values(sha256(convert_to(code,'UTF8')),p_email,p_plan,p_days,p_method,p_note,p_name,p_actor);
  insert into public.subscription_events(email,action,actor) values(p_email,'issue',p_actor);
  return code;
end $$;

create or replace function public.redeem_activation(p_code text)
returns json language plpgsql security definer set search_path = pg_catalog as $$
declare e text; c public.activation_codes;
begin
  select lower(u.email) into e from auth.users u
    join auth.sessions s on s.user_id = u.id
    where u.id = auth.uid() and s.id = (auth.jwt()->>'session_id')::uuid
      and (s.not_after is null or s.not_after > now())
      and u.email_confirmed_at is not null and u.deleted_at is null
      and (u.banned_until is null or u.banned_until <= now());
  if nullif(e, '') is null or e is distinct from lower(auth.jwt()->>'email') then
    raise exception 'Verified active session required' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(e,0));
  update public.activation_codes set used_at=now() where email=e
    and digest=sha256(convert_to(trim(p_code),'UTF8')) and used_at is null
    and cancelled_at is null and valid_until>now() returning * into c;
  if not found then raise exception 'invalid activation'; end if;
  if c.plan='free' then perform public.grant_free(e,c.days,c.note,c.name);
  else perform public.add_payment(e,c.plan,c.method,c.name); end if;
  insert into public.subscription_events(email,action,actor) values(e,'redeem',auth.uid());
  return public.check_subscription();
end $$;

create or replace function public.revoke_subscription(p_email text)
returns void
language plpgsql security definer set search_path = pg_catalog
as $$ begin
  p_email := lower(trim(p_email));
  perform pg_advisory_xact_lock(hashtextextended(p_email,0));
  update public.subscriptions set expires_at=now(), updated_at=now() where email=p_email;
  update public.activation_codes set cancelled_at=now() where email=p_email
    and used_at is null and cancelled_at is null;
  insert into public.subscription_events(email,action) values(p_email,'revoke');
end $$;

alter table public.subscriptions enable row level security;
alter table public.payments enable row level security;
alter table public.activation_codes enable row level security;
alter table public.subscription_events enable row level security;
revoke all on public.subscriptions, public.payments,
  public.activation_codes, public.subscription_events from public, anon, authenticated;

revoke all on function public.check_subscription() from public, anon;
grant execute on function public.check_subscription() to authenticated;
revoke all on function public.redeem_activation(text) from public, anon;
grant execute on function public.redeem_activation(text) to authenticated;
revoke all on function public.issue_activation(text,text,int,text,text,text,uuid)
  from public, anon, authenticated;
grant execute on function public.issue_activation(text,text,int,text,text,text,uuid) to service_role;
revoke execute on function public.add_payment(text,text,text,text) from public, anon, authenticated;
revoke execute on function public.grant_free(text,int,text,text) from public, anon, authenticated;
revoke execute on function public.revoke_subscription(text) from public, anon, authenticated;
grant execute on function public.revoke_subscription(text) to service_role;
grant select,insert,update on public.activation_codes,public.subscription_events to service_role;
grant select on public.subscriptions,public.payments to service_role;
commit;
