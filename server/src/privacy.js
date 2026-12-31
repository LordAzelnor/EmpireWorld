// Politique de confidentialité. Les valeurs saisies dans l'administration priment sur les variables PRIVACY_* du serveur.
// Le client insère ces textes avec textContent. BROUILLON à faire relire avant publication.
import { GRACE_DAYS, KEEP_BACKUP_DAYS, KEEP_MONTHS, KEEP_PROOF_YEARS } from './retention.js';

const todo = (what) => `[À compléter par l’éditeur : ${what}]`;

export function privacyNotice(config, legal = {}) {
  const v = (key, fallback, what) => legal[key]?.trim() || fallback || todo(what);
  const publisher = v('publisher', config.publisher, 'identité'), email = v('email', config.privacyContact, 'e-mail de contact');
  return [
    ['Responsable et contact', `${publisher}${legal.address?.trim() ? `, ${legal.address.trim()}` : ''}. Pour toute question sur tes données : ${email}.`],
    [
      'Compte et jeu',
      'Ton adresse e-mail sert à confirmer ton compte et à recevoir les messages de service. Ton pseudo, le nom de ta compagnie, ton avatar et tes annonces sont visibles des joueurs du monde. La session, la progression, les messages et les relations d’amis sont traités pour fournir le jeu (exécution du contrat). Un message privé est lu par son destinataire et, s’il est signalé, par la modération.',
    ],
    [
      'Achats',
      'Un achat enregistre l’offre, le prix, la date, le pays de facturation, la référence du paiement, ta confirmation de majorité et ta limite mensuelle. Ces données servent à livrer l’achat (contrat) et à respecter les obligations comptables et de protection du consommateur (obligation légale). Le numéro de ta carte n’est jamais reçu par le jeu.',
    ],
    [
      'Sécurité et modération',
      'Les signalements, les sanctions et les journaux techniques servent à protéger les joueurs et le service (intérêt légitime de l’éditeur). La version acceptée des conditions et sa date sont conservées comme preuve.',
    ],
    ['Offres facultatives', 'Les promotions par e-mail nécessitent ton accord et une adresse confirmée. Tu peux le retirer dans les paramètres ou depuis chaque message.'],
    [
      'Destinataires',
      `Les personnes habilitées de l’éditeur assurent l’assistance et la modération. Hébergement : ${v('host', '', 'hébergeur')}. Paiement sur le web : Stripe Payments Europe, qui reçoit ton adresse e-mail, le montant et tes données de paiement. Paiement sur Android : Google (Google Play), qui transmet au jeu la référence et l’état de l’achat. Autres prestataires : ${v('processors', config.privacyProcessors, 'prestataires, rôle et pays')}`,
    ],
    [
      'Conservation',
      [
        `Compte et progression : jusqu’à la suppression du compte, qui a lieu ${GRACE_DAYS} jours après ta demande.`, `Messages : ${KEEP_MONTHS} mois. Ceux d’un compte supprimé restent sous le nom « Joueur supprimé » pendant cette durée.`,
        `Journaux techniques : ${KEEP_MONTHS} mois. Sauvegardes : ${KEEP_BACKUP_DAYS} jours.`, `Preuves d’achat : ${KEEP_PROOF_YEARS} ans, même après la suppression du compte.`, `Demandes et consentements : ${v('keep_requests', '', 'durée')}`,
        'Formulaires temporaires : 30 minutes. Liens de confirmation : 24 heures.',
      ].join('\n'),
    ],
    ['Transferts hors Union européenne', v('transfers', config.privacyTransfers, 'pays et garanties')],
    [
      'Stockage et traceurs',
      'La version web utilise le stockage local du navigateur pour la session, les préférences et la partie solo. L’application utilise ses fichiers privés. Aucune publicité, aucun pixel de suivi, aucune mesure d’audience. Stripe et Google déposent leurs propres cookies sur leurs pages de paiement.',
    ],
    [
      'Tes droits',
      `Tu peux demander l’accès, la rectification ou l’effacement dans Paramètres › Compte, ou depuis la page publique ${new URL('/v1/account/ui/?action=supprimer', config.publicOrigin).href}. Tu peux aussi demander la limitation ou la portabilité, t’opposer à un traitement et retirer un accord, en écrivant à ${email}. Tu peux déposer une réclamation auprès de la CNIL (https://www.cnil.fr/fr/plaintes).`,
    ],
  ];
}
