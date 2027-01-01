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

## Nytt i 4.1.2

Rust velger bildeformater for begge plattformene. Mac kontrollerer appsignaturer mens ClamAV leser Nedlastinger når virussøk er slått på. Se skannetiden under Min aktivitet. Windows sammenligner opptil tre størrelsesgrupper samtidig og viser tiden i resultatlinjen.

## Nytt i 4.1.1

Duplikatsøk hopper over unødvendige sorteringsrunder i Rust. Mac gjenbruker filstier under sortering, og Windows gjenbruker lesebufferen. Full sammenligning med SHA-256 er beholdt. Tests/group-speed.command sammenligner bare grupperingen på 500 000 syntetiske filstørrelser med v4.1.0.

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




## Nytt i 3.0

- Mac har Systemoversikt i verktøylinjen og i hurtigmenyen under Eksterne disker. Klikk utenfor hurtigmenyen eller bruk Escape for å lukke. Kort og paneler har mykere overganger med støtte for Reduser bevegelse.
- Batterikortet viser sykluser, effekt, ladenivå og tidsanslag når tallene er tilgjengelige. Maksimal kapasitet leses fra macOS ved første måling, med et kapasitetsestimat som reserve. Viftedata kommer fra første vifte via skrivebeskyttet avlesning. 
- Klikk på Minne eller CPU for å sortere toppappene. Rust tilordner underprosesser til nærmeste synlige app. Minnet inkluderer prosessens fysiske fotavtrykk når tilgjengelig, ellers resident minne. Summen av appverdiene kan overstige fysisk RAM. Første CPU-måling trenger to prøver.
- Frigjør ber om administratorgodkjenning for systemets filbuffer i RAM på Mac og Windows. Bare Klar frigjør ubrukt minne lokalt. Ingen av handlingene lukker apper. Tømming kan føre til tregere filtilgang og gir ingen garantert gevinst. Rust beregner median av tre avlesninger før og etter. Tallene er for hele maskinen og påvirkes av andre prosesser og tiden brukt på godkjenning. Mac viser frie sider uten spekulative sider. Windows viser tilgjengelig fysisk RAM.
- Windows har et separat Rust-program for å be systemet tømme filbufferen. Det er innebygd i Klar.exe. Ytelse åpner prosessoversikten. Batterikortet leser tilgjengelige WMI-data og kan vise vifteverdier når LibreHardwareMonitor kjører. Det setter ingen vifteprofiler.
- 19 Rust-tester, test av bakgrunnsprogrammet, Mac-integrasjon og C#-tester med lokal Rust-kjerne er kjørt. Windows er krysskompilert. UAC, sensorstøtte og grensesnittet på Windows er ikke verifisert på PC. Ingen systembuffer ble tømt under test.

## Nytt i 2.9

- Hurtigmenyen beholder fargene når du åpner et detaljpanel. På Mac dekker bakgrunnen nå begge kolonnene og hele høyden. På Windows får det aktive kortet en kort animasjon når bevegelse er slått på.
- Mac-status viser snitt og topp for de siste 5, 20 eller 40 målingene. Windows viser snitt og topp i CPU- og minnepanelene. Rust beregner statistikken på begge plattformer. Varsler om høy CPU-bruk krever fortsatt fem sammenhengende gyldige målinger.
- «Frigjør» lukker ingen apper. På Mac slipper Klar ferdigspilte lyder og ber sin egen minnebehandler returnere ledige blokker. Null byte er et mulig resultat. På Windows ber Klar .NET om en optimalisert minneinnsamling og viser endringen i Klars administrerte minne. Det er ingen garanti for lavere total RAM-bruk.
- Mac har en separat handling for systemets filbuffer i RAM. Den ber om bekreftelse før macOS ber om administratorgodkjenning for /usr/sbin/purge. Dette kan gjøre filtilgang tregere. Det er ingen rutinemessig optimalisering. Manuell avslutning av apper finnes fortsatt under CPU med egen bekreftelse.
- 16 Rust-tester, én test av bakgrunnsprogrammet, Swift-integrasjon og C#-testene mot Rust på Mac passerte. Menytestene kontrollerer farge og dekning i skjermbilder. Skriptet for systembufferen ble syntakssjekket uten å kjøre kommandoen. Windows x64 er krysskompilert og må prøves på en PC.

