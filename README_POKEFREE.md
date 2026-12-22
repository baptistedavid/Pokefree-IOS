# Pokefree pour iPhone / iPad

Version iOS du launcher Pokefree, basée sur [Amethyst iOS](https://github.com/AngelAuraMC/Amethyst-iOS)
(licence GPL-3.0 : le code de cette version doit rester public).

## Ce qui est propre à Pokefree

| Fonction | Fichiers |
|---|---|
| Synchronisation du pack depuis `manifest.json` (mêmes règles que sur Android) | `Natives/pokefree/PokeFreeUpdater.m` |
| Bouton JOUER : synchro → installation de Forge → lancement | `Natives/LauncherNavigationController.m` |
| Boutons commande (ex. `/menu`) | `Natives/pokefree/ChatCommandSender.m`, `Natives/SurfaceViewController.m` |
| Style « Minecraft mobile » des boutons + icônes | `Natives/customcontrols/ControlButton.m`, `Natives/resources/controlicons/` |
| Disposition des boutons par défaut | `Natives/resources/pokefree/default_controls.json` |
| Nom, identifiant (`fr.pokefree.mobile`), icônes | `Natives/Info.plist`, `Natives/Assets.xcassets`, `Natives/resources/AppIcon*.png` |

## Compiler l'app (GitHub Actions)

1. Mets ce code dans un dépôt GitHub **public** (les Mac de GitHub Actions sont gratuits pour les dépôts publics).
2. Onglet **Actions** → **Pokefree iOS** → **Run workflow**.
3. Après 20 à 40 minutes, télécharge l'artefact **Pokefree-ios-ipa** en bas de la page du build.
   Il contient `fr.pokefree.mobile-1.0-ios.ipa`.

## Installer sur iPhone

L'app utilise le JIT, interdit sur l'App Store : elle s'installe « à côté » (sideload).

1. Installe **SideStore** ou **AltStore** (dans l'UE : AltStore PAL).
2. Installe l'IPA Pokefree avec SideStore/AltStore.
3. Installe **StikDebug** (active le JIT). Au premier JOUER, Pokefree ouvre StikDebug tout seul.
4. Connecte un compte Minecraft dans l'app, puis appuie sur **JOUER** :
   les fichiers Pokefree se téléchargent, puis l'installeur de Forge s'ouvre et s'installe seul.
   Quand il a terminé, ferme complètement l'app, rouvre-la et appuie de nouveau sur **JOUER**.

Appareil conseillé : iPhone/iPad récent avec beaucoup de mémoire (le pack Pixelmon est lourd).

## Mises à jour de l'app iOS (manifest)

Le manifest peut contenir des clés propres à iOS (les clés Android `launcherVersionCode`/`launcherApkUrl` sont ignorées) :

```json
"iosVersionCode": 2,
"iosVersionName": "1.0.1",
"iosUpdateUrl": "https://pokefree.fr/launcher/ios"
```

Si `iosVersionCode` est plus grand que le `CFBundleVersion` de l'app installée (dans `Natives/Info.plist`),
l'app propose d'ouvrir `iosUpdateUrl`. Pense à augmenter `CFBundleVersion` à chaque nouvelle version.

## Logo Cobblemon (bouton Modèles)

Remplace `Natives/resources/controlicons/cobblemon.png` par le logo (PNG carré, environ 144×144).
