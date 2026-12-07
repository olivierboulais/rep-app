-- REP server: accounts, shared challenges, scores and challenge videos.
-- Safe to run again: everything is created if missing and policies are replaced.
-- Who can see what: only the people taking part in a challenge (its owner and
-- anyone who posted a result) can see its scores and videos.

create table if not exists public.profiles (
  id uuid primary key references auth.users on delete cascade,
  name text check (char_length(name) <= 40),
  created_at timestamptz not null default now()
);

create table if not exists public.challenges (
  id text primary key check (id ~ '^c_[a-z0-9]{12,24}$'),
  owner uuid not null default auth.uid() references auth.users on delete cascade,
  title text not null check (char_length(title) between 1 and 60),
  metric text not null check (metric in ('reps', 'duration', 'weight')),
  target numeric not null check (target >= 0 and target < 100000),
  cover text check (cover ~ '^[a-z0-9-]{1,40}$'),
  rules text check (char_length(rules) <= 280),
  created_at timestamptz not null default now()
);

create table if not exists public.entries (
  id uuid primary key default gen_random_uuid(),
  challenge_id text not null references public.challenges on delete cascade,
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null check (char_length(name) between 1 and 40),
  result numeric not null check (result >= 0 and result < 100000),
  video_path text check (char_length(video_path) <= 200),
  created_at timestamptz not null default now()
);
create index if not exists entries_challenge on public.entries (challenge_id);

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  entry_id uuid references public.entries on delete set null,
  reported_user uuid,
  reporter uuid not null default auth.uid() references auth.users on delete cascade,
  reason text check (char_length(reason) <= 200),
  created_at timestamptz not null default now()
);

create table if not exists public.blocks (
  blocker uuid not null default auth.uid() references auth.users on delete cascade,
  blocked uuid not null references auth.users on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker, blocked)
);

-- One-time codes to move a guest's challenges to the account they sign in with.
create table if not exists public.claims (
  code text primary key,
  user_id uuid not null references auth.users on delete cascade,
  created_at timestamptz not null default now()
);

-- Helpers run with owner rights so policies don't recurse.
create or replace function public.is_participant(cid text) returns boolean
language sql security definer stable set search_path = public as $$
  select exists (select 1 from challenges c where c.id = cid and c.owner = auth.uid())
      or exists (select 1 from entries e where e.challenge_id = cid and e.user_id = auth.uid());
$$;

create or replace function public.is_blocked(other uuid) returns boolean
language sql security definer stable set search_path = public as $$
  select exists (select 1 from blocks b where b.blocker = auth.uid() and b.blocked = other);
$$;

-- A guest asks for a claim code before signing in...
create or replace function public.start_claim() returns text
language plpgsql security definer set search_path = public as $$
declare c text := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  delete from claims where user_id = auth.uid() or created_at < now() - interval '1 day';
  insert into claims (code, user_id) values (c, auth.uid());
  return c;
end $$;

-- ...and the signed-in account uses it to take over the guest's challenges and results.
create or replace function public.finish_claim(c text) returns void
language plpgsql security definer set search_path = public as $$
declare old uuid;
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  select user_id into old from claims where code = c and created_at > now() - interval '1 day';
  if old is null or old = auth.uid() then return; end if;
  update challenges set owner = auth.uid() where owner = old;
  update entries set user_id = auth.uid() where user_id = old;
  delete from claims where code = c;
end $$;

-- Deletes the caller's account and everything tied to it (videos are removed by the app first).
create or replace function public.delete_me() returns void
language plpgsql security definer set search_path = public, auth as $$
begin
  if auth.uid() is null then raise exception 'not signed in'; end if;
  delete from auth.users where id = auth.uid();
end $$;

revoke all on function public.start_claim() from public, anon;
revoke all on function public.finish_claim(text) from public, anon;
revoke all on function public.delete_me() from public, anon;
grant execute on function public.start_claim() to authenticated;
grant execute on function public.finish_claim(text) to authenticated;
grant execute on function public.delete_me() to authenticated;

alter table public.profiles enable row level security;
alter table public.challenges enable row level security;
alter table public.entries enable row level security;
alter table public.reports enable row level security;
alter table public.blocks enable row level security;
alter table public.claims enable row level security;

drop policy if exists "profiles read" on public.profiles;
create policy "profiles read" on public.profiles for select to authenticated using (true);
drop policy if exists "profiles write own" on public.profiles;
create policy "profiles write own" on public.profiles for insert to authenticated with check (id = auth.uid());
drop policy if exists "profiles update own" on public.profiles;
create policy "profiles update own" on public.profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists "challenges read" on public.challenges;
create policy "challenges read" on public.challenges for select to authenticated using (public.is_participant(id));
drop policy if exists "challenges create" on public.challenges;
create policy "challenges create" on public.challenges for insert to authenticated with check (owner = auth.uid());
drop policy if exists "challenges delete own" on public.challenges;
create policy "challenges delete own" on public.challenges for delete to authenticated using (owner = auth.uid());

drop policy if exists "entries read" on public.entries;
create policy "entries read" on public.entries for select to authenticated
  using (public.is_participant(challenge_id) and not public.is_blocked(user_id));
drop policy if exists "entries create" on public.entries;
create policy "entries create" on public.entries for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "entries update own" on public.entries;
create policy "entries update own" on public.entries for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists "entries delete own" on public.entries;
create policy "entries delete own" on public.entries for delete to authenticated using (user_id = auth.uid());

drop policy if exists "reports create" on public.reports;
create policy "reports create" on public.reports for insert to authenticated with check (reporter = auth.uid());

drop policy if exists "blocks own" on public.blocks;
create policy "blocks own" on public.blocks for all to authenticated using (blocker = auth.uid()) with check (blocker = auth.uid());

-- Videos: private bucket, path <challenge id>/<user id>/<file>.mp4
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('videos', 'videos', false, 52428800, array['video/mp4'])
on conflict (id) do update set public = false, file_size_limit = 52428800, allowed_mime_types = array['video/mp4'];

drop policy if exists "videos read" on storage.objects;
create policy "videos read" on storage.objects for select to authenticated
  using (bucket_id = 'videos' and public.is_participant((storage.foldername(name))[1])
         and not public.is_blocked(((storage.foldername(name))[2])::uuid));
drop policy if exists "videos upload own" on storage.objects;
create policy "videos upload own" on storage.objects for insert to authenticated
  with check (bucket_id = 'videos' and (storage.foldername(name))[2] = auth.uid()::text);
drop policy if exists "videos update own" on storage.objects;
create policy "videos update own" on storage.objects for update to authenticated
  using (bucket_id = 'videos' and (storage.foldername(name))[2] = auth.uid()::text);
drop policy if exists "videos delete own" on storage.objects;
create policy "videos delete own" on storage.objects for delete to authenticated
  using (bucket_id = 'videos' and (storage.foldername(name))[2] = auth.uid()::text);
