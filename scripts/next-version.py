#!/usr/bin/env python3
"""Prints the version of the next release, or nothing if users would not notice a difference.

It looks at the last tag (v1.2.3) and the commits since then. A merged pull request is one
commit, and its title is the first line.
"""
import re
import subprocess


def next_version(last, titles):
    """
    >>> next_version(None, [])
    '0.1.0'
    >>> next_version('v0.1.0', ['docs: explain the panel', 'feat(site): a new demo'])
    >>> next_version('v0.1.0', ['fix: keep the selection', 'ci: test faster'])
    '0.1.1'
    >>> next_version('v0.1.4', ['perf: load the model sooner', 'feat(panel): undo'])
    '0.2.0'
    >>> next_version('v0.2.0', ['feat!: other settings'])
    '0.3.0'
    >>> next_version('v1.2.0', ['refactor(core)!: other settings'])
    '2.0.0'
    """
    if not last:
        return '0.1.0'
    major, minor, patch = map(int, last.removeprefix('v').split('.'))
    kinds = set()
    for title in titles:
        match = re.match(r'(\w+)(?:\((.+?)\))?(!?):', title)
        # The website is not a part of the app.
        if match and match[2] != 'site':
            kinds.add('!' if match[3] else match[1])
    if '!' in kinds and major > 0:
        return f'{major + 1}.0.0'
    if kinds & {'!', 'feat'}:
        return f'{major}.{minor + 1}.0'
    if kinds & {'fix', 'perf'}:
        return f'{major}.{minor}.{patch + 1}'
    return None


def git(*arguments):
    return subprocess.run(['git', *arguments], check=True, capture_output=True, text=True).stdout.split('\n')


if __name__ == '__main__':
    last = git('tag', '--list', 'v*', '--merged', 'HEAD', '--sort=-v:refname')[0]
    titles = git('log', '--first-parent', '--format=%s', f'{last}..HEAD') if last else []
    print(next_version(last, titles) or '')