## Nytt i 2.8

- Åpne diskkortet i hurtigmenyen for å se en animert kapasitetsring, endring i ledig plass og laveste måling siden menyen ble åpnet. Endringen omfatter hele disken. Den kan skyldes andre programmer. Under 10 % ledig plass viser panelet hvor mye som mangler for å nå denne grensen.
- Mac viser også brukt og ledig plass for eksterne volumer. Du kan fortsatt åpne dem i Finder og be om utløsing med bekreftelse.
- På Windows åpner alle seks kortene egne detaljpaneler. Batteri viser strømkilde og Windows sitt tidsanslag når det er tilgjengelig. Enheter viser flyttbare disker med kapasitet og åpning i Utforsker. Windows kan klassifisere en ekstern SSD som fast disk. Bruk «Åpne Denne PC-en» for å se flere stasjoner.
- Rust beregner plassbruk og endringer. Manglende eller ugyldige verdier og endringer i total kapasitet starter en ny måleserie. Windows bruker systemdiskens ledige plass for brukeren. Diskkvoter kan derfor påvirke tallene.
- Begge bildeindeksene bruker nå samme Rust-funksjon for å finne kandidater og velge nærmeste treff. Hver oppføring bruker 32 byte i indeksen, i tillegg til en felles oppslagstabell og plattformens metadata. Windows går fra C# til Rust én gang per miniatyrbilde. Visuell likhet kan fortsatt gi feiltreff.
- 15 Rust-tester, testen av bakgrunnsprogrammet, Swift-integrasjonstestene og C#-testene passerte. Mac-utgaven er lokalt signert uten notarisering. Windows x64 er krysskompilert og usignert. C#-testene bruker Rust-biblioteket på Mac. WPF, Windows-DLL, fysiske enheter og Windows-papirkurven krever fortsatt praktisk testing på Windows.

## Nytt i 2.7

- Velg Nettverk i hurtigmenyen. Grafen viser opptil 40 målinger. Begge utgavene viser toppfart og mengden data som ble sendt og mottatt mens menyen var åpen. Pek på grafen for å lese av et tidspunkt. Tallene per nettverkskort er systemets egne tellere og kan dekke et lengre tidsrom.
- Rust summerer endringer per retning før avrunding og ignorerer tilbakestilte tellere. Nye nettverkskort trenger to avlesninger. Mac måler grensesnitt med navn som starter med en. Windows måler aktive Wi-Fi- og Ethernet-kort. Dette er trafikk på grensesnittene, inkludert lokal trafikk.
- Mac har fargekodede felt for nedlasting og opplasting. Windows har fått et eget nettverkspanel, markering av aktivt kort og interaktive grafer for CPU, minne og trafikk. Grafene åpnes med en kort animasjon når bevegelse er aktivert.
- På Windows kan du krysse av for «Finn også lignende bilder» før du velger mapper. Kategorien «Lignende bilder» har forhåndsvisning side ved side. Bilder som allerede inngår i en gruppe identiske filer utelates fra denne sammenligningen.
- Begge utgaver beregner et visuelt avtrykk i Rust fra 9 × 8 gråtoner. Avtrykket sammenlignes med lysnivået i fire områder. Lav kontrast kan utelukke reelle treff, og ulike farger med samme lysstyrke kan gi feiltreff. Se på bildene før du velger filer.
- 12 Rust-tester, én test av bakgrunnsprogrammet og Mac-integrasjonstestene passerte. C#-testene brukte simulerte miniatyrbilder og et lokalt Rust-bibliotek på Mac. Windows x64 er krysskompilert. WPF, bildeavkoding, Windows-DLL og papirkurv må prøves på en PC.

## Nytt i 2.6

