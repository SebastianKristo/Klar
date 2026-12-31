# Kontroll før publisering

## Test motoren

Kjør `./Tests/AVPipe.command` og `./Tests/check.command` på Mac. Sistnevnte bygger også KlarAV for å unngå at en gammel testprosess gir feil resultat. Kjør `KLAR_ROUNDS=3 python3 Tests/ColdStart.py .checks/KlarAV` uten andre tunge jobber. Hver runde starter en ny prosess. OS-hurtigbufferen beholdes. Testen bruker den lokale ClamAV-databasen og kontrollerer antall skannede, gjenbrukte og utelatte filer. P95 vises fra 20 runder. Bruk samme database og maskin ved sammenligning.

Windows-testen i GitHub Actions bruker en liten testdatabase. Den måler ikke kaldstart med produksjonsdatabasen. Test også med oppdatert ClamAV på Windows før lansering.

## Signering

- Mac trenger Developer ID Application og en notarytool-profil. Fra en kontrollert Homebrew-installasjon kan du lage lokale kopier med `python3 Tests/StageLibraries.py .checks/Frameworks` i en ny mappe. Gå gjennom kilde, versjoner, lisenser og distribusjonsfiler for avhengighetene før offentlig utgivelse. Sett `KLAR_FRAMEWORKS` til den absolutte mappestien, og eksporter `DEVELOPER_ID` og `NOTARY_PROFILE`. Kjør `./distribute.command --submit-to-apple`. Dette sender appen til Apple. Verktøyet skriver en separat zip. Bruk denne som `../Klar-Mac.zip`. Virusdatabase, sertifikater og ClamAV-verktøy kreves fortsatt lokalt.
- Windows trenger SignTool, kodesigneringssertifikat i brukerens sertifikatlager og en tidsstemplingstjeneste. Sett `KLAR_CERT_THUMBPRINT` og `KLAR_TIMESTAMP_URL`. Kjør `./Windows/Bygg.ps1 -Distribution`. Hjelperen signeres før den bygges inn. Kontroller signaturene og ta vare på SHA-256 fra det kontrollerte bygget.
- Sett `KLAR_TEAM_ID` og `KLAR_WINDOWS_SHA256` på publiseringsmaskinen. Windows-kontrollen på Mac sammenligner arkivet med den betrodde kontrollsummen. Authenticode verifiseres under Windows-bygget.

## Oppdateringstest

Oppgrader en tidligere signert installasjon gjennom appen på hver plattform. På Mac kontrollerer du Full disktilgang før og etter omstart og sammenligner de samme 13 mappene i skanneloggen. På begge plattformer må en endret pakke avvises. Prøvekjør deretter med testfiler og test gjenoppretting fra papirkurven. Bekreft motorstatus og mappekontroll separat. Test av Endpoint i dette prosjektet kjører frakoblet og bekrefter ikke blokkering før kjøring.
