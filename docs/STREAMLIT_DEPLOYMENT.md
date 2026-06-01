# Streamlit Cloud Deployment Guide

**Project:** BI Layer Executive Analytics Dashboard  
**Status:** Deployment-Ready  
**Last Updated:** June 1, 2026

---

## 📋 Quick Start (5 minutes)

### Prerequisites
- GitHub account (for Streamlit Cloud)
- Git repository with this project
- DuckDB database file (`project.duckdb`)

### Deployment Steps

1. **Push to GitHub**
   ```bash
   git add .
   git commit -m "Prepare for Streamlit Cloud deployment"
   git push origin main
   ```

2. **Go to [streamlit.io/cloud](https://streamlit.io/cloud)**
   - Click "New app"
   - Connect GitHub repository
   - Select repository: `project-bi-layer`
   - Select branch: `main`
   - Select file: `dashboard/app.py`

3. **Configure Secrets (if needed)**
   - Click "Advanced settings" → "Secrets"
   - If using remote database, add: `DB_PATH=<your-database-url>`

4. **Deploy**
   - Click "Deploy"
   - Wait for build (2-3 minutes first time)
   - Share link!

---

## 🗂️ Project Structure (Deployment-Ready)

```
project-bi-layer/
├── .streamlit/
│   ├── config.toml              ← Streamlit configuration
│   └── secrets.toml             ← (LOCAL ONLY) Do not commit
├── dashboard/
│   ├── app.py                   ← Entry point (production-ready)
│   └── __init__.py
├── project.duckdb               ← Database (add to .gitignore for cloud)
├── requirements.txt             ← Dependencies (CRITICAL)
├── .gitignore                   ← Ignore sensitive files
├── sql/                         ← SQL schema definitions
├── docs/                        ← Documentation
└── README.md
```

---

## ⚙️ Configuration Files

### `.streamlit/config.toml` (Provided)

Theme and performance settings:
```toml
[theme]
primaryColor = "#1f77b4"
backgroundColor = "#ffffff"

[server]
headless = true                  # Required for cloud
enableXsrfProtection = true      # Security

[client]
showErrorDetails = true          # Dev/debug
```

**For Production:** Change `showErrorDetails = false` and `toolbarMode = "viewer"`

### `requirements.txt` (Provided)

```
streamlit>=1.28.0
duckdb>=1.5.2
pandas>=2.0.0
numpy>=2.0.0
plotly>=6.0.0
python-dotenv>=1.0.0
```

**Update if adding dependencies:**
```bash
pip freeze > requirements.txt
```

---

## 📊 Database Deployment Options

### Option 1: Local Database (Development Only)

**Setup:**
- `project.duckdb` in project root
- Included in `git push` to GitHub

**Pros:** Simple, fast local development
**Cons:** Large file (Git LFS recommended), data in repo, conflicts

**⚠️ Not recommended for production**

### Option 2: Shared File (Recommended for Small Data)

**Setup:**
```bash
# Store database in shared cloud storage
# Google Drive, Dropbox, AWS S3, etc.

# Create secrets.toml (local only):
# DB_PATH="/mnt/cloud-storage/project.duckdb"
```

**Pros:** Centralized, version-controllable
**Cons:** Slower, storage limits

### Option 3: Remote Database Server (Production)

**Setup:**
```bash
# DuckDB in-process over S3/cloud storage
# or hosted PostgreSQL, Snowflake, etc.

# secrets.toml:
# DB_PATH="s3://bucket/project.duckdb"
# DB_TYPE="remote"
```

**Pros:** Scalable, real-time updates
**Cons:** Higher complexity, potential latency

---

## 🔐 Environment Variables & Secrets

### Local Development (`.streamlit/secrets.toml`)

```toml
# DATABASE
DB_PATH = "./project.duckdb"

# OPTIONAL: Remote database
# DB_PATH = "s3://my-bucket/project.duckdb"
# DB_TYPE = "remote"
# DB_CREDENTIALS_KEY = "..."

# OPTIONAL: API keys
# API_KEY = "sk_..."
```

**⚠️ Never commit `secrets.toml` to Git**

### Streamlit Cloud Secrets

1. In [Streamlit Cloud Dashboard](https://share.streamlit.io)
2. Select your app → Settings → Secrets
3. Paste secrets in TOML format:

```toml
DB_PATH = "./project.duckdb"
DEBUG_MODE = "false"
```

### App Access Pattern

```python
import streamlit as st
import os

# Read from environment (both local and cloud)
db_path = os.environ.get('DB_PATH', './project.duckdb')
debug = os.environ.get('DEBUG_MODE', 'false') == 'true'
```

---

## 📦 Dependency Management

### Current `requirements.txt` (Verified)

| Package | Version | Purpose |
|---------|---------|---------|
| streamlit | ≥1.28.0 | Web framework |
| duckdb | ≥1.5.2 | Analytics database |
| pandas | ≥2.0.0 | Data manipulation |
| numpy | ≥2.0.0 | Numerical computing |
| plotly | ≥6.0.0 | Interactive charts |
| python-dotenv | ≥1.0.0 | Environment config |

### Verify Compatibility

```bash
# Local environment
pip list | grep -E "streamlit|duckdb|pandas|numpy|plotly"

# Should see versions matching requirements.txt
```

### Adding Dependencies

```bash
# 1. Install locally
pip install new-package==1.2.3

# 2. Update requirements.txt
pip freeze > requirements.txt

# 3. Commit & push
git add requirements.txt
git commit -m "Add new-package dependency"
git push
```

---

## 🧪 Pre-Deployment Testing

### 1. Local Streamlit Run

```bash
# Terminal 1: Activate venv
source venv/Scripts/activate  # Windows: venv\Scripts\activate.ps1

# Terminal 1: Run dashboard
streamlit run dashboard/app.py
```

**Expected Output:**
```
Local URL: http://localhost:8501
Network URL: http://192.168.x.x:8501

Dashboard loads ✓
No import errors ✓
Database connects ✓
Charts render ✓
```

### 2. Dependency Check

```bash
# Verify all imports work
python scripts/verify_env.py
```

**Expected:**
```
✓ duckdb imported successfully
✓ DuckDB version: 1.5.2
✓ streamlit imported successfully
✓ Database connection successful
```

### 3. Git Status Check

```bash
git status
```

**Should show:**
- No uncommitted changes
- No large files (unless Git LFS configured)
- `.gitignore` properly configured

### 4. Smoke Test

```bash
# Create minimal test script
cat > test_deployment.py << 'EOF'
import duckdb
import streamlit as st
from pathlib import Path

# Test 1: Database connection
db_path = Path('project.duckdb')
assert db_path.exists(), "❌ Database not found"

conn = duckdb.connect(str(db_path), read_only=True)
result = conn.execute("SELECT COUNT(*) as count FROM fact_sales").fetchall()
print(f"✓ Database connected: {result[0][0]} rows in fact_sales")

# Test 2: Imports
import pandas as pd
import plotly.express as px
import numpy as np
print("✓ All imports successful")

print("\n✅ Deployment tests passed!")
EOF

python test_deployment.py
```

---

## 🚀 Deployment Checklist

Before pushing to production:

### Code Quality
- [ ] `dashboard/app.py` has no hardcoded paths
- [ ] All queries are read-only (no INSERT/UPDATE/DELETE)
- [ ] Error handling covers common failures
- [ ] No `print()` statements (use `st.write()` instead)
- [ ] No local-only debug code

### Configuration
- [ ] `.streamlit/config.toml` exists and is committed
- [ ] `.streamlit/secrets.toml` is in `.gitignore` (✅ Done)
- [ ] `requirements.txt` is complete and pinned
- [ ] Python version requirement documented (3.10+)

### Data & Database
- [ ] `project.duckdb` is in `.gitignore` or committed
- [ ] Database file is readable (not locked)
- [ ] Database path resolution tested locally
- [ ] Backup exists

### Documentation
- [ ] README.md has deployment instructions
- [ ] `STREAMLIT_DEPLOYMENT.md` (this file) is in `docs/`
- [ ] Comments explain database connection strategy
- [ ] Troubleshooting section updated

### Testing
- [ ] Local `streamlit run dashboard/app.py` works
- [ ] All KPI cards load without errors
- [ ] Charts render correctly
- [ ] SQL explorer executes queries
- [ ] Refresh button works
- [ ] No API timeouts or 500 errors

### Git & GitHub
- [ ] All changes committed: `git status` clean
- [ ] Secrets NOT committed
- [ ] Large files use Git LFS (if applicable)
- [ ] Deployment branch is up-to-date

---

## 🔧 Troubleshooting

### Build Fails: "ModuleNotFoundError"

**Problem:** Missing package in requirements.txt

**Solution:**
```bash
# Add package
pip install missing-package
pip freeze > requirements.txt
git add requirements.txt
git commit -m "Add missing-package"
git push
```

### App Crashes: "Database not found"

**Problem:** `project.duckdb` not in deployment

**Solutions:**
1. **Commit database to repo** (if small):
   ```bash
   git add project.duckdb
   git commit -m "Add DuckDB database"
   git push
   ```

2. **Use environment variable** (if hosted elsewhere):
   ```
   # In Streamlit Cloud Secrets:
   DB_PATH = "s3://bucket/project.duckdb"
   ```

3. **Check `.gitignore`**:
   ```bash
   cat .gitignore | grep -i duckdb
   # Should NOT contain "project.duckdb"
   ```

### Dashboard Slow: Query Timeouts

**Problem:** Large dataset, slow queries

**Solutions:**
1. **Check cache TTL** (in app.py):
   ```python
   @st.cache_data(ttl=300)  # 5 minutes (increase if needed)
   def execute_query(query, conn):
       ...
   ```

2. **Optimize queries:**
   - Add LIMIT to exploratory queries
   - Pre-aggregate data where possible
   - Index frequently-joined columns

3. **Streamlit Cloud limits:**
   - Max execution time: 60 seconds per query
   - Max memory: 2GB by default
   - Max upload: 200MB per session

### Deployment Link Not Working

**Problem:** Sharing link returns 404

**Solutions:**
1. Check Streamlit Cloud dashboard for build errors
2. Verify repository is public (or you have access)
3. Ensure `dashboard/app.py` path is correct
4. Check GitHub branch is "main" (or selected branch)

---

## 📈 Performance Optimization

### Streamlit Cloud Performance Tips

1. **Caching Strategy**
   ```python
   @st.cache_resource      # Once per session (connections)
   def get_duckdb_connection():
       ...

   @st.cache_data(ttl=300)  # 5 minutes (query results)
   def execute_query(query, conn):
       ...
   ```

2. **Chart Optimization**
   ```python
   # ✓ Good: Pre-aggregated data
   fig = px.bar(df.groupby('category').sum())

   # ✗ Avoid: Full dataset then aggregate
   fig = px.bar(df[df.rows > 1000000])
   ```

3. **Query Optimization**
   ```sql
   -- ✓ Good: Filter early
   SELECT SUM(revenue)
   FROM fact_sales
   WHERE deal_stage = 'CLOSED_WON'

   -- ✗ Avoid: All rows then filter
   SELECT SUM(revenue) FROM fact_sales
   -- then filter in Python
   ```

### Monitoring

- **Streamlit Cloud Dashboard:** View app metrics & logs
- **Local Testing:** Use `--logger.level=debug`
  ```bash
  streamlit run dashboard/app.py --logger.level=debug
  ```

---

## 🔗 Helpful Links

| Topic | Resource |
|-------|----------|
| Streamlit Cloud | https://streamlit.io/cloud |
| Deployment Guide | https://docs.streamlit.io/streamlit-cloud/deploy-your-app |
| Configuration | https://docs.streamlit.io/library/advanced-features/configuration |
| Secrets Management | https://docs.streamlit.io/streamlit-cloud/get-started/secrets-management |
| DuckDB Docs | https://duckdb.org/docs/ |

---

## 📞 Support

**Issues?**
- Check Streamlit Cloud logs: [Streamlit Share Dashboard](https://share.streamlit.io)
- Review GitHub Actions for build errors
- Local test first: `streamlit run dashboard/app.py`

**Contact:**
- For dashboard issues: Check `docs/dashboard_architecture.md`
- For data issues: Check `docs/schema_erd.md`
- For SQL issues: Review `sql/*.sql` files

---

**Next Step:** Follow the deployment checklist above, then use the Quick Start (5 minutes) section to deploy! 🚀
