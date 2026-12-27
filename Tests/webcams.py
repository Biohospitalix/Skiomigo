"""Contrôle hors ligne des liens livrés et de la restriction de navigation."""
from pathlib import Path
import json
import sys
sys.path.insert(0, 'Tools')
from build_webcams import camera_url

for url in ('file:///tmp/test', 'https://www.youtube.com/watch?v=1', 'https://example.org/',
            'http://example.org/webcam', 'javascript:alert(1)', 'https://user:pass@example.org/camera'):
    assert not camera_url(url)
data = json.loads(Path('Skiomigo/Webcams/webcams.json').read_text())
assert data
for cameras in data.values():
    assert cameras and len({c['u'] for c in cameras}) == len(cameras)
    for camera in cameras:
        assert camera_url(camera['u']) and camera['n'] != 'Site officiel de la station'
source = Path('Skiomigo/WebcamsView.swift').read_text()
assert all(x not in source for x in ('SFSafariViewController', 'WKWebView', 'TextField(', 'duckduckgo.com'))
print(f'OK webcams · {sum(map(len, data.values()))} liens dans {len(data)} domaines skiables')
