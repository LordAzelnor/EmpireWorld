# Paiements en euros

Google Play Billing sur Android, Stripe Checkout sur le web. **Le serveur seul crédite**, après avoir vérifié le paiement auprès du prestataire. Aucune commande du jeu ne peut acheter une offre en euros.

## Ouvrir la vente

La vente reste fermée tant qu'un point manque. L'administration (Paiements) affiche ceux qui manquent.

1. Textes légaux complétés et publiés (Administration › Textes légaux).
2. Vente ouverte et pays choisis (Administration › Paiements). La Belgique est refusée.
3. Relais SMTP configuré : la confirmation par e-mail est obligatoire.
4. Clés d'au moins un prestataire, saisies sur le serveur, jamais dans le dépôt.

| Variable | Rôle |
| --- | --- |
| `PAYMENTS_LIVE` | `1` en production seulement, avec une clé Stripe réelle. Ailleurs `0`, avec une clé de test. Une clé du mauvais type ferme la vente |
| `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET` | Clé et secret du webhook Stripe |
| `GOOGLE_PLAY_CREDENTIALS` | Chemin du fichier JSON du compte de service, lisible par la passerelle seule |
| `GOOGLE_PLAY_PACKAGE` | Identifiant de l'application Android |

Hors production, seuls les comptes testeurs saisis dans l'administration peuvent commander : une carte de test donnerait sinon des jetons à tout le monde.

### Stripe

- Webhook : `https://<serveur>/v1/stripe/webhook`.
- Événements : `checkout.session.completed`, `checkout.session.expired`, `checkout.session.async_payment_succeeded`, `checkout.session.async_payment_failed`, `charge.refunded`, `charge.dispute.created`, `charge.dispute.closed`, `refund.failed`.
- Les tirages au hasard font partie des activités que Stripe soumet à accord écrit ([liste officielle](https://stripe.com/legal/restricted-businesses)). À obtenir avant d'encaisser.

### Google Play

- Un produit intégré par offre, avec **le même identifiant que l'offre** : `fondateur`, `jetons_80`, `bourse_imperiale`, `jetons_550`, `jetons_1200`. Prix identiques à `empire/data/boutique.json`.
- Pays de vente : France seulement, dans la Play Console.
- Le compte de service a besoin des droits « Voir les données financières » et « Gérer les commandes ».

## Déroulement d'un achat

`created` → `paid` → `credited`, puis au besoin `refund_requested`, `refunding`, `refunded` ou `disputed`.

1. Le joueur a activé les achats : majorité confirmée, limite mensuelle facultative.
2. Commande : le serveur vérifie le prix, la limite, les conditions acceptées et la demande de livraison immédiate. L'offre est figée.
3. Paiement chez Stripe ou Google Play.
4. Preuve : webhook signé, ou lecture de l'achat auprès de Google. Le montant, la devise, la commande et le pays doivent concorder.
5. Livraison par une commande interne du monde. Le crédit, l'état de l'achat, le registre des jetons et l'e-mail sont écrits dans une seule transaction.
6. Google Play : l'achat est consommé après la livraison, sinon Google le rembourse au bout de trois jours.

| Cas | Effet |
| --- | --- |
| Notification reçue plusieurs fois | Une seule livraison |
| Arrêt entre le paiement et le crédit | Livré au redémarrage |
| Effectif complet | Achat en attente, livré dès qu'un poste se libère |
| Pays hors de la liste | Remboursé en entier, rien n'est livré |
| Pack Fondateur payé deux fois | Le second est remboursé |
| Montant ou commande différents | Rien n'est livré, compte signalé |

## Provenance des jetons

`token_lots` garde chaque lot : solde d'ouverture, don ou achat. Les plus anciens sont dépensés d'abord. Le solde du jeu fait foi : tout écart devient une dépense ou un don, et le registre ne bloque jamais une partie.

Les jetons ne changent jamais de joueur. Ils bougent seulement par la boutique, l'accélération, les récompenses et l'administration.

## Rétractation, remboursement, litige

- **14 jours**, dans Boutique › Mes achats ou sur la page publique du compte. Un délai qui finit un week-end court jusqu'au lundi.
- Offre de jetons : les jetons restants sont repris et remboursés au prorata.
- Offre mixte (Pack Fondateur) : la demande est reçue, l'éditeur fixe le montant dans l'administration.
- Google Play n'accepte par son API qu'un remboursement intégral. Un remboursement partiel se fait à la main dans la Play Console, puis se marque « fait » dans l'administration.
- Remboursement ou litige décidé par le prestataire : les jetons restants de cet achat sont retirés, rien d'autre n'est repris, le compte est signalé.

## Limite de dépense

Mois civil, heure de Paris. Baisser la limite prend effet tout de suite. L'augmenter ou la retirer prend effet au mois suivant (**à confirmer**).

## Essais

`server/test/payments.test.js` simule Stripe et Google, sans appel extérieur. Pour un essai réel en mode test : clés de test Stripe, `stripe listen --forward-to <serveur>/v1/stripe/webhook`, carte `4242 4242 4242 4242` ; côté Google, des testeurs de licence.
