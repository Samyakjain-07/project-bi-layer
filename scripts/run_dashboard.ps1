# Run the BI dashboard (Windows PowerShell)
# Uses the project virtualenv (Python 3.13) — do not use bare `streamlit` or Python 3.14.

$ProjectRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $ProjectRoot

if (-not (Test-Path ".venv\Scripts\python.exe")) {
    Write-Host "Creating virtual environment..."
    py -3.13 -m venv .venv
    .\.venv\Scripts\python.exe -m pip install -r requirements.txt
}

Write-Host "Starting dashboard at http://localhost:8501"
Write-Host "Press Ctrl+C to stop."
.\.venv\Scripts\python.exe -m streamlit run dashboard/app.py
