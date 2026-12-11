-- ============================================================
-- Duel Ranking — políticas de segurança (RLS) do Supabase
-- Rode no SQL Editor do Supabase (Dashboard > SQL Editor > New query).
--
-- COMO APLICAR: cole o arquivo inteiro no SQL Editor e clique em Run.
-- É seguro rodar mais de uma vez (os DROP POLICY IF EXISTS no início de
-- cada bloco garantem isso). NADA é apagado: só políticas são criadas.
--
-- COMO O SITE IDENTIFICA O ADMIN: a tabela profiles tem a coluna `role`.
-- O site considera admin quem tem role = 'admin' ou 'moderator'
-- (função isAdmin() no index.html). O cargo só é mudado pelo painel do
-- Supabase (nenhuma tela do site muda role) — veja o aviso no bloco de
-- profiles abaixo.
-- ============================================================

-- ---------- Auxiliar: "o usuário logado é admin?" ----------
-- SECURITY DEFINER para a função ler profiles sem depender das políticas
-- da própria tabela (evita recursão). Só devolve true/false.
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid()
      and role in ('admin', 'moderator')
  );
$$;

-- ============================================================
-- profiles — leitura pública (o ranking lista todos os duelistas),
-- cada um edita só o próprio perfil; admin gerencia contas.
-- ============================================================
alter table public.profiles enable row level security;

drop policy if exists "Leitura pública de perfis" on public.profiles;
create policy "Leitura pública de perfis"
  on public.profiles for select using (true);

drop policy if exists "Usuário cria o próprio perfil" on public.profiles;
create policy "Usuário cria o próprio perfil"
  on public.profiles for insert
  with check (id = auth.uid());

drop policy if exists "Usuário edita o próprio perfil" on public.profiles;
create policy "Usuário edita o próprio perfil"
  on public.profiles for update
  using (id = auth.uid())
  with check (id = auth.uid());

-- Admin precisa atualizar outros perfis para desativar/reativar contas
-- (adminToggleUser no site). ATENÇÃO: esta política também permitiria a
-- um admin mudar o `role` de alguém. O site não tem tela para isso, mas
-- por segurança mude cargos SOMENTE pelo painel do Supabase (Table
-- Editor ou SQL), nunca por uma chamada da API com a anon key.
drop policy if exists "Admin gerencia perfis" on public.profiles;
create policy "Admin gerencia perfis"
  on public.profiles for update
  using (public.is_admin())
  with check (public.is_admin());

-- Ninguém apaga perfis pela API.

-- ============================================================
-- matches — leitura pública (ranking, duelos, metagame), escrita regrada:
-- quem registra é sempre o vencedor (player1); o oponente só confirma ou
-- contesta um duelo pendente; o resto é só admin.
-- ============================================================
alter table public.matches enable row level security;

drop policy if exists "Leitura pública de duelos" on public.matches;
create policy "Leitura pública de duelos"
  on public.matches for select using (true);

drop policy if exists "Jogador registra o próprio duelo vencido" on public.matches;
create policy "Jogador registra o próprio duelo vencido"
  on public.matches for insert
  with check (
    player1_id = auth.uid()
    and winner_id = auth.uid()
    and status = 'pending_opponent'
  );

-- O oponente confirma (vira pending_admin) ou contesta (vira rejected).
drop policy if exists "Oponente confirma ou contesta o duelo" on public.matches;
create policy "Oponente confirma ou contesta o duelo"
  on public.matches for update
  using (player2_id = auth.uid() and status = 'pending_opponent')
  with check (status in ('pending_admin', 'rejected'));

-- Admin aprova, edita (placar, decks, duração, local) e corrige duelos.
drop policy if exists "Admin edita duelos" on public.matches;
create policy "Admin edita duelos"
  on public.matches for update
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "Admin apaga duelos" on public.matches;
create policy "Admin apaga duelos"
  on public.matches for delete
  using (public.is_admin());

-- ============================================================
-- seasons_history — leitura pública (Hall da Fama e seletor de
-- temporadas), escrita só de admin (encerrar/iniciar temporada).
-- ============================================================
alter table public.seasons_history enable row level security;

drop policy if exists "Leitura pública de temporadas" on public.seasons_history;
create policy "Leitura pública de temporadas"
  on public.seasons_history for select using (true);

drop policy if exists "Admin gerencia temporadas" on public.seasons_history;
create policy "Admin gerencia temporadas"
  on public.seasons_history for all
  using (public.is_admin())
  with check (public.is_admin());

-- ============================================================
-- player_decks — leitura pública (o registro de duelo mostra os decks
-- do oponente e o ranking usa o deck ativo), escrita só do dono.
-- ============================================================
alter table public.player_decks enable row level security;

drop policy if exists "Leitura pública de decks" on public.player_decks;
create policy "Leitura pública de decks"
  on public.player_decks for select using (true);

