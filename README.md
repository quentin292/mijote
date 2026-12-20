# Clairemomix

Votre carnet de recettes personnel : importez une recette vue sur Instagram, TikTok, YouTube, Pinterest, Facebook ou un site de cuisine, organisez-la, cuisinez-la pas à pas, planifiez vos repas et faites vos courses. Tout reste **sur vos appareils** : pas de compte, pas de cloud, pas de publicité.

Applications : **Windows**, **macOS**, **iPhone/iPad** (et Android en bonus). Interface entièrement en français.

---

## Installer

Les applications sont construites automatiquement par GitHub Actions à chaque envoi sur `main` (onglet **Actions** → dernière exécution → section *Artifacts*) et publiées dans **Releases** pour chaque version `v*`.

### Windows
1. Téléchargez `Clairemomix-x.y.z-Windows-Installation.exe`.
2. Lancez-le. Windows SmartScreen peut afficher « Windows a protégé votre ordinateur » car l'application n'est pas signée par un certificat payant : cliquez sur **Informations complémentaires** → **Exécuter quand même**.
3. L'installateur crée le raccourci du **menu Démarrer** et, si la case est cochée, celui du **Bureau**.
4. Pour l'**épingler à la barre des tâches** : clic droit sur l'icône Clairemomix (menu Démarrer ou barre des tâches pendant que Clairemomix est ouvert) → **Épingler à la barre des tâches**. Windows interdit aux installateurs de le faire automatiquement.
5. Au premier lancement, Windows peut demander d'autoriser Clairemomix sur le réseau : acceptez pour les **réseaux privés** (nécessaire à la synchronisation avec vos autres appareils).

Désinstallation : *Paramètres Windows → Applications → Clairemomix → Désinstaller*. Vos recettes sont conservées, sauf si vous choisissez de les supprimer quand la question est posée.

Une version **portable** (`…-Windows-portable.zip`) est aussi fournie : décompressez et lancez `clairemomix.exe`.

### macOS
1. Téléchargez `Clairemomix-macOS.zip`, décompressez-le et glissez **Clairemomix** dans *Applications*.
2. L'application n'est pas notariée par Apple : au premier lancement, faites **clic droit → Ouvrir**, puis **Ouvrir**. (Sur macOS 15 et plus : *Réglages système → Confidentialité et sécurité → Ouvrir quand même*.)

### iPhone / iPad
Apple n'autorise l'installation d'une application hors App Store que si elle est **signée**. Deux possibilités :
- **Avec un Mac et Xcode (gratuit)** : ouvrez `ios/Runner.xcworkspace`, choisissez votre identifiant Apple dans *Signing & Capabilities*, branchez l'iPhone et lancez. Avec un compte gratuit, l'application doit être réinstallée tous les 7 jours ; avec le programme développeur Apple (99 €/an), elle est valable 1 an et peut passer par TestFlight.
- **Sans Mac** : le fichier `Clairemomix-iOS-non-signe.ipa` produit par GitHub Actions peut être installé avec un outil de signature comme Sideloadly ou AltStore (compte Apple gratuit, renouvellement tous les 7 jours).

