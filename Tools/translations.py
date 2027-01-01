#!/usr/bin/env python3
"""Traductions de l'appli : français (source), anglais, néerlandais, italien, allemand.

Après avoir ajouté ou modifié un texte, compléter les tables puis lancer
`python3 Tools/translations.py`, qui réécrit les catalogues .xcstrings.
"""
import json
import pathlib
import plistlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
LANGUAGES = ("en", "nl", "it", "de")

# français | anglais | néerlandais | italien | allemand
APP = """
Grands domaines européens|Major European ski areas|Grote Europese skigebieden|Grandi comprensori europei|Große europäische Skigebiete
Exploration|Exploration|Verkenning|Esplorazione|Erkundung
Aujourd’hui|Today|Vandaag|Oggi|Heute
Cette saison|This season|Dit seizoen|Questa stagione|Diese Saison
Carte|Map|Kaart|Mappa|Karte
Analyse des sorties…|Analyzing outings…|Tochten analyseren…|Analisi delle uscite…|Touren werden ausgewertet…
Aucune piste nommée|No named runs|Geen pistes met naam|Nessuna pista con nome|Keine benannten Pisten
Remontées|Lifts|Liften|Impianti|Lifte
Gris : à découvrir. Pointillés : passage partiel. Trait plein dès 80 % du tracé. Estimation GPS par nom, hors tronçons anonymes.|Gray means unexplored, dashed means partial and solid means at least 80% covered. GPS estimate grouped by name. Unnamed sections excluded.|Grijs is onontdekt, gestippeld is gedeeltelijk en vol is minstens 80% afgelegd. GPS-schatting per naam, zonder naamloze stukken.|Grigio per i percorsi da scoprire, tratteggio per quelli parziali, linea continua da 80% in su. Stima GPS per nome, esclusi i tratti senza nome.|Grau bedeutet unentdeckt, gestrichelt teilweise und durchgezogen mindestens 80 % befahren. GPS-Schätzung nach Namen, ohne namenlose Abschnitte.
Rejouer mes pistes|Play my runs|Speel mijn afdalingen|Gioca sulle mie piste|Meine Pisten spielen
Record|Best time|Beste tijd|Record|Bestzeit
Nouveau record|New best time|Nieuwe beste tijd|Nuovo record|Neue Bestzeit
Sans faute|Clean run|Foutloos|Senza errori|Fehlerfrei
Glissez pour tourner. Vers le bas pour freiner, vers le haut pour aller plus vite.|Drag to turn. Pull down to brake, push up to go faster.|Veeg om te sturen. Omlaag om te remmen, omhoog om sneller te gaan.|Scorri per girare. In basso per frenare, in alto per andare più veloce.|Zum Lenken wischen. Nach unten bremsen, nach oben schneller fahren.
Porte manquée : 3 s. Piquet enfourché : chute ! Jouez à l’arrêt.|Missed gate: 3 s. Straddle a pole and you crash! Play only when stationary.|Poort gemist: 3 s. Paaltje tussen je ski’s? Dan val je! Speel alleen als je stilstaat.|Porta saltata: 3 s. Se inforchi un palo, cadi! Gioca solo da fermo.|Tor verpasst: 3 s. Wer einfädelt, stürzt! Nur im Stand spielen.
Glissez pour tourner. Inclinez l’appareil vers l’avant pour accélérer, vers vous pour freiner.|Drag to turn. Tilt the device forward to speed up, toward you to brake.|Veeg om te sturen. Kantel het apparaat naar voren om te versnellen, naar je toe om te remmen.|Scorri per girare. Inclina il dispositivo in avanti per accelerare, verso di te per frenare.|Zum Lenken wischen. Gerät nach vorn neigen zum Beschleunigen, zu dir zum Bremsen.
Aucune porte, choisissez votre ligne. Jouez à l’arrêt.|No gates, pick your own line. Play only when stationary.|Geen poortjes, kies je eigen lijn. Speel alleen als je stilstaat.|Nessuna porta, scegli la tua linea. Gioca solo da fermo.|Keine Tore, wähle deine Linie. Nur im Stand spielen.
Incliner pour accélérer et freiner|Tilt to speed up and brake|Kantelen om te versnellen en te remmen|Inclina per accelerare e frenare|Neigen zum Beschleunigen und Bremsen
Enfourché !|Straddled!|Ingehaakt!|Inforcata!|Eingefädelt!
Chute !|Crash!|Gevallen!|Caduta!|Sturz!
Ski libre|Free ski|Vrij skiën|Sci libero|Freies Skifahren
Slalom|Slalom|Slalom|Slalom|Slalom
Géant|Giant slalom|Reuzenslalom|Gigante|Riesenslalom
Super-G|Super-G|Super-G|Super-G|Super-G
Course de descente|Downhill|Afdaling|Discesa libera|Abfahrtslauf
Partez !|Go!|Start!|Via!|Los!
Son|Sound|Geluid|Audio|Ton
Pente|Slope|Helling|Pendenza|Gefälle
Alpin|Alpine|Alpine|Alpino|Alpin
Télémark|Telemark|Telemark|Telemark|Telemark
Monoski|Monoski|Monoski|Monosci|Monoski
Surf|Snowboard|Snowboard|Snowboard|Snowboard
Objectif|Goal|Doel|Obiettivo|Ziel
Chrono|Time|Tijd|Tempo|Zeit
Sauts|Jumps|Sprongen|Salti|Sprünge
Impulsion|Pop|Afzet|Stacco|Absprung
Réception propre|Clean landing|Schone landing|Atterraggio pulito|Saubere Landung
Groupez-vous sur le tremplin, puis relâchez avant la lèvre. Jouez à l’arrêt.|Push up to tuck on the ramp, then let go before the lip. Play only when stationary.|Duik in elkaar op de schans en laat los vlak voor de rand. Speel alleen als je stilstaat.|Raccogliti sulla rampa, poi rilascia prima del bordo. Gioca solo da fermo.|Auf der Schanze in die Hocke, vor der Kante loslassen. Nur im Stand spielen.
Top 10|Top 10|Top 10|Top 10|Top 10
MEILLEURS SKIEURS|HIGH SCORES|TOPSCORES|MIGLIORI SCIATORI|BESTENLISTE
TABLEAU INDISPONIBLE|SCOREBOARD UNAVAILABLE|SCOREBORD NIET BESCHIKBAAR|CLASSIFICA NON DISPONIBILE|RANGLISTE NICHT VERFÜGBAR
Votre record reste enregistré sur cet appareil.|Your best result is still saved on this device.|Je record blijft op dit apparaat bewaard.|Il tuo record resta salvato su questo dispositivo.|Dein Rekord bleibt auf diesem Gerät gespeichert.
RANG %lld|RANK %lld|PLAATS %lld|POSIZIONE %lld|RANG %lld
VOTRE PSEUDO|YOUR NICKNAME|JE BIJNAAM|IL TUO NICKNAME|DEIN SPITZNAME
Musique|Music|Muziek|Musica|Musik
%lld pts|%lld pts|%lld ptn|%lld pti|%lld Pkt.
%lld PTS|%lld PTS|%lld PTN|%lld PTI|%lld PKT
PSEUDO|NICKNAME|BIJNAAM|NICKNAME|SPITZNAME
Choisissez un autre pseudo.|Choose a different nickname.|Kies een andere bijnaam.|Scegli un altro nickname.|Wähle einen anderen Spitznamen.
PUBLIER|SUBMIT|PUBLICEREN|PUBBLICA|VERÖFFENTLICHEN
Pseudo, score, discipline et piste seront publics sur kilomigo.com. Évitez votre vrai nom. Aucune position GPS n’est envoyée.|Your nickname, score, discipline and run will be public on kilomigo.com. Avoid using your real name. No GPS location is sent.|Je bijnaam, score, discipline en piste worden openbaar op kilomigo.com. Gebruik liever niet je echte naam. Er wordt geen gps-locatie verzonden.|Nickname, punteggio, disciplina e pista saranno pubblici su kilomigo.com. Evita il tuo vero nome. Nessuna posizione GPS viene inviata.|Spitzname, Ergebnis, Disziplin und Piste werden auf kilomigo.com veröffentlicht. Verwende lieber nicht deinen echten Namen. Es wird kein GPS-Standort gesendet.
Médaille d’or|Gold medal|Gouden medaille|Medaglia d’oro|Goldmedaille
Médaille d’argent|Silver medal|Zilveren medaille|Medaglia d’argento|Silbermedaille
Médaille de bronze|Bronze medal|Bronzen medaille|Medaglia di bronzo|Bronzemedaille
Portes|Gates|Poortjes|Porte|Tore
Glissez pour passer entre les fanions. Jouez uniquement en sécurité, loin de l’embarquement et du débarquement.|Drag to ski between the flags. Only play when safe, away from lift boarding and unloading.|Veeg om tussen de vlaggen te skiën. Speel alleen als het veilig is, niet bij het in- of uitstappen.|Scorri per passare tra le bandiere. Gioca solo in sicurezza, lontano da imbarco e sbarco.|Wische, um zwischen den Fahnen zu fahren. Spiele nur in sicherer Umgebung, nicht beim Ein- oder Aussteigen.
Rejouer|Play again|Opnieuw spelen|Rigioca|Erneut spielen
Reprendre|Resume|Hervatten|Riprendi|Fortsetzen
Jouer|Play|Spelen|Gioca|Spielen
Choisir une piste|Choose a run|Kies een piste|Scegli una pista|Piste wählen
Tronçon %lld|Section %lld|Traject %lld|Tratto %lld|Abschnitt %lld
Relief estimé|Estimated terrain|Geschat reliëf|Rilievo stimato|Geschätztes Gelände
Tracé GPS insuffisant|Not enough GPS data|Onvoldoende GPS-gegevens|Dati GPS insufficienti|Zu wenige GPS-Daten
Ma saison|My season|Mijn seizoen|La mia stagione|Meine Saison
%@ m de dénivelé|%@ m vertical|%@ m hoogteverschil|%@ m di dislivello|%@ Höhenmeter
%1$@ · %2$lld tronçons · %3$lld remontées|%1$@ · %2$lld sections · %3$lld lifts|%1$@ · %2$lld trajecten · %3$lld liften|%1$@ · %2$lld tratti · %3$lld impianti|%1$@ · %2$lld Abschnitte · %3$lld Lifte
%@ · Montre|%@ · Watch|%@ · Watch|%@ · Watch|%@ · Watch
%1$lld descentes · %2$@ m · %3$@ km/h max · %4$@|%1$lld runs · %2$@ m · %3$@ km/h max · %4$@|%1$lld afdalingen · %2$@ m · max %3$@ km/h · %4$@|%1$lld discese · %2$@ m · %3$@ km/h max · %4$@|%1$lld Abfahrten · %2$@ m · max. %3$@ km/h · %4$@
Accès limité : seules les photos autorisées dans Réglages apparaissent.|Limited access: only the photos allowed in Settings appear.|Beperkte toegang: alleen de in Instellingen toegestane foto's worden getoond.|Accesso limitato: compaiono solo le foto autorizzate in Impostazioni.|Eingeschränkter Zugriff: Es erscheinen nur die in den Einstellungen freigegebenen Fotos.
Adresse de la page|Page address|Adres van de pagina|Indirizzo della pagina|Adresse der Seite
Afficher mes photos de ce jour|Show my photos from this day|Mijn foto's van deze dag tonen|Mostra le mie foto di questo giorno|Meine Fotos dieses Tages zeigen
Ajouter|Add|Voeg toe|Aggiungi|Hinzufügen
Ajouter à Santé|Add to Health|Toevoegen aan Gezondheid|Aggiungi a Salute|Zu Health hinzufügen
Ajouter une webcam|Add a webcam|Webcam toevoegen|Aggiungi una webcam|Webcam hinzufügen
Altitude|Altitude|Hoogte|Altitudine|Höhe
Altitude %@ m|Altitude %@ m|Hoogte %@ m|Altitudine %@ m|Höhe %@ m
Altitude (m)|Altitude (m)|Hoogte (m)|Altitudine (m)|Höhe (m)
Altitude max|Max altitude|Max. hoogte|Altitudine max|Max. Höhe
Annuler|Cancel|Annuleer|Annulla|Abbrechen
Apple Santé|Apple Health|Apple Gezondheid|Apple Salute|Apple Health
Aucune sortie|No sessions|Geen sessies|Nessuna uscita|Keine Skitage
Aucune sortie pour l'instant.|No sessions yet.|Nog geen sessies.|Ancora nessuna uscita.|Noch keine Skitage.
Aucune webcam répertoriée pour cette station.|No webcam listed for this resort.|Geen webcam bekend voor dit skigebied.|Nessuna webcam registrata per questa località.|Für dieses Skigebiet ist keine Webcam erfasst.
Autorisez l'accès aux photos dans Réglages pour les voir ici.|Allow photo access in Settings to see them here.|Sta toegang tot foto's toe in Instellingen om ze hier te zien.|Consenti l'accesso alle foto in Impostazioni per vederle qui.|Erlaube den Fotozugriff in den Einstellungen, um sie hier zu sehen.
Autorisez la localisation dans Réglages pour enregistrer vos sorties.|Allow location access in Settings to record your sessions.|Sta locatietoegang toe in Instellingen om je sessies op te nemen.|Consenti la localizzazione in Impostazioni per registrare le uscite.|Erlaube den Standortzugriff in den Einstellungen, um deine Skitage aufzuzeichnen.
Autour de moi|Around me|Om mij heen|Intorno a me|In meiner Nähe
Bleue|Blue|Blauw|Blu|Blau
Brouillard|Fog|Mist|Nebbia|Nebel
Calories|Calories|Calorieën|Calorie|Kalorien
Chercher sur le web|Search the web|Zoek op het web|Cerca sul web|Im Web suchen
Choisissez Instagram, Facebook ou TikTok dans la feuille de partage. La carte montre où vous avez skié.|Pick Instagram, Facebook or TikTok in the share sheet. The map shows where you skied.|Kies Instagram, Facebook of TikTok in het deelmenu. De kaart laat zien waar je hebt geskied.|Scegli Instagram, Facebook o TikTok nel menu di condivisione. La mappa mostra dove hai sciato.|Wähle Instagram, Facebook oder TikTok im Teilen-Menü. Die Karte zeigt, wo du Ski gefahren bist.
Couvert|Overcast|Bewolkt|Coperto|Bedeckt
Création de la vidéo…|Creating the video…|Video wordt gemaakt…|Creazione del video…|Video wird erstellt…
Créer la vidéo|Create video|Maak video|Crea video|Video erstellen
Dernières nouvelles il y a %@|Last update %@ ago|Laatste update %@ geleden|Ultimo aggiornamento %@ fa|Letzte Meldung vor %@
Descente|Run|Afdaling|Discesa|Abfahrt
Descente %lld|Run %lld|Afdaling %lld|Discesa %lld|Abfahrt %lld
Descente %1$lld/%2$lld|Run %1$lld/%2$lld|Afdaling %1$lld/%2$lld|Discesa %1$lld/%2$lld|Abfahrt %1$lld/%2$lld
Descente précédente|Previous run|Vorige afdaling|Discesa precedente|Vorige Abfahrt
Descente suivante|Next run|Volgende afdaling|Discesa successiva|Nächste Abfahrt
Descentes|Runs|Afdalingen|Discese|Abfahrten
Définir comme station par défaut|Set as default resort|Instellen als standaardgebied|Imposta come località predefinita|Als Standard-Skigebiet festlegen
Démarrer|Start|Start|Avvia|Start
Dénivelé|Vertical|Hoogteverschil|Dislivello|Höhenmeter
Dénivelé skié|Vertical skied|Geskied hoogteverschil|Dislivello sciato|Gefahrene Höhenmeter
Distance à ski|Ski distance|Skiafstand|Distanza sciata|Skistrecke
Distance totale|Total distance|Totale afstand|Distanza totale|Gesamtstrecke
Données du %@ © contributeurs OpenStreetMap (ODbL), via OpenSkiData / OpenSkiMap.org.|Data of %@ © OpenStreetMap contributors (ODbL), via OpenSkiData / OpenSkiMap.org.|Gegevens van %@ © OpenStreetMap-bijdragers (ODbL), via OpenSkiData / OpenSkiMap.org.|Dati del %@ © collaboratori di OpenStreetMap (ODbL), tramite OpenSkiData / OpenSkiMap.org.|Daten vom %@ © OpenStreetMap-Mitwirkende (ODbL), über OpenSkiData / OpenSkiMap.org.
Durée|Duration|Duur|Durata|Dauer
En direct de la montre|Live from the watch|Live van de watch|In diretta dall'orologio|Live von der Watch
Enregistre les sorties de l'iPhone comme entraînements et lit votre poids.|Saves iPhone sessions as workouts and reads your weight.|Bewaart iPhone-sessies als work-outs en leest je gewicht.|Salva le uscite dell'iPhone come allenamenti e legge il tuo peso.|Speichert iPhone-Skitage als Trainings und liest dein Gewicht.
Enregistrement|Recording|Opname|Registrazione|Aufzeichnung
Enregistrée dans Santé|Saved to Health|Bewaard in Gezondheid|Salvata in Salute|In Health gespeichert
Lumière du soir|Evening light|Avondlicht|Luce serale|Abendlicht
Éclaircies|Sunny spells|Opklaringen|Schiarite|Aufheiterungen
Fermer|Close|Sluit|Chiudi|Schließen
Grand soleil|Sunny|Zonnig|Soleggiato|Sonnig
Heure|Time|Tijd|Ora|Uhrzeit
Hors classement|Ungraded|Niet geclassificeerd|Non classificata|Ohne Einstufung
Journal|Log|Logboek|Diario|Tagebuch
La vidéo n'a pas pu être créée. Vérifiez le réseau (fond de carte) et réessayez.|The video couldn't be created. Check your connection (map background) and try again.|De video kon niet worden gemaakt. Controleer je verbinding (kaartachtergrond) en probeer opnieuw.|Impossibile creare il video. Controlla la connessione (sfondo della mappa) e riprova.|Das Video konnte nicht erstellt werden. Prüfe die Verbindung (Kartenhintergrund) und versuche es erneut.
Lecture|Play|Speel af|Riproduci|Wiedergabe
Liens © contributeurs OpenStreetMap (ODbL). Réseau requis ; certains peuvent ne plus fonctionner.|Links © OpenStreetMap contributors (ODbL). Connection required; some may no longer work.|Links © OpenStreetMap-bijdragers (ODbL). Verbinding vereist; sommige werken mogelijk niet meer.|Link © collaboratori di OpenStreetMap (ODbL). Serve la rete; alcuni potrebbero non funzionare più.|Links © OpenStreetMap-Mitwirkende (ODbL). Netz erforderlich; manche funktionieren eventuell nicht mehr.
Mes webcams|My webcams|Mijn webcams|Le mie webcam|Meine Webcams
Météo|Weather|Weer|Meteo|Wetter
Météo de la sortie|Weather during the session|Weer tijdens de sessie|Meteo dell'uscita|Wetter am Skitag
Météo ici|Weather here|Weer hier|Meteo qui|Wetter hier
Météo indisponible pour l'instant (réseau requis).|Weather unavailable for now (connection required).|Weer nu niet beschikbaar (verbinding vereist).|Meteo non disponibile al momento (serve la rete).|Wetter derzeit nicht verfügbar (Netz erforderlich).
Neige|Snow|Sneeuw|Neve|Schnee
Neige fraîche 24 h : %1$lld cm · au sol : %2$lld cm (estimation)|Fresh snow 24 h: %1$lld cm · on the ground: %2$lld cm (estimate)|Verse sneeuw 24 u: %1$lld cm · sneeuwdek: %2$lld cm (schatting)|Neve fresca 24 h: %1$lld cm · al suolo: %2$lld cm (stima)|Neuschnee 24 h: %1$lld cm · Schneehöhe: %2$lld cm (Schätzung)
Noire|Black|Zwart|Nera|Schwarz
Nom|Name|Naam|Nome|Name
Orage|Thunderstorm|Onweer|Temporale|Gewitter
Par défaut|Default|Standaard|Predefinita|Standard
Partager|Share|Deel|Condividi|Teilen
Partager une vidéo|Share a video|Video delen|Condividi un video|Video teilen
Pause|Pause|Pauze|Pausa|Pause
Photos de la journée|Photos of the day|Foto's van de dag|Foto della giornata|Fotos des Tages
Piste sans nom|Unnamed run|Naamloze piste|Pista senza nome|Piste ohne Namen
Pistes|Pistes|Pistes|Piste|Pisten
Pluie|Rain|Regen|Pioggia|Regen
Poids : %lld kg|Weight: %lld kg|Gewicht: %lld kg|Peso: %lld kg|Gewicht: %lld kg
Prêt|Ready|Klaar|Pronto|Bereit
Recherche GPS…|Searching for GPS…|GPS zoeken…|Ricerca GPS…|GPS wird gesucht…
Remontée|Lift|Lift|Risalita|Lift
Ressenti %lld°|Feels like %lld°|Voelt als %lld°|Percepita %lld°|Gefühlt %lld°
Retirer|Remove|Verwijder|Rimuovi|Entfernen
Revivre ma journée|Relive my day|Mijn dag herbeleven|Rivivi la giornata|Meinen Tag nacherleben
Répertoriées|Listed|Bekende webcams|In elenco|Erfasst
Rouge|Red|Rood|Rossa|Rot
Rythme des descentes|Run playback speed|Snelheid van de afdalingen|Velocità delle discese|Tempo der Abfahrten
Saison|Season|Seizoen|Stagione|Saison
Sert à estimer les calories sur iPhone. La montre utilise ses propres mesures.|Used to estimate calories on iPhone. The watch uses its own measurements.|Om calorieën op de iPhone te schatten. De watch gebruikt eigen metingen.|Serve a stimare le calorie su iPhone. L'orologio usa le proprie misurazioni.|Zur Kalorienschätzung auf dem iPhone. Die Watch nutzt eigene Messwerte.
Site officiel de la station|Official resort website|Officiële website van het skigebied|Sito ufficiale della località|Offizielle Website des Skigebiets
Ski|Ski|Ski|Sci|Ski
Sorties|Sessions|Sessies|Uscite|Skitage
Station, région ou pays|Resort, region or country|Skigebied, regio of land|Località, regione o paese|Skigebiet, Region oder Land
Station par défaut|Default resort|Standaardgebied|Località predefinita|Standard-Skigebiet
Stations|Resorts|Skigebieden|Località|Skigebiete
Suivre le skieur|Follow the skier|Volg de skiër|Segui lo sciatore|Skifahrer folgen
Supprimer|Delete|Verwijder|Elimina|Löschen
Supprimer cette sortie ?|Delete this session?|Deze sessie verwijderen?|Eliminare questa uscita?|Diesen Skitag löschen?
Temps de glisse|Gliding time|Glijtijd|Tempo di sciata|Fahrzeit
Terminer|Finish|Stop|Termina|Beenden
Terminer et enregistrer|Finish and save|Stop en bewaar|Termina e salva|Beenden und speichern
Terminer la sortie ?|Finish the session?|Sessie beëindigen?|Terminare l'uscita?|Skitag beenden?
Terminer sur la montre|Finish on the watch|Stop op de watch|Termina sull'orologio|Auf der Watch beenden
Vent %1$lld km/h, rafales %2$lld km/h|Wind %1$lld km/h, gusts %2$lld km/h|Wind %1$lld km/u, stoten %2$lld km/u|Vento %1$lld km/h, raffiche %2$lld km/h|Wind %1$lld km/h, Böen %2$lld km/h
Verte|Green|Groen|Verde|Grün
Vidéo à partager|Video to share|Video om te delen|Video da condividere|Video zum Teilen
Vitesse|Speed|Snelheid|Velocità|Tempo
Vitesse (km/h)|Speed (km/h)|Snelheid (km/u)|Velocità (km/h)|Geschwindigkeit (km/h)
Vitesse max|Max speed|Max. snelheid|Velocità max|Höchsttempo
Vitesse moyenne|Average speed|Gemiddelde snelheid|Velocità media|Durchschnittstempo
Vitesse record|Top speed ever|Snelheidsrecord|Record di velocità|Temporekord
Annoter (texte, dessin)|Annotate (text, drawing)|Annoteren (tekst, tekening)|Annota (testo, disegno)|Beschriften (Text, Zeichnung)
Annotations|Annotations|Aantekeningen|Annotazioni|Anmerkungen
Descente la plus rapide|Fastest run|Snelste afdaling|Discesa più veloce|Schnellste Abfahrt
Descentes : %lld|Runs: %lld|Afdalingen: %lld|Discese: %lld|Abfahrten: %lld
Dessiner|Draw|Tekenen|Disegna|Zeichnen
Effacer le trait|Undo stroke|Lijn wissen|Cancella il tratto|Strich rückgängig
Fond|Background|Achtergrond|Sfondo|Hintergrund
Ma journée de ski|My ski day|Mijn skidag|La mia giornata sugli sci|Mein Skitag
Modifier|Edit|Wijzig|Modifica|Bearbeiten
OK|OK|OK|OK|OK
Photos et vidéos (%lld)|Photos and videos (%lld)|Foto's en video's (%lld)|Foto e video (%lld)|Fotos und Videos (%lld)
Résumé de la journée|Day recap|Dagoverzicht|Riassunto della giornata|Tagesrückblick
Sans photo ni vidéo, le résumé montre la carte et vos chiffres.|Without photos or videos, the recap shows the map and your stats.|Zonder foto's of video's toont het overzicht de kaart en je cijfers.|Senza foto né video, il riassunto mostra la mappa e i tuoi dati.|Ohne Fotos oder Videos zeigt der Rückblick die Karte und deine Werte.
Taille|Size|Grootte|Dimensione|Größe
Texte|Text|Tekst|Testo|Text
Type de vidéo|Video type|Soort video|Tipo di video|Videotyp
Vidéo enrichie|Enhanced video|Verrijkte video|Video arricchito|Video mit Daten
Votre texte|Your text|Je tekst|Il tuo testo|Dein Text
Aucune photo ni vidéo prise pendant vos heures de ski.|No photos or videos taken during your ski hours.|Geen foto's of video's gemaakt tijdens je skiuren.|Nessuna foto o video nelle ore di sci.|Keine Fotos oder Videos während deiner Skizeit.
Aucune vidéo prise pendant vos heures de ski.|No video taken during your ski hours.|Geen video gemaakt tijdens je skiuren.|Nessun video nelle ore di sci.|Kein Video während deiner Skizeit.
Tout|All|Alles|Tutto|Alle
Retirer l'heure|Remove hour|Uur verwijderen|Togli l'ora|Stunde abwählen
Toute l'heure|Whole hour|Hele uur|Tutta l'ora|Ganze Stunde
Ajouter depuis la galerie|Add from library|Uit bibliotheek toevoegen|Aggiungi dalla libreria|Aus der Mediathek hinzufügen
Depuis la galerie|From your library|Uit je bibliotheek|Dalla libreria|Aus der Mediathek
Autorisez l'accès à toutes les photos dans Réglages pour les ajouter.|Allow access to all photos in Settings to add them.|Sta toegang tot alle foto's toe in Instellingen om ze toe te voegen.|Consenti l'accesso a tutte le foto in Impostazioni per aggiungerle.|Erlaube in den Einstellungen den Zugriff auf alle Fotos, um sie hinzuzufügen.
En pause|Paused|Gepauzeerd|In pausa|Pausiert
Enregistrement en cours|Recording|Opname loopt|Registrazione in corso|Aufzeichnung läuft
Votre Apple Watch enregistre la sortie.|Your Apple Watch is recording this session.|Je Apple Watch neemt de sessie op.|Il tuo Apple Watch sta registrando l'uscita.|Deine Apple Watch zeichnet den Skitag auf.
Sortie terminée|Session ended|Sessie beëindigd|Uscita terminata|Skitag beendet
Arrêt automatique : la sortie est enregistrée.|Stopped automatically: your session is saved.|Automatisch gestopt: je sessie is opgeslagen.|Arresto automatico: l'uscita è salvata.|Automatisch gestoppt: Dein Skitag ist gespeichert.
L'enregistrement reprendra dès que vous repartez.|Recording resumes as soon as you move again.|De opname gaat verder zodra je weer vertrekt.|La registrazione riprende appena riparti.|Die Aufzeichnung läuft weiter, sobald du wieder losfährst.
Pause automatique|Auto-pause|Automatisch pauzeren|Pausa automatica|Automatische Pause
Arrêt après un long arrêt|Stop after a long break|Stoppen na lange pauze|Arresto dopo una lunga sosta|Stopp nach langer Pause
Arrêt en fin de journée|Stop at end of day|Stoppen aan het einde van de dag|Arresto a fine giornata|Stopp am Tagesende
Fin de journée à partir de|End of day from|Einde van de dag vanaf|Fine giornata dalle|Tagesende ab
Arrêts|Stops|Stops|Soste|Pausen und Stopp
Jamais|Never|Nooit|Mai|Nie
Temps sans bouger avant que l'enregistrement se mette en pause ou se termine. Aussi appliqué à la montre.|Time without moving before recording pauses or ends. Also applies to the watch.|Tijd zonder beweging voordat de opname pauzeert of stopt. Geldt ook voor de watch.|Tempo senza muoversi prima che la registrazione vada in pausa o termini. Vale anche per l'orologio.|Zeit ohne Bewegung, bevor die Aufzeichnung pausiert oder endet. Gilt auch für die Uhr.
Relief en 3D|3D terrain|3D-reliëf|Rilievo 3D|3D-Gelände
Carte enneigée|Snowy map|Besneeuwde kaart|Mappa innevata|Verschneite Karte
Sauter les pauses|Skip breaks|Pauzes overslaan|Salta le soste|Pausen überspringen
"""

