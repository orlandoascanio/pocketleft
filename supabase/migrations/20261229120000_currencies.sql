-- More than one currency. `amount` is always in the ledger's own currency, so every total still adds up and clients that
-- don't know about currencies keep working. What was paid or billed in another currency also keeps that amount, in charged_*.
-- Deploy before releasing the Mac app that can switch currency.

alter table public.transactions add column charged_amount numeric(12,2), add column charged_currency text;
alter table public.transactions add constraint transactions_charged_check check (
  (charged_amount is null) = (charged_currency is null) and charged_currency ~ '^[A-Z]{3}$' and sign(charged_amount) = sign(amount));

-- charged_fixed: someone typed what it converts to, so a new exchange rate doesn't replace it.
alter table public.recurring add column charged_amount numeric(12,2), add column charged_currency text,
  add column charged_fixed boolean not null default false;
alter table public.recurring add constraint recurring_charged_check check (
  (charged_amount is null) = (charged_currency is null) and charged_currency ~ '^[A-Z]{3}$' and sign(charged_amount) = sign(amount));

-- currency: null until a client sets it. past: [{"currency", "until", "rate"}], oldest first.
create table public.currency_state (
  id       int primary key default 1 check (id = 1),
  currency text check (currency ~ '^[A-Z]{3}$'),
  past     jsonb not null default '[]'
);
insert into public.currency_state (id) values (1);
alter table public.currency_state enable row level security;
revoke all on public.currency_state from anon, authenticated;

create or replace function public.pocket_post_due(p_today date) returns void
language plpgsql security definer set search_path = public as $$
declare
  r recurring;
  d date;
  guard int;
begin
  for r in select * from recurring where active and auto order by id for update loop
    guard := 0;
    loop
      exit when r.total_count is not null and r.posted_count >= r.total_count;
      d := (r.anchor_on + pocket_step(r.cadence, r.posted_count))::date;
      exit when d > p_today or guard >= 400;
      insert into transactions (amount, label, occurred_on, recurring_id, category, charged_amount, charged_currency)
      values (r.amount, r.label, d, r.id, r.category, r.charged_amount, r.charged_currency);
      r.posted_count := r.posted_count + 1;
      guard := guard + 1;
    end loop;
    if guard > 0 then
      update recurring set posted_count = r.posted_count where id = r.id;
    end if;
  end loop;
end $$;

drop function public.pocket_add(text, numeric, text, date, text);
drop function public.pocket_update(text, uuid, numeric, text, date, text);
drop function public.pocket_recurring_add(text, numeric, text, text, date, date, int, text, boolean, boolean);
drop function public.pocket_recurring_update(text, uuid, numeric, text, text, date, boolean, date, int, text, boolean, boolean);

create function public.pocket_add(
  k text, p_amount numeric, p_label text, p_on date default current_date, p_category text default null,
  p_charged_amount numeric default null, p_charged_currency text default null
) returns public.transactions
language plpgsql security definer set search_path = public as $$
declare r transactions;
begin
  perform pocket_check(k);
  insert into transactions (amount, label, occurred_on, category, charged_amount, charged_currency)
  values (round(p_amount, 2), trim(p_label), coalesce(p_on, current_date), nullif(p_category, ''),
          round(p_charged_amount, 2), nullif(p_charged_currency, ''))
  returning * into r;
  return r;
end $$;

-- p_charged_currency: null = keep what was paid (older clients only correct what it counts as); '' = clear it.
create function public.pocket_update(
  k text, p_id uuid, p_amount numeric, p_label text, p_on date, p_category text default null,
  p_charged_amount numeric default null, p_charged_currency text default null
) returns public.transactions
language plpgsql security definer set search_path = public as $$
declare r transactions;
begin
  perform pocket_check(k);
  update transactions
     set amount = round(p_amount, 2), label = trim(p_label), occurred_on = p_on,
         category = case when p_category is null then category else nullif(p_category, '') end,
         charged_currency = case when p_charged_currency is null and sign(p_amount) = sign(amount) then charged_currency
                                 else nullif(p_charged_currency, '') end,
         charged_amount = case when p_charged_currency is null and sign(p_amount) = sign(amount) then charged_amount
                               when nullif(p_charged_currency, '') is null then null else round(p_charged_amount, 2) end
   where id = p_id
  returning * into r;
  return r;
