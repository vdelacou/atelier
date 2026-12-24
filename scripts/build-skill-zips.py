#!/usr/bin/env python3
"""Build one standalone zip per stack skill, so a developer installs one file and nothing else.

The common doctrine has one source, skills/atelier. Each entry of stacks/packages.json names the
shared references and assets a stack needs; this script copies them beside the stack's own files,
which win over a shared file of the same name, and generates references/standard.md from the named
SKILL.md sections. The stack sources live in stacks/, not skills/, because an install CLI that
scans skills/ would offer them without the shared files.

"extends" names other folders of stacks/ whose files (never their SKILL.md) are laid down before the
stack's own; a folder that is itself a package also passes on its manifest lists. That is how the
two Storybook skills share one checker, and each reuses the lint and build files of its framework.

A shared file may point at a file of another stack. "absent" gives the words that replace each
such pointer; a pointer that is neither shipped nor declared absent fails the build.

  python3 scripts/build-skill-zips.py             build every package into dist/
  python3 scripts/build-skill-zips.py --check     build into a temporary folder, keep nothing
  python3 scripts/build-skill-zips.py --out DIR   build into DIR (the smoke tests install from it)
  python3 scripts/build-skill-zips.py --selftest  prove each check can fail
"""
import json
import re
import shutil
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# the four assets with no extension are named: a bare `assets/<word>` is too often prose
POINTER = re.compile(
    r'(?<![\w./-])(?:(?:references|assets)/[A-Za-z0-9_][A-Za-z0-9_./-]*\.[A-Za-z0-9]+'
    r'|assets/(?:pre-commit-java|pre-commit|commit-msg|gitattributes)(?![\w.-]*\w))'
)
EPOCH = (1980, 1, 1, 0, 0, 0)
KEYS = {'references', 'assets', 'sections', 'absent', 'extends'}


def sections_of(text, wanted):
    parts = re.split(r'(?m)^(?=## )', text)
    by_title = {part.split('\n', 1)[0][3:].strip(): part for part in parts[1:]}
    missing = [title for title in wanted if title not in by_title]
    if missing:
        raise ValueError(f'skills/atelier/SKILL.md has no section {missing}')
    return ''.join(by_title[title] for title in wanted)


def replace_absent(text, absent):
    for target in sorted(absent, key=len, reverse=True):
        bounded = r'(?<![\w./-])' + re.escape(target) + r'(?![\w-])'
        text = re.sub('`' + bounded + '`|' + bounded, lambda _, words=absent[target]: words, text)
    return text


def inherited(root, name, spec, packages):
    """The spec with the lists of every package it extends, and the folders to lay down first."""
    merged, layers = dict(spec), spec.get('extends', [])
    for parent in layers:
        if not (root / 'stacks' / parent).is_dir():
            raise ValueError(f'{name}: extends stacks/{parent}, which is missing')
        base = packages.get(parent, {})
        if base.get('extends'):
            raise ValueError(f'{name}: extends {parent}, which extends another package; one level only')
        for key in ('references', 'assets', 'sections'):
            merged[key] = list(dict.fromkeys(base.get(key, []) + merged.get(key, [])))
        merged['absent'] = {**base.get('absent', {}), **merged.get('absent', {})}
    return merged, [root / 'stacks' / parent for parent in layers]


def assemble(root, name, spec, packages, version, out):
    unknown = set(spec) - KEYS
    if unknown:
        raise ValueError(f'{name}: unknown key {sorted(unknown)} in packages.json')
    spec, layers = inherited(root, name, spec, packages)
    main, own = root / 'skills/atelier', root / 'stacks' / name
    if not (own / 'SKILL.md').is_file():
        raise ValueError(f'{name}: stacks/{name}/SKILL.md is missing')
    target = out / name
    for folder in ('references', 'assets'):
        for item in spec.get(folder, []):
            source = main / folder / item
            if not source.is_file():
                raise ValueError(f'{name}: skills/atelier/{folder}/{item} is missing')
            (target / folder / item).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(source, target / folder / item)
    if spec.get('sections'):
        (target / 'references').mkdir(parents=True, exist_ok=True)
        body = sections_of((main / 'SKILL.md').read_text('utf-8'), spec['sections'])
        (target / 'references/standard.md').write_text('# The atelier standard\n\n' + body, 'utf-8', newline='\n')
    # only the shared text is rewritten: a stack's own file has no excuse for a dead pointer
    for path in target.rglob('*.md'):
        path.write_text(replace_absent(path.read_text('utf-8'), spec.get('absent', {})), 'utf-8', newline='\n')
    for layer in layers:
        shutil.copytree(layer, target, dirs_exist_ok=True, ignore=shutil.ignore_patterns('SKILL.md'))
    shutil.copytree(own, target, dirs_exist_ok=True)
    (target / 'VERSION').write_text(version + '\n', 'utf-8', newline='\n')