WATCH = """
Altitude|Altitude|Hoogte|Altitudine|Höhe
Calories|Calories|Calorieën|Calorie|Kalorien
Dernière : %1$lld descentes, %2$@ m|Last: %1$lld runs, %2$@ m|Laatste: %1$lld afdalingen, %2$@ m|Ultima: %1$lld discese, %2$@ m|Zuletzt: %1$lld Abfahrten, %2$@ m
Démarrer|Start|Start|Avvia|Start
Distance à ski|Ski distance|Skiafstand|Distanza sciata|Skistrecke
Durée|Duration|Duur|Durata|Dauer
Pouls|Heart rate|Hartslag|Battito|Puls
Terminer|Finish|Stop|Termina|Beenden
Terminer la sortie ?|Finish the session?|Sessie beëindigen?|Terminare l'uscita?|Skitag beenden?
Terminer sur l'iPhone|Finish on iPhone|Stop op iPhone|Termina su iPhone|Auf dem iPhone beenden
Vitesse max|Max speed|Max. snelheid|Velocità max|Höchsttempo
Vitesse moy.|Avg speed|Gem. snelheid|Velocità media|Ø Tempo
En pause|Paused|Gepauzeerd|In pausa|Pausiert
"""

# Textes des demandes d'autorisation, par clé d'Info.plist.
IOS_PERMISSIONS = {
    "NSHealthShareUsageDescription": (
        "Skiomigo reads your weight to estimate your calories.",
        "Skiomigo leest je gewicht om je calorieën te schatten.",
        "Skiomigo legge il tuo peso per stimare le calorie.",
        "Skiomigo liest dein Gewicht, um deine Kalorien zu schätzen."),
    "NSHealthUpdateUsageDescription": (
        "Skiomigo saves your ski sessions as workouts in Health.",
        "Skiomigo bewaart je skisessies als work-outs in Gezondheid.",
        "Skiomigo salva le tue uscite sugli sci come allenamenti in Salute.",
        "Skiomigo speichert deine Skitage als Trainings in Health."),
    "NSLocationWhenInUseUsageDescription": (
        "GPS locates trails and records runs even with the screen locked. Optional weather uses a rounded location.",
        "Gps toont pistes en registreert afdalingen met vergrendeld scherm. Optioneel weer gebruikt een afgeronde locatie.",
        "Il GPS individua le piste e registra le discese anche a schermo bloccato. Il meteo facoltativo usa una posizione arrotondata.",
        "GPS zeigt Pisten und zeichnet Abfahrten auch bei gesperrtem Bildschirm auf. Das optionale Wetter nutzt einen gerundeten Standort."),
    "NSMotionUsageDescription": (
        "The barometer is used to measure vertical drop precisely.",
        "De barometer wordt gebruikt om het hoogteverschil nauwkeurig te meten.",
        "Il barometro serve a misurare con precisione il dislivello.",
        "Das Barometer dient zur genauen Messung der Höhenmeter."),
    "NSPhotoLibraryAddUsageDescription": (
        "Skiomigo saves videos of your runs to Photos when you ask.",
        "Skiomigo bewaart video's van je afdalingen in Foto's wanneer je dat vraagt.",
        "Skiomigo salva in Foto i video delle tue discese quando lo chiedi.",
        "Skiomigo speichert Videos deiner Abfahrten in Fotos, wenn du es möchtest."),
    "NSPhotoLibraryUsageDescription": (
        "Skiomigo matches media to ski days and creates videos. Photos may download originals from iCloud.",
        "Skiomigo koppelt media aan skidagen en maakt video's. Foto’s kan originelen uit iCloud downloaden.",
        "Skiomigo associa i contenuti alle uscite e crea video. Foto può scaricare gli originali da iCloud.",
        "Skiomigo ordnet Medien deinen Skitagen zu und erstellt Videos. Fotos kann Originale aus iCloud laden."),
}
WATCH_PERMISSIONS = {
    "NSHealthShareUsageDescription": (
        "Skiomigo reads your heart rate and calories while you ski.",
        "Skiomigo leest je hartslag en calorieën tijdens het skiën.",
        "Skiomigo legge frequenza cardiaca e calorie mentre scii.",
        "Skiomigo liest beim Skifahren deine Herzfrequenz und Kalorien."),
    "NSHealthUpdateUsageDescription": IOS_PERMISSIONS["NSHealthUpdateUsageDescription"],
    "NSLocationWhenInUseUsageDescription": (
        "Skiomigo uses GPS to record your runs. Data stays on your devices.",
        "Skiomigo gebruikt gps om je afdalingen op te nemen. De gegevens blijven op je apparaten.",
        "Skiomigo usa il GPS per registrare le discese. I dati restano sui tuoi dispositivi.",
        "Skiomigo nutzt GPS, um deine Abfahrten aufzuzeichnen. Die Daten bleiben auf deinen Geräten."),
    "NSMotionUsageDescription": IOS_PERMISSIONS["NSMotionUsageDescription"],
}


