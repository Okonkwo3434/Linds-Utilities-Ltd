-- Linds Utilities database. Its own project, separate from every other business.
-- Safe to run more than once. Nothing here deletes data.

create extension if not exists pgcrypto;

/* ---------- Team: who can open the Admin portal ---------- */
create table if not exists public.team (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  added_at timestamptz not null default now()
);
-- Tied to the account itself, never to a typed email, so nobody can become admin by signing up with someone's address.
create or replace function public.is_team() returns boolean
language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.team t where t.user_id = auth.uid()) $$;

create or replace function public.add_team(p_email text) returns text
language plpgsql security definer set search_path = '' as $$
declare u uuid;
begin
  if not public.is_team() then raise exception 'Only the Linds team can do this'; end if;
  select id into u from auth.users where lower(email) = lower(trim(p_email));
  if u is null then return 'none'; end if;
  insert into public.team(user_id, email) values (u, lower(trim(p_email))) on conflict do nothing;
  return 'added';
end $$;

/* ---------- Site settings published from Admin ---------- */
create table if not exists public.site_config (
  id text primary key check (id = 'main'),
  cfg jsonb not null,
  updated_at timestamptz not null default now()
);

/* ---------- Enquiries, orders, proposals, fault reports, sign-ups ---------- */
create table if not exists public.entries (
  id uuid primary key default gen_random_uuid(),
  ref text not null check (length(ref) <= 40),
  type text not null check (length(type) <= 80),
  page text check (length(page) <= 200),
  fields jsonb not null default '{}'::jsonb check (length(fields::text) <= 20000),
  status text not null default 'new' check (status in ('new','handled')),
  at timestamptz not null default now()
);
create index if not exists entries_at on public.entries(at desc);

create table if not exists public.institutions (
  id text primary key check (length(id) <= 40),
  data jsonb not null check (length(data::text) <= 20000),
  status text not null default 'pending',
  at timestamptz not null default now()
);

create table if not exists public.vends (
  id text primary key check (length(id) <= 60),
  data jsonb not null check (length(data::text) <= 20000),
  at timestamptz not null default now()
);

/* ---------- Customer, invoice, payment and asset records (team only) ---------- */
create table if not exists public.records (
  col text not null, id text not null, data jsonb not null,
  updated_at timestamptz not null default now(),
  primary key (col, id)
);

