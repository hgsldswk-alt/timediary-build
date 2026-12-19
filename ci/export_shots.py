'''Export named storefront screenshots (and paid-NN review shots) from an xcresult.
Usage: python3 -I ci/export_shots.py <result.xcresult> <output dir> [--effects]'''
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

LANGS = ['en', 'zh-Hans', 'zh-Hant', 'ja']
NAMES = ['01-today', '02-year', '03-stats', '04-share', '05-paywall']
SHOT = re.compile(r'^(store-(zh-Hans|zh-Hant|en|ja)-(0[1-5]-[a-z]+))(?=[_.]|$)')
PAID = re.compile(r'^(paid-\d{2}-[a-z-]+)(?=[_.]|$)')
AUDIT = re.compile(r'^(audit-(en|ja)-\d{2}-[a-z-]+)(?=[_.]|$)')  # 12-19 Guideline 4 typography review


def collect(attachments, output):
    results = {}
    manifest = json.loads((attachments / 'manifest.json').read_text(encoding='utf-8'))
    for test in manifest:
        for item in test['attachments']:
            name = item.get('suggestedHumanReadableName', '')
            source = attachments / item['exportedFileName']
            if source.suffix.lower() != '.png' or not source.is_file():
                continue
            match = SHOT.match(name)
            if match:
                target = output / match[2] / (match[3] + '.png')
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(source, target)
                shutil.copy2(source, output / (match[1] + '.png'))
                results[match[1]] = target
                continue
            audit = AUDIT.match(name)
            if audit:
                shutil.copy2(source, output / (audit[1] + '.png'))
                continue
            paid = PAID.match(name)
            if paid:
                shutil.copy2(source, output / (paid[1] + '.png'))
    return results


def expected():
    return {f'store-{lang}-{name}' for lang in LANGS for name in NAMES}


def main():
    result, output = map(Path, sys.argv[1:3])
    stage = output / 'attachments'
    stage.mkdir(parents=True, exist_ok=True)
    subprocess.run(['xcrun', 'xcresulttool', 'export', 'attachments', '--path', str(result),
                    '--output-path', str(stage)], check=True)
    results = collect(stage, output)
    missing = sorted(expected() - set(results))
    if missing:
        sys.exit(f'Missing {len(missing)} storefront captures: {", ".join(missing[:6])}')
    print(f'Exported {len(results)} captures to {output}.')


if __name__ == '__main__':
    main()
