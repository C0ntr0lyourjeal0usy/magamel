// Tout ce qui touche à l'argent se décide ici, jamais sur le téléphone.
import Stripe from 'npm:stripe@23.4.0'
import { createClient } from 'npm:@supabase/supabase-js@2'

const stripe = new Stripe(Deno.env.get('STRIPE_SECRET_KEY')!)
const cle = Deno.env.get('SUPABASE_SECRET_KEYS') ? JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS')!).default : Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
const db = createClient(Deno.env.get('SUPABASE_URL')!, cle, { auth: { persistSession: false } })
const SITE = Deno.env.get('SITE_URL')! // adresse exacte de l'application, par exemple https://magamel.fr/
const PERMIS = [new URL(SITE).origin, 'https://appassets.androidplatform.net'] // site web et application Android
let tetes: Record<string, string> = { 'Access-Control-Allow-Origin': PERMIS[0], Vary: 'Origin', 'Access-Control-Allow-Headers': 'authorization, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' }
const rep = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { ...tetes, 'Content-Type': 'application/json' } })
class Refus extends Error {}
const PLANS = [4, 12, 20], TAILLES = ['S', 'M', 'L', 'XL']

Deno.serve(async (req: Request) => {
  const o = req.headers.get('Origin') || ''
  tetes = { ...tetes, 'Access-Control-Allow-Origin': PERMIS.includes(o) ? o : PERMIS[0] }
  if (req.method === 'OPTIONS') return new Response('ok', { headers: tetes })
  try {
    const { data: { user } } = await db.auth.getUser((req.headers.get('Authorization') || '').replace('Bearer ', ''))
    if (!user) return rep({ message: 'Connecte-toi d\'abord' }, 401)
    const { data: profil } = await db.from('profils').select('role,nom').eq('id', user.id).single()
    const { data: abo } = await db.from('abonnements').select('*').eq('client', user.id).maybeSingle()
    const q = await req.json(), admin = () => { if (profil?.role !== 'admin') throw new Refus('Réservé à l\'administrateur') }
    const client = async () => {
      if (abo?.stripe_client) return abo.stripe_client as string
      return (await stripe.customers.create({ email: user.email, name: profil?.nom || undefined, metadata: { client: user.id } }, { idempotencyKey: 'client-' + user.id })).id
    }
    const retours = { success_url: SITE + '?paiement=ok', cancel_url: SITE + '?paiement=annule' }
    const abonnement = () => { if (!abo?.stripe_abonnement) throw new Refus('Aucun abonnement en cours'); return abo.stripe_abonnement as string }

    switch (q.action) {
      case 'abonnement': {
        const plan = Number(q.plan), taille = String(q.taille)
        if (!PLANS.includes(plan) || !TAILLES.includes(taille)) throw new Refus('Formule inconnue')
        if (abo && ['actif', 'pause', 'impaye'].includes(abo.etat)) return rep({ url: await portail(await client()) })
        if (abo?.etat === 'resilie' && abo.stripe_abonnement && abo.renouvelle > Date.now()) { await stripe.subscriptions.update(abo.stripe_abonnement, { cancel_at_period_end: false }); return rep({ ok: true }) }
        const { data: montant } = await db.rpc('tarif', { p: plan, t: taille }), meta = { client: user.id, plan: String(plan), taille }
        const s = await stripe.checkout.sessions.create({ mode: 'subscription', locale: 'fr', customer: await client(), client_reference_id: user.id,
          line_items: [{ quantity: 1, price_data: { currency: 'eur', unit_amount: montant, recurring: { interval: 'month' }, product_data: { name: `Magamel, ${plan} repas par mois, taille ${taille}` } } }],
          metadata: meta, subscription_data: { metadata: meta }, ...retours })
        return rep({ url: s.url })
      }
      case 'supplement': {
        // le montant est recalculé à partir des commandes en attente, pas envoyé par le téléphone
        const { data: montant, error } = await db.rpc('montant_lot', { p_lot: q.lot, p_client: user.id })
        if (error || !montant) throw new Refus('Ce panier a expiré, confirme-le à nouveau')
        const s = await stripe.checkout.sessions.create({ mode: 'payment', locale: 'fr', customer: await client(), client_reference_id: user.id, expires_at: Math.floor(Date.now() / 1000) + 1860,
          line_items: [{ quantity: 1, price_data: { currency: 'eur', unit_amount: montant, product_data: { name: 'Supplément de commande' } } }],
          metadata: { client: user.id, lot: q.lot }, payment_intent_data: { metadata: { client: user.id, lot: q.lot } }, invoice_creation: { enabled: true }, ...retours }, { idempotencyKey: 'lot-' + q.lot })
        return rep({ url: s.url })
      }
      case 'portail': return rep({ url: await portail(await client()) })
      case 'pause': await stripe.subscriptions.update(abonnement(), { pause_collection: { behavior: 'void' } }); await db.from('abonnements').update({ etat: 'pause' }).eq('client', user.id); return rep({ ok: true })
      case 'reprise': await stripe.subscriptions.update(abonnement(), { pause_collection: '' }); await db.from('abonnements').update({ etat: 'actif' }).eq('client', user.id); return rep({ ok: true })
      case 'resilier': await stripe.subscriptions.update(abonnement(), { cancel_at_period_end: true }); await db.from('abonnements').update({ etat: 'resilie' }).eq('client', user.id); return rep({ ok: true })
      case 'relancer': {
        admin(); const { data: a } = await db.from('abonnements').select('stripe_client').eq('client', q.client).single()
        const l = await stripe.invoices.list({ customer: a!.stripe_client, status: 'open', limit: 1 }); if (!l.data[0]) throw new Refus('Aucune facture en attente')
        await stripe.invoices.sendInvoice(l.data[0].id!); return rep({ ok: true })
      }
      case 'rembourser': {
        admin(); const { data: p } = await db.from('paiements').select('*').eq('id', q.paiement).single(), cent = Math.round(Number(q.montant))
        if (!p || p.etat !== 'paye' || !String(p.id).startsWith('pi_') || !(cent > 0 && cent <= p.montant - p.rendu)) throw new Refus('Remboursement impossible')
        await stripe.refunds.create({ payment_intent: p.id, amount: cent }, { idempotencyKey: `remb-${p.id}-${p.rendu}-${cent}` }); return rep({ ok: true })
      }
      case 'compte_livreur': {
        const { data: l } = await db.from('livreurs').select('*').eq('id', user.id).single(); if (!l) throw new Refus('Dossier de livreur introuvable')
        const id = l.stripe_compte || (await stripe.accounts.create({ type: 'express', country: 'FR', email: user.email, capabilities: { transfers: { requested: true } }, metadata: { livreur: user.id } }, { idempotencyKey: 'livreur-' + user.id })).id
        if (!l.stripe_compte) await db.from('livreurs').update({ stripe_compte: id }).eq('id', user.id)
        return rep({ url: (await stripe.accountLinks.create({ account: id, type: 'account_onboarding', refresh_url: SITE, return_url: SITE })).url })
      }
      case 'verser': {
        admin(); const { data: l } = await db.from('livreurs').select('*').eq('id', q.livreur).single()
        if (!l?.stripe_compte) throw new Refus('Ce livreur n\'a pas encore relié son compte bancaire')
        // le solde est retiré d'abord, en une seule opération : deux appuis ne paient pas deux fois
        const { data: cent } = await db.rpc('vider_solde', { p_livreur: l.id }); if (!cent) throw new Refus('Rien à verser')
        try {
          const t = await stripe.transfers.create({ amount: cent, currency: 'eur', destination: l.stripe_compte, metadata: { livreur: l.id } })
          await db.from('paiements').insert({ id: t.id, client: l.id, nom: l.nom, montant: -cent, objet: 'Gains du livreur', type: 'versement', etat: 'paye', moyen: 'virement' })
        } catch (e) { await db.rpc('rendre_solde', { p_livreur: l.id, p_montant: cent }); throw e }
        return rep({ ok: true })
      }
      case 'supprimer': {
        if (abo?.stripe_abonnement && abo.etat !== 'resilie') await stripe.subscriptions.cancel(abo.stripe_abonnement)
        await db.rpc('effacer_client', { p_client: user.id }); await db.auth.admin.deleteUser(user.id); return rep({ ok: true })
      }
      default: throw new Refus('Demande inconnue')
    }
  } catch (e) {
    if (e instanceof Refus) return rep({ message: e.message }, 400)
    console.error(e); return rep({ message: 'Le paiement n\'a pas pu aboutir. Réessaie dans un instant.' }, 500)
  }
})
async function portail(customer: string) { return (await stripe.billingPortal.sessions.create({ customer, return_url: SITE })).url }
