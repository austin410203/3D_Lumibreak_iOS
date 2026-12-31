"""Windows 上沒有 Swift，用 tree-sitter 查語法。"""
import pathlib, sys, tree_sitter as ts, tree_sitter_swift as sw
P = ts.Parser(ts.Language(sw.language())); bad = 0
for f in sorted([*pathlib.Path('App').rglob('*.swift'), *pathlib.Path('Sources').rglob('*.swift')]):
    stack = [P.parse(f.read_bytes()).root_node]
    while stack:
        n = stack.pop()
        if n.type == 'ERROR' or n.is_missing: bad += 1; print(f'{f}:{n.start_point[0]+1}: {n.text.decode()[:90]!r}')
        elif n.has_error: stack += n.children
print('syntax ok' if not bad else f'{bad} problems'); sys.exit(bool(bad))