def unit(value):
    return {"stringUnit": {"state": "translated", "value": value}}


def write(path, strings):
    catalog = {"sourceLanguage": "fr", "strings": strings, "version": "1.0"}
    (ROOT / path).write_text(json.dumps(catalog, ensure_ascii=False, indent=2, sort_keys=True) + "\n")


def table(text):
    strings = {}
    for line in text.strip().splitlines():
        if not line: continue
        source, *translations = line.split("|")
        assert len(translations) == len(LANGUAGES), line
        # La clé du catalogue n'a pas les positions (%1$lld s'écrit %lld).
        strings[re.sub(r"%\d\$", "%", source)] = {"localizations": {l: unit(t) for l, t in zip(LANGUAGES, translations)}}
    return strings


def permissions(plist, translations):
    source = plistlib.loads((ROOT / plist).read_bytes())
    assert set(translations) == {k for k in source if k.endswith("UsageDescription")}, plist
    return {key: {"localizations": {"fr": unit(source[key]), **{l: unit(t) for l, t in zip(LANGUAGES, values)}}}
            for key, values in translations.items()}


EXTRA = """
Lecture impossible|Unable to read session|Sessie niet leesbaar|Lettura non riuscita|Lesen fehlgeschlagen
Aucune trace GPS enregistrée|No GPS track recorded|Geen gps-track opgenomen|Nessuna traccia GPS registrata|Keine GPS-Spur aufgezeichnet
Arrêt non confirmé|Stop not confirmed|Stop niet bevestigd|Arresto non confermato|Stopp nicht bestätigt
Réessayer|Retry|Opnieuw proberen|Riprova|Erneut versuchen
Connexion perdue|Connection lost|Verbinding verbroken|Connessione persa|Verbindung verloren
GPS refusé|GPS access denied|Gps geweigerd|GPS negato|GPS verweigert
Envoi en attente|Transfer pending|Overdracht in afwachting|Invio in attesa|Übertragung ausstehend
"""
APP += """
Achat non vérifié|Purchase not verified|Aankoop niet geverifieerd|Acquisto non verificato|Kauf nicht verifiziert
Merci pour le café !|Thanks for the coffee!|Bedankt voor de koffie!|Grazie per il caffè!|Danke für den Kaffee!
En attente de validation|Pending approval|Wacht op goedkeuring|In attesa di approvazione|Warten auf Freigabe
Donner mon avis|Send feedback|Feedback geven|Invia commenti|Feedback senden
Confidentialité|Privacy|Privacy|Privacy|Datenschutz
M’offrir un café|Buy me a coffee|Trakteer me op koffie|Offrimi un caffè|Spendier mir einen Kaffee
Pourboire unique et facultatif. Toutes les fonctions sont déjà incluses.|Optional one-time tip. All features are already included.|Eenmalige, vrijwillige fooi. Alle functies zijn al inbegrepen.|Mancia facoltativa una tantum. Tutte le funzioni sono già incluse.|Freiwilliges, einmaliges Trinkgeld. Alle Funktionen sind bereits enthalten.
Skiomigo est gratuite, sans abonnement et sans pub. Et ça le restera.|Skiomigo is free, with no subscriptions or ads. It always will be.|Skiomigo is gratis, zonder abonnement of reclame. Dat blijft zo.|Skiomigo è gratuita, senza abbonamenti né pubblicità. E lo resterà.|Skiomigo ist kostenlos, ohne Abo und ohne Werbung. Das bleibt so.
Webcams|Webcams|Webcams|Webcam|Webcams
Webcams · %@|Webcams · %@|Webcams · %@|Webcam · %@|Webcams · %@
max %@|max %@|max. %@|max %@|max. %@
Aucun compte, aucune publicité, aucun suivi publicitaire. Les sorties GPS et les statistiques sont enregistrées sur l’appareil et transférées de la montre à l’iPhone jumelé.|No account, ads or ad tracking. GPS tracks and statistics are saved on your device and sent from the watch to your paired iPhone.|Geen account, advertenties of reclametracking. Gps-routes en statistieken worden op je apparaat bewaard en van je Watch naar je gekoppelde iPhone gestuurd.|Nessun account, pubblicità o tracciamento pubblicitario. Tracce GPS e statistiche sono salvate sul dispositivo e inviate dall’orologio all’iPhone abbinato.|Kein Konto, keine Werbung und kein Werbetracking. GPS-Routen und Statistiken werden lokal gespeichert und von der Watch an das gekoppelte iPhone übertragen.
Supprimez une sortie dans le Journal. La copie de la montre reste jusqu’à la suppression de ses données. Gérez les autorisations dans Réglages et les entraînements dans Santé.|Delete a session in the log. The watch copy remains until you delete its app data. Manage permissions in Settings and workouts in Health.|Verwijder een sessie in het logboek. De kopie op de Watch blijft staan tot je de appgegevens verwijdert. Beheer rechten in Instellingen en trainingen in Gezondheid.|Elimina un’uscita dal diario. La copia sull’orologio resta finché non ne elimini i dati. Gestisci i permessi in Impostazioni e gli allenamenti in Salute.|Lösche eine Aufzeichnung im Tagebuch. Die Kopie auf der Watch bleibt erhalten, bis du die App-Daten dort löschst. Verwalte Berechtigungen in den Einstellungen und Trainings in Health.
Avec votre autorisation, l’iPhone lit et mémorise le poids pour estimer les calories. La montre lit le pouls et les calories. Santé peut recevoir les entraînements et le parcours de l’iPhone.|With permission, your iPhone reads and stores your weight to estimate calories. The watch reads heart rate and calories. Health can receive workouts and the iPhone route.|Met toestemming leest en bewaart je iPhone je gewicht om calorieën te schatten. De Watch leest hartslag en calorieën. Gezondheid kan trainingen en de iPhone-route ontvangen.|Con il tuo consenso, iPhone legge e salva il peso per stimare le calorie. L’orologio legge frequenza cardiaca e calorie. Salute può ricevere allenamenti e percorso di iPhone.|Mit deiner Erlaubnis liest und speichert das iPhone dein Gewicht zur Kalorienschätzung. Die Watch liest Puls und Kalorien. Health kann Trainings und die iPhone-Route empfangen.
La météo utilise les dates, une altitude arrondie et une position à deux décimales. Open-Meteo peut conserver des journaux techniques avec adresse IP et coordonnées pendant 90 jours. Désactivez la météo dans les réglages de Skiomigo.|Weather uses dates, rounded elevation and location to two decimal places. Open-Meteo may keep technical logs with IP addresses and coordinates for 90 days. Disable weather in Skiomigo settings.|Voor het weer worden datums, afgeronde hoogte en locatie met twee decimalen gebruikt. Open-Meteo kan technische logs met IP-adressen en coördinaten 90 dagen bewaren. Zet het weer uit in de instellingen van Skiomigo.|Il meteo usa date, altitudine arrotondata e coordinate a due decimali. Open-Meteo può conservare log tecnici con indirizzi IP e coordinate per 90 giorni. Disattiva il meteo nelle impostazioni di Skiomigo.|Für das Wetter werden Datum, gerundete Höhe und Koordinaten mit zwei Dezimalstellen verwendet. Open-Meteo kann Protokolle mit IP-Adressen und Koordinaten 90 Tage speichern. Du kannst das Wetter in den Skiomigo-Einstellungen ausschalten.
Plans, les webcams et Photos iCloud peuvent utiliser le réseau. Les médias sont associés par heure. Vérifiez le tracé, les photos et le son avant de partager un export.|Maps, webcams and iCloud Photos may use the network. Media matches are based on time. Check your route, photos and audio before sharing.|Kaarten, webcams en iCloud-foto’s kunnen het netwerk gebruiken. Media worden op tijd gekoppeld. Controleer je route, foto’s en geluid voor het delen.|Mappe, webcam e Foto di iCloud possono usare la rete. I media sono associati in base all’ora. Controlla percorso, foto e audio prima di condividere.|Karten, Webcams und iCloud-Fotos können das Netzwerk nutzen. Medien werden nach Uhrzeit zugeordnet. Prüfe Route, Fotos und Ton vor dem Teilen.
Apple traite les pourboires. Si vous envoyez un avis, votre adresse et votre message servent à vous répondre. Vous pouvez demander leur suppression par courriel.|Apple processes tips. If you send feedback, your address and message are used to reply. You can ask for deletion by email.|Apple verwerkt fooien. Als je feedback stuurt, gebruiken we je adres en bericht om te antwoorden. Je kunt per e-mail om verwijdering vragen.|Apple gestisce le mance. Se invii un commento, il tuo indirizzo e il messaggio servono per risponderti. Puoi chiederne la cancellazione via email.|Apple verarbeitet Trinkgelder. Bei Feedback verwenden wir deine Adresse und Nachricht zur Beantwortung. Du kannst per E-Mail um Löschung bitten.
Prêt à skier ?|Ready to ski?|Klaar om te skiën?|Pronto a sciare?|Bereit zum Skifahren?
Photo de couverture|Cover photo|Omslagfoto|Foto di copertina|Titelbild
GPS prêt|GPS ready|Gps klaar|GPS pronto|GPS bereit
Dénivelé positif|Ascent|Stijging|Dislivello positivo|Aufstieg
Réglages|Settings|Instellingen|Impostazioni|Einstellungen
Santé indisponible|Health unavailable|Gezondheid niet beschikbaar|Salute non disponibile|Health nicht verfügbar
Toutes les saisons|All seasons|Alle seizoenen|Tutte le stagioni|Alle Saisons
Statistiques|Statistics|Statistieken|Statistiche|Statistiken
%lld descentes|%lld runs|%lld afdalingen|%lld discese|%lld Abfahrten
Open-Meteo reçoit une position arrondie à 1 km. Plans, les webcams et Photos iCloud peuvent utiliser le réseau.|Open-Meteo receives your location rounded to 1 km. Maps, webcams and iCloud Photos may use the network.|Open-Meteo ontvangt je locatie afgerond op 1 km. Kaarten, webcams en iCloud-foto’s kunnen het netwerk gebruiken.|Open-Meteo riceve la posizione arrotondata a 1 km. Mappe, webcam e Foto di iCloud possono usare la rete.|Open-Meteo erhält den auf 1 km gerundeten Standort. Karten, Webcams und iCloud-Fotos können das Netzwerk nutzen.
"""
APP += """
Communauté|Community|Community|Comunità|Community
Le ski appartient à tout le monde.|Skiing is for everyone.|Skiën is voor iedereen.|Lo sci è per tutti.|Skifahren ist für alle da.
Proposer une idée ou voter|Share an idea or vote|Deel een idee of stem|Proponi un’idea o vota|Idee vorschlagen oder abstimmen
Signaler un bug|Report a bug|Een fout melden|Segnala un bug|Fehler melden
Corriger une piste ou une webcam|Correct a trail or webcam|Een piste of webcam corrigeren|Correggi una pista o una webcam|Piste oder Webcam korrigieren
Améliorer une traduction|Improve a translation|Een vertaling verbeteren|Migliora una traduzione|Übersetzung verbessern
Consulter la feuille de route|View the roadmap|Bekijk de plannen|Scopri i prossimi sviluppi|Roadmap ansehen
Contribuer au code|Contribute code|Bijdragen aan de code|Contribuisci al codice|Am Code mitarbeiten
Voir les contributeurs|See contributors|Bekijk de bijdragers|Vedi chi contribuisce|Mitwirkende anzeigen
Participer sur GitHub|Get involved on GitHub|Meedoen op GitHub|Partecipa su GitHub|Auf GitHub mitmachen
Les échanges sont publics. Ne partagez ni données personnelles, ni traces GPS, ni données de santé.|Posts are public. Keep personal information, GPS tracks and health data private.|Berichten zijn openbaar. Deel geen persoonsgegevens, gps-tracks of gezondheidsgegevens.|I messaggi sono pubblici. Non condividere dati personali, tracce GPS o dati sanitari.|Beiträge sind öffentlich. Teile keine persönlichen Daten, GPS-Tracks oder Gesundheitsdaten.
Rejoindre la bêta TestFlight|Join the TestFlight beta|Doe mee aan de TestFlight-bèta|Partecipa alla beta su TestFlight|An der TestFlight-Beta teilnehmen
"""

