// revoquer-apple — rompt le lien avec l'identifiant Apple d'un compte qu'on supprime (29/10).
//
// Apple l'exige des apps qui proposent « Se connecter avec Apple » : supprimer son compte
// doit aussi révoquer l'accès donné à l'app. Avant de supprimer, l'app redemande une
// confirmation à Apple, qui rend un code d'autorisation à usage unique ; on l'échange ici
// contre un jeton, qu'on révoque aussitôt. Rien n'est gardé.
//
// Appelée par l'app avec le jeton de la personne : déployer avec « Enforce JWT
// verification » COCHÉ.
//
// Secrets (posés par Flavien, Edge Functions → Secrets) :
//   APPLE_TEAM_ID      l'identifiant d'équipe Apple Developer (dix caractères)
//   APPLE_KEY_ID       l'identifiant de la clé « Sign in with Apple »
//   APPLE_PRIVATE_KEY  le contenu du fichier AuthKey_XXXX.p8, tel quel
//   APPLE_CLIENT_ID    l'identifiant de l'app (com.chatmelier.chatmelier par défaut)

import { serve } from 'https://deno.land/std@0.177.0/http/server.ts'
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.0'
import { createRemoteJWKSet, decodeJwt, importPKCS8, jwtVerify, SignJWT } from 'https://esm.sh/jose@5.9.6'

// Remplaçable pour les essais en local contre un faux Apple ; Apple en production.
const APPLE = Deno.env.get('APPLE_BASE_URL') ?? 'https://appleid.apple.com'
const EMETTEUR = 'https://appleid.apple.com'
const clesApple = createRemoteJWKSet(new URL(`${APPLE}/auth/keys`))

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
}

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, 'Content-Type': 'application/json' } })
}

/** Le secret du client, signé de la clé Apple : valable cinq minutes, le temps de l'appel. */
async function secretDuClient(clientId: string): Promise<string> {
  const pem = (Deno.env.get('APPLE_PRIVATE_KEY') ?? '').replace(/\\n/g, '\n').trim()
  const cle = await importPKCS8(pem, 'ES256')
  return await new SignJWT({})
    .setProtectedHeader({ alg: 'ES256', kid: Deno.env.get('APPLE_KEY_ID') ?? '' })
    .setIssuer(Deno.env.get('APPLE_TEAM_ID') ?? '')
    .setIssuedAt()
    .setExpirationTime('5m')
    .setAudience(EMETTEUR)
    .setSubject(clientId)
    .sign(cle)
}

async function formulaire(chemin: string, champs: Record<string, string>) {
  return await fetch(`${APPLE}${chemin}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams(champs),
  })
}

serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders })
  if (req.method !== 'POST') return json({ erreur: 'methode' }, 405)

  // Seule une personne connectée révoque, et seulement SON identité Apple : le code vient de sa
  // confirmation, sur son téléphone, et Apple doit y nommer la personne que ce compte connaît.
  const supabase = createClient(Deno.env.get('SUPABASE_URL') ?? '', Deno.env.get('SUPABASE_ANON_KEY') ?? '', {
    global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
  })
  const { data: { user } } = await supabase.auth.getUser()
  if (!user || user.is_anonymous === true) return json({ erreur: 'connexion_requise' }, 401)
  const mien = (user.identities ?? []).find((i: any) => i.provider === 'apple')
  const monSub: string | null = mien ? String(mien.identity_data?.sub ?? mien.id ?? '') || null : null
  if (!monSub) return json({ erreur: 'sans_identite_apple' }, 403)

  const corps = await req.json().catch(() => ({}))
  const code = corps?.code
  if (typeof code !== 'string' || code.length < 10 || code.length > 2_000) return json({ erreur: 'code_manquant' }, 400)
  if (!Deno.env.get('APPLE_PRIVATE_KEY') || !Deno.env.get('APPLE_TEAM_ID') || !Deno.env.get('APPLE_KEY_ID')) {
    return json({ erreur: 'secrets_manquants' }, 503)
  }

  const clientId = Deno.env.get('APPLE_CLIENT_ID') ?? 'com.chatmelier.chatmelier'
  // Le jeton d'identité de la confirmation, signé par Apple : c'est bien la même personne. Vérifié
  // avant d'user le code, qui ne sert qu'une fois.
  if (typeof corps?.identite === 'string') {
    try {
      const { payload } = await jwtVerify(corps.identite, clesApple, { issuer: EMETTEUR, audience: clientId })
      if (payload.sub !== monSub) return json({ erreur: 'autre_identite_apple' }, 403)
    } catch (e) {
      console.warn('Jeton d\'identité refusé :', e instanceof Error ? e.message : e)
      return json({ erreur: 'identite_invalide' }, 403)
    }
  }

  try {
    const secret = await secretDuClient(clientId)
    // 1. Le code contre un jeton.
    const echange = await formulaire('/auth/token', {
      client_id: clientId, client_secret: secret, code, grant_type: 'authorization_code',
    })
    const jetons = await echange.json().catch(() => ({}))
    const aRevoquer: string | undefined = jetons.refresh_token ?? jetons.access_token
    if (!echange.ok || !aRevoquer) {
      console.warn(`Échange refusé par Apple (${echange.status}) : ${jetons.error ?? '—'}`)
      return json({ erreur: 'echange_refuse' }, 502)
    }
    // Ce qu'Apple rend porte aussi l'identité de qui a confirmé : jamais celle d'un autre.
    const subRendu = typeof jetons.id_token === 'string' ? decodeJwt(jetons.id_token).sub : undefined
    if (subRendu !== monSub) {
      console.warn('La confirmation vient d\'une autre identité Apple')
      return json({ erreur: 'autre_identite_apple' }, 403)
    }
    // 2. Le jeton révoqué : l'app n'a plus accès à l'identifiant Apple.
    const revocation = await formulaire('/auth/revoke', {
      client_id: clientId, client_secret: secret, token: aRevoquer,
      token_type_hint: jetons.refresh_token ? 'refresh_token' : 'access_token',
    })
    if (!revocation.ok) {
      console.warn(`Révocation refusée par Apple (${revocation.status})`)
      return json({ erreur: 'revocation_refusee' }, 502)
    }
    console.log(`Accès Apple révoqué pour ${user.id}`)
    return json({ ok: true })
  } catch (e) {
    console.error(`Révocation Apple impossible : ${e}`)
    return json({ erreur: 'interne' }, 500)
  }
})
