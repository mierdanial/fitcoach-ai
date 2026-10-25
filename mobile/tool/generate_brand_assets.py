#!/usr/bin/env python3
"""Regenerate Coach Ring assets from the approved SVG (requires Inkscape)."""

import argparse
import copy
from pathlib import Path
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET

SVG = '{http://www.w3.org/2000/svg}'
MOBILE = Path(__file__).resolve().parents[1]
BRANDING = MOBILE / 'assets' / 'branding'
RES = MOBILE / 'android' / 'app' / 'src' / 'main' / 'res'
ET.register_namespace('', SVG[1:-1])


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding='utf-8')


def circle_path(cx, cy, radius):
    return (f'M {cx + radius:g} {cy:g} '
            f'A {radius:g} {radius:g} 0 1 0 {cx - radius:g} {cy:g} '
            f'A {radius:g} {radius:g} 0 1 0 {cx + radius:g} {cy:g} Z')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--inkscape', default=shutil.which('inkscape'))
    args = parser.parse_args()
    if not args.inkscape:
        parser.error('Install Inkscape or pass --inkscape with its executable path.')

    source = BRANDING / 'coach_ring.svg'
    root = ET.parse(source).getroot()
    background = root.find(f'{SVG}rect')
    symbol = root.find(f'{SVG}g')
    ring, sparkle, dot = list(symbol)
    orange = background.attrib['fill']
    white = ring.attrib['stroke']
    black = dot.attrib['fill']
    cx, cy, radius = [float(dot.attrib[k]) for k in ('cx', 'cy', 'r')]
    coach_circle = circle_path(cx, cy, radius)

    def render(svg, dest, size):
        dest.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run([
            args.inkscape, str(svg), '--export-type=png',
            f'--export-filename={dest}', f'--export-width={size}',
            f'--export-height={size}',
        ], check=True, capture_output=True)

    for factor in (1, 2, 3, 4):
        dest = BRANDING / (f'{factor}.0x/coach_ring.png' if factor > 1 else 'coach_ring.png')
        render(source, dest, 128 * factor)

    with tempfile.TemporaryDirectory(prefix='fitcoach-brand-') as temporary:
        # Compensate for the adaptive foreground's 108dp canvas / 72dp viewport.
        legacy = copy.deepcopy(root)
        legacy.find(f'{SVG}g').set('transform', 'translate(-33 -33) scale(1.125)')
        legacy_path = Path(temporary) / 'legacy.svg'
        ET.ElementTree(legacy).write(legacy_path, encoding='utf-8', xml_declaration=True)
        for density, size in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96),
                              ('xxhdpi', 144), ('xxxhdpi', 192)]:
            render(legacy_path, RES / f'mipmap-{density}' / 'ic_launcher.png', size)

    ring_path = (f'<path android:pathData="{ring.attrib["d"]}" '
                 f'android:fillColor="#00000000" android:strokeColor="{white}" '
                 f'android:strokeWidth="{ring.attrib["stroke-width"]}" '
                 'android:strokeLineCap="round" />')
    star_path = f'<path android:pathData="{sparkle.attrib["d"]}" android:fillColor="{white}" />'
    dot_path = f'<path android:pathData="{coach_circle}" android:fillColor="{black}" />'
    shapes = '\n'.join((ring_path, star_path, dot_path))
    tile_path = ('M 120 0 H 408 A 120 120 0 0 1 528 120 V 408 '
                 'A 120 120 0 0 1 408 528 H 120 A 120 120 0 0 1 0 408 '
                 'V 120 A 120 120 0 0 1 120 0 Z')
    tile = f'<path android:pathData="{tile_path}" android:fillColor="{orange}" />'

    def vector(content, dp=108, viewport=528):
        return ('<?xml version="1.0" encoding="utf-8"?>\n'
                '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
                f'    android:width="{dp}dp" android:height="{dp}dp"\n'
                f'    android:viewportWidth="{viewport}" android:viewportHeight="{viewport}">\n'
                f'{content}\n</vector>\n')

    scale_start = ('<group android:pivotX="264" android:pivotY="264" '
                   'android:scaleX="0.75" android:scaleY="0.75">')
    write(RES / 'drawable' / 'ic_launcher_foreground.xml', vector(f'{scale_start}\n{shapes}\n</group>'))
    # A transparent halo keeps the coach dot distinct in a single-color themed icon.
    clip = 'M 0 0 H 528 V 528 H 0 Z ' + circle_path(cx, cy, radius + 8)
    mono = (f'{scale_start}\n<group>\n'
            f'<clip-path android:pathData="{clip}" android:fillType="evenOdd" />\n'
            f'{ring_path}\n</group>\n{star_path}\n'
            f'<path android:pathData="{coach_circle}" android:fillColor="{white}" />\n</group>')
    write(RES / 'drawable' / 'ic_launcher_monochrome.xml', vector(mono))
    write(RES / 'drawable' / 'fitcoach_logo.xml', vector(tile + '\n' + shapes, dp=120))
    # Android 12 masks its splash icon; padding keeps the rounded tile inside it.
    splash = '<group android:translateX="264" android:translateY="264">\n' + tile + '\n' + shapes + '\n</group>'
    write(RES / 'drawable' / 'fitcoach_splash_logo.xml', vector(splash, dp=288, viewport=1056))

    for version in (26, 33):
        monochrome = '    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />\n' if version == 33 else ''
        write(RES / f'mipmap-anydpi-v{version}' / 'ic_launcher.xml',
              '<?xml version="1.0" encoding="utf-8"?>\n'
              '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
              '    <background android:drawable="@color/fitcoach_logo_orange" />\n'
              '    <foreground android:drawable="@drawable/ic_launcher_foreground" />\n'
              f'{monochrome}</adaptive-icon>\n')

    launch = ('<?xml version="1.0" encoding="utf-8"?>\n'
              '<layer-list xmlns:android="http://schemas.android.com/apk/res/android">\n'
              '    <item android:drawable="@color/fitcoach_background" />\n'
              '    <item android:width="120dp" android:height="120dp"\n'
              '        android:gravity="center" android:drawable="@drawable/fitcoach_logo" />\n'
              '</layer-list>\n')
    for folder in ('drawable', 'drawable-v21'):
        write(RES / folder / 'launch_background.xml', launch)
    print('Generated Flutter density assets, Android launcher icons and splash vectors.')


if __name__ == '__main__':
    main()
