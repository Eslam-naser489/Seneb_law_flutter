-- Seneb Law subscriptions on Supabase.
-- Run once: Supabase dashboard > SQL Editor > paste all > Run.

begin;
create table if not exists public.subscriptions (
  email       text primary key,            -- lowercase, verified by OTP code
  name        text,
  expires_at  timestamptz not null,
  plan        text not null default 'monthly',  -- monthly | half | year | free
  note        text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table if not exists public.payments (
  id         bigserial primary key,
  email      text not null references public.subscriptions(email),
  kind       text not null,                -- monthly | half | year | free
  months     int  not null,
  days       int  not null default 0,
  amount_egp int  not null default 0,
  method     text,                         -- bank | instapay | vodafone_cash | free
  note       text,
  paid_at    timestamptz not null default now()
);

-- Nobody can read or write the tables from the app. Only the dashboard and
-- the functions below (which the app is allowed to call) can touch them.
alter table public.subscriptions enable row level security;
alter table public.payments enable row level security;
revoke all on public.subscriptions, public.payments from public, anon, authenticated;

-- The caller must have a verified account and a current Auth session.
-- The current account email must agree with the signed token.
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
revoke execute on function public.check_subscription() from public, anon;
grant execute on function public.check_subscription() to authenticated;

-- ===== Admin functions (run from SQL Editor only; the app cannot call them) =====

-- Paid subscription. kind: 'monthly' (300 EGP, 1 month),
-- 'half' (1500 EGP, 6 months), 'year' (3000 EGP, 12 months).
-- Time is added after the current expiry if still active, otherwise from now.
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

-- Free access for someone, for a number of days (default 30). Stacks on top of
-- any time they already have.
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

create table if not exists public.activation_codes (
  digest bytea primary key, email text not null, plan text not null
    check (plan in ('monthly','half','year','free')), days int not null check(days > 0),
  method text not null, note text, name text, issued_by uuid not null,
  issued_at timestamptz not null default now(),
  valid_until timestamptz not null default now() + interval '48 hours',
  used_at timestamptz, cancelled_at timestamptz
);
create index if not exists activation_email_idx on public.activation_codes(email);
create table if not exists public.subscription_events (
  id bigint generated always as identity primary key, email text not null,
  action text not null, actor uuid, at timestamptz not null default now()
);
alter table public.activation_codes enable row level security;
alter table public.subscription_events enable row level security;
revoke all on public.activation_codes, public.subscription_events from public, anon, authenticated;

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

revoke all on function public.issue_activation(text,text,int,text,text,text,uuid)
  from public,anon,authenticated;
grant execute on function public.issue_activation(text,text,int,text,text,text,uuid) to service_role;
grant select,insert,update on public.activation_codes,public.subscription_events to service_role;
grant select on public.subscriptions,public.payments to service_role;
revoke all on function public.redeem_activation(text) from public,anon;
grant execute on function public.redeem_activation(text) to authenticated;

-- Stop a subscription and invalidate any pending code.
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

revoke execute on function public.add_payment(text,text,text,text) from public, anon, authenticated;
revoke execute on function public.grant_free(text,int,text,text) from public, anon, authenticated;
revoke execute on function public.revoke_subscription(text) from public, anon, authenticated;
grant execute on function public.revoke_subscription(text) to service_role;
commit;

-- Examples:
--   select add_payment('ahmed@gmail.com', 'monthly', 'instapay', 'Ahmed');
--   select add_payment('ahmed@gmail.com', 'half', 'vodafone_cash');
--   select add_payment('ahmed@gmail.com', 'year', 'bank');
--   select grant_free('mona@gmail.com', 30, 'friend, free month', 'Mona');
--   select revoke_subscription('ahmed@gmail.com');
--   select email, name, plan, expires_at from public.subscriptions order by expires_at;
