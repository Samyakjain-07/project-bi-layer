from pathlib import Path
import importlib

modules = ['duckdb','pandas','streamlit','plotly','plotly.express','numpy']
for m in modules:
    try:
        mod = importlib.import_module(m)
        version = getattr(mod, '__version__', None)
        print(f"{m}: {version}")
    except Exception as e:
        print(f"{m}: ERROR importing: {e}")

try:
    import duckdb
    conn = duckdb.connect('project.duckdb', read_only=True)
    print('duckdb connected:', conn.execute('SELECT 1').fetchall())
    conn.close()
except Exception as e:
    print('DuckDB connection error:', e)

print('ENV CHECK COMPLETE')
