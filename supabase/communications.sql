create table if not exists public.newsletter_subscribers (
  id uuid primary key default gen_random_uuid(),
  email text not null unique check (length(email) between 5 and 254 and email like '%@%.%'),
  created_at timestamptz not null default now()
);
create table if not exists public.contact_messages (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(name) between 2 and 120),
  email text not null check (length(email) between 5 and 254 and email like '%@%.%'),
  message text not null check (length(message) between 3 and 5000),
  created_at timestamptz not null default now()
);
alter table public.newsletter_subscribers enable row level security;
alter table public.contact_messages enable row level security;
create policy "Visitors may subscribe" on public.newsletter_subscribers for insert to anon, authenticated with check (true);
create policy "Visitors may send messages" on public.contact_messages for insert to anon, authenticated with check (true);
create policy "Admins view subscribers" on public.newsletter_subscribers for select to authenticated using ((select auth.jwt()->'app_metadata'->>'role') = 'admin');
create policy "Admins view messages" on public.contact_messages for select to authenticated using ((select auth.jwt()->'app_metadata'->>'role') = 'admin');
grant insert on public.newsletter_subscribers, public.contact_messages to anon, authenticated;
grant select on public.newsletter_subscribers, public.contact_messages to authenticated;
