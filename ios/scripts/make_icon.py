#!/usr/bin/env python3
"""숨편한날 앱 아이콘 생성 (1024x1024, 알파 없음).

디자인: 하늘색 그라데이션 + 해 + 구름 + 구름 위의 '숨결' 바람 곡선 + 작은 흡입기 알약.
"""
import json
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "AsthmaAlert" / "Assets.xcassets"
S = 4096  # 4배 크기로 그린 뒤 축소 (안티에일리어싱)
N = 1024


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def gradient(size, top, bottom):
    img = Image.new("RGB", (size, size))
    d = ImageDraw.Draw(img)
    for y in range(size):
        t = y / (size - 1)
        d.line([(0, y), (size, y)], fill=lerp(top, bottom, t))
    return img


def draw_icon():
    img = gradient(S, (120, 196, 255), (38, 110, 220))
    k = S / 1024

    # 해 (부드러운 빛 번짐 + 원)
    glow = Image.new("L", (S, S), 0)
    gd = ImageDraw.Draw(glow)
    cx, cy, r = 700 * k, 300 * k, 150 * k
    gd.ellipse([cx - r * 1.7, cy - r * 1.7, cx + r * 1.7, cy + r * 1.7], fill=120)
    glow = glow.filter(ImageFilter.GaussianBlur(70 * k))
    img.paste((255, 225, 120), (0, 0), glow)
    d = ImageDraw.Draw(img)
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(255, 210, 90))

    # 구름 그림자
    shadow = Image.new("L", (S, S), 0)
    sd = ImageDraw.Draw(shadow)

    def cloud(draw, dx=0.0, dy=0.0, fill=255):
        circles = [(330, 560, 165), (520, 470, 215), (720, 560, 170), (430, 640, 150), (640, 650, 150)]
        for x, y, rr in circles:
            x, y, rr = (x + dx) * k, (y + dy) * k, rr * k
            draw.ellipse([x - rr, y - rr, x + rr, y + rr], fill=fill)
        draw.rounded_rectangle([200 * k + dx * k, 560 * k + dy * k, 860 * k + dx * k, 790 * k + dy * k], radius=115 * k, fill=fill)

    cloud(sd, 0, 34, 110)
    shadow = shadow.filter(ImageFilter.GaussianBlur(40 * k))
    img.paste((20, 70, 160), (0, 0), shadow)

    mask = Image.new("L", (S, S), 0)
    cloud(ImageDraw.Draw(mask))
    img.paste((255, 255, 255), (0, 0), mask)

    # 숨결 곡선 (민트색) — 직선 끝이 위로 말리는 바람 모양
    import math
    d = ImageDraw.Draw(img)
    w = int(34 * k)
    mint = (52, 196, 170)

    def wind(y, x_start, x_end, r):
        pts = [(x_start * k, y * k), (x_end * k, y * k)]
        cx, cy = x_end * k, (y - r) * k
        for i in range(0, 61):
            th = math.radians(90 - i * 4.5)   # 90° → -180°
            pts.append((cx + r * k * math.cos(th), cy + r * k * math.sin(th)))
        d.line(pts, fill=mint, width=w, joint="curve")
        for (x, yy) in (pts[0], pts[-1]):
            d.ellipse([x - w / 2, yy - w / 2, x + w / 2, yy + w / 2], fill=mint)

    wind(640, 290, 590, 52)
    wind(725, 360, 680, 42)

    # 작은 알약 (흡입기 대신 단순한 캡슐)
    pill = Image.new("RGBA", (int(270 * k), int(118 * k)), (0, 0, 0, 0))
    pd = ImageDraw.Draw(pill)
    pw, ph = pill.size
    pd.rounded_rectangle([0, 0, pw, ph], radius=ph / 2, fill=(255, 255, 255, 255))
    pd.rounded_rectangle([int(10 * k), int(10 * k), pw - int(10 * k), ph - int(10 * k)], radius=(ph - 20 * k) / 2, fill=(255, 110, 110, 255))
    pd.rectangle([pw / 2, int(10 * k), pw - int(10 * k) - (ph - 20 * k) / 2, ph - int(10 * k)], fill=(255, 245, 245, 255))
    pd.pieslice([pw - int(10 * k) - (ph - 20 * k), int(10 * k), pw - int(10 * k), ph - int(10 * k)], -90, 90, fill=(255, 245, 245, 255))
    pill = pill.rotate(-30, expand=True, resample=Image.BICUBIC)
    img.paste(pill, (int(610 * k), int(690 * k)), pill)

    return img.resize((N, N), Image.LANCZOS)


def write_json(path: Path, obj):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(obj, indent=2, ensure_ascii=False))


def color_set(name, light, dark):
    def comp(rgb):
        return {"color-space": "srgb", "components": {
            "red": f"{rgb[0] / 255:.3f}", "green": f"{rgb[1] / 255:.3f}", "blue": f"{rgb[2] / 255:.3f}", "alpha": "1.000"}}
    write_json(ASSETS / f"{name}.colorset" / "Contents.json", {
        "colors": [
            {"idiom": "universal", "color": comp(light)},
            {"idiom": "universal", "appearances": [{"appearance": "luminosity", "value": "dark"}], "color": comp(dark)},
        ],
        "info": {"author": "xcode", "version": 1},
    })


def main():
    write_json(ASSETS / "Contents.json", {"info": {"author": "xcode", "version": 1}})
    icon = draw_icon()
    icon_dir = ASSETS / "AppIcon.appiconset"
    icon_dir.mkdir(parents=True, exist_ok=True)
    icon.save(icon_dir / "AppIcon.png")
    write_json(icon_dir / "Contents.json", {
        "images": [{"filename": "AppIcon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
        "info": {"author": "xcode", "version": 1},
    })
    # 앱 안에서 쓰는 아이콘 이미지 (환영 화면)
    img_dir = ASSETS / "AppIconImage.imageset"
    img_dir.mkdir(parents=True, exist_ok=True)
    icon.resize((512, 512), Image.LANCZOS).save(img_dir / "AppIconImage.png")
    write_json(img_dir / "Contents.json", {
        "images": [{"filename": "AppIconImage.png", "idiom": "universal"}],
        "info": {"author": "xcode", "version": 1},
    })

    # 디자인 토큰 — 연보라(페리윙클) 메인, 검정 잉크, 주황·핑크 포인트 (참고 시안 기반)
    color_set("AccentColor", (92, 110, 230), (150, 168, 251))
    color_set("Brand", (148, 169, 251), (122, 141, 232))        # 메인 카드 연보라
    color_set("BrandSoft", (226, 232, 254), (44, 49, 78))       # 연한 연보라 배경
    color_set("Ink", (17, 17, 20), (245, 245, 248))             # 검정 버튼·아이콘 원
    color_set("OnInk", (255, 255, 255), (17, 17, 20))           # 잉크 위 글자
    color_set("Canvas", (242, 243, 247), (12, 12, 15))          # 화면 배경
    color_set("Surface", (255, 255, 255), (28, 29, 34))         # 흰 카드
    color_set("Hairline", (228, 230, 236), (52, 54, 62))        # 얇은 테두리
    color_set("Tangerine", (243, 146, 47), (246, 160, 72))
    color_set("Orchid", (231, 148, 242), (205, 125, 222))
    color_set("RiskSafe", (46, 160, 105), (92, 212, 149))
    color_set("RiskCaution", (236, 132, 30), (246, 160, 72))
    color_set("RiskDanger", (230, 70, 78), (255, 105, 110))

    icon.save(ROOT / "scripts" / "icon_preview.png")
    print("icon + colors written")


if __name__ == "__main__":
    main()
