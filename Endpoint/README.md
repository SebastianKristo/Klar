# Utviklingstest for Endpoint Security på Mac

Dette er en separat komponent for å teste avgjørelser ved AUTH_EXEC. Den følger ikke med i Klar.app. Kjør `./Endpoint/check.command` på Mac for å bygge og teste grensesnittet mellom C og Rust uten å koble til systemet.

En fremtidig signert vert må levere bekreftede resultater fra en betrodd skanner gjennom `klar_verified_file`. Bruk metadata fra samme åpne fil før og etter kontrollen. Kun status 1 fra en bekreftet, navngitt trussel skal registreres, og status 0 fjerner et tidligere funn. Tidsavbrudd og ufullstendige kontroller skal aldri behandles som funn. Verten må håndtere fulle tabeller og svarfeil, og kalle `es_delete_client` ved avslutning.

Ved AUTH_EXEC sjekkes identiteten til programmet og eventuelt skriptet mot funn registrert de siste 15 minuttene. Ukjente filer, endrede filer og oppslag som ikke kan fullføres umiddelbart tillates. Dette er ingen fullstendig kontroll av nye programmer før kjøring. Kontrollen dekker ikke innlasting av vilkårlig kode i eksisterende prosesser.

Integrasjon med skanneren, en egen autorisert vert, rettighet fra Apple, distribusjonssignering og ende-til-ende-test på egnet maskin gjenstår. Ikke kjør Klar.app eller en brukerskrivbar Homebrew-installasjon som systemtjeneste.
