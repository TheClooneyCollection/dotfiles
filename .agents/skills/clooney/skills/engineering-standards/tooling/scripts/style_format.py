#!/usr/bin/env python3
"""From the engineering-standards skill: https://github.com/TheClooneyCollection/skills/tree/main/skills/engineering-standards/tooling
Change it there first, then copy it into projects.

Only fixes deterministic whitespace and independent literal property groups.
Use --check to report proposed changes without writing any files.
"""
import argparse
import re
from style_lint import directive_lines, mask, ordered_names, property_groups, sortable, stage_insertions, swift_files


def format_source(source):
    # Reordering uninitialized struct properties changes the synthesized init API.
    # Therefore only literal-initialized groups are eligible for automatic sorting.
    lines = source.splitlines(True)
    for group in property_groups(source):
        first = group[0][0]
        # Keep a leading comment attached to its declaration, for every comment kind.
        if first and lines[first-1].lstrip().startswith(('//', '/*', '*')):
            continue
        if sortable(group) and all('=' in line and re.search(r'\blet\b', line) for _, _, line in group):
            names = ordered_names([p[1] for p in group])
            ordered = sorted(group, key=lambda p: names.index(p[1]))
            original = lines[:]
            for (index, _, _), (old_index, _, _) in zip(group, ordered):
                lines[index] = original[old_index]
    source = ''.join(lines)
    lines = source.splitlines(True)
    newline = '\r\n' if '\r\n' in source else '\n'
    directives = directive_lines(source)
    for index in sorted(stage_insertions(source), reverse=True):
        # Never separate a :next directive from the statement it annotates.
        while index-1 in directives:
            index -= 1
        lines.insert(index, newline)
    source = ''.join(lines)
    # Expand only a single stored field or a simple enum case list. Complex bodies
    # (including strings/comments) are left for manual review.
    clean = mask(source)
    edits = []
    pattern = r'^(\s*)(?:(?:private|nonisolated|final|public|internal)\s+)*(?:struct|class|enum|actor)\s+\w+[^\n{}]*\{([^\n{}]+)\}'
    for match in re.finditer(pattern, clean, re.M):
        body = match[2].strip()
        original = source[match.start(2):match.end(2)]
        if original != clean[match.start(2):match.end(2)]:
            continue
        if not (re.fullmatch(r'(?:let|var)\s+\w+\s*:\s*[\w\[\]?:.<> ]+',body) or re.fullmatch(r'case\s+\w+(?:\s*,\s*\w+)*',body)):
            continue
        indent = match[1].split('\n')[-1]
        edits.append((match.start(2),match.end(2),newline+indent+'    '+body+newline+indent))
    for start, end, value in reversed(edits):
        source = source[:start]+value+source[end:]
    return source


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    parser.add_argument('paths', nargs='+')
    args = parser.parse_args()
    changed = False
    try:
        for path in swift_files(args.paths):
            with path.open(newline='') as stream:
                source = stream.read()
            result = format_source(source)
            if result != source:
                changed = True
                print(f'{path}:1: warning: style-format deterministic formatting needed' if args.check else f'Formatted {path}')
                if not args.check:
                    with path.open('w', newline='') as stream:
                        stream.write(result)
    except (OSError, UnicodeError) as error:
        parser.exit(2, f'{error}\n')
    return int(args.check and changed)


if __name__ == '__main__':
    raise SystemExit(main())