end $$;

create function public.pocket_recurring_add(
  k text, p_amount numeric, p_label text, p_cadence text, p_start date,
  p_today date default current_date, p_times int default null,
  p_category text default null, p_auto boolean default true, p_subscription boolean default null,
  p_charged_amount numeric default null, p_charged_currency text default null, p_charged_fixed boolean default false
) returns json
language plpgsql security definer set search_path = public as $$
declare new_id uuid;
begin
  perform pocket_check(k);
  insert into recurring (amount, label, cadence, anchor_on, total_count, category, auto, subscription,
                         charged_amount, charged_currency, charged_fixed)
  values (round(p_amount, 2), trim(p_label), p_cadence, p_start, p_times, nullif(p_category, ''), coalesce(p_auto, true), p_subscription,
          round(p_charged_amount, 2), nullif(p_charged_currency, ''), coalesce(p_charged_fixed, false))
  returning id into new_id;
  perform pocket_post_due(p_today);
  return json_build_object('id', new_id);
end $$;

-- An older client that changes the price doesn't know it's billed in another currency, so the new price is in the ledger's.
create function public.pocket_recurring_update(
  k text, p_id uuid, p_amount numeric, p_label text, p_cadence text, p_next date,
  p_active boolean default null, p_today date default current_date, p_left int default null,
  p_category text default null, p_auto boolean default null, p_subscription boolean default null,
  p_charged_amount numeric default null, p_charged_currency text default null, p_charged_fixed boolean default false
) returns void
language plpgsql security definer set search_path = public as $$
declare r recurring;
begin
  perform pocket_check(k);
  select * into r from recurring where id = p_id for update;
  if not found then return; end if;
  if p_cadence <> r.cadence or p_next <> (r.anchor_on + pocket_step(r.cadence, r.posted_count))::date then
    update recurring set anchor_on = p_next, posted_count = 0, cadence = p_cadence, total_count = p_left
     where id = p_id;
  else
    update recurring set total_count = case when p_left is null then null else posted_count + p_left end
     where id = p_id;
  end if;
  if p_charged_currency is null and round(p_amount, 2) = r.amount then
    p_charged_amount := r.charged_amount;
    p_charged_currency := r.charged_currency;
    p_charged_fixed := r.charged_fixed;
  elsif nullif(p_charged_currency, '') is null then
    p_charged_amount := null;
    p_charged_currency := null;
    p_charged_fixed := false;
  end if;
  update recurring
     set amount = round(p_amount, 2), label = trim(p_label),
         active = coalesce(p_active, active), auto = coalesce(p_auto, auto),
         category = case when p_category is null then category else nullif(p_category, '') end,
         subscription = coalesce(p_subscription, subscription),
         charged_amount = round(p_charged_amount, 2), charged_currency = p_charged_currency,
         charged_fixed = coalesce(p_charged_fixed, false)
   where id = p_id;
  perform pocket_post_due(p_today);
end $$;

create or replace function public.pocket_recurring_settle(
  k text, p_id uuid, p_amount numeric default null, p_on date default current_date, p_today date default current_date
) returns void
language plpgsql security definer set search_path = public as $$
declare r recurring;
begin
  perform pocket_check(k);
  select * into r from recurring where id = p_id for update;
  if not found or (r.total_count is not null and r.posted_count >= r.total_count) then return; end if;
  insert into transactions (amount, label, occurred_on, recurring_id, category, charged_amount, charged_currency)
  values (round(coalesce(p_amount, r.amount), 2), r.label, coalesce(p_on, p_today), r.id, r.category, r.charged_amount, r.charged_currency);
  update recurring set posted_count = posted_count + 1 where id = p_id;
  perform pocket_post_due(p_today);
end $$;

