#!/usr/bin/env python3
"""From the engineering-standards skill: https://github.com/TheClooneyCollection/skills/tree/main/skills/engineering-standards/tooling
Change it there first, then copy it into projects.

Conservative lexical checks, not a Swift type checker. Review diagnostics before
refactoring. Comments and strings are masked; regex literals are unsupported.

Raw findings are emitted without suppression; the Swift CLI owns directives.
Symbol visibility is checked separately by the Swift CLI using IndexStoreDB.
"""
import argparse
from dataclasses import asdict, dataclass
import json
from pathlib import Path
import re


@dataclass(frozen=True)
class Finding:
    path: str
    line: int
    rule: str
    message: str
    def __str__(self):
        return f'{self.path}:{self.line}: warning: {self.rule} {self.message}'


def mask(source, line_comments=None):
    """Keep positions/newlines while hiding nested comments and Swift strings."""
    out = list(source)
    i = 0
    while i < len(source):
        start = i
        if source.startswith('//', i):
            end = source.find('\n', i)
            i = len(source) if end < 0 else end
            if line_comments is not None:
                line_comments.append((source[:start].count('\n')+1, source[start+2:i]))
        elif source.startswith('/*', i):
            i += 2
            depth = 1
            while i < len(source) and depth:
                if source.startswith('/*', i):
                    depth += 1
                    i += 2
                elif source.startswith('*/', i):
                    depth -= 1
                    i += 2
                else:
                    i += 1
        else:
            opening = re.match(r'(\#*)("""|")', source[i:])
            if not opening:
                i += 1
                continue
            hashes, quotes = opening.groups()
            i += len(opening[0])
            closing = quotes + hashes
            while i < len(source):
                if source.startswith('\\' + hashes, i):
                    i += 2 + len(hashes)
                elif source.startswith(closing, i):
                    i += len(closing)
                    break
                else:
                    i += 1
        for j in range(start, min(i, len(source))):
            if source[j] != '\n':
                out[j] = ' '
    return ''.join(out)


def pairs(code, left='{', right='}'):
    stack, result = [], {}
    for i, char in enumerate(code):
        if char == left:
            stack.append(i)
        elif char == right and stack:
            result[stack.pop()] = i
    return result


TYPE = re.compile(r'\b(struct|enum|class|actor|extension)\s+(\w+)[^{\n]*\{')
FUNCTION = re.compile(r'\b(func\s+(\w+|[=<>!+*/%-]+)|init[?!]?)(?:<[^{}\n]+>)?\s*\(')
PROPERTY = re.compile(r'^\s*(?:(?:private(?:\(set\))?|fileprivate|internal|public|static|nonisolated|final)\s+)*(?:let|var)\s+(\w+)\s*[:=]')


def function_matches(code, start=0, end=None):
    for match in FUNCTION.finditer(code, start, len(code) if end is None else end):
        # init is also a member expression: super.init, Self.init and .init.
        # Masked comments and whitespace may separate the dot and keyword.
        if match[2] is None and code[:match.start()].rstrip().endswith('.'):
            continue
        yield match


def declarations(code):
    braces = pairs(code)
    parens = pairs(code, '(', ')')
    for match in function_matches(code):
        opening = match.end() - 1
        close = parens.get(opening)
        if close is None:
            continue
        body = code.find('{', close)
        # Protocol requirements and closure-return signatures are review-only.
        if body < 0 or re.search(r'\b(func|init|var|let)\b', code[close:body]):
            continue
        if body in braces:
            yield match, close, body, braces[body]


def name_key(name):
    return len(name), name


NATURAL_PAIRS = (('start', 'end'), ('lhs', 'rhs'), ('min', 'max'), ('from', 'to'))


def ordered_names(names):
    """Keep natural pairs adjacent and rank each pair by its first name."""
    remaining = set(names)
    units = []
    for first, last in NATURAL_PAIRS:
        if {first, last} <= remaining:
            units.append([first, last])
            remaining -= {first, last}
    units.extend([name] for name in remaining)
    return [name for unit in sorted(units, key=lambda unit: name_key(unit[0])) for name in unit]


