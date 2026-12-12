begin;
create schema if not exists seneb_private;
revoke all on schema seneb_private from public, anon, authenticated;

create table if not exists seneb_private.account_keys (
  user_id uuid primary key references auth.users(id) on delete cascade,
  wrapping_key text not null default (replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''))
);
alter table seneb_private.account_keys enable row level security;
revoke all on seneb_private.account_keys from public, anon, authenticated;

-- Only the verified caller can obtain their own device binding key.
create or replace function public.seneb_account()
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  account_id uuid := auth.uid();
  verified_email text;
begin
  select lower(email) into verified_email from auth.users
    where id = account_id and email_confirmed_at is not null and deleted_at is null
      and (banned_until is null or banned_until <= now());
  if nullif(verified_email, '') is null then
    raise exception 'Verified account required' using errcode = '42501';
  end if;
  insert into seneb_private.account_keys(user_id) values (account_id)
    on conflict (user_id) do nothing;
  return (select jsonb_build_object('id', account_id, 'email', verified_email, 'key', wrapping_key)
          from seneb_private.account_keys where user_id = account_id);
end;
$$;
revoke all on function public.seneb_account() from public, anon;
grant execute on function public.seneb_account() to authenticated;
commit;