def write_zip(folder, archive):
    with zipfile.ZipFile(archive, 'w', zipfile.ZIP_DEFLATED) as out:
        for path in sorted(p for p in folder.rglob('*') if p.is_file()):
            info = zipfile.ZipInfo(path.relative_to(folder.parent).as_posix(), EPOCH)
            info.external_attr = (0o755 if path.suffix in ('.sh', '.py') else 0o644) << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            out.writestr(info, path.read_bytes())


def problems_in(archive, name, scratch):
    """Judge the zip as its reader receives it: unpacked, with nothing beside it."""
    with zipfile.ZipFile(archive) as packed:
        packed.extractall(scratch)
    skill = scratch / name
    found = []
    if [p.name for p in scratch.iterdir()] != [name]:
        found.append('the zip must hold one folder, named after the skill')
    text = (skill / 'SKILL.md').read_text('utf-8')
    head = re.match(r'---\n(.*?)\n---\n', text, re.S)
    fields = dict(line.split(': ', 1) for line in (head.group(1).split('\n') if head else []) if ': ' in line)
    description = fields.get('description', '')
    if fields.get('name') != name:
        found.append(f'SKILL.md frontmatter does not carry the name {name}')
    if not description.strip() or len(description) > 1024 or ': ' in description:
        found.append('SKILL.md description is empty, over 1024 characters, or holds a colon-space')
    for path in sorted(skill.rglob('*.md')):
        body = path.read_text('utf-8')
        for pointer in sorted(set(POINTER.findall(body))):
            if not (skill / pointer).is_file():
                found.append(f'{path.relative_to(skill)} points at {pointer}, which is not in the zip')
    linked = set(POINTER.findall('\n'.join(p.read_text('utf-8') for p in skill.rglob('*.md'))))
    for path in sorted((skill / 'references').glob('*.md')):
        if f'references/{path.name}' not in linked:
            found.append(f'references/{path.name} ships but no file points at it')
    return found


def build(root, version, dist):
    packages = json.loads((root / 'stacks/packages.json').read_text('utf-8'))
    declared = {p.parent.name for p in (root / 'stacks').glob('*/SKILL.md')}
    failures = [f'stacks/{name} is not in packages.json' for name in sorted(declared - set(packages))]
    dist.mkdir(parents=True, exist_ok=True)
    for name, spec in packages.items():
        with tempfile.TemporaryDirectory() as tmp:
            staged, unpacked = Path(tmp) / 'staged', Path(tmp) / 'unpacked'
            try:
                assemble(root, name, spec, packages, version, staged)
            except ValueError as error:
                failures.append(str(error))
                continue
            fresh = Path(tmp) / f'{name}.zip'
            write_zip(staged / name, fresh)
            found = problems_in(fresh, name, unpacked)
            failures += [f'{name}: {problem}' for problem in found]
            if not found:
                shutil.copy(fresh, dist / fresh.name)
                print(f'  ✓ {name}.zip {version} ({fresh.stat().st_size // 1024} KB)')
    return failures, len(packages)


def version_of(root):
    found = re.search(r'(?m)^## \[(\d+\.\d+\.\d+)\]', (root / 'CHANGELOG.md').read_text('utf-8'))
    if not found:
        raise SystemExit('CHANGELOG.md has no released version heading')
    return found.group(1)