- Begge plattformer bruker Rust til å klassifisere filer og gruppere duplikatkandidater etter størrelse. Filer på null byte inngår ikke i sammenligningen. Store kandidater prøveleses før full SHA-256-kontroll. Klassifisering gir installasjonsfiler og lokale KI-modeller egne grupper før størrelse og alder vurderes.
- Hurtigmenyen viser aktiv skanning, opprydding eller ferdige resultater. Stopp avbryter videre behandling. Allerede flyttede filer legges ikke tilbake automatisk. På Mac teller «kontroller» rapporterte arbeidssteg, som kan omfatte samme fil flere ganger.
- På Mac viser CPU-grafen tidspunkt og måleverdier under pekeren. Sammenlign viser original og kopi side ved side. Hvis en original er valgt, må den fjernes fra utvalget før opprydding. Når en kjent kopi skal flyttes, sjekker Klar at originalen fortsatt finnes og at innholdet er identisk. Dette er ikke en lås mot samtidige endringer.
- På Windows kan du velge flere mapper under Mine filer eller bruke Legg til mappe fra trefflisten for å søke på tvers av disker. Overlappende mapper telles én gang. Plasslinse viser de valgte mappene på øverste nivå. Sammenlign viser plassering, navn og størrelse. Opprydding på nettverksdisker og flyttbare disker er fortsatt sperret.
- CPU og Minne i Windows-menyen åpner et panel med historikk og fem prosesser. CPU-andeler beregnes av total logisk kapasitet. Prosesser som krever ekstra tilgang hoppes over. På smale skjermer erstatter detaljene hovedpanelet midlertidig.
- Kontrollert med ti Rust-tester og én test av bakgrunnsprogrammet, Swift-integrasjon og C#-tester mot samme Rust-kilde på Mac. Windows-bygget er krysskompilert. Native Windows-visninger, prosessmålinger, DLL og papirkurv er ikke testet på en PC.

## Nytt i 2.5

- Mac og Windows deler Rust-kode for prosessorbelastning, nettverkshastighet, Plasslinse, plassering av filutdrag og anbefalinger. Rådata kommer fra operativsystemet. Minnebruk på Mac og Windows måles på forskjellige måter.
- Klikk på Mac-status øverst i Klar-menyen. Grafene viser opptil 40 målinger mens menyen er åpen. Klikk på CPU, Minne eller Lagring for å gå videre til detaljene.
- Begge utgavene vurderer blant annet mindre enn 10 % ledig disk, minst 90 % minnebruk, lavt batteri og minst 85 % gjennomsnittlig CPU-bruk over fem målinger. Dette er lokale indikatorer, ingen diagnose.
- Windows har ny startillustrasjon med animert visker og lydeffekter. Hurtigmenyen har seks statuskort, nettverkshastighet for aktive Wi-Fi- og Ethernet-grensesnitt og valg mellom minne- og CPU-graf. Enheter teller stasjoner Windows klassifiserer som flyttbare.
- Windows har fått Plasslinse. Fra startsiden måles mapper uten innholdssammenligning. Fra en resultatliste kan du bla i skannede filer og mapper uten å lese disken på nytt. Tre utdrag brukes til å filtrere store duplikatkandidater før full SHA-256-sammenligning.
- Windows-pakken trenger både Klar.exe og klar_core.dll. Den er krysskompilert på Mac. Tester av skanning og koblingen mellom C# og Rust er kjørt med macOS-biblioteket. Windows-grensesnittet, DLL-en og papirkurven må fortsatt prøves på Windows.

## Nytt i 2.4

- På Mac bruker Klar nå et eget statusikon med en stjerne i en skjerm. Velg Klar → Vis Klar-ikonet på nytt for å registrere det på nytt. Hvis det er for lite plass i menylinjen, åpner skjermknappen i hovedvinduet samme panel. Appen må kjøre. Innstillingene har en bryter for menylinjen.
- Rydd opp åpner en skanning. Frigjør ber om å frigjøre ubrukt minne i Klar. Test hastighet krever bekreftelse. Åpne resultater eller en pågående skanning beholdes når du bruker snarveier til hovedvinduet.
- Rust beregner CPU-andeler og plassering av opptil åtte bobler om gangen i Plasslinse. Når pekeren hviler på en boble, vokser den og de andre flytter seg. Redusert bevegelse slår av forstørrelsen.
- Windows x64 er en egen testversjon i C# og WPF. Den omfatter søk i Nedlastinger, valg av mappe, midlertidige filer, duplikater, gjennomgang før flytting og status ved klokken. Den har snarveier til innebygde Windows-verktøy. Den har ikke funksjonslikhet med Mac-appen.
- Mac-testene omfatter registrering, ny oppretting og fjerning av statusikonet. Synlighet i den fysiske menylinjen styres også av macOS. Windows-skanneren ble testet med midlertidige data på macOS. Windows-vinduet, systemikonet og flytting til Windows-papirkurven er ikke kjørt på Windows.