def parameter_parts(code, opening, close):
    """Split at signature depth, preserving positions for per-parameter findings."""
    stack = []
    start = opening + 1
    in_default = False
    for i in range(start, close):
        char = code[i]
        if char == '=' and not stack:
            in_default = True
        if char in '([{':
            stack.append(char)
        elif char == '<' and (not in_default or re.match(r'<[\w\s.,:?\[\]<>]+>\s*[.(]', code[i:])):
            stack.append(char)
        elif char in ')]}>' and not (char == '>' and code[i-1] == '-'):
            if stack and stack[-1] == {')': '(', ']': '[', '}': '{', '>': '<'}[char]:
                stack.pop()
        elif char == ',' and not stack:
            yield start, code[start:i]
            start = i + 1
            in_default = False
    if code[start:close].strip():
        yield start, code[start:close]


def parameters(code, match, close):
    result = []
    for pos, part in parameter_parts(code, match.end()-1, close):
        head = re.match(r'\s*((?:`?\w+`?\s+)*`?\w+`?)\s*:', part)
        if not head:
            continue
        words = head[1].split()
        name = words[-1].strip('`')
        label = words[-2].strip('`') if len(words) > 1 else name
        tail = part[head.end():]
        result.append((name, label, tail, pos + head.start(1)))
    return result


def fixed_signature(code, match, params):
    prefix = code[code.rfind('\n', 0, match.start())+1:match.start()]
    name = match[2] or 'init'
    if 'override' in prefix or name in FRAMEWORK or name == '==':
        return True
    # Match same-file protocol requirements only in a conforming type/extension.
    braces = pairs(code)
    labels = [p[1] for p in params]
    for protocol in re.finditer(r'\bprotocol\s+(\w+)[^{]*\{', code):
        end = braces.get(protocol.end()-1)
        if end is None or protocol.end() <= match.start() < end:
            continue
        conforms = any(t.end() <= match.start() < braces.get(t.end()-1, 0)
                       and (re.search(r':[^{}]*\b'+re.escape(protocol[1])+r'\b', t[0])
                            or (t[1] == 'extension' and t[2] == protocol[1]))
                       for t in TYPE.finditer(code))
        if not conforms:
            continue
        parens = pairs(code, '(', ')')
        for requirement in function_matches(code, protocol.end(), end):
            close = parens.get(requirement.end()-1)
            if close is not None and (requirement[2] or 'init') == name:
                if [p[1] for p in parameters(code, requirement, close)] == labels:
                    return True
    if len(params) == 1:
        _, label, typ, _ = params[0]
        if name == 'init' and label == 'from' and re.search(r'\bDecoder\b', typ):
            return True
        if name == 'encode' and label == 'to' and re.search(r'\bEncoder\b', typ):
            return True
    return False


def property_layout(source, code):
    """Return direct property groups and injected names for each type scope."""
    braces = pairs(code)
    offsets = [0]
    for line in code.splitlines(True):
        offsets.append(offsets[-1] + len(line))
    groups = list(property_groups(source))
    for typ in TYPE.finditer(code):
        start = typ.end()-1
        end = braces.get(start)
        if end is None:
            continue
        def direct(pos):
            owners = [a for a, b in braces.items() if a < pos < b]
            return owners and max(owners) == start
        own = [g for g in groups if direct(offsets[g[0][0]])]
        injected = set()
        for decl, _, opening, closing in declarations(code):
            if decl[2] or not direct(decl.start()):
                continue
            injected.update(re.findall(r'\bself\.(\w+)\s*=', code[opening:closing]))
            injected.update(re.findall(r'(?m)^\s*(\w+)\s*=(?!=)', code[opening+1:closing]))
        # Structs synthesize memberwise inputs; class optionals can be implicit nil.
        if typ[1] == 'struct':
            injected.update(name for group in own for _, name, line in group if '=' not in line)
        yield start, end, own, injected


