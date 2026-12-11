# Duel Ranking — Supabase (SQL + Edge Function)

Tudo aqui é aplicado no painel do Supabase do projeto. **Nada neste
pasta foi aplicado no banco** — o site novo funciona mesmo sem estes
passos, mas com limitações (ver cada arquivo).

## 1. Rodar os SQL (SQL Editor do Supabase)

Dashboard do Supabase → SQL Editor → New query → cole o arquivo →
Run. Ordem sugerida (qualquer ordem funciona, são independentes):

| Arquivo | O que faz |
|---|---|
| `rls-policies.sql` | **Recomendado primeiro.** Ativa o RLS e cria as políticas: leitura pública de ranking/duelos/temporadas; escrita só de admin onde só admin deve escrever; cada usuário só mexe nos próprios dados (decks, Laboratório, assinaturas push). Inclui a função `is_admin()` (lê `profiles.role`) e dois blocos OPCIONAIS comentados (criar perfil no cadastro; políticas do bucket `avatars`). |
| `push-subscriptions.sql` | Cria `push_subscriptions` e `push_notifications` (tabelas que o botão de notificação do perfil já usa). Sem elas, ativar notificações dá erro. |
| `deck-lab.sql` | Cria `deck_lab` (sincronização do Laboratório). Sem ela, o Laboratório continua só no aparelho e o erro vai só para o console. |
| `matches-client-id.sql` | Adiciona a coluna `client_id` em `matches` (+ índice único). **Rode antes de publicar o site novo** para a fila offline não duplicar duelos. Sem ela, o site ainda registra duelos normalmente (tem fallback), mas sem a proteção contra duplicata. |

Todos os arquivos são seguros de rodar mais de uma vez.

## 2. Publicar a função de envio de push

A função `functions/send-push/index.ts` é o "servidor" que faltava para
o push funcionar de verdade: o site chama ela quando um duelo é
registrado/confirmado/aprovado ou uma temporada é encerrada, e ela envia
a notificação para os aparelhos inscritos.

No computador com o Supabase CLI instalado e logado:

```bash
cd duel-ranking1
supabase link --project-ref vpmlswigxqlwfsrkvakh
supabase functions deploy send-push
```

## 3. Configurar os segredos da função (o único passo manual)

```bash
supabase secrets set VAPID_PUBLIC_KEY="BMKN_deXW94tjkcpqAbixwmB_XAiSN3j6PS_6C9a7_-Ew02Fmrx3vZ2Ut-QTNFB-zd6rgPLef0vSuQ3jkEUW6jQ"
supabase secrets set VAPID_PRIVATE_KEY="A_CHAVE_PRIVADA_AQUI"
supabase secrets set VAPID_SUBJECT="https://niellsousa49-ops.github.io/duel-ranking1/"
supabase functions deploy send-push   # redeploy para aplicar os segredos
```

### De onde vem a chave privada VAPID?

A chave **pública** acima já estava no `index.html` (é a mesma que o
botão de notificações do site já usa para inscrever os aparelhos). A
**privada** é o par dela e **não está em nenhum arquivo do repo** — ela
só existe onde foi gerada. Opções:

1. **Se você ainda tem a chave privada** gerada junto com essa pública,
   cole ela no `VAPID_PRIVATE_KEY` acima. Pronto — as inscrições atuais
   continuam valendo.
2. **Se perdeu a privada**, gere um par novo e troque a pública no
   `index.html` (constante `PUSH_VAPID_PUBLIC_KEY`), publique o site e
   peça para cada duelista desligar e ligar as notificações no perfil
   (as inscrições antigas morrem junto com a chave velha):
   ```bash
   npx web-push generate-vapid-keys
   ```

`SUPABASE_URL`, `SUPABASE_ANON_KEY` e `SUPABASE_SERVICE_ROLE_KEY` já
existem automaticamente como variáveis da função — não precisa configurar.

## 4. Publicar o site

Depois dos passos acima (ou mesmo sem eles), publique `index.html` e
`sw.js` no GitHub Pages como de costume. Na primeira abertura após a
publicação, o app mostra o banner **"Nova versão disponível"** — é só
tocar em **Atualizar agora**. A partir daí as atualizações chegam
sozinhas (navegação network-first no service worker v8).
