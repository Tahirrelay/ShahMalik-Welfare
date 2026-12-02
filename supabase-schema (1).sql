-- Fee Register: Supabase schema.
-- Run this whole file once in Supabase Dashboard > SQL Editor.

-- 1. Tables ------------------------------------------------------------

create table public.settings (
  id          int primary key default 1 check (id = 1),   -- single row
  org         text not null default 'Fee Register',
  monthly_fee int  not null default 500 check (monthly_fee >= 0)
);
insert into public.settings (id) values (1) on conflict do nothing;

-- Payment details shown to members and in copied reminders.
alter table public.settings
  add column if not exists account_number text not null default '0000-0000-0000-0000',
  add column if not exists account_title text not null default 'Shah Malik Welfare',
  add column if not exists account_provider text not null default 'Easypaisa',
  add column if not exists qr_url text not null default '';

-- Users listed here are admins (they can see and edit everything).
create table public.admins (
  user_id uuid primary key references auth.users (id) on delete cascade
);

create table public.members (
  id         uuid primary key default gen_random_uuid(),
  name       text not null,
  phone      text,
  email      text,                       -- the member signs in with this email
  sort_order int  not null default 0,
  created_at timestamptz not null default now()
);
create unique index members_email_key on public.members (lower(email)) where email is not null;

-- One row per member per month that has money received.
-- No row means unpaid. Amount can be less than the fee (partial payment).
create table public.payments (
  member_id uuid not null references public.members (id) on delete cascade,
  year      int  not null check (year between 2000 and 2100),
  month     int  not null check (month between 1 and 12),
  amount    int  not null check (amount > 0),
  primary key (member_id, year, month)
);

-- 2. Helper: is the current user an admin? -------------------------------

create or replace function public.is_admin()
returns boolean
language sql stable security definer
set search_path = public
as $$
  select exists (select 1 from public.admins where user_id = auth.uid());
$$;

grant execute on function public.is_admin() to authenticated;
grant select, insert, update, delete on public.settings, public.members, public.payments to authenticated;
grant select on public.admins to authenticated;

-- 3. Row Level Security -------------------------------------------------
-- Admin: full access. Member: read only their own member row and payments,
-- matched by the email on their login.

alter table public.settings enable row level security;
alter table public.admins   enable row level security;
alter table public.members  enable row level security;
alter table public.payments enable row level security;

create policy "settings: signed-in users read" on public.settings
  for select to authenticated using (true);
create policy "settings: admin writes" on public.settings
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

create policy "admins: read own row" on public.admins
  for select to authenticated using (user_id = auth.uid());

create policy "members: admin all" on public.members
  for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "members: read own row" on public.members
  for select to authenticated
  using (lower(email) = lower(auth.jwt() ->> 'email'));

create policy "payments: admin all" on public.payments
  for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "payments: read own" on public.payments
  for select to authenticated
  using (exists (
    select 1 from public.members m
    where m.id = payments.member_id
      and lower(m.email) = lower(auth.jwt() ->> 'email')
  ));

-- 4. Starter data: 30 placeholder members (rename them in the app) -------

insert into public.members (name, sort_order)
select 'Member ' || lpad(n::text, 2, '0'), n
from generate_series(1, 30) as n;

-- 5. After you sign up once in the app, make yourself admin ---------------
-- Replace the email below with yours and run this single statement.
--
-- insert into public.admins (user_id)
-- select id from auth.users where email = 'you@example.com';