APP += """
Découvrir Skiomigo|Explore Skiomigo|Ontdek Skiomigo|Scopri Skiomigo|Skiomigo entdecken
Démarrez sur un seul appareil, iPhone ou Apple Watch. Attendez le signal GPS.|Start on one device, either iPhone or Apple Watch. Wait for GPS.|Start op één apparaat, iPhone of Apple Watch. Wacht op gps.|Avvia su un solo dispositivo, iPhone o Apple Watch. Attendi il GPS.|Starte auf einem Gerät, iPhone oder Apple Watch. Warte auf GPS.
Retrouvez vos descentes et votre vidéo dans le Journal.|Find your runs and video in the Log.|Bekijk je afdalingen en video in het logboek.|Trova le discese e il video nel diario.|Deine Abfahrten und dein Video findest du im Tagebuch.
Créer une carte souvenir|Create a keepsake card|Maak een herinneringskaart|Crea una cartolina|Erinnerungskarte erstellen
Partager la carte souvenir|Share your card|Deel je kaart|Condividi la cartolina|Erinnerungskarte teilen
30 à 60 secondes · Jusqu’à 16 moments répartis sur la journée|30–60 seconds · Up to 16 moments from across your day|30–60 seconden · Tot 16 momenten verspreid over je dag|30–60 secondi · Fino a 16 momenti della giornata|30–60 Sekunden · Bis zu 16 Momente aus deinem Tag
"""

