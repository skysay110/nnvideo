from PIL import Image
im = Image.open("icon_raw.png").convert("RGB")
im = im.resize((1024,1024), Image.LANCZOS)
im.save(r"nnvideo/Assets.xcassets/AppIcon.appiconset/icon-1024.png", "PNG")
print(im.size, im.mode)