/* ---------- Vendors, their stores and their products ---------- */
create table if not exists public.vendors (
  user_id uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  slug text not null unique check (slug ~ '^[a-z0-9]([a-z0-9-]{1,48})[a-z0-9]$' and slug !~ '^(linds|admin|store$|shop$|www$)'),
  name text not null check (length(name) between 2 and 60),
  contact text not null check (length(contact) between 5 and 120),   -- private: team only
  tagline text not null default '' check (length(tagline) <= 90),
  about text not null default '' check (length(about) <= 900),
  town text not null default '' check (length(town) <= 80),
  hours text not null default '' check (length(hours) <= 80),
  whatsapp text not null default '' check (whatsapp ~ '^[0-9]{0,15}$'), -- shown to customers only if the vendor fills it in
  colour text not null default '#141210' check (colour ~ '^#[0-9A-Fa-f]{6}$'),
  logo text not null default '' check (length(logo) <= 400),
  banner text not null default '' check (length(banner) <= 400),
  open boolean not null default true,
  blocked boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.listings (
  id uuid primary key default gen_random_uuid(),
  vendor_id uuid not null default auth.uid() references public.vendors(user_id) on delete cascade,
  name text not null check (length(name) between 3 and 70),
  cat text not null check (length(cat) <= 30),
  country text not null default 'NG' check (length(country) <= 2),
  cur text not null default 'NGN' check (length(cur) = 3),
  price numeric check (price is null or price > 0),
  imgs jsonb not null check (jsonb_typeof(imgs) = 'array' and jsonb_array_length(imgs) between 2 and 5 and length(imgs::text) <= 2500),
  stock int check (stock is null or stock >= 0),
  delivery text not null default '' check (length(delivery) <= 80),
  descr text not null default '' check (length(descr) <= 300),
  buyers jsonb not null default '["home"]'::jsonb check (length(buyers::text) <= 300),
  status text not null default 'pending' check (status in ('pending','approved','rejected','removed')),
  note text not null default '' check (length(note) <= 300),
  at timestamptz not null default now(),
  reviewed_at timestamptz
);
create index if not exists listings_vendor on public.listings(vendor_id);

-- Every new or changed product goes to Linds for review. A new price or stock level goes straight through.
create or replace function public.listing_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if public.is_team() or auth.uid() is null then return new; end if;
  if tg_op = 'INSERT' then
    new.status := 'pending'; new.note := ''; new.reviewed_at := null; new.at := now();
    if (select count(*) from public.listings l where l.vendor_id = auth.uid()) >= 300 then raise exception 'Listing limit reached'; end if;
  else
    new.id := old.id; new.vendor_id := old.vendor_id; new.at := old.at; new.note := old.note; new.reviewed_at := old.reviewed_at;
    if (new.name, new.cat, new.country, new.imgs, new.descr, new.delivery, new.buyers, new.cur)
       is distinct from (old.name, old.cat, old.country, old.imgs, old.descr, old.delivery, old.buyers, old.cur)
       or (old.price is null) <> (new.price is null) then
      new.status := 'pending'; new.note := '';
    else new.status := old.status; end if;
  end if;
  return new;
end $$;
drop trigger if exists listing_guard on public.listings;
create trigger listing_guard before insert or update on public.listings for each row execute function public.listing_guard();

create or replace function public.vendor_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if public.is_team() or auth.uid() is null then return new; end if;
  if tg_op = 'INSERT' then new.blocked := false; new.created_at := now();
  else new.user_id := old.user_id; new.blocked := old.blocked; new.created_at := old.created_at; end if;
  return new;
end $$;
drop trigger if exists vendor_guard on public.vendors;
create trigger vendor_guard before insert or update on public.vendors for each row execute function public.vendor_guard();

/* What customers see. Private contacts, notes and unapproved products are never in these. */
create or replace view public.store_listings as
  select l.id, v.slug, v.name as merchant, l.name, l.cat, l.country, l.cur, l.price, l.imgs, l.stock, l.delivery, l.descr, l.buyers, l.at
  from public.listings l join public.vendors v on v.user_id = l.vendor_id
  where l.status = 'approved' and v.open and not v.blocked;
create or replace view public.store_vendors as
  select v.slug, v.name, v.tagline, v.about, v.town, v.hours, v.whatsapp, v.colour, v.logo, v.banner
  from public.vendors v
  where v.open and not v.blocked
    and exists (select 1 from public.listings l where l.vendor_id = v.user_id and l.status = 'approved');

/* ---------- Who can do what ---------- */
alter table public.team enable row level security;
alter table public.site_config enable row level security;
alter table public.entries enable row level security;
alter table public.institutions enable row level security;
alter table public.vends enable row level security;
alter table public.records enable row level security;
alter table public.vendors enable row level security;
alter table public.listings enable row level security;

revoke all on public.team, public.site_config, public.entries, public.institutions, public.vends, public.records,
  public.vendors, public.listings, public.store_listings, public.store_vendors from anon, authenticated;
grant select on public.site_config, public.store_listings, public.store_vendors to anon, authenticated;
grant insert (ref, type, page, fields) on public.entries to anon, authenticated;
grant insert (id, data) on public.institutions, public.vends to anon, authenticated;
grant select, update, delete on public.entries, public.institutions, public.vends to authenticated;
grant select, insert, update, delete on public.site_config, public.records, public.vendors, public.listings to authenticated;
grant select, delete on public.team to authenticated;
revoke all on function public.add_team(text) from public, anon;
grant execute on function public.add_team(text) to authenticated;
revoke all on function public.is_team() from public;
grant execute on function public.is_team() to anon, authenticated;

drop policy if exists team_read on public.team;
create policy team_read on public.team for select to authenticated using (public.is_team() or user_id = auth.uid());
drop policy if exists team_remove on public.team;
create policy team_remove on public.team for delete to authenticated using (public.is_team() and user_id <> auth.uid());

drop policy if exists cfg_read on public.site_config;
create policy cfg_read on public.site_config for select to anon, authenticated using (true);
drop policy if exists cfg_write on public.site_config;
create policy cfg_write on public.site_config for all to authenticated using (public.is_team()) with check (public.is_team());

drop policy if exists entries_send on public.entries;
create policy entries_send on public.entries for insert to anon, authenticated with check (status = 'new');
drop policy if exists entries_team on public.entries;
create policy entries_team on public.entries for all to authenticated using (public.is_team()) with check (public.is_team());

drop policy if exists inst_send on public.institutions;
create policy inst_send on public.institutions for insert to anon, authenticated with check (status = 'pending');
drop policy if exists inst_team on public.institutions;
create policy inst_team on public.institutions for all to authenticated using (public.is_team()) with check (public.is_team());

drop policy if exists vends_send on public.vends;
create policy vends_send on public.vends for insert to anon, authenticated with check (true);
drop policy if exists vends_team on public.vends;
create policy vends_team on public.vends for all to authenticated using (public.is_team()) with check (public.is_team());

drop policy if exists records_team on public.records;
create policy records_team on public.records for all to authenticated using (public.is_team()) with check (public.is_team());

drop policy if exists vendors_own on public.vendors;
create policy vendors_own on public.vendors for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists vendors_team on public.vendors;
create policy vendors_team on public.vendors for all to authenticated using (public.is_team()) with check (public.is_team());

drop policy if exists listings_own on public.listings;
create policy listings_own on public.listings for all to authenticated using (vendor_id = auth.uid()) with check (vendor_id = auth.uid());
drop policy if exists listings_team on public.listings;
create policy listings_team on public.listings for all to authenticated using (public.is_team()) with check (public.is_team());

/* ---------- Photos: each vendor can only add to their own folder ---------- */
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('store', 'store', true, 2097152, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = true, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists store_add on storage.objects;
create policy store_add on storage.objects for insert to authenticated
  with check (bucket_id = 'store' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists store_own on storage.objects;
create policy store_own on storage.objects for select to authenticated
  using (bucket_id = 'store' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_team()));
drop policy if exists store_del on storage.objects;
create policy store_del on storage.objects for delete to authenticated
  using (bucket_id = 'store' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_team()));
