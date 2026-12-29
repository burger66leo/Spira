"""Audit documented dev entrypoints without executing their commands."""
import fnmatch
import re
import shlex

# Shared API verbs; project operation names come exclusively from the manifest.
VERBS = {'info', 'bootstrap', 'build', 'check', 'storage', 'tool', 'catalog'}
SUBCOMMANDS = {'storage': {'paths', 'path', 'configure', 'xcode-configure', 'migrate-host', 'exec'},
               'tool': {'plan', 'apply', 'rollback'}}


def examples(text):
    """Read inline code and executable fences, including continued shell lines."""
    pattern = re.compile(r'(?P<fence>`{3,}|~{3,})(?P<language>[^\n]*)\n(?P<body>.*?)\n(?P=fence)|`(?P<inline>[^`\n]+)`', re.S)
    for match in pattern.finditer(text):
        if match['inline'] is not None:
            body, start = match['inline'], match.start('inline')
        else:
            if match['language'].strip() not in ('', 'sh', 'bash', 'zsh', 'shell', 'console'):
                continue
            body, start = match['body'], match.start('body')
        for line_match in re.finditer(r'(?:[^\n]*\\\n)*[^\n]+', body):
            line = line_match[0].replace('\\\n', ' ')
            if './dev' not in line:
                continue
            lexer = shlex.shlex(line, posix=True, punctuation_chars=';&|()')
            lexer.whitespace_split = True
            tokens = list(lexer)
            for index, token in enumerate(tokens):
                if token != './dev':
                    continue
                command = []
                for argument in tokens[index + 1:]:
                    if argument and all(c in ';&|()' for c in argument):
                        break
                    command.append(argument)
                number = text.count('\n', 0, start + line_match.start()) + 1
                yield number, command


def validate(arguments, manifest):
    if not arguments:  # A reference to the entrypoint, rather than a command.
        return None
    verb, *rest = arguments
    if verb not in VERBS:
        return f'unknown dev verb: {verb}'
    if verb in SUBCOMMANDS:
        if not rest or rest[0] not in SUBCOMMANDS[verb]:
            return f'unknown dev {verb} subcommand: {rest[0] if rest else "<missing>"}'
    if verb not in ('check', 'build'):
        return None
    if not rest and verb == 'check':
        name, options = 'edit', []
    elif rest and not rest[0].startswith('--'):
        name, *options = rest
    else:
        return f'missing dev {verb} operation'
    operation = verb + '.' + name
    operations = manifest['operations']
    aliases = manifest.get('aliases', {})
    # Family notation documents a set of entries, never an executable command.
    if '*' in name:
        if options or not any(fnmatch.fnmatchcase(key, operation) for key in operations):
            return f'unknown dev operation family: {operation}'
        return None
    if aliases.get(operation, operation) not in operations:
        return f'unknown dev operation: {operation}'
    intent = verb == 'check' and name in manifest.get('validation', {}).get('intentOrder', [])
    index = 0
    while index < len(options):
        option = options[index]
        if intent and option == '--path':
            index += 1
            if index == len(options) or options[index].startswith('--') or not options[index]:
                return 'dev --path requires a value'
        elif intent and option.startswith('--path='):
            if not option.partition('=')[2]:
                return 'dev --path requires a value'
        elif option != ('--plan' if intent else '--reuse'):
            return f'unsupported dev {verb} {name} option: {option}'
        index += 1
    return None


def audit_commands(text, manifest):
    errors = []
    try:
        for line, command in examples(text):
            error = validate(command, manifest)
            if error:
                errors.append(f'line {line}: {error}')
    except ValueError as error:
        errors.append(f'malformed documented dev command: {error}')
    return errors
