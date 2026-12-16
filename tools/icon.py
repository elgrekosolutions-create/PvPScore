import sys, math
from PIL import Image, ImageDraw, ImageFont

S = 1024
out = sys.argv[1]
img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(img)
d.rounded_rectangle([16, 16, S - 16, S - 16], radius=150, fill=(22, 20, 26, 255), outline=(150, 120, 60, 255), width=20)

# pole
d.rounded_rectangle([250, 110, 300, 640], radius=20, fill=(200, 200, 205, 255))
d.ellipse([240, 85, 310, 155], fill=(225, 185, 80, 255))
# waving flag
top, bot, x0, x1 = 140, 430, 300, 800
pts_top = [(x0 + (x1 - x0) * t / 40, top + 30 * math.sin(t / 40 * 2 * math.pi)) for t in range(41)]
pts_bot = [(x0 + (x1 - x0) * t / 40, bot + 30 * math.sin(t / 40 * 2 * math.pi)) for t in range(40, -1, -1)]
d.polygon(pts_top + pts_bot, fill=(200, 35, 35, 255))

# number
font = ImageFont.truetype("C:/Windows/Fonts/arialbd.ttf", 330)
text = "1500"
bb = d.textbbox((0, 0), text, font=font)
x = (S - (bb[2] - bb[0])) / 2 - bb[0]
y = 610 - bb[1]
d.text((x, y), text, font=font, fill=(255, 210, 60, 255), stroke_width=14, stroke_fill=(0, 0, 0, 255))

img.resize((400, 400), Image.LANCZOS).save(out + "/icon-400.png")
img.resize((64, 64), Image.LANCZOS).save(out + "/Icon.tga")
img.resize((20, 20), Image.LANCZOS).resize((160, 160), Image.NEAREST).save(out + "/preview-20.png")
