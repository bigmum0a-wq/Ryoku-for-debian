# Audit de sécurité du port Ryoku pour Debian

Date : 2026-12-01
Référence examinée : dépôt local `debian/port`, tag `v1.2.4-8-2` (`51d5b596e`), plus les modifications locales visibles au moment de l’audit.

> **Rapport historique, pas état courant.** Cette revue décrit un instantané du
> 1er décembre 2026. Depuis, l’installateur de release et le workflow Debian
> ont changé : le workflow de signature exige la clé protégée, et
> `install-online.sh` vérifie la signature avec l’empreinte épinglée avant
> d’installer. Les constats ci-dessous concernant ces anciens chemins ne
> doivent pas être repris comme description du code actuel sans nouvelle revue.
> Les autres points n’ont pas été réaudités ici.

## Portée et conclusion

Il s’agit d’une revue statique des sources et des scripts de construction. Aucune machine Ubuntu/VM n’a été interrogée, aucun paquet n’a été construit ou installé, aucun test n’a été lancé et rien n’a été publié. Le dépôt contient de nombreuses modifications locales non commitées ; les observations décrivent donc l’arbre de travail examiné, pas nécessairement le contenu du tag ni le contenu déjà publié.

**Le port a des contrôles utiles, mais trois problèmes doivent être traités avant de considérer sa chaîne de confiance comme sûre :**

1. La publication APT peut continuer sans signature ; l’installateur en ligne vérifie des sommes de contrôle téléchargées depuis la même origine, puis installe les paquets avec les privilèges administrateur sans vérifier de signature avant l’installation.
2. L’ajout d’un compte standard ajoute automatiquement les groupes `input` et `video` lorsque ces groupes existent. `input` donne à ce compte un accès direct aux événements clavier, au-delà de l’ACL limitée à la session active.
3. L’installateur facultatif des lecteurs Validity clone deux branches Git non épinglées puis exécute leur code comme root.

Il faut aussi rendre explicite la conservation locale de l’historique du presse-papiers et sécuriser le socket de fond d’écran lorsque `XDG_RUNTIME_DIR` manque. Ces constats ne prouvent pas qu’une machine a été compromise ; ils identifient des chemins de risque dans le code.

Le dépôt amont Ryoku décrit les paquets amont comme signés et vérifiables. Le port Debian possède une chaîne APT et une clé distinctes : il doit préserver cette propriété avec ses propres contrôles, sans réutiliser implicitement l’identité de signature Arch. La référence `origin/main` présente localement est datée du 17 novembre 2026 ; elle est trop ancienne pour servir seule de comparaison exhaustive avec l’amont actuel.

## Audit ordonné des sept niveaux

### Niveau 1 — Noyau, modules et paramètres système

**État : non déterminé pour la machine ; aucun profil de durcissement Ryoku trouvé dans l’arbre examiné.** La recherche des réglages `sysctl`, modules et listes de blocage dans les répertoires système et de paquetage n’a trouvé aucun profil Ryoku qui fixe `kptr_restrict`, `dmesg_restrict`, BPF ou des modules interdits. Cela laisse ces choix à la distribution hôte ; l’absence d’un profil Ryoku n’est pas, à elle seule, la preuve d’un défaut.

**À vérifier sur une cible Debian/Ubuntu avant validation :** version et état du noyau, valeurs effectives des sysctl, modules réellement chargés, Secure Boot si utilisé, et profil AppArmor actif. Ces vérifications exigent l’accès à la cible et restent en attente.

### Niveau 2 — Périphériques, `udev` et siège actif

**Bon contrôle :** aucune règle Ryoku examinée ne donne `0666` aux périphériques. Les règles clavier utilisent `TAG+="uaccess"`, ce qui lie l’accès au siège actif géré par `systemd-logind`.

**Constat élevé :** `ryoku/cli/internal/host/users.go` associe la permission `devices` aux groupes `input` et `video`. Pendant `usersAdd`, le code force cette permission si l’un de ces groupes existe, même si elle n’a pas été demandée. Sur les systèmes qui ont `input`, tout nouveau compte créé par cette voie peut lire directement les événements clavier. Cela élargit l’accès par rapport à `uaccess`, qui suit la session active. `video` élargit également l’accès aux périphériques graphiques.

**Correction à préparer :** ne pas ajouter `devices` par défaut ; séparer les groupes selon leur besoin et garder l’accès clavier brut désactivé sauf choix explicite justifié. Vérifier si le shell peut utiliser `uaccess` sans rejoindre le groupe `input`.

### Niveau 3 — Privilèges, `polkit`, SUID/SGID et groupes administrateurs

**Bon contrôle :** l’action `dev.ryoku.users.manage` passe par `pkexec`, exige une authentification administrateur et est limitée à `/usr/bin/ryoku-host users`. Le helper valide ensuite l’action et ses arguments. La règle d’heure autorise uniquement le réglage du fuseau horaire aux membres actifs de `sudo` ou `wheel`. La recherche des scripts de paquetage examinés n’a pas trouvé de règle `NOPASSWD` ni d’installation personnalisée SUID/SGID.

