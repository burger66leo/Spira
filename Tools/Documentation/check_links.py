#!/usr/bin/env python3
"""Validate local Markdown file links and heading fragments; never fetch remote content."""
from pathlib import Path
import os
import json
import re
import sys
from urllib.parse import unquote
from dev_commands import audit_commands

ROOT = Path(__file__).resolve().parents[2]
DOCUMENT_ROOTS = ('docs', 'Tools', 'Assets', '.agents/skills', '.github')
GENERATED_DIRECTORIES = {'.git', '.build', 'build', 'DerivedData', 'node_modules', '.swiftpm', '__pycache__'}


def prose(text):
    return re.sub(r'```.*?```', '', text, flags=re.S)


def anchors(path):
    text = prose(path.read_text())
    result = set(re.findall(r'<[^>]+(?:id|name)=[\"\']([^\"\']+)[\"\']', text))
    counts = {}
    for heading in re.findall(r'^#{1,6}\s+(.+)$', text, flags=re.M):
        heading = re.sub(r'\s+#+\s*$', '', heading)
        heading = re.sub(r'\[([^\]]+)\]\([^)]*\)', r'\1', heading)
        heading = re.sub(r'<[^>]+>', '', heading)
        slug = re.sub(r'[^\w\-\s]', '', heading.lower()).strip().replace(' ', '-')
        suffix = counts.get(slug, 0)
        counts[slug] = suffix + 1
        result.add(slug + (f'-{suffix}' if suffix else ''))
    return result


def markdown_files(root=ROOT):
    files = {path for path in root.glob('*.md') if path.is_file() and not path.is_symlink()}
    for name in DOCUMENT_ROOTS:
        folder = root / name
        if folder.is_symlink():
            continue
        for directory, children, names in os.walk(folder, followlinks=False):
            children[:] = [child for child in children if child not in GENERATED_DIRECTORIES
                           and not (Path(directory) / child).is_symlink()]
            files.update(Path(directory) / name for name in names if name.endswith('.md'))
    return sorted(files)


def audit(root=ROOT):
    files = markdown_files(root)
    errors, known_anchors = [], {}
    manifest = None
    for path in files:
        text = path.read_text()
        if './dev' in text:
            if manifest is None:
                manifest = json.loads((root / 'devkit-project.json').read_text())
            errors.extend(f'{path.relative_to(root)}: {error}' for error in audit_commands(text, manifest))
        for match in re.finditer(r'\]\(([^)]+)\)', prose(text)):
            target = match[1].split(' "', 1)[0].strip('<>')
            if re.match(r'[a-zA-Z][a-zA-Z0-9+.-]*:', target):
                continue
            filename, separator, fragment = unquote(target).partition('#')
            destination = (path.parent / filename).resolve() if filename else path.resolve()
            if not destination.exists():
                errors.append(f'{path.relative_to(root)}: missing {filename}')
            elif separator and fragment and destination.suffix == '.md':
                if destination not in known_anchors:
                    known_anchors[destination] = anchors(destination)
                if fragment not in known_anchors[destination]:
                    errors.append(f'{path.relative_to(root)}: missing #{fragment} in {filename or path.name}')
    return errors, len(files)


if __name__ == '__main__':
    errors, count = audit()
    if errors:
        print('\n'.join(errors), file=sys.stderr)
        sys.exit(1)
    print(f'Documentation links, anchors and dev commands passed ({count} Markdown files).')