## Nytt i 2.3

- Når Programmer og Mine filer er valgt i Smart pleie, deler installasjonssøket og duplikatsøket én gjennomgang av filene. Viruskontrollen og selve innholdssammenligningen gjør egne lesinger.
- Under Mine filer kan du velge en prosjektmappe. Rust gjenkjenner nå også .ruff_cache, .parcel-cache, .turbo og bun.lockb. Den måler byggemappen med skjulte filer, hopper over lenkemål og avviser ufullstendige mapper og underliggende Git-, Mercurial- og Subversion-arkiver. Rett før flytting sjekkes prosjektmarkøren og filmetadata på nytt. Dette kan ta litt tid. Kontrollen er ingen lås mot samtidige endringer.
- Under flytting viser Klar gjeldende navn og antall behandlede elementer. Stopp lar pågående flytting fullføres og hopper over resten. Allerede flyttede elementer blir i papirkurven. Redusert bevegelse slår av partiklene.
- Batteri i menylinjen viser ladenivå, estimert tid når tilgjengelig, sparebluss og maskinens tilgjengelige helsedata. Kapasitet er et forhold mellom to maskinvarerapporterte verdier og kan avvike fra Systeminnstillinger. Batteritemperatur er forskjellig fra CPU-temperatur.
- Nettverk skiller nå innkommende og utgående trafikk over de siste 40 måleintervallene mens menyen er åpen. Rust beregner byte per sekund for hvert en-grensesnitt. Tellere som har gått bakover gir null for det intervallet. Flere grensesnitt kan omfatte samme trafikk.

## Nytt i 2.2

- Rust følger endringer i valgte mapper. Etter to stabile målinger sender Klar nye eller endrede filer i grupper på opptil 40 til ClamAV. Ved skannefeil prøver Klar igjen etter ett minutt. Det er fortsatt en valgfri kontroll mens appen kjører. Den fanger ikke opp filer som opprettes og forsvinner mellom målingene.
- Bakgrunnsprogrammet KlarDaily er skrevet i Rust. Det beholder tidspunkt og virkemåte og lagrer siste rapport lokalt. Testene bruker midlertidige filer og simulerte returverdier. Ingen registrering hos macOS ble gjennomført.
- Trykk på Beskyttelse i menylinjen for å se ClamAV-versjon, mappekontroll, siste kontroll og siste rapport fra den daglige skanningen. Lydbryteren ligger nå under tannhjulet. Skjermikonet til venstre åpner Smart pleie.
- Menyens løpende målinger bruker macOS-grensesnitt for prosessbruk, minne, batteri og nettverk. Tallene for apper gjelder hovedprosessen til vanlige programmer som macOS gir tilgang til. CPU-belastning for én app kan overstige 100 prosent på flere kjerner.
- I Skylagring kan du be iCloud Drive laste ned en fil. Velg én eller flere fullførte kopier og trykk «Frigjør lokalt» for å gjennomgå dem før bekreftelse. Klar kontrollerer stier, filidentitet, endringstid, opplasting og konflikter på nytt. Etter godkjenning avgjør macOS når plassen blir ledig. Oppdater visningen etter nedlasting. Andre skyleverandører støttes som lokale mapper. Testene verifiserer at lokale testfiler utenfor iCloud avvises. Ingen reelle skyoperasjoner er gjennomført.
- Karantene støtter undermapper av Nedlastinger. Den opprinnelige mappen må finnes for å gjenopprette en fil. En navnekollisjon eller en symbolsk lenke i målstien stopper gjenopprettingen.
- Nytt lys på skjermen følger viskeren. Kortene har lysere glasskanter, og kulen stiger og dreier mellom skannetrinnene. Reduser bevegelse demper bevegelsene.

## Nytt i 2.1