create or replace function public.pocket_state(k text, p_today date default current_date, p_days int default 30)
returns json
language plpgsql security definer set search_path = public as $$
declare horizon date := p_today + least(greatest(p_days, 1), 400);
begin
  perform pocket_check(k);
  perform pocket_post_due(p_today);
  return json_build_object(
    'subscription_tracking', true,
    'currencies', true,
    'currency', (select currency from currency_state where id = 1),
    'past_currencies', (select past from currency_state where id = 1),
    'transactions', coalesce((
      select json_agg(t order by t.occurred_on desc, t.created_at desc) from transactions t
    ), '[]'::json),
    'recurring', coalesce((
      select json_agg(x order by x.active desc, x.next_on, x.label) from (
        select r.id, r.amount, r.label, r.cadence, r.active, r.auto, r.category, r.subscription,
               r.charged_amount, r.charged_currency, r.charged_fixed,
               (r.anchor_on + pocket_step(r.cadence, r.posted_count))::date as next_on,
               case when r.total_count is null then null else r.total_count - r.posted_count end as remaining,
               (r.total_count = 1) as once
        from recurring r
        where r.total_count is null or r.posted_count < r.total_count
      ) x
    ), '[]'::json),
    -- overdue = due but not confirmed yet (only rules that wait for confirmation)
    'upcoming', coalesce((
      select json_agg(u order by u.due_on, u.label) from (
        select r.id as recurring_id, r.label, r.amount, r.category, r.auto,
               (r.anchor_on + pocket_step(r.cadence, r.posted_count + g))::date as due_on,
               (r.anchor_on + pocket_step(r.cadence, r.posted_count + g))::date <= p_today as overdue
        from recurring r cross join generate_series(0, 60) g
        where r.active
          and (r.total_count is null or r.posted_count + g < r.total_count)
          and (r.anchor_on + pocket_step(r.cadence, r.posted_count + g))::date <= horizon
      ) u
    ), '[]'::json),
    'presets', coalesce((
      select json_agg(p order by p.sort, p.created_at) from presets p
    ), '[]'::json)
  );
end $$;

-- The currency amounts are in right now, so a device that was offline can tell its changes were made in another one.
create function public.pocket_currency(k text) returns text
language plpgsql security definer set search_path = public as $$
begin
  perform pocket_check(k);
  return (select currency from currency_state where id = 1);
end $$;

