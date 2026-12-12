begin;
create table if not exists seneb_private.devices (
  user_id uuid not null references auth.users(id) on delete cascade,
  device_id uuid not null,
  session_id uuid not null unique,
  platform text not null,
  last_seen timestamptz not null default now(),
  primary key(user_id,device_id)
);
alter table seneb_private.devices enable row level security;
revoke all on seneb_private.devices from public, anon, authenticated;
alter table seneb_private.account_keys add column if not exists revoked_before timestamptz;

-- Keep the original key lookup strictly internal, including on upgrades.
do $$
begin
  if to_regprocedure('public.seneb_account()') is not null then
    alter function public.seneb_account() set schema seneb_private;
  end if;
end $$;
revoke all on function seneb_private.seneb_account() from public,anon,authenticated;

create or replace function public.seneb_account(p_device uuid,p_platform text,p_action text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  sid uuid := (auth.jwt()->>'session_id')::uuid;
  started timestamptz;
  cutoff timestamptz;
  identity_data jsonb;
  registered boolean;
  device_list jsonb;
begin
  if p_device is null or p_action is null or p_action not in ('login','resume','check','reset','logout') then
    raise exception 'Invalid device request' using errcode='22023';
  end if;
  identity_data := seneb_private.seneb_account();
  -- Serialize enrollment across concurrent requests for this user.
  select revoked_before into cutoff from seneb_private.account_keys where user_id=uid for update;
  select created_at into started from auth.sessions where id=sid and user_id=uid
    and (not_after is null or not_after>now());
  if started is null then
    raise exception 'session_revoked' using errcode='42501';
  end if;
  delete from seneb_private.devices d where d.user_id=uid and not exists (
    select 1 from auth.sessions s where s.id=d.session_id and s.user_id=uid
      and (s.not_after is null or s.not_after>now())
  );
  registered := exists(select 1 from seneb_private.devices
    where user_id=uid and device_id=p_device and session_id=sid);
  if not registered and (p_action not in ('login','reset') or started<now()-interval '5 minutes'
      or started<=cutoff or exists(select 1 from seneb_private.devices where session_id=sid)) then
    raise exception 'session_revoked' using errcode='42501';
  end if;
  if p_action='logout' then
    delete from seneb_private.devices where user_id=uid and session_id=sid;
    return '{}'::jsonb;
  end if;
  if p_action='reset' then
    if started<now()-interval '5 minutes' or not exists (
      select 1 from jsonb_array_elements(auth.jwt()->'amr') a where a->>'method'='otp'
    ) then
      raise exception 'verification_required' using errcode='42501';
    end if;
    update seneb_private.account_keys set revoked_before=clock_timestamp() where user_id=uid;
    delete from seneb_private.devices where user_id=uid and device_id<>p_device;
  end if;
  if (select count(*) from seneb_private.devices where user_id=uid and device_id<>p_device)>=2 then
    raise exception 'device_limit' using errcode='42501';
  end if;
  insert into seneb_private.devices(user_id,device_id,session_id,platform)
    values(uid,p_device,sid,case when p_platform='Android' then 'Android' else 'Windows' end)
    on conflict(user_id,device_id) do update set session_id=excluded.session_id,
      platform=excluded.platform,last_seen=now();
  select jsonb_agg(jsonb_build_object('platform',platform,'current',device_id=p_device,
      'seen',last_seen) order by (device_id=p_device) desc)
    into device_list from seneb_private.devices where user_id=uid;
  if p_action='check' then identity_data := identity_data - 'key'; end if;
  return identity_data || jsonb_build_object('devices',device_list);
end;
$$;
revoke all on function public.seneb_account(uuid,text,text) from public,anon;
grant execute on function public.seneb_account(uuid,text,text) to authenticated;
commit;