### Android
Installez `Clairemomix-Android.apk` (autorisez l'installation depuis cette source).

---

## Ce que fait Clairemomix

| Domaine | Fonctionnalités |
|---|---|
| **Import intelligent** | Lien Instagram, TikTok, YouTube, Pinterest, Facebook ou site web. Détection de la plateforme, lecture des données publiques (données structurées schema.org, légende, description, sous-titres YouTube), puis analyse locale du texte. Statut *Extraction réussie / partielle / Informations à compléter*, éléments douteux signalés, **aperçu modifiable avant enregistrement**. Le lien d'origine est **toujours** conservé. Mode « Coller le texte » pour les légendes inaccessibles. |
| **Fiche recette** | Photo, catégorie, portions, temps, difficulté, note, ingrédients (quantité + unité), étapes, notes, source, historique. Changement du nombre de personnes avec conversion des quantités et fractions (« 1 ½ c. à soupe »). |
| **Mode cuisine** | Une étape à la fois, texte agrandissable, précédent/suivant (flèches du clavier), ingrédients à portée, étapes à cocher, écran maintenu allumé. |
| **Organisation** | Catégories personnalisables et réordonnables, collections, étiquettes, favoris, corbeille restaurable. |
| **Recherche** | Nom, ingrédient, catégorie, collection, étiquette, temps, difficulté, note, date. **« Que cuisiner ? »** : à partir de vos ingrédients, classement par pertinence avec les ingrédients manquants ; recherche en phrase (« un dessert rapide au chocolat »). Uniquement dans votre bibliothèque : aucune recette n'est inventée. |
| **Courses** | Liste générée depuis des recettes ou le planning, quantités compatibles additionnées (g + kg…), incompatibles signalées, rayons, ajout manuel, cases à cocher, copie. |
| **Planning** | Semaine (petit-déjeuner, déjeuner, dîner) et mois, glisser-déposer, notes libres, liste de courses de la semaine. |
| **Suivi** | Notes 5 étoiles, commentaires, historique de cuisine, dernière réalisation, nombre de fois cuisinée. |
| **Doublons** | Détection par lien, titre, ingrédients et source : *Annuler, Remplacer, Fusionner, Enregistrer quand même*. Rien n'est supprimé automatiquement. |
| **Sauvegarde** | Export/restauration (ZIP : JSON ouvert + photos), sauvegarde automatique quotidienne (10 conservées), restauration **par fusion sans perte**. |
| **Synchronisation** | Directe entre vos appareils sur le même réseau, chiffrée, automatique (voir plus bas). |

### Ce qui n'est pas possible (et pourquoi)
- **Transcription de l'audio des vidéos** : non incluse. Elle demanderait d'embarquer un modèle de reconnaissance vocale (plusieurs centaines de Mo). Clairemomix lit la légende, la description et les sous-titres publiés.
- **Instagram et Facebook** bloquent souvent la lecture des publications sans compte connecté. Si rien n'est trouvé, Clairemomix le dit, garde le lien, et propose de coller la légende.
- **Menu Partager sur iPhone** : il nécessite une extension iOS native à créer dans Xcode. En attendant : copiez le lien puis ouvrez Clairemomix (il propose automatiquement le lien copié), ou utilisez un raccourci iOS qui ouvre `mijote://importer?url=<lien>`. Sur Android, Clairemomix apparaît directement dans le menu Partager.

---

## Confidentialité

- Stockage **local** (base SQLite dans le dossier de l'application). Pas de compte, pas de publicité, pas de revente, pas d'envoi silencieux.
- Lors d'un import, Clairemomix télécharge uniquement la **page publique** du lien fourni, comme un navigateur.
- **IA désactivée par défaut** : l'analyse est locale, sans clé API. Option possible dans *Paramètres → Import et IA* :
  - **Ollama** (modèle local sur votre ordinateur ou votre réseau) : rien ne sort de chez vous ;
  - **service compatible OpenAI** (LM Studio en local, ou un service distant comme OpenAI ou Mistral).
  
  Si une IA est activée, seul le **texte public de la recette importée** (12 000 caractères maximum) lui est envoyé, et seulement si l'analyse locale ne suffit pas. Jamais votre bibliothèque, vos notes, vos photos, votre planning ni vos courses. La réponse de l'IA est vérifiée : un ingrédient absent du texte d'origine est marqué comme incertain.
- La **clé API** éventuelle est stockée dans le coffre sécurisé du système (Gestionnaire d'identification Windows, Trousseau Apple). Elle n'est jamais dans le code source, la base, les sauvegardes ni la synchronisation.

---

## Synchronisation entre appareils

Pas de serveur : chaque appareil Clairemomix est à la fois client et serveur sur le **réseau local** (port TCP 47862, découverte Bonjour/mDNS `_mijote._tcp`).

1. *Paramètres → Synchronisation* sur le premier appareil : **Afficher un code** (valable 3 minutes).
2. Sur le second : **Saisir un code**, choisir l'appareil détecté (ou taper son adresse IP) et le code.
3. C'est tout : ensuite, dès que les deux appareils sont sur le même réseau avec Clairemomix ouvert, ils se synchronisent quelques secondes après chaque modification, puis toutes les 2 minutes.

Fonctionnement :
- L'appairage dérive une clé (PBKDF2) du code ; les échanges sont ensuite **chiffrés AES-256-GCM** avec un secret partagé propre à la paire.
- Chaque élément porte une **horloge logique hybride** ; la version la plus récente l'emporte. Les suppressions sont propagées (corbeille restaurable).
- **Aucune perte** : si une recette a été modifiée sur deux appareils avant leur synchronisation, la version écartée est conservée dans *Paramètres → Synchronisation → Modifications simultanées* (« Utiliser cette version », « Garder les deux », « Ignorer »).
- Les photos sont transférées et vérifiées par empreinte SHA-256.

Limites : sur iPhone/iPad, la synchronisation n'a lieu que lorsque l'application est ouverte (iOS n'autorise pas de serveur en arrière-plan). Hors du réseau local, utilisez l'export/restauration de sauvegarde (fusion sans perte).

---

## Développement

Prérequis : Flutter 3.50 (stable).

```bash
flutter pub get
dart run build_runner build   # régénère la base Drift si le schéma change
flutter test                  # tests unitaires et de synchronisation
flutter run -d windows        # ou macos, ios, linux
```

Architecture détaillée : [ARCHITECTURE.md](ARCHITECTURE.md).
