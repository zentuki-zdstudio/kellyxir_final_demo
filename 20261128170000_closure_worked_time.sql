begin;

-- Keep the existing workspace validation and persist the additional fields
-- alongside the closure in the same transaction and revision.
alter function public.kellyxir_workspace_save(bigint,jsonb)
  rename to kellyxir_workspace_save_core;
revoke all on function public.kellyxir_workspace_save_core(bigint,jsonb)
  from public, anon, authenticated;

create function public.kellyxir_workspace_save(p_revision bigint,p_changes jsonb)
returns boolean language plpgsql security definer set search_path = ''
as $$
declare
  workspace jsonb;
  record_date text;
  incoming jsonb;
  worked jsonb;
  shift_record record;
  payout_record record;
begin
  if not public.kellyxir_workspace_save_core(p_revision,p_changes) then
    return false;
  end if;
  if not p_changes ? 'closures' or not exists (
    select 1 from public.kellyxir_staff_accounts
    where user_id=auth.uid() and role='hpp' and active and password_ready
  ) then
    return true;
  end if;

  select payload into workspace from public.kellyxir_workspace where singleton;
  for record_date,incoming in select * from jsonb_each(p_changes->'closures') loop
    if incoming ? 'worked' then
      if jsonb_typeof(incoming->'worked') is distinct from 'object' then
        raise exception 'Invalid worked time' using errcode='22023';
      end if;
      worked := '{}'::jsonb;
      for shift_record in select * from jsonb_each(incoming->'worked') loop
        if jsonb_typeof(shift_record.value) is distinct from 'object'
          or not coalesce(shift_record.value->>'start' ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
            and shift_record.value->>'end' ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$',false)
          or not exists (
            select 1 from jsonb_array_elements(workspace->'shifts') as shifts(s)
            where s->>'id'=shift_record.key and s->>'date'=record_date and s->>'person' is not null
          ) then raise exception 'Invalid worked time' using errcode='22023'; end if;
        worked := worked || jsonb_build_object(shift_record.key,jsonb_build_object(
          'start',shift_record.value->'start','end',shift_record.value->'end'));
      end loop;
      workspace := jsonb_set(workspace,array['closures',record_date,'worked'],worked);
    end if;
    for payout_record in select * from jsonb_each(incoming->'payouts') loop
      if payout_record.value->'weighted' = '1'::jsonb then
        workspace := jsonb_set(workspace,array['closures',record_date,'payouts',payout_record.key,'weighted'],'1');
      end if;
    end loop;
  end loop;
  update public.kellyxir_workspace set payload=workspace where singleton;
  return true;
end;
$$;
revoke all on function public.kellyxir_workspace_save(bigint,jsonb) from public, anon;
grant execute on function public.kellyxir_workspace_save(bigint,jsonb) to authenticated;

commit;