def closure_parameter(tail):
    typ = tail.split('=', 1)[0].strip()
    if re.search(r'@(escaping|autoclosure)\b', typ):
        return True
    typ = re.sub(r'@\w+(?:\([^)]*\))?\s*', '', typ)
    # Unwrap optional/parenthesized function types, not tuples or containers.
    while typ.startswith('(') and pairs(typ, '(', ')').get(0) == len(typ.rstrip('?!'))-1:
        typ = typ.rstrip('?!')[1:-1].strip()
    stack = []
    for i, char in enumerate(typ):
        if typ.startswith('->', i) and not stack:
            return True
        if char in '([<':
            stack.append(char)
        elif char in ')]>' and not (char == '>' and typ[i-1] == '-'):
            if stack and stack[-1] == {')': '(', ']': '[', '>': '<'}[char]:
                stack.pop()
    return False


def parameter_findings(code, source):
    parens = pairs(code, '(', ')')
    for match in function_matches(code):
        close = parens.get(match.end()-1)
        if close is None:
            continue
        params = parameters(code, match, close)
        for name, _, tail, pos in params:
            # A default expression starts with a single equals, never an arrow.
            if re.search(r'(?<![=<>!])=(?!=)', tail):
                yield pos, 'no-default-params', f'Pass {name} explicitly; remove its default value.'
        if fixed_signature(code, match, params):
            continue
        sortable_params = params[:]
        closures = [p for p in params if closure_parameter(p[2])]
        if len(closures) == 1 and params[-1] == closures[0]:
            sortable_params.pop()
        names = [p[0] for p in sortable_params]
        expected = ordered_names(names)
        if match[2] is None:
            layouts = [(a, b, groups) for a, b, groups, _ in property_layout(source, code)
                       if a < match.start() < b]
            if layouts:
                _, _, groups = max(layouts)
                units = [ordered_names([n for _, n, _ in group if n in names]) for group in groups]
                units = sorted((u for u in units if u), key=lambda u: name_key(u[0]))
                fields = [n for unit in units for n in unit]
                if set(names) <= set(fields):
                    expected = fields
        if names != expected:
            yield match.start(), 'param-order', 'Order parameters by internal name length, then alphabetically; keep natural pairs together.'


def property_groups(source):
    code = mask(source)
    lines = source.splitlines()
    clean = code.splitlines()
    braces = pairs(code)
    types = [(m.end()-1, braces[m.end()-1]) for m in TYPE.finditer(code) if m.end()-1 in braces]
    offsets, offset = [], 0
    for line in source.splitlines(True):
        offsets.append(offset)
        offset += len(line)
    group = []
    for i, line in enumerate(clean + ['']):
        match = PROPERTY.match(line)
        position = offsets[i] if i < len(offsets) else len(code)
        owners = [(a,b) for a,b in braces.items() if a < position < b]
        owner = max(owners, default=None)
        safe = (match and owner in types and not any(c in line for c in '{};')
                and not re.search(r'\bstatic\b', line[:match.end(1)]))
        if safe and i and clean[i-1].lstrip().startswith('@') and not TYPE.search(clean[i-1]):
            safe = False
        if safe:
            # Stored declarations only; multiline types/values are excluded.
            safe = not line.rstrip().endswith(('=', ',', '(', '[', ':', '->')) and line.count('(') == line.count(')') and line.count('[') == line.count(']')
        if not safe:
            if group:
                yield group
            group = []
        else:
            group.append((i, match[1], lines[i]))


def sortable(group):
    names = {name for _, name, _ in group}
    for _, _, line in group:
        if '=' not in line:
            continue
        value = line.split('=', 1)[1].strip()
        # Only literal initializers: calls, getters and operators may have effects.
        if not re.fullmatch(r'(?:nil|true|false|-?\d+(?:\.\d+)?|"[^"\\]*")', value):
            return False
        if set(re.findall(r'\b\w+\b', mask(value))) & names:
            return False
    return True