APP += """
Montage|Editing|Montage|Montaggio|Schnitt
Automatique|Automatic|Automatisch|Automatico|Automatisch
Je choisis|Choose my own|Zelf kiezen|Scelgo io|Selbst wählen
Photo de couverture|Cover photo|Omslagfoto|Foto di copertina|Titelbild
Touchez une photo pour ouvrir la vidéo avec elle.|Tap a photo to open your video with it.|Tik op een foto om je video ermee te beginnen.|Tocca una foto per aprire il video con quella foto.|Tippe auf ein Foto, um das Video damit zu beginnen.
Gardez 16 éléments maximum pour le montage court.|Select up to 16 items for your short video.|Kies maximaal 16 items voor de korte video.|Scegli al massimo 16 elementi per il video breve.|Wähle bis zu 16 Elemente für dein Kurzvideo aus.
Effacer la sélection|Clear selection|Selectie wissen|Annulla selezione|Auswahl aufheben
Priorité aux selfies et aux favoris. Les prises trop proches sont regroupées.|Selfies and favorites come first. Similar moments are grouped together.|Selfies en favorieten krijgen voorrang. Opnamen die dicht bij elkaar liggen worden gegroepeerd.|Priorità a selfie e preferiti. Gli scatti ravvicinati vengono raggruppati.|Selfies und Favoriten haben Vorrang. Nahe beieinanderliegende Aufnahmen werden gruppiert.
Enregistrement automatique dans Photos. Retrouvez la dernière vidéo dans le Journal.|Automatically saved to Photos. Find your latest video in the journal.|Automatisch opgeslagen in Foto’s. Je laatste video staat in het dagboek.|Salvataggio automatico in Foto. Trovi l’ultimo video nel diario.|Automatische Sicherung in Fotos. Dein letztes Video findest du im Tagebuch.
Dernière vidéo|Latest video|Laatste video|Ultimo video|Letztes Video
Enregistrement dans Photos…|Saving to Photos…|Opslaan in Foto’s…|Salvataggio in Foto…|In Fotos sichern…
Vidéo enregistrée dans Photos|Video saved to Photos|Video opgeslagen in Foto’s|Video salvato in Foto|Video in Fotos gesichert
Vidéo conservée dans le Journal uniquement. Vérifiez l’accès à Photos et l’espace disponible.|Video saved only in the journal. Check Photos access and free space.|Video alleen in het dagboek bewaard. Controleer toegang tot Foto’s en vrije ruimte.|Video salvato solo nel diario. Controlla l’accesso a Foto e lo spazio disponibile.|Video nur im Tagebuch gesichert. Prüfe den Zugriff auf Fotos und den freien Speicherplatz.
Enregistrer dans Photos|Save to Photos|Opslaan in Foto’s|Salva in Foto|In Fotos sichern
Supprimer la vidéo non enregistrée ?|Delete the unsaved video?|Niet-opgeslagen video verwijderen?|Eliminare il video non salvato?|Ungesichertes Video löschen?
Retirer du Journal|Remove from journal|Uit dagboek verwijderen|Rimuovi dal diario|Aus Tagebuch entfernen
La dernière vidéo reste dans le Journal jusqu’à son retrait ou son remplacement. La copie ajoutée à Photos peut être synchronisée avec iCloud. Supprimez-la séparément dans Photos.|The latest video stays in the journal until removed or replaced. The copy added to Photos may sync with iCloud. Delete it separately in Photos.|De laatste video blijft in het dagboek totdat je hem verwijdert of vervangt. De kopie in Foto’s kan synchroniseren met iCloud. Verwijder deze apart in Foto’s.|L’ultimo video resta nel diario finché non viene rimosso o sostituito. La copia in Foto può sincronizzarsi con iCloud. Eliminala separatamente in Foto.|Das letzte Video bleibt bis zum Entfernen oder Ersetzen im Tagebuch. Die Kopie in Fotos kann mit iCloud synchronisiert werden. Lösche sie separat in Fotos.
"""

