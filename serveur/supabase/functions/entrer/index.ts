// Essai partagé : un code d'invitation et un prénom ouvrent le compte. Pas d'e-mail, pas de mot de passe.
import { createClient } from 'npm:@supabase/supabase-js@2'
const URL_ = Deno.env.get('SUPABASE_URL')!
const cles = (n: string) => { try { return JSON.parse(Deno.env.get(n) || '{}').default } catch { return undefined } }
const sans = { auth: { persistSession: false, autoRefreshToken: false } }
const db = createClient(URL_, cles('SUPABASE_SECRET_KEYS') || Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, sans)
const T = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS', 'Content-Type': 'application/json' }
const rep = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: T })
Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: T })
  try {
    const q = await req.json(), code = String(q.code || '').slice(0, 40), prenom = String(q.prenom || '').trim().slice(0, 30)
    if (!code || !/[\p{L}\p{N}]/u.test(prenom)) return rep({ message: 'Écris ton code et ton prénom' }, 400)
    const { data: c, error } = await db.rpc('essai_code', { p_code: code, p_prenom: prenom }); if (error) throw error
    if (c.trop) return rep({ message: 'L\'essai est complet pour le moment' }, 429)
    if (!c.role) { await new Promise(r => setTimeout(r, 900)); return rep({ message: 'Ce code n\'existe pas. Vérifie-le avec la personne qui te l\'a donné.' }, 403) }
    let id = c.id as string | null
    if (!id) {
      const { data, error: e } = await db.auth.admin.createUser({ email: crypto.randomUUID() + '@essai.magamel.invalid', email_confirm: true }); if (e) throw e
      id = data.user.id
      const { error: e2 } = await db.rpc('essai_inscrit', { p_code: c.code, p_prenom: prenom, p_id: id }); if (e2) { await db.auth.admin.deleteUser(id); throw e2 }
    }
    const { data: u, error: e3 } = await db.auth.admin.getUserById(id); if (e3) throw e3
    const { data: l, error: e4 } = await db.auth.admin.generateLink({ type: 'magiclink', email: u.user.email! }); if (e4) throw e4
    const { data: s, error: e5 } = await createClient(URL_, cles('SUPABASE_PUBLISHABLE_KEYS') || Deno.env.get('SUPABASE_ANON_KEY')!, sans).auth.verifyOtp({ type: 'magiclink', token_hash: l.properties.hashed_token }); if (e5) throw e5
    return rep({ access_token: s.session!.access_token, refresh_token: s.session!.refresh_token, expires_in: s.session!.expires_in, user: { id, email: '' }, role: c.role })
  } catch (e) { console.error(e); return rep({ message: 'La connexion n\'a pas abouti. Réessaie dans un instant.' }, 500) }
})
