# Creates Logo/logo.png and App/AppIcon.icns from Logo/logo.svg. Needs: pip install cairosvg pillow
import io, pathlib
import cairosvg
from PIL import Image
here = pathlib.Path(__file__).parent
png = cairosvg.svg2png(url=str(here / "logo.svg"), output_width=1024, output_height=1024)
(here / "logo.png").write_bytes(cairosvg.svg2png(url=str(here / "logo.svg"), output_width=256, output_height=256))
Image.open(io.BytesIO(png)).save(here.parent / "App" / "AppIcon.icns")