drop policy if exists "Usuário gerencia os próprios decks" on public.player_decks;
create policy "Usuário gerencia os próprios decks"
  on public.player_decks for all
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- ============================================================
-- push_subscriptions e push_notifications — só o dono.
-- (As tabelas são criadas por supabase/push-subscriptions.sql; as
-- políticas abaixo são as mesmas de lá, repetidas aqui para o caso de
-- este arquivo ser rodado sozinho.)
-- ============================================================
alter table public.push_subscriptions enable row level security;

drop policy if exists "Usuário gerencia as próprias assinaturas" on public.push_subscriptions;
create policy "Usuário gerencia as próprias assinaturas"
  on public.push_subscriptions for all
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

alter table public.push_notifications enable row level security;

drop policy if exists "Usuário lê as próprias notificações" on public.push_notifications;
create policy "Usuário lê as próprias notificações"
  on public.push_notifications for select
  using (user_id = auth.uid());

drop policy if exists "Usuário marca as próprias notificações como lidas" on public.push_notifications;
create policy "Usuário marca as próprias notificações como lidas"
  on public.push_notifications for update
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- Sem política de INSERT em push_notifications: só a Edge Function
-- (service_role) grava notificações. Nenhum usuário cria notificação
-- falsa para outro.

-- ============================================================
-- admin_audit_logs — só admin lê e grava (o site registra cada ação
-- administrativa com o id de quem fez).
-- ============================================================
alter table public.admin_audit_logs enable row level security;

drop policy if exists "Admin lê o histórico de ações" on public.admin_audit_logs;
create policy "Admin lê o histórico de ações"
  on public.admin_audit_logs for select
  using (public.is_admin());

drop policy if exists "Admin registra ações" on public.admin_audit_logs;
create policy "Admin registra ações"
  on public.admin_audit_logs for insert
  with check (public.is_admin() and admin_id = auth.uid());

-- ============================================================
-- deck_lab — só o dono (tabela criada por supabase/deck-lab.sql;
-- política repetida aqui para o caso de este arquivo rodar sozinho).
-- ============================================================
alter table public.deck_lab enable row level security;

drop policy if exists "Usuário gerencia o próprio Laboratório" on public.deck_lab;
create policy "Usuário gerencia o próprio Laboratório"
  on public.deck_lab for all
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- ============================================================
-- OPCIONAL — criar o perfil automaticamente ao criar a conta
-- ------------------------------------------------------------
-- O site faz UPDATE em profiles ao salvar o perfil. Se um usuário novo
-- não tiver linha em profiles, o salvamento não tem efeito (o UPDATE não
-- encontra nada). Se isso acontecer com contas novas, descomente o bloco
-- abaixo e rode-o: ele cria a linha do perfil sozinho no cadastro.
-- Se os perfis já são criados hoje (por trigger ou manualmente), NÃO
-- rode este bloco.
-- ============================================================
-- create or replace function public.handle_new_user()
-- returns trigger
-- language plpgsql
-- security definer
-- set search_path = public
-- as $$
-- begin
--   insert into public.profiles (id, display_name, role, is_active)
--   values (new.id, split_part(new.email, '@', 1), 'player', true)
--   on conflict (id) do nothing;
--   return new;
-- end;
-- $$;
--
-- drop trigger if exists on_auth_user_created on auth.users;
-- create trigger on_auth_user_created
--   after insert on auth.users
--   for each row execute function public.handle_new_user();

-- ============================================================
-- OPCIONAL — Storage: bucket "avatars" (foto de perfil)
-- ------------------------------------------------------------
-- O site faz upload para o bucket 'avatars' com o nome
-- <user_id>-<timestamp>.<ext>. As políticas abaixo deixam qualquer
-- visitante VER as fotos (o ranking mostra o avatar) e cada usuário
-- enviar/atualizar/apagar SÓ o próprio arquivo. Rode só se o bucket
-- 'avatars' já existir (Storage > Buckets) e estiver como público.
-- ============================================================
-- create policy "Leitura pública de avatares"
--   on storage.objects for select
--   using (bucket_id = 'avatars');
--
-- create policy "Usuário envia o próprio avatar"
--   on storage.objects for insert
--   with check (
--     bucket_id = 'avatars'
--     and split_part(name, '-', 1) = auth.uid()::text
--   );
--
-- create policy "Usuário atualiza o próprio avatar"
--   on storage.objects for update
--   using (
--     bucket_id = 'avatars'
--     and split_part(name, '-', 1) = auth.uid()::text
--   )
--   with check (
--     bucket_id = 'avatars'
--     and split_part(name, '-', 1) = auth.uid()::text
--   );
--
-- create policy "Usuário apaga o próprio avatar"
--   on storage.objects for delete
--   using (
--     bucket_id = 'avatars'
--     and split_part(name, '-', 1) = auth.uid()::text
--   );
