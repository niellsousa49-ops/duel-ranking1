// Duel Ranking — Edge Function "send-push"
// Recebe { type, match_id?, season_name? } do site, resolve QUEM deve
// receber no servidor (o cliente nunca escolhe o destinatário) e envia o
// push via Web Push (VAPID) para as assinaturas salvas em push_subscriptions.
// Também grava a notificação em push_notifications, que aparece na aba
// "Central" do site.
//
// Segredos necessários (nunca vão no código — ver supabase/README.md):
//   VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, VAPID_SUBJECT (opcional)
// SUPABASE_URL, SUPABASE_ANON_KEY e SUPABASE_SERVICE_ROLE_KEY já existem
// como variáveis de ambiente da função no Supabase.

import { createClient } from "npm:@supabase/supabase-js@2";
import webpush from "npm:web-push@3.6.7";

const SITE_URL = "https://niellsousa49-ops.github.io/duel-ranking1/";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

type PushPayload = {
  type:
    | "duel_pending"
    | "duel_confirmed"
    | "duel_approved"
    | "duel_rejected"
    | "season_closed";
  match_id?: string;
  season_name?: string;
};

type MatchRow = {
  id: string;
  player1_id: string;
  player2_id: string;
  score1: number;
  score2: number;
  winner_id: string | null;
  match_type: string | null;
};

