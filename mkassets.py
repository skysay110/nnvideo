import json, os
root = "nnvideo/Assets.xcassets"
os.makedirs(os.path.join(root, "AppIcon.appiconset"), exist_ok=True)
open(os.path.join(root, "Contents.json"), "w", encoding="utf-8").write(json.dumps({"info":{"author":"xcode","version":1}}, indent=2))
icon = {"images":[{"filename":"icon-1024.png","idiom":"universal","platform":"ios","size":"1024x1024"}],
        "info":{"author":"xcode","version":1}}
open(os.path.join(root, "AppIcon.appiconset", "Contents.json"), "w", encoding="utf-8").write(json.dumps(icon, indent=2))
print("ok")
