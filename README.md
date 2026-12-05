# Neteja

> **English summary.** Neteja is a free, native macOS app (SwiftUI, Apple Silicon, macOS 13+) that frees disk space
> and keeps your Mac running smoothly. It finds leftovers from uninstalled apps, caches, logs, developer data, old
> installers, large and duplicate files, shows where your disk space goes, manages startup items, monitors memory,
> CPU and battery, and uninstalls apps together with their leftover files. Everything goes to the Trash, never
> straight to deletion, and **Neteja never deletes photos or videos**. Available in English, Catalan, Spanish,
> French, German, Italian and Portuguese (it follows your Mac's language; other languages fall back to English).
> Download it from [Releases](../../releases). Licensed under the [MIT License](LICENSE).

App nativa i gratuïta per a macOS per alliberar espai i mantenir el Mac àgil.

**Idiomes:** català, anglès, castellà, francès, alemany, italià i portuguès. Neteja fa servir l'idioma del sistema
(Configuració del Sistema › General › Idioma i regió); si no hi ha traducció per a aquest idioma, surt en anglès.

## ⚠️ Neteja mai esborra fotos ni vídeos

És la regla més important de l'app i està imposada al codi, a la capa més baixa (`PhotoGuard.swift`), no només a
la interfície. Cap opció de Neteja (neteja, desinstal·lador, fitxers grans, duplicats, analitzador, elements d'inici,
ni buidar la paperera) pot moure ni esborrar:

- res de dins de `~/Pictures`;
- cap fototeca (`.photoslibrary`, `Photo Booth Library`…) ni res de dins;
- cap foto, RAW, Live Photo o vídeo (`jpg`, `heic`, `png`, `dng`, `cr2`, `nef`, `mov`, `mp4`…);
- cap carpeta que en contingui: abans de moure una carpeta, se'n revisa tot el contingut.

Si la paperera conté fotos o vídeos, Neteja no les esborra: s'hi queden perquè decideixis tu des del Finder.
En obrir-se, l'app fa una prova interna amb camins d'exemple; si la protecció no supera la prova, Neteja no deixa
treure res. També la pots provar tu: `bash Tests/run.sh`.

Neteja tampoc no mira mai dins de la fototeca ni de les biblioteques de Música o TV, així que no et demanarà mai
accés a les teves fotos.

## Què fa

L'app té quatre seccions (⌘1–⌘4; ⌘R torna a analitzar):

**Neteja** — una sola llista ordenada per l'espai que es pot recuperar (la paperera inclosa) i un botó «Neteja X GB».
- **Residus d'apps**: fitxers que han deixat a `~/Library` apps que ja no tens.
- **Memòria cau**, **Registres** i **Desenvolupament** (DerivedData d'Xcode, simuladors, npm, Gradle).
- **Instal·ladors**: `.dmg`, `.pkg`, `.xip` i `.zip` d'apps oblidats a Baixades.
- **Navegadors**: memòria cau dels perfils de Chrome, Brave, Edge, Arc i Vivaldi.
- **Adjunts de Mail** que has obert (els correus no es toquen).
- **Còpies de l'iPhone**: es mostren amb el nom del dispositiu i la data, mai es marquen soles.

**Espai** — Analitzador (on és l'espai, carpeta per carpeta) · Fitxers grans i antics · Duplicats (comparats per
contingut, SHA-256; sempre se'n conserva un).

**Apps**
- **Desinstal·lador**: treu una app i els seus fitxers, inclosos els serveis d'inici i ajudants que hagi instal·lat a
  `/Library` (amb contrasenya). Si l'app és oberta, «Tanca l'app» primer atura els serveis que la tornen a obrir
  (p. ex. agents amb KeepAlive, com el de CCleaner) i comprova que no es torna a obrir. Les apps d'Apple que
  s'instal·len a part (iMovie, GarageBand, Keynote, Xcode…) també es poden treure. Les apps del sistema (Mail,
  Música, TV…) es mostren però no es poden treure: són al volum del sistema, segellat i de només lectura.
- **Restes profundes**: per a fabricants que escampen fitxers per tot el sistema (de moment, Adobe / Creative Cloud),
  troba-ho tot (`~/Library`, `/Library`, serveis, ajudants, rebuts d'instal·lació) i ho mou a la paperera.

**Rendiment** — Monitor (memòria, processador, bateria, processos que més gasten) · Elements d'inici (marca els que
apunten a apps desinstal·lades) · Manteniment (DNS, memòria, simuladors, Homebrew, «Obre amb», Spotlight, Dock i Finder).

## Descarregar i obrir

1. Baixa `Neteja-x.y.zip` de [Releases](../../releases) i descomprimeix-lo.
2. Arrossega `Neteja.app` a **Aplicacions**.
3. L'app està signada localment (no amb un certificat d'Apple), així que la primera vegada macOS no la deixarà obrir:
   - Obre **Configuració del Sistema › Privacitat i seguretat**, baixa fins a l'avís sobre Neteja i prem **Obre igualment**.
   - O bé, al Terminal: `xattr -dr com.apple.quarantine /Applications/Neteja.app`

Requisits: macOS 13 (Ventura) o posterior, Mac amb Apple Silicon.

### Accés complet al disc (recomanat)

Perquè Neteja vegi tots els residus (per exemple, els contenidors d'apps):
Configuració del Sistema › Privacitat i seguretat › **Accés complet al disc** › **+** › `Neteja.app`, i torna a obrir
l'app. L'app mostra un avís amb un botó que hi porta directament.

Quan revisis Baixades, Fitxers grans o Duplicats, macOS et pot demanar permís per accedir a Escriptori, Documents
o Baixades. Neteja només ho fa quan tu obres aquestes eines.

## Normes de seguretat

- Tot es **mou a la paperera**: res no s'esborra fins que no la buides. **Mai fotos ni vídeos** (vegeu més amunt).
- Res d'Apple (`com.apple.*`) ni del sistema: mai es toca `/System`, ni les carpetes principals de `~/Library`.
- Els elements dubtosos es marquen **Revisa** i no se seleccionen sols.
- Les accions que necessiten permisos d'administrador (serveis de `/Library`, alguns manteniments) demanen la
  contrasenya amb el diàleg de macOS i sempre després d'una confirmació que explica què passarà.

## Compilar des del codi

Cal macOS 13 o posterior i les eines de línia d'ordres d'Apple (`xcode-select --install`).

```bash
bash build.sh             # crea build/Neteja.app
bash build.sh --install   # i la copia a /Applications
bash Tests/run.sh         # prova la protecció de fotos
```

Els fitxers temporals de compilació van a `~/.neteja-build`.

### Traduccions

Els textos del codi són en català i fan de clau. Les traduccions són a `Localization/strings.txt` (un bloc per text,
amb una línia per idioma). `build.sh` hi executa `python3 Tools/strings.py`, que genera
`Resources/<idioma>.lproj/Localizable.strings` i falla si falta alguna traducció o no quadren els `%@`/`%ld`.
`python3 Tools/strings.py --check` només fa la comprovació.

## Com decideix què és un residu

Primer fa inventari de tot el que hi ha instal·lat: apps de `/Applications`, `~/Applications` i subcarpetes, els
ajudants i extensions que porten a dins, apps d'iPhone/iPad, panells de preferències, plugins d'àudio, serveis d'inici
i apps obertes. Després revisa `~/Library` (Application Support, Caches, Preferences, Containers, Group Containers,
Saved Application State, HTTPStorages, WebKit, Cookies, Application Scripts, LaunchAgents i Logs):

- **Segur** (es preselecciona): l'identificador (`com.empresa.app`) no coincideix amb res instal·lat, ni el fabricant;
  o és un agent d'inici que apunta a un programa que ja no existeix.
- **Revisa** (mai es preselecciona): el fabricant té altres apps instal·lades, són eines de línia d'ordres, o la
  carpeta només s'ha pogut identificar pel nom.

## Estructura

```
Sources/Neteja/
  NetejaApp.swift       entrada de l'app
  PhotoGuard.swift      protecció de fotos i vídeos (regla absoluta)
  Models.swift          categories, elements, informació del disc
  Identity.swift        identificació d'apps (bundle IDs, llistes de protecció)
  InstalledApps.swift   inventari del programari instal·lat
  Scanner.swift         anàlisi de ~/Library (només lectura)
  Uninstaller.swift     desinstal·lador
  AppServices.swift     serveis de launchd i ajudants de cada app (tancar-la i que no es torni a obrir)
  VendorLeftovers.swift restes profundes (Adobe / Creative Cloud)
  Localization.swift    traduccions (L(), P())
  Performance.swift     monitor de rendiment
  LoginItems.swift      elements d'inici
  FileTools.swift       fitxers grans, duplicats i analitzador d'espai
  Maintenance.swift     tasques de manteniment
  System.swift          mides, paperera, permisos, icones
  Shell.swift           execució d'ordres
  Theme.swift           icones i estil de les seccions
  CleanerModel.swift    estat de la neteja
  Views/                interfície SwiftUI (CleanView, UninstallerView, …)
Localization/strings.txt  traduccions (7 idiomes)
Tools/strings.py        genera els .lproj i comprova que no falti cap traducció
Resources/              icona i <idioma>.lproj
Tests/                  prova de la protecció de fotos
build.sh
LICENSE                 llicència MIT
```

## Llicència

[MIT](LICENSE) © 2026 arnaumas27
