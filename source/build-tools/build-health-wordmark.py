from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont


ROOT = Path(__file__).resolve().parents[3]
ASSETS = ROOT / "design-mockups" / "tac9-premium-concepts-v2" / "assets"
FONT_PATH = ROOT / "design-mockups" / "tac9-bios-control-center" / "assets" / "fonts" / "BarlowCondensed-BlackItalic.ttf"
OUTPUT = ASSETS / "wordmarks" / "TaC9_PC_Health_Center_Wordmark.png"


def gradient(size, stops):
    image = Image.new("RGBA", size)
    pixels = image.load()
    height = max(1, size[1] - 1)
    for y in range(size[1]):
        position = y / height
        lower = stops[0]
        upper = stops[-1]
        for index in range(len(stops) - 1):
            if stops[index][0] <= position <= stops[index + 1][0]:
                lower = stops[index]
                upper = stops[index + 1]
                break
        span = max(0.0001, upper[0] - lower[0])
        amount = (position - lower[0]) / span
        color = tuple(round(lower[1][channel] + (upper[1][channel] - lower[1][channel]) * amount) for channel in range(4))
        for x in range(size[0]):
            pixels[x, y] = color
    return image


def text_mask(size, font, text, position):
    mask = Image.new("L", size)
    ImageDraw.Draw(mask).text(position, text, font=font, fill=255, stroke_width=0)
    return mask


def add_texture(mask, strength=54):
    texture = Image.new("L", mask.size)
    draw = ImageDraw.Draw(texture)
    for offset in range(-mask.size[1], mask.size[0], 74):
        draw.line((offset, mask.size[1], offset + mask.size[1], 0), fill=strength, width=7)
        draw.line((offset + 24, mask.size[1], offset + mask.size[1] + 24, 0), fill=strength // 2, width=2)
    return ImageChops.multiply(texture, mask)


def render_wordmark(first="PC HEALTH", second="CENTER"):
    """Render the shared all-caps metallic Suite wordmark treatment."""
    canvas_size = (2800, 420)
    font = ImageFont.truetype(str(FONT_PATH), 286)
    y = 34

    probe = ImageDraw.Draw(Image.new("L", (1, 1)))
    first_bounds = probe.textbbox((0, 0), first, font=font)
    second_bounds = probe.textbbox((0, 0), second, font=font)
    first_width = first_bounds[2] - first_bounds[0]
    second_width = second_bounds[2] - second_bounds[0]
    first_position = (52 - first_bounds[0], y - first_bounds[1])
    second_position = (52 + first_width + 46 - second_bounds[0], y - second_bounds[1])

    first_mask = text_mask(canvas_size, font, first, first_position)
    second_mask = text_mask(canvas_size, font, second, second_position)
    combined = ImageChops.lighter(first_mask, second_mask)

    result = Image.new("RGBA", canvas_size)

    shadow_mask = Image.new("L", canvas_size)
    shadow_mask.paste(combined, (18, 20))
    shadow_mask = shadow_mask.filter(ImageFilter.MaxFilter(25)).filter(ImageFilter.GaussianBlur(2.2))
    shadow = Image.new("RGBA", canvas_size, (0, 0, 0, 0))
    shadow.putalpha(shadow_mask.point(lambda value: min(235, value)))
    result = Image.alpha_composite(result, shadow)

    black_edge = combined.filter(ImageFilter.MaxFilter(23))
    black_ring = ImageChops.subtract(black_edge, combined)
    black_layer = Image.new("RGBA", canvas_size, (0, 1, 4, 0))
    black_layer.putalpha(black_ring)
    result = Image.alpha_composite(result, black_layer)

    gold_edge = combined.filter(ImageFilter.MaxFilter(11))
    gold_ring = ImageChops.subtract(gold_edge, combined)
    gold_fill = gradient(canvas_size, [
        (0.0, (255, 244, 118, 255)),
        (0.34, (255, 203, 0, 255)),
        (0.72, (126, 76, 0, 255)),
        (1.0, (255, 211, 22, 255)),
    ])
    gold_fill.putalpha(gold_ring)
    result = Image.alpha_composite(result, gold_fill)

    blue_fill = gradient(canvas_size, [
        (0.0, (126, 203, 255, 255)),
        (0.13, (22, 111, 255, 255)),
        (0.45, (2, 45, 194, 255)),
        (0.72, (0, 19, 104, 255)),
        (1.0, (18, 103, 255, 255)),
    ])
    blue_fill.putalpha(first_mask)
    result = Image.alpha_composite(result, blue_fill)

    silver_fill = gradient(canvas_size, [
        (0.0, (255, 255, 255, 255)),
        (0.16, (251, 252, 252, 255)),
        (0.46, (183, 190, 197, 255)),
        (0.7, (91, 99, 108, 255)),
        (1.0, (246, 248, 249, 255)),
    ])
    silver_fill.putalpha(second_mask)
    result = Image.alpha_composite(result, silver_fill)

    texture = ImageChops.lighter(add_texture(first_mask), add_texture(second_mask, 42))
    texture_layer = Image.new("RGBA", canvas_size, (0, 0, 0, 0))
    texture_layer.putalpha(texture)
    result = Image.alpha_composite(result, texture_layer)

    highlight_mask = Image.new("L", canvas_size)
    ImageDraw.Draw(highlight_mask).rectangle((0, 48, canvas_size[0], 75), fill=88)
    highlight_mask = ImageChops.multiply(highlight_mask, combined)
    highlight = Image.new("RGBA", canvas_size, (255, 255, 255, 0))
    highlight.putalpha(highlight_mask)
    result = Image.alpha_composite(result, highlight)

    bounds = result.getchannel("A").getbbox()
    if not bounds:
        raise RuntimeError("The Health Center wordmark did not render.")
    padding = 24
    crop = result.crop((max(0, bounds[0] - padding), max(0, bounds[1] - padding), min(result.width, bounds[2] + padding), min(result.height, bounds[3] + padding)))
    return crop


def main():
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    crop = render_wordmark()
    crop.save(OUTPUT, optimize=True)
    print(f"Wrote {OUTPUT} at {crop.width}x{crop.height}")


if __name__ == "__main__":
    main()
