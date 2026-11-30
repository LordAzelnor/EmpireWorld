# Comptes et vérification de l’adresse

## Mise en service

Depuis `server/`, installer les dépendances avec `npm ci` et appliquer la migration sur l’URL directe de PostgreSQL avec `npm run migrate`. La migration `0007_identite_et_confidentialite` préserve toutes les sociétés existantes. Le délai d’un compte historique commence à sa première connexion ou reprise de session authentifiée après migration.

Configurer `PUBLIC_ORIGIN` avec l’origine HTTPS qui sert la passerelle, `SMTP_URL` avec le relais autorisé et `MAIL_FROM` avec l’expéditeur authentifié. La configuration provisoire retient SOVR et son contact public `contact@sovr.fr`. La boîte doit être surveillée et le domaine d’expédition autorisé par le relais. Les secrets restent dans l’environnement du service. Les routes `/v1/account/*`, `/v1/email/*`, `/v1/profiles*` et `/v1/privacy` doivent atteindre la passerelle. Le Web embarque le formulaire dans le jeu. L’application native ouvre le même formulaire dans le navigateur, puis reprend le résultat à son retour.

Les confirmations attendent dans PostgreSQL si le relais est indisponible. La passerelle retente leur remise, avec un délai croissant plafonné à une heure. Pour superviser la file sans afficher de donnée personnelle, utiliser `SELECT count(*), min(send_due) FROM account_emails WHERE send_due IS NOT NULL;`. Un lien dure 24 heures. Renvoi et correction sont limités à une demande par minute et par compte et remplacent le lien précédent. Pour une adresse déjà confirmée, la précédente demeure active jusqu’à la validation de la nouvelle.

Le délai de jeu est calculé par le serveur à la même heure civile sept jours plus tard dans le fuseau IANA du navigateur à l’inscription (fuseau de repli Europe/Paris). L’instant absolu est conservé en base. Chaque appareil l’affiche en heure locale. La passerelle contrôle l’échéance sur les requêtes de jeu et la connexion WSS. Le compte et sa progression restent disponibles après confirmation.

## Confidentialité et demandes