**À signaler dans l’interface :** la permission `containers` ajoute au groupe `docker`. Si l’hôte utilise le démon Docker rootful, ce groupe donne des privilèges équivalents à root ; l’écran devrait l’indiquer et proposer le mode rootless quand il convient.

**Constat élevé, installateur opt-in :** `debian/packages/bin/ryoku-fingerprint-validity-install` lance `git clone --depth 1` sur `open-fprintd` et `python-validity`, puis exécute `setup.py install` et le script firmware en root. Les branches ne sont pas épinglées par commit, tag vérifié ou somme signée. La confirmation dans le Hub ne garantit pas l’intégrité du code téléchargé.

**Correction à préparer :** empaqueter des versions révisées depuis une source vérifiée, ou épingler des commits approuvés et vérifier leur intégrité avant toute exécution privilégiée. Ne pas lancer cet installateur pendant l’audit.

### Niveau 4 — IPC, sockets et commandes du shell

**Bon contrôle :** le socket du démon IPC principal applique `umask 077` avant sa création. Le lanceur de session importe seulement une liste fixe de variables et `systemctl show-environment` émet des valeurs échappées pour le shell ; ce `eval` repose sur ce format documenté et sur l’environnement du gestionnaire utilisateur.

**Durcissement à faire :** `ryoku/shell/ryogami/daemon/proto.go` et le sélecteur QML retombent sur `/tmp/ryogami.sock` si `XDG_RUNTIME_DIR` est absent. Le démon ne force pas d’`umask` restrictif sur ce chemin. Ce nom prévisible dans un répertoire partagé crée au minimum un risque de collision ou de déni de service ; les permissions effectives et l’identité du propriétaire ne sont pas validées avant de considérer le socket comme vivant. Le risque d’accès inter-utilisateur dépend des permissions du socket et doit être confirmé, pas présumé.

**À préparer :** exiger un `XDG_RUNTIME_DIR` appartenant à l’utilisateur avec le mode attendu, ou créer un répertoire privé par UID ; refuser le démarrage si ces conditions manquent. Garder l’exécution de commandes par chaîne (`ShellExec.execCmd`) réservée aux commandes statiques ou vérifier chaque appelant afin que les titres, noms de réseau, métadonnées média et chemins restent des arguments séparés.

**Contrôle transversal de session :** les unités Ryoku ont des conditions `RYOKU_SESSION_KEY`. Le correctif local pour `hyprsunset` exige aussi `HYPRLAND_INSTANCE_SIGNATURE` et est référencé par `payload.sh`. Le fichier de surcharge est encore non suivi par Git dans l’arbre examiné ; il doit être livré avec le script avant qu’un build propre puisse contenir cette protection. La présence d’unités tierces comme Mako sous KDE doit être vérifiée sur la machine, pas déduite du code source seul.

### Niveau 5 — Wayland, captures et presse-papiers

**Contrôle partiel :** le portail dépend du compositeur et les outils de capture du shell agissent avec les droits de la session Wayland. Cela ne crée pas, à lui seul, une frontière d’isolation entre le shell et les autres applications de la même session.

**Constat de confidentialité :** l’historique du presse-papiers est enregistré en clair dans `~/.local/state/ryoku/clipboard/` et survit au redémarrage du démon. Les nouveaux répertoires sont créés en `0700` et les fichiers en `0600`, ce qui protège contre les autres comptes locaux, mais pas contre l’accès au compte, une sauvegarde ou un disque non chiffré. Le nettoyage hebdomadaire est désactivé par défaut (`clipboard.pruneWeekly: false`) ; les entrées non étoilées peuvent donc rester jusqu’à suppression manuelle ou dépassement de capacité.

**À décider :** documenter cette conservation dans les paramètres, rendre l’expiration activée par défaut ou demander explicitement à l’utilisateur de conserver l’historique ; fournir un effacement complet accessible. Vérifier aussi les fichiers de jetons OAuth et les journaux dans une étape dédiée : ils ne sont pas couverts par cette revue ciblée.

### Niveau 6 — Dépôts APT, builds et chaîne d’approvisionnement

**Blocage de publication :** `.github/workflows/release-debian.yml` annonce la clé comme facultative et poursuit le build si `RYOKU_GPG_PRIVATE_KEY` manque. `build-deb-repo.sh` laisse alors `Release` non signé. Pour une release stable, le workflow doit échouer avant publication si `InRelease` et sa signature ne sont pas produits et vérifiés.

**Blocage d’installation en ligne :** `install-online.sh` télécharge `parts.manifest` et le fichier SHA256 depuis la même origine que les paquets ; ces sommes détectent une corruption accidentelle, mais ne prouvent pas l’identité du signataire. Il installe d’abord le paquet `ryoku-archive-keyring` par `dpkg -i`, ignore les erreurs (`|| true`) de cette installation et de `apt-get update`, puis installe les autres `.deb`. Il faut vérifier la signature et l’empreinte attendue avant toute commande privilégiée, utiliser le dépôt APT signé comme chemin normal et arrêter si `apt update` échoue.