APP += """
Si activée, la météo transmet à Open-Meteo les dates, la position et l’altitude arrondies.|If enabled, weather sends dates, rounded location and rounded elevation to Open-Meteo.|Indien ingeschakeld ontvangt Open-Meteo datums, afgeronde locatie en afgeronde hoogte.|Se attivo, il meteo invia a Open-Meteo date, posizione e altitudine arrotondate.|Bei aktiviertem Wetter erhält Open-Meteo Datumsangaben, gerundeten Standort und gerundete Höhe.
Le Top 10 du jeu contacte kilomigo.com à son ouverture. Rien n’est publié sans toucher Publier : pseudo, score, discipline et piste. Pour retirer un score, écrivez-nous.|The game’s Top 10 contacts kilomigo.com when opened. Nothing is published unless you tap Publish: nickname, score, discipline and run. To remove a score, write to us.|De Top 10 van het spel maakt bij openen verbinding met kilomigo.com. Er wordt niets gepubliceerd zonder op Publiceren te tikken: bijnaam, score, discipline en piste. Schrijf ons om een score te laten verwijderen.|La Top 10 del gioco contatta kilomigo.com all’apertura. Nulla viene pubblicato senza toccare Pubblica: nickname, punteggio, disciplina e pista. Per rimuovere un punteggio, scrivici.|Die Top 10 des Spiels kontaktiert beim Öffnen kilomigo.com. Ohne Tippen auf Veröffentlichen wird nichts publiziert: Spitzname, Ergebnis, Disziplin und Piste. Zum Entfernen eines Ergebnisses schreib uns.
Mentions légales|Legal notice|Juridische informatie|Note legali|Impressum
Projet personnel édité sous le pseudonyme Biohospitalix. Hébergement du site sur GitHub Pages.|Personal project published under the pseudonym Biohospitalix. Website hosted on GitHub Pages.|Persoonlijk project gepubliceerd onder het pseudoniem Biohospitalix. Site gehost op GitHub Pages.|Progetto personale pubblicato con lo pseudonimo Biohospitalix. Sito ospitato su GitHub Pages.|Privates Projekt unter dem Pseudonym Biohospitalix. Hosting über GitHub Pages.
GitHub enregistre les adresses IP des visiteurs du site pour la sécurité. Les contributions au dépôt sont publiques. Apple traite les diagnostics et retours TestFlight.|GitHub logs website visitors’ IP addresses for security. Repository contributions are public. Apple processes TestFlight diagnostics and feedback.|GitHub registreert IP-adressen van bezoekers voor de beveiliging. Bijdragen aan de repository zijn openbaar. Apple verwerkt diagnostiek en feedback via TestFlight.|GitHub registra gli indirizzi IP dei visitatori per la sicurezza. I contributi al repository sono pubblici. Apple tratta dati diagnostici e feedback di TestFlight.|GitHub speichert IP-Adressen der Seitenbesucher zur Sicherheit. Beiträge im Repository sind öffentlich. Apple verarbeitet Diagnosedaten und Feedback über TestFlight.
Les pistes et mesures sont indicatives. Suivez le balisage local. Demandez l’accord des personnes identifiables avant de partager vos souvenirs.|Trails and measurements are estimates. Follow local signs. Ask identifiable people for permission before sharing memories.|Pistes en metingen zijn indicatief. Volg de lokale borden. Vraag herkenbare personen om toestemming voordat je beelden deelt.|Piste e misure sono indicative. Segui la segnaletica locale. Chiedi il consenso delle persone riconoscibili prima di condividere i ricordi.|Pisten und Messwerte dienen zur Orientierung. Beachte die Beschilderung vor Ort. Bitte erkennbare Personen vor dem Teilen um Erlaubnis.
Pour accéder à vos données, les rectifier, demander leur effacement ou vous opposer à leur utilisation, écrivez à contact@kilomigo.com. Vous pouvez saisir la CNIL.|For access, correction, erasure or objections, email contact@kilomigo.com. You can lodge a complaint with the CNIL.|Voor inzage, correctie, verwijdering of bezwaar kun je mailen naar contact@kilomigo.com. Je kunt een klacht indienen bij de CNIL.|Per accesso, rettifica, cancellazione o opposizione scrivi a contact@kilomigo.com. Puoi presentare reclamo alla CNIL.|Für Auskunft, Berichtigung, Löschung oder Widerspruch schreibe an contact@kilomigo.com. Du kannst dich bei der CNIL beschweren.
"""

