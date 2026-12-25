"""Contrôle du catalogue et des clés relevées par le dernier build du simulateur."""
import collections
import json
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[1]
build = Path(sys.argv[1]) / 'Build/Intermediates.noindex/skiomigo.build'
neutral = {'Apple Watch','iPhone','GPX','Open-Meteo.com','Skiomigo','km/h','m','Open-Meteo','© OpenStreetMap · ODbL','OpenSkiData','contact@kilomigo.com'}
def arguments(s):
    return collections.Counter(re.findall(r'%(?:\d+\$)?(lld|@|[df])', s))

for app in ['Skiomigo', 'SkiomigoWatch','SkiomigoWidgets']:
    extracted=set()
    files=list(build.glob(f'Debug-*/{app}.build/Objects-normal/arm64/*.stringsdata'))
    if sys.argv[1] != '--catalogs': assert files, app
    for f in files:
        extracted.update(k['key'] for k in json.loads(f.read_text())['tables'].get('Localizable',[]))
    keys=set()
    for path in (root/app).glob('*.xcstrings'):
        strings=json.loads(path.read_text())['strings']
        if path.stem=='Localizable': keys.update(strings)
        for key, entry in strings.items():
            for language in ['en','de','it','nl']:
                value=entry['localizations'][language]['stringUnit']['value']
                assert value.strip() and arguments(value)==arguments(key),(key,language,value)
        print(app,path.name,len(strings))
    unknown={k for k in extracted-keys-neutral if re.search('[a-zA-Z]',re.sub(r'%lld|%@|km/h|km|cm|bpm|°C| m','',k))}
    assert not unknown,unknown
    if files: print(len(extracted),'clés extraites par Xcode, OK')