La politique est accessible depuis l’inscription et les paramètres. Le jeu utilise Godot, HTTPS/WSS et PostgreSQL. Sur Web, Godot conserve ses fichiers utilisateur dans IndexedDB. En natif, ils résident dans le stockage privé de l’application. La session mémorise le jeton, le pseudo et le serveur. Les préférences et la sauvegarde solo sont distinctes. Le formulaire utilise des champs HTML locaux, des autorisations temporaires et des requêtes sans cookies. Le logo public est recadré et réencodé en PNG. Le code livré ne charge aucun SDK de publicité ou de mesure d’audience, ni pixel de suivi dans les e-mails. La rubrique Confidentialité explique ces usages et présente séparément l’abonnement aux offres. Toute activation future de traceurs facultatifs demande de réévaluer les choix nécessaires avant leur chargement. [Règles CNIL sur les traceurs](https://www.cnil.fr/fr/cookies-et-autres-traceurs/que-dit-la-loi)

Les responsables habilités relèvent les tickets avec `SELECT id, account_id, kind, details, created_at FROM privacy_requests WHERE completed_at IS NULL ORDER BY created_at;`. Le joueur reçoit une référence et peut aussi écrire au contact affiché. Répondre par un canal vérifié, traiter la demande sur les données concernées, puis renseigner `completed_at`. Le bouton d’effacement enregistre une demande à instruire. [Information des personnes](https://www.cnil.fr/fr/conformite-rgpd-information-des-personnes-et-transparence)

Avant publication client, remplacer l’éditeur provisoire par son identité légale et ses coordonnées. Compléter les variables `PRIVACY_PUBLISHER`, `PRIVACY_CONTACT`, `PRIVACY_PROCESSORS`, `PRIVACY_TRANSFERS` et `PRIVACY_RETENTION` avec les prestataires et régions effectivement utilisés, le prestataire SMTP, les garanties de transfert, les durées de sauvegarde et de purge ainsi que le contact du DPO s’il est désigné. Le staging documenté utilise une passerelle à Paris, Cloudflare et Neon à Francfort. Contrôler la configuration CDN du domaine final et vérifier la remise réelle du premier e-mail.

## Promotions

La case facultative est décochée à l’inscription. Le libellé de la version `2026-11-30` est « Je souhaite recevoir par e-mail les offres et promotions d’Empire World. » Le compte conserve le choix courant, la date et la version. Les changements sont historisés. Le retrait est disponible depuis chaque offre ou dans les paramètres. [Prospection commerciale par e-mail](https://www.cnil.fr/fr/la-prospection-commerciale-par-courrier-electronique-sms-mms-et-automate-dappel)

Pour remettre une offre à un compte, l’équipe autorisée peut exécuter depuis `server/` la commande `node scripts/send-promotion.js ID_COMPTE "Sujet" offre.txt`. Le service vérifie l’adresse confirmée et l’accord sous verrou au moment de l’envoi et ajoute le lien de désinscription. Les confirmations de service utilisent une file indépendante des promotions. [Vérification d’adresse selon OWASP](https://cheatsheetseries.owasp.org/cheatsheets/Email_Validation_and_Verification_Cheat_Sheet.html)

## Vérifications de livraison

La suite de la passerelle s’exécute depuis `server/` avec `npm test` et un binaire Godot indiqué dans `GODOT_BIN`. Elle démarre une base PostgreSQL et un serveur de monde temporaires. Le scénario `test/account.test.js` contrôle notamment les points suivants.

- L’adresse privée, les doublons, le renvoi limité, le lien expiré ou déjà consommé et la conservation de l’adresse active pendant une correction.
- L’instant précédant l’échéance, l’échéance exacte sur HTTP et WSS, la fermeture d’une connexion inactive, le retour après une absence et les sept jours calendaires à travers le changement d’heure.
- La reprise d’une société historique, la conservation des parcelles, du stock produit et des employés après renommage, ainsi que la continuité des conversations et des mentions après changement de pseudo.
- Les changements du logo et du mot de passe, la preuve de consentement datée, l’exclusion des adresses non confirmées et l’arrêt des promotions après le lien de désinscription.

Deux sessions indépendantes ont exercé le jeu Web avec Chromium tactile en 844 × 390 et Firefox sur PC. Le premier joueur a importé un logo, corrigé des mots de passe différents puis un pseudo déjà pris et fondé la compagnie avec le nom prévu. Dans les paramètres, il a changé le pseudo et le nom, remplacé puis retiré le logo, changé le mot de passe et l’adresse, retiré son accord aux offres et reçu la référence d’une demande d’accès. Un fichier image illisible a laissé le logo précédent visible. Après réouverture, les valeurs ont été relues depuis le compte. Firefox a retrouvé le nouveau pseudo, le nom et l’état du logo dans la fiche publique. La dernière connexion a dépassé le délai du scénario groupé. Rejouée seule dans un profil Firefox vierge, elle a obtenu HTTP 200 avec le nouveau pseudo et le nouveau mot de passe et ouvert le monde depuis le formulaire Godot. Le formulaire a conservé l’accès à la saisie et au bouton de création lors d’une réduction simulée de la hauteur à 225 pixels. Pendant ce parcours, les requêtes observées visaient les services locaux du jeu, la vérification du navigateur a trouvé zéro cookie et le formulaire n’avait créé aucune entrée dans localStorage.

Sur l’export Web Godot 4.7.2, le parcours WebKit en paysage émulé a couvert la saisie des cinq champs, le passage au suivant, le refus des offres, la fondation, puis le blocage au retour sur un compte de test arrivé à échéance. La confirmation dans un autre onglet a rendu l’accès au jeu à la session ouverte, qui a retrouvé son pseudo et sa compagnie dans le profil personnel. Les messages ont été capturés localement. Une remise SMTP a également été vérifiée sur un relais de test en boucle locale.

Les exports Web et APK Android de débogage ont été compilés avec Godot 4.7.2. La vérification des claviers logiciels sur des téléphones Android et iOS physiques, de l’exécution de l’APK natif et de la livraison dans des boîtes réelles avec le relais retenu reste à effectuer.

La suite serveur compte 12 tests réussis, dont 47 vérifications avec le client Godot. Les suites Godot ont réussi 2 027 vérifications des règles, 333 d’interface, 138 multijoueur et 17 de sauvegarde solo. La suite multijoueur signale à sa sortie les mêmes 19 objets et cinq ressources encore en mémoire sur la branche de base et sur la branche livrée.