function playerName(
  profiles: Map<string, string>,
  id: string | null,
): string {
  return (id && profiles.get(id)) || "Duelista";
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const vapidPublic = Deno.env.get("VAPID_PUBLIC_KEY") ?? "";
    const vapidPrivate = Deno.env.get("VAPID_PRIVATE_KEY") ?? "";
    const vapidSubject =
      Deno.env.get("VAPID_SUBJECT") ?? SITE_URL;

    if (!supabaseUrl || !anonKey || !serviceKey) {
      return new Response(
        JSON.stringify({ error: "Configuração do Supabase incompleta." }),
        { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }
    if (!vapidPublic || !vapidPrivate) {
      return new Response(
        JSON.stringify({
          error:
            "Chaves VAPID não configuradas. Defina VAPID_PUBLIC_KEY e VAPID_PRIVATE_KEY nos segredos da função (ver supabase/README.md).",
        }),
        { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    // --- Quem está chamando? (o JWT do usuário vem no Authorization) ---
    const authClient = createClient(supabaseUrl, anonKey, {
      global: {
        headers: { Authorization: req.headers.get("Authorization") ?? "" },
      },
    });
    const {
      data: { user },
      error: authError,
    } = await authClient.auth.getUser();
    if (authError || !user) {
      return new Response(JSON.stringify({ error: "Não autenticado." }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const body = (await req.json()) as PushPayload;
    const type = body.type;

    // Cliente com service_role: ignora o RLS e lê o que for preciso.
    const admin = createClient(supabaseUrl, serviceKey);

    // --- Nomes dos duelistas (para montar o texto) ---
    const { data: allProfiles } = await admin
      .from("profiles")
      .select("id, display_name, role");
    const names = new Map<string, string>(
      (allProfiles ?? []).map((p: { id: string; display_name: string }) => [
        p.id,
        p.display_name,
      ]),
    );
    const isAdminUser = (allProfiles ?? []).some(
      (p: { id: string; role: string }) =>
        p.id === user.id && (p.role === "admin" || p.role === "moderator"),
    );

    // --- Resolve destinatários e texto conforme o tipo de evento ---
    let recipientIds: string[] = [];
    let title = "Duel Ranking";
    let text = "Você tem uma nova atualização no Duel Ranking.";
    let tag = "duel-ranking-update";

    if (type === "season_closed") {
      if (!isAdminUser) {
        return new Response(JSON.stringify({ error: "Só admin." }), {
          status: 403,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      }
      recipientIds = (allProfiles ?? []).map((p: { id: string }) => p.id);
      title = "🏅 Nova temporada no Duel Ranking!";
      text = body.season_name
        ? `A temporada "${body.season_name}" começou. Boa sorte nos duelos!`
        : "Uma nova temporada começou. Boa sorte nos duelos!";
      tag = "season-closed";
    } else {
      if (!body.match_id) {
        return new Response(
          JSON.stringify({ error: "match_id é obrigatório." }),
          {
            status: 400,
            headers: { ...corsHeaders, "Content-Type": "application/json" },
          },
        );
      }
      const { data: match, error: matchError } = await admin
        .from("matches")
        .select(
          "id, player1_id, player2_id, score1, score2, winner_id, match_type",
        )
        .eq("id", body.match_id)
        .maybeSingle();
      if (matchError || !match) {
        return new Response(
          JSON.stringify({ error: "Duelo não encontrado." }),
          {
            status: 404,
            headers: { ...corsHeaders, "Content-Type": "application/json" },
          },
        );
      }
      const m = match as MatchRow;
      const p1 = playerName(names, m.player1_id);
      const p2 = playerName(names, m.player2_id);
      const score = `${m.score1} × ${m.score2}`;

      if (type === "duel_pending") {
        // Só quem registrou o duelo pode avisar o oponente.
        if (m.player1_id !== user.id) {
          return new Response(JSON.stringify({ error: "Sem permissão." }), {
            status: 403,
            headers: { ...corsHeaders, "Content-Type": "application/json" },
          });
        }
        recipientIds = [m.player2_id];
        title = "⚔️ Duelo aguardando você!";
        text = `${p1} registrou ${score} contra você. Confirme o placar no Duel Ranking.`;
        tag = "duel-pending";
      } else if (type === "duel_confirmed") {
        // Só o oponente confirma o placar; avisa os admins.
        if (m.player2_id !== user.id) {
          return new Response(JSON.stringify({ error: "Sem permissão." }), {
            status: 403,
            headers: { ...corsHeaders, "Content-Type": "application/json" },
          });
        }
        recipientIds = (allProfiles ?? [])
          .filter((p: { role: string }) =>
            ["admin", "moderator"].includes(p.role)
          )
          .map((p: { id: string }) => p.id);
        title = "⚔️ Duelo confirmado!";
        text = `${p1} ${score} ${p2} aguarda a aprovação do admin.`;
        tag = "duel-confirmed";
      } else if (type === "duel_approved" || type === "duel_rejected") {
        // Só admin aprova/rejeita; avisa os dois duelistas.
        if (!isAdminUser) {
          return new Response(JSON.stringify({ error: "Só admin." }), {
            status: 403,
            headers: { ...corsHeaders, "Content-Type": "application/json" },
          });
        }
        recipientIds = [m.player1_id, m.player2_id];
        if (type === "duel_approved") {
          title = "✅ Duelo aprovado!";
          text = `${p1} ${score} ${p2} foi aprovado e já conta no ranking.`;
          tag = "duel-approved";
        } else {
          title = "❌ Duelo rejeitado";
          text = `O duelo ${p1} ${score} ${p2} foi contestado/rejeitado. Confira no Duel Ranking.`;
          tag = "duel-rejected";
        }
      } else {
        return new Response(JSON.stringify({ error: "Tipo inválido." }), {
          status: 400,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      }
    }

    recipientIds = [...new Set(recipientIds.filter(Boolean))];
    if (!recipientIds.length) {
      return new Response(
        JSON.stringify({ ok: true, notified: 0, sent: 0, failed: 0 }),
        { headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    // --- Grava na Central do site (mesmo que o push falhe) ---
    await admin.from("push_notifications").insert(
      recipientIds.map((user_id) => ({ user_id, title, body: text })),
    );

    // --- Envia o push para cada assinatura dos destinatários ---
    webpush.setVapidDetails(vapidSubject, vapidPublic, vapidPrivate);
    const { data: subs } = await admin
      .from("push_subscriptions")
      .select("endpoint, subscription")
      .in("user_id", recipientIds);

    let sent = 0;
    let failed = 0;
    for (const row of subs ?? []) {
      try {
        await webpush.sendNotification(
          row.subscription as Parameters<typeof webpush.sendNotification>[0],
          JSON.stringify({ title, body: text, url: SITE_URL, tag }),
          { TTL: 60 * 60 * 24 },
        );
        sent++;
      } catch (e) {
        failed++;
        // Assinatura morta (app desinstalado, permissão revogada): limpa.
        const status = (e as { statusCode?: number }).statusCode;
        if (status === 404 || status === 410) {
          await admin
            .from("push_subscriptions")
            .delete()
            .eq("endpoint", row.endpoint);
        }
      }
    }

    return new Response(
      JSON.stringify({
        ok: true,
        notified: recipientIds.length,
        sent,
        failed,
      }),
      { headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  } catch (e) {
    console.error("send-push:", e);
    return new Response(
      JSON.stringify({ error: "Erro interno ao enviar a notificação." }),
      {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }
});
