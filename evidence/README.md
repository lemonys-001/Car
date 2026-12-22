# Rendered CI previews

These small JPEG previews were decoded from graphical-test annotations in
[CI run 51085186131](https://github.com/lemonys-001/Car/actions/runs/51085186131),
for code commit `b0cba23`. They are real Godot output using Linux software
rendering, not physical Android or native Windows device captures. Full-size
PNGs are available in that run's `FlexDrive-graphical-test` artifact.

- `b0cba23-garage.jpg`, `b0cba23-coupe.jpg`, `b0cba23-pickup.jpg`: selected garage models.
- `b0cba23-before.jpg`: sedan on the existing prototype course.
- `b0cba23-front-impact.jpg`: after a real simulated front impact. The
  downsampled image does not clearly demonstrate localized deformation.

No image here shows a detachable part or a city map: neither is implemented.
The required side/rear comparisons, detached debris, cities, and actual device
captures remain outstanding.
