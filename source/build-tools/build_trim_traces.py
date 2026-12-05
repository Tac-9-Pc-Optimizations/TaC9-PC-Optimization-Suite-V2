#!/usr/bin/env python3
import argparse
import json
from pathlib import Path

from PIL import Image, ImageFilter


Point = tuple[int, int]
Edge = tuple[Point, Point]


def direction(start: Point, end: Point) -> int:
    delta = (end[0] - start[0], end[1] - start[1])
    return {(1, 0): 0, (0, 1): 1, (-1, 0): 2, (0, -1): 3}[delta]


def compress_contour(points: list[Point]) -> list[Point]:
    if len(points) < 4:
        return points
    compressed: list[Point] = []
    count = len(points)
    for index, point in enumerate(points):
        previous = points[index - 1]
        following = points[(index + 1) % count]
        incoming = (point[0] - previous[0], point[1] - previous[1])
        outgoing = (following[0] - point[0], following[1] - point[1])
        if incoming != outgoing:
            compressed.append(point)
    return compressed


def contour_path(points: list[Point]) -> str:
    commands = [f"M{points[0][0]} {points[0][1]}"]
    current = points[0]
    for point in points[1:]:
        if point[1] == current[1]:
            commands.append(f"H{point[0]}")
        elif point[0] == current[0]:
            commands.append(f"V{point[1]}")
        else:
            commands.append(f"L{point[0]} {point[1]}")
        current = point
    commands.append("Z")
    return "".join(commands)


def trace_contours(image: Image.Image, alpha_threshold: int, min_edges: int) -> list[str]:
    alpha = image.getchannel("A")
    silhouette = alpha.point(lambda value: 255 if value >= alpha_threshold else 0)
    silhouette = silhouette.filter(ImageFilter.MaxFilter(3)).filter(ImageFilter.MinFilter(3))
    pixels = silhouette.load()
    width, height = silhouette.size
    outgoing: dict[Point, list[Point]] = {}
    unused: set[Edge] = set()

    def filled(x: int, y: int) -> bool:
        return 0 <= x < width and 0 <= y < height and pixels[x, y] != 0

    def add_edge(start: Point, end: Point) -> None:
        outgoing.setdefault(start, []).append(end)
        unused.add((start, end))

    for y in range(height):
        for x in range(width):
            if not filled(x, y):
                continue
            if not filled(x, y - 1):
                add_edge((x, y), (x + 1, y))
            if not filled(x + 1, y):
                add_edge((x + 1, y), (x + 1, y + 1))
            if not filled(x, y + 1):
                add_edge((x + 1, y + 1), (x, y + 1))
            if not filled(x - 1, y):
                add_edge((x, y + 1), (x, y))

    contours: list[str] = []
    turn_priority = {1: 0, 0: 1, 3: 2, 2: 3}
    while unused:
        first_edge = next(iter(unused))
        start, current = first_edge
        unused.remove(first_edge)
        points = [start, current]

        while current != start:
            previous = points[-2]
            incoming_direction = direction(previous, current)
            candidates = [end for end in outgoing.get(current, []) if (current, end) in unused]
            if not candidates:
                points = []
                break
            following = min(
                candidates,
                key=lambda end: turn_priority[(direction(current, end) - incoming_direction) % 4],
            )
            unused.remove((current, following))
            points.append(following)
            current = following

        if len(points) < min_edges:
            continue
        closed_points = compress_contour(points[:-1])
        if len(closed_points) < 4:
            continue
        xs = [point[0] for point in closed_points]
        ys = [point[1] for point in closed_points]
        if (max(xs) - min(xs)) < 3 or (max(ys) - min(ys)) < 3:
            continue
        contours.append(contour_path(closed_points))

    return sorted(contours)


def data_key(path: Path) -> str:
    stem = path.stem
    for suffix in ("@3x", "@2x"):
        if stem.endswith(suffix):
            return stem[: -len(suffix)]
    return stem


def main() -> None:
    parser = argparse.ArgumentParser(description="Build SVG contour-path JSON from outlined PNG wordmarks.")
    parser.add_argument("--input", required=True, type=Path, help="Folder containing outlined PNGs.")
    parser.add_argument("--output", required=True, type=Path, help="Destination JSON file.")
    parser.add_argument("--pattern", default="*@3x.png", help="Input filename pattern.")
    parser.add_argument("--threshold", type=int, default=120, help="Alpha threshold from 0 to 255.")
    parser.add_argument("--min-edges", type=int, default=18, help="Discard contours shorter than this edge count.")
    args = parser.parse_args()

    if not 0 <= args.threshold <= 255:
        parser.error("--threshold must be between 0 and 255")
    files = sorted(args.input.resolve().glob(args.pattern))
    if not files:
        parser.error(f"no files matched {args.pattern!r} in {args.input}")

    trace_data: dict[str, dict[str, object]] = {}
    for path in files:
        with Image.open(path) as source:
            image = source.convert("RGBA")
        paths = trace_contours(image, args.threshold, args.min_edges)
        if not paths:
            raise RuntimeError(f"no usable contours found in {path}")
        trace_data[data_key(path)] = {
            "width": image.width,
            "height": image.height,
            "paths": paths,
        }

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(
        json.dumps(trace_data, sort_keys=True, separators=(",", ":")),
        encoding="utf-8",
    )
    contour_count = sum(len(item["paths"]) for item in trace_data.values())
    print(f"Wrote {len(trace_data)} wordmarks and {contour_count} contours to {args.output.resolve()}")


if __name__ == "__main__":
    main()