def directive_lines(source):
    comments = []
    code = mask(source, comments)
    lines = code.splitlines()
    return {line-1 for line, text in comments
            if text.strip().startswith('stylelint:') and not lines[line-1].strip()}


def stage_insertions(source):
    code = mask(source)
    directives = directive_lines(source)
    insert = set()
    braces = pairs(code)
    for _, _, start, end in declarations(code):
        body = code[start+1:end]
        lines = body.splitlines()
        base = code[:start+1].count('\n')
        # A final return at function depth, after at least three simple statements.
        nonempty = [(i,l) for i,l in enumerate(lines) if l.strip()]
        if len(nonempty) >= 4:
            i, last = nonempty[-1]
            before = '\n'.join(lines[:i])
            previous = i - 1
            while previous >= 0 and base + previous in directives:
                previous -= 1
            if re.match(r'\s*return\b', last) and before.count('{') == before.count('}') and previous >= 0 and lines[previous].strip():
                insert.add(base+i)
    for guard in re.finditer(r'\bguard\b[^{}]*\belse\s*\{', code):
        close = braces.get(guard.end()-1)
        if close is None:
            continue
        line = code[:close].count('\n')
        lines = source.splitlines()
        following = line + 1
        while following in directives:
            following += 1
        if following < len(lines) and lines[following].strip() and not lines[following].lstrip().startswith(('}', 'guard ')) and lines[following].strip() != 'guard':
            insert.add(following)
    return insert


LIFECYCLE = {
    'loadView', 'viewDidLoad', 'viewWillAppear', 'viewDidAppear',
    'viewWillDisappear', 'viewDidDisappear', 'viewIsAppearing',
    'viewWillLayoutSubviews', 'viewDidLayoutSubviews', 'didMove',
    'willMove', 'traitCollectionDidChange', 'viewSafeAreaInsetsDidChange',
}
CONFORMANCE_CALLBACKS = {'tableView', 'collectionView', 'textField', 'scrollView',
                         'urlSession', 'URLSession', 'searchBar', 'pickerView',
                         'gestureRecognizer', 'numberOfSections', 'textViewDidChange',
                         'textViewDidBeginEditing', 'textViewDidEndEditing'}
FRAMEWORK = LIFECYCLE | CONFORMANCE_CALLBACKS | {
    'scene', 'application', 'sceneDidDisconnect', 'sceneDidBecomeActive',
    'sceneWillResignActive', 'sceneWillEnterForeground', 'sceneDidEnterBackground',
    'applicationDidBecomeActive', 'applicationWillResignActive',
    'applicationDidEnterBackground', 'applicationWillEnterForeground',
    'applicationWillTerminate',
}


def member_order(code):
    """Detect template inversions in direct members; never reorder executable code.

    Only recognized lifecycle callbacks get a lifecycle rank. Other methods stay
    together as actions/helpers: their semantic order is a review decision.
    Conformance extensions follow their primary type when in the same file.
    """
    braces = pairs(code)
    types = [m for m in TYPE.finditer(code) if m.end()-1 in braces and m[2] != 'func']
    members = [(m.start(), m[2] or 'init') for m, _, _, _ in declarations(code)]
    members += [(m.start(), 'deinit') for m in re.finditer(r'\bdeinit\s*\{', code)]
    for typ in types:
        start = typ.end()-1
        if typ[1] == 'extension':
            if ':' in typ[0] and any(t[2] == typ[2] and t[1] != 'extension' and t.start() > typ.start() for t in types):
                yield typ.start(), 'Place the conformance extension after its primary type.'
            continue
        highest = -1
        for pos, name in sorted(members):
            owners = [opening for opening, closing in braces.items() if opening < pos < closing]
            if not owners or max(owners) != start:
                continue
            prefix = code[code.rfind('\n', 0, pos)+1:pos]
            if name in CONFORMANCE_CALLBACKS and 'override' not in prefix:
                yield pos, 'Group protocol callbacks in a conformance extension after the primary type.'
                continue
            else:
                rank = 0 if name == 'init' else 1 if name == 'deinit' else 2 if name in LIFECYCLE else 3
            if rank < highest:
                yield pos, 'Review member groups: init, deinit, lifecycle, actions/helpers, then conformance extensions.'
            highest = max(highest, rank)


