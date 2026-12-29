"""Module impact selection over discovered native identities and manifest policy."""
import fnmatch

from governance import native_inventory, policy


def impacted_modules(owners, dependencies):
    affected = set(owners)
    while True:
        consumers = {owner for owner, inputs in dependencies.items() if affected.intersection(inputs)}
        expanded = affected | consumers
        if expanded == affected:
            return affected
        affected = expanded


def select_modules(paths, configuration=None, entries=None):
    spec = configuration if configuration is not None else policy()
    entries = entries if entries is not None else native_inventory()
    dependencies = spec['dependencies']
    if set(dependencies) != set(spec['modules']) or any(
            set(inputs) - set(spec['modules']) for inputs in dependencies.values()):
        raise ValueError('Module dependencies require known owners')
    selected, reasons = set(), {}
    for path in paths:
        direct = [e for e in entries.values() if e.get('path') == path]
        if direct:
            matches = [e for e in direct if e['ordinary']]
            reason = 'owning test source'
        else:
            route = next((r for r in spec['moduleRoutes']
                          if any(fnmatch.fnmatchcase(path, p) for p in r['paths'])), None)
            if route is None or route.get('fallback'):
                owners = set(spec['modules'])
                reason = 'conservative shared/unknown impact fallback'
            else:
                if not set(route['owners']) <= set(spec['modules']):
                    raise ValueError('Unknown module route owner')
                owners = impacted_modules(route['owners'], dependencies)
                reason = 'owner and transitive consumers: ' + ', '.join(sorted(owners))
            matches = [e for e in entries.values() if e['ordinary'] and set(e.get('covers', [e['owner']])).intersection(owners)]
        for entry in matches:
            selected.add(entry['id'])
            reasons.setdefault(entry['id'], []).append(dict(path=path, reason=reason))
    return dict(classes=sorted(selected), testReasons=reasons,
                tests=[entries[name] for name in sorted(selected)])
