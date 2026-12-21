-- 缘来有你：Supabase 初始数据结构
-- 在 Supabase Dashboard -> SQL Editor 中执行。
-- 注意：此脚本仅建立结构与访问规则，不会自动创建 Supabase 项目或账号。

create table if not exists public.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  nickname text not null check (char_length(nickname) between 1 and 30),
  age smallint not null check (age >= 18 and age <= 120),
  city text not null check (char_length(city) between 1 and 40),
  gender text not null default '暂不公开',
  goal text not null default '认真交友',
  interests text[] not null default '{}',
  intro text not null default '' check (char_length(intro) <= 240),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

drop policy if exists "profiles_read_authenticated" on public.profiles;
create policy "profiles_read_authenticated"
on public.profiles for select
to authenticated
using (true);

drop policy if exists "profiles_insert_own" on public.profiles;
create policy "profiles_insert_own"
on public.profiles for insert
to authenticated
with check (auth.uid() = user_id);

drop policy if exists "profiles_update_own" on public.profiles;
create policy "profiles_update_own"
on public.profiles for update
to authenticated
using (auth.uid() = user_id)
with check (auth.uid() = user_id);

create table if not exists public.referrals (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references auth.users(id) on delete cascade,
  receiver_id uuid not null references auth.users(id) on delete cascade,
  intro text not null default '' check (char_length(intro) <= 500),
  status text not null default 'pending'
    check (status in ('pending', 'accepted', 'declined', 'cancelled')),
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  constraint referrals_not_self check (sender_id <> receiver_id)
);

create index if not exists referrals_sender_created_idx
on public.referrals (sender_id, created_at desc);
create index if not exists referrals_receiver_created_idx
on public.referrals (receiver_id, created_at desc);

alter table public.referrals enable row level security;

drop policy if exists "referrals_read_participants" on public.referrals;
create policy "referrals_read_participants"
on public.referrals for select
to authenticated
using (auth.uid() = sender_id or auth.uid() = receiver_id);

drop policy if exists "referrals_create_as_sender" on public.referrals;
create policy "referrals_create_as_sender"
on public.referrals for insert
to authenticated
with check (auth.uid() = sender_id and sender_id <> receiver_id);

-- 接收方通过此函数接受或拒绝推荐；不能替别人操作。
create or replace function public.respond_to_referral(p_referral_id uuid, p_accept boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.referrals
     set status = case when p_accept then 'accepted' else 'declined' end,
         responded_at = now()
   where id = p_referral_id
     and receiver_id = auth.uid()
     and status = 'pending';

  if not found then
    raise exception '推荐不存在、已处理，或当前用户无权操作';
  end if;
end;
$$;

revoke all on function public.respond_to_referral(uuid, boolean) from public;
grant execute on function public.respond_to_referral(uuid, boolean) to authenticated;