def selftest():
    good_skill = '---\nname: s-one\ndescription: One stack.\n---\nRead `references/standard.md`, `references/own.md`, `references/shared.md`.\n'

    def case(label, expect, change):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            files = {
                'skills/atelier/SKILL.md': '# A\n\n## Rules\n\n1. A rule.\n\n## Private\n\nNot shipped.\n',
                'skills/atelier/references/shared.md': 'Copy `assets/gate.sh`. Java: `references/java.md`.\n',
                'skills/atelier/assets/gate.sh': 'exit 0\n',
                'stacks/s-one/SKILL.md': good_skill,
                'stacks/s-one/references/own.md': 'Own.\n',
            }
            spec = {'references': ['shared.md'], 'assets': ['gate.sh'], 'sections': ['Rules'], 'absent': {'references/java.md': 'the Java variant'}}
            packages = {'s-one': spec}
            change(files, spec, packages)
            files['stacks/packages.json'] = json.dumps(packages)
            for path, body in files.items():
                (root / path).parent.mkdir(parents=True, exist_ok=True)
                (root / path).write_text(body, 'utf-8', newline='\n')
            failures, _ = build(root, '1.0.0', root / 'dist')
            ok = (not failures) if expect is None else any(expect in f for f in failures) and not (root / 'dist' / f'{list(packages)[-1]}.zip').exists()
            if expect is None:
                ok = ok and all((root / 'dist' / f'{built}.zip').exists() for built in packages)
            if expect is None and ok:
                with zipfile.ZipFile(root / 'dist/s-one.zip') as packed:
                    read = lambda item: packed.read(f's-one/{item}').decode()
                    ok = 'Not shipped' not in read('references/standard.md') and read('references/shared.md').endswith('Java: the Java variant.\n') and read('VERSION') == '1.0.0\n'
            print(f"  {'✓' if ok else '╳'} {label}" + ('' if ok else f': {failures}'))
            return ok

    def put(path, body):
        return lambda files, spec, packages: files.update({path: body})

    def unlisted(files, spec, packages):
        files['stacks/s-two/SKILL.md'] = good_skill
        packages['s-one']['references'] = ['gone.md']

    def extending(parents):
        def change(files, spec, packages):
            files['stacks/s-two/SKILL.md'] = good_skill.replace('s-one', 's-two').replace('`references/own.md`', '`references/own.md`, `references/common.md`')
            files['stacks/common/references/common.md'] = 'Common.\n'
            packages['s-two'] = {'extends': parents}
        return change

    results = [
        case('a complete package builds, rewritten and versioned', None, lambda *_: None),
        case('a pointer at an undeclared reference fails', 'points at references/java.md', lambda f, s, p: s.update(absent={})),
        case('a pointer at an unshipped asset fails', 'points at assets/gate.sh', lambda f, s, p: s.update(assets=[])),
        case('a pointer at an unshipped asset with no extension fails', 'points at assets/commit-msg', put('stacks/s-one/references/own.md', 'Copy `assets/commit-msg`.\n')),
        case('a dead pointer in the stack\'s own file fails, declared absent or not', 'points at references/java.md', put('stacks/s-one/references/own.md', 'See `references/java.md`.\n')),
        case('a shared reference that moved fails', 'gone.md is missing', lambda f, s, p: s.update(references=['gone.md'])),
        case('a renamed SKILL.md section fails', 'has no section', lambda f, s, p: s.update(sections=['Rulez'])),
        case('a misspelled manifest key fails', 'unknown key', lambda f, s, p: s.update(asset=[])),
        case('a reference nothing points at fails', 'no file points at it', put('stacks/s-one/references/orphan.md', 'Lost.\n')),
        case('a wrong frontmatter name fails', 'does not carry the name', put('stacks/s-one/SKILL.md', good_skill.replace('s-one', 's-1'))),
        case('a colon-space in the description fails', 'colon-space', put('stacks/s-one/SKILL.md', good_skill.replace('One stack.', 'One: stack.'))),
        case('a description over 1024 characters fails', 'over 1024', put('stacks/s-one/SKILL.md', good_skill.replace('One stack.', 'x' * 1025))),
        case('a package that extends another builds from its lists and files', None, extending(['s-one', 'common'])),
        case('an extended folder that is missing fails', 'extends stacks/gone', extending(['gone'])),
        case('a stack missing from the manifest fails', 'stacks/s-two is not in packages.json', unlisted),
    ]
    return 0 if all(results) else 1


def main(args):
    if args == ['--selftest']:
        return selftest()
    to_folder = len(args) == 2 and args[0] == '--out'
    if args not in ([], ['--check']) and not to_folder:
        print(__doc__, file=sys.stderr)
        return 2
    with tempfile.TemporaryDirectory() as tmp:
        failures, count = build(ROOT, version_of(ROOT), Path(args[1]) if to_folder else Path(tmp) if args else ROOT / 'dist')
    for failure in failures:
        print(f'  ╳ {failure}', file=sys.stderr)
    print(f'build-skill-zips: {count} package(s), {len(failures)} problem(s)')
    return 1 if failures or count == 0 else 0


if __name__ == '__main__':
    # a Windows runner prints cp1252, which has no check mark
    sys.stdout.reconfigure(encoding='utf-8')
    sys.stderr.reconfigure(encoding='utf-8')
    sys.exit(main(sys.argv[1:]))
