# Klar 4.13.1 for Mac og Windows (testutgave)

[Last ned for Mac med Apple Silicon](https://github.com/SebastianKristo/Klar/releases/latest/download/Klar-Mac.zip) · [Last ned for Windows x64](https://github.com/SebastianKristo/Klar/releases/latest/download/Klar-Windows-x64.zip)

Klar viser systembelastning og hjelper deg å gjennomgå filer før opprydding. Mac-utgaven krever macOS 14 eller nyere. Dette er testutgaver. Mac-appen er lokalt signert uten notarisering. Windows-appen mangler Authenticode-signatur.

## Nytt i 4.13.1

Motorstatus skiller mellom innlasting, kompilering og klar motor. Rust kontrollerer statusmeldingene og styrer når motoren kan forhåndslastes. På Mac kan Beskyttelse begynne å laste ClamAV når du åpner modulen og minnepresset er lavt. På Windows viser Klar når Defender blokkerer en handling eller bare logger den. Den separate testen for blokkering før kjøring følger ikke med som aktivt vern.

## Nytt i 4.13.0

Klar reduserer antall samtidige filkontroller ved minnepress og frigjør en ekstra, inaktiv motor etter ett minutt. Filvakten venter på hendelser ved tom kø. Når bare Smart pleie er valgt, kan Mac-utgaven vente med å laste motoren til første skanning. En aktiv filvakt kan fortsatt forberede motoren. Windows-utgaven viser også hendelser fra Defender. Klar har ingen egen systemdekkende blokkering før kjøring.

## Nytt i 4.12.0

Når filkontroll er aktivert, kan innlasting av ClamAV begynne før hovedvinduet vises. Rust håndterer nå koding av filstier og dekoding av funn på Mac. På Windows håndterer Rust ett nytt forsøk ved tidsavbrudd med samme fil åpen. Skanneren beholder innstillinger og kontroller av virusdatabasen.

På Mac viser `KLAR_AV_TIMING=1 python3 Tests/ColdStart.py` antall signaturer og tidsbruk for lasting og kompilering separat. Målingen starter en helt ny prosess. Ingen garanti om 15 sekunder.

I menylinjen på Mac og systemstatusfeltet på Windows vises motorstatus separat fra overvåkingen. I oppryddingen kontrollerer **Prøvekjør** de valgte filene uten å flytte dem. Kontrollen gjentas før hver flytting. Tilgang og filinnhold kan endre seg underveis.

Se [kontroll før publisering](RELEASE.md) for bygging, signering og målinger.

## Nytt i 4.11.0

- Når du har aktivert virussøk på Mac, kan Klar laste inn signaturene når hovedvinduet åpnes. Filovervåking kan også starte motoren. På Windows starter forberedelsen når du åpner Beskyttelse med lokal ClamAV-database. Dette bruker CPU og minne før skanningen. Rust vurderer minnetrykket hvert minutt. En ledig motor avsluttes normalt etter 15 minutter, etter 5 minutter ved kritisk minnetrykk eller etter opptil én time med aktivert overvåking eller virussøk på Mac og god plass i minnet.
- Manuell skanning og filovervåking kan begge overta en ledig motor. Pågående skanninger beholder sin egen motor.
- Rust bestemmer rekkefølgen på antivirusjobbene. Testen i `python3 Tests/ColdStart.py` måler databaseoppstart, første skanning av 6 000 midlertidige filer, gjentatt skanning og kontroll etter én endring på Mac.

## Nytt i 4.10.0

- Smart pleie på Mac kan kjøre ytelses- og filkontrollene mens ClamAV arbeider. Den venter fortsatt på antivirusresultatet før den blir ferdig.
- Rust kontrollerer at antall skannede filer, gjenbrukte svar, feil og utelatte lenker stemmer med hver arbeidsliste. Dette avdekker manglende svar, men sier ingenting om mapper som ikke kunne leses eller filer som aldri ble lagt i kø.
- Windows sjekker filstørrelsen etter åpning. Begge plattformer rapporterer filer over 400 MiB som ufullstendige.
- En separat test kobler et ufarlig ClamAV-funn til beslutningsregelen for kjøring. Den installerte appen overvåker filendringer når du har valgt dette. Den stopper ikke programmer før kjøring.

## Nytt i 4.9.0

- På Mac fortsetter Smart pleie når du bytter til Programmer eller andre moduler. Velg ikonet for Smart pleie for å se fremdriften eller resultatet. Stopp avbryter den aktuelle skanningen. Ved modulbytte beholdes ikke avkryssede filer.
- I det smale sidefeltet viser en etikett modulnavnet og eventuell skannestatus når du holder pekeren over ikonet. Windows viser en kort beskrivelse ved hvert modulvalg.
- På Windows kan Programmer og Beskyttelse stå åpne mens du bruker hovedvinduet. Status for Defender leses uavhengig av om Klars filkontroll er aktiv.
- Rust tolker ClamAV-resultater for begge plattformer. Windows prøver igjen én gang ved tidsavbrudd. Etterkontroll av filer blokkerer ikke kjøring. Koden i Endpoint er en separat utviklingstest og er ikke installert.

## Nytt i 4.8.0

- Klar bruker en dypere søkeindeks i ClamAV. Filgrenser, arkivtolking og utvalg av signaturer er uendret. Hastigheten varierer med maskinbelastning og filinnhold.
- Et manuelt søk kan overta en ledig motor fra utvidet filkontroll. Filene leses og sammenlignes på nytt før et kontrollresultat kan gjenbrukes. Nye hendelser kan starte en egen motor.
- Utvidet filkontroll følger nå også nye og innflyttede mapper ett nivå om gangen. Ved gjentatte endringer setter Rust en grense på ti sekunder for hvor lenge samme køplass kan utsettes. Selve kontrollen kan ta lengre tid.
- Hvis motoren er utilgjengelig, varsler Klar og prøver igjen. Ved køtap må du skanne manuelt. Overvåkingen skjer etter lagring mens Klar kjører og blokkerer ikke oppstart.
- Test med lokal ClamAV på Mac ved å kjøre `python3 Tests/ArchiveProbe.py`. Testen lager en midlertidig database med en ufarlig markør og endrer ikke systemets virusdatabase.

## Nytt i 4.7.0

Lenkene over følger den stabile utgaven. Testutgaver finnes under [utgivelser](https://github.com/SebastianKristo/Klar/releases).

- På Mac kan utvidet filkontroll også følge synlige lokale volumer under /Volumes. På Windows kan du inkludere flyttbare disker. Velg dette separat i innstillingene for filkontroll. Klar ser etter tilkoblede disker mens overvåkingen kjører. Eldre filer på en disk må skannes manuelt.
- Rust styrer ventetiden mellom grupper av hendelser. Etter en full gruppe sjekkes køen igjen etter 10 ms. Ventetiden for filer som fremdeles skrives til, er uendret. Windows prøver å starte mislykkede disklyttere på nytt. Ved tapte hendelser må disken skannes manuelt.
- Mac bruker inntil tre lesetråder i brede mappetrær. Ved tidsavbrudd eller endringer under antiviruskontrollen prøver KlarAV én gang til. Bare fullførte kontroller uten funn kan gi treff i hurtigbufferen.
- Filkontroll krever at Klar kjører, og skjer etter lagring. Den blokkerer ikke åpning eller kjøring og dekker ikke alle systemhendelser.

## Nytt i 4.6.0

- Mac og Windows bruker en felles Rust-kø for å velge inntil 48 filhendelser med tidligst utløpt ventetid. Endringer som fortsatt venter, blir stående i køen.
- Rust beregner arbeidsmengden ut fra størrelse og filtype. Store arkiver får tidligere plass i skannekøen. Rekkefølgen endrer verken utvalget eller viruskontrollene.
- Full disktilgang gjelder appen du gir tilgang til. Kontroller «Min aktivitet» etter en oppryddingsskanning, særlig etter oppdateringer av den lokalt signerte Mac-appen.

## Nytt i 4.5.0

Smart pleie kan gjenbruke en fullført kontroll uten funn for identiske kopier av enkelte datafiler i samme gruppe. Eksempler er 3MF, PNG og MP4. Hver kopi leses og må ha identisk SHA-256 og samme filnavn. På Windows gjelder dette filer fra 256 KiB. Endret innhold, funn og ufullstendige kontroller krever ny skanning. Rust velger antall jobber ut fra kjernetall og antall filer, opptil seks på Mac og åtte på Windows.

På Mac viser «Vis tilgang» mapper som macOS nektet å lese. Klar kan åpne Full disktilgang i Systeminnstillinger. Du avgjør selv om appen skal ha den brede tilgangen. Prøv skanningen igjen etter en eventuell omstart. Uleste mapper kan fortsatt være utilgjengelige på grunn av andre filrettigheter.

### Utvidet kontroll etter lagring

- Mac – i Innstillinger slå på «Skann nye filer med ClamAV», «Utvid filkontrollen til startdisken» og eventuelt «Alle filtyper på startdisken».
- Windows – åpne Beskyttelse og velg filkontroll, deretter eventuelt «Alle filtyper på faste lokale disker». Mens kontrollen er aktiv undersøker Klar Defender-status hvert tredje minutt og varsler om deaktivert eller begrenset sanntidsvern.
- Utvidet kontroll bruker en egen lokal ClamAV-prosess så et langt manuelt søk ikke sperrer køen. Dette kan øke CPU- og minnebruk. Begge alternativene er valgfrie og krever lokal ClamAV med oppdatert database.
- «Alle filtyper» gjelder nye og endrede, tilgjengelige vanlige filer mens appen kjører. Det er fortsatt grenser for filstørrelse, tilgang, koblinger og skylagring. En fil kan åpnes før kontrollen er ferdig. Klar har ingen systemdriver eller Apple-godkjent blokkering før kjøring.

## Signaturkontroll fra 4.4.0

Smart pleie på Mac kan gjenbruke tidligere gyldige appsignaturer i opptil fem minutter. Klar lytter etter endringer i programmappene i dette tidsrommet. Gjenbruk vises som «Tidligere kontrollert». En endring i appen, tap av hendelser eller utløpt tidsfrist krever ny kontroll. Velg Beskyttelse for å kontrollere alle signaturer på nytt. Den separate ClamAV-kontrollen leser fortsatt innholdet på nytt før gjenbruk.

Rust henter mappeinformasjon i grupper på Mac, med vanlig kataloglesing som reserve. Windows gjenbruker lesebuffere og SHA-256-objekter per arbeider. Antivirusmotoren teller symbolske lenker separat og følger dem ikke. Feil ved lesing og størrelsesgrenser rapporteres fortsatt som ufullstendige.

Filkontrollen prioriterer blant annet doble endelser, oppstartsmapper, skallprofiler, skript og Office-filer med makroer. Tidligste behandling etter siste skrivehendelse varierer fra 350 ms til 2 sekunder. En pågående skanning eller høy belastning kan gi lengre ventetid.

## Filkontroll fra 4.3.0

Rust klassifiserer filhendelser på begge plattformer. Det inkluderer skript, installasjonsfiler, arkiver, dokumenter, oppstartsmapper, skjulte retningsskift i navn og doble endelser som bilde.jpg.exe. Mistenkelige navn gir en advarsel, ingen automatisk sletting.

- Mac – slå på nedlastingskontroll og «Utvid filkontrollen til startdisken» i innstillingene. Klar følger tilgjengelige filer under / med FSEvents. Nedlastinger og valgte mapper inkluderer undermapper. Andre steder velges risikofiler og kjørbare filer. Skyfiler og symbolske lenker utelates.
- Windows – åpne Beskyttelse, les Defender-status og velg kontroll av risikofiler på lokale disker. Klar følger faste stasjoner som var klare da kontrollen startet. Nedlastinger omfatter alle filtyper. Treff varsles via systemfeltet.
- Begge – krever lokal ClamAV. Valget er av som standard. Klar følger filhendelser mens appen kjører. Ingen blokkering før åpning eller kjøring. Filer kan forsvinne før kontroll, være utilgjengelige eller falle ut ved høy belastning. Kjør manuelt søk ved tapte hendelser. Behold operativsystemets sanntidsvern aktivt.

## Antivirusmotor fra 4.2.0

Klar starter en egen lokal ClamAV-prosess ved behov. Den deles av Smart pleie, manuelle virussøk og den enkle nedlastingskontrollen på Mac. På Windows velger du Beskyttelse → ClamAV • Nedlastinger. Defender-status leses når Beskyttelse åpnes. Motoren har ingen nettverksport. Ved lavt minnepress kan Klar holde én motor lastet mens overvåking er aktiv (også ved automatisk filkontroll på Mac). Ellers avsluttes inaktive motorer etter 5–15 minutter. Når Klar avsluttes helt, stopper motorene. «Motor lastet» betyr at databasen er lastet. Overvåking etter lagring har egen status og blokkerer ikke kjøring. Den daglige Mac-jobben bruker fortsatt clamscan.

Krever lokal ClamAV 1.4 eller 1.5 med oppdatert database. På Mac brukes Homebrew under /opt/homebrew eller /usr/local, med clamscan som reserve. Windows leter etter libclamav.dll eller clamav.dll og mappen database i Program Files\\ClamAV. Windows-pakken inneholder ikke ClamAV eller signaturfiler.

Hurtigbufferen finnes bare i minnet. Filinnhold og sti leses på nytt og kontrolleres med SHA-256. Kun fullførte kontroller uten funn lagres. Endring i databasekatalogen før eller under en skanning utløser omstart av motoren. Grenser omfatter 400 MiB per fil og 1 GiB skannedata per objekt. Lesefeil og rapporterte overskridelser vises som ufullstendige kontroller. Dette er kontroll ved behov, ikke systemdekkende sanntidsovervåking.

Automatisk valg på oppryddingskortene utelater blant annet Spotify, Gradle, Xcode-arkiver og sikkerhetskopier. Gå gjennom forslag før du fjerner filer.

## Nytt i 4.1

På Mac lukker den røde knappen hovedvinduet. Når Klar vises i menylinjen, skjules Dock-ikonet til du åpner hovedvinduet igjen. Klikk på menylinjeikonet og velg Åpne Klar. Bruk Avslutt Klar i tannhjulmenyen for å stoppe appen. Oppdateringssjekken fortsetter også uten hovedvindu.

Auto lar macOS styre viftene. Før du starter en manuell økt, leser Klar målet på hver vifte. Hvis macOS allerede ber om minst den valgte hastigheten, forblir Auto aktiv. Cool er et minimum for kjøling, ingen stillemodus. Max velger maskinens øvre grense. Maskinvaren kan avvise endringer selv om målinger er tilgjengelige.

En ny manuell økt krever godkjenning fra en administrator. Klar bruker fortsatt en tidsbegrenset hjelper. Etter retur til Auto avslutter hjelperen etter 60 sekunder uten nytt valg. Grensen på 15 minutter gjelder hele økten. Ved avvisning må du aktivere knappene igjen med Prøv igjen. Appen må ligge i /Applications/Klar.app.

På Windows kan du sortere fem prosesser etter arbeidsminne eller CPU i hurtigmenyen. Windows oppgir andel av total CPU. Mac viser 100 prosent per kjerne og inkluderer underprosesser. Begge appene bruker samme Rust-beregning for rangering, CPU-forbruk og lyseffektene på ikonene.

## Nytt i 4.0

På Mac kan du slå på CPU-tallet ved menylinjeikonet i Innstillinger. Termometeret i målevisningen bytter mellom belastning og temperaturhistorikk. Grafene viser de siste 30 målingene mens oversikten er åpen. I spareblussmodus oppdateres hurtigmenyen sjeldnere. Velg tannhjulet for å se etter oppdateringer.

På Windows viser hurtigmenyen helsescore og grafer. Velg Beskyttelse for å lese status fra Microsoft Defender. Velg Programmer for å søke etter oppdateringer med WinGet. Søket installerer ingenting. Begge verktøy krever at Windows-komponenten er tilgjengelig.

Rust-kjernen kontrollerer versjonsrekkefølgen og beregner grafer og helsescore. Windows-scoren inkluderer ikke temperatur. SwiftUI og WPF håndterer fortsatt brukergrensesnitt, og deler av filbehandling og installasjon er plattformspesifikke. GitHub Actions bygger begge appene og tester Rust og Windows-grensesnittet. Signering og utgivelse gjøres separat.

## Oppdateringer

Klar kontakter GitHub Releases ved oppstart og hver sjette time mens hovedvinduet er lastet. Appen henter en liten JSON-fil med versjon, plattform, SHA-256 og signatur. Når en nyere versjon finnes, vises den i hovedvinduet. Oppdateringen krever bekreftelse og skrivetilgang til appmappen. På Mac velger du Klar → Se etter oppdateringer. På Windows klikker du Oppdater Klar i sidefeltet. Eldre versjoner enn 3.6 må oppgraderes manuelt første gang.

Mac-menyen viser nå målinger i to kolonner. Rull ned til toppapper og strømkontroller. Velg Snarveier for den tidligere visningen.

## Bygging og utgivelse

På Mac bruker du Swift, Rust og ./build.command. På Windows bruker du .NET 10, Rust med x86_64-pc-windows-msvc og Windows/Bygg.ps1. Oppdateringsnøkkelen følger ikke med kildekoden. Egne distribusjoner må bruke eget nøkkelpar og egen GitHub-adresse i begge klientene.

Utgiver må øke versjonen i Info.plist og Windows/Klar.csproj til treledde versjonsnumre for plattformene som endres, bygge begge ZIP-filene i mappen over Klar og kjøre ./sign-updates.command. Hold signeringsnøkkelen i ~/Library/Application Support/KlarRelease/signing.pem privat og ta en sikkerhetskopi separat. Del kun pakkene og JSON-filene. Signaturen gjelder oppdateringskanalen. Den erstatter ikke Apple-notarisering eller Windows Authenticode.

## Mac 3.4

Batterikortet i hurtigmenyen viser laderens oppgitte watt ved lynet. Tallet nederst er batteriets netto effekt beregnet fra strøm og spenning. Macen kan tappe batteriet selv med laderen koblet til. Ringene viser Macen og inntil to tilkoblede inndataenheter med tilgjengelig batterinivå. Klar har ingen egen synkronisering med iPhone eller iPad.

Åpne Systemoversikt via vifteraden i menyen eller pulssymbolet i appen. Rull ned for toppapper, status for standardkamera og standardmikrofon og knappene for dvale. Klikk på oppdateringer for macOS-innstillinger. «Hold våken» hindrer automatisk systemdvale og «Skjerm» hindrer at skjermen går i dvale. Slå av med samme knapp. Begge gjelder mens Klar kjører.

Klar-poeng er et lokalt anslag ut fra prosessorbruk, minnebruk, lagringsplass og varmebelastning. Temperaturene er snitt av lesbare AppleSMC-sensorer for CPU og GPU, og kan variere i nøyaktighet mellom maskiner. Disklesing gjelder summen av synlige lagringsdrivere. Ved manglende data vises en strek. Aktivitetstall teller vellykkede handlinger fra 3.4. Mengde flyttet til papirkurven er ikke et mål på frigjort plass.

Statusmenyen tar hensyn til den aktive skjermens kant og tilgjengelig høyde. Med mindre enn 840 punkter til rådighet erstatter detaljene hovedkortene til du lukker dem. Menyen inne i hovedvinduet bruker alltid én kolonne.

## Direkte viftestyring på Mac

Installer Klar i /Applications/Klar.app. Åpne vifteknappene i menyen eller Systemoversikt. Klar bruker AppleSMC via den medfølgende Rust-hjelperen KlarFan. Du trenger verken Mole eller Tilgjengelighet. Ikke kombiner flere styringsapper. Kun støttede Apple Silicon-maskiner med én eller to vifter, lesbare grenser og kjent modus. Windows har fortsatt bare avlesning.

- Auto gir styringen til macOS. Klar starter ingen manuell profil på egen hånd.
- Cool bruker minst 40 % av maks, minst viftens minimum og minst avlest turtall og mål ved start. Ved høyere varmebelastning øker grensen til 75 % eller 100 %.
- Max velger maksimum for hver vifte.
- macOS ber om administratorgodkjenning for en økt. Klar kontrollerer modus og mål før visning. Økten forsøker å gjenopprette Auto etter 15 minutter, ved kommunikasjonsbrudd og når Klar avsluttes. Et tvangsavbrudd av selve hjelperen eller avvist maskinvarekommando kan hindre tilbakestilling. Kontroller at menyen viser «Styres av macOS» og velg Auto ved behov.

Bekreftet på Mac17,2 med skrivebeskyttet avlesning. Profilbytte, varmegrenser og tilbakeføring ble testet med simulert maskinvare. Manuelle skrivekommandoer og administratorforespørselen er ikke testet på fysisk maskinvare. AppleSMC-grensesnittet kan variere mellom modeller og systemversjoner.


## Nytt i 3.2

Mac viser en veiviser med lesetester for Nedlastinger, Dokumenter og Skrivebord. Bare mappene du skanner trenger lesetilgang. Full disktilgang for beskyttede filer og automatisering av Apple Mail er separate valg. Oppstart og daglig virussøk er valgfrie. Klikk på spørsmålstegnet for å åpne veiviseren igjen. Windows har «Tilganger og oppsett» med lesetest, valg av mappe og informasjon om Windows-sikkerhet og UAC. Ingen av plattformene krever administrator ved vanlig skanning.


Rust tegner ikonbakgrunner og beregner varselfarger på begge plattformer. SwiftUI og WPF viser grensesnittet. Mac skiller breddeendring fra innholdsanimasjonen i menyen og henter prosessikoner i bakgrunnen. Windows bruker en kort overgang i detaljpanelene. Begge respekterer redusert bevegelse.

21 Rust-tester, én test av dagsjobben, Mac-integrasjon og C#-tester mot Rust på Mac besto. Oppsettsider og bytte mellom minne og CPU ble kontrollert i den installerte Mac-appen. Ingen nye tillatelser ble gitt og ingen vifteprofil ble endret. Windows er krysskompilert, ikke kjørt på PC. Lokal signering på Mac, usignert på Windows.


## Mac 3.1

Opprydding, Beskyttelse, Ytelse og Mine filer viser kort etter en full skanning. Du kan åpne treffene i en liste og gå tilbake med Oversikt. For nedlastinger viser Klar inntil to kilder med størst samlet filstørrelse når macOS har lagret appnavnet. Kilden er et hint fra filmetadata. Samme fil kan finnes i flere kategorier, men teller bare én gang i utvalget.

Plasslinse viser diskbruk, mappesti, filvalg og bobler. Klikk på en mappe for å åpne den, et filnavn for forhåndsvisning eller en valgbar filboble for å endre utvalget. Ny skanning nullstiller utvalget. Filer må gjennomgås før flytting til papirkurven.

Skylagring bruker lokale synkroniserte mapper. Velg en mappe og trykk Skann. Ingen kontopålogging hos skyleverandøren. Universelle apper vises med hele hovedfilens størrelse. Klar endrer ikke arkitekturene og tømmer ikke papirkurven. Tilgangsforespørsler bygger på appenes deklarasjoner og viser ikke faktiske tillatelser. Homebrew-oppdateringer startes i Mine verktøy.

Bildene Klar-Visning-*.png er eksempler fra testdata. Windows-versjonen er uendret.

Klikk på disken i hurtigmenyen for å se ledig plass og endringer siden menyen ble åpnet. Velg Nettverk for å se trafikk og toppfart. Før du skanner på Windows kan du aktivere «Finn også lignende bilder». Se [status og testdekning](STATUS.md).

## Windows

Se Windows/LES-MEG.txt. Kjør Windows/Bygg.ps1 med .NET 10 SDK og Rust for x86_64-pc-windows-msvc for å bygge den selvstendige Windows-utgaven. Behold klar_core.dll sammen med Klar.exe. Etter bygging kan du teste filskanneren med dotnet run --project WindowsTests/Check.csproj. Testen oppretter en symbolsk lenke i en testmappe og trenger rettigheter til det.

På macOS kan du teste Windows-skanneren mot samme Rust-kode med disse kommandoene.

```sh
mkdir -p .checks
rustc --edition 2021 --crate-type cdylib -O Core/portable.rs -o .checks/libklar_core.dylib
DYLD_LIBRARY_PATH="$PWD/.checks" dotnet run --project WindowsTests/Check.csproj
```

## Mac


Velg Systemoversikt i topplinjen eller viftetallet i menyen. «Frigjør» ber om godkjenning for å tømme systemets filbuffer i RAM. Filer kan åpne tregere etterpå. «Bare Klar» frigjør lokalt. Ingen av valgene lukker apper.

Åpne Klar.app. Bygget med SwiftUI for macOS 14 eller nyere, testet på macOS 27.2 og lokalt ad hoc-signert. Appen er ikke notarisert. Bygg fra kilde med ./build.command i prosjektmappen med Xcode og Rust installert. ./Tests/check.command tester midlertidige filer og genererer forhåndsvisninger og ikon. Kjør byggeskriptet etter ikonendringer.

Se [nyheter, bruk og begrensninger i 3.0](STATUS.md).

## Endringer i versjon 1.3

- Velg «Tilpass skanning» i Smart pleie. Klar husker hvilke av de fem modulene som skal kjøres.
- I Programmer viser «Appfiler» tilknyttede filer. Se gjennom utvalget før du flytter noe til papirkurven.
- Plasslinse viser de fem største elementene i bobler. I Skylagring kan du gå inn i undermapper og tilbake.
- Menylinjen har CPU-graf, minnefordeling og en ring for brukt diskplass.
- Se [gjennomgangen av filmen](VIDEO.md) for kort, bevegelser og fargevalg.

## Endringer i versjon 1.2

Alle vinduer bruker nå heldekkende bakgrunn, og skanneknappen og indikatorringen er flyttet innenfor vinduet. De nye tegningene, kortbevegelsen, viskeren og boblene er laget i SwiftUI og Canvas. Filmreferansen er MacPaws [Tidy Up Your Mac](https://www.youtube.com/watch?v=F_kqk_I8Gq8), særlig kortovergangen rundt 9–13 sekunder, programikonet ved 25 sekunder, lagringsboblene ved 31 sekunder og resultatkortet ved 37 sekunder. Appen bruker macOS-systemskriften. Mål, farger og bevegelser er anslag. Ingen lyd eller bilder er hentet ut av filmen.

### ClamAV

Homebrew-installasjonen ligger på denne Macen og er ikke inkludert i ZIP-filen. Ved flytting til en annen Mac må ClamAV og FreshClam konfigureres separat. Velg Mine verktøy → Søk med ClamAV for en bestemt fil eller mappe. Velg Oppdater virusdatabase for å kjøre FreshClam. Ingen automatisk systemtjeneste er installert.

Under Beskyttelse eller Innstillinger kan du inkludere Nedlastinger i Smart pleie og Beskyttelse. Dette er separat fra kontrollen av nyankomne filer. Ingen av valgene aktiveres av installasjonen. ClamAV-funn vises for manuell gjennomgang. Skanningen kan være begrenset av motorens størrelsesgrenser, formatstøtte og filtilgang. Den er ingen garanti mot skadevare.

### Prosjektopprydding

Mine verktøy → Byggemapper og avhengigheter lar deg velge en prosjektmappe. Dette er en selvstendig Swift-implementasjon inspirert av [Mole](https://github.com/tw93/mole). Klar bruker ikke Mole-kode og kjører ingen mo-kommandoer. Kjente mapper må ligge ved siden av en tilhørende prosjektfil, for eksempel .build ved Package.swift eller node_modules ved en støttet låsefil. Tid siden siste endring vises. Les innholdet før du velger noe. Endrede tredjepartsfiler kan gå tapt ved ny installasjon. Innstillinger → Beskyttede stier sperrer vanlige papirkurvhandlinger for oppførte stier, overordnede mapper og innhold. Beskyttede stier sperrer også de egne iCloud-handlingene. De begrenser ikke lesing, hurtigvisning eller vanlig synkronisering.

## Menylinje og lyder

Trykk på skjermikonet i menylinjen. Velg et kort for utvidet visning. CPU og minne viser også de største prosessene. For vanlige apper kan du be om avslutning etter bekreftelse. Nettverkspanelet kan starte Apples nettverkstest, som bruker internettdata. Nettverk trenger to målinger. Grafene oppdateres mens menyen er åpen. CPU bygger på endringer i prosessortellere, og prosesser kan bruke flere kjerner. Minne viser aktive, låste og komprimerte sider. Nettverk summerer en-grensesnitt. Eksterne enheter er monterte eksterne volumer. Lav diskplass markeres under 10 prosent. Målingene er lokale. Menyen kan åpne Klar etter at vinduet er lukket. ⌘Q avslutter også menylinjen. Du kan be macOS åpne Klar ved innlogging i Innstillinger. Valget er av som standard.

Slå av lydeffekter under tannhjulet i menyen eller juster volumet under ⌘,. Fem nye lyder følger med i Sounds. Systemvalget Reduser bevegelse demper blant annet overgangene, rotasjonen og partiklene.

## Skanning og opprydding

Smart pleie kombinerer buffer og logger, signaturkontroll, prosessoversikt, installasjonsfiler og duplikater i Nedlastinger. Vis åpner den aktuelle kategorien. Avkryssing på et kort velger alle redigerbare oppføringer der. Vis alle åpner hele listen. Ingen valg er forhåndsutfylt. Programmer viser også apper, versjoner, tilknyttede filer og mulige rester i brukerens hurtigbuffer. Manglende registrering betyr ikke nødvendigvis at en app er slettet. Tilgangsforespørsler viser appens deklarasjoner, ikke faktiske tildelinger.

I Mine filer kan du velge flere mapper og sammenligne bilder eller duplikater side ved side. SHA-256 brukes ved lik størrelse. For bilder brukes en visuell 64-bits sammenligning som kan slå feil. Rust sammenligner bildeavtrykk med opptil fire bit forskjell, også etter 3 000 bilder. Alder bruker siste endring. Lokale modellfiltyper prioriteres foran størrelse og alder. Plasslinse viser opptil åtte bobler per side og tillater valg av enkelte vanlige filer under hjemmemappen. Skylagring viser lokale skymapper. I iCloud kan en ferdig opplastet, oppdatert fil uten synkroniseringskonflikt frigjøres lokalt etter bekreftelse. Dette gjelder også filer i undermapper.

Utvalget beholdes gjennom søk og filtrering i samme resultat. Lukk berørte programmer, sjekk stiene og behold en original før du bekrefter. En valgt mappe inkluderer skjult innhold. Klar sjekker identitet og endringsdato på valgte oppføringer, ikke hvert barn av en mappe. Flytting i synkroniserte mapper kan påvirke andre enheter. Papirkurven tømmes ikke. Bruk Legg tilbake i Finder der dette er tilgjengelig. Logiske størrelser angir ikke hvor mye fysisk plass du får tilbake.

## Mine verktøy

- Homebrew viser utdaterte casks og formulae og kan oppgradere én etter bekreftelse. macOS-oppdateringer kan listes. App Store åpnes separat. Ingen generell Sparkle-oppdatering.
- Diskkontroll, oppretting og listing av lokale Time Machine-øyeblikksbilder, Spotlight-status og tømming av DNS-buffer bruker lokale systemverktøy. DNS krever godkjenning i macOS. Skjermvask avsluttes med Esc eller dobbeltklikk.
- Valgfri ClamAV-integrasjon krever lokalt installert clamscan og en konfigurert, oppdatert database. FreshClam kan startes fra verktøyene. Den enkle nedlastingskontrollen, som er av som standard, gjelder nye eller endrede vanlige filer rett i Nedlastinger og ekstra valgte mapper etter to stabile målinger med 15 sekunders intervall mens Klar kjører, også med hovedvinduet lukket. Eksisterende filer ved oppstart utelates. Manuell karantene finnes under Beskyttelse. Dette er ikke systemdekkende sanntidsvern. Signaturkontroll er ingen garanti mot skadevare.

## Verifisering og forskjeller

Testene omfatter like store filer, duplikater, syklisk lenke, erstattet fil, filtrering, syntetisk Homebrew-liste og ClamAV på ufarlige testfiler. Ytelsesskanning, vindu og navigasjonslyd er testet i den bygde appen. Menyens innhold er rendret med lokale målinger. Installasjon av appoppdateringer, systemendringer, fjerning og iCloud-frigjøring er ikke kjørt på brukerens data.

Klar er et selvstendig program. Ikoner, bevegelse og lyd er egne tolkninger. Blant forskjellene er manglende Moonlock, fullstendig avinstallering, full postkassetilkobling, full browserhistorikk, ekstern skyadministrasjon, CPU-temperatur i grader og systemdekkende frigjøring av minne. Filtilgang avhenger av macOS. Symbolske lenker og skjulte filer hoppes normalt over. Enkelte synkroniserte mapper kan hente filer.

## Referanser

[MacPaw](https://macpaw.com/cleanmymac) · [Smart Care og skjermbilder](https://macpaw.com/support/cleanmymac/knowledgebase/smart-care) · [Funksjonsoversikt](https://macpaw.com/support/cleanmymac/knowledgebase/missing-features) · [Menyen](https://macpaw.com/support/cleanmymac/knowledgebase/cleanmymac-menu) · [Videoguide](https://www.youtube.com/watch?v=Vlm4Fipjowo) · [Produktvideo](https://www.youtube.com/watch?v=F_kqk_I8Gq8) · [ClamAV](https://docs.clamav.net/manual/Usage/Configuration.html) · [Homebrew](https://docs.brew.sh/Manpage)
