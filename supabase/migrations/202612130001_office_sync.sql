begin;

create table if not exists seneb_private.office_heads (
  user_id uuid primary key references auth.users on delete cascade,
  revision bigint not null default 0,
  parts integer not null default 0
);
create table if not exists seneb_private.office_parts (
  user_id uuid not null references seneb_private.office_heads on delete cascade,
  writer uuid, -- null for the committed version
  part integer not null check (part between 0 and 95),
  payload text not null check (octet_length(payload) between 1 and 524288),
  unique nulls not distinct (user_id,writer,part)
);
alter table seneb_private.office_heads enable row level security;
alter table seneb_private.office_parts enable row level security;
revoke all on seneb_private.office_heads,seneb_private.office_parts from public,anon,authenticated;

-- Authenticate every chunk, and publish a complete generation atomically.
create or replace function public.seneb_sync(p_request jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  uid uuid := auth.uid();
  sid uuid := (auth.jwt()->>'session_id')::uuid;
  op text := p_request->>'op';
  idx integer := (p_request->>'part')::integer;
  rev bigint;
  n integer;
  result jsonb;
begin
  if not exists (
    select 1 from seneb_private.devices d
    join auth.sessions s on s.id=d.session_id and s.user_id=d.user_id
    join auth.users u on u.id=d.user_id
    where d.user_id=uid and d.session_id=sid
      and (s.not_after is null or s.not_after>now())
      and u.email_confirmed_at is not null and u.deleted_at is null
      and (u.banned_until is null or u.banned_until<=now())
  ) then raise exception 'session_revoked' using errcode='42501'; end if;

  insert into seneb_private.office_heads(user_id) values(uid) on conflict do nothing;
  select revision,parts into rev,n from seneb_private.office_heads where user_id=uid for update;
  result := jsonb_build_object('revision',rev,'parts',n);
  if op='head' then return result; end if;
  if (p_request->>'revision')::bigint is distinct from rev then
    return jsonb_build_object('stale',true);
  end if;
  if op='read' then
    return result || jsonb_build_object('data',(
      select payload from seneb_private.office_parts where user_id=uid and writer is null and part=idx));
  elsif op='write' then
    if idx=0 then
      delete from seneb_private.office_parts p where p.user_id=uid and p.writer is not null
        and (p.writer=sid or not exists (
          select 1 from seneb_private.devices d where d.user_id=uid and d.session_id=p.writer));
    end if;
    insert into seneb_private.office_parts values(uid,sid,idx,p_request->>'data')
      on conflict(user_id,writer,part) do update set payload=excluded.payload;
    return result;
  elsif op='commit' then
    n := (p_request->>'parts')::integer;
    if n is null or n not between 1 and 96 or
       (select count(*) from seneb_private.office_parts
        where user_id=uid and writer=sid and part<n)<>n then
      raise exception 'incomplete upload' using errcode='22023';
    end if;
    delete from seneb_private.office_parts where user_id=uid and (writer is null or writer<>sid or part>=n);
    update seneb_private.office_parts set writer=null where user_id=uid and writer=sid;
    update seneb_private.office_heads set revision=rev+1,parts=n where user_id=uid;
    return jsonb_build_object('revision',rev+1);
  end if;
  raise exception 'invalid operation' using errcode='22023';
end $$;
revoke all on function public.seneb_sync(jsonb) from public, anon;
grant execute on function public.seneb_sync(jsonb) to authenticated;
commit;