RULES = {
    'stacked-closings', 'property-order', 'init-order', 'param-order', 'no-default-params',
    'unlabeled', 'bool-param', 'subview-suffix',
    'one-line-type-body',
    'layout-constants', 'split-condition', 'member-order',
}


def lint_sources(sources, test_suffix="Tests"):
    """Return stable diagnostics for a mapping of Swift paths to source strings."""
    findings = []
    codes = {path: mask(source) for path, source in sources.items()}
    production = {p:c for p,c in codes.items() if not any(part.endswith(test_suffix) for part in Path(p).parts[:-1])}
    def emit(path, code, pos, rule, message):
        findings.append(Finding(path, code[:pos].count('\n')+1, rule, message))
    for path, source in sources.items():
        code = codes[path]
        lines = code.splitlines()
        for pos, rule, message in parameter_findings(code, source):
            if rule == 'no-default-params' and path not in production:
                continue
            emit(path, code, pos, rule, message)
        for pos, message in member_order(code):
            emit(path, code, pos, 'member-order', message)
        for match, close, start, end in declarations(code):
            signature = code[match.start():close+1]
            name = match[2] or 'init'
            prefix = code[code.rfind('\n', 0, match.start())+1:match.start()]
            if re.search(r'(?:\(|,)\s*_\s+\w+\s*:', signature):
                if 'override' not in prefix and name not in FRAMEWORK:
                    emit(path, code, match.start(), 'unlabeled', 'Give owned API parameters external labels.')
            if path in production:
                for label in re.findall(r'(\w+)\s*:\s*Bool\b', signature):
                    call = re.compile(r'\b'+re.escape(name)+r'\s*\([^{}]*?\b'+label+r'\s*:\s*(true|false)\b')
                    if any(call.search(c) for c in production.values()):
                        emit(path, code, match.start(), 'bool-param', f'Review action-selecting Boolean {label}.')
        for _, _, groups, injected in property_layout(source, code):
            previous = None
            saw_local = False
            for group in groups:
                names = [n for _, n, _ in group]
                expected = (ordered_names([n for n in names if n in injected])
                            + ordered_names([n for n in names if n not in injected]))
                if names != expected:
                    findings.append(Finding(path, group[0][0]+1, 'property-order', 'Order this group by name length, then alphabetically; injected properties first and natural pairs together.'))
                for index, name, _ in group:
                    if name in injected and saw_local:
                        findings.append(Finding(path, index+1, 'property-order', 'Place injected properties before properties not set by init.'))
                    saw_local |= name not in injected
                phase = 0 if names[0] in injected else 1
                key = (phase, name_key(expected[0]))
                if previous is not None and key < previous:
                    findings.append(Finding(path, group[0][0]+1, 'property-order', 'Order responsibility groups by their first name, injected groups first.'))
                previous = key
        for pattern, rule, message in [
            (r'^\s*\}\)', 'stacked-closings', 'Give the closure and call separate closing lines.'),
            (r'\b(?:struct|enum|class|actor)\s+\w+[^\n{}]*\{[^\n{}]+\}', 'one-line-type-body', 'Expand the type body.'),
        ]:
            for m in re.finditer(pattern, code, re.M):
                emit(path, code, m.start()+len(m[0])-len(m[0].lstrip()), rule, message)
        for m in re.finditer(r'\b(?:let|var)\s+(\w+)\s*(?::\s*\w+\s*)?=\s*(UILabel|UITextView|UITableView|UIScrollView)\s*\(', code):
            suffix = {'UILabel':'Label','UITextView':'TextView','UITableView':'TableView','UIScrollView':'ScrollView'}[m[2]]
            if not m[1].lower().endswith(suffix.lower()):
                emit(path, code, m.start(), 'subview-suffix', f'Name {m[1]} with the {suffix} suffix.')
        for m in re.finditer(r'\b(?:if|guard|while)\b[^{}]*', code):
            if re.search(r'\?\s*\n|\n\s*\.', m[0]):
                emit(path, code, m.start(), 'split-condition', 'Name the decision instead of splitting an operand.')
        braces = pairs(code)
        for typ in TYPE.finditer(code):
            start = typ.end()-1
            end = braces.get(start)
            if end is None:
                continue
            name = typ[2]
            # Direct stored fields only: ignore local variables and nested types.
            fields = next(([n for group in groups for _, n, _ in group]
                           for a, _, groups, _ in property_layout(source, code) if a == start), [])
            for decl, close, opening, closing in declarations(code):
                owners = [a for a, b in braces.items() if a < decl.start() < b]
                if not owners or max(owners) != start or decl[2]:
                    continue
                if fixed_signature(code, decl, parameters(code, decl, close)):
                    continue
                params = [p[0] for p in parameters(code, decl, close)]
                # Same-file direct constructor calls; argument expressions containing
                # nested calls/closures are intentionally left to Swift/the reviewer.
                labels = [n for n in params if n in fields]
                for call in re.finditer(r'\b'+re.escape(name)+r'\s*\(([^(){}]*)\)', code):
                    actual = re.findall(r'(?:^|,)\s*(\w+)\s*:', call[1])
                    known = [n for n in actual if n in labels]
                    if known != [n for n in labels if n in known]:
                        emit(path, code, call.start(), 'init-order', 'Match same-file constructor arguments to initializer parameter order.')
                assignments = re.findall(r'\bself\.(\w+)\s*=', code[opening:closing])
                for actual in (params, assignments):
                    actual = [n for n in actual if n in fields]
                    expected = [n for n in fields if n in actual]
                    if actual != expected:
                        emit(path, code, decl.start(), 'init-order', 'Match initializer parameters and assignments to stored-property order.')
                        break
        if path in production and re.search(r'\b(?:import UIKit|UI\w+|SnapKit)\b', code):
            for number in ('12','16','20','44'):
                hits = list(re.finditer(r'(?<![\w.])'+number+r'(?:\.0)?(?![\w.])',code))
                if len(hits) > 1:
                    emit(path, code, hits[0].start(), 'layout-constants', f'Review repeated UI value {number} ({len(hits)} uses); group tuned constants.')
    return sorted(set(findings), key=lambda f:(f.path,f.line,f.rule,f.message))


