"""Static documentation checks. Does not connect to or validate a PostgreSQL server."""
from pathlib import Path
import re
import runpy

base=Path(__file__).parent
ctx=runpy.run_path(str(base/'build_database_spec.py'))
tables=ctx['tables']
sql=(base/'database-spec/schema-review.sql').read_text(encoding='utf-8')
assert len(re.findall(r'^CREATE TABLE public\.',sql,re.M))==39
docs=[base/'DATABASE_DESIGN.md',*(base/'database-spec').glob('[0-9][0-9]-tables.md'),base/'database-spec/ER_DIAGRAMS.md']
for p in docs:
    s=p.read_text(encoding='utf-8')
    assert s.count('```')%2==0,p
    for link in re.findall(r'\]\(([^)]+)\)',s):
        if '://' not in link and not link.startswith('#'):
            assert (p.parent/link.split('#')[0]).exists(),(p,link)
er=docs[-1].read_text(encoding='utf-8')
for t in tables:
    assert t['name']+' {' in er,t['name']
    content='\n'.join(p.read_text(encoding='utf-8') for p in docs[1:-1])
    assert ctx['table_sql'](t) in content,t['name']
    assert ctx['table_sql'](t) in sql,t['name']
    for f in t['fks']:
        assert ctx['fk_sql'](t,f) in content
        assert ctx['fk_sql'](t,f) in sql
# Compare existing migration column sets/types/nullability/default presence, not execution state.
migrations=(base/'../../apps/server/migrations').resolve()
for fn in ['002_create_identity_tables.sql','003_create_session_table.sql']:
    old=(migrations/fn).read_text(encoding='utf-8')
    for name,body in re.findall(r'CREATE TABLE\s+(\w+)\s*\((.*?)\n\);',old,re.S):
        parsed={}
        for line in body.splitlines():
            m=re.match(r'\s*(\w+)\s+(uuid|text|varchar\(\d+\)|bytea|bigint|timestamptz)(?=\s|,)(.*)',line)
            if m:parsed[m[1]]=(m[2], 'NOT NULL' not in m[3] and 'PRIMARY KEY' not in m[3], 'DEFAULT' in m[3])
        new={c[0]:(c[1],c[2],ctx['default'](name,c[0]) is not None) for c in ctx['by'][name]['columns']}
        assert parsed==new,(name,parsed,new)
print('PASS: 39 CREATE TABLEs; all domain DDL matches consolidated SQL; ER entity coverage; relative links; four baseline column definitions match migrations.')
print('NOT VERIFIED: PostgreSQL execution, extension behavior, Mermaid rendering, runtime constraints, concurrency, performance, restore.')
