-- A phone that loses the reply can't tell a saved entry from one that never arrived, so it sends it again. Each new entry,
-- planned payment and quick-add button now brings an ID made on the device, and one that's already here isn't added twice.
-- p_new_id: null = no ID (older clients), which works as before. Clients also work with a server that doesn't have this yet.

drop function public.pocket_add(text, numeric, text, date, text, numeric, text);
drop function public.pocket_recurring_add(text, numeric, text, text, date, date, int, text, boolean, boolean, numeric, text, boolean);
drop function public.pocket_preset_save(text, text, int, numeric, text, uuid);

create function public.pocket_add(
  k text, p_amount numeric, p_label text, p_on date default current_date, p_category text default null,
  p_charged_amount numeric default null, p_charged_currency text default null, p_new_id uuid default null
) returns public.transactions
language plpgsql security definer set search_path = public as $$
declare r transactions;
begin
  perform pocket_check(k);
  insert into transactions (id, amount, label, occurred_on, category, charged_amount, charged_currency)
  values (coalesce(p_new_id, gen_random_uuid()), round(p_amount, 2), trim(p_label), coalesce(p_on, current_date), nullif(p_category, ''),
          round(p_charged_amount, 2), nullif(p_charged_currency, ''))
  on conflict (id) do nothing
  returning * into r;
  if not found then
    select * into r from transactions where id = p_new_id;
  end if;
  return r;
end $$;

create function public.pocket_recurring_add(
  k text, p_amount numeric, p_label text, p_cadence text, p_start date,
  p_today date default current_date, p_times int default null,
  p_category text default null, p_auto boolean default true, p_subscription boolean default null,
  p_charged_amount numeric default null, p_charged_currency text default null, p_charged_fixed boolean default false,
  p_new_id uuid default null
) returns json
language plpgsql security definer set search_path = public as $$
declare new_id uuid := coalesce(p_new_id, gen_random_uuid());
begin
  perform pocket_check(k);
  insert into recurring (id, amount, label, cadence, anchor_on, total_count, category, auto, subscription,
                         charged_amount, charged_currency, charged_fixed)
  values (new_id, round(p_amount, 2), trim(p_label), p_cadence, p_start, p_times, nullif(p_category, ''), coalesce(p_auto, true), p_subscription,
          round(p_charged_amount, 2), nullif(p_charged_currency, ''), coalesce(p_charged_fixed, false))
  on conflict (id) do nothing;
  perform pocket_post_due(p_today);
  return json_build_object('id', new_id);
end $$;

-- p_id edits a button, p_new_id names a new one.
create function public.pocket_preset_save(
  k text, p_label text, p_sign int, p_amount numeric default null, p_category text default null, p_id uuid default null,
  p_new_id uuid default null
) returns json
language plpgsql security definer set search_path = public as $$
declare pid uuid;
begin
  perform pocket_check(k);
  if p_id is null then
    pid := coalesce(p_new_id, gen_random_uuid());
    insert into presets (id, label, amount, sign, category, sort)
    values (pid, trim(p_label), round(abs(nullif(p_amount, 0)), 2), case when p_sign > 0 then 1 else -1 end,
            nullif(p_category, ''), coalesce((select max(sort) + 1 from presets), 0))
    on conflict (id) do nothing;
  else
    update presets
       set label = trim(p_label), amount = round(abs(nullif(p_amount, 0)), 2),
           sign = case when p_sign > 0 then 1 else -1 end, category = nullif(p_category, '')
     where id = p_id
    returning id into pid;
  end if;
  return json_build_object('id', pid);
end $$;

revoke execute on function
  public.pocket_add(text, numeric, text, date, text, numeric, text, uuid),
  public.pocket_recurring_add(text, numeric, text, text, date, date, int, text, boolean, boolean, numeric, text, boolean, uuid),
  public.pocket_preset_save(text, text, int, numeric, text, uuid, uuid)
from public, anon, authenticated;
grant execute on function
  public.pocket_add(text, numeric, text, date, text, numeric, text, uuid),
  public.pocket_recurring_add(text, numeric, text, text, date, date, int, text, boolean, boolean, numeric, text, boolean, uuid),
  public.pocket_preset_save(text, text, int, numeric, text, uuid, uuid)
to anon;
notify pgrst, 'reload schema';