-- Names the currency without converting anything. p_past is only for moving an existing ledger onto a new server.
create function public.pocket_currency_set(k text, p_currency text, p_past jsonb default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform pocket_check(k);
  if p_past is null and ((select past from currency_state where id = 1) <> '[]'
      or exists (select 1 from transactions where charged_currency is not null)
      or exists (select 1 from recurring where charged_currency is not null)) then
    raise exception 'This ledger already uses more than one currency. Switch currency instead.';
  end if;
  update currency_state set currency = p_currency, past = coalesce(p_past, past) where id = 1;
end $$;

-- Rounds like the apps do, and never down to nothing.
create function public.pocket_convert(p_amount numeric, p_rate numeric, p_decimals int) returns numeric
language sql immutable as $$
  select case when round(p_amount * p_rate, p_decimals) = 0 then sign(p_amount) * power(10::numeric, -p_decimals)
              else round(p_amount * p_rate, p_decimals) end
$$;

-- Moves the whole ledger to another currency in one step. What's recorded keeps what was paid, schedules keep what they're
-- billed in, and buttons are converted. p_adjust: how far the real balance is from the converted one, like a bank's fee.
create function public.pocket_currency_switch(
  k text, p_from text, p_to text, p_rate numeric, p_on date, p_adjust numeric default 0, p_decimals int default 2
) returns void
language plpgsql security definer set search_path = public as $$
declare
  s currency_state;
  converted numeric;
  rounding numeric;
  n bigint;
  biggest uuid;
begin
  perform pocket_check(k);
  if p_from = p_to or p_rate is null or p_rate <= 0 or p_decimals not in (0, 2) then
    raise exception 'That currency switch is not valid.';
  end if;
  select * into s from currency_state where id = 1 for update;
  if coalesce(s.currency, p_from) <> p_from then
    raise exception 'Your account already uses %. Nothing was converted.', s.currency;
  end if;
  lock table transactions, recurring, presets in share row exclusive mode;
  perform pocket_post_due(p_on);
  select coalesce(sum(amount), 0), count(*) into converted, n from transactions;
  converted := case when converted = 0 then 0 else pocket_convert(converted, p_rate, p_decimals) end;

  update transactions set
    amount = case when charged_currency = p_to then charged_amount else pocket_convert(amount, p_rate, p_decimals) end,
    charged_amount = case when charged_currency = p_to then null else coalesce(charged_amount, amount) end,
    charged_currency = case when charged_currency = p_to then null else coalesce(charged_currency, p_from) end;
  update recurring set
    amount = case when charged_currency = p_to then charged_amount else pocket_convert(amount, p_rate, p_decimals) end,
    charged_amount = case when charged_currency = p_to then null else coalesce(charged_amount, amount) end,
    charged_currency = case when charged_currency = p_to then null else coalesce(charged_currency, p_from) end,
    charged_fixed = false;
  update presets set amount = pocket_convert(amount, p_rate, p_decimals) where amount is not null;

  -- Rows round one by one, so they can miss the converted balance by a few cents. The largest estimate absorbs that.
  rounding := converted - (select coalesce(sum(amount), 0) from transactions);
  if rounding <> 0 and abs(rounding) <= n * power(10::numeric, -p_decimals) then
    select id into biggest from transactions
     where charged_currency is not null and abs(amount) > abs(rounding) order by abs(amount) desc, id limit 1;
    if biggest is not null then
      update transactions set amount = amount + rounding where id = biggest;
      rounding := 0;
    end if;
  end if;
  if rounding + coalesce(p_adjust, 0) <> 0 then
    insert into transactions (amount, label, occurred_on, category)
    values (rounding + coalesce(p_adjust, 0), 'Currency switch, ' || p_from || ' to ' || p_to, p_on, 'start');
  end if;
  update currency_state
     set currency = p_to,
         past = past || jsonb_build_array(jsonb_build_object('currency', p_from, 'until', p_on, 'rate', p_rate))
   where id = 1;
end $$;

-- A new exchange rate for something billed in another currency. Does nothing if the price or currency changed meanwhile.
create function public.pocket_recurring_rate(k text, p_id uuid, p_amount numeric, p_charged_amount numeric, p_charged_currency text)
returns void
language plpgsql security definer set search_path = public as $$
begin
  perform pocket_check(k);
  update recurring set amount = round(p_amount, 2)
   where id = p_id and not charged_fixed and charged_currency = p_charged_currency and charged_amount = round(p_charged_amount, 2);
end $$;

revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function
  public.pocket_list(text),
  public.pocket_balance(text),
  public.pocket_delete(text, uuid),
  public.pocket_recurring_delete(text, uuid),
  public.pocket_state(text, date, int),
  public.pocket_add(text, numeric, text, date, text, numeric, text),
  public.pocket_update(text, uuid, numeric, text, date, text, numeric, text),
  public.pocket_recurring_add(text, numeric, text, text, date, date, int, text, boolean, boolean, numeric, text, boolean),
  public.pocket_recurring_update(text, uuid, numeric, text, text, date, boolean, date, int, text, boolean, boolean, numeric, text, boolean),
  public.pocket_recurring_settle(text, uuid, numeric, date, date),
  public.pocket_recurring_skip(text, uuid),
  public.pocket_recurring_set_active(text, uuid, boolean, date),
  public.pocket_recurring_rate(text, uuid, numeric, numeric, text),
  public.pocket_subscription_set(text, uuid, boolean),
  public.pocket_preset_save(text, text, int, numeric, text, uuid),
  public.pocket_preset_delete(text, uuid),
  public.pocket_currency(text),
  public.pocket_currency_set(text, text, jsonb),
  public.pocket_currency_switch(text, text, text, numeric, date, numeric, int),
  public.pocket_pair_start(text),
  public.pocket_pair_finish(text, text),
  public.pocket_devices(text),
  public.pocket_device_remove(text, uuid),
  public.pocket_setup(text),
  public.pocket_ping()
to anon;
notify pgrst, 'reload schema';