APP += """
Remontée mécanique|Ski lift|Skilift|Impianto di risalita|Liftanlage
Remontées mécaniques|Ski lifts|Skiliften|Impianti di risalita|Liftanlagen
Télésiège|Chairlift|Stoeltjeslift|Seggiovia|Sessellift
Téléski|Surface lift|Sleeplift|Sciovia|Schlepplift
Téléski à assiette|Platter lift|Pannenkoeklift|Sciovia a piattello|Tellerlift
Téléski classé difficile|Surface lift rated difficult|Sleeplift, als moeilijk aangeduid|Sciovia classificata difficile|Schlepplift, als schwierig eingestuft
Arbalète|T-bar|Ankerlift|Sciovia ad ancora|Ankerlift
Fil neige|Rope tow|Touwlift|Manovia|Seillift
Tapis roulant|Magic carpet|Lopende band|Tappeto mobile|Förderband
Télécabine|Gondola lift|Gondelbaan|Cabinovia|Gondelbahn
Télémix|Hybrid lift|Gecombineerde stoeltjes- en gondellift|Telemix|Kombibahn
Téléphérique|Cable car|Kabelbaan|Funivia|Pendelbahn
Funiculaire|Funicular|Kabelspoorweg|Funicolare|Standseilbahn
Train|Train|Trein|Treno|Zug
Station|Resort|Skigebied|Stazione sciistica|Skigebiet
Constructeur|Manufacturer|Fabrikant|Costruttore|Hersteller
Exploitant|Operator|Exploitant|Gestore|Betreiber
Exploitation|Operation|Exploitatie|Esercizio|Betrieb
Exploitation nocturne déclarée|Night operation declared|Avondexploitatie opgegeven|Esercizio notturno dichiarato|Nachtbetrieb gemeldet
Année de pose|Year installed|Bouwjaar|Anno di installazione|Baujahr
Mise en service|Opened|In gebruik sinds|Entrata in servizio|Inbetriebnahme
Attache|Grip|Klem|Ammorsamento|Klemme
Débrayable|Detachable|Ontkoppelbaar|Ad ammorsamento automatico|Kuppelbar
Fixe|Fixed|Vast|Fisso|Fix
Débit|Capacity|Capaciteit|Portata|Förderleistung
Débit en montée|Uphill capacity|Capaciteit bergop|Portata in salita|Förderleistung bergauf
Débit en descente|Downhill capacity|Capaciteit bergaf|Portata in discesa|Förderleistung bergab
Vitesse en montée|Uphill speed|Snelheid bergop|Velocità in salita|Geschwindigkeit bergauf
Vitesse en descente|Downhill speed|Snelheid bergaf|Velocità in discesa|Geschwindigkeit bergab
%@ pers./h|%@ people/h|%@ pers./u|%@ pers./h|%@ Pers./h
%@ m/s|%@ m/s|%@ m/s|%@ m/s|%@ m/s
Temps de trajet|Ride time|Reistijd|Durata del tragitto|Fahrzeit
Longueur de ligne|Line length|Lengte van de lijn|Lunghezza della linea|Streckenlänge
Distance sur la carte|Distance on the map|Afstand op de kaart|Distanza sulla mappa|Entfernung auf der Karte
Places par véhicule|Seats per carrier|Plaatsen per voertuig|Posti per veicolo|Plätze pro Fahrzeug
Véhicules|Carriers|Voertuigen|Veicoli|Fahrzeuge
Bulle de protection|Weather bubble|Beschermkap|Cupola protettiva|Wetterschutzhaube
Chauffage|Heating|Verwarming|Riscaldamento|Heizung
Gare aval|Bottom station|Dalstation|Stazione a valle|Talstation
Gare amont|Top station|Bergstation|Stazione a monte|Bergstation
Gare motrice|Drive station|Aandrijfstation|Stazione motrice|Antriebsstation
Altitude basse estimée|Estimated bottom elevation|Geschatte hoogte dalstation|Quota inferiore stimata|Geschätzte Höhe Talstation
Altitude haute estimée|Estimated top elevation|Geschatte hoogte bergstation|Quota superiore stimata|Geschätzte Höhe Bergstation
Tracé OpenStreetMap|OpenStreetMap route|OpenStreetMap-tracé|Tracciato OpenStreetMap|OpenStreetMap-Verlauf
Données techniques indisponibles.|Technical data unavailable.|Technische gegevens niet beschikbaar.|Dati tecnici non disponibili.|Technische Daten nicht verfügbar.
Sources|Sources|Bronnen|Fonti|Quellen
Documentation|Documentation|Documentatie|Documentazione|Dokumentation
Histoire et reportages|History and reports|Geschiedenis en reportages|Storia e reportage|Geschichte und Reportagen
Fiche du constructeur|Manufacturer’s page|Pagina van de fabrikant|Scheda del costruttore|Seite des Herstellers
Reportage sur Remontées-Mécaniques.net|Report on Remontées-Mécaniques.net|Reportage op Remontées-Mécaniques.net|Reportage su Remontées-Mécaniques.net|Reportage auf Remontées-Mécaniques.net
Reportages de la station sur RM.net|Resort reports on RM.net|Reportages over het skigebied op RM.net|Reportage della stazione su RM.net|Reportagen zum Skigebiet auf RM.net
Autre appareil du même nom sur RM.net|Another lift with the same name on RM.net|Andere lift met dezelfde naam op RM.net|Altro impianto con lo stesso nome su RM.net|Andere Anlage gleichen Namens auf RM.net
Rechercher sur RM.net via Google|Search RM.net with Google|Zoeken op RM.net via Google|Cerca su RM.net con Google|Auf RM.net über Google suchen
Avec reportage RM.net|With RM.net report|Met RM.net-reportage|Con reportage RM.net|Mit RM.net-Reportage
Trier et filtrer|Sort and filter|Sorteren en filteren|Ordina e filtra|Sortieren und filtern
Les plus anciennes en premier|Oldest first|Oudste eerst|Prima i più vecchi|Älteste zuerst
Nom, type, constructeur ou année|Name, type, manufacturer or year|Naam, type, fabrikant of jaar|Nome, tipo, costruttore o anno|Name, Typ, Hersteller oder Jahr
STRMTG · CAIRN n° %@|STRMTG · CAIRN no. %@|STRMTG · CAIRN nr. %@|STRMTG · CAIRN n. %@|STRMTG · CAIRN Nr. %@
Registre du 1ᵉʳ août 2026 · Licence Ouverte 2.0|Register of August 1, 2026 · Licence Ouverte 2.0|Register van 1 augustus 2026 · Licence Ouverte 2.0|Registro del 1º agosto 2026 · Licence Ouverte 2.0|Register vom 1. August 2026 · Licence Ouverte 2.0
Vitesses et débits autorisés au 1ᵉʳ août 2026. Les conditions du jour peuvent varier.|Authorized speeds and capacities as of August 1, 2026. Conditions on the day may differ.|Toegestane snelheden en capaciteiten per 1 augustus 2026. De situatie van de dag kan afwijken.|Velocità e portate autorizzate al 1º agosto 2026. Le condizioni del giorno possono variare.|Zugelassene Geschwindigkeiten und Förderleistungen, Stand 1. August 2026. Die Tagesbedingungen können abweichen.
"""

common = table(EXTRA)
app = {**table(APP), **common}
write("Skiomigo/Localizable.xcstrings", app)
write("Skiomigo/InfoPlist.xcstrings", permissions("Config/iOS-Info.plist", IOS_PERMISSIONS))
watch_keys = ["Dénivelé skié", "Descentes", "Dénivelé", "Recherche GPS…", "Descente", "Remontée", "Enregistrement", "OK",
              "Autorisez la localisation dans Réglages pour enregistrer vos sorties."]
write("SkiomigoWatch/Localizable.xcstrings", {**table(WATCH), **common, **{k: app[k] for k in watch_keys}})
write("SkiomigoWatch/InfoPlist.xcstrings", permissions("Config/Watch-Info.plist", WATCH_PERMISSIONS))
