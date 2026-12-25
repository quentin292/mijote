# Clairemomix

Votre carnet de recettes personnel : importez une recette vue sur Instagram, TikTok, YouTube, Pinterest, Facebook ou un site de cuisine, organisez-la, cuisinez-la pas à pas, planifiez vos repas et faites vos courses. Tout reste **sur vos appareils** : pas de compte, pas de cloud, pas de publicité. Si vous le souhaitez, vos appareils peuvent aussi être reliés par **votre Google Drive**.

Applications : **Windows**, **macOS**, **iPhone/iPad** (et Android en bonus). Interface entièrement en français.

---

## Installer

Téléchargez la dernière version dans **[Releases](https://github.com/quentin292/mijote/releases/latest)**. Ensuite, l'application se met à jour toute seule (voir plus bas).

Pour publier une nouvelle version : changez `version:` dans `pubspec.yaml` et `appVersion` dans `lib/app/version.dart`, puis poussez un tag `vX.Y.Z` : GitHub Actions construit et publie les installateurs.

### Windows
1. Téléchargez `Clairemomix-x.y.z-Windows-Installation.exe`.
2. Lancez-le. L'installation se fait pour votre compte, sans droits administrateur. Windows SmartScreen peut afficher « Windows a protégé votre ordinateur » car l'application n'est pas signée par un certificat payant : cliquez sur **Informations complémentaires** → **Exécuter quand même**.
3. L'installateur crée le raccourci du **menu Démarrer** et, si la case est cochée, celui du **Bureau**.
4. Pour l'**épingler à la barre des tâches** : clic droit sur l'icône Clairemomix (menu Démarrer ou barre des tâches pendant que Clairemomix est ouvert) → **Épingler à la barre des tâches**. Windows interdit aux installateurs de le faire automatiquement.
5. Au premier lancement, Windows peut demander d'autoriser Clairemomix sur le réseau : acceptez pour les **réseaux privés** (nécessaire à la synchronisation avec vos autres appareils).

Désinstallation : *Paramètres Windows → Applications → Clairemomix → Désinstaller*. Vos recettes sont conservées, sauf si vous choisissez de les supprimer quand la question est posée.

Une version **portable** (`…-Windows-portable.zip`) est aussi fournie : décompressez et lancez `clairemomix.exe`.

### macOS
1. Téléchargez `Clairemomix-macOS.zip`, décompressez-le et glissez **Clairemomix** dans *Applications*.
2. L'application n'est pas notariée par Apple : au premier lancement, faites **clic droit → Ouvrir**, puis **Ouvrir**. (Sur macOS 15 et plus : *Réglages système → Confidentialité et sécurité → Ouvrir quand même*.)

### iPhone / iPad : page web (le plus simple)
Rien à installer, ni Mac, ni Sideloadly. Il faut que l'ordinateur soit relié à Google Drive (voir *Google Drive* plus bas).
1. Sur l'ordinateur : *Paramètres → Synchronisation → Relier un iPhone*.
2. Scannez le code avec l'iPhone, ouvrez le lien dans **Safari**, puis **Partager → Sur l'écran d'accueil**.
3. Ouvrez Clairemomix avec sa nouvelle icône : vos recettes arrivent.

La page s'ouvre aussi sans connexion après une première visite. Elle importe seule, sans l'ordinateur :
- un texte collé, sans rien activer ;
- avec Claude (*Paramètres → Import et IA*, une clé API réservée au téléphone) : l'adresse d'un site de cuisine, des captures d'écran, ou une recette similaire cherchée d'après le nom du plat.

Une page web ne peut ni lire une vidéo TikTok, Instagram ou YouTube, ni en écouter le son : yt-dlp et Whisper n'existent que sur ordinateur. Faites une capture d'écran de la légende, ou choisissez « Laisser mon ordinateur essayer » : il complétera la recette dès que Clairemomix y sera ouvert.

### iPhone / iPad : application
Apple n'autorise l'installation d'une application hors App Store que si elle est **signée**. Deux possibilités :
- **Avec un Mac et Xcode (gratuit)** : ouvrez `ios/Runner.xcworkspace`, choisissez votre identifiant Apple dans *Signing & Capabilities*, branchez l'iPhone et lancez. Avec un compte gratuit, l'application doit être réinstallée tous les 7 jours ; avec le programme développeur Apple (99 €/an), elle est valable 1 an et peut passer par TestFlight.
- **Sans Mac** : le fichier `Clairemomix-iOS-non-signe.ipa` produit par GitHub Actions peut être installé avec un outil de signature comme Sideloadly ou AltStore (compte Apple gratuit, renouvellement tous les 7 jours).

### Android
Installez `Clairemomix-Android.apk` (autorisez l'installation depuis cette source).

---

## Ce que fait Clairemomix

| Domaine | Fonctionnalités |
|---|---|
| **Import intelligent** | Lien Instagram, TikTok, YouTube, Pinterest, Facebook ou site web. Détection de la plateforme, lecture des données publiques (données structurées schema.org, légende, description, sous-titres YouTube), puis analyse locale du texte. Statut *Extraction réussie / partielle / Informations à compléter*, éléments douteux signalés, **aperçu modifiable avant enregistrement**. Le lien d'origine est **toujours** conservé. Mode « Texte » pour les légendes inaccessibles et, avec Claude, mode « Images » pour les captures d'écran. Si la publication ne donne pas la recette, Claude en cherche une similaire sur d'autres sites ; elle n'est reprise que si elle est confirmée par une seconde source ou vient du même auteur, sinon elle est seulement proposée. |
| **Fiche recette** | Photo, catégorie, portions, temps, difficulté, note, ingrédients (quantité + unité), étapes, notes, source, historique. Changement du nombre de personnes avec conversion des quantités et fractions (« 1 ½ c. à soupe »). |
| **Mode cuisine** | Une étape à la fois, texte agrandissable, précédent/suivant (flèches du clavier), ingrédients à portée, étapes à cocher, écran maintenu allumé. |
| **Thermomix TM7** | *Plus d'actions → Adapter pour Thermomix TM7* : propose une copie avec durée, température, vitesse et sens inverse par étape. Vous relisez et corrigez avant d'enregistrer ; l'original reste intact. |
| **Organisation** | Catégories personnalisables et réordonnables, collections, étiquettes, favoris, corbeille restaurable. |
| **Recherche** | Nom, ingrédient, catégorie, collection, étiquette, temps, difficulté, note, date. **« Que cuisiner ? »** : à partir de vos ingrédients, classement par pertinence avec les ingrédients manquants ; recherche en phrase (« un dessert rapide au chocolat »). Uniquement dans votre bibliothèque : aucune recette n'est inventée. |
| **Courses** | Liste générée depuis des recettes ou le planning, quantités compatibles additionnées (g + kg…), incompatibles signalées, rayons, ajout manuel, cases à cocher, copie. |
| **Planning** | Semaine (petit-déjeuner, déjeuner, dîner) et mois, glisser-déposer, notes libres, liste de courses de la semaine. |
| **Suivi** | Notes 5 étoiles, commentaires, historique de cuisine, dernière réalisation, nombre de fois cuisinée. |
| **Doublons** | Détection par lien, titre, ingrédients et source : *Annuler, Remplacer, Fusionner, Enregistrer quand même*. Rien n'est supprimé automatiquement. |
| **Apparence** | Cinq palettes de couleurs (Sauge, Terracotta, Océan, Prune, Ardoise), en clair et en sombre, dans *Paramètres → Apparence*. Sur ordinateur, la fenêtre retient sa taille et sa position. |
| **Sauvegarde** | Export/restauration (ZIP : JSON ouvert + photos), sauvegarde automatique quotidienne (10 conservées), restauration **par fusion sans perte**. |
| **Transcription audio** | Si la légende ne contient pas la recette, les sous-titres publics de la vidéo sont lus (YouTube, TikTok). À défaut, l'audio de la vidéo est transcrit **sur l'appareil** avec Whisper (modèle « Rapide » 141 Mo ou « Précis » 465 Mo, téléchargé une fois). Ingrédients et étapes tirés de l'oral marqués « à vérifier », transcription complète dans les notes. À activer dans *Paramètres → Import et IA*. |
| **Mises à jour** | Vérification à chaque lancement (puis toutes les 6 h). Windows : téléchargement en arrière-plan puis installation silencieuse automatique après un compte à rebours de 15 s (bouton « Plus tard » : installation au lancement suivant), relance automatique. macOS, iPhone, Android : la nouvelle version est signalée avec un lien. yt-dlp est mis à jour chaque semaine. |
| **Synchronisation** | Directe entre vos appareils sur le même réseau, chiffrée, automatique (voir plus bas). |

### Ce qui n'est pas possible (et pourquoi)
- **Instagram et Facebook** bloquent souvent la lecture des publications sans compte connecté. Avec yt-dlp (sur ordinateur) la légende et l'audio restent souvent récupérables ; sinon Clairemomix le dit, garde le lien, et propose d'autres moyens (captures d'écran, texte, nom du plat).
- **Transcription sur iPhone** : impossible dans la page web. Avec l'application installée, elle fonctionne pour YouTube et TikTok ; Instagram et Facebook demandent yt-dlp, qui n'existe que sur ordinateur.
- **Menu Partager sur iPhone** : il nécessite une extension iOS native à créer dans Xcode. En attendant : copiez le lien puis ouvrez Clairemomix (il propose automatiquement le lien copié), ou utilisez un raccourci iOS qui ouvre `mijote://importer?url=<lien>`. Sur Android, Clairemomix apparaît directement dans le menu Partager.
- **Adaptation Thermomix** : non officielle, sans lien avec Vorwerk et non certifiée. Les valeurs « suggestion » combinent des repères Vorwerk par aliment (2021 et 2023, avant le TM7) et les limites du TM7 (manuel de 2025) : à vérifier avant de cuisiner. Ce que l'application ne sait pas régler reste vide ou signalé « hors Thermomix » / « non convertie ». Rien n'est envoyé à Cookidoo ni à l'appareil.

---

## Confidentialité

- Stockage **local** (base SQLite dans le dossier de l'application), copié dans votre Google Drive seulement si vous le reliez. Pas de compte, pas de publicité, pas de revente, pas d'envoi silencieux.
- Lors d'un import, Clairemomix télécharge uniquement la **page publique** du lien fourni, comme un navigateur.
- **IA désactivée par défaut** : l'analyse est locale, sans clé API. Option possible dans *Paramètres → Import et IA* :
  - **Ollama** (modèle local sur votre ordinateur ou votre réseau) : rien ne sort de chez vous ;
  - **service compatible OpenAI** (LM Studio en local, ou un service distant comme OpenAI ou Mistral).
  
  Si l'une de ces deux IA est activée, seul le **texte public de la recette importée** (12 000 caractères maximum) lui est envoyé, et seulement si l'analyse locale ne suffit pas. Jamais votre bibliothèque, vos notes, vos photos, votre planning ni vos courses. La réponse de l'IA est vérifiée : un ingrédient absent du texte d'origine est marqué comme incertain.
- **Photo ou dessin du plat** (bouton de la fiche en modification) :
  - *À l'import* : si la source ne donne pas d'image, le nom du plat est envoyé à ces mêmes banques pour trouver une vraie photo. Elle n'est gardée que si tous les mots du titre s'y retrouvent ; sinon la recette montre le dessin.
  - *Photos* : le nom du plat, traduit en anglais sur l'appareil, est envoyé à Wikimedia Commons et Openverse quand vous lancez la recherche. Sur ordinateur, Pexels s'y ajoute si vous collez votre clé gratuite ; elle reste dans le coffre sécurisé de l'ordinateur. L'auteur et la licence de la photo choisie sont ajoutés aux notes.
  - *Internet* : le nom du plat est envoyé à Google Images quand vous ouvrez la recherche. Sur ordinateur, l'app télécharge la photo dont vous collez l'adresse.
  - *Dessin* : choisi sur l'appareil d'après le titre et les ingrédients, rien n'est envoyé. Il s'affiche aussi sur toute recette sans photo. Dessins : [Fluent Emoji](https://github.com/microsoft/fluentui-emoji) de Microsoft, licence MIT (`assets/dessins/LICENSE.txt`).
- **Assistant Claude, désactivé par défaut** (*Paramètres → Import et IA*), avec votre propre clé API Anthropic. Une fois activé, ces textes **quittent l'appareil** vers Anthropic :
  - import Instagram ou TikTok, à chaque fois : légende et transcription, 12 000 caractères maximum ;
  - comparaison avec d'autres recettes, à chaque import relu par Claude (réglable) : la recette importée et vos noms de catégories. Claude cherche alors le plat sur le Web (deux recherches au plus, environ 1 à 4 centimes). Les portions, temps, quantités et précisions ajoutés sont marqués « estimé » et les sites cités dans les notes ;
  - publication sans recette, ou nom de plat que vous tapez : la légende ou ce nom, pour chercher une recette similaire et ouvrir les pages trouvées ;
  - captures d'écran : les images que vous choisissez, six au plus ;
  - autre lien : sur ordinateur, si l'import est incomplet et sur demande, le texte trouvé sur la page ; dans la page web, l'adresse du site, que Claude ouvre ;
  - question sur une recette : la question et cette recette ; sur la bibliothèque : trois recettes au plus, choisies sur l'appareil ;
  - étape Thermomix, sur demande : l'étape et la liste d'ingrédients.

  Jamais envoyés : photos de vos recettes, son des vidéos, notes, commentaires, planning, courses. Une réponse sans extrait retrouvé dans la recette est remplacée par « information non disponible ».
- **Budget Claude** : 5 € par mois au maximum, réglable, compté par appareil. Un appel dont le coût maximal dépasse le reste n'est pas envoyé. C'est une estimation hors taxes, 1 $ comptant pour 1 € : elle ne garantit pas votre facture. Fixez aussi une limite de dépenses dans la [Console Anthropic](https://platform.claude.com/).
- **Transcription audio** : le modèle Whisper est téléchargé depuis Hugging Face (vérifié par SHA-256) ; l'audio est récupéré depuis la plateforme de la vidéo, transcrit localement puis supprimé. Rien n'est envoyé à un service de transcription.
- **Mises à jour** : simple lecture publique des versions sur GitHub (`api.github.com`), sans aucune donnée personnelle. Désactivable dans *Paramètres → À propos*.
- La **clé API** éventuelle est stockée dans le coffre sécurisé du système (Gestionnaire d'identification Windows, Trousseau Apple). Elle n'est jamais dans le code source, la base, les sauvegardes ni la synchronisation. La page web n'a pas de coffre : la clé y est gardée dans le navigateur du téléphone, moins bien protégée. Utilisez une clé à part, avec une limite de dépenses.

---

## Google Drive

Facultatif : relie l'ordinateur et l'iPhone où qu'ils soient, sans serveur et sans Google Apps Script. À préparer une seule fois, gratuitement :

1. Dans [Google Cloud](https://console.cloud.google.com/), créez un projet et activez **Google Drive API**.
2. Dans **Google Auth Platform**, remplissez l'écran de connexion (audience **Externe**). Dans **Branding**, indiquez la [page d'accueil](https://quentin292.github.io/mijote/), les [règles de confidentialité](https://quentin292.github.io/mijote/confidentialite.html), les [conditions d'utilisation](https://quentin292.github.io/mijote/conditions.html) et le domaine `quentin292.github.io`, puis **publiez l'application** dans **Audience**. En mode test, Google coupe la connexion au bout de 7 jours.
3. Dans **Clients**, créez un client de type **Application de bureau**.
4. Dans Clairemomix sur l'ordinateur, *Paramètres → Synchronisation → Google Drive* : collez l'ID client et le code secret, puis connectez-vous.

Ce qu'il faut savoir :
- Clairemomix n'a accès qu'à son dossier caché dans Drive (autorisation `drive.appdata`), jamais au reste.
- Recettes, photos, planning, courses et historique y sont copiés, **sans chiffrement supplémentaire** : ils sont protégés par votre compte Google. La clé Claude et les réglages n'y vont pas.
- Le code affiché pour relier l'iPhone donne accès à ce dossier : ne le partagez pas. Pour retirer tous les accès, supprimez Clairemomix dans [les connexions de votre compte Google](https://myaccount.google.com/connections).

La page web est publiée par GitHub Actions sur GitHub Pages à chaque ajout sur `main` (*Settings → Pages → Source : GitHub Actions*). Elle est publique, mais ne contient aucune recette.

---

## Synchronisation locale entre appareils

Pas de serveur : chaque appareil Clairemomix est à la fois client et serveur sur le **réseau local** (port TCP 47862, découverte Bonjour/mDNS `_mijote._tcp`).

1. *Paramètres → Synchronisation* sur le premier appareil : **Afficher un code** (valable 3 minutes).
2. Sur le second : **Saisir un code**, choisir l'appareil détecté (ou taper son adresse IP) et le code.
3. C'est tout : ensuite, dès que les deux appareils sont sur le même réseau avec Clairemomix ouvert, ils se synchronisent quelques secondes après chaque modification, puis toutes les 2 minutes.

Fonctionnement :
- L'appairage dérive une clé (PBKDF2) du code ; les échanges sont ensuite **chiffrés AES-256-GCM** avec un secret partagé propre à la paire.
- Chaque élément porte une **horloge logique hybride** ; la version la plus récente l'emporte. Les suppressions sont propagées (corbeille restaurable).
- **Aucune perte** : si une recette a été modifiée sur deux appareils avant leur synchronisation, la version écartée est conservée dans *Paramètres → Synchronisation → Modifications simultanées* (« Utiliser cette version », « Garder les deux », « Ignorer »).
- Les photos sont transférées et vérifiées par empreinte SHA-256.

Limites : sur iPhone/iPad, la synchronisation n'a lieu que lorsque l'application est ouverte (iOS n'autorise pas de serveur en arrière-plan). Hors du réseau local, reliez Google Drive ou utilisez l'export/restauration de sauvegarde (fusion sans perte).

---

## Développement

Prérequis : Flutter 3.50 (stable).

```bash
flutter pub get
dart run build_runner build   # régénère la base Drift si le schéma change
flutter test                  # tests unitaires et de synchronisation
flutter run -d windows        # ou macos, ios, linux, chrome
```

Architecture détaillée : [ARCHITECTURE.md](ARCHITECTURE.md).
