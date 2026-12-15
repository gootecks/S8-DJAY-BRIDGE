"""Promote the curated DJ Rig changelog on a release PR."""

import argparse
from datetime import datetime, timezone
from pathlib import Path
import re

RELEASES = 'https://github.com/gootecks/S8-DJAY-BRIDGE'
UNRELEASED = '## [Unreleased]'


def promote(text, version, date):
    lines = text.splitlines(keepends=True)
    headings = [i for i, line in enumerate(lines) if line.rstrip('\n') == UNRELEASED]
    if len(headings) != 1:
        raise ValueError('expected exactly one ## [Unreleased] heading')

    heading = f'## [{version}] - '
    if any(line.startswith(heading) for line in lines):
        return text

    tag = f'dj-rig-v{version}'
    for i, line in enumerate(lines):
        if line.lower().startswith('[unreleased]:'):
            lines[i] = (
                f'[Unreleased]: {RELEASES}/compare/{tag}...main\n'
                f'[{version}]: {RELEASES}/releases/tag/{tag}\n'
            )
            break
    lines[headings[0]] = f'{UNRELEASED}\n\n{heading}{date}\n'
    return ''.join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('changelog', type=Path)
    parser.add_argument('version')
    args = parser.parse_args()
    if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', args.version):
        parser.error('version must be X.Y.Z')
    try:
        text = args.changelog.read_text(encoding='utf-8')
        updated = promote(text, args.version, datetime.now(timezone.utc).date())
    except ValueError as error:
        parser.error(str(error))
    if updated != text:
        args.changelog.write_text(updated, encoding='utf-8')


if __name__ == '__main__':
    main()
