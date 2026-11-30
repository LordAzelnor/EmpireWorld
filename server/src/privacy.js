// Les valeurs de déploiement sont du texte, inséré avec textContent par le client.
export function privacyNotice(config) {
  return [
    [
      'Éditeur et contact',
      [
        config.publisher || 'Identité légale de l’éditeur à compléter avant publication.',
        config.privacyContact ||
          'Contact public à compléter. Les demandes sont accessibles dans Paramètres → Confidentialité.',
      ].join(' '),
    ],
    [
      'Compte et jeu',
      'Ton adresse privée sert à confirmer ton compte et recevoir les messages de service. Le pseudo, le nom de compagnie et l’avatar sont publics dans le monde. La session, la progression et les échanges sont traités pour exécuter le service demandé. Les participants reçoivent leurs messages privés.',
    ],
    [
      'Sécurité et droits',
      'La prévention des abus et la sécurité des sessions relèvent de l’intérêt légitime de l’éditeur. Le suivi des demandes de droits répond à ses obligations légales.',
    ],
    [
      'Offres facultatives',
      'Les promotions nécessitent ton consentement et une adresse confirmée. Tu peux retirer cet accord dans les paramètres ou depuis chaque offre.',
    ],
    [
      'Destinataires',
      config.privacyProcessors ||
        'Le profil public est visible des joueurs du monde. Les personnes habilitées de l’éditeur assurent le support. Sur le staging, la passerelle est à Paris, Cloudflare relaie les connexions et Neon héberge PostgreSQL à Francfort. Infomaniak reçoit l’adresse destinataire et le contenu du message pour acheminer les e-mails de service et, avec ton accord, les offres.',
    ],
    [
      'Conservation',
      config.privacyRetention ||
        'Le compte, la progression et les messages sont conservés pendant la vie du compte et le traitement de sa clôture. Les formulaires temporaires expirent après 30 minutes, les liens de confirmation après 24 heures, et les sessions après la durée configurée par le serveur. La preuve de consentement et les demandes sont conservées pour justifier les choix et le traitement des droits. Les délais de purge des archives et des sauvegardes restent à préciser.',
    ],
    [
      'Transferts',
      config.privacyTransfers ||
        'Pays de traitement et garanties applicables aux transferts hors EEE à préciser avec les prestataires avant publication.',
    ],
    [
      'Stockage et traceurs',
      'Le client Web utilise le stockage local Godot (IndexedDB) pour la session, les préférences et la sauvegarde solo. L’application native utilise ses fichiers privés. Le jeu n’intègre aucun SDK publicitaire, pixel de suivi ni outil de mesure d’audience. Aucun traceur facultatif à activer.',
    ],
    [
      'Tes droits',
      'Demande l’accès, la rectification ou l’effacement dans Paramètres → Confidentialité. Tu peux également demander la limitation, la portabilité ou exercer ton opposition auprès de l’éditeur, retirer ton consentement et déposer une réclamation auprès de la CNIL (www.cnil.fr).',
    ],
  ];
}
