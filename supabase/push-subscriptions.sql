-- ============================================================
-- Duel Ranking — tabelas de notificações push
-- Rode no SQL Editor do Supabase (Dashboard > SQL Editor > New query).
-- Seguro rodar mais de uma vez (CREATE TABLE IF NOT EXISTS).
-- ============================================================

-- Assinaturas push de cada aparelho do usuário.
-- A Edge Function send-push lê esta tabela para enviar as notificações.
create table if not exists public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  endpoint text not null unique,
  subscription jsonb not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Histórico de notificações que aparece na aba "Central" do site.
-- A Edge Function grava aqui ao enviar o push; o usuário marca como lida.
create table if not exists public.push_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  title text not null,
  body text not null default '',
  created_at timestamptz not null default now(),
  read_at timestamptz
);

create index if not exists push_subscriptions_user_idx
  on public.push_subscriptions (user_id);
create index if not exists push_notifications_user_idx
  on public.push_notifications (user_id, created_at desc);

alter table public.push_subscriptions enable row level security;
alter table public.push_notifications enable row level security;

-- Cada usuário só gerencia as PRÓPRIAS assinaturas (o app grava/apaga aqui
-- ao ativar/desativar as notificações no perfil).
drop policy if exists "Usuário gerencia as próprias assinaturas" on public.push_subscriptions;
create policy "Usuário gerencia as próprias assinaturas"
  on public.push_subscriptions for all
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- Cada usuário só LÊ as próprias notificações e marca as próprias como lidas.
drop policy if exists "Usuário lê as próprias notificações" on public.push_notifications;
create policy "Usuário lê as próprias notificações"
  on public.push_notifications for select
  using (user_id = auth.uid());

drop policy if exists "Usuário marca as próprias notificações como lidas" on public.push_notifications;
create policy "Usuário marca as próprias notificações como lidas"
  on public.push_notifications for update
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- NÃO há política de INSERT para push_notifications: só a Edge Function
-- (com a service_role key, que ignora o RLS) pode gravar notificações.
-- Assim nenhum usuário consegue criar notificação falsa para outro.
