"""Emit a tiny graphical-test thumbnail for inspection when artifact download is restricted."""
import base64
import io
import os
import sys
from PIL import Image

if not os.path.isfile(sys.argv[1]):
    print("No preview available")
    raise SystemExit(0)
image = Image.open(sys.argv[1]).convert("RGB")
image.thumbnail((240, 135))
buffer = io.BytesIO()
image.save(buffer, format="JPEG", quality=52, optimize=True)
print("::notice title=Graphical preview " + os.path.basename(sys.argv[1]) + " base64::" + base64.b64encode(buffer.getvalue()).decode())