- Rust grupperer filer etter størrelse, leser tre utdrag à 8 KiB av store kandidater og indekserer bildeavtrykk i fem deler. Ved samsvar i utdragene sammenligner Klar fremdeles SHA-256 av hele filen med CryptoKit. Fremgangsmåten kan spare lesing av store, ulike filer med samme størrelse. Det er ingen påstand om generell hastighetsøkning.
- Mine verktøy → Rydd i Apple Mail behandler inntil 250 meldinger som er markert i fremste Mail-vindu. Klar kan markere et mindre utvalg der. Arkivering og sletting skjer i Mail. Automatisering må være tillatt. Klar ber ikke om meldingstekst og skriver ikke emnene til loggen.
- Mine verktøy → Nettlesere gir bufferkontroll for installerte nettlesere og veiledning til deres personvernvalg. Lukk berørte apper før du rydder. I Programmer → Appfiler finnes valg for nullstilling og avinstallering. Nullstilling gjelder gjenkjente innstillinger, logger, webdata og buffere. Kontroller hvilke filer som er valgt. Mapper med lokale appdata krever eget valg.
- Innstillinger → Skann nye filer med ClamAV støtter ekstra mapper. Endringer starter kontrollen på nytt med dagens innhold som utgangspunkt. Kontroll av eksisterende filer krever manuell skanning. Den daglige jobben gjelder fortsatt bare Nedlastinger. Kontroll av nye filer er av som standard og omfatter ikke undermapper.
- Velg lokal mappe fra iCloud Drive, en synkronisert leverandør eller en annen mappe i Skylagring. Vær obs på at hurtigvisning kan hente en lokal kopi.
- CPU-panelet har kort for varme og oppetid. Bakgrunn, fokus, høyder og kortplassering bygger på [referansen fra MacPaw](https://cms-assets-proxy.macpaw.com/cdn-cgi/image/format=auto,quality=90/92778e4c-409c-456c-ad58-a7e9aac5045d.webp). Grafen er basert på maskinens målinger. Illustrasjoner reagerer på musepekeren. Reduser bevegelse slår av de nye bevegelsene.

## Ta i bruk

Åpne Klar.app fra en fast plassering. Introduksjonen kan åpnes på nytt med spørsmålstegnet. Velg flere mapper med ⌘ i Mine filer. Overlappende røtter slås sammen. Duplikater sammenlignes på tvers av valgte mapper og monterte disker. Noen skymapper utelates fra sammenligningen for å unngå nedlasting. Hurtigvisning av en skyfil kan laste den ned.

Plasslinse fordeler innholdet over sider med opptil åtte bobler. Klikk for å åpne en mappe eller forhåndsvise en fil. Boblene fordeles med en enkel kollisjonsberegning. Størrelsene er tilpasset lesbarhet. Listen viser de beregnede størrelsene.

I Beskyttelse kan du aktivere virussøk og skanne Nedlastinger. Du kan flytte enkeltfunn i Nedlastinger og undermapper til lokal karantene etter bekreftelse. Åpne karantene for å legge dem tilbake. Filer som har endret seg blir avvist. Karantenen bruker den skjulte mappen .Klar-Karantene i Nedlastinger og endrer filnavnet. Andre programmer som kjører som deg kan fortsatt få tilgang. Funn fra det separate kommandolinjesøket håndteres manuelt.

Under Innstillinger kan du be macOS registrere en separat daglig jobb kl. 12 lokal tid. Jobben forsøker først FreshClam og deretter ClamAV i Nedlastinger. Siste status vises i Innstillinger. Avregistrering skjer med samme bryter. Dette krever lokal ClamAV med fungerende database og tilgang til mappen. Registrering kan kreve godkjenning i macOS. Den separate jobben er ikke aktivert eller testet på denne Macen. Den løpende kontrollen av nye nedlastinger mens Klar er åpen er et eget valg.

## Begrensninger

- Ingen systemdekkende filtrering eller blokkering, Moonlock eller lesing av andre appers faktiske personverntillatelser. Kontroll av oppstart ser etter programstier som mangler eller ligger i midlertidige mapper, og kan gi falske utslag.
- Temperaturhistorikken bruker macOS sine fire varmenivåer mens menyen er åpen. Ingen direkte CPU-sensor i grader eller systemdekkende tømming av RAM. Knappen Frigjør ber macOS frigjøre ubrukt minne i selve Klar og viser returnert antall byte. Du kan også be utvalgte apper om å avslutte. Anslått batterikapasitet avhenger av tilgjengelige målinger.
- Appfiler lar deg velge innstillingsfiler. Det er ingen full tilbakestilling av alle appdata. Påloggingsobjekter styres i Systeminnstillinger.
- Ingen direkte tilgang til en hel postkasse, sletting av historikk eller økter, eller fjernstyring av skylagring.
- Ingen automatisk oppdateringskanal for Klar. Apple-distribusjon krever sertifikat og notarisering. Bygget er lokalt ad hoc-signert.
- Ingen påstand om identisk grafikk, lyd eller funksjonalitet med CleanMyMac. Alle ikoner og lyder er egne versjoner.
- Oppdateringer, systemendringer, utløsing av disk, sletting av personlige data og gjenoppretting av faktiske skadevarefunn inngår ikke i testen.

## Bygg

Xcode, Apple Silicon, Rust (rustc i PATH) og macOS 14 eller nyere. Kjør ./Tests/check.command og deretter ./build.command. Rust-delen er statisk lenket, uten eksterne crates. Rust utfører mappeberegning, duplikatfiltrering, bildesammenligning, endringskontroll og den daglige jobben. Klar bruker fremdeles SwiftUI, AppKit og CryptoKit. Tester bruker genererte data. Endringen i fri plass på hjemmedisken inkluderer annen aktivitet og kan være null etter flytting til papirkurven.

## Distribusjon

distribute.command er en separat, ikke kjørt distribusjonsjobb. Bare syntaksen og sperren mot utilsiktet innsending er testet. For en signert distribusjonskopi kreves DEVELOPER_ID satt til en gyldig Developer ID Application-identitet og NOTARY_PROFILE satt til en eksisterende nøkkelringprofil for notarytool. Bare kjøring med --submit-to-apple sender arkivet til Apple. Den lokale testversjonen erstattes ikke av den signerte kopien.

[Apple om notarisering](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) · [Bakgrunnsjobber](https://developer.apple.com/documentation/servicemanagement/smappservice) · [Særskilt tillatelse for Endpoint Security](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.endpoint-security.client)

## Lokal kontroll

I 2.1 er 5 000 syntetiske bildeavtrykk, store filer med avvik utenfor stikkprøvene og lesing av testmapper kontrollert. Mail-skriptene ble kompilert uten tilgang til brukerens meldinger. Ingen aktivering av bakgrunnsjobb, programfjerning eller opprydding av personlige filer er utført.

### Tidligere måling i 2.0

To målinger med optimalisert Swift og Rust, hver med fire gjennomganger av samme mappe med 300 små filer, ga henholdsvis 117 og 86 ms for Swift og omkring 3,2 ms for Rust. Dette er små, lokale målinger med mulig påvirkning fra filbuffer og annen aktivitet. De sier ingenting om hvor mye raskere en hel skanning blir. Rust-testen dekker avbrudd, Unicode, skjulte filer, symbolske lenker og en manglende mappe. Swift-testene dekker også karantene med navnekollisjon, duplikater mellom mapper og to typer Homebrew-pakker.

### Ekstra test av filfilteret

Tests/filter.rs lager 64 filer à 1 MiB med lik størrelse og ett identisk par. Filtreringen valgte riktig par. Tre utdrag per fil pluss full lesing av paret tilsvarer 3,5 MiB logiske lesinger mot 64 MiB ved full lesing av alle. Det er et konstruert eksempel. Når mange filer har like utdrag, vil full sammenligning fortsatt være nødvendig. Ved siste test returnerte forespørselen om minnefrigjøring 0 byte.

### Kontroll av tomgang i 2.2

Startsiden spiller en kort sekvens ved åpning og når pekeren kommer tilbake over illustrasjonen. Den gamle versjonen viste rundt 75 % prosessorbruk med Smart pleie åpen. Etter at startanimasjonen i 2.2 var ferdig, viste tre lokale målinger med ps 0,0 % og uendret akkumulert prosessortid over omtrent sju sekunder. Dette er øyeblikksmålinger på én Mac, ikke et anslag for skanning eller vedvarende bruk. Tests/time.c kontrollerer at prosessortiden fra Macens tellere regnes om til sekunder med riktig tidsbase.
