begin;
do $test$
declare
  a uuid:=gen_random_uuid();
  b uuid:=gen_random_uuid();
  s uuid:=gen_random_uuid();
  t uuid:=gen_random_uuid();
  r jsonb;
begin
  if has_function_privilege('anon','public.seneb_sync(jsonb)','execute')
      or not has_function_privilege('authenticated','public.seneb_sync(jsonb)','execute')
      or has_table_privilege('authenticated','seneb_private.office_parts','select') then
    raise exception 'unexpected grants';
  end if;
  insert into auth.users(id,email,email_confirmed_at) values
    (a,a::text||'@example.invalid',now()),(b,b::text||'@example.invalid',now());
  insert into auth.sessions(id,user_id,created_at) values(s,a,now()),(t,b,now());
  insert into seneb_private.devices(user_id,device_id,session_id,platform)
    values(a,gen_random_uuid(),s,'Windows'),(b,gen_random_uuid(),t,'Android');
  perform set_config('request.jwt.claims',jsonb_build_object('sub',a,'session_id',s)::text,true);
  perform public.seneb_sync('{"op":"write","revision":0,"part":0,"data":"example"}');
  begin
    perform public.seneb_sync('{"op":"commit","revision":0,"parts":2}');
    raise exception 'accepted incomplete upload';
  exception when invalid_parameter_value then null;
  end;
  r:=public.seneb_sync('{"op":"commit","revision":0,"parts":1}');
  if r->>'revision' is distinct from '1' then raise exception 'commit'; end if;
  r:=public.seneb_sync('{"op":"write","revision":0,"part":0,"data":"stale"}');
  if r->>'stale' is distinct from 'true' then raise exception 'stale'; end if;
  perform public.seneb_sync('{"op":"write","revision":1,"part":0,"data":"partial"}');
  r:=public.seneb_sync('{"op":"read","revision":1,"part":0}');
  if r->>'data' is distinct from 'example' then raise exception 'partial visible'; end if;
  perform set_config('request.jwt.claims',jsonb_build_object('sub',b,'session_id',t)::text,true);
  r:=public.seneb_sync(jsonb_build_object('op','read','revision',0,'part',0,'user_id',a));
  if r->>'data' is not null or r->>'revision' is distinct from '0' then raise exception 'cross-user'; end if;
  delete from seneb_private.devices where user_id=b;
  begin
    perform public.seneb_sync('{"op":"head"}');
    raise exception 'revoked session accepted';
  exception when insufficient_privilege then null;
  end;
end $test$;
select 'passed' as sync_checks;
rollback;
