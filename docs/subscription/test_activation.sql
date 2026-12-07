-- Run in SQL Editor on a test project after supabase.sql. Rolls back all rows.
begin;
do $$
declare
  uid uuid := gen_random_uuid();
  email text := uid::text || '@example.test';
  code text;
  expiry timestamptz;
begin
  if has_function_privilege('authenticated','public.issue_activation(text,text,integer,text,text,text,uuid)','execute')
    or has_table_privilege('authenticated','public.payments','select')
    or has_function_privilege('anon','public.redeem_activation(text)','execute')
    then raise exception 'unexpected public privilege'; end if;
  code := public.issue_activation(upper(email),'monthly',1,'instapay',null,null,uid);
  perform set_config('request.jwt.claims',json_build_object('sub',uid,'email','other@example.test')::text,true);
  begin
    perform public.redeem_activation(code);
    raise exception 'wrong account accepted';
  exception when raise_exception then if sqlerrm <> 'invalid activation' then raise; end if; end;
  perform set_config('request.jwt.claims',json_build_object('sub',uid,'email',email)::text,true);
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