def swift_files(paths):
    files = set()
    for raw in paths:
        path = Path(raw)
        if not path.exists():
            raise FileNotFoundError(raw)
        candidates = [path] if path.is_file() else path.rglob('*.swift')
        files.update(p for p in candidates if p.suffix == '.swift' and not p.is_symlink() and not any(x in {'build','.build','.git'} or x.endswith('.xcodeproj') for x in p.parts))
    return sorted(files)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--json', action='store_true')
    parser.add_argument('--test-suffix', default='Tests')
    parser.add_argument('paths', nargs='+')
    args = parser.parse_args()
    try:
        sources = {}
        for raw in args.paths:
            root = Path(raw)
            for path in swift_files([raw]):
                name = raw if root.is_file() else raw.rstrip('/') + '/' + str(path.relative_to(root))
                sources[name] = path.read_text()
        results = lint_sources(sources, test_suffix=args.test_suffix)
    except (OSError, UnicodeError, ValueError) as error:
        parser.exit(2, f'{error}\n')
    if args.json:
        print(json.dumps({
            'version': 1,
            'rules': {rule: 'error'
                      for rule in sorted(RULES)},
            'findings': [asdict(finding) for finding in results],
        }))
        return 0
    for finding in results:
        print(finding)
    return bool(results)


if __name__ == '__main__':
    raise SystemExit(main())
