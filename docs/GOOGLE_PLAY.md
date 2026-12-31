# Publier sur Google Play

Le workflow **Google Play** (`.github/workflows/google-play.yml`) produit l'AAB signé à déposer dans la Play Console. Il se lance à la main et n'envoie rien à Google. Le workflow **APK Android à partager** reste là pour les essais entre amis.

## 1. Créer la clé d'envoi, une seule fois

Dans un dossier hors du projet et hors d'un dossier synchronisé en clair :

```powershell
keytool -genkeypair -keystore empire-world-play.keystore -alias empire-world -keyalg RSA -keysize 4096 -validity 10000 -storetype PKCS12
```

`keytool` demande un mot de passe et un nom. Il sert pour la clé et pour le fichier.

**Sauvegarde.** Garder le fichier et son mot de passe à deux endroits, par exemple un gestionnaire de mots de passe et une clé USB rangée ailleurs. Google signe lui-même l'application livrée aux joueurs (Play App Signing) : une clé d'envoi perdue se remplace sur demande dans la Play Console, avec quelques jours d'attente.

## 2. Régler GitHub

Dépôt › Settings › Secrets and variables › Actions.

| Onglet | Nom | Valeur |
| --- | --- | --- |
| Secrets | `ANDROID_KEYSTORE_BASE64` | Le fichier de clé, en Base64 (commande ci-dessous) |
| Secrets | `ANDROID_KEYSTORE_PASSWORD` | Le mot de passe choisi |
| Secrets | `ANDROID_KEY_ALIAS` | `empire-world` |
| Variables | `ANDROID_PACKAGE` | L'identifiant définitif. Il ne change plus après le premier envoi |
| Variables | `EMPIRE_SERVER_URL` | L'adresse du serveur que l'application doit joindre |

La commande met la clé dans le presse-papiers, sans l'afficher :

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("empire-world-play.keystore")) | Set-Clipboard
```

## 3. Produire l'AAB

Actions › Google Play › Run workflow. Le fichier `EmpireWorld-GooglePlay` se télécharge en bas de la page de l'exécution.

- Le numéro de version est le nombre de commits. Il monte seul. « Majeur.mineur » vient de `empire/data/version.json`.
- Le workflow refuse un identifiant `com.example`, une clé absente, une adresse sans HTTPS.
- `tools/android-release.sh` prépare la copie du runner : Gradle, AAB, API 36, plugin de facturation. Le dépôt et `project.godot` ne changent pas.
- `tools/check_android.py` relit **le fichier produit** : version cible, identifiant, numéro, débogage coupé, permissions, absence du code de paiement web.
- Permissions admises : Internet, état du réseau, facturation Google, et pour les notifications : les afficher (accord du joueur), les reposer après un redémarrage, réveiller le téléphone pour les montrer. Toute autre arrête le workflow, ainsi que tout récepteur ouvert aux autres applications.
- `tools/android/notifications.py` pose le plugin de notifications dans la copie du runner (AAB et APK à partager). Il ferme ses récepteurs et retire ses permissions d'alarme exacte et d'économie de batterie, que Google n'admet que pour des agendas ou des réveils.
- Godot, ses modèles, le plugin et bundletool sont épinglés par version et SHA-256.

## 4. Play Console

1. Créer l'application, accepter Play App Signing, déposer l'AAB dans un test interne.
2. Créer les cinq produits intégrés, avec les identifiants et les prix de [PAIEMENTS.md](PAIEMENTS.md).
3. Déclarer l'adresse de suppression de compte : `<adresse du jeu>/v1/account/ui/?action=supprimer`.
4. Déclarer la politique de confidentialité : `<adresse du jeu>/v1/legal/confidentialite`.
5. Classification : signaler les achats intégrés et les tirages payants au contenu aléatoire. Public visé : 16 ans et plus.

**Test fermé obligatoire.** Un compte développeur personnel créé après le 13 novembre 2023 doit réunir **12 testeurs inscrits pendant 14 jours d'affilée** avant de demander la publication ([règle de Google](https://support.google.com/googleplay/android-developer/answer/14151465)). Ce test peut commencer avant les paiements.

## Vérifié et non vérifié

- Vérifié sur PC : la préparation des réglages, ses refus, puis un APK de production signé avec une clé jetable, passé par `check_android.py` (API 36, une seule permission, bibliothèques alignées sur 16 Ko).
- **Pas encore essayé : l'AAB par Gradle avec le plugin de facturation.** Il demande des téléchargements et une clé. La première exécution du workflow le dira.
