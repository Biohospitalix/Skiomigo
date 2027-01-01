"""Reprend les traductions de l’app pour les pages de la bêta."""
import html
import json
from pathlib import Path

root = Path(__file__).resolve().parents[1]
folder = root / 'Publication'
strings = json.loads((root / 'Skiomigo/Localizable.xcstrings').read_text())['strings']
langs = dict(fr='Français', en='English', nl='Nederlands', it='Italiano', de='Deutsch')
prompts = [
    "Testez une sortie sur iPhone ou Apple Watch. Comparez le dénivelé et le nombre de descentes avec votre journée. Vérifiez la reprise après une pause, la synchronisation, le replay et la vidéo. En cas de problème, précisez le modèle, la version du système et les étapes dans TestFlight. Évitez les données de santé et les coordonnées personnelles.",
    "Record a session on iPhone or Apple Watch. Check the vertical drop and run count. Try resuming after a break, syncing, replay and video. Report issues in TestFlight with your device, OS version and steps. Leave out personal locations and health data.",
    "Neem een sessie op met je iPhone of Apple Watch. Controleer het hoogteverschil en het aantal afdalingen. Test hervatten na een pauze, synchronisatie, terugkijken en video. Meld problemen in TestFlight met toestel, systeemversie en stappen. Deel geen privé-locaties of gezondheidsgegevens.",
    "Registra un’uscita su iPhone o Apple Watch. Controlla il dislivello e il numero di discese. Prova la ripresa dopo una pausa, la sincronizzazione, il replay e il video. Segnala i problemi su TestFlight indicando modello, versione del sistema e passaggi. Evita dati sanitari e luoghi privati.",
    "Zeichne eine Tour mit iPhone oder Apple Watch auf. Prüfe Höhenmeter und Abfahrten. Teste die Fortsetzung nach einer Pause, Synchronisierung, Wiedergabe und Video. Melde Probleme in TestFlight mit Gerät, Systemversion und Schritten. Lass private Orte und Gesundheitsdaten weg."
]
links = ' · '.join(f'<a href="{lang}.html">{name}</a>' for lang, name in langs.items())
pages = []
for lang, prompt in zip(langs, prompts):
    def tr(prefix):
        key = next(k for k in strings if k.startswith(prefix))
        return key if lang == 'fr' else strings[key]['localizations'][lang]['stringUnit']['value']
    promise = tr('Skiomigo est gratuite')
    pages.append(f"## {langs[lang]}\n\n{promise}\n\n{prompt}\n\ncontact@kilomigo.com")
    body = ''.join('<p>'+html.escape(tr(prefix))+'</p>' for prefix in [
        'Aucun compte, aucune', 'Supprimez une sortie dans', 'Avec votre autorisation', 'La météo utilise',
        'Plans, les webcams', 'La dernière vidéo reste', 'Si vous envoyez un avis', 'Les pistes et mesures', 'Le Top 10 du jeu', 'Pour accéder à vos données'])
    page = f"""<!doctype html><html lang="{lang}"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Skiomigo · {tr('Confidentialité')}</title>
<style>body{{margin:0 auto;padding:32px 6%;max-width:680px;background:#fafaf2;color:#002919;font:17px/1.6 system-ui}}a{{color:#075034}}header{{background:#00391f;color:#fafaf2;margin:25px 0;padding:24px;border-radius:20px}}h1{{font:italic 950 42px/1 system-ui;letter-spacing:-2px;color:#e2fc32;margin:0}}nav,footer{{font-size:14px}}h2{{margin:32px 0 0}}</style>
<nav>{links}</nav><header><h1>Skiomigo</h1><p>{promise}</p></header>
<h2 id="support">{tr('Donner mon avis')}</h2><a href="mailto:contact@kilomigo.com">contact@kilomigo.com</a>
<details><summary>TestFlight</summary><p>{prompt}</p></details>
<h2 id="privacy">{tr('Confidentialité')}</h2>{body}
<h2 id="legal">{tr('Mentions légales')}</h2>
<p>{tr('Projet personnel édité')} <a href="mailto:contact@kilomigo.com">contact@kilomigo.com</a></p>
<p>GitHub, Inc. · 88 Colin P. Kelly Jr. St., San Francisco, CA 94107, USA<br>
GitHub B.V. · Prins Bernhardplein 200, 1097 JB Amsterdam, NL · <a href="https://support.github.com/">GitHub Support</a></p>
<p>{tr('GitHub enregistre')}</p>
<p><a href="https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement">GitHub</a> · <a href="https://www.apple.com/legal/privacy/">Apple</a> · <a href="https://testflight.apple.com/">TestFlight</a> · <a href="https://www.cnil.fr/">CNIL</a> · <a href="https://github.com/Biohospitalix/Skiomigo/blob/main/BRAND.md">Skiomigo · MPL 2.0</a></p>
<footer><a href="https://open-meteo.com/en/terms">Open-Meteo</a> · <a href="https://creativecommons.org/licenses/by/4.0/">CC BY 4.0</a> · <a href="https://www.openstreetmap.org/copyright">© OpenStreetMap contributors (ODbL)</a> · <a href="https://openskidata.org">OpenSkiData / OpenSkiMap.org</a> · <a href="https://skimap.org">Skimap.org</a> · <a href="https://whosonfirst.org">Who's On First</a> · <a href="https://mapterhorn.com">© Mapterhorn</a> · <a href="https://github.com/Biohospitalix/Skiomigo/tree/main/Skiomigo/Pistes">GitHub · ODbL 1.0</a></footer></html>"""
    (folder / f'{lang}.html').write_text(page)
    (root / "docs" / f"{lang}.html").write_text(page)
(folder / 'TestFlight.md').write_text('# Skiomigo · TestFlight\n\n'+'\n\n'.join(pages)+'\n')
