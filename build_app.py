"""Inject the trained model and sample book into app/template.html -> app/index.html."""
import json
from pathlib import Path
APP = Path(__file__).resolve().parents[1] / "app"
model = json.dumps(json.loads((APP / "model.json").read_text()), separators=(",", ":"))
sample = json.dumps((APP / "sample_aging_upload.csv").read_text())
html = (APP / "template.html").read_text().replace("__MODEL__", model).replace("__SAMPLE__", sample)
(APP / "index.html").write_text(html)
print("wrote", APP / "index.html")
