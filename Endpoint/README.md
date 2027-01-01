# Utviklingstest for Endpoint Security på Mac

Komponenten følger ikke med i Klar.app. Kjør `./Endpoint/check.command` på Mac for å teste filidentitet, frister og samtidige svar uten å abonnere på systemhendelser. `python3 Tests/ArchiveProbe.py` kobler Rust-kontrollen til en egen testprosess med libclamav og en lokal, ufarlig signatur. Testen krever ingen administratorrettigheter.

Ved AUTH_EXEC sjekkes programmet og eventuelt skriptet mot bekreftede funn fra de siste 15 minuttene. For ukjente filer kaller adapteren en skanner på en åpnet filbeskrivelse. Rust sjekker enhet, inode, størrelse og endringstid mot hendelsen før kontrollen og mot filen og stien etterpå. Status 1 betyr et bekreftet funn og fører til avslag dersom svaret kommer i tide. Status 0 fjerner et tidligere funn.

Skript og tilhørende program kontrolleres parallelt. Hver av dem opptar én av åtte plasser. Rust samordner svarene og fristen slik at et bekreftet funn kan gi umiddelbart avslag. Begge filer må være kontrollert uten funn før hendelsen regnes som ferdig kontrollert. Et ufullstendig svar fra den ene filen kan dermed ikke overskrive et funn i den andre.

Adapteren venter maksimalt 750 ms og reserverer 100 ms av systemfristen til svar. Den begrenser antall samtidige kontroller til åtte. Ved tidspress, overbelastning eller ufullstendig kontroll uten bekreftet funn tillates kjøring. Telleren `klar_incomplete_events` øker. Et sent funn kan stoppe senere forsøk. Det kan ikke omgjøre en tidligere tillatelse. Kode som lastes inn i en eksisterende prosess dekkes ikke.

En separat signert vert med rettighet fra Apple må levere skannerfunksjonen til `klar_endpoint_start`. Bruk en isolert skanner med autentisert kommunikasjon. Ikke kjør Klar.app eller en brukerskrivbar Homebrew-installasjon som systemtjeneste. Verten må følge med på svarfeil, håndtere bytte av signaturgenerasjon og vente på `klar_endpoint_drain` og avsluttede tilbakeringinger før `es_delete_client`. Produksjonsvert, signering og ende-til-ende-test med faktiske systemhendelser gjenstår.

## Separat skanner under test

Kjør `python3 Tests/ArchiveProbe.py` på en Mac med lokal libclamav. Testen bruker en midlertidig database og en ufarlig markør i et ZIP-arkiv. Den starter ingen systemtjeneste.

Med `klar_descriptor_worker` mottar en egen Rust-prosess en privat Unix-sokkel på standardinngangen. Arbeidsprosessen avviser root og forskjellig reell og effektiv bruker-ID. Etter kompilering og kontroll av databasen signaliserer den at den er klar. Verten sender en skrivebeskyttet filbeskrivelse og en separat svarforbindelse per forespørsel via SCM_RIGHTS. Fire tråder deler én motor. Filnavnet er bare en etikett for ClamAV. Et uteblitt svar gir ufullstendig kontroll. Den separate kanalen hindrer at et sent svar brukes på neste fil.

Testverten i `ipc_probe.rs` kobler dette til `klar_exec_inspect`. Testen dekker samtidige forespørsler, omdøping, databaseendring og frakobling. Den verifiserer ikke AUTH_EXEC i macOS. Testbygget med `klar_archive_test` skal bare brukes i den midlertidige testmappen.

`klar_endpoint_start_connected` kobler adapteren til den private svarforbindelsen og venter på motorens klarsignal før abonnementet opprettes. Verten må opprette sokkelparet selv og kun levere den andre enden til en verifisert, uprivilegert skanner. Lukk vertens opprinnelige deskriptor etter tilkobling. Ved motorbytte kan verten kalle `klar_engine_connect` på en administrasjonstråd. En mislykket tilkobling erstatter ikke aktiv motor. Etter avsluttet abonnement og drenering må verten kalle `klar_engine_disconnect`. Den lokale testen bruker samme Rust-kobling, uten å opprette et systemabonnement.
