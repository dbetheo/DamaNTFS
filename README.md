# DamaNTFS

Application Mac pour écrire sur un disque **NTFS** (clé USB, disque dur Windows).

macOS ouvre ces disques en lecture seule. DamaNTFS les passe en lecture et écriture, avec une fenêtre simple : choisir le disque, activer l'écriture, éjecter.

Ce n'est pas un pilote. L'application pilote [ntfsmac](https://github.com/khr898/ntfsmac), qui fait le vrai montage.

## Il te faut

- Un Mac **Apple Silicon** (M1, M2, M3, M4…). Les Mac Intel ne sont pas pris en charge par ntfsmac.
- **macOS 14** ou plus récent.
- [Homebrew](https://brew.sh).
- Les outils de ligne de commande Xcode (demandés au premier `swift build`).

## Installation

Dans Terminal :

```bash
brew install ntfsmac
git clone https://github.com/dbetheo/DamaNTFS.git
cd DamaNTFS
bash build.command
cp -R build/DamaNTFS.app /Applications/
open /Applications/DamaNTFS.app
```

La compilation dure environ une minute. Aucun compte développeur Apple n'est nécessaire : l'application est signée en local.

Si macOS dit que l'application provient d'un développeur non identifié : clic droit sur DamaNTFS dans le dossier Applications, puis **Ouvrir**.

## Utilisation

1. Branche le disque NTFS.
2. Ouvre DamaNTFS et sélectionne le disque.
3. Clique **Activer l'écriture**.
4. Autorise DamaNTFS à contrôler Terminal si macOS le demande.
5. Entre le mot de passe du Mac dans la fenêtre Terminal.
6. Le disque apparaît dans `/Volumes/NTFS_disk…`. Tu peux y copier des fichiers depuis le Finder.

**Avant de débrancher**, clique **Éjecter** dans DamaNTFS, ou lance :

```bash
sudo ntfsmac unmount /Volumes/NTFS_disk10s1
```

Remplace `disk10s1` par l'identifiant affiché. Débrancher sans éjecter peut abîmer les fichiers.

## Sans l'application

La même chose, directement dans Terminal. Remplace `disk10s1` par le tien (`diskutil list`).

```bash
sudo mkdir -p /Volumes/NTFS_disk10s1
sudo ntfsmac mount disk10s1 /Volumes/NTFS_disk10s1
sudo ntfsmac unmount /Volumes/NTFS_disk10s1
```

Un diagnostic, sans rien modifier :

```bash
ntfsmac diagnose
```

## Limites

- Le mot de passe administrateur est demandé dans Terminal, à chaque montage et chaque éjection.
- L'application ne synchronise rien et n'envoie aucune donnée.
- Ce n'est pas une application du Mac App Store.
- Le moteur, le micro-noyau Linux et les binaires viennent de ntfsmac. En cas d'échec de montage, commence par `ntfsmac diagnose` et la page du projet [khr898/ntfsmac](https://github.com/khr898/ntfsmac).

## Licence

[MIT](LICENSE). ntfsmac garde sa propre licence.
