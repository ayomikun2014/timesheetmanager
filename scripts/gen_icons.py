"""One-off script to (re)generate the app's favicon/PWA icons.

Renders a simple branded mark — a gradient rounded square with a white
clock face and two hands set to the classic "10:10" watch-ad angle — at
supersampled resolution then downsamples for crisp edges. Matches
AppTheme.brandGradient (#6366F1 -> #8B5CF6) from the Flutter app.

Run with: python scripts/gen_icons.py
"""

import math
import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WEB = os.path.join(ROOT, "web")
ICONS = os.path.join(WEB, "icons")

GRAD_START = (99, 102, 241)   # #6366F1
GRAD_END = (139, 92, 246)     # #8B5CF6
HAND_COLOR = (49, 46, 129)    # #312E81 (indigo-900), for contrast on white face
FACE_COLOR = (255, 255, 255)

SUPERSAMPLE = 4


def _lerp(a, b, t):
    return a + (b - a) * t


def _gradient_square(size, rounded_radius_frac):
    """size in supersampled px. rounded_radius_frac: 0 for full-bleed (maskable), else corner radius as a fraction of size."""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = img.load()
    diag = size * math.sqrt(2)
    for y in range(size):
        for x in range(size):
            # Project (x, y) onto the diagonal direction for a smooth top-left -> bottom-right gradient.
            t = ((x + y) / diag) / math.sqrt(2)
            t = max(0.0, min(1.0, t))
            r = int(_lerp(GRAD_START[0], GRAD_END[0], t))
            g = int(_lerp(GRAD_START[1], GRAD_END[1], t))
            b = int(_lerp(GRAD_START[2], GRAD_END[2], t))
            px[x, y] = (r, g, b, 255)

    if rounded_radius_frac > 0:
        mask = Image.new("L", (size, size), 0)
        mdraw = ImageDraw.Draw(mask)
        radius = int(size * rounded_radius_frac)
        mdraw.rounded_rectangle([0, 0, size - 1, size - 1], radius=radius, fill=255)
        img.putalpha(mask)

    return img


def _draw_clock(img, size, face_radius_frac):
    draw = ImageDraw.Draw(img)
    cx = cy = size / 2
    r = size * face_radius_frac

    # Clock face
    draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=FACE_COLOR)

    # Hands at the classic "10:10" angle (in degrees, 0 = up, clockwise positive)
    hour_angle = -60   # ~10 o'clock
    minute_angle = 60  # ~2 o'clock
    hour_len = r * 0.52
    minute_len = r * 0.74
    hand_width = max(2, int(size * 0.028))

    for angle, length in ((hour_angle, hour_len), (minute_angle, minute_len)):
        rad = math.radians(angle)
        ex = cx + length * math.sin(rad)
        ey = cy - length * math.cos(rad)
        draw.line([cx, cy, ex, ey], fill=HAND_COLOR, width=hand_width, joint="curve")
        # round the hand tips
        draw.ellipse(
            [ex - hand_width / 2, ey - hand_width / 2, ex + hand_width / 2, ey + hand_width / 2],
            fill=HAND_COLOR,
        )

    # Center pivot dot
    dot_r = size * 0.045
    draw.ellipse([cx - dot_r, cy - dot_r, cx + dot_r, cy + dot_r], fill=HAND_COLOR)


def make_icon(final_size, rounded_radius_frac=0.22, face_radius_frac=0.30):
    size = final_size * SUPERSAMPLE
    img = _gradient_square(size, rounded_radius_frac)
    _draw_clock(img, size, face_radius_frac)
    return img.resize((final_size, final_size), Image.LANCZOS)


def main():
    os.makedirs(ICONS, exist_ok=True)

    # Standard favicon (slightly rounded "squircle")
    make_icon(64, rounded_radius_frac=0.22, face_radius_frac=0.30).save(
        os.path.join(WEB, "favicon.png")
    )

    # Regular PWA icons (rounded, transparent corners)
    make_icon(192, rounded_radius_frac=0.22, face_radius_frac=0.30).save(
        os.path.join(ICONS, "Icon-192.png")
    )
    make_icon(512, rounded_radius_frac=0.22, face_radius_frac=0.30).save(
        os.path.join(ICONS, "Icon-512.png")
    )

    # Maskable icons: full-bleed background (OS applies its own mask), content
    # kept within the ~80% safe zone so it survives circular/squircle cropping.
    make_icon(192, rounded_radius_frac=0.0, face_radius_frac=0.24).save(
        os.path.join(ICONS, "Icon-maskable-192.png")
    )
    make_icon(512, rounded_radius_frac=0.0, face_radius_frac=0.24).save(
        os.path.join(ICONS, "Icon-maskable-512.png")
    )

    print("Icons generated.")


if __name__ == "__main__":
    main()
