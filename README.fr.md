# rtl8723be-msi-fix

Correctif du bug **« radio muette » du Wi-Fi RTL8723BE sous Linux** : une race d'interruption MSI perdue dans le
pilote `rtlwifi` du noyau. Contient le patch noyau, un module DKMS et des outils de diagnostic.
*(English version: [README.md](README.md))*

> **Symptômes**
> - Le Wi-Fi se coupe au hasard : juste après le démarrage, au réveil de veille, ou après quelques minutes.
> - `wlpXsY: disassociated ... (Reason: 4=DISASSOC_DUE_TO_INACTIVITY)`, puis des `authentication ... timed out` en boucle.
> - `iw dev wlpXsY scan` ne voit **aucun réseau**, alors que la box est juste à côté.
> - Rien dans `dmesg`, aucune erreur PCIe AER. La carte est toujours sur le bus. Sous Windows, tout fonctionne.
>
> Matériel typique : Realtek RTL8723BE, ID PCI `10ec:b723` (souvent sous-système `11ad:1723`, Lite-On), présent dans de nombreux portables ASUS/Acer/HP.

## Cause

`rtl8723be_enable_interrupt()` arme le masque d'interruptions **avant** de positionner le drapeau `irq_enabled` du pilote :

```c
rtl_write_dword(rtlpriv, REG_HIMR,  ...);   // la puce peut lever la MSI dès ici
rtl_write_dword(rtlpriv, REG_HIMRE, ...);
rtlpci->irq_enabled = true;                 // trop tard
```

Si un bit est déjà en attente dans `HISR` (une trame reçue, très probable sur la bande 2,4 GHz), la MSI à front part dès
l'écriture de `HIMR`. Le gestionnaire, sur un autre CPU, voit `irq_enabled == false` et rend la main **sans acquitter
`HISR`**. Le bit reste verrouillé, la puce ne lève plus aucune MSI et l'hôte ne voit plus aucune trame.
**La radio continue de recevoir ; c'est le pilote qui est sourd.**

La même fenêtre existe à chaque passage du gestionnaire (`disable_interrupt()` puis `enable_interrupt()`), d'où les
coupures en pleine session.

### Signature de l'état bloqué
| | sain | bloqué |
|---|---|---|
| `HISR` (BAR2 + 0xB4) | `0x07100000` / `0x00100000` | `0x00100041` (ROK en attente) |
| compteur d'interruptions du device (`/proc/interrupts`) | augmente | figé (reste à 1 après l'init) |
| `iw dev <if> scan` | tous les voisins | rien |

Écrire `0xffffffff` dans `HISR` à l'état bloqué réveille la carte immédiatement (0 → 12 réseaux, compteur IRQ 1 → 13).

## Résultats

Mesurés sur un ASUS X540LJ (RTL8723BE `10ec:b723`, sous-système `11ad:1723`), noyau Ubuntu HWE `7.0.0-44-generic`.

| | pilote d'origine | corrigé |
|---|---|---|
| radio muette après rechargement du pilote | **30 / 93** (≈ 32 %) | **0 / 70** |
| démarrages à froid sans aucun watchdog | ≈ 1 sur 4 | 0 / 9 |
| soak 15 min (ping toutes les 0,5 s + téléchargement continu) | | 1800 envoyés, 7 perdus isolés, aucune déconnexion, ≈ 4,8 Mo/s |

Voir [`docs/investigation.md`](docs/investigation.md) (en anglais) pour tout ce qui a été testé et écarté
(antenne, ASPM, firmware, économies d'énergie, coexistence Bluetooth, versions du noyau…).

## Installation (DKMS)

Ne remplace que `rtl8723be.ko`, recompilé à chaque nouveau noyau, prioritaire sur le module d'origine.

```sh
git clone https://github.com/Spider4Tech/rtl8723be-msi-fix && cd rtl8723be-msi-fix
sudo ./install.sh                                   # installe dkms/gcc/make/en-têtes si besoin (apt, dnf, pacman)
sudo modprobe -r rtl8723be && sudo modprobe rtl8723be   # ou redémarrer
modinfo -F filename rtl8723be                       # doit finir par updates/dkms/rtl8723be.ko[.zst]
```

Désinstallation : `sudo ./uninstall.sh`.

**Noyaux pris en charge.** La source DKMS est l'arbre `rtlwifi` de la v7.0 plus le patch ; la compilation est donc limitée
aux noyaux `7.0.x` (`BUILD_EXCLUSIVE_KERNEL` dans `dkms/rtl8723be-irqfix-1.0/dkms.conf`) : le module doit correspondre au
cœur `rtlwifi` du noyau en cours. Pour un autre noyau, appliquer le patch aux sources de ce noyau :

```sh
cd linux && git am /chemin/vers/patches/0001-*.patch      # ou : patch -p1 < ...
```

Le bug est toujours présent dans la v7.3 et dans `master` à la date de rédaction.

## Diagnostiquer sans redémarrer

```sh
sudo tools/rtl8723be-irq-check          # affiche OK / STUCK
sudo tools/rtl8723be-irq-check --fix    # si STUCK, acquitte HISR et la carte repart
```

`--fix` applique la méthode d'acquittement validée à la main pendant l'enquête. Le chemin de détection `STUCK` n'a pas pu être
exercé une fois le correctif installé (le pilote corrigé n'entre plus dans cet état) ; le chemin sain a été testé.
`tools/poke.py` et `tools/regdump.py` lisent/écrivent des registres via la BAR2, pour le débogage (à vos risques).

## Remontée en amont

Le patch de `patches/` est au format `git format-patch` mais non signé. Pour l'envoyer : ajouter votre `Signed-off-by`,
trouver les destinataires avec `scripts/get_maintainer.pl`, envoyer à `linux-wireless@vger.kernel.org`.
`rtl8723ae`, `rtl8821ae`, `rtl8188ee` et `rtl8192ce/de/ee/se` ont le même motif et nécessitent probablement le même changement.

## Contenu

```
patches/    le patch noyau
dkms/       paquet DKMS (arbre rtlwifi v7.0 + patch, seul rtl8723be.ko est compilé)
tools/      rtl8723be-irq-check, poke.py, regdump.py
docs/       compte rendu d'enquête
install.sh / uninstall.sh
```

## Licence

GPL-2.0-only, comme le code du noyau Linux dont il dérive. Voir `LICENSE`.