**Autres écarts :** les références `uses:` de la release sont des tags mobiles (`@v4`, `@v5`, etc.) plutôt que des SHA complets ou un lockfile d’actions. Le job importe la clé privée dans le même job qui exécute le code du dépôt pour construire les paquets. Les workflows Trivy, CodeQL et ShellCheck ciblent `main`/PR ou l’ordonnanceur, pas la branche/tag Debian de release ; CodeQL ne couvre ici que les workflows et JavaScript/TypeScript, pas Go/Bash/QML.

**Contrôles positifs :** les jobs de déploiement et publication ont `contents: write` séparément du job de build, qui a `contents: read`. Quand une signature `InRelease` est présente et vérifiée par APT avec le `Signed-By` attendu, le mécanisme APT fournit une chaîne d’authenticité des index et paquets.

**Priorité :** rendre la signature obligatoire, vérifier la clé publique par empreinte hors de l’archive téléchargée, signer les sommes/manifestes ou retirer le chemin d’installation directe non authentifié, épingler les actions et séparer la signature du build non privilégié.

### Niveau 7 — Isolation des applications

**État :** Flatpak est installé et l’interface Ryoku peut le proposer, mais le dépôt ne fournit pas de profil AppArmor par application, de configuration Firejail/Bubblewrap ni de règles de permissions imposées aux applications natives. Flatpak n’isole que les applications lancées comme Flatpak, selon leurs permissions effectives ; les applications natives restent dans la session utilisateur sans confinement défini par Ryoku.

**À décider :** établir une politique minimale pour les applications sensibles (navigateur, messagerie, outils d’analyse), contrôler les permissions Flatpak au moment de l’installation et préciser que les applications natives héritent des accès du compte. Les profils AppArmor ou les lanceurs sandboxés doivent être ajoutés par application, après validation de leur compatibilité.

## Étapes transversales manquantes à ajouter au cours

1. **Comparer amont et port avant tout changement :** consigner pour chaque fichier livré s’il vient d’amont, d’un patch Debian, d’un script d’installation ou d’une modification locale ; comparer sur une référence amont à jour. L’objet `origin/main` disponible dans ce clone est ancien.
2. **Auditer le cycle de vie des secrets :** jetons OAuth, presse-papiers, captures, journaux, rapports de diagnostic, permissions de sauvegarde et chiffrement au repos.
3. **Vérifier la portée de session :** chaque service Ryoku/Hyprland doit refuser de démarrer sous KDE ou une session étrangère ; vérifier les unités effectivement activées sur une cible après installation.
4. **Garder une étape runtime distincte :** vérifier les ACL de `/dev`, sockets, unités actives, sysctl, modules et profils AppArmor sur Debian/Ubuntu réel. Une revue de sources ne prouve pas l’état d’un système installé.
5. **Bloquer les releases non conformes :** une release Debian est publiable seulement si les scanners requis passent, les paquets et les manifests sont signés, les empreintes correspondent et l’installateur refuse tout échec de vérification.

## Sources de référence

- Politique de signature et d’identité du projet amont : <https://github.com/Ryoku-dev/ryoku-docs/blob/main/docs/security.mdx>
- Vérification d’archives APT : <https://manpages.debian.org/testing/apt/apt-secure.8.en.html>
- Portée de `uaccess` et des ACL de sièges : <https://www.freedesktop.org/software/systemd/man/261/sd-login.html>
- Groupe Docker et privilèges root : <https://docs.docker.com/engine/install/linux-postinstall/>
- Références immuables pour GitHub Actions : <https://docs.github.com/en/actions/reference/security/secure-use>
- Permissions Flatpak et usage des portails : <https://docs.flatpak.org/en/latest/sandbox-permissions.html>

## Suivi des corrections locales — 2026-12-01

- Le workflow de release appelle ShellCheck, CodeQL et Trivy comme workflows réutilisables ; `build-debian` ne démarre qu'après leur réussite. ShellCheck parcourt tous les scripts suivis. Les actions de ces contrôles sont épinglées par SHA. La structure YAML et les dépendances entre jobs passent la validation locale ; le pipeline GitHub n'a pas été exécuté.
- La session KDE observée utilisait le paquet Parrot `mako-notifier`. Son fichier D-Bus lançait Mako directement, en contournant son unité systemd masquée. Le paquet et son processus résiduel ont depuis été retirés. La garde locale stoppe Mako à l'entrée dans Ryoku et le laisse aux autres sessions ; ce changement attend encore un build.
- Restent hors de validation locale : les secrets protégés de signature GitHub, le chargement QML réel, les niveaux effectifs `sysctl`/AppArmor/ACL et la politique d'isolation runtime. Aucune VM n'a été manipulée.
