-- =====================================================================
--  Kingdoms of Honor – Datenbank (Supabase / PostgreSQL)
--  Einmal komplett im Supabase SQL-Editor ausführen.
--  Die Datei kann gefahrlos mehrmals ausgeführt werden.
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------
-- Profile (ein Eintrag pro Spieler, wird bei der Registrierung angelegt)
-- ---------------------------------------------------------------------
create table if not exists public.profiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  username    text not null check (char_length(username) between 3 and 20),
  hero_name   text,
  cls         text,
  lvl         int  not null default 1,
  power       int  not null default 0,
  arena_pts   int  not null default 100,
  arena_w     int  not null default 0,
  arena_l     int  not null default 0,
  arena_cd    timestamptz not null default 'epoch',
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create unique index if not exists profiles_username_ci on public.profiles (lower(username));
create index if not exists profiles_pts on public.profiles (arena_pts desc, power desc);

-- Profil automatisch anlegen, sobald sich jemand registriert
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_name text;
begin
  v_name := left(coalesce(nullif(trim(new.raw_user_meta_data->>'username'), ''), 'Spieler'), 20);
  if char_length(v_name) < 3 then v_name := 'Spieler'; end if;
  -- Namen eindeutig machen, falls er (z. B. gleichzeitig) doch vergeben wurde
  while exists (select 1 from public.profiles where lower(username) = lower(v_name)) loop
    v_name := left(v_name, 15) || floor(random() * 90000 + 10000)::int;
  end loop;
  insert into public.profiles (id, username) values (new.id, v_name);
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- Ist ein Spielername noch frei? (darf auch ohne Anmeldung gefragt werden)
create or replace function public.username_free(p_name text)
returns boolean language sql stable security definer set search_path = public as $$
  select not exists (select 1 from public.profiles where lower(username) = lower(trim(p_name)));
$$;

-- Spielerwerte aus dem Spiel übernehmen (Stufe, Kampfkraft, Klasse, Heldenname)
create or replace function public.sync_profile(p_hero text, p_cls text, p_lvl int, p_power int)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not_logged_in'; end if;
  update public.profiles
     set hero_name = left(p_hero, 40),
         cls = left(p_cls, 20),
         lvl = least(greatest(coalesce(p_lvl, 1), 1), 250),
         power = least(greatest(coalesce(p_power, 0), 0), 100000000),
         updated_at = now()
   where id = auth.uid();
end $$;

