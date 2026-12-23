"""Runs the tests on LuaJIT, the Lua that CSP uses:  pip install lupa  then  python test/run.py [logic|app|failures|untidy] ..."""
import json, os, sys, time
import lupa.luajit21 as lupa

HERE = os.path.dirname(os.path.abspath(__file__)).replace('\\', '/')
APP = os.path.dirname(HERE) + '/app/EGT3-Driver'

def to_lua(lua, x):
    if isinstance(x, dict): return lua.table_from({k: to_lua(lua, v) for k, v in x.items()})
    if isinstance(x, list): return lua.table_from([to_lua(lua, v) for v in x])
    return x

def to_py(x):
    if lupa.lua_type(x) != 'table': return x
    keys = list(x.keys())
    if keys and all(isinstance(k, int) for k in keys): return [to_py(x[k]) for k in sorted(keys)]
    return {str(k): to_py(v) for k, v in x.items()} if keys else []

def runtime(out=None):
    lua = lupa.LuaRuntime(unpack_returned_tuples=True)
    g = lua.globals()
    g.HERE, g.APP, g.OUT = HERE, APP, out
    g.py_stringify = lambda x: json.dumps(to_py(x))
    g.py_parse = lambda s: to_lua(lua, json.loads(s))
    g.py_write = lambda name, text: open(name, 'w', encoding='utf8').write(text) and None
    lua.execute(f"package.path = '{APP}/?.lua;{HERE}/?.lua'")
    return lua

if __name__ == '__main__':
    failed = 0
    args = sys.argv[1:]
    out = None
    if '--out' in args:
        k = args.index('--out'); out = args[k + 1].replace('\\', '/'); del args[k:k + 2]
    for name in args or ['logic', 'app', 'failures', 'untidy']:
        t = time.time()
        n, bad = runtime(out).execute(f"return dofile('{HERE}/{name}.lua')")
        print(f'{name}: {n} checks, {bad} failed, {time.time() - t:.1f} s')
        failed += bad
    sys.exit(1 if failed else 0)
