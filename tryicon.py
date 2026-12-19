from PIL import Image, ImageFilter
im = Image.open("nnvideo/Assets.xcassets/AppIcon.appiconset/icon-1024.png")
print("orig", im.size, im.mode)
im.filter(ImageFilter.GaussianBlur(0.5)).save("t_blur.png", optimize=True)
q = im.convert("P", palette=Image.ADAPTIVE, colors=256)
q.save("t_256.png", optimize=True)
im.save("t_rgb.png", optimize=True)
import os
for f in ["t_blur.png","t_256.png","t_rgb.png"]:
    print(f, round(os.path.getsize(f)/1024), "KB")
