"""Emit tiny visual QA previews to CI annotations for environments without artifact access."""
import base64
import io
from pathlib import Path
from PIL import Image

for name in ("01-intact", "04-inspection", "09-cockpit"):
    path = Path("dist/qa") / (name + ".png")
    if not path.exists():
        continue
    image = Image.open(path).convert("RGB")
    image.thumbnail((480, 270))
    data = io.BytesIO()
    image.save(data, format="JPEG", quality=35, optimize=True)
    encoded = base64.b64encode(data.getvalue()).decode("ascii")
    for index in range(0, len(encoded), 2800):
        print("::notice title=SEDAN-%s-%02d::%s" % (name, index // 2800, encoded[index:index + 2800]))
