-- ============================================================
-- Duel Ranking — sincronização do Laboratório de Decks
-- Rode no SQL Editor do Supabase (Dashboard > SQL Editor > New query).
-- Seguro rodar mais de uma vez (CREATE TABLE IF NOT EXISTS).
-- ============================================================

-- Uma linha por usuário com TODO o conteúdo do Laboratório:
--   payload = { deck: [...], saved: [{name, deck, date}, ...],
--               name: "nome do deck atual", updated_at: "..." }
-- O site compara payload.updated_at com o do aparelho e vence o mais
-- recente; por isso o Laboratório continua funcionando offline e sem login
-- (só localStorage) e sincroniza quando o usuário está logado.
create table if not exists public.deck_lab (
  user_id uuid primary key references auth.users (id) on delete cascade,
  payload jsonb not null default '{"deck":[],"saved":[],"name":""}'::jsonb,
  updated_at timestamptz not null default now()
);

alter table public.deck_lab enable row level security;

-- Cada usuário só lê e escreve o PRÓPRIO Laboratório.
drop policy if exists "Usuário gerencia o próprio Laboratório" on public.deck_lab;
create policy "Usuário gerencia o próprio Laboratório"
  on public.deck_lab for all
  using (user_id = auth.uid())
  with check (user_id = auth.uid());