-- ---------------------------------------------------------------------
-- Spielstände
-- ---------------------------------------------------------------------
create table if not exists public.saves (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  data       jsonb not null,
  updated_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- Allianzen
-- ---------------------------------------------------------------------
create table if not exists public.alliances (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (char_length(name) between 3 and 20),
  logo        jsonb not null default '{}'::jsonb,
  title       text not null default '',
  description text not null default '',
  leader      uuid references public.profiles(id) on delete set null,
  apts        int not null default 100,
  aw          int not null default 0,
  al          int not null default 0,
  acd         timestamptz not null default 'epoch',
  created_at  timestamptz not null default now()
);
create unique index if not exists alliances_name_ci on public.alliances (lower(name));

create table if not exists public.alliance_members (
  user_id     uuid primary key references public.profiles(id) on delete cascade,
  alliance_id uuid not null references public.alliances(id) on delete cascade,
  role        text not null default 'Mitglied',
  signed      boolean not null default false,
  joined_at   timestamptz not null default now()
);
create index if not exists alliance_members_aid on public.alliance_members (alliance_id);

create table if not exists public.alliance_chat (
  id          bigint generated always as identity primary key,
  alliance_id uuid not null references public.alliances(id) on delete cascade,
  user_id     uuid references public.profiles(id) on delete set null,
  username    text not null,
  msg         text not null check (char_length(msg) between 1 and 300),
  sys         boolean not null default false,
  created_at  timestamptz not null default now()
);
create index if not exists alliance_chat_aid on public.alliance_chat (alliance_id, created_at desc);

create or replace function public.my_alliance()
returns uuid language sql stable security definer set search_path = public as $$
  select alliance_id from public.alliance_members where user_id = auth.uid();
$$;

-- ---------------------------------------------------------------------
-- Ranglisten (Ansichten)
-- ---------------------------------------------------------------------
create or replace view public.arena_ranking with (security_invoker = on) as
  select p.id, p.username, p.hero_name, p.cls, p.lvl, p.power, p.arena_pts, p.arena_w, p.arena_l, p.arena_cd,
         a.name as alliance_name,
         row_number() over (order by p.arena_pts desc, p.power desc, p.created_at) as rank
    from public.profiles p
    left join public.alliance_members m on m.user_id = p.id
    left join public.alliances a on a.id = m.alliance_id;

create or replace view public.alliance_member_list with (security_invoker = on) as
  select m.alliance_id, m.user_id, m.role, m.signed, m.joined_at, p.username, p.lvl, p.cls, p.power
    from public.alliance_members m join public.profiles p on p.id = m.user_id;

create or replace view public.alliance_overview with (security_invoker = on) as
  select a.id, a.name, a.logo, a.title, a.description, a.apts, a.aw, a.al, a.created_at,
         count(m.user_id)::int as members,
         count(m.user_id) filter (where m.signed)::int as signed,
         coalesce(sum(p.power) filter (where m.signed), 0)::bigint as signed_power,
         coalesce(round(avg(p.lvl)), 1)::int as avg_lvl,
         row_number() over (order by a.apts desc, coalesce(sum(p.power) filter (where m.signed), 0) desc, a.created_at) as rank
    from public.alliances a
    left join public.alliance_members m on m.alliance_id = a.id
    left join public.profiles p on p.id = m.user_id
   group by a.id;

-- ---------------------------------------------------------------------
-- Punkteregeln (gleich für Einzel- und Allianzkämpfe)
--  Rang 1 = bester Platz, stärker/schwächer = Kampfkraft
--   • Schwächerer besiegt Stärkeren:                 Sieger +15, Verlierer −10
--   • Stärkerer besiegt Schwächeren mit besserem Rang: Sieger +15, Verlierer −5
--   • Stärkerer besiegt Schwächeren ≥10 Ränge tiefer:  keine Änderung
--   • Stärkerer besiegt sonst einen Schwächeren:      Sieger 0,   Verlierer −3
-- ---------------------------------------------------------------------
create or replace function public.arena_points(w_pow bigint, w_rank bigint, l_pow bigint, l_rank bigint)
returns int[] language sql immutable as $$
  select case
    when w_pow < l_pow then array[15, -10]
    when l_rank < w_rank then array[15, -5]
    when l_rank - w_rank >= 10 then array[0, 0]
    else array[0, -3] end;
$$;

create or replace function public.pvp_chance(a bigint, b bigint)
returns double precision language sql immutable as $$
  select least(0.97, greatest(0.03,
    power(greatest(a,1)::float, 2.2) / (power(greatest(a,1)::float, 2.2) + power(greatest(b,1)::float, 2.2))));
$$;

-- ---------------------------------------------------------------------
-- Arena: Spieler greift Spieler an (5 Minuten Abklingzeit)
-- ---------------------------------------------------------------------
create table if not exists public.arena_log (
  id bigint generated always as identity primary key,
  attacker uuid references public.profiles(id) on delete cascade,
  defender uuid references public.profiles(id) on delete cascade,
  attacker_won boolean not null,
  att_delta int not null, def_delta int not null,
  created_at timestamptz not null default now()
);

create or replace function public.arena_attack(p_def uuid)
returns json language plpgsql security definer set search_path = public as $$
declare
  me public.profiles; op public.profiles;
  my_rank bigint; op_rank bigint; ch float; won boolean; pts int[]; d_me int; d_op int;
begin
  if auth.uid() is null then raise exception 'not_logged_in'; end if;
  if exists (select 1 from public.profiles where id = auth.uid() and banned_until > now()) then raise exception 'banned'; end if;
  if p_def = auth.uid() then raise exception 'self'; end if;
  -- feste Sperrreihenfolge gegen Deadlocks
  perform 1 from public.profiles where id in (auth.uid(), p_def) order by id for update;
  select * into me from public.profiles where id = auth.uid();
  select * into op from public.profiles where id = p_def;
  if op.id is null then raise exception 'not_available'; end if;
  if me.arena_cd > now() then raise exception 'cooldown'; end if;
  select rank into my_rank from public.arena_ranking where id = me.id;
  select rank into op_rank from public.arena_ranking where id = op.id;
  ch  := public.pvp_chance(me.power, op.power);
  won := random() < ch;
  if won then
    pts := public.arena_points(me.power, my_rank, op.power, op_rank); d_me := pts[1]; d_op := pts[2];
  else
    pts := public.arena_points(op.power, op_rank, me.power, my_rank); d_op := pts[1]; d_me := pts[2];
  end if;
  update public.profiles set arena_pts = greatest(0, arena_pts + d_me), arena_cd = now() + interval '5 minutes',
         arena_w = arena_w + (case when won then 1 else 0 end), arena_l = arena_l + (case when won then 0 else 1 end)
   where id = me.id;
  update public.profiles set arena_pts = greatest(0, arena_pts + d_op) where id = op.id;
  insert into public.arena_log (attacker, defender, attacker_won, att_delta, def_delta) values (me.id, op.id, won, d_me, d_op);
  return json_build_object('win', won, 'my', d_me, 'op', d_op, 'opp', op.username, 'chance', ch);
end $$;

-- ---------------------------------------------------------------------
-- Allianz-Funktionen
-- ---------------------------------------------------------------------
create or replace function public.alliance_create(p_name text, p_logo jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_user text;
begin
  if auth.uid() is null then raise exception 'not_logged_in'; end if;
  if exists (select 1 from public.alliance_members where user_id = auth.uid()) then raise exception 'already_member'; end if;
  p_name := trim(p_name);
  if char_length(p_name) < 3 or char_length(p_name) > 20 then raise exception 'Der Name muss 3–20 Zeichen lang sein.'; end if;
  if exists (select 1 from public.alliances where lower(name) = lower(p_name)) then raise exception 'name_taken'; end if;
  select username into v_user from public.profiles where id = auth.uid();
  insert into public.alliances (name, logo, title, leader) values (p_name, coalesce(p_logo, '{}'::jsonb), 'Willkommen bei ' || p_name || '!', auth.uid())
    returning id into v_id;
  insert into public.alliance_members (user_id, alliance_id, role) values (auth.uid(), v_id, 'Leiter');
  insert into public.alliance_chat (alliance_id, user_id, username, msg, sys) values (v_id, null, v_user, v_user || ' hat die Allianz „' || p_name || '“ gegründet.', true);
  return v_id;
end $$;

create or replace function public.alliance_join(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v_user text; v_cnt int;
begin
  if auth.uid() is null then raise exception 'not_logged_in'; end if;
  if exists (select 1 from public.alliance_members where user_id = auth.uid()) then raise exception 'already_member'; end if;
  perform 1 from public.alliances where id = p_id for update;
  if not found then raise exception 'not_available'; end if;
  select count(*) into v_cnt from public.alliance_members where alliance_id = p_id;
  if v_cnt >= 30 then raise exception 'alliance_full'; end if;
  select username into v_user from public.profiles where id = auth.uid();
  insert into public.alliance_members (user_id, alliance_id) values (auth.uid(), p_id);
  insert into public.alliance_chat (alliance_id, user_id, username, msg, sys) values (p_id, null, v_user, v_user || ' ist der Allianz beigetreten.', true);
end $$;

create or replace function public.alliance_leave()
returns void language plpgsql security definer set search_path = public as $$
declare v_aid uuid; v_user text; v_lead uuid; v_next uuid;
begin
  if auth.uid() is null then raise exception 'not_logged_in'; end if;
  select alliance_id into v_aid from public.alliance_members where user_id = auth.uid();
  if v_aid is null then return; end if;
  select username into v_user from public.profiles where id = auth.uid();
  select leader into v_lead from public.alliances where id = v_aid for update;
  delete from public.alliance_members where user_id = auth.uid();
  if v_lead = auth.uid() then
    select user_id into v_next from public.alliance_members where alliance_id = v_aid order by (role = 'Offizier') desc, joined_at limit 1;
    if v_next is null then
      delete from public.alliances where id = v_aid;   -- letzter Spieler: Allianz auflösen
      return;
    end if;
    update public.alliances set leader = v_next where id = v_aid;
    update public.alliance_members set role = 'Leiter' where user_id = v_next;
  end if;
  insert into public.alliance_chat (alliance_id, user_id, username, msg, sys) values (v_aid, null, v_user, v_user || ' hat die Allianz verlassen.', true);
end $$;

create or replace function public.alliance_update_info(p_title text, p_desc text)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.alliances set title = left(coalesce(p_title, ''), 60), description = left(coalesce(p_desc, ''), 1000)
   where id = public.my_alliance() and leader = auth.uid();
  if not found then raise exception 'not_leader'; end if;
end $$;

create or replace function public.alliance_sign(p_on boolean)
returns void language sql security definer set search_path = public as $$
  update public.alliance_members set signed = coalesce(p_on, false) where user_id = auth.uid();
$$;

create or replace function public.alliance_send(p_msg text)
returns void language plpgsql security definer set search_path = public as $$
declare v_aid uuid := public.my_alliance(); v_user text;
begin
  if v_aid is null then raise exception 'Du bist in keiner Allianz.'; end if;
  if exists (select 1 from public.profiles where id = auth.uid() and (banned_until > now() or muted_until > now())) then raise exception 'muted'; end if;
  p_msg := left(trim(p_msg), 300);
  if p_msg = '' then return; end if;
  -- einfacher Spam-Schutz: höchstens 5 Nachrichten in 10 Sekunden
  if (select count(*) from public.alliance_chat where user_id = auth.uid() and created_at > now() - interval '10 seconds') >= 5 then
    raise exception 'Bitte nicht so schnell schreiben.';
  end if;
  select username into v_user from public.profiles where id = auth.uid();
  insert into public.alliance_chat (alliance_id, user_id, username, msg) values (v_aid, auth.uid(), v_user, p_msg);
end $$;

-- Allianzkampf: schwächste Angemeldete zuerst, Verlierer scheidet aus,
-- der Nächststärkere rückt nach, bis eine Seite niemanden mehr hat.
create or replace function public.alliance_war(p_opp uuid)
returns json language plpgsql security definer set search_path = public as $$
declare
  v_aid uuid := public.my_alliance(); a public.alliances; b public.alliances;
  ra record; rb record; aa uuid[]; ap bigint[]; an text[]; ba uuid[]; bp bigint[]; bn text[];
  i int := 1; j int := 1; won boolean; duels jsonb := '[]'::jsonb;
  sa bigint; sb bigint; rka bigint; rkb bigint; pts int[]; d_a int; d_b int;
begin
  if v_aid is null then raise exception 'Du bist in keiner Allianz.'; end if;
  if v_aid = p_opp then raise exception 'self'; end if;
  perform 1 from public.alliances where id in (v_aid, p_opp) order by id for update;
  select * into a from public.alliances where id = v_aid;
  select * into b from public.alliances where id = p_opp;
  if b.id is null then raise exception 'not_available'; end if;
  if a.leader is distinct from auth.uid() then raise exception 'not_leader'; end if;
  if a.acd > now() then raise exception 'cooldown'; end if;
  select array_agg(p.id order by p.power, p.id), array_agg(p.power::bigint order by p.power, p.id), array_agg(p.username order by p.power, p.id)
    into aa, ap, an from public.alliance_members m join public.profiles p on p.id = m.user_id where m.alliance_id = v_aid and m.signed;
  select array_agg(p.id order by p.power, p.id), array_agg(p.power::bigint order by p.power, p.id), array_agg(p.username order by p.power, p.id)
    into ba, bp, bn from public.alliance_members m join public.profiles p on p.id = m.user_id where m.alliance_id = p_opp and m.signed;
  if aa is null then raise exception 'no_fighters'; end if;
  if ba is null then raise exception 'opp_no_fighters'; end if;
  while i <= array_length(aa, 1) and j <= array_length(ba, 1) loop
    won := random() < public.pvp_chance(ap[i], bp[j]);
    duels := duels || jsonb_build_object('a', an[i], 'b', bn[j], 'w', case when won then 'a' else 'b' end);
    if won then j := j + 1; else i := i + 1; end if;
  end loop;
  won := j > array_length(ba, 1);
  sa := (select sum(x) from unnest(ap) x); sb := (select sum(x) from unnest(bp) x);
  select rank into rka from public.alliance_overview where id = a.id;
  select rank into rkb from public.alliance_overview where id = b.id;
  if won then pts := public.arena_points(sa, rka, sb, rkb); d_a := pts[1]; d_b := pts[2];
  else pts := public.arena_points(sb, rkb, sa, rka); d_b := pts[1]; d_a := pts[2]; end if;
  update public.alliances set apts = greatest(0, apts + d_a), acd = now() + interval '5 minutes',
         aw = aw + (case when won then 1 else 0 end), al = al + (case when won then 0 else 1 end) where id = a.id;
  update public.alliances set apts = greatest(0, apts + d_b) where id = b.id;
  insert into public.alliance_chat (alliance_id, user_id, username, msg, sys) values
    (a.id, null, '', (case when won then 'Sieg' else 'Niederlage' end) || ' im Allianzkampf gegen „' || b.name || '“ (' || (case when d_a > 0 then '+' else '' end) || d_a || ' Punkte).', true),
    (b.id, null, '', '„' || a.name || '“ hat uns herausgefordert: ' || (case when won then 'Niederlage' else 'Sieg' end) || ' (' || (case when d_b > 0 then '+' else '' end) || d_b || ' Punkte).', true);
  return json_build_object('win', won, 'my', d_a, 'op', d_b, 'opp', b.name, 'duels', duels);
end $$;

-- ---------------------------------------------------------------------
-- Auktionshaus
-- ---------------------------------------------------------------------
create table if not exists public.ah_listings (
  id          uuid primary key default gen_random_uuid(),
  seller      uuid not null references public.profiles(id) on delete cascade,
  seller_name text not null,
  item        jsonb not null,
  name        text not null,
  slot        text not null,
  base        text,
  cls         text,
  ilvl        int not null,
  rar_key     text not null,
  price       bigint not null check (price between 1 and 99999999),
  pct         int not null,
  hours       int not null,
  status      text not null default 'active' check (status in ('active','sold','returned','marketsold')),
  buyer       uuid references public.profiles(id) on delete set null,
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null,
  sold_at     timestamptz
);
create index if not exists ah_active on public.ah_listings (status, expires_at);
create index if not exists ah_seller on public.ah_listings (seller, created_at desc);
create index if not exists ah_filter on public.ah_listings (slot, rar_key, ilvl);

create table if not exists public.ah_payouts (
  id         bigint generated always as identity primary key,
  seller     uuid not null references public.profiles(id) on delete cascade,
  listing    uuid references public.ah_listings(id) on delete set null,
  item_name  text,
  amount     bigint not null,
  claimed    boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists ah_payouts_open on public.ah_payouts (seller) where not claimed;

create or replace function public.ah_create(p_item jsonb, p_price bigint, p_hours int, p_rar_key text)
returns json language plpgsql security definer set search_path = public as $$
declare v_pct int; v_user text; r public.ah_listings;
begin
  if auth.uid() is null then raise exception 'not_logged_in'; end if;
  if exists (select 1 from public.profiles where id = auth.uid() and banned_until > now()) then raise exception 'banned'; end if;
  v_pct := case p_hours when 6 then 98 when 12 then 96 when 24 then 93 else null end;
  if v_pct is null then raise exception 'bad_hours'; end if;
  if p_price is null or p_price < 1 or p_price > 99999999 then raise exception 'bad_price'; end if;
  if p_item is null or p_item->>'slot' is null or p_item->>'slot' = 'meal' then raise exception 'Dieser Gegenstand kann nicht versteigert werden.'; end if;
  if (select count(*) from public.ah_listings where seller = auth.uid() and status = 'active') >= 30 then
    raise exception 'Du hast bereits 30 aktive Angebote.';
  end if;
  select username into v_user from public.profiles where id = auth.uid();
  insert into public.ah_listings (seller, seller_name, item, name, slot, base, cls, ilvl, rar_key, price, pct, hours, expires_at)
  values (auth.uid(), v_user, p_item, left(coalesce(p_item->>'name', '?'), 80), p_item->>'slot', p_item->>'base', p_item->>'cls',
          coalesce((p_item->>'ilvl')::int, 1), left(coalesce(p_rar_key, '0'), 8), p_price, v_pct, p_hours, now() + make_interval(hours => p_hours))
  returning * into r;
  return row_to_json(r);
end $$;

create or replace function public.ah_buy(p_id uuid)
returns json language plpgsql security definer set search_path = public as $$
declare r public.ah_listings;
begin
  if auth.uid() is null then raise exception 'not_logged_in'; end if;
  if exists (select 1 from public.profiles where id = auth.uid() and banned_until > now()) then raise exception 'banned'; end if;
  select * into r from public.ah_listings where id = p_id for update;
  if r.id is null or r.status <> 'active' or r.expires_at <= now() then raise exception 'not_available'; end if;
  if r.seller = auth.uid() then raise exception 'own_listing'; end if;
  update public.ah_listings set status = 'sold', buyer = auth.uid(), sold_at = now() where id = p_id;
  insert into public.ah_payouts (seller, listing, item_name, amount) values (r.seller, r.id, r.name, floor(r.price * r.pct / 100.0));
  return json_build_object('item', r.item, 'price', r.price);
end $$;

create or replace function public.ah_take_back(p_id uuid, p_market boolean)
returns json language plpgsql security definer set search_path = public as $$
declare r public.ah_listings;
begin
  if auth.uid() is null then raise exception 'not_logged_in'; end if;
  select * into r from public.ah_listings where id = p_id and seller = auth.uid() for update;
  if r.id is null or r.status <> 'active' then raise exception 'not_available'; end if;
  if r.expires_at > now() then raise exception 'not_expired'; end if;
  update public.ah_listings set status = case when p_market then 'marketsold' else 'returned' end where id = p_id;
  return json_build_object('item', r.item);
end $$;

create or replace function public.ah_collect()
returns json language plpgsql security definer set search_path = public as $$
declare res json;
begin
  if auth.uid() is null then raise exception 'not_logged_in'; end if;
  with c as (
    update public.ah_payouts set claimed = true where seller = auth.uid() and not claimed returning item_name, amount
  ) select coalesce(json_agg(json_build_object('name', item_name, 'amount', amount)), '[]'::json) into res from c;
  return res;
end $$;

-- ---------------------------------------------------------------------
-- Zugriffsrechte (Row Level Security)
-- Alles, was etwas verändert, läuft über die Funktionen oben.
-- ---------------------------------------------------------------------
alter table public.profiles         enable row level security;
alter table public.saves            enable row level security;
alter table public.alliances        enable row level security;
alter table public.alliance_members enable row level security;
alter table public.alliance_chat    enable row level security;
alter table public.arena_log        enable row level security;
alter table public.ah_listings      enable row level security;
alter table public.ah_payouts       enable row level security;

drop policy if exists "profiles lesen" on public.profiles;
create policy "profiles lesen" on public.profiles for select to authenticated using (true);

drop policy if exists "eigener Spielstand" on public.saves;
create policy "eigener Spielstand" on public.saves for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "allianzen lesen" on public.alliances;
create policy "allianzen lesen" on public.alliances for select to authenticated using (true);

drop policy if exists "mitglieder lesen" on public.alliance_members;
create policy "mitglieder lesen" on public.alliance_members for select to authenticated using (true);

drop policy if exists "chat der eigenen allianz" on public.alliance_chat;
create policy "chat der eigenen allianz" on public.alliance_chat for select to authenticated
  using (alliance_id = public.my_alliance());

drop policy if exists "eigene arenakämpfe" on public.arena_log;
create policy "eigene arenakämpfe" on public.arena_log for select to authenticated
  using (attacker = auth.uid() or defender = auth.uid());

drop policy if exists "angebote lesen" on public.ah_listings;
create policy "angebote lesen" on public.ah_listings for select to authenticated
  using (status = 'active' or seller = auth.uid() or buyer = auth.uid());

drop policy if exists "eigene auszahlungen" on public.ah_payouts;
create policy "eigene auszahlungen" on public.ah_payouts for select to authenticated using (seller = auth.uid());

-- Funktionen nur für angemeldete Spieler (username_free auch für Gäste)
revoke execute on all functions in schema public from public, anon;
grant execute on function public.username_free(text) to anon, authenticated;
grant execute on function public.sync_profile(text, text, int, int) to authenticated;
grant execute on function public.my_alliance() to authenticated;
grant execute on function public.arena_attack(uuid) to authenticated;
grant execute on function public.alliance_create(text, jsonb) to authenticated;
grant execute on function public.alliance_join(uuid) to authenticated;
grant execute on function public.alliance_leave() to authenticated;
grant execute on function public.alliance_update_info(text, text) to authenticated;
grant execute on function public.alliance_sign(boolean) to authenticated;
grant execute on function public.alliance_send(text) to authenticated;
grant execute on function public.alliance_war(uuid) to authenticated;
grant execute on function public.ah_create(jsonb, bigint, int, text) to authenticated;
grant execute on function public.ah_buy(uuid) to authenticated;
grant execute on function public.ah_take_back(uuid, boolean) to authenticated;
grant execute on function public.ah_collect() to authenticated;
grant execute on function public.arena_points(bigint, bigint, bigint, bigint) to authenticated;
grant execute on function public.pvp_chance(bigint, bigint) to authenticated;

grant select on public.arena_ranking, public.alliance_member_list, public.alliance_overview to authenticated;


-- =====================================================================
--  ADMIN & MODERATION
--  Dich selbst zum Admin machen (einmal im SQL Editor ausführen):
--    update public.profiles set role = 'admin' where lower(username) = lower('DEIN_SPIELERNAME');
--  Moderator ernennen geht danach direkt im Adminpanel im Spiel.
-- =====================================================================
alter table public.profiles add column if not exists role text not null default 'player';
alter table public.profiles add column if not exists banned_until timestamptz;
alter table public.profiles add column if not exists ban_reason text;
alter table public.profiles add column if not exists muted_until timestamptz;
alter table public.profiles add column if not exists must_rename boolean not null default false;
alter table public.profiles add column if not exists warnings int not null default 0;
do $$ begin
  alter table public.profiles add constraint profiles_role_chk check (role in ('player','moderator','admin'));
exception when duplicate_object then null; end $$;

create table if not exists public.admin_log (
  id bigint generated always as identity primary key,
  actor uuid references public.profiles(id) on delete set null,
  actor_name text,
  target uuid references public.profiles(id) on delete set null,
  target_name text,
  action text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create table if not exists public.player_messages (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('warning','rename','info','ban','broadcast','grant')),
  text text not null,
  from_name text,
  read boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists player_messages_open on public.player_messages (user_id) where not read;
create table if not exists public.admin_grants (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  payload jsonb not null,
  reason text,
  applied boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists admin_grants_open on public.admin_grants (user_id) where not applied;

alter table public.admin_log enable row level security;
alter table public.player_messages enable row level security;
alter table public.admin_grants enable row level security;
drop policy if exists "eigene nachrichten" on public.player_messages;
create policy "eigene nachrichten" on public.player_messages for select to authenticated using (user_id = auth.uid());
drop policy if exists "eigene gutschriften" on public.admin_grants;
create policy "eigene gutschriften" on public.admin_grants for select to authenticated using (user_id = auth.uid());

-- Hilfsfunktionen
create or replace function public.my_role() returns text
language sql stable security definer set search_path = public as $$
  select coalesce((select role from public.profiles where id = auth.uid()), 'player');
$$;
create or replace function public.is_banned() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select banned_until > now() from public.profiles where id = auth.uid()), false);
$$;
create or replace function public.assert_active() returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'not_logged_in'; end if;
  if public.is_banned() then raise exception 'banned'; end if;
end $$;
create or replace function public.assert_staff(p_min text) returns public.profiles
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles;
begin
  select * into me from public.profiles where id = auth.uid();
  if me.id is null then raise exception 'not_logged_in'; end if;
  if p_min = 'admin' and me.role <> 'admin' then raise exception 'no_permission'; end if;
  if p_min = 'moderator' and me.role not in ('admin','moderator') then raise exception 'no_permission'; end if;
  return me;
end $$;
-- Moderatoren dürfen nur normale Spieler bearbeiten, Admins alle außer sich selbst bei Sperren
create or replace function public.staff_target(p_target uuid, p_min text) returns json
language plpgsql security definer set search_path = public as $$
declare me public.profiles; t public.profiles;
begin
  me := public.assert_staff(p_min);
  select * into t from public.profiles where id = p_target;
  if t.id is null then raise exception 'not_available'; end if;
  if me.role = 'moderator' and t.role <> 'player' then raise exception 'no_permission'; end if;
  return json_build_object('me_id', me.id, 'me_name', me.username, 'me_role', me.role, 't_name', t.username, 't_role', t.role);
end $$;
create or replace function public.log_action(p_target uuid, p_action text, p_details jsonb) returns void
language sql security definer set search_path = public as $$
  insert into public.admin_log (actor, actor_name, target, target_name, action, details)
  values (auth.uid(), (select username from public.profiles where id = auth.uid()), p_target,
          (select username from public.profiles where id = p_target), p_action, coalesce(p_details, '{}'::jsonb));
$$;

-- Spielerliste für das Panel
create or replace function public.admin_players(p_search text default '', p_limit int default 100)
returns table (id uuid, username text, email text, role text, lvl int, power int, arena_pts int, warnings int,
               banned_until timestamptz, ban_reason text, muted_until timestamptz, must_rename boolean,
               alliance_name text, created_at timestamptz, last_seen timestamptz)
language plpgsql security definer set search_path = public as $$
declare me public.profiles := public.assert_staff('moderator');
begin
  return query
    select p.id, p.username, case when me.role = 'admin' then u.email::text else null end, p.role, p.lvl, p.power, p.arena_pts,
           p.warnings, p.banned_until, p.ban_reason, p.muted_until, p.must_rename, a.name, p.created_at, p.updated_at
      from public.profiles p
      left join auth.users u on u.id = p.id
      left join public.alliance_members m on m.user_id = p.id
      left join public.alliances a on a.id = m.alliance_id
     where coalesce(p_search, '') = '' or p.username ilike '%' || p_search || '%'
        or (me.role = 'admin' and u.email ilike '%' || p_search || '%')
     order by p.updated_at desc
     limit least(greatest(coalesce(p_limit, 100), 1), 500);
end $$;

-- Spielstand-Übersicht (nur Admin)
create or replace function public.admin_save_summary(p_target uuid) returns json
language plpgsql security definer set search_path = public as $$
declare d jsonb;
begin
  perform public.assert_staff('admin');
  select data into d from public.saves where user_id = p_target;
  if d is null then return null; end if;
  return json_build_object('res', d->'res', 'aether', d->'aether', 'castle', d#>'{b,castle}', 'heroes', jsonb_array_length(coalesce(d->'heroes','[]'::jsonb)),
    'main', (select jsonb_build_object('name', h->>'name', 'lvl', h->'lvl', 'cls', h->>'cls') from jsonb_array_elements(d->'heroes') h where (h->>'main')::boolean limit 1),
    'lastTick', d->'lastTick');
end $$;

-- Verwarnen (Moderator)
create or replace function public.admin_warn(p_target uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare c json := public.staff_target(p_target, 'moderator');
begin
  if coalesce(trim(p_reason), '') = '' then raise exception 'Bitte einen Grund angeben.'; end if;
  update public.profiles set warnings = warnings + 1 where id = p_target;
  insert into public.player_messages (user_id, kind, text, from_name) values (p_target, 'warning', left(p_reason, 500), c->>'me_name');
  perform public.log_action(p_target, 'Verwarnung', jsonb_build_object('grund', p_reason));
end $$;

-- Namensänderung anfordern (Moderator)
create or replace function public.admin_request_rename(p_target uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare c json := public.staff_target(p_target, 'moderator');
begin
  update public.profiles set must_rename = true where id = p_target;
  insert into public.player_messages (user_id, kind, text, from_name)
    values (p_target, 'rename', coalesce(nullif(left(p_reason, 500), ''), 'Dein Spielername verstößt gegen die Regeln.'), c->>'me_name');
  perform public.log_action(p_target, 'Umbenennung gefordert', jsonb_build_object('grund', p_reason));
end $$;

-- Spieler benennt sich selbst um (nach Aufforderung)
create or replace function public.rename_self(p_name text) returns void
language plpgsql security definer set search_path = public as $$
declare old text;
begin
  if auth.uid() is null then raise exception 'not_logged_in'; end if;
  p_name := trim(p_name);
  if p_name !~ '^[A-Za-zÀ-ÿ0-9 _\-]{3,20}$' then raise exception 'Der Spielername muss 3–20 Zeichen lang sein.'; end if;
  if exists (select 1 from public.profiles where lower(username) = lower(p_name) and id <> auth.uid()) then raise exception 'username_taken'; end if;
  select username into old from public.profiles where id = auth.uid();
  if not (select must_rename from public.profiles where id = auth.uid()) then raise exception 'no_permission'; end if;
  update public.profiles set username = p_name, must_rename = false where id = auth.uid();
  insert into public.admin_log (actor, actor_name, target, target_name, action, details)
    values (auth.uid(), p_name, auth.uid(), p_name, 'Selbst umbenannt', jsonb_build_object('alt', old, 'neu', p_name));
end $$;

-- Name direkt ändern (Admin)
create or replace function public.admin_rename(p_target uuid, p_name text) returns void
language plpgsql security definer set search_path = public as $$
declare c json := public.staff_target(p_target, 'admin');
begin
  p_name := trim(p_name);
  if p_name !~ '^[A-Za-zÀ-ÿ0-9 _\-]{3,20}$' then raise exception 'Der Spielername muss 3–20 Zeichen lang sein.'; end if;
  if exists (select 1 from public.profiles where lower(username) = lower(p_name) and id <> p_target) then raise exception 'username_taken'; end if;
  update public.profiles set username = p_name, must_rename = false where id = p_target;
  insert into public.player_messages (user_id, kind, text, from_name) values (p_target, 'info', 'Dein Spielername wurde in „' || p_name || '“ geändert.', c->>'me_name');
  perform public.log_action(p_target, 'Name geändert', jsonb_build_object('alt', c->>'t_name', 'neu', p_name));
end $$;

-- Stummschalten im Chat (Moderator), 0 = aufheben
create or replace function public.admin_mute(p_target uuid, p_minutes int, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare c json := public.staff_target(p_target, 'moderator');
begin
  update public.profiles set muted_until = case when coalesce(p_minutes, 0) <= 0 then null else now() + make_interval(mins => least(p_minutes, 525600)) end where id = p_target;
  if coalesce(p_minutes, 0) > 0 then
    insert into public.player_messages (user_id, kind, text, from_name)
      values (p_target, 'warning', 'Du wurdest für ' || p_minutes || ' Minuten im Chat stummgeschaltet. Grund: ' || coalesce(nullif(p_reason, ''), '–'), c->>'me_name');
  end if;
  perform public.log_action(p_target, case when coalesce(p_minutes, 0) > 0 then 'Stummgeschaltet' else 'Stummschaltung aufgehoben' end,
    jsonb_build_object('minuten', p_minutes, 'grund', p_reason));
end $$;

-- Sperren: Moderatoren max. 7 Tage, Admins auch dauerhaft (p_hours = null)
create or replace function public.admin_ban(p_target uuid, p_hours int, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare c json := public.staff_target(p_target, 'moderator');
begin
  if p_target = auth.uid() then raise exception 'Du kannst dich nicht selbst sperren.'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'Bitte einen Grund angeben.'; end if;
  if c->>'me_role' = 'moderator' and (p_hours is null or p_hours > 168) then raise exception 'Moderatoren dürfen höchstens 7 Tage sperren.'; end if;
  update public.profiles set banned_until = case when p_hours is null then 'infinity'::timestamptz else now() + make_interval(hours => greatest(p_hours, 1)) end,
         ban_reason = left(p_reason, 500) where id = p_target;
  perform public.log_action(p_target, 'Gesperrt', jsonb_build_object('stunden', coalesce(p_hours::text, 'dauerhaft'), 'grund', p_reason));
end $$;

create or replace function public.admin_unban(p_target uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c json := public.staff_target(p_target, 'moderator');
begin
  if c->>'me_role' = 'moderator' and (select banned_until = 'infinity'::timestamptz from public.profiles where id = p_target) then
    raise exception 'Dauerhafte Sperren kann nur ein Admin aufheben.';
  end if;
  update public.profiles set banned_until = null, ban_reason = null where id = p_target;
  perform public.log_action(p_target, 'Entsperrt', '{}'::jsonb);
end $$;

-- Ressourcen, Kristalle, Stufe geben/nehmen (Admin). Wird beim Spieler beim nächsten Abruf angewendet.
-- payload z. B. {"res":{"wood":500,"gold":-100},"aether":10,"lvl":2,"xp":0}
create or replace function public.admin_grant(p_target uuid, p_payload jsonb, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare c json := public.staff_target(p_target, 'admin'); v_txt text;
begin
  if p_payload is null or p_payload = '{}'::jsonb then raise exception 'Nichts ausgewählt.'; end if;
  insert into public.admin_grants (user_id, payload, reason) values (p_target, p_payload, left(p_reason, 300));
  perform public.log_action(p_target, 'Gutschrift/Abzug', jsonb_build_object('payload', p_payload, 'grund', p_reason));
end $$;

-- Rolle setzen (Admin)
create or replace function public.admin_set_role(p_target uuid, p_role text) returns void
language plpgsql security definer set search_path = public as $$
declare c json := public.staff_target(p_target, 'admin');
begin
  if p_role not in ('player','moderator','admin') then raise exception 'Ungültige Rolle.'; end if;
  if p_target = auth.uid() and p_role <> 'admin' then raise exception 'Du kannst dir die Admin-Rolle nicht selbst entziehen.'; end if;
  update public.profiles set role = p_role where id = p_target;
  insert into public.player_messages (user_id, kind, text, from_name)
    values (p_target, 'info', case p_role when 'moderator' then 'Du bist jetzt Spielmoderator. Das Moderationspanel findest du im Menü.' when 'admin' then 'Du bist jetzt Admin.' else 'Deine Team-Rolle wurde entfernt.' end, c->>'me_name');
  perform public.log_action(p_target, 'Rolle gesetzt', jsonb_build_object('rolle', p_role));
end $$;

-- Arena-Punkte setzen (Admin)
create or replace function public.admin_set_arena(p_target uuid, p_pts int) returns void
language plpgsql security definer set search_path = public as $$
declare c json := public.staff_target(p_target, 'admin');
begin
  update public.profiles set arena_pts = greatest(0, coalesce(p_pts, 100)), arena_cd = 'epoch' where id = p_target;
  perform public.log_action(p_target, 'Arena-Punkte gesetzt', jsonb_build_object('punkte', p_pts));
end $$;

-- Chat-Moderation
create or replace function public.admin_chat(p_limit int default 100)
returns table (id bigint, alliance_name text, username text, msg text, sys boolean, created_at timestamptz)
language plpgsql security definer set search_path = public as $$
begin
  perform public.assert_staff('moderator');
  return query select c.id, a.name, c.username, c.msg, c.sys, c.created_at
    from public.alliance_chat c join public.alliances a on a.id = c.alliance_id
   order by c.created_at desc limit least(greatest(coalesce(p_limit, 100), 1), 300);
end $$;
create or replace function public.admin_delete_chat(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  perform public.assert_staff('moderator');
  select user_id, msg into r from public.alliance_chat where id = p_id;
  delete from public.alliance_chat where id = p_id;
  perform public.log_action(r.user_id, 'Chatnachricht gelöscht', jsonb_build_object('text', r.msg));
end $$;

-- Auktionshaus-Moderation: Angebot entfernen, Gegenstand geht an den Verkäufer zurück
create or replace function public.admin_remove_listing(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare l public.ah_listings;
begin
  perform public.assert_staff('moderator');
  select * into l from public.ah_listings where id = p_id for update;
  if l.id is null or l.status <> 'active' then raise exception 'not_available'; end if;
  update public.ah_listings set status = 'returned' where id = p_id;
  insert into public.admin_grants (user_id, payload, reason) values (l.seller, jsonb_build_object('items', jsonb_build_array(l.item)), 'Angebot entfernt: ' || coalesce(p_reason, ''));
  insert into public.player_messages (user_id, kind, text, from_name)
    values (l.seller, 'info', 'Dein Angebot „' || l.name || '“ wurde aus dem Auktionshaus entfernt und liegt wieder in deinem Inventar. Grund: ' || coalesce(nullif(p_reason, ''), '–'),
            (select username from public.profiles where id = auth.uid()));
  perform public.log_action(l.seller, 'Angebot entfernt', jsonb_build_object('gegenstand', l.name, 'grund', p_reason));
end $$;

-- Allianz auflösen (Admin)
create or replace function public.admin_dissolve_alliance(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare a public.alliances;
begin
  perform public.assert_staff('admin');
  select * into a from public.alliances where id = p_id;
  if a.id is null then raise exception 'not_available'; end if;
  insert into public.player_messages (user_id, kind, text, from_name)
    select m.user_id, 'info', 'Die Allianz „' || a.name || '“ wurde vom Spielteam aufgelöst. Grund: ' || coalesce(nullif(p_reason, ''), '–'),
           (select username from public.profiles where id = auth.uid())
      from public.alliance_members m where m.alliance_id = p_id;
  delete from public.alliances where id = p_id;
  perform public.log_action(a.leader, 'Allianz aufgelöst', jsonb_build_object('allianz', a.name, 'grund', p_reason));
end $$;

-- Nachricht an alle (Admin)
create or replace function public.admin_broadcast(p_text text) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  perform public.assert_staff('admin');
  if coalesce(trim(p_text), '') = '' then raise exception 'Bitte einen Text eingeben.'; end if;
  insert into public.player_messages (user_id, kind, text, from_name)
    select id, 'broadcast', left(p_text, 1000), (select username from public.profiles where id = auth.uid()) from public.profiles;
  get diagnostics n = row_count;
  perform public.log_action(null, 'Rundnachricht', jsonb_build_object('text', p_text, 'empfänger', n));
  return n;
end $$;

-- Protokoll
create or replace function public.admin_log_list(p_limit int default 100)
returns setof public.admin_log language plpgsql security definer set search_path = public as $$
begin
  perform public.assert_staff('moderator');
  return query select * from public.admin_log order by created_at desc limit least(greatest(coalesce(p_limit, 100), 1), 500);
end $$;

-- Spielerseite: eigener Status, Nachrichten und Gutschriften abholen
create or replace function public.my_status() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('role', role, 'banned_until', banned_until, 'ban_reason', ban_reason, 'muted_until', muted_until,
                           'must_rename', must_rename, 'username', username, 'warnings', warnings)
    from public.profiles where id = auth.uid();
$$;
create or replace function public.ack_message(p_id bigint) returns void
language sql security definer set search_path = public as $$
  update public.player_messages set read = true where id = p_id and user_id = auth.uid();
$$;
create or replace function public.claim_grants() returns json
language plpgsql security definer set search_path = public as $$
declare res json;
begin
  if auth.uid() is null then raise exception 'not_logged_in'; end if;
  with g as (update public.admin_grants set applied = true where user_id = auth.uid() and not applied returning id, payload, reason)
  select coalesce(json_agg(json_build_object('id', id, 'payload', payload, 'reason', reason) order by id), '[]'::json) into res from g;
  return res;
end $$;

-- Gesperrte Spieler aus Rangliste ausblenden und von Aktionen ausschließen
create or replace view public.arena_ranking with (security_invoker = on) as
  select p.id, p.username, p.hero_name, p.cls, p.lvl, p.power, p.arena_pts, p.arena_w, p.arena_l, p.arena_cd,
         a.name as alliance_name,
         row_number() over (order by p.arena_pts desc, p.power desc, p.created_at) as rank
    from public.profiles p
    left join public.alliance_members m on m.user_id = p.id
    left join public.alliances a on a.id = m.alliance_id
   where p.banned_until is null or p.banned_until <= now();

drop policy if exists "eigener Spielstand" on public.saves;
create policy "eigener Spielstand" on public.saves for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid() and not public.is_banned());

revoke execute on all functions in schema public from public, anon;
grant execute on function public.username_free(text) to anon, authenticated;
grant execute on all functions in schema public to authenticated;
revoke execute on function public.handle_new_user() from authenticated;
revoke execute on function public.log_action(uuid, text, jsonb) from authenticated;
revoke execute on function public.staff_target(uuid, text) from authenticated;
revoke execute on function public.assert_staff(text) from authenticated;

-- Live-Chat: Neue Nachrichten werden in Echtzeit verschickt
do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'alliance_chat') then
    alter publication supabase_realtime add table public.alliance_chat;
  end if;
exception when undefined_object then
  raise notice 'Publication supabase_realtime fehlt – Realtime in Supabase unter Database → Replication aktivieren.';
end $$;
