-- ============================================================
-- Duel Ranking — id de idempotência dos duelos (fila offline)
-- Rode no SQL Editor do Supabase (Dashboard > SQL Editor > New query).
-- Seguro rodar mais de uma vez (IF NOT EXISTS).
-- ============================================================

-- client_id é um UUID gerado no aparelho na hora do registro do duelo.
-- Serve para a fila offline não duplicar o duelo: se o envio deu certo no
-- banco mas a resposta se perdeu no caminho, o reenvio encontra o client_id
-- já gravado e descarta a cópia.
alter table public.matches
  add column if not exists client_id text;

-- Único só quando preenchido (duelos antigos ficam com NULL e não entram
-- em conflito entre si).
create unique index if not exists matches_client_id_unique
  on public.matches (client_id)
  where client_id is not null;

comment on column public.matches.client_id is
  'Id de idempotência gerado no aparelho (crypto.randomUUID) no registro do duelo. Evita duplicar o duelo quando a fila offline reenvia.';

-- IMPORTANTE: o site novo já funciona mesmo sem esta migração — o código
-- tenta inserir com client_id e, se a coluna não existir, insere sem ela.
-- Mas SEM esta migração a proteção contra duplicata não existe: se o envio
-- der certo no banco e a resposta se perder, o reenvio pode criar o duelo
-- duas vezes. Rode este SQL antes (ou junto) de publicar o site novo.
