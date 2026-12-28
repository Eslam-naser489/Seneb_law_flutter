-- Run in SQL Editor on a test project after supabase.sql. Rolls back all rows.
begin;
do $$
declare
  uid uuid := gen_random_uuid();
  sid uuid := gen_random_uuid();
  other_uid uuid := gen_random_uuid();
  other_sid uuid := gen_random_uuid();
  email text := uid::text || '@example.test';
  code text;
  expiry timestamptz;
begin
  if has_function_privilege('authenticated','public.issue_activation(text,text,integer,text,text,text,uuid)','execute')
    or has_table_privilege('authenticated','public.payments','select')
    or has_function_privilege('anon','public.redeem_activation(text)','execute')
    then raise exception 'unexpected public privilege'; end if;
  insert into auth.users(id,email,email_confirmed_at) values
    (uid,email,now()),(other_uid,other_uid::text||'@example.test',now());
  insert into auth.sessions(id,user_id,created_at) values
    (sid,uid,now()),(other_sid,other_uid,now());
  code := public.issue_activation(upper(email),'monthly',1,'instapay',null,null,uid);
  perform set_config('request.jwt.claims',json_build_object('sub',other_uid,'session_id',other_sid,'email',other_uid::text||'@example.test')::text,true);
  begin
    perform public.redeem_activation(code);
    raise exception 'wrong account accepted';
  exception when raise_exception then if sqlerrm <> 'invalid activation' then raise; end if; end;
  perform set_config('request.jwt.claims',json_build_object('sub',uid,'session_id',sid,'email',email)::text,true);
  -- A stale email claim, missing session, or banned account must not redeem.
  perform set_config('request.jwt.claims',json_build_object('sub',uid,'session_id',sid,'email','stale@example.test')::text,true);
  begin
    perform public.redeem_activation(code);
    raise exception 'stale email accepted';
  exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claims',json_build_object('sub',uid,'email',email)::text,true);
  begin
    perform public.check_subscription();
    raise exception 'missing session accepted';
  exception when insufficient_privilege then null; end;
  perform set_config('request.jwt.claims',json_build_object('sub',uid,'session_id',sid,'email',email)::text,true);
  update auth.users set banned_until=now()+interval '1 hour' where id=uid;
  begin
    perform public.redeem_activation(code);
    raise exception 'banned account accepted';
  exception when insufficient_privilege then null; end;
  update auth.users set banned_until=null where id=uid;
  update auth.sessions set not_after=now()-interval '1 hour' where id=sid;
  begin
    perform public.check_subscription();
    raise exception 'expired session accepted';
  exception when insufficient_privilege then null; end;
  update auth.sessions set not_after=null where id=sid;
  perform public.redeem_activation(code);
  begin
    perform public.redeem_activation(code);
    raise exception 'duplicate accepted';
  exception when raise_exception then if sqlerrm <> 'invalid activation' then raise; end if; end;
  expiry := (public.check_subscription()->>'expires_at')::timestamptz;
  if expiry is distinct from now()+interval '1 month' then raise exception 'bad monthly expiry'; end if;
  code := public.issue_activation(email,'free',7,'free','test',null,uid);
  perform public.redeem_activation(code);
  if (public.check_subscription()->>'expires_at')::timestamptz <> expiry+interval '7 days'
    then raise exception 'grant did not stack'; end if;
  code := public.issue_activation(email,'year',1,'instapay',null,null,uid);
  perform public.revoke_subscription(email);
  if public.check_subscription()->>'status' <> 'expired' then raise exception 'revoke failed'; end if;
  begin
    perform public.redeem_activation(code);
    raise exception 'revoked code accepted';
  exception when raise_exception then if sqlerrm <> 'invalid activation' then raise; end if; end;
end $$;
rollback;
